import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/utils/text_normalizer.dart';
import '../explore/data/recipe_api_mapper.dart';
import 'pantry_catalog.dart';

/// Synonyms in Spanish so catalog variants (e.g. "quinua" / "quinoa", "pimenton paprika" / "paprika")
/// match recipe ingredient names accurately.
const Map<String, List<String>> _spanishAliases = {
  'quinua': ['quinoa'],
  'quinoa': ['quinua'],
  'pimenton paprika': ['paprika', 'pimenton ahumado'],
  'carne de res': ['carne', 'res', 'lomo'],
  'platano': ['banano'],
  'banano': ['platano'],
};

/// Formats a normalized pantry token for clean Spanish presentation.
String formatPantryItemLabel(String normalizedItem) =>
    pantryLabelFor(normalizedItem);

/// Checks if a single recipe ingredient is matched by any item in [pantryItems]
/// (supports Spanish aliases and English culinary equivalents for remote APIs).
bool isIngredientInPantry(String ingredientName, List<String> pantryItems) {
  if (pantryItems.isEmpty) return false;
  return pantryItems.any((pantryItem) {
    if (TextNormalizer.ingredientMatchesPantryItem(
      ingredientName: ingredientName,
      pantryItem: pantryItem,
    )) {
      return true;
    }

    final aliases = _spanishAliases[pantryItem];
    if (aliases != null) {
      for (final alias in aliases) {
        if (TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: ingredientName,
          pantryItem: alias,
        )) {
          return true;
        }
      }
    }

    final englishEquivalent = RecipeApiMapper.spanishToEnglishTerms[pantryItem];
    if (englishEquivalent != null &&
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: ingredientName,
          pantryItem: englishEquivalent,
        )) {
      return true;
    }
    return false;
  });
}

/// Returns how many ingredients in [recipe] the user already has in [pantryItems].
int countRecipePantryMatches(Recipe recipe, List<String> pantryItems) {
  if (pantryItems.isEmpty) return 0;
  var count = 0;
  for (final ingredient in recipe.ingredients) {
    if (isIngredientInPantry(ingredient.name, pantryItems)) {
      count += 1;
    }
  }
  return count;
}

/// Persisted list of normalized pantry ingredient names (`List<String>`).
class PantryNotifier extends Notifier<List<String>> {
  @override
  List<String> build() {
    final storage = ref.watch(localStorageServiceProvider);
    final loaded = storage.loadPantryItems();
    final normalized = <String>[];
    for (final raw in loaded) {
      final clean = TextNormalizer.normalize(raw);
      if (clean.isNotEmpty && !normalized.contains(clean)) {
        normalized.add(clean);
      }
    }
    return List<String>.unmodifiable(normalized);
  }

  /// Adds an ingredient if not already present. Returns `true` if added.
  bool addItem(String rawItem) {
    final normalized = TextNormalizer.normalize(rawItem);
    if (normalized.isEmpty || state.contains(normalized)) {
      return false;
    }
    final next = [normalized, ...state];
    _persist(next);
    return true;
  }

  void removeItem(String rawItem) {
    final normalized = TextNormalizer.normalize(rawItem);
    if (!state.contains(normalized)) return;
    final next = state.where((item) => item != normalized).toList();
    _persist(next);
  }

  void toggleItem(String rawItem) {
    final normalized = TextNormalizer.normalize(rawItem);
    if (normalized.isEmpty) return;
    if (state.contains(normalized)) {
      removeItem(normalized);
    } else {
      addItem(normalized);
    }
  }

  /// Adds all given ingredients in a single persisted update (used by "Marcar todas").
  void addAll(Iterable<String> rawItems) {
    final next = List<String>.from(state);
    var changed = false;
    for (final raw in rawItems) {
      final normalized = TextNormalizer.normalize(raw);
      if (normalized.isNotEmpty && !next.contains(normalized)) {
        next.add(normalized);
        changed = true;
      }
    }
    if (!changed) return;
    _persist(next);
  }

  /// Removes all given ingredients in a single persisted update (used by "Desmarcar todas").
  void removeAll(Iterable<String> rawItems) {
    final toRemove = rawItems
        .map(TextNormalizer.normalize)
        .where((item) => item.isNotEmpty)
        .toSet();
    if (toRemove.isEmpty) return;
    final next = state.where((item) => !toRemove.contains(item)).toList();
    if (next.length == state.length) return;
    _persist(next);
  }

  void clearAll() {
    if (state.isEmpty) return;
    _persist(const []);
  }

  void _persist(List<String> next) {
    state = List<String>.unmodifiable(next);
    ref.read(localStorageServiceProvider).savePantryItems(next);
  }
}

final pantryProvider = NotifierProvider<PantryNotifier, List<String>>(
  PantryNotifier.new,
);
