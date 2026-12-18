/// Supported dietary filter and adaptation tags in ChefIA.
enum DietTag {
  keto,
  sinAzucar,
  vegetariana,
  vegana,
  altaProteina;

  String get key => switch (this) {
    DietTag.keto => 'keto',
    DietTag.sinAzucar => 'sin_azucar',
    DietTag.vegetariana => 'vegetariana',
    DietTag.vegana => 'vegana',
    DietTag.altaProteina => 'alta_proteina',
  };

  String get label => switch (this) {
    DietTag.keto => 'Keto',
    DietTag.sinAzucar => 'Sin azúcar',
    DietTag.vegetariana => 'Vegetariana',
    DietTag.vegana => 'Vegana',
    DietTag.altaProteina => 'Alta en proteína',
  };

  String get emoji => switch (this) {
    DietTag.keto => '🥑',
    DietTag.sinAzucar => '🚫',
    DietTag.vegetariana => '🥗',
    DietTag.vegana => '🌱',
    DietTag.altaProteina => '💪',
  };

  static DietTag? fromKey(String rawKey) {
    final normalized = rawKey.trim().toLowerCase();
    for (final value in DietTag.values) {
      if (value.key == normalized) return value;
    }
    return null;
  }
}
