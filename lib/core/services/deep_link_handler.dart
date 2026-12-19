import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/diet_tag.dart';

/// Parsed payload from a FormLab deep link targeting ChefIA recipes:
/// `chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=350`
class FormLabRecipesDeepLink {
  const FormLabRecipesDeepLink({
    this.filter,
    this.postWorkout = false,
    this.kcalBurned,
  });

  final String? filter;
  final bool postWorkout;
  final int? kcalBurned;

  /// Maps incoming `filter` values (such as `high_protein`) to ChefIA's [DietTag] key.
  String? get resolvedDietTagKey {
    final normalized = filter?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    return switch (normalized) {
      'high_protein' || 'alta_proteina' => DietTag.altaProteina.key,
      'keto' => DietTag.keto.key,
      'sugar_free' || 'sin_azucar' => DietTag.sinAzucar.key,
      'vegetarian' || 'vegetariana' => DietTag.vegetariana.key,
      'vegan' || 'vegana' => DietTag.vegana.key,
      _ => null,
    };
  }

  /// Friendly Spanish text summarizing post-workout context for the UI banner.
  String get postWorkoutBannerLabel {
    if (kcalBurned != null && kcalBurned! > 0) {
      return 'Post-entreno: ~$kcalBurned kcal quemadas';
    }
    return 'Post-entreno: recetas recomendadas para recuperarte';
  }
}

/// Listens to cold-start (`getInitialLink`) and warm (`uriLinkStream`) deep links
/// matching `chefia://recipes?...` sent from FormLab.
class DeepLinkHandler {
  DeepLinkHandler({
    AppLinks? appLinks,
    Future<Uri?> Function()? initialLinkLoader,
    Stream<Uri> Function()? uriStreamProvider,
  }) : _injectedAppLinks = appLinks,
       _loadInitialLink = initialLinkLoader,
       _provideUriStream = uriStreamProvider;

  static const String expectedScheme = 'chefia';
  static const String expectedHost = 'recipes';

  final AppLinks? _injectedAppLinks;
  final Future<Uri?> Function()? _loadInitialLink;
  final Stream<Uri> Function()? _provideUriStream;

  StreamSubscription<Uri>? _subscription;
  bool _initialized = false;
  Uri? _lastHandledInitialUri;

  /// Parses [uri] into a [FormLabRecipesDeepLink] if it matches `chefia://recipes`.
  /// Returns `null` for any other scheme or host.
  static FormLabRecipesDeepLink? parseUri(Uri uri) {
    if (uri.scheme.toLowerCase() != expectedScheme ||
        uri.host.toLowerCase() != expectedHost) {
      return null;
    }

    final rawFilter = uri.queryParameters['filter']?.trim();
    final filter = (rawFilter != null && rawFilter.isNotEmpty)
        ? rawFilter
        : null;

    final rawPostWorkout =
        uri.queryParameters['post_workout']?.trim().toLowerCase();
    final postWorkout = rawPostWorkout == 'true' || rawPostWorkout == '1';

    final rawKcal = uri.queryParameters['kcal_burned']?.trim();
    int? kcalBurned;
    if (rawKcal != null && rawKcal.isNotEmpty) {
      final parsed =
          int.tryParse(rawKcal) ?? double.tryParse(rawKcal)?.round();
      if (parsed != null && parsed > 0) {
        kcalBurned = parsed;
      }
    }

    return FormLabRecipesDeepLink(
      filter: filter,
      postWorkout: postWorkout,
      kcalBurned: kcalBurned,
    );
  }

  Future<void> initialize({
    required void Function(FormLabRecipesDeepLink link) onRecipesLink,
  }) async {
    if (_initialized) return;
    _initialized = true;

    final appLinks =
        (_loadInitialLink == null || _provideUriStream == null)
        ? (_injectedAppLinks ?? AppLinks())
        : null;

    // 1. Listen to warm deep links while app is running.
    try {
      final stream = _provideUriStream != null
          ? _provideUriStream()
          : appLinks!.uriLinkStream;
      _subscription = stream.listen(
        (uri) {
          if (_lastHandledInitialUri != null &&
              _lastHandledInitialUri == uri) {
            _lastHandledInitialUri = null;
            return;
          }
          final parsed = parseUri(uri);
          if (parsed != null) {
            onRecipesLink(parsed);
          }
        },
        onError: (_) {
          // Ignore malformed external intents gracefully.
        },
      );
    } on MissingPluginException {
      // Headless/test environment without native plugin channel.
    } on PlatformException {
      // Ignore platform channel unavailability gracefully.
    }

    // 2. Check cold-start initial link.
    try {
      final initialUri = _loadInitialLink != null
          ? await _loadInitialLink()
          : await appLinks!.getInitialLink();
      if (initialUri != null) {
        final parsed = parseUri(initialUri);
        if (parsed != null) {
          _lastHandledInitialUri = initialUri;
          onRecipesLink(parsed);
        }
      }
    } on MissingPluginException {
      // Headless/test environment without native plugin channel.
    } on PlatformException {
      // Ignore platform channel unavailability gracefully.
    }
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _initialized = false;
  }
}

final deepLinkHandlerProvider = Provider<DeepLinkHandler>((ref) {
  final handler = DeepLinkHandler();
  ref.onDispose(handler.dispose);
  return handler;
});
