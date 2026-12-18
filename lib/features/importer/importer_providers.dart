import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';

enum ImportStatus { idle, analyzing, success, error }

class ImporterState {
  const ImporterState({
    this.url = '',
    this.status = ImportStatus.idle,
    this.detectedPlatform,
    this.importedRecipe,
    this.errorMessage,
  });

  final String url;
  final ImportStatus status;
  final SourcePlatform? detectedPlatform;
  final Recipe? importedRecipe;
  final String? errorMessage;

  ImporterState copyWith({
    String? url,
    ImportStatus? status,
    SourcePlatform? detectedPlatform,
    bool clearPlatform = false,
    Recipe? importedRecipe,
    bool clearRecipe = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ImporterState(
      url: url ?? this.url,
      status: status ?? this.status,
      detectedPlatform: clearPlatform
          ? null
          : (detectedPlatform ?? this.detectedPlatform),
      importedRecipe: clearRecipe
          ? null
          : (importedRecipe ?? this.importedRecipe),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ImporterNotifier extends Notifier<ImporterState> {
  @override
  ImporterState build() => const ImporterState();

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
    );
  }

  Future<void> importMockRecipe() async {
    final trimmed = state.url.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage:
            'Pega primero un enlace de YouTube, Instagram, TikTok o Facebook.',
      );
      return;
    }

    final platform = SourcePlatform.detectFromUrl(trimmed);
    if (platform == null) {
      state = state.copyWith(
        status: ImportStatus.error,
        errorMessage:
            'Por ahora admitimos enlaces de YouTube, Instagram, TikTok o Facebook.',
      );
      return;
    }

    state = state.copyWith(
      status: ImportStatus.analyzing,
      detectedPlatform: platform,
      clearError: true,
      clearRecipe: true,
    );

    // Simulated extraction latency for Phase 1 mock UX.
    await Future<void>.delayed(const Duration(milliseconds: 900));

    final mockImported = _buildMockImportedRecipe(
      platform: platform,
      sourceUrl: trimmed,
    );

    ref.read(recipesProvider.notifier).addRecipe(mockImported);

    state = state.copyWith(
      status: ImportStatus.success,
      importedRecipe: mockImported,
    );
  }

  void reset() {
    state = const ImporterState();
  }

  Recipe _buildMockImportedRecipe({
    required SourcePlatform platform,
    required String sourceUrl,
  }) {
    final id = 'importada-${platform.name}';
    return Recipe(
      id: id,
      title: switch (platform) {
        SourcePlatform.youtube => 'Pollo al Limón y Hierbas en Una Sola Sartén',
        SourcePlatform.instagram =>
          'Tostadas Crujientes de Aguacate y Huevo Pochado',
        SourcePlatform.tiktok => 'Fideos Cremosos de Maní y Ajonjolí en 15 Min',
        SourcePlatform.facebook => 'Empanadas Caseras de Carne Jugosa al Horno',
        _ => 'Receta Importada con ChefIA',
      },
      description:
          'Receta generada en modo demostración desde ${platform.label} con ingredientes normalizados a medidas caseras y métricas, pasos ordenados y tabla nutricional estimada.',
      imageUrl: switch (platform) {
        SourcePlatform.youtube =>
          'https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?auto=format&fit=crop&w=1000&q=80',
        SourcePlatform.instagram =>
          'https://images.unsplash.com/photo-1525351484163-7529414344d8?auto=format&fit=crop&w=1000&q=80',
        SourcePlatform.tiktok =>
          'https://images.unsplash.com/photo-1552611052-33e04de081de?auto=format&fit=crop&w=1000&q=80',
        _ =>
          'https://images.unsplash.com/photo-1504674900247-0877df9cc836?auto=format&fit=crop&w=1000&q=80',
      },
      sourceUrl: sourceUrl,
      sourcePlatform: platform,
      servings: 2,
      prepTimeMinutes: 10,
      cookTimeMinutes: 15,
      category: 'Cenas',
      ingredients: const [
        Ingredient(
          name: 'Ingrediente principal proteico',
          amount: 1.5,
          unit: 'tazas',
          metricAmount: 300,
          metricUnit: 'g',
        ),
        Ingredient(
          name: 'Aceite de oliva virgen extra',
          amount: 1.5,
          unit: 'cdas',
          metricAmount: 22,
          metricUnit: 'ml',
        ),
        Ingredient(
          name: 'Ajo fresco picado',
          amount: 2,
          unit: 'cdtas',
          metricAmount: 10,
          metricUnit: 'g',
        ),
        Ingredient(
          name: 'Jugo de limón fresco',
          amount: 2,
          unit: 'cdas',
          metricAmount: 30,
          metricUnit: 'ml',
        ),
        Ingredient(
          name: 'Caldo suave o agua tibia',
          amount: 0.5,
          unit: 'taza',
          metricAmount: 120,
          metricUnit: 'ml',
        ),
        Ingredient(
          name: 'Hierbas frescas picadas (perejil o cilantro)',
          amount: 3,
          unit: 'cdas',
          metricAmount: 12,
          metricUnit: 'g',
          optional: true,
        ),
      ],
      instructions: const [
        'Prepara todos los ingredientes y mide las porciones antes de encender el fuego.',
        'Calienta el aceite de oliva en una sartén amplia a fuego medio-alto y dora el ingrediente principal por ambos lados.',
        'Baja el fuego, añade el ajo picado y sofríe 45 segundos sin dejar que se queme.',
        'Desglasa con el jugo de limón y el caldo, dejando reducir 4 minutos hasta lograr una salsa ligera.',
        'Sirve caliente y termina con hierbas frescas picadas al gusto.',
      ],
      nutrition: const NutritionInfo(
        calories: 430,
        proteinG: 31.0,
        carbsG: 24.5,
        fatG: 21.8,
        fiberG: 4.2,
        sugarG: 3.9,
        sodiumMg: 490,
      ),
    );
  }
}

final importerProvider = NotifierProvider<ImporterNotifier, ImporterState>(
  ImporterNotifier.new,
);
