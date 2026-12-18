import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';

class ExploreFilterState {
  const ExploreFilterState({
    this.query = '',
    this.selectedCategory = 'Todas',
  });

  final String query;
  final String selectedCategory;

  ExploreFilterState copyWith({
    String? query,
    String? selectedCategory,
  }) {
    return ExploreFilterState(
      query: query ?? this.query,
      selectedCategory: selectedCategory ?? this.selectedCategory,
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

  void reset() {
    state = const ExploreFilterState();
  }
}

final exploreFilterProvider =
    NotifierProvider<ExploreFilterNotifier, ExploreFilterState>(
      ExploreFilterNotifier.new,
    );

final filteredRecipesProvider = Provider<List<Recipe>>((ref) {
  final recipes = ref.watch(recipesProvider);
  final filter = ref.watch(exploreFilterProvider);
  final normalizedQuery = filter.query.trim().toLowerCase();

  return recipes.where((recipe) {
    final matchesCategory = switch (filter.selectedCategory) {
      'Todas' => true,
      'Rápidas' => recipe.totalTimeMinutes <= 25,
      _ => recipe.category == filter.selectedCategory,
    };

    if (!matchesCategory) return false;
    if (normalizedQuery.isEmpty) return true;

    final matchesTitle = recipe.title.toLowerCase().contains(normalizedQuery);
    final matchesDescription = recipe.description.toLowerCase().contains(
      normalizedQuery,
    );
    final matchesCategoryText = recipe.category.toLowerCase().contains(
      normalizedQuery,
    );
    final matchesIngredient = recipe.ingredients.any(
      (i) => i.name.toLowerCase().contains(normalizedQuery),
    );
    final matchesPlatform = recipe.sourcePlatform.label.toLowerCase().contains(
      normalizedQuery,
    );

    return matchesTitle ||
        matchesDescription ||
        matchesCategoryText ||
        matchesIngredient ||
        matchesPlatform;
  }).toList();
});
