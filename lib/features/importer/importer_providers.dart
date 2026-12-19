import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/gemini_key_provider.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/providers/settings_provider.dart';
import 'data/recipe_import_service.dart';

/// Provider for the FastAPI recipe extractor client (easily overridable in tests).
final recipeImportServiceProvider = Provider<RecipeImportService>(
  (ref) => RecipeImportService(
    geminiApiKeyProvider: () => ref.read(geminiApiKeyProvider).apiKey,
  ),
);

enum ImportStatus { idle, loading, review, error }

enum ImportProgressStep {
  analyzingLink,
  extractingVideo,
  parsingWithAi;

  String get label => switch (this) {
    ImportProgressStep.analyzingLink => 'Analizando enlace...',
    ImportProgressStep.extractingVideo => 'Extrayendo información del video...',
    ImportProgressStep.parsingWithAi =>
      'Interpretando ingredientes y nutrición con IA...',
  };
}

class ImporterState {
  const ImporterState({
    this.url = '',
    this.status = ImportStatus.idle,
    this.progressStep = ImportProgressStep.analyzingLink,
    this.detectedPlatform,
    this.draftRecipe,
    this.errorMessage,
    this.isConnectionError = false,
    this.isAuthError = false,
    this.receivedFromShare = false,
    this.savedNotice = false,
  });

  final String url;
  final ImportStatus status;
  final ImportProgressStep progressStep;
  final SourcePlatform? detectedPlatform;
  final Recipe? draftRecipe;
  final String? errorMessage;
  final bool isConnectionError;
  final bool isAuthError;
  final bool receivedFromShare;
  final bool savedNotice;

  ImporterState copyWith({
    String? url,
    ImportStatus? status,
    ImportProgressStep? progressStep,
    SourcePlatform? detectedPlatform,
    bool clearPlatform = false,
    Recipe? draftRecipe,
    bool clearDraft = false,
    String? errorMessage,
    bool clearError = false,
    bool? isConnectionError,
    bool? isAuthError,
    bool? receivedFromShare,
    bool? savedNotice,
  }) {
    return ImporterState(
      url: url ?? this.url,
      status: status ?? this.status,
      progressStep: progressStep ?? this.progressStep,
      detectedPlatform: clearPlatform
          ? null
          : (detectedPlatform ?? this.detectedPlatform),
      draftRecipe: clearDraft ? null : (draftRecipe ?? this.draftRecipe),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isConnectionError: isConnectionError ?? this.isConnectionError,
      isAuthError: isAuthError ?? this.isAuthError,
      receivedFromShare: receivedFromShare ?? this.receivedFromShare,
      savedNotice: savedNotice ?? this.savedNotice,
    );
  }
}

class ImporterNotifier extends Notifier<ImporterState> {
  Timer? _step2Timer;
  Timer? _step3Timer;
  int _activeRequestId = 0;
  bool _disposed = false;

