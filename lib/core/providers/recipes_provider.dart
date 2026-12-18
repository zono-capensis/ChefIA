import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_recipes.dart';
import '../models/models.dart';
import '../services/local_storage_service.dart';
import '../services/unit_converter_service.dart';

/// Shared offline unit converter service.
final unitConverterProvider = Provider<UnitConverterService>(
  (ref) => const UnitConverterService(),
);

/// In-memory cache of remote recipes fetched during the current session so
/// RecipeDetailScreen can open them immediately without an extra network call.
class RemoteRecipesCacheNotifier extends Notifier<Map<String, Recipe>> {
  @override
  Map<String, Recipe> build() => const {};

  void putAll(Iterable<Recipe> recipes) {
    final next = Map<String, Recipe>.from(state);
    for (final recipe in recipes) {
      next[recipe.id] = recipe;
    }
    state = Map<String, Recipe>.unmodifiable(next);
  }
}

final remoteRecipesCacheProvider =
    NotifierProvider<RemoteRecipesCacheNotifier, Map<String, Recipe>>(
      RemoteRecipesCacheNotifier.new,
    );

/// Holds all local recipes (persisted custom/imported/saved online recipes + built-in catalog).
class RecipesNotifier extends Notifier<List<Recipe>> {
  static final Set<String> _builtInIds = mockRecipes.map((r) => r.id).toSet();

  @override
  List<Recipe> build() {
    final storage = ref.watch(localStorageServiceProvider);
    final customRecipes = storage.loadCustomRecipes();
    final customIds = customRecipes.map((r) => r.id).toSet();
    final builtInRemaining = mockRecipes
        .where((r) => !customIds.contains(r.id))
        .toList();
    return List<Recipe>.unmodifiable([...customRecipes, ...builtInRemaining]);
  }

  /// Prepends a newly imported, created, or saved online recipe and persists it locally.
  void addRecipe(Recipe recipe) {
    final withoutDuplicate = state
        .where((item) => item.id != recipe.id)
        .toList();
    final updated = [recipe, ...withoutDuplicate];
    state = List<Recipe>.unmodifiable(updated);

    final customOnly = updated
        .where((item) => !_builtInIds.contains(item.id))
        .toList();
    ref.read(localStorageServiceProvider).saveCustomRecipes(customOnly);
  }
}

final recipesProvider = NotifierProvider<RecipesNotifier, List<Recipe>>(
  RecipesNotifier.new,
);

/// Holds the set of saved/favorite recipe IDs persisted locally.
class SavedRecipeIdsNotifier extends Notifier<Set<String>> {
  static const Set<String> _defaultFavorites = {
    'tacos-al-pastor-caseros',
    'avena-nocturna-mango-chia',
  };

  @override
  Set<String> build() {
    final storage = ref.watch(localStorageServiceProvider);
    return storage.loadSavedRecipeIds() ?? _defaultFavorites;
  }

  void toggle(String recipeId) {
    final next = Set<String>.from(state);
    if (!next.add(recipeId)) {
      next.remove(recipeId);
    }
    state = next;
    ref.read(localStorageServiceProvider).saveSavedRecipeIds(next);
  }

  /// Toggles saving a [Recipe], automatically persisting remote recipes locally
  /// so they remain available offline in Mis Recetas.
  void toggleRecipe(Recipe recipe) {
    final isCurrentlySaved = state.contains(recipe.id);
    if (!isCurrentlySaved) {
      final localRecipes = ref.read(recipesProvider);
      final alreadyStoredLocally = localRecipes.any((r) => r.id == recipe.id);
      if (!alreadyStoredLocally) {
        ref.read(recipesProvider.notifier).addRecipe(recipe);
      }
      save(recipe.id);
    } else {
      toggle(recipe.id);
    }
  }

  void save(String recipeId) {
    if (state.contains(recipeId)) return;
    final next = {...state, recipeId};
    state = next;
    ref.read(localStorageServiceProvider).saveSavedRecipeIds(next);
  }
}

final savedRecipeIdsProvider =
    NotifierProvider<SavedRecipeIdsNotifier, Set<String>>(
      SavedRecipeIdsNotifier.new,
    );

/// Derived list of saved recipes preserving catalog order.
final savedRecipesProvider = Provider<List<Recipe>>((ref) {
  final allRecipes = ref.watch(recipesProvider);
  final savedIds = ref.watch(savedRecipeIdsProvider);
  return allRecipes.where((r) => savedIds.contains(r.id)).toList();
});

/// Finds a recipe by ID across persisted local recipes and the online session cache.
final recipeByIdProvider = Provider.family<Recipe?, String>((ref, id) {
  final localRecipes = ref.watch(recipesProvider);
  for (final recipe in localRecipes) {
    if (recipe.id == id) return recipe;
  }
  final remoteCache = ref.watch(remoteRecipesCacheProvider);
  return remoteCache[id];
});
