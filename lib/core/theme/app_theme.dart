import 'package:material_ui/material_ui.dart';

/// Material 3 light and dark themes for ChefIA with a warm, modern culinary palette.
abstract final class AppTheme {
  // Warm culinary seed & accent tones (terracotta, herb sage, saffron).
  static const Color _primaryTerracotta = Color(0xFFC85A28);
  static const Color _secondarySage = Color(0xFF4F7552);
  static const Color _tertiarySaffron = Color(0xFFD4922A);

  static const Color _lightBackground = Color(0xFFFFFBF7);
  static const Color _lightSurface = Color(0xFFFFF8F2);
  static const Color _lightCard = Color(0xFFFFFFFF);

  static const Color _darkBackground = Color(0xFF171311);
  static const Color _darkSurface = Color(0xFF211B18);
  static const Color _darkCard = Color(0xFF29221E);

  static ThemeData get light {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: _primaryTerracotta,
      brightness: Brightness.light,
      primary: _primaryTerracotta,
      secondary: _secondarySage,
      tertiary: _tertiarySaffron,
    );

    final colorScheme = baseScheme.copyWith(
      surface: _lightBackground,
      surfaceContainerLowest: _lightCard,
      surfaceContainerLow: _lightSurface,
      surfaceContainer: const Color(0xFFF6EEE6),
      surfaceContainerHigh: const Color(0xFFEFE4DA),
      surfaceContainerHighest: const Color(0xFFE7D9CC),
      outlineVariant: const Color(0xFFE4D6C9),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      cardColor: _lightCard,
      navBarColor: _lightCard,
    );
  }

  static ThemeData get dark {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: _primaryTerracotta,
      brightness: Brightness.dark,
      secondary: const Color(0xFF8CC48F),
      tertiary: const Color(0xFFF0B95B),
    );

    final colorScheme = baseScheme.copyWith(
      surface: _darkBackground,
      surfaceContainerLowest: const Color(0xFF120F0D),
      surfaceContainerLow: _darkSurface,
      surfaceContainer: _darkCard,
      surfaceContainerHigh: const Color(0xFF332A25),
      surfaceContainerHighest: const Color(0xFF3E342E),
      outlineVariant: const Color(0xFF453A34),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      cardColor: _darkCard,
      navBarColor: _darkSurface,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color cardColor,
    required Color navBarColor,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: isDark ? 0.5 : 0.7),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        side: BorderSide(color: colorScheme.outlineVariant),
        selectedColor: colorScheme.primaryContainer,
        labelStyle: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          selectedBackgroundColor: colorScheme.primaryContainer,
          selectedForegroundColor: colorScheme.onPrimaryContainer,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBarColor,
        indicatorColor: colorScheme.primaryContainer,
        elevation: 2,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: colorScheme.onPrimaryContainer);
          }
          return IconThemeData(color: colorScheme.onSurfaceVariant);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        thickness: 1,
        space: 1,
      ),
    );
  }
}
