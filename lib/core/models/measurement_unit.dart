/// Preferred unit system for displaying ingredient quantities.
enum MeasurementUnit {
  cups,
  metric;

  String get label => switch (this) {
    MeasurementUnit.cups => 'Tazas y cdas',
    MeasurementUnit.metric => 'Gramos y ml',
  };

  String get shortLabel => switch (this) {
    MeasurementUnit.cups => 'Tazas',
    MeasurementUnit.metric => 'g / ml',
  };
}
