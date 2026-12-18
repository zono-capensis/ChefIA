import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/services/unit_converter_service.dart';
import 'package:chef_ia/core/utils/text_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const converter = UnitConverterService();

  group('UnitConverterService', () {
    test('formats common kitchen fractions and mixed numbers', () {
      expect(converter.formatVolumetricAmount(0.25), '1/4');
      expect(converter.formatVolumetricAmount(0.33), '1/3');
      expect(converter.formatVolumetricAmount(0.5), '1/2');
      expect(converter.formatVolumetricAmount(0.66), '2/3');
      expect(converter.formatVolumetricAmount(0.75), '3/4');
      expect(converter.formatVolumetricAmount(1.5), '1 1/2');
      expect(converter.formatVolumetricAmount(2.25), '2 1/4');
    });

    test('rounds metric amounts to 0.5 under 10 and whole numbers at 10+', () {
      expect(converter.formatMetricAmount(2.4), '2.5');
      expect(converter.formatMetricAmount(2.1), '2');
      expect(converter.formatMetricAmount(9.6), '9.5');
      expect(converter.formatMetricAmount(10.4), '10');
      expect(converter.formatMetricAmount(124.7), '125');
    });

    test('scales ingredient amounts accurately in both unit systems', () {
      const ingredient = Ingredient(
        name: 'Avena en hojuelas',
        amount: 1,
        unit: 'taza',
        metricAmount: 90,
        metricUnit: 'g',
      );

      // Base 2 servings -> target 1 serving (0.5x)
      expect(
        converter.formatIngredient(
          ingredient,
          preferredUnit: MeasurementUnit.cups,
          baseServings: 2,
          targetServings: 1,
        ),
        '1/2 taza',
      );
      expect(
        converter.formatIngredient(
          ingredient,
          preferredUnit: MeasurementUnit.metric,
          baseServings: 2,
          targetServings: 1,
        ),
        '45 g',
      );

      // Base 2 servings -> target 3 servings (1.5x)
      expect(
        converter.formatIngredient(
          ingredient,
          preferredUnit: MeasurementUnit.cups,
          baseServings: 2,
          targetServings: 3,
        ),
        '1 1/2 tazas',
      );
      expect(
        converter.formatIngredient(
          ingredient,
          preferredUnit: MeasurementUnit.metric,
          baseServings: 2,
          targetServings: 3,
        ),
        '135 g',
      );
    });

    test('uses density dictionary fallback when one unit is missing', () {
      const flourHouseholdOnly = Ingredient(
        name: 'Harina de trigo',
        amount: 2,
        unit: 'tazas',
        metricAmount: 0,
        metricUnit: 'g',
      );
      expect(
        converter.formatIngredient(
          flourHouseholdOnly,
          preferredUnit: MeasurementUnit.metric,
          baseServings: 4,
          targetServings: 4,
        ),
        '240 g',
      );

      const powderedSugarOnly = Ingredient(
        name: 'Azúcar glass',
        amount: 1,
        unit: 'taza',
        metricAmount: 0,
        metricUnit: 'g',
      );
      expect(
        converter.formatIngredient(
          powderedSugarOnly,
          preferredUnit: MeasurementUnit.metric,
          baseServings: 4,
          targetServings: 4,
        ),
        '120 g',
      );

      const milkMetricOnly = Ingredient(
        name: 'Leche entera',
        amount: 0,
        unit: 'taza',
        metricAmount: 120,
        metricUnit: 'ml',
      );
      expect(
        converter.formatIngredient(
          milkMetricOnly,
          preferredUnit: MeasurementUnit.cups,
          baseServings: 2,
          targetServings: 2,
        ),
        '1/2 taza',
      );
    });
  });

  group('TextNormalizer pantry matching', () {
    test('matches ignoring accents, case, and Spanish plurals', () {
      expect(
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: 'Jugo de limón recién exprimido',
          pantryItem: 'limon',
        ),
        isTrue,
      );
      expect(
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: 'Huevos grandes a temperatura ambiente',
          pantryItem: 'Huevo',
        ),
        isTrue,
      );
      expect(
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: 'Tomates cherry cortados por la mitad',
          pantryItem: 'tomate',
        ),
        isTrue,
      );
      expect(
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: 'Aceite de oliva virgen extra',
          pantryItem: 'aceite de oliva',
        ),
        isTrue,
      );
    });

    test('avoids false positive substring matches', () {
      expect(
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: 'Lomos de salmón fresco',
          pantryItem: 'sal',
        ),
        isFalse,
      );
      expect(
        TextNormalizer.ingredientMatchesPantryItem(
          ingredientName: 'Salsa de soya baja en sodio',
          pantryItem: 'sal',
        ),
        isFalse,
      );
    });
  });
}
