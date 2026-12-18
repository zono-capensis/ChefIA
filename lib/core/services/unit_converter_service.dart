import '../models/models.dart';
import '../utils/text_normalizer.dart';

/// Density profile for converting common kitchen ingredients between cups and g/ml.
class IngredientDensity {
  const IngredientDensity({
    required this.gramsPerCup,
    this.isLiquid = false,
  });

  final double gramsPerCup;
  final bool isLiquid;
}

/// Result of converting an ingredient quantity into a target measurement.
class ConvertedQuantity {
  const ConvertedQuantity({
    required this.amount,
    required this.unit,
  });

  final double amount;
  final String unit;
}

/// Offline service that scales recipe servings, formats kitchen quantities,
/// and converts between household volumetric units (tazas/cdas/cdtas) and g/ml.
class UnitConverterService {
  const UnitConverterService();

  static const double mlPerCup = 240.0;
  static const double mlPerTablespoon = 15.0;
  static const double mlPerTeaspoon = 5.0;

  /// Ordered with more specific keys before generic ones (e.g., `azucar glass` before `azucar`).
  static const Map<String, IngredientDensity> commonDensities = {
    'azucar glass': IngredientDensity(gramsPerCup: 120),
    'azucar impalpable': IngredientDensity(gramsPerCup: 120),
    'harina': IngredientDensity(gramsPerCup: 120),
    'azucar': IngredientDensity(gramsPerCup: 200),
    'leche': IngredientDensity(gramsPerCup: 245, isLiquid: true),
    'agua': IngredientDensity(gramsPerCup: 240, isLiquid: true),
    'aceite': IngredientDensity(gramsPerCup: 218, isLiquid: true),
    'mantequilla': IngredientDensity(gramsPerCup: 227),
    'miel': IngredientDensity(gramsPerCup: 340, isLiquid: true),
    'yogur': IngredientDensity(gramsPerCup: 245),
    'avena': IngredientDensity(gramsPerCup: 90),
    'arroz': IngredientDensity(gramsPerCup: 185),
    'cacao': IngredientDensity(gramsPerCup: 85),
  };

  /// Computes the scaling factor (`targetServings / baseServings`).
  double scaleFactor({
    required int baseServings,
    required int targetServings,
  }) {
    if (baseServings <= 0) return 1.0;
    return targetServings / baseServings;
  }

  /// Looks up a matching density entry for [ingredientName], if known.
  IngredientDensity? lookupDensity(String ingredientName) {
    final normalized = TextNormalizer.normalize(ingredientName);
    if (normalized.isEmpty) return null;

    for (final entry in commonDensities.entries) {
      if (normalized.contains(entry.key)) {
        return entry.value;
      }
    }
    return null;
  }

  /// Formats an [Ingredient] scaled to [targetServings] in [preferredUnit].
  String formatIngredient(
    Ingredient ingredient, {
    required MeasurementUnit preferredUnit,
    required int baseServings,
    required int targetServings,
  }) {
    final factor = scaleFactor(
      baseServings: baseServings,
      targetServings: targetServings,
    );

    if (preferredUnit == MeasurementUnit.metric) {
      if (ingredient.metricAmount > 0) {
        final scaledMetric = ingredient.metricAmount * factor;
        return '${formatMetricAmount(scaledMetric)} ${ingredient.metricUnit}';
      }
      final converted = convertVolumetricToMetric(
        ingredientName: ingredient.name,
        amount: ingredient.amount * factor,
        unit: ingredient.unit,
      );
      if (converted != null) {
        return '${formatMetricAmount(converted.amount)} ${converted.unit}';
      }
      final fallback = ingredient.amount * factor;
      return '${formatVolumetricAmount(fallback)} ${_pluralizeUnit(ingredient.unit, fallback)}';
    }

    // Household / cups system
    if (ingredient.amount > 0) {
      final scaledHousehold = ingredient.amount * factor;
      return '${formatVolumetricAmount(scaledHousehold)} ${_pluralizeUnit(ingredient.unit, scaledHousehold)}';
    }

    final converted = convertMetricToVolumetric(
      ingredientName: ingredient.name,
      metricAmount: ingredient.metricAmount * factor,
      metricUnit: ingredient.metricUnit,
    );
    if (converted != null) {
      return '${formatVolumetricAmount(converted.amount)} ${_pluralizeUnit(converted.unit, converted.amount)}';
    }

    final fallback = ingredient.metricAmount * factor;
    return '${formatMetricAmount(fallback)} ${ingredient.metricUnit}';
  }

  /// Converts a volumetric kitchen quantity (`taza`, `cda`, `cdta`, `ml`, `l`) to `g` or `ml`
  /// using [commonDensities] when available.
  ConvertedQuantity? convertVolumetricToMetric({
    required String ingredientName,
    required double amount,
    required String unit,
  }) {
    if (amount <= 0) return null;
    final normalizedUnit = TextNormalizer.normalize(unit);
    final mlFactor = _unitToMlFactor(normalizedUnit);
    if (mlFactor == null) return null;

    final totalMl = amount * mlFactor;
    final density = lookupDensity(ingredientName);
    if (density == null || density.isLiquid) {
      return ConvertedQuantity(amount: totalMl, unit: 'ml');
    }

    final cups = totalMl / mlPerCup;
    return ConvertedQuantity(amount: cups * density.gramsPerCup, unit: 'g');
  }

