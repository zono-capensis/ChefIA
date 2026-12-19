import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/secure_storage_service.dart';

/// Holds the user's optional BYOK Gemini API key loaded from secure local storage.
class GeminiApiKeyState {
  const GeminiApiKeyState({
    this.apiKey,
    this.isLoaded = false,
  });

  final String? apiKey;
  final bool isLoaded;

  bool get hasKey => apiKey != null && apiKey!.trim().isNotEmpty;

  GeminiApiKeyState copyWith({
    String? apiKey,
    bool clearKey = false,
    bool? isLoaded,
  }) {
    return GeminiApiKeyState(
      apiKey: clearKey ? null : (apiKey ?? this.apiKey),
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

class GeminiApiKeyNotifier extends Notifier<GeminiApiKeyState> {
  bool _disposed = false;
  Future<void>? _initialLoadFuture;

  @override
  GeminiApiKeyState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    _initialLoadFuture = _loadFromSecureStorage();
    return const GeminiApiKeyState();
  }

  Future<void> _loadFromSecureStorage() async {
    final storage = ref.read(secureKeyStorageProvider);
    final stored = await storage.readGeminiApiKey();
    if (_disposed) return;
    // Avoid overwriting a key the user already saved before initial read resolved.
    if (state.isLoaded) return;
    state = GeminiApiKeyState(apiKey: stored, isLoaded: true);
  }

  /// Ensures initial secure-storage load has finished and returns the active user key (if any).
  Future<String?> ensureLoaded() async {
    if (!state.isLoaded && _initialLoadFuture != null) {
      await _initialLoadFuture;
    }
    if (_disposed) return null;
    final key = state.apiKey?.trim();
    return (key != null && key.isNotEmpty) ? key : null;
  }

  Future<void> saveKey(String rawKey) async {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) {
      await deleteKey();
      return;
    }
    final storage = ref.read(secureKeyStorageProvider);
    await storage.writeGeminiApiKey(trimmed);
    if (_disposed) return;
    state = GeminiApiKeyState(apiKey: trimmed, isLoaded: true);
  }

  Future<void> deleteKey() async {
    final storage = ref.read(secureKeyStorageProvider);
    await storage.deleteGeminiApiKey();
    if (_disposed) return;
    state = const GeminiApiKeyState(apiKey: null, isLoaded: true);
  }
}

final geminiApiKeyProvider =
    NotifierProvider<GeminiApiKeyNotifier, GeminiApiKeyState>(
      GeminiApiKeyNotifier.new,
    );
