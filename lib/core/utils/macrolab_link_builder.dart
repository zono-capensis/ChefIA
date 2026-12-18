import '../models/models.dart';
import '../services/unit_converter_service.dart';

/// Builds the `macrolab://add-food?...` Deep Link URI using the exact nutritional values
/// currently displayed to the user (either per serving or per 100 g).
Uri buildMacroLabDeepLinkUri({
  required Recipe recipe,
  required NutritionInfo displayedNutrition,
  required bool isPer100g,
  required int activeServings,
  UnitConverterService converter = const UnitConverterService(),
}) {
  final String servingLabel;
  final int weightGrams;

  if (isPer100g) {
    servingLabel = '100 g';
    weightGrams = 100;
  } else {
    final totalWeight = recipe.resolveTotalWeight(converter: converter).grams;
    final baseServings = recipe.servings > 0 ? recipe.servings : 1;
    weightGrams = (totalWeight / baseServings).round().clamp(1, 5000);
    servingLabel = activeServings == baseServings
        ? '1 porción'
        : '1 porción (de $activeServings)';
  }

  String fmtDouble(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1);
  }

  return Uri(
    scheme: 'macrolab',
    host: 'add-food',
    queryParameters: {
      'name': recipe.title,
      'calories': displayedNutrition.calories.toString(),
      'protein': fmtDouble(displayedNutrition.proteinG),
      'carbs': fmtDouble(displayedNutrition.carbsG),
      'fat': fmtDouble(displayedNutrition.fatG),
      'serving': servingLabel,
      'weight': weightGrams.toString(),
    },
  );
}
