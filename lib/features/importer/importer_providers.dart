import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/providers/settings_provider.dart';
import 'data/recipe_import_service.dart';

/// Provider for the FastAPI recipe extractor client (easily overridable in tests).
final recipeImportServiceProvider = Provider<RecipeImportService>(
  (ref) => RecipeImportService(),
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
    this.stage = 'connecting',
    this.progress = 0.0,
    this.etaSeconds = 0,
    this.elapsedSeconds = 0,
    this.statusMessage = '',
    this.detectedPlatform,
    this.draftRecipe,
    this.errorMessage,
    this.isConnectionError = false,
    this.receivedFromShare = false,
    this.savedNotice = false,
  });

  final String url;
  final ImportStatus status;
  final ImportProgressStep progressStep;
  final String stage;
  final double progress;
  final int etaSeconds;
  final int elapsedSeconds;
  final String statusMessage;
  final SourcePlatform? detectedPlatform;
  final Recipe? draftRecipe;
  final String? errorMessage;
  final bool isConnectionError;
  final bool receivedFromShare;
  final bool savedNotice;

  /// True when the request is taking longer than a quick Level 1 pass (cold start or multimodal).
  bool get showSlowNotice =>
      status == ImportStatus.loading &&
      (elapsedSeconds >= 8 ||
          stage == 'level2a_audio' ||
          stage == 'level2b_video');

  ImporterState copyWith({
    String? url,
    ImportStatus? status,
    ImportProgressStep? progressStep,
    String? stage,
    double? progress,
    int? etaSeconds,
    int? elapsedSeconds,
    String? statusMessage,
    SourcePlatform? detectedPlatform,
    bool clearPlatform = false,
    Recipe? draftRecipe,
    bool clearDraft = false,
    String? errorMessage,
    bool clearError = false,
    bool? isConnectionError,
    bool? receivedFromShare,
    bool? savedNotice,
  }) {
    return ImporterState(
      url: url ?? this.url,
      status: status ?? this.status,
      progressStep: progressStep ?? this.progressStep,
      stage: stage ?? this.stage,
      progress: progress ?? this.progress,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      statusMessage: statusMessage ?? this.statusMessage,
      detectedPlatform: clearPlatform
          ? null
          : (detectedPlatform ?? this.detectedPlatform),
      draftRecipe: clearDraft ? null : (draftRecipe ?? this.draftRecipe),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isConnectionError: isConnectionError ?? this.isConnectionError,
      receivedFromShare: receivedFromShare ?? this.receivedFromShare,
      savedNotice: savedNotice ?? this.savedNotice,
    );
  }
}

class ImporterNotifier extends Notifier<ImporterState> {
  Timer? _countdownTimer;
  StreamSubscription<ImportProgressEvent>? _importSubscription;
  int _activeRequestId = 0;
  bool _disposed = false;

  @override
  ImporterState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _cancelActiveImport();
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
      );
      return;
    }

    _cancelActiveImport();
    final requestId = ++_activeRequestId;

    state = state.copyWith(
      status: ImportStatus.loading,
      progressStep: ImportProgressStep.analyzingLink,
      stage: 'connecting',
      progress: 0.1,
      etaSeconds: 10,
      elapsedSeconds: 0,
      statusMessage: 'Conectando con ChefIA...',
      detectedPlatform: platform,
      clearError: true,
      clearDraft: true,
      isConnectionError: false,
      savedNotice: false,
    );

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed ||
          requestId != _activeRequestId ||
          state.status != ImportStatus.loading) {
        return;
      }
      final nextEta = state.etaSeconds > 1 ? state.etaSeconds - 1 : 1;
      state = state.copyWith(
        etaSeconds: nextEta,
        elapsedSeconds: state.elapsedSeconds + 1,
      );
    });

    final baseUrl = ref.read(settingsProvider).importApiBaseUrl;
    final service = ref.read(recipeImportServiceProvider);
    final doneCompleter = Completer<void>();
    var completed = false;

    void finish() {
      if (!doneCompleter.isCompleted) {
        doneCompleter.complete();
      }
    }

    _importSubscription = service
        .importRecipeStream(baseUrl: baseUrl, url: trimmed)
        .listen(
          (event) {
            if (_disposed || requestId != _activeRequestId || completed) return;

            if (event.isDone) {
              completed = true;
              final extracted = event.recipe!;
              _cancelActiveImport();
              ref.read(remoteRecipesCacheProvider.notifier).putAll([extracted]);
              state = state.copyWith(
                status: ImportStatus.review,
                stage: 'done',
                progress: 1.0,
                etaSeconds: 0,
                statusMessage: '¡Receta lista!',
                draftRecipe: extracted,
                clearError: true,
                isConnectionError: false,
              );
              finish();
              return;
            }

            state = state.copyWith(
              stage: event.stage.isNotEmpty ? event.stage : state.stage,
              progress: event.progress > 0 ? event.progress : state.progress,
              etaSeconds: event.etaSeconds > 0 ? event.etaSeconds : 1,
              statusMessage: event.message.isNotEmpty
                  ? event.message
                  : state.statusMessage,
              progressStep: _mapStageToStep(event.stage),
            );
          },
          onError: (Object error) {
            if (_disposed || requestId != _activeRequestId || completed) return;
            completed = true;
            _cancelActiveImport();
            if (error is RecipeImportException) {
              state = state.copyWith(
                status: ImportStatus.error,
                errorMessage: error.message,
                isConnectionError: error.isConnectionError,
              );
            } else {
              state = state.copyWith(
                status: ImportStatus.error,
                errorMessage:
                    'Ocurrió un error inesperado al importar la receta. Inténtalo nuevamente o pega la descripción manualmente.',
                isConnectionError: false,
              );
            }
            finish();
          },
          onDone: () {
            if (_disposed || requestId != _activeRequestId || completed) {
              finish();
              return;
            }
            completed = true;
            _cancelActiveImport();
            state = state.copyWith(
              status: ImportStatus.error,
              errorMessage:
                  'No recibimos la receta final del servidor. Inténtalo de nuevo o pega la descripción manualmente.',
              isConnectionError: true,
            );
            finish();
          },
          cancelOnError: true,
        );

    await doneCompleter.future;
  }

  static ImportProgressStep _mapStageToStep(String stage) {
    return switch (stage) {
      'level1_meta' => ImportProgressStep.extractingVideo,
      'level1_ai' ||
      'level2a_audio' ||
      'level2b_video' => ImportProgressStep.parsingWithAi,
      _ => ImportProgressStep.analyzingLink,
    };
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
    _cancelActiveImport();
    _activeRequestId++;
    state = const ImporterState();
  }

  void _cancelActiveImport() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    final sub = _importSubscription;
    _importSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
  }
}

final importerProvider = NotifierProvider<ImporterNotifier, ImporterState>(
  ImporterNotifier.new,
);
