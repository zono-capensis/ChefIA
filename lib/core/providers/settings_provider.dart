import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/api_config.dart';
import '../models/models.dart';
import '../services/local_storage_service.dart';

/// User preferences persisted offline via SharedPreferences.
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.defaultUnit = MeasurementUnit.cups,
    this.importApiBaseUrl = ApiConfig.defaultImportApiBaseUrl,
    this.hasCustomImportApiUrl = false,
  });

  final ThemeMode themeMode;
  final MeasurementUnit defaultUnit;
  final String importApiBaseUrl;
  final bool hasCustomImportApiUrl;

  AppSettings copyWith({
    ThemeMode? themeMode,
    MeasurementUnit? defaultUnit,
    String? importApiBaseUrl,
    bool? hasCustomImportApiUrl,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      defaultUnit: defaultUnit ?? this.defaultUnit,
      importApiBaseUrl: importApiBaseUrl ?? this.importApiBaseUrl,
      hasCustomImportApiUrl:
          hasCustomImportApiUrl ?? this.hasCustomImportApiUrl,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final storage = ref.watch(localStorageServiceProvider);
    final customUrl = storage.loadImportApiBaseUrl();
    final hasMigrated = storage.hasMigratedProdBackendUrl();
    final resolved = ApiConfig.resolveStartupBaseUrl(
      storedUrl: customUrl,
      isReleaseMode: kReleaseMode,
      hasMigratedProdUrl: hasMigrated,
    );

    if (resolved.wasMigrated) {
      storage.saveImportApiBaseUrl(resolved.url);
      storage.markMigratedProdBackendUrl();
    } else if (!hasMigrated) {
      storage.markMigratedProdBackendUrl();
    }

    return AppSettings(
      themeMode: storage.loadThemeMode(),
      defaultUnit: storage.loadDefaultUnit(),
      importApiBaseUrl: resolved.url,
      hasCustomImportApiUrl: resolved.isCustom,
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

  void setImportApiBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      resetImportApiBaseUrl();
      return;
    }
    final normalized = ApiConfig.normalizeBaseUrl(trimmed);
    final defaultUrl = ApiConfig.normalizeBaseUrl(
      ApiConfig.defaultImportApiBaseUrl,
    );
    state = state.copyWith(
      importApiBaseUrl: normalized,
      hasCustomImportApiUrl: normalized != defaultUrl,
    );
    ref.read(localStorageServiceProvider).saveImportApiBaseUrl(normalized);
  }

  void resetImportApiBaseUrl() {
    final defaultUrl = ApiConfig.normalizeBaseUrl(
      ApiConfig.defaultImportApiBaseUrl,
    );
    state = state.copyWith(
      importApiBaseUrl: defaultUrl,
      hasCustomImportApiUrl: false,
    );
    ref.read(localStorageServiceProvider).saveImportApiBaseUrl(null);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
