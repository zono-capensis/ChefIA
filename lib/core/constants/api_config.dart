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
  static const Duration streamImportReceiveTimeout = Duration(seconds: 150);
  static const Duration healthTimeout = Duration(seconds: 60);

  /// Trims whitespace and removes trailing slashes for consistent endpoint composition.
  static String normalizeBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return defaultImportApiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    }
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  /// Detects local/private development URLs (`192.168.*`, `10.*`, `127.0.0.1`,
  /// `localhost`, `172.16-31.*`) that must not remain stuck on user devices.
  static bool isLocalPrivateUrl(String rawUrl) {
    final normalized = rawUrl.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    if (normalized.startsWith('http://192.168.') ||
        normalized.startsWith('https://192.168.') ||
        normalized.startsWith('http://10.') ||
        normalized.startsWith('https://10.') ||
        normalized.startsWith('http://127.0.0.1') ||
        normalized.startsWith('https://127.0.0.1') ||
        normalized.startsWith('http://localhost') ||
        normalized.startsWith('https://localhost')) {
      return true;
    }

    final uri = Uri.tryParse(normalized);
    final host = uri?.host ?? '';
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host == '0.0.0.0' ||
        host.startsWith('192.168.') ||
        host.startsWith('10.')) {
      return true;
    }

    final private172 = RegExp(r'^172\.(\d+)\.').firstMatch(host);
    if (private172 != null) {
      final secondOctet = int.tryParse(private172.group(1)!) ?? -1;
      if (secondOctet >= 16 && secondOctet <= 31) return true;
    }

    return false;
  }

  /// Resolves the backend URL on app startup, replacing stale private/local IPs
  /// with production Render URL in release mode or during the one-time Render migration.
  static ({String url, bool isCustom, bool wasMigrated}) resolveStartupBaseUrl({
    required String? storedUrl,
    required bool isReleaseMode,
    required bool hasMigratedProdUrl,
  }) {
    final prodUrl = normalizeBaseUrl(defaultImportApiBaseUrl);
    final trimmed = storedUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return (url: prodUrl, isCustom: false, wasMigrated: false);
    }

    final normalizedStored = normalizeBaseUrl(trimmed);
    if (isLocalPrivateUrl(normalizedStored) &&
        (isReleaseMode || !hasMigratedProdUrl)) {
      return (url: prodUrl, isCustom: false, wasMigrated: true);
    }

    return (
      url: normalizedStored,
      isCustom: normalizedStored != prodUrl,
      wasMigrated: false,
    );
  }
}
