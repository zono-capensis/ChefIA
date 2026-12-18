/// Runtime and compile-time configuration for ChefIA's RecipeMe extraction backend.
abstract final class ApiConfig {
  /// Default backend URL read from `--dart-define=IMPORT_API_BASE_URL=...`.
  static const String defaultImportApiBaseUrl = String.fromEnvironment(
    'IMPORT_API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );

  /// Trims whitespace and removes trailing slashes for consistent endpoint composition.
  static String normalizeBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return defaultImportApiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    }
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }
}