  /// Converts a metric quantity (`g` or `ml`) to readable household units (`tazas`, `cdas`, `cdtas`)
  /// using [commonDensities] when converting mass (`g`).
  ConvertedQuantity? convertMetricToVolumetric({
    required String ingredientName,
    required double metricAmount,
    required String metricUnit,
  }) {
    if (metricAmount <= 0) return null;
    final normalizedUnit = TextNormalizer.normalize(metricUnit);

    double totalMl;
    if (normalizedUnit == 'ml') {
      totalMl = metricAmount;
    } else if (normalizedUnit == 'l' || normalizedUnit == 'litro' || normalizedUnit == 'litros') {
      totalMl = metricAmount * 1000.0;
    } else if (normalizedUnit == 'g' || normalizedUnit == 'gr' || normalizedUnit == 'gramo' || normalizedUnit == 'gramos') {
      final density = lookupDensity(ingredientName);
      if (density == null) return null;
      final cups = metricAmount / density.gramsPerCup;
      totalMl = cups * mlPerCup;
    } else {
      return null;
    }

    // Choose the most ergonomic household unit for the resulting volume.
    if (totalMl >= mlPerCup * 0.25) {
      return ConvertedQuantity(amount: totalMl / mlPerCup, unit: 'taza');
    }
    if (totalMl >= mlPerTablespoon * 0.75) {
      return ConvertedQuantity(amount: totalMl / mlPerTablespoon, unit: 'cda');
    }
    return ConvertedQuantity(amount: totalMl / mlPerTeaspoon, unit: 'cdta');
  }

  /// Formats household quantities using readable fractions (`1/4`, `1/3`, `1/2`, `2/3`, `3/4`).
  String formatVolumetricAmount(double value) {
    if (value <= 0) return '0';

    var whole = value.floor();
    final fraction = value - whole;

    // Candidate kitchen fractions sorted ascending.
    const candidates = <(double, String)>[
      (0.0, ''),
      (0.25, '1/4'),
      (1 / 3, '1/3'),
      (0.5, '1/2'),
      (2 / 3, '2/3'),
      (0.75, '3/4'),
      (1.0, 'WHOLE_UP'),
    ];

    (double, String)? closest;
    var minDiff = double.infinity;
    for (final candidate in candidates) {
      final diff = (fraction - candidate.$1).abs();
      if (diff < minDiff) {
        minDiff = diff;
        closest = candidate;
      }
    }

    // Snap to a standard kitchen fraction when close enough (covers 0.33, 0.66, 0.25, 0.5, 0.75).
    if (closest != null && minDiff <= 0.06) {
      if (closest.$2 == 'WHOLE_UP') {
        whole += 1;
        return '$whole';
      }
      if (closest.$2.isEmpty) {
        if (whole == 0) {
          // Very small non-zero quantity: keep 1 decimal or 1/4 minimum clarity.
          return value < 0.1 ? '0.1' : _trimTrailingZero(value);
        }
        return '$whole';
      }
      return whole > 0 ? '$whole ${closest.$2}' : closest.$2;
    }

    // For uncommon decimals (e.g. 0.15, 1.4), show cleanly with 1 decimal.
    return _trimTrailingZero(value);
  }

  /// Formats metric quantities (`g`/`ml`): rounds to nearest `0.5` when `< 10`,
  /// otherwise rounds to the nearest whole number.
  String formatMetricAmount(double value) {
    if (value <= 0) return '0';
    if (value < 10) {
      final halfRounded = (value * 2).round() / 2;
      final clamped = halfRounded <= 0 ? 0.5 : halfRounded;
      return _trimTrailingZero(clamped);
    }
    return value.round().toString();
  }

  static double? _unitToMlFactor(String normalizedUnit) {
    return switch (normalizedUnit) {
      'taza' || 'tazas' => mlPerCup,
      'cda' || 'cdas' || 'cucharada' || 'cucharadas' => mlPerTablespoon,
      'cdta' || 'cdtas' || 'cucharadita' || 'cucharaditas' => mlPerTeaspoon,
      'ml' => 1.0,
      'l' || 'litro' || 'litros' => 1000.0,
      _ => null,
    };
  }

  static String _pluralizeUnit(String unit, double value) {
    final normalized = TextNormalizer.normalize(unit);
    final isSingular = value <= 1.04;

    return switch (normalized) {
      'taza' || 'tazas' => isSingular ? 'taza' : 'tazas',
      'cda' || 'cdas' => isSingular ? 'cda' : 'cdas',
      'cdta' || 'cdtas' => isSingular ? 'cdta' : 'cdtas',
      'unidad' || 'unidades' => isSingular ? 'unidad' : 'unidades',
      'cucharada' || 'cucharadas' => isSingular ? 'cucharada' : 'cucharadas',
      'cucharadita' || 'cucharaditas' =>
        isSingular ? 'cucharadita' : 'cucharaditas',
      _ => unit,
    };
  }

  static String _trimTrailingZero(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }
}
