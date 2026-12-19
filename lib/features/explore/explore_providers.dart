import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/gemini_key_provider.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/deep_link_handler.dart';
import '../../core/utils/text_normalizer.dart';
import '../importer/data/recipe_import_service.dart';
import '../importer/importer_providers.dart';
import '../pantry/pantry_provider.dart';
import 'data/latam_recipe_catalog.dart';
import 'data/recipe_api_mapper.dart';
import 'data/recipe_search_repository.dart';
import 'data/remote_recipe_repository.dart';

/// Singleton lazy-loaded catalog for `assets/recipes/latam_recipes.json`.
final latamRecipeCatalogProvider = Provider<LatamRecipeCatalog>(
  (ref) => LatamRecipeCatalog(),
);

/// Repository provider for hybrid recipe search (Latam 200-recipe JSON + Spoonacular + TheMealDB).
final recipeSearchRepositoryProvider = Provider<RecipeSearchRepository>((ref) {
  final converter = ref.watch(unitConverterProvider);
  final latamCatalog = ref.watch(latamRecipeCatalogProvider);
  return RemoteRecipeRepository(
    mapper: RecipeApiMapper(converter: converter),
    latamCatalog: latamCatalog,
  );
});

/// Contextual metadata displayed when ChefIA is opened via a FormLab post-workout deep link.
class PostWorkoutContext {
  const PostWorkoutContext({this.kcalBurned});

  final int? kcalBurned;

  String get bannerLabel {
    if (kcalBurned != null && kcalBurned! > 0) {
      return 'Post-entreno: ~$kcalBurned kcal quemadas';
    }
    return 'Post-entreno: recetas recomendadas para recuperarte';
  }
}

class ExploreFilterState {
  const ExploreFilterState({
    this.query = '',
    this.selectedCategory = 'Todas',
    this.selectedDiets = const {},
    this.postWorkoutContext,
  });

  final String query;
  final String selectedCategory;
  final Set<String> selectedDiets;
  final PostWorkoutContext? postWorkoutContext;

  ExploreFilterState copyWith({
    String? query,
    String? selectedCategory,
    Set<String>? selectedDiets,
    PostWorkoutContext? postWorkoutContext,
    bool clearPostWorkoutContext = false,
  }) {
    return ExploreFilterState(
      query: query ?? this.query,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      selectedDiets: selectedDiets ?? this.selectedDiets,
      postWorkoutContext: clearPostWorkoutContext
          ? null
          : (postWorkoutContext ?? this.postWorkoutContext),
    );
  }
}

class ExploreFilterNotifier extends Notifier<ExploreFilterState> {
  @override
  ExploreFilterState build() => const ExploreFilterState();

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  void setCategory(String category) {
    state = state.copyWith(selectedCategory: category);
  }

  void toggleDiet(String dietKey) {
    final next = Set<String>.from(state.selectedDiets);
    if (!next.add(dietKey)) {
      next.remove(dietKey);
    }
    state = state.copyWith(selectedDiets: Set<String>.unmodifiable(next));
  }

  /// Clears text & meal-type filters and selects a single diet (used from Adapt fallback).
  void filterBySingleDiet(String dietKey) {
    state = ExploreFilterState(
      query: '',
      selectedCategory: 'Todas',
      selectedDiets: {dietKey},
    );
  }

  /// Applies diet filter and optional post-workout context received from a FormLab deep link.
  void applyFormLabDeepLink(FormLabRecipesDeepLink link) {
    final dietKey = link.resolvedDietTagKey;
    state = ExploreFilterState(
      query: '',
      selectedCategory: 'Todas',
      selectedDiets: dietKey != null ? {dietKey} : const {},
      postWorkoutContext: link.postWorkout
          ? PostWorkoutContext(kcalBurned: link.kcalBurned)
          : null,
    );
  }

  void clearPostWorkoutContext() {
    state = state.copyWith(clearPostWorkoutContext: true);
  }

  void reset() {
    state = const ExploreFilterState();
  }
}

final exploreFilterProvider =
    NotifierProvider<ExploreFilterNotifier, ExploreFilterState>(
      ExploreFilterNotifier.new,
    );

