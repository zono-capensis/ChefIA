import '../models/models.dart';
import '../services/unit_converter_service.dart';

/// Formats a [Recipe] into clean plain text suitable for sharing via WhatsApp,
/// email, or social apps, respecting the active servings count and measurement unit.
String formatRecipeForSharing({
  required Recipe recipe,
  required int servings,
  required MeasurementUnit unit,
  UnitConverterService converter = const UnitConverterService(),
}) {
  final buffer = StringBuffer();
  final servingsLabel = servings == 1 ? '1 porción' : '$servings porciones';

  buffer.writeln('🍽️ ${recipe.title}');
  buffer.writeln(
    '👥 $servingsLabel · ⏱️ ${recipe.totalTimeMinutes} min',
  );
  buffer.writeln();
  buffer.writeln('📝 Ingredientes (${unit.label}):');

  for (final ingredient in recipe.ingredients) {
    final qty = converter.formatIngredient(
      ingredient,
      preferredUnit: unit,
      baseServings: recipe.servings,
      targetServings: servings,
    );
    final optionalSuffix = ingredient.optional ? ' (opcional)' : '';
    buffer.writeln('• $qty — ${ingredient.name}$optionalSuffix');
  }

  buffer.writeln();
  buffer.writeln('👨‍🍳 Preparación:');
  for (var i = 0; i < recipe.instructions.length; i++) {
    buffer.writeln('${i + 1}. ${recipe.instructions[i]}');
  }

  buffer.writeln();
  buffer.write('Compartido desde ChefIA');

  return buffer.toString();
}
