import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction for secure local persistence of sensitive user credentials (BYOK Gemini key).
abstract class SecureKeyStorage {
  Future<String?> readGeminiApiKey();
  Future<void> writeGeminiApiKey(String key);
  Future<void> deleteGeminiApiKey();
}

/// Platform-backed secure storage implementation using `flutter_secure_storage`
/// (Android Keystore / iOS Keychain). Never syncs keys to any server.
class FlutterSecureKeyStorage implements SecureKeyStorage {
  const FlutterSecureKeyStorage([
    this._storage = const FlutterSecureStorage(),
  ]);

  static const String _geminiApiKeyStorageKey = 'chefia_user_gemini_api_key_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readGeminiApiKey() async {
    try {
      final value = await _storage.read(key: _geminiApiKeyStorageKey);
      final trimmed = value?.trim();
      if (trimmed == null || trimmed.isEmpty) return null;
      return trimmed;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> writeGeminiApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await deleteGeminiApiKey();
      return;
    }
    try {
      await _storage.write(key: _geminiApiKeyStorageKey, value: trimmed);
    } on MissingPluginException {
      // Allow graceful execution in headless widget test environments.
    } on PlatformException {
      rethrow;
    }
  }

  @override
  Future<void> deleteGeminiApiKey() async {
    try {
      await _storage.delete(key: _geminiApiKeyStorageKey);
    } on MissingPluginException {
      // Allow graceful execution in headless widget test environments.
    } on PlatformException {
      rethrow;
    }
  }
}

/// In-memory [SecureKeyStorage] useful for tests.
class InMemorySecureKeyStorage implements SecureKeyStorage {
  InMemorySecureKeyStorage({String? initialKey}) : _key = initialKey?.trim();

  String? _key;

  @override
  Future<String?> readGeminiApiKey() async =>
      (_key != null && _key!.isNotEmpty) ? _key : null;

  @override
  Future<void> writeGeminiApiKey(String key) async {
    final trimmed = key.trim();
    _key = trimmed.isEmpty ? null : trimmed;
  }

  @override
  Future<void> deleteGeminiApiKey() async {
    _key = null;
  }
}

final secureKeyStorageProvider = Provider<SecureKeyStorage>(
  (ref) => const FlutterSecureKeyStorage(),
);