/// Holds the random seed used when Mi Despensa is empty so order stays stable
/// across rebuilds until the user taps "Mezclar".
class ExploreShuffleSeedNotifier extends Notifier<int> {
  final Random _random = Random();

  @override
  int build() => _random.nextInt(1 << 30);

  void reshuffle() {
    var next = _random.nextInt(1 << 30);
    if (next == state) {
      next = (next + 1) & 0x3fffffff;
    }
    state = next;
  }
}

final exploreShuffleSeedProvider =
    NotifierProvider<ExploreShuffleSeedNotifier, int>(
      ExploreShuffleSeedNotifier.new,
    );

/// Async UI state for remote recipe discovery, debounced search, and ChefIA AI generation fallback.
class ExploreRemoteState {
  const ExploreRemoteState({
    this.recipes = const [],
    this.isLoading = false,
    this.errorMessage,
    this.isNetworkError = false,
    this.hasFetchedOnce = false,
    this.isGeneratingAi = false,
    this.generateError,
    this.isGenerateAuthError = false,
  });

  final List<Recipe> recipes;
  final bool isLoading;
  final String? errorMessage;
  final bool isNetworkError;
  final bool hasFetchedOnce;
  final bool isGeneratingAi;
  final String? generateError;
  final bool isGenerateAuthError;

  ExploreRemoteState copyWith({
    List<Recipe>? recipes,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    bool? isNetworkError,
    bool? hasFetchedOnce,
    bool? isGeneratingAi,
    String? generateError,
    bool clearGenerateError = false,
    bool? isGenerateAuthError,
  }) {
    return ExploreRemoteState(
      recipes: recipes ?? this.recipes,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isNetworkError: isNetworkError ?? this.isNetworkError,
      hasFetchedOnce: hasFetchedOnce ?? this.hasFetchedOnce,
      isGeneratingAi: isGeneratingAi ?? this.isGeneratingAi,
      generateError: clearGenerateError
          ? null
          : (generateError ?? this.generateError),
      isGenerateAuthError: clearGenerateError
          ? false
          : (isGenerateAuthError ?? this.isGenerateAuthError),
    );
  }
}

class ExploreRemoteNotifier extends Notifier<ExploreRemoteState> {
  static const Duration searchDebounceDuration = Duration(milliseconds: 500);

  Timer? _debounceTimer;
  int _activeRequestId = 0;
  bool _disposed = false;