  @override
  ImporterState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _cancelProgressTimers();
    });
    return const ImporterState();
  }

  void updateUrl(String url) {
    final platform = SourcePlatform.detectFromUrl(url);
    state = state.copyWith(
      url: url,
      detectedPlatform: platform,
      clearPlatform: platform == null,
      status: state.status == ImportStatus.error
          ? ImportStatus.idle
          : state.status,
      clearError: true,
      isConnectionError: false,
      receivedFromShare: false,
    );
  }

  /// Called when Android delivers a shared URL via `ACTION_SEND`.
  void receiveSharedUrl(String sharedUrl, {bool autoImport = true}) {
    final trimmed = sharedUrl.trim();
    if (trimmed.isEmpty) return;

    final platform = SourcePlatform.detectFromUrl(trimmed);
    state = state.copyWith(
      url: trimmed,
      detectedPlatform: platform,
      clearPlatform: platform == null,
      status: ImportStatus.idle,
      clearDraft: true,
      clearError: true,
      isConnectionError: false,
      receivedFromShare: true,
      savedNotice: false,
    );

    if (autoImport && platform != null) {
      importRecipe();
    }
  }

  Future<void> importRecipe() async {
    final trimmed = state.url.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage:
            'Pega primero un enlace de YouTube, Instagram, TikTok o Facebook.',
        isConnectionError: false,
      );
      return;
    }

    final platform = SourcePlatform.detectFromUrl(trimmed);
    if (platform == null) {
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage:
            'URL no soportada. Ingresa un enlace de YouTube, Instagram, TikTok o Facebook.',
        isConnectionError: false,
        isAuthError: false,
      );
      return;
    }

    final userApiKey = await ref
        .read(geminiApiKeyProvider.notifier)
        .ensureLoaded();
    if (_disposed) return;
    if (userApiKey == null || userApiKey.isEmpty) {
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage: RecipeImportService.missingApiKeyMessage,
        isConnectionError: false,
        isAuthError: true,
      );
      return;
    }

    _cancelProgressTimers();
    final requestId = ++_activeRequestId;

    state = state.copyWith(
      status: ImportStatus.loading,
      progressStep: ImportProgressStep.analyzingLink,
      detectedPlatform: platform,
      clearError: true,
      clearDraft: true,
      isConnectionError: false,
      isAuthError: false,
      savedNotice: false,
    );

    _step2Timer = Timer(const Duration(milliseconds: 1100), () {
      if (_disposed ||
          requestId != _activeRequestId ||
          state.status != ImportStatus.loading) {
        return;
      }
      state = state.copyWith(progressStep: ImportProgressStep.extractingVideo);
    });

    _step3Timer = Timer(const Duration(milliseconds: 2800), () {
      if (_disposed ||
          requestId != _activeRequestId ||
          state.status != ImportStatus.loading) {
        return;
      }
      state = state.copyWith(progressStep: ImportProgressStep.parsingWithAi);
    });

    final baseUrl = ref.read(settingsProvider).importApiBaseUrl;
    final service = ref.read(recipeImportServiceProvider);

    try {
      final extracted = await service.extractRecipe(
        baseUrl: baseUrl,
        url: trimmed,
      );

      if (_disposed || requestId != _activeRequestId) return;
      _cancelProgressTimers();

      ref.read(remoteRecipesCacheProvider.notifier).putAll([extracted]);

      state = state.copyWith(
        status: ImportStatus.review,
        draftRecipe: extracted,
        clearError: true,
        isConnectionError: false,
      );
    } on RecipeImportException catch (error) {
      if (_disposed || requestId != _activeRequestId) return;
      _cancelProgressTimers();
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage: error.message,
        isConnectionError: error.isConnectionError,
        isAuthError: error.isAuthError,
      );
    } catch (_) {
      if (_disposed || requestId != _activeRequestId) return;
      _cancelProgressTimers();
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage:
            'Ocurrió un error inesperado al importar la receta. Inténtalo nuevamente.',
        isConnectionError: false,
        isAuthError: false,
      );
    }
  }

  /// Updates the editable draft recipe (title, servings, ingredients).
  void updateDraftRecipe(Recipe updated) {
    if (state.status != ImportStatus.review) return;
    ref.read(remoteRecipesCacheProvider.notifier).putAll([updated]);
    state = state.copyWith(
      draftRecipe: updated,
      savedNotice: false,
    );
  }

  /// Persists the current draft recipe into Mis Recetas + local storage.
  Recipe? saveDraftToLibrary() {
    final draft = state.draftRecipe;
    if (draft == null) return null;

    ref.read(recipesProvider.notifier).addRecipe(draft);
    ref.read(savedRecipeIdsProvider.notifier).save(draft.id);
    state = state.copyWith(savedNotice: true);
    return draft;
  }

  void reset() {
    _cancelProgressTimers();
    _activeRequestId++;
    state = const ImporterState();
  }

  void _cancelProgressTimers() {
    _step2Timer?.cancel();
    _step2Timer = null;
    _step3Timer?.cancel();
    _step3Timer = null;
  }
}

final importerProvider = NotifierProvider<ImporterNotifier, ImporterState>(
  ImporterNotifier.new,
);
