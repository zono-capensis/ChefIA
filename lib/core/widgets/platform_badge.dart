import 'package:material_ui/material_ui.dart';

import '../models/source_platform.dart';

/// Compact badge showing the source platform of a recipe.
class PlatformBadge extends StatelessWidget {
  const PlatformBadge({
    super.key,
    required this.platform,
    this.compact = false,
  });

  final SourcePlatform platform;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final bgColor = isDark
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.92)
        : colorScheme.surface.withValues(alpha: 0.92);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            platform.icon,
            size: compact ? 14 : 16,
            color: isDark ? colorScheme.primary : platform.accentColor,
          ),
          const SizedBox(width: 5),
          Text(
            compact ? platform.shortLabel : platform.label,
            style: TextStyle(
              fontSize: compact ? 11.5 : 12.5,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
