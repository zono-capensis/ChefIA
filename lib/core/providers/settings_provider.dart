import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/local_storage_service.dart';

/// User preferences persisted offline via SharedPreferences.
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
  AppSettings build() {
    final storage = ref.watch(localStorageServiceProvider);
    return AppSettings(
      themeMode: storage.loadThemeMode(),
      defaultUnit: storage.loadDefaultUnit(),
    );
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    ref.read(localStorageServiceProvider).saveThemeMode(mode);
  }

  void setDefaultUnit(MeasurementUnit unit) {
    state = state.copyWith(defaultUnit: unit);
    ref.read(localStorageServiceProvider).saveDefaultUnit(unit);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