  @override
  ExploreRemoteState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _debounceTimer?.cancel();
    });
    return const ExploreRemoteState();
  }

  /// Triggers an initial remote load once if nothing has been fetched yet.
  void loadInitialIfNeeded() {
    if (state.hasFetchedOnce || state.isLoading) return;
    fetchNow();
  }

  /// Debounces remote search by 500ms while the user types in the search bar.
  void scheduleDebouncedSearch() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(searchDebounceDuration, fetchNow);
  }

  /// Immediately fetches remote recipes matching the current filters & pantry.
  Future<void> fetchNow() async {
    _debounceTimer?.cancel();
    if (_disposed) return;

    final requestId = ++_activeRequestId;
    final filter = ref.read(exploreFilterProvider);
    final pantryItems = ref.read(pantryProvider);
    final repository = ref.read(recipeSearchRepositoryProvider);

    final trimmedQuery = filter.query.trim();
    final selectedCategory = filter.selectedCategory;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearGenerateError: true,
      isNetworkError: false,
    );

    try {
      final List<Recipe> fetched;
      if (trimmedQuery.isEmpty &&
          selectedCategory == 'Todas' &&
          filter.selectedDiets.isEmpty &&
          pantryItems.isEmpty) {
        fetched = await repository.getRandomRecipes(limit: 14);
      } else {
        fetched = await repository.searchRecipes(
          query: trimmedQuery.isEmpty ? null : trimmedQuery,
          category: selectedCategory == 'Todas' ? null : selectedCategory,
          dietTags: filter.selectedDiets.isEmpty ? null : filter.selectedDiets,
          pantryIngredients: pantryItems.isEmpty ? null : pantryItems,
        );
      }

      if (_disposed || requestId != _activeRequestId) return;

      ref.read(remoteRecipesCacheProvider.notifier).putAll(fetched);
      state = state.copyWith(
        recipes: List<Recipe>.unmodifiable(fetched),
        isLoading: false,
        clearError: true,
        isNetworkError: false,
        hasFetchedOnce: true,
      );
    } on RecipeSearchException catch (error) {
      if (_disposed || requestId != _activeRequestId) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: error.message,
        isNetworkError: error.isNetworkError,
        hasFetchedOnce: true,
      );
    } catch (_) {
      if (_disposed || requestId != _activeRequestId) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage:
            'No pudimos conectar con el buscador en línea. Mostrando tus recetas locales.',
        isNetworkError: true,
        hasFetchedOnce: true,
      );
    }
  }

  /// Generates a complete Spanish recipe via ChefIA backend (`POST /generate`)
  /// when external recipe APIs return no matches for a dish or ingredient.
  Future<Recipe?> generateRecipeForQuery(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.length < 2 || state.isGeneratingAi || _disposed) return null;

    final userApiKey = await ref
        .read(geminiApiKeyProvider.notifier)
        .ensureLoaded();
    if (_disposed) return null;
    if (userApiKey == null || userApiKey.isEmpty) {
      state = state.copyWith(
        isGeneratingAi: false,
        generateError: RecipeImportService.missingApiKeyMessage,
        isGenerateAuthError: true,
      );
      return null;
    }

    state = state.copyWith(
      isGeneratingAi: true,
      clearGenerateError: true,
    );

    final baseUrl = ref.read(settingsProvider).importApiBaseUrl;
    final pantryItems = ref.read(pantryProvider);
    final importService = ref.read(recipeImportServiceProvider);

    try {
      final generated = await importService.generateRecipe(
        baseUrl: baseUrl,
        query: trimmed,
        pantryIngredients: pantryItems,
      );
      if (_disposed) return null;

      ref.read(remoteRecipesCacheProvider.notifier).putAll([generated]);
      final withoutDup = state.recipes
          .where((item) => item.id != generated.id)
          .toList();
      state = state.copyWith(
        recipes: List<Recipe>.unmodifiable([generated, ...withoutDup]),
        isGeneratingAi: false,
        clearGenerateError: true,
      );
      return generated;
    } on RecipeImportException catch (error) {
      if (_disposed) return null;
      state = state.copyWith(
        isGeneratingAi: false,
        generateError: error.message,
        isGenerateAuthError: error.isAuthError,
      );
      return null;
    } catch (_) {
      if (_disposed) return null;
      state = state.copyWith(
        isGeneratingAi: false,
        generateError:
            'No pudimos generar la receta con ChefIA en este momento. Verifica tu servidor en Ajustes.',
        isGenerateAuthError: false,
      );
      return null;
    }
  }
}

final exploreRemoteProvider =
    NotifierProvider<ExploreRemoteNotifier, ExploreRemoteState>(
      ExploreRemoteNotifier.new,
    );

/// Pairing of a recipe with how many of its ingredients match Mi Despensa.
class ExploreRecipeSuggestion {
  const ExploreRecipeSuggestion({
    required this.recipe,
    required this.pantryMatchCount,
  });

  final Recipe recipe;
  final int pantryMatchCount;
}

/// Structured sections rendered by [ExploreScreen].
class ExploreRecipeSections {
  const ExploreRecipeSections({
    required this.pantryMatching,
    required this.otherRecipes,
    required this.hasPantryItems,
  });

  /// Recipes with at least 1 ingredient matching Mi Despensa (descending by match count).
  final List<ExploreRecipeSuggestion> pantryMatching;

  /// Remaining recipes (0 pantry matches), or all shuffled recipes when pantry is empty.
  final List<ExploreRecipeSuggestion> otherRecipes;

  final bool hasPantryItems;

  int get totalCount => pantryMatching.length + otherRecipes.length;
  bool get isEmpty => totalCount == 0;
}

