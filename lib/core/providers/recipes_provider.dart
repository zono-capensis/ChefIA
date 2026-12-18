import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_recipes.dart';
import '../models/models.dart';

/// Holds all recipes currently available in memory (seeded with mock recipes).
class RecipesNotifier extends Notifier<List<Recipe>> {
  @override
  List<Recipe> build() => List<Recipe>.unmodifiable(mockRecipes);

  /// Prepends a newly imported or created recipe if its id does not already exist.
  void addRecipe(Recipe recipe) {
    final exists = state.any((item) => item.id == recipe.id);
    if (exists) return;
    state = [recipe, ...state];
  }
}

final recipesProvider = NotifierProvider<RecipesNotifier, List<Recipe>>(
  RecipesNotifier.new,
);

/// Holds the set of saved/favorite recipe IDs in memory for Phase 1.
class SavedRecipeIdsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => {
    'tacos-al-pastor-caseros',
    'avena-nocturna-mango-chia',
  };

  void toggle(String recipeId) {
    final next = Set<String>.from(state);
    if (!next.add(recipeId)) {
      next.remove(recipeId);
    }
    state = next;
  }

  void save(String recipeId) {
    if (state.contains(recipeId)) return;
    state = {...state, recipeId};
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

/// Finds a recipe by ID across the in-memory catalog.
final recipeByIdProvider = Provider.family<Recipe?, String>((ref, id) {
  final allRecipes = ref.watch(recipesProvider);
  for (final recipe in allRecipes) {
    if (recipe.id == id) return recipe;
  }
  return null;
});
