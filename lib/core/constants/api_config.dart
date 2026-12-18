/// Runtime and compile-time configuration for ChefIA's RecipeMe extraction backend.
abstract final class ApiConfig {
  /// Default backend URL in production (Render).
  ///
  /// Para depuración local puedes sobrescribirla en compilación con:
  /// `--dart-define=IMPORT_API_BASE_URL=http://192.168.20.115:8000`
  /// (o `http://10.0.2.2:8000` en emulador Android), o editarla desde Ajustes.
  static const String defaultImportApiBaseUrl = String.fromEnvironment(
    'IMPORT_API_BASE_URL',
    defaultValue: 'https://chefia-iodb.onrender.com',
  );

  /// Timeouts pensados para tolerar el arranque en frío del plan gratuito de Render (~30-50 s).
  static const Duration connectTimeout = Duration(seconds: 60);
  static const Duration sendTimeout = Duration(seconds: 60);
  static const Duration aiReceiveTimeout = Duration(seconds: 75);
  static const Duration extractReceiveTimeout = Duration(seconds: 90);
  static const Duration healthTimeout = Duration(seconds: 60);

  /// Trims whitespace and removes trailing slashes for consistent endpoint composition.
  static String normalizeBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return defaultImportApiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    }
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }
}
