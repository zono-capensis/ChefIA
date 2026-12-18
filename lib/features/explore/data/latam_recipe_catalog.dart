import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/models/models.dart';
import '../../../core/utils/text_normalizer.dart';
import '../../pantry/pantry_provider.dart';

/// Top-level isolate worker that decodes and validates the bundled 200-recipe JSON
/// off the main UI thread via `compute(...)`.
List<Recipe> _parseLatamRecipesIsolate(String rawJson) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! List) return const [];

  final parsed = <Recipe>[];
  final seenIds = <String>{};
  for (final item in decoded.whereType<Map<String, dynamic>>()) {
    final recipe = Recipe.fromJson(item);
    if (recipe.id.isNotEmpty &&
        recipe.title.isNotEmpty &&
        recipe.ingredients.isNotEmpty &&
        recipe.instructions.length >= 3 &&
        seenIds.add(recipe.id)) {
      parsed.add(recipe);
    }
  }
  return parsed;
}

/// Lazy-loaded in-memory catalog backed by `assets/recipes/latam_recipes.json`.
/// Loads the JSON asset at most once and provides fast accent-insensitive search
/// across titles, descriptions, regions, and ingredients.
class LatamRecipeCatalog {
  LatamRecipeCatalog({
    this.bundle,
    List<Recipe>? preloadedRecipes,
    this.assetPath = 'assets/recipes/latam_recipes.json',
  }) : _cached = preloadedRecipes != null
           ? List<Recipe>.unmodifiable(preloadedRecipes)
           : null;

  final AssetBundle? bundle;
  final String assetPath;

  List<Recipe>? _cached;
  Future<List<Recipe>>? _loadingFuture;

  /// Loads and caches all recipes from the bundled JSON asset once.
  Future<List<Recipe>> loadAll() {
    if (_cached != null) return Future.value(_cached!);
    return _loadingFuture ??= _loadInternal();
  }

  Future<List<Recipe>> _loadInternal() async {
    try {
      final raw = await (bundle ?? rootBundle).loadString(assetPath);
      final parsed = await compute(_parseLatamRecipesIsolate, raw);
      _cached = List<Recipe>.unmodifiable(parsed);
      return _cached!;
    } catch (_) {
      _cached = const [];
      return _cached!;
    } finally {
      _loadingFuture = null;
    }
  }

  Future<Recipe?> getById(String id) async {
    final all = await loadAll();
    for (final recipe in all) {
      if (recipe.id == id) return recipe;
    }
    return null;
  }

  /// Searches the Latam catalog ignoring accents and letter case across title,
  /// description, region, category, diets, and ingredients.
  Future<List<Recipe>> search({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int limit = 24,
  }) async {
    final all = await loadAll();
    if (all.isEmpty) return const [];

    final normalizedQuery = TextNormalizer.normalize(query ?? '');
    final queryTokens = normalizedQuery.isEmpty
        ? const <String>[]
        : normalizedQuery.split(' ').where((t) => t.isNotEmpty).toList();
    final pantry = pantryIngredients ?? const <String>[];
    final requiredDiets = dietTags ?? const <String>{};

    final scored = <({Recipe recipe, int score})>[];

    for (final recipe in all) {
      if (!matchesMealCategory(recipe, category)) continue;
      if (requiredDiets.isNotEmpty &&
          !requiredDiets.every((tag) => recipe.dietTags.contains(tag))) {
        continue;
      }

      var relevance = 0;

      if (normalizedQuery.isNotEmpty) {
        final normTitle = TextNormalizer.normalize(recipe.title);
        final normDesc = TextNormalizer.normalize(recipe.description);
        final normRegion = TextNormalizer.normalize(recipe.region ?? '');
        final normCategory = TextNormalizer.normalize(recipe.category);
        final normIngredients = recipe.ingredients
            .map((i) => TextNormalizer.normalize(i.name))
            .toList();

        var queryMatched = false;
        if (normTitle.contains(normalizedQuery)) {
          relevance += 100;
          queryMatched = true;
        } else if (normRegion.contains(normalizedQuery)) {
          relevance += 70;
          queryMatched = true;
        } else if (normIngredients.any((i) => i.contains(normalizedQuery))) {
          relevance += 60;
          queryMatched = true;
        } else if (normDesc.contains(normalizedQuery) ||
            normCategory.contains(normalizedQuery)) {
          relevance += 35;
          queryMatched = true;
        } else if (queryTokens.length > 1) {
          final allTokensMatch = queryTokens.every(
            (token) =>
                normTitle.contains(token) ||
                normRegion.contains(token) ||
                normDesc.contains(token) ||
                normIngredients.any((i) => i.contains(token)),
          );
          if (allTokensMatch) {
            relevance += 50;
            queryMatched = true;
          }
        }

        if (!queryMatched) continue;
      }

      final pantryMatches = pantry.isNotEmpty
          ? countRecipePantryMatches(recipe, pantry)
          : 0;

      // When browsing by pantry only (no text query, no specific category, no diet filter),
      // require at least one pantry ingredient match.
      if (normalizedQuery.isEmpty &&
          (category == null || category == 'Todas') &&
          requiredDiets.isEmpty &&
          pantry.isNotEmpty &&
          pantryMatches == 0) {
        continue;
      }

      relevance += pantryMatches * 25;
      scored.add((recipe: recipe, score: relevance));
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.recipe.totalTimeMinutes.compareTo(b.recipe.totalTimeMinutes);
    });

    return scored.take(limit).map((e) => e.recipe).toList();
  }

  /// Returns a balanced, varied selection combining Colombian and other Latam recipes.
  Future<List<Recipe>> getVariedRecipes({
    int limit = 10,
    Random? random,
  }) async {
    final all = await loadAll();
    if (all.isEmpty) return const [];

    final rng = random ?? Random();
    final colombian = <Recipe>[];
    final otherLatam = <Recipe>[];

    for (final recipe in all) {
      final normRegion = TextNormalizer.normalize(recipe.region ?? '');
      if (normRegion == 'colombia') {
        colombian.add(recipe);
      } else {
        otherLatam.add(recipe);
      }
    }

    colombian.shuffle(rng);
    otherLatam.shuffle(rng);

    final result = <Recipe>[];
    var ci = 0;
    var li = 0;
    while (result.length < limit &&
        (ci < colombian.length || li < otherLatam.length)) {
      if (ci < colombian.length) {
        result.add(colombian[ci++]);
      }
      if (result.length < limit && li < otherLatam.length) {
        result.add(otherLatam[li++]);
      }
    }
    return result;
  }

  /// Shared meal-type matcher mapping singular/plural categories and `Postres` <-> `Dulce`.
  static bool matchesMealCategory(Recipe recipe, String? category) {
    if (category == null || category.isEmpty || category == 'Todas') {
      return true;
    }
    final recCat = TextNormalizer.normalize(recipe.category);
    final target = TextNormalizer.normalize(category);

    return switch (target) {
      'desayuno' || 'desayunos' =>
        recCat == 'desayuno' || recCat == 'desayunos',
      'almuerzo' || 'almuerzos' =>
        recCat == 'almuerzo' || recCat == 'almuerzos',
      'cena' || 'cenas' => recCat == 'cena' || recCat == 'cenas',
      'dulce' || 'postres' || 'postre' =>
        recCat == 'dulce' || recCat == 'postres' || recCat == 'postre',
      'rapidas' => recipe.totalTimeMinutes <= 25,
      _ => recCat == target,
    };
  }
}
