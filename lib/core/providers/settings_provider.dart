import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';

/// User preferences stored in memory for Phase 1.
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.defaultUnit = MeasurementUnit.cups,
  });

  final ThemeMode themeMode;
  final MeasurementUnit defaultUnit;

  AppSettings copyWith({
    ThemeMode? themeMode,
    MeasurementUnit? defaultUnit,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      defaultUnit: defaultUnit ?? this.defaultUnit,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => const AppSettings();

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
  }

  void setDefaultUnit(MeasurementUnit unit) {
    state = state.copyWith(defaultUnit: unit);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
