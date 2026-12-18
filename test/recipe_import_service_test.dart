import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:chef_ia/core/constants/api_config.dart';
import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/providers/settings_provider.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/core/services/share_intent_service.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/features/importer/data/recipe_import_service.dart';
import 'package:chef_ia/features/importer/importer_providers.dart';
import 'package:chef_ia/features/importer/importer_screen.dart';
import 'package:chef_ia/features/settings/settings_screen.dart';
import 'package:chef_ia/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _EmptySearchRepo implements RecipeSearchRepository {
  @override
  Future<Recipe?> getRecipeById(String id) async => null;

  @override
  Future<List<Recipe>> getRandomRecipes({int limit = 10}) async => const [];

  @override
  Future<List<Recipe>> searchRecipes({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int page = 1,
  }) async => const [];
}

class _FakeImportService extends RecipeImportService {
  _FakeImportService({required this.streamController});

  final StreamController<ImportProgressEvent> streamController;
  String? lastBaseUrl;
  String? lastUrl;

  @override
  Stream<ImportProgressEvent> importRecipeStream({
    required String baseUrl,
    required String url,
  }) {
    lastBaseUrl = baseUrl;
    lastUrl = url;
    return streamController.stream;
  }

  @override
  Future<bool> checkHealth(String baseUrl) async => true;
}

const _extractedRecipe = Recipe(
  id: 'youtube_demo123',
  title: 'Pollo al Limón Express',
  description: 'Receta extraída con Gemini desde YouTube.',
  imageUrl: '',
  sourceUrl: 'https://www.youtube.com/watch?v=demo123',
  sourcePlatform: SourcePlatform.youtube,
  servings: 2,
  prepTimeMinutes: 10,
  cookTimeMinutes: 15,
  category: 'Cenas',
  ingredients: [
    Ingredient(
      name: 'Pechuga de pollo',
      amount: 1.5,
      unit: 'tazas',
      metricAmount: 300,
      metricUnit: 'g',
    ),
    Ingredient(
      name: 'Jugo de limón',
      amount: 2,
      unit: 'cdas',
      metricAmount: 30,
      metricUnit: 'ml',
    ),
  ],
  instructions: [
    'Dora el pollo en una sartén caliente.',
    'Añade el jugo de limón y reduce 3 minutos.',
  ],
  nutrition: NutritionInfo(
    calories: 380,
    proteinG: 36,
    carbsG: 8,
    fatG: 18,
    fiberG: 1,
    sugarG: 2,
    sodiumMg: 420,
  ),
);

