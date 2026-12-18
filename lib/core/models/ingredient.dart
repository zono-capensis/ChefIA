import 'measurement_unit.dart';

/// Represents a single recipe ingredient with both household (cups/spoons)
/// and metric (g/ml) measurements.
class Ingredient {
  const Ingredient({
    required this.name,
    required this.amount,
    required this.unit,
    required this.metricAmount,
    required this.metricUnit,
    this.optional = false,
  });

  final String name;
  final double amount;
  final String unit;
  final double metricAmount;
  final String metricUnit;
  final bool optional;

  Map<String, dynamic> toJson() => {
    'name': name,
    'amount': amount,
    'unit': unit,
    'metricAmount': metricAmount,
    'metricUnit': metricUnit,
    'optional': optional,
  };

  factory Ingredient.fromJson(Map<String, dynamic> json) {
    return Ingredient(
      name: json['name'] as String? ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      unit: json['unit'] as String? ?? '',
      metricAmount: (json['metricAmount'] as num?)?.toDouble() ?? 0,
      metricUnit: json['metricUnit'] as String? ?? 'g',
      optional: json['optional'] as bool? ?? false,
    );
  }

  /// Formats the ingredient amount cleanly for either unit system.
  String formatQuantity(MeasurementUnit preferredUnit) {
    if (preferredUnit == MeasurementUnit.metric) {
      return '${_formatNumber(metricAmount)} $metricUnit';
    }
    return '${_formatHouseholdAmount(amount)} $unit';
  }

  static String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }

  static String _formatHouseholdAmount(double value) {
    final whole = value.floor();
    final fraction = value - whole;

    String? fractionGlyph;
    if ((fraction - 0.25).abs() < 0.02) {
      fractionGlyph = '¼';
    } else if ((fraction - 0.33).abs() < 0.03) {
      fractionGlyph = '⅓';
    } else if ((fraction - 0.5).abs() < 0.02) {
      fractionGlyph = '½';
    } else if ((fraction - 0.67).abs() < 0.03) {
      fractionGlyph = '⅔';
    } else if ((fraction - 0.75).abs() < 0.02) {
      fractionGlyph = '¾';
    }

    if (fractionGlyph != null) {
      return whole > 0 ? '$whole $fractionGlyph' : fractionGlyph;
    }
    return _formatNumber(value);
  }
}
