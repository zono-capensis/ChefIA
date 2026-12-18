import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/utils/text_normalizer.dart';
import '../explore/data/recipe_api_mapper.dart';

/// Quick-pick staple ingredients shown in Mi Despensa (display label in Spanish).
const List<String> commonPantryStaples = [
  'Pollo',
  'Arroz',
  'Huevo',
  'Leche',
  'Harina',
  'Tomate',
  'Cebolla',
  'Ajo',
  'Papa',
  'Pasta',
  'Avena',
  'Banano',
  'Aguacate',
  'Limón',
  'Queso',
  'Mantequilla',
  'Aceite de oliva',
  'Miel',
  'Yogur',
  'Salmón',
  'Garbanzos',
  'Quinoa',
  'Champiñones',
  'Cerdo',
];

const Map<String, String> _accentedDisplayLabels = {
  'limon': 'Limón',
  'salmon': 'Salmón',
  'champinones': 'Champiñones',
  'azucar': 'Azúcar',
  'azucar glass': 'Azúcar glass',
  'atun': 'Atún',
  'pina': 'Piña',
  'pimenton': 'Pimentón',
  'jamon': 'Jamón',
  'maiz': 'Maíz',
  'brocoli': 'Brócoli',
  'esparragos': 'Espárragos',
  'arandanos': 'Arándanos',
  'sesamo': 'Sésamo',
};

/// Formats a normalized pantry token for clean Spanish presentation.
String formatPantryItemLabel(String normalizedItem) {
  final accented = _accentedDisplayLabels[normalizedItem];
  if (accented != null) return accented;
  return TextNormalizer.formatDisplayLabel(normalizedItem);
}

/// Checks if a single recipe ingredient is matched by any item in [pantryItems]
/// (supports both Spanish and English culinary equivalents for remote APIs).
bool isIngredientInPantry(String ingredientName, List<String> pantryItems) {
  if (pantryItems.isEmpty) return false;
  return pantryItems.any((pantryItem) {
    if (TextNormalizer.ingredientMatchesPantryItem(
      ingredientName: ingredientName,
      pantryItem: pantryItem,
    )) {
      return true;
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
    state = List<String>.unmodifiable(next);
    ref.read(localStorageServiceProvider).savePantryItems(next);
    return true;
  }

  void removeItem(String rawItem) {
    final normalized = TextNormalizer.normalize(rawItem);
    if (!state.contains(normalized)) return;
    final next = state.where((item) => item != normalized).toList();
    state = List<String>.unmodifiable(next);
    ref.read(localStorageServiceProvider).savePantryItems(next);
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

  void clearAll() {
    if (state.isEmpty) return;
    state = const [];
    ref.read(localStorageServiceProvider).savePantryItems(const []);
  }
}

final pantryProvider = NotifierProvider<PantryNotifier, List<String>>(
  PantryNotifier.new,
);
