import 'dart:math';

import 'package:dio/dio.dart';

import '../../../core/models/models.dart';
import '../../../core/utils/text_normalizer.dart';
import 'latam_recipe_catalog.dart';
import 'recipe_api_mapper.dart';
import 'recipe_search_repository.dart';

/// Hybrid recipe repository that searches the local bundled 200-recipe Latam catalog
/// first, then enriches with Spoonacular API (when `SPOONACULAR_API_KEY` is provided
/// via `--dart-define`) or automatic free fallback to TheMealDB.
class RemoteRecipeRepository implements RecipeSearchRepository {
  RemoteRecipeRepository({
    Dio? dio,
    RecipeApiMapper? mapper,
    LatamRecipeCatalog? latamCatalog,
    String? spoonacularApiKey,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 10),
             ),
           ),
       _mapper = mapper ?? const RecipeApiMapper(),
       _latamCatalog = latamCatalog ?? LatamRecipeCatalog(),
       _spoonacularApiKey =
           spoonacularApiKey ??
           const String.fromEnvironment('SPOONACULAR_API_KEY');

  static const String _spoonacularBaseUrl = 'https://api.spoonacular.com';
  static const String _theMealDbBaseUrl =
      'https://www.themealdb.com/api/json/v1/1';
  static const List<String> _curatedBrowseLetters = [
    'c',
    'p',
    's',
    'b',
    'm',
    't',
  ];

  final Dio _dio;
  final RecipeApiMapper _mapper;
  final LatamRecipeCatalog _latamCatalog;
  final String _spoonacularApiKey;
  final Random _random = Random();

  bool _spoonacularQuotaExhausted = false;

  bool get _canUseSpoonacular =>
      _spoonacularApiKey.trim().isNotEmpty && !_spoonacularQuotaExhausted;

  @override
  Future<List<Recipe>> searchRecipes({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int page = 1,
  }) async {
    final activeDiets = dietTags ?? const <String>{};

    // 1. Search bundled Colombia + Latam + native diet catalog first.
    final localLatam = await _latamCatalog.search(
      query: query,
      category: category,
      dietTags: activeDiets,
      pantryIngredients: pantryIngredients,
      limit: 24,
    );

    // When strict diet filters are active and we don't have Spoonacular configured,
    // return verified native diet recipes instead of untagged TheMealDB meals.
    if (activeDiets.isNotEmpty && !_canUseSpoonacular) {
      return localLatam;
    }

    // 2. Enrich with Spoonacular or TheMealDB (gracefully falling back to local Latam if offline).
    List<Recipe> remote = const [];
    try {
      if (_canUseSpoonacular) {
        try {
          remote = await _searchSpoonacular(
            query: query,
            category: category,
            dietTags: activeDiets,
            pantryIngredients: pantryIngredients,
            page: page,
          );
        } on DioException catch (e) {
          if (_shouldFallbackFromSpoonacular(e)) {
            _spoonacularQuotaExhausted = true;
            if (activeDiets.isNotEmpty) {
              return localLatam;
            }
            remote = await _searchTheMealDb(
              query: query,
              category: category,
              pantryIngredients: pantryIngredients,
              page: page,
            );
          } else {
            throw _toSearchException(e);
          }
        }
      } else {
        remote = await _searchTheMealDb(
          query: query,
          category: category,
          pantryIngredients: pantryIngredients,
          page: page,
        );
      }
    } on DioException catch (e) {
      if (localLatam.isNotEmpty) {
        return localLatam;
      }
      throw _toSearchException(e);
    } on RecipeSearchException {
      if (localLatam.isNotEmpty) {
        return localLatam;
      }
      rethrow;
    }

    return _mergeWithoutDuplicates(localLatam, remote);
  }

  @override
  Future<Recipe?> getRecipeById(String id) async {
    final localMatch = await _latamCatalog.getById(id);
    if (localMatch != null) return localMatch;

    try {
      if (id.startsWith('sp_') && _canUseSpoonacular) {
        final numericId = id.substring(3);
        try {
          final response = await _dio.get<Map<String, dynamic>>(
            '$_spoonacularBaseUrl/recipes/$numericId/information',
            queryParameters: {
              'apiKey': _spoonacularApiKey,
              'includeNutrition': true,
            },
          );
          final data = response.data;
          if (data == null) return null;
          return _mapper.fromSpoonacular(data);
        } on DioException catch (e) {
          if (_shouldFallbackFromSpoonacular(e)) {
            _spoonacularQuotaExhausted = true;
            return null;
          }
          rethrow;
        }
      }

      final mealId = id.startsWith('mealdb_') ? id.substring(7) : id;
      final response = await _dio.get<Map<String, dynamic>>(
        '$_theMealDbBaseUrl/lookup.php',
        queryParameters: {'i': mealId},
      );
      final meals = response.data?['meals'] as List<dynamic>?;
      if (meals == null || meals.isEmpty) return null;
      final first = meals.first;
      if (first is! Map<String, dynamic>) return null;
      return _mapper.fromTheMealDb(first);
    } on DioException catch (e) {
      throw _toSearchException(e);
    }
  }

  @override
  Future<List<Recipe>> getRandomRecipes({int limit = 10}) async {
    // Always include a varied mix of Colombian + Latam recipes in Explore discovery.
    final latamMix = await _latamCatalog.getVariedRecipes(
      limit: (limit * 0.6).ceil().clamp(1, limit),
      random: _random,
    );

    final remoteTarget = (limit - latamMix.length).clamp(4, limit);
    List<Recipe> remote = const [];

    try {
      if (_canUseSpoonacular) {
        try {
          final response = await _dio.get<Map<String, dynamic>>(
            '$_spoonacularBaseUrl/recipes/random',
            queryParameters: {
              'apiKey': _spoonacularApiKey,
              'number': remoteTarget.clamp(1, 20),
              'includeNutrition': true,
            },
          );
          final list = response.data?['recipes'] as List<dynamic>? ?? const [];
          remote = list
              .whereType<Map<String, dynamic>>()
              .map(_mapper.fromSpoonacular)
              .whereType<Recipe>()
              .toList();
        } on DioException catch (e) {
          if (_shouldFallbackFromSpoonacular(e)) {
            _spoonacularQuotaExhausted = true;
            remote = await _fetchRandomTheMealDb(remoteTarget);
          } else {
            throw _toSearchException(e);
          }
        }
      } else {
        remote = await _fetchRandomTheMealDb(remoteTarget);
      }
    } on DioException catch (e) {
      if (latamMix.isNotEmpty) {
        return latamMix;
      }
      throw _toSearchException(e);
    } on RecipeSearchException {
      if (latamMix.isNotEmpty) {
        return latamMix;
      }
      rethrow;
    }

    return _mergeWithoutDuplicates(latamMix, remote).take(limit).toList();
  }

  Future<List<Recipe>> _fetchRandomTheMealDb(int limit) async {
    final letter =
        _curatedBrowseLetters[_random.nextInt(_curatedBrowseLetters.length)];
    final response = await _dio.get<Map<String, dynamic>>(
      '$_theMealDbBaseUrl/search.php',
      queryParameters: {'f': letter},
    );
    final rawMeals = response.data?['meals'] as List<dynamic>? ?? const [];
    final recipes = rawMeals
        .whereType<Map<String, dynamic>>()
        .map(_mapper.fromTheMealDb)
        .whereType<Recipe>()
        .toList();
    recipes.shuffle(_random);
    return recipes.take(limit).toList();
  }

  static List<Recipe> _mergeWithoutDuplicates(
    List<Recipe> primary,
    List<Recipe> secondary,
  ) {
    final merged = <Recipe>[];
    final seenIds = <String>{};
    final seenTitles = <String>{};

    for (final recipe in [...primary, ...secondary]) {
      final normTitle = TextNormalizer.normalize(recipe.title);
      if (seenIds.contains(recipe.id) || seenTitles.contains(normTitle)) {
        continue;
      }
      seenIds.add(recipe.id);
      if (normTitle.isNotEmpty) {
        seenTitles.add(normTitle);
      }
      merged.add(recipe);
    }
    return merged;
  }

  Future<List<Recipe>> _searchSpoonacular({
    String? query,
    String? category,
    Set<String> dietTags = const {},
    List<String>? pantryIngredients,
    required int page,
  }) async {
    const pageSize = 10;
    final params = <String, dynamic>{
      'apiKey': _spoonacularApiKey,
      'addRecipeInformation': true,
      'addRecipeNutrition': true,
      'fillIngredients': true,
      'number': pageSize,
      'offset': (page - 1).clamp(0, 100) * pageSize,
    };

    final trimmedQuery = query?.trim() ?? '';
    if (trimmedQuery.isNotEmpty) {
      params['query'] = trimmedQuery;
    }

    final mappedType = _mapCategoryToSpoonacularType(category);
    if (mappedType != null) {
      params['type'] = mappedType;
    }
    if (dietTags.contains('vegana')) {
      params['diet'] = 'vegan';
    } else if (dietTags.contains('vegetariana')) {
      params['diet'] = 'vegetarian';
    } else if (dietTags.contains('keto')) {
      params['diet'] = 'ketogenic';
    }
    if (dietTags.contains('alta_proteina')) {
      params['minProtein'] = 25;
    }
    if (dietTags.contains('sin_azucar')) {
      params['maxSugar'] = 5;
    }

    if (pantryIngredients != null && pantryIngredients.isNotEmpty) {
      final englishIngredients = pantryIngredients
          .take(5)
          .map((item) => _mapper.translateToEnglishTerm(item) ?? item)
          .join(',');
      params['includeIngredients'] = englishIngredients;
    }

    final response = await _dio.get<Map<String, dynamic>>(
      '$_spoonacularBaseUrl/recipes/complexSearch',
      queryParameters: params,
    );
    final results = response.data?['results'] as List<dynamic>? ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .map(_mapper.fromSpoonacular)
        .whereType<Recipe>()
        .toList();
  }

  Future<List<Recipe>> _searchTheMealDb({
    String? query,
    String? category,
    List<String>? pantryIngredients,
    required int page,
  }) async {
    final trimmedQuery = query?.trim() ?? '';

    // 1. Direct text search (with automatic ES -> EN translation + ingredient fallback).
    if (trimmedQuery.isNotEmpty) {
      final translated = _mapper.translateToEnglishTerm(trimmedQuery);
      final searchOrder = <String>[
        if (translated != null &&
            translated.toLowerCase() != trimmedQuery.toLowerCase())
          translated,
        trimmedQuery,
      ];

      final collected = <Recipe>[];
      final seenIds = <String>{};

      for (final term in searchOrder) {
        final byName = await _fetchTheMealDbBySearchTerm(term);
        for (final recipe in byName) {
          if (seenIds.add(recipe.id)) {
            collected.add(recipe);
          }
        }
        if (collected.length >= 6) break;
      }

      // If title search returned few results (e.g. searching "salchicha" -> "sausage"),
      // also query TheMealDB ingredient filter `filter.php?i=...`.
      if (collected.length < 4) {
        final ingredientTerm = translated ?? trimmedQuery;
        final byIngredient = await _fetchTheMealDbByIngredient(
          ingredientTerm,
          limit: 6,
        );
        for (final recipe in byIngredient) {
          if (seenIds.add(recipe.id)) {
            collected.add(recipe);
          }
        }
      }

      return collected;
    }

    // 2. Category browse via TheMealDB filter.php?c=...
    final mealDbCategory = _mapCategoryToTheMealDb(category);
    if (mealDbCategory != null) {
      final response = await _dio.get<Map<String, dynamic>>(
        '$_theMealDbBaseUrl/filter.php',
        queryParameters: {'c': mealDbCategory},
      );
      final summaries = response.data?['meals'] as List<dynamic>? ?? const [];
      final ids = summaries
          .whereType<Map<String, dynamic>>()
          .map((m) => m['idMeal']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .skip((page - 1).clamp(0, 20) * 6)
          .take(6)
          .toList();
      return _hydrateTheMealDbIds(ids);
    }

    // 3. Pantry ingredient search via TheMealDB filter.php?i=... + search.php?s=... fallback
    if (pantryIngredients != null && pantryIngredients.isNotEmpty) {
      final collected = <Recipe>[];
      final seenIds = <String>{};

      for (final raw in pantryIngredients.take(3)) {
        final english = _mapper.translateToEnglishTerm(raw) ?? raw;
        final byIngredient = await _fetchTheMealDbByIngredient(
          english,
          limit: 4,
        );
        for (final recipe in byIngredient) {
          if (seenIds.add(recipe.id)) {
            collected.add(recipe);
          }
        }
        if (collected.length < 4) {
          final byName = await _fetchTheMealDbBySearchTerm(english);
          for (final recipe in byName.take(3)) {
            if (seenIds.add(recipe.id)) {
              collected.add(recipe);
            }
          }
        }
        if (collected.length >= 8) break;
      }

      if (collected.isNotEmpty) {
        return collected;
      }
    }

    // 4. Default discovery: random curated meals.
    return getRandomRecipes(limit: 8);
  }

  Future<List<Recipe>> _fetchTheMealDbBySearchTerm(String term) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_theMealDbBaseUrl/search.php',
      queryParameters: {'s': term},
    );
    final rawMeals = response.data?['meals'] as List<dynamic>? ?? const [];
    return rawMeals
        .whereType<Map<String, dynamic>>()
        .map(_mapper.fromTheMealDb)
        .whereType<Recipe>()
        .take(12)
        .toList();
  }

  Future<List<Recipe>> _fetchTheMealDbByIngredient(
    String ingredient, {
    int limit = 6,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_theMealDbBaseUrl/filter.php',
      queryParameters: {'i': ingredient},
    );
    final summaries = response.data?['meals'] as List<dynamic>? ?? const [];
    final ids = summaries
        .whereType<Map<String, dynamic>>()
        .map((m) => m['idMeal']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .take(limit)
        .toList();
    return _hydrateTheMealDbIds(ids);
  }

  Future<List<Recipe>> _hydrateTheMealDbIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final results = await Future.wait(
      ids.map((id) async {
        try {
          final response = await _dio.get<Map<String, dynamic>>(
            '$_theMealDbBaseUrl/lookup.php',
            queryParameters: {'i': id},
          );
          final meals = response.data?['meals'] as List<dynamic>?;
          if (meals == null || meals.isEmpty) return null;
          final first = meals.first;
          if (first is! Map<String, dynamic>) return null;
          return _mapper.fromTheMealDb(first);
        } catch (_) {
          return null;
        }
      }),
    );
    return results.whereType<Recipe>().toList();
  }

  static bool _shouldFallbackFromSpoonacular(DioException error) {
    final status = error.response?.statusCode;
    return status == 401 || status == 402 || status == 403 || status == 429;
  }

  static RecipeSearchException _toSearchException(DioException error) {
    final isOffline =
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout;

    if (isOffline) {
      return const RecipeSearchException(
        'Sin conexión a internet. Mostrando tus recetas locales y guardadas.',
        isNetworkError: true,
      );
    }

    return const RecipeSearchException(
      'No pudimos cargar recetas en línea en este momento. Mostrando tus recetas locales.',
      isNetworkError: false,
    );
  }

  static String? _mapCategoryToSpoonacularType(String? category) {
    return switch (category) {
      'Desayuno' || 'Desayunos' => 'breakfast',
      'Dulce' || 'Postres' => 'dessert',
      'Almuerzo' || 'Almuerzos' || 'Cena' || 'Cenas' => 'main course',
      _ => null,
    };
  }

  static String? _mapCategoryToTheMealDb(String? category) {
    return switch (category) {
      'Desayuno' || 'Desayunos' => 'Breakfast',
      'Dulce' || 'Postres' => 'Dessert',
      'Saludable' => 'Vegetarian',
      'Cena' || 'Cenas' => 'Pasta',
      'Almuerzo' || 'Almuerzos' => 'Chicken',
      _ => null,
    };
  }
}
