import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bridges Android's `ACTION_SEND` (`text/plain`) intent into Flutter via a lightweight MethodChannel.
class ShareIntentService {
  ShareIntentService({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel('com.zonocapensis.chef_ia/share_intent');

  final MethodChannel _channel;

  static final RegExp _urlPattern = RegExp(
    r'https?://[^\s<>"]+',
    caseSensitive: false,
  );

  /// Extracts the first HTTP(S) URL from shared text (e.g. `"Mira esta receta https://..."`),
  /// or returns the trimmed text if no explicit URL is embedded.
  static String extractUrlFromSharedText(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return '';

    final match = _urlPattern.firstMatch(trimmed);
    if (match == null) return trimmed;

    return match
        .group(0)!
        .replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '')
        .trim();
  }

  /// Registers a listener for warm-start shared links and reads any cold-start shared link.
  Future<void> initialize({
    required void Function(String sharedUrl) onSharedUrl,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText' && call.arguments is String) {
        final extracted = extractUrlFromSharedText(call.arguments as String);
        if (extracted.isNotEmpty) {
          onSharedUrl(extracted);
        }
      }
    });

    try {
      final initial = await _channel.invokeMethod<String>('getInitialSharedText');
      if (initial != null && initial.trim().isNotEmpty) {
        final extracted = extractUrlFromSharedText(initial);
        if (extracted.isNotEmpty) {
          onSharedUrl(extracted);
        }
      }
    } on MissingPluginException {
      // Non-Android platforms or widget tests without a native handler.
    } on PlatformException {
      // Ignore transient platform channel errors on startup.
    }
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
  }
}

final shareIntentServiceProvider = Provider<ShareIntentService>((ref) {
  final service = ShareIntentService();
  ref.onDispose(service.dispose);
  return service;
});