/// Combines local + remote recipes and groups them cleanly according to Mi Despensa:
/// - If Mi Despensa is NOT empty: separates into "Con tus ingredientes" (>= 1 match,
///   descending) and "Otras recetas para descubrir" (0 matches).
/// - If Mi Despensa IS empty: returns all matching recipes in random shuffled order.
final exploreSectionsProvider = Provider<ExploreRecipeSections>((ref) {
  final localRecipes = ref.watch(recipesProvider);
  final remoteState = ref.watch(exploreRemoteProvider);
  final filter = ref.watch(exploreFilterProvider);
  final pantryItems = ref.watch(pantryProvider);
  final shuffleSeed = ref.watch(exploreShuffleSeedProvider);
  final normalizedQuery = TextNormalizer.normalize(filter.query);

  bool matchesCategory(Recipe recipe) {
    return LatamRecipeCatalog.matchesMealCategory(
      recipe,
      filter.selectedCategory,
    );
  }

  bool matchesDiets(Recipe recipe) {
    if (filter.selectedDiets.isEmpty) return true;
    return filter.selectedDiets.every((tag) => recipe.dietTags.contains(tag));
  }

  bool matchesLocalQuery(Recipe recipe) {
    if (normalizedQuery.isEmpty) return true;
    final matchesTitle = TextNormalizer.normalize(
      recipe.title,
    ).contains(normalizedQuery);
    final matchesDescription = TextNormalizer.normalize(
      recipe.description,
    ).contains(normalizedQuery);
    final matchesCategoryText = TextNormalizer.normalize(
      recipe.category,
    ).contains(normalizedQuery);
    final matchesRegion = TextNormalizer.normalize(
      recipe.region ?? '',
    ).contains(normalizedQuery);
    final matchesIngredient = recipe.ingredients.any(
      (i) => TextNormalizer.normalize(i.name).contains(normalizedQuery),
    );
    final matchesPlatform = TextNormalizer.normalize(
      recipe.sourcePlatform.label,
    ).contains(normalizedQuery);

    return matchesTitle ||
        matchesDescription ||
        matchesCategoryText ||
        matchesRegion ||
        matchesIngredient ||
        matchesPlatform;
  }

  final combined = <Recipe>[];
  final seenIds = <String>{};

  for (final recipe in localRecipes) {
    if (matchesCategory(recipe) &&
        matchesDiets(recipe) &&
        matchesLocalQuery(recipe)) {
      if (seenIds.add(recipe.id)) {
        combined.add(recipe);
      }
    }
  }

  // Remote/Latam catalog results were fetched for the active filters; enforce diet & category
  // alignment and deduplicate against local/saved recipes.
  for (final recipe in remoteState.recipes) {
    final passesRemoteCategory =
        filter.selectedCategory == 'Todas' || matchesCategory(recipe);
    if (passesRemoteCategory &&
        matchesDiets(recipe) &&
        seenIds.add(recipe.id)) {
      combined.add(recipe);
    }
  }

  if (pantryItems.isEmpty) {
    final shuffled = List<Recipe>.from(combined)..shuffle(Random(shuffleSeed));
    return ExploreRecipeSections(
      pantryMatching: const [],
      otherRecipes: shuffled
          .map(
            (recipe) => ExploreRecipeSuggestion(
              recipe: recipe,
              pantryMatchCount: 0,
            ),
          )
          .toList(),
      hasPantryItems: false,
    );
  }

  final matching = <ExploreRecipeSuggestion>[];
  final others = <ExploreRecipeSuggestion>[];

  for (final recipe in combined) {
    final count = countRecipePantryMatches(recipe, pantryItems);
    final suggestion = ExploreRecipeSuggestion(
      recipe: recipe,
      pantryMatchCount: count,
    );
    if (count > 0) {
      matching.add(suggestion);
    } else {
      others.add(suggestion);
    }
  }

  matching.sort((a, b) {
    final byMatches = b.pantryMatchCount.compareTo(a.pantryMatchCount);
    if (byMatches != 0) return byMatches;
    return a.recipe.totalTimeMinutes.compareTo(b.recipe.totalTimeMinutes);
  });

  return ExploreRecipeSections(
    pantryMatching: matching,
    otherRecipes: others,
    hasPantryItems: true,
  );
});
