import 'package:material_ui/material_ui.dart';

import '../utils/text_normalizer.dart';

/// Displays a compact country/region badge (e.g. `🇨🇴 Colombia`, `🇵🇪 Perú`).
class RegionBadge extends StatelessWidget {
  const RegionBadge({
    super.key,
    required this.region,
    this.compact = false,
  });

  final String region;
  final bool compact;

  static String flagForRegion(String region) {
    final norm = TextNormalizer.normalize(region);
    return switch (norm) {
      'colombia' => '🇨🇴',
      'peru' => '🇵🇪',
      'mexico' => '🇲🇽',
      'argentina' => '🇦🇷',
      'uruguay' => '🇺🇾',
      'venezuela' => '🇻🇪',
      'brasil' || 'brazil' => '🇧🇷',
      'chile' => '🇨🇱',
      'ecuador' => '🇪🇨',
      'costa rica' => '🇨🇷',
      'el salvador' => '🇸🇻',
      'honduras' => '🇭🇳',
      'guatemala' => '🇬🇹',
      'nicaragua' => '🇳🇮',
      'panama' => '🇵🇦',
      'cuba' => '🇨🇺',
      'republica dominicana' => '🇩🇴',
      'puerto rico' => '🇵🇷',
      'centroamerica' => '🌎',
      'caribe' => '🏝️',
      _ => '🌎',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final flag = flagForRegion(region);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Text(
        '$flag $region',
        style: TextStyle(
          fontSize: compact ? 11 : 12.5,
          fontWeight: FontWeight.w700,
          color: colorScheme.onSurface,
        ),
      ),
    );
  }
}
