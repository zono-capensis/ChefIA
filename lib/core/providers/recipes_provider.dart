import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_recipes.dart';
import '../models/models.dart';
import '../services/local_storage_service.dart';
import '../services/unit_converter_service.dart';

/// Shared offline unit converter service.
final unitConverterProvider = Provider<UnitConverterService>(
  (ref) => const UnitConverterService(),
);

/// Holds all recipes (persisted custom/imported recipes + built-in catalog).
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

  /// Prepends a newly imported or created recipe and persists it locally.
  void addRecipe(Recipe recipe) {
    final withoutDuplicate = state.where((item) => item.id != recipe.id).toList();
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

/// Finds a recipe by ID across the catalog and persisted custom recipes.
final recipeByIdProvider = Provider.family<Recipe?, String>((ref, id) {
  final allRecipes = ref.watch(recipesProvider);
  for (final recipe in allRecipes) {
    if (recipe.id == id) return recipe;
  }
  return null;
});