void main() {
  group('ShareIntentService', () {
    test('extracts clean HTTP(S) URL from social share caption text', () {
      expect(
        ShareIntentService.extractUrlFromSharedText(
          '¡Mira esta receta increíble! https://www.instagram.com/reel/abc123/.',
        ),
        'https://www.instagram.com/reel/abc123/',
      );
      expect(
        ShareIntentService.extractUrlFromSharedText(
          'https://youtu.be/xyz987',
        ),
        'https://youtu.be/xyz987',
      );
    });
  });

  group('RecipeImportService', () {
    test('parses successful POST /extract payload into Recipe', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        expect(options.path, 'http://192.168.1.50:8000/extract');
        return ResponseBody.fromString(
          jsonEncode(_extractedRecipe.toJson()),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service = RecipeImportService(dio: dio);
      final result = await service.extractRecipe(
        baseUrl: 'http://192.168.1.50:8000/',
        url: 'https://www.youtube.com/watch?v=demo123',
      );

      expect(result.id, 'youtube_demo123');
      expect(result.title, 'Pollo al Limón Express');
      expect(result.sourcePlatform, SourcePlatform.youtube);
    });

    test('maps HTTP 400 and 422 backend errors with Spanish messages', () async {
      final dio400 = Dio();
      dio400.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'detail': 'URL no soportada.'}),
          400,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service400 = RecipeImportService(dio: dio400);
      await expectLater(
        () => service400.extractRecipe(
          baseUrl: 'http://localhost:8000',
          url: 'https://example.com',
        ),
        throwsA(
          isA<RecipeImportException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', 'URL no soportada.'),
        ),
      );

      final dio422 = Dio();
      dio422.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'detail': 'No detectamos una receta en este video.'}),
          422,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service422 = RecipeImportService(dio: dio422);
      await expectLater(
        () => service422.extractRecipe(
          baseUrl: 'http://localhost:8000',
          url: 'https://www.youtube.com/watch?v=music',
        ),
        throwsA(
          isA<RecipeImportException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having(
                (e) => e.message,
                'message',
                contains('No detectamos una receta'),
              ),
        ),
      );
    });

    test('maps connection errors cleanly in Spanish', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      });

      final service = RecipeImportService(dio: dio);
      await expectLater(
        () => service.extractRecipe(
          baseUrl: 'http://192.168.1.99:8000',
          url: 'https://www.youtube.com/watch?v=demo',
        ),
        throwsA(
          isA<RecipeImportException>()
              .having((e) => e.isConnectionError, 'isConnectionError', true)
              .having(
                (e) => e.message,
                'message',
                contains('No se pudo conectar al servidor'),
              ),
        ),
      );
    });

    test('uses Render production URL by default and >=60s timeouts for cold starts', () async {
      expect(
        ApiConfig.defaultImportApiBaseUrl,
        'https://chefia-iodb.onrender.com',
      );
      expect(ApiConfig.connectTimeout.inSeconds, greaterThanOrEqualTo(60));
      expect(ApiConfig.sendTimeout.inSeconds, greaterThanOrEqualTo(60));
      expect(ApiConfig.aiReceiveTimeout.inSeconds, greaterThanOrEqualTo(60));
      expect(ApiConfig.healthTimeout.inSeconds, greaterThanOrEqualTo(60));

      Duration? generateReceiveTimeout;
      Duration? adaptReceiveTimeout;
      Duration? healthReceiveTimeout;

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.path.endsWith('/generate')) {
          generateReceiveTimeout = options.receiveTimeout;
          return ResponseBody.fromString(
            jsonEncode(_extractedRecipe.toJson()),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        if (options.path.endsWith('/adapt')) {
          adaptReceiveTimeout = options.receiveTimeout;
          return ResponseBody.fromString(
            jsonEncode({
              'feasible': false,
              'message': 'No viable.',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        healthReceiveTimeout = options.receiveTimeout;
        return ResponseBody.fromString(
          jsonEncode({'status': 'ok'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service = RecipeImportService(dio: dio);
      await service.generateRecipe(
        baseUrl: ApiConfig.defaultImportApiBaseUrl,
        query: 'ajiaco',
      );
      await service.adaptRecipe(
        baseUrl: ApiConfig.defaultImportApiBaseUrl,
        recipe: _extractedRecipe,
        targetDiet: DietTag.keto,
      );
      final healthy = await service.checkHealth(
        ApiConfig.defaultImportApiBaseUrl,
      );

      expect(healthy, isTrue);
      expect(generateReceiveTimeout?.inSeconds, greaterThanOrEqualTo(60));
      expect(adaptReceiveTimeout?.inSeconds, greaterThanOrEqualTo(60));
      expect(healthReceiveTimeout?.inSeconds, greaterThanOrEqualTo(60));
    });

    test('detects private local IPs and migrates stale URLs to Render production URL', () async {
      expect(ApiConfig.isLocalPrivateUrl('http://192.168.20.115:8000'), isTrue);
      expect(ApiConfig.isLocalPrivateUrl('http://10.0.2.2:8000'), isTrue);
      expect(ApiConfig.isLocalPrivateUrl('http://127.0.0.1:8000'), isTrue);
      expect(ApiConfig.isLocalPrivateUrl('http://localhost:8000'), isTrue);
      expect(
        ApiConfig.isLocalPrivateUrl('https://chefia-iodb.onrender.com'),
        isFalse,
      );

      // In release mode, any stored local URL is always replaced by Render production URL.
      final releaseResolved = ApiConfig.resolveStartupBaseUrl(
        storedUrl: 'http://192.168.20.115:8000',
        isReleaseMode: true,
        hasMigratedProdUrl: true,
      );
      expect(releaseResolved.url, 'https://chefia-iodb.onrender.com');
      expect(releaseResolved.wasMigrated, isTrue);

      // On first launch after upgrading from an old local build, SettingsNotifier migrates
      // and persists the Render production URL in SharedPreferences.
      SharedPreferences.setMockInitialValues({
        'chefia_import_api_base_url_v1': 'http://192.168.20.115:8000',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final settings = container.read(settingsProvider);
      expect(settings.importApiBaseUrl, 'https://chefia-iodb.onrender.com');
      expect(
        prefs.getString('chefia_import_api_base_url_v1'),
        'https://chefia-iodb.onrender.com',
      );
      expect(prefs.getBool('chefia_migrated_prod_url_v1'), isTrue);
    });

    test('parses NDJSON progress events from POST /import-stream', () async {
      final ndjson = [
        jsonEncode({
          'stage': 'level1_meta',
          'progress': 0.2,
          'eta_seconds': 8,
          'message': 'Leyendo descripción y subtítulos...',
        }),
        jsonEncode({
          'stage': 'level2a_audio',
          'progress': 0.4,
          'eta_seconds': 20,
          'message': 'Sin texto suficiente. Escuchando audio del video...',
        }),
        jsonEncode({
          'stage': 'done',
          'progress': 1.0,
          'eta_seconds': 0,
          'message': '¡Receta lista!',
          'recipe': _extractedRecipe.toJson(),
        }),
      ].join('\n');

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        expect(options.path, 'https://chefia-iodb.onrender.com/import-stream');
        return ResponseBody.fromString(
          '$ndjson\n',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/x-ndjson'],
          },
        );
      });

      final service = RecipeImportService(dio: dio);
      final events = await service
          .importRecipeStream(
            baseUrl: 'https://chefia-iodb.onrender.com',
            url: 'https://www.youtube.com/watch?v=demo123',
          )
          .toList();

      expect(events.length, 3);
      expect(events[0].stage, 'level1_meta');
      expect(events[0].etaSeconds, 8);
      expect(events[1].stage, 'level2a_audio');
      expect(events[1].progress, 0.4);
      expect(events[2].isDone, isTrue);
      expect(events[2].recipe?.title, 'Pollo al Limón Express');
    });
  });

  testWidgets(
    'Importer streams live progress bar with ETA, editable preview, persists edited recipe, and uses Settings URL',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final streamController = StreamController<ImportProgressEvent>.broadcast();
      addTearDown(streamController.close);
      final fakeImportService = _FakeImportService(
        streamController: streamController,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(_EmptySearchRepo()),
            recipeImportServiceProvider.overrideWithValue(fakeImportService),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Configure custom server URL in Ajustes and verify persistence.
      await tester.tap(find.text('Ajustes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final settingsScrollable = find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Guardar URL'),
        250,
        scrollable: settingsScrollable,
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(TextField),
        ),
        'http://192.168.1.44:8000',
      );
      await tester.tap(find.text('Guardar URL'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(
        prefs.getString('chefia_import_api_base_url_v1'),
        'http://192.168.1.44:8000',
      );

      // Switch to Importar tab and submit a YouTube link.
      await tester.tap(find.text('Importar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final importerScrollable = find
          .descendant(
            of: find.byType(ImporterScreen),
            matching: find.byType(Scrollable),
          )
          .first;

      await tester.enterText(
        find
            .descendant(
              of: find.byType(ImporterScreen),
              matching: find.byType(TextField),
            )
            .first,
        'https://www.youtube.com/watch?v=demo123',
      );
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('Servidor: http://192.168.1.44:8000'),
        150,
        scrollable: importerScrollable,
      );
      await tester.pump();
      expect(find.text('Servidor: http://192.168.1.44:8000'), findsOneWidget);

      final importButton = find.byIcon(Icons.download_for_offline_outlined);
      await tester.ensureVisible(importButton);
      await tester.pump();
      await tester.tap(importButton);
      await tester.pump();

      // Emit Level 1 and Level 2A progress events and verify live bar + ETA + slow notice.
      streamController.add(
        const ImportProgressEvent(
          stage: 'level1_meta',
          progress: 0.2,
          etaSeconds: 8,
          message: 'Leyendo descripción y subtítulos...',
        ),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Leyendo descripción y subtítulos...'),
        200,
        scrollable: importerScrollable,
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Tiempo estimado: ~8 s'), findsOneWidget);
      expect(fakeImportService.lastBaseUrl, 'http://192.168.1.44:8000');

      streamController.add(
        const ImportProgressEvent(
          stage: 'level2a_audio',
          progress: 0.4,
          etaSeconds: 20,
          message: 'Sin texto suficiente. Escuchando audio del video...',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Sin texto suficiente. Escuchando audio del video...'),
        findsOneWidget,
      );
      expect(find.text('Tiempo estimado: ~19 s'), findsOneWidget);
      expect(
        find.textContaining('El servidor puede tardar un poco'),
        findsOneWidget,
      );

      // Complete extraction and verify editable preview.
      streamController.add(
        const ImportProgressEvent(
          stage: 'done',
          progress: 1.0,
          etaSeconds: 0,
          message: '¡Receta lista!',
          recipe: _extractedRecipe,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(LinearProgressIndicator), findsNothing);

      final titleField = find.widgetWithText(TextField, 'Pollo al Limón Express');
      await tester.scrollUntilVisible(
        titleField,
        200,
        scrollable: importerScrollable,
      );
      await tester.enterText(titleField, 'Pollo al Limón de la Casa');
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('Guardar en Mis Recetas'),
        250,
        scrollable: importerScrollable,
      );
      await tester.tap(find.text('Guardar en Mis Recetas'));
      await tester.pump();

      // Verify edited recipe is persisted and visible in Mis recetas.
      await tester.tap(find.text('Mis recetas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Pollo al Limón de la Casa'), findsOneWidget);
    },
  );
}
