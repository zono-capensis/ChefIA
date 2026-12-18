import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/utils/text_normalizer.dart';
import '../pantry/pantry_provider.dart';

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

/// Pairing of a recipe with how many of its ingredients match Mi Despensa.
class ExploreRecipeSuggestion {
  const ExploreRecipeSuggestion({
    required this.recipe,
    required this.pantryMatchCount,
  });

  final Recipe recipe;
  final int pantryMatchCount;
}

/// Filtered and ranked recipes for Explorar:
/// - If Mi Despensa is NOT empty: matching recipes come first (descending by match count).
/// - If Mi Despensa IS empty: recipes are returned in a random shuffled order.
final exploreSuggestionsProvider = Provider<List<ExploreRecipeSuggestion>>((
  ref,
) {
  final recipes = ref.watch(recipesProvider);
  final filter = ref.watch(exploreFilterProvider);
  final pantryItems = ref.watch(pantryProvider);
  final shuffleSeed = ref.watch(exploreShuffleSeedProvider);
  final normalizedQuery = TextNormalizer.normalize(filter.query);

  final filtered = recipes.where((recipe) {
    final matchesCategory = switch (filter.selectedCategory) {
      'Todas' => true,
      'Rápidas' => recipe.totalTimeMinutes <= 25,
      _ => recipe.category == filter.selectedCategory,
    };

    if (!matchesCategory) return false;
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
    final matchesIngredient = recipe.ingredients.any(
      (i) => TextNormalizer.normalize(i.name).contains(normalizedQuery),
    );
    final matchesPlatform = TextNormalizer.normalize(
      recipe.sourcePlatform.label,
    ).contains(normalizedQuery);

    return matchesTitle ||
        matchesDescription ||
        matchesCategoryText ||
        matchesIngredient ||
        matchesPlatform;
  }).toList();

  if (pantryItems.isEmpty) {
    final shuffled = List<Recipe>.from(filtered)..shuffle(Random(shuffleSeed));
    return shuffled
        .map(
          (recipe) => ExploreRecipeSuggestion(
            recipe: recipe,
            pantryMatchCount: 0,
          ),
        )
        .toList();
  }

  final suggestions = filtered
      .map(
        (recipe) => ExploreRecipeSuggestion(
          recipe: recipe,
          pantryMatchCount: countRecipePantryMatches(recipe, pantryItems),
        ),
      )
      .toList();

  suggestions.sort((a, b) {
    final byMatches = b.pantryMatchCount.compareTo(a.pantryMatchCount);
    if (byMatches != 0) return byMatches;
    return a.recipe.totalTimeMinutes.compareTo(b.recipe.totalTimeMinutes);
  });

  return suggestions;
});
