import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:chef_ia/core/constants/api_config.dart';
import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/providers/settings_provider.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/core/services/secure_storage_service.dart';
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
  _FakeImportService({required this.completer});

  final Completer<Recipe> completer;
  String? lastBaseUrl;
  String? lastUrl;

  @override
  Future<Recipe> extractRecipe({
    required String baseUrl,
    required String url,
  }) async {
    lastBaseUrl = baseUrl;
    lastUrl = url;
    return completer.future;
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

    test('forwards X-Gemini-Api-Key header when configured and maps 401 cleanly', () async {
      String? capturedHeader;
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        capturedHeader = options.headers['X-Gemini-Api-Key'] as String?;
        if (options.path.endsWith('/generate')) {
          return ResponseBody.fromString(
            jsonEncode(_extractedRecipe.toJson()),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'detail': 'Tu API key de Gemini no es válida o no tiene permisos (401/403). Revísala en Ajustes.',
          }),
          401,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service = RecipeImportService(
        dio: dio,
        geminiApiKeyProvider: () => 'AIzaSyTestUserKey123',
      );
      await service.generateRecipe(
        baseUrl: ApiConfig.defaultImportApiBaseUrl,
        query: 'ajiaco',
      );
      expect(capturedHeader, 'AIzaSyTestUserKey123');

      await expectLater(
        () => service.extractRecipe(
          baseUrl: ApiConfig.defaultImportApiBaseUrl,
          url: 'https://www.youtube.com/watch?v=demo123',
        ),
        throwsA(
          isA<RecipeImportException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', contains('Ajustes')),
        ),
      );
    });
  });

  testWidgets(
    'Importer shows step-by-step progress, editable preview, persists edited recipe, and uses Settings URL',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final completer = Completer<Recipe>();
      final fakeImportService = _FakeImportService(completer: completer);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            secureKeyStorageProvider.overrideWithValue(
              InMemorySecureKeyStorage(initialKey: 'test_gemini_key'),
            ),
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
        find.byKey(const Key('server_url_field')),
        150,
        scrollable: settingsScrollable,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('server_url_field'))),
        alignment: 0.3,
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('server_url_field')),
        'http://192.168.1.44:8000',
      );
      await Scrollable.ensureVisible(
        tester.element(find.text('Guardar URL')),
        alignment: 0.5,
      );
      await tester.pump();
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

      // Step-by-step progress card renders while backend works.
      await tester.scrollUntilVisible(
        find.text('Interpretando ingredientes y nutrición con IA...'),
        200,
        scrollable: importerScrollable,
      );
      await tester.pump();
      expect(find.text('Analizando enlace...'), findsOneWidget);
      expect(find.text('Extrayendo información del video...'), findsOneWidget);
      expect(
        find.text('Interpretando ingredientes y nutrición con IA...'),
        findsOneWidget,
      );
      expect(fakeImportService.lastBaseUrl, 'http://192.168.1.44:8000');

      // Complete extraction and verify editable preview.
      completer.complete(_extractedRecipe);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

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

  testWidgets(
    'Settings shows clean labels without RecipeMe, saves/toggles/deletes Gemini key, and Importer prompts Ir a Ajustes when key is missing',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final secureStorage = InMemorySecureKeyStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            secureKeyStorageProvider.overrideWithValue(secureStorage),
            recipeSearchRepositoryProvider.overrideWithValue(_EmptySearchRepo()),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Attempt to import without a saved Gemini key -> shows prompt with "Ir a Ajustes".
      await tester.tap(find.text('Importar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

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

      final importBtn = find.byIcon(Icons.download_for_offline_outlined);
      await tester.ensureVisible(importBtn);
      await tester.pump();
      await tester.tap(importBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.text(RecipeImportService.missingApiKeyMessage),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Ir a Ajustes'));
      await tester.pump();
      await tester.tap(find.text('Ir a Ajustes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify Settings screen has no "RecipeMe" and shows "API Key de Gemini" & "v1.1.0".
      expect(find.textContaining('RecipeMe'), findsNothing);
      expect(find.textContaining('opcional'), findsNothing);

      final settingsScrollable = find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Servidor de importación'),
        150,
        scrollable: settingsScrollable,
      );
      await tester.pump();
      expect(find.text('Servidor de importación'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Eliminar'),
        150,
        scrollable: settingsScrollable,
      );
      await tester.pump();
      expect(find.text('API Key de Gemini'), findsOneWidget);

      final keyFieldFinder = find.byKey(const Key('gemini_api_key_field'));
      await tester.ensureVisible(keyFieldFinder);
      await tester.pump();
      expect(tester.widget<TextField>(keyFieldFinder).obscureText, isTrue);

      await tester.tap(find.byTooltip('Mostrar API key'));
      await tester.pump();
      expect(tester.widget<TextField>(keyFieldFinder).obscureText, isFalse);

      await tester.enterText(keyFieldFinder, 'AIzaSyPersonalKey999');
      await Scrollable.ensureVisible(
        tester.element(find.text('Guardar')),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(await secureStorage.readGeminiApiKey(), 'AIzaSyPersonalKey999');
      expect(
        find.text('Activa: lista para usar funciones con IA.'),
        findsOneWidget,
      );

      await Scrollable.ensureVisible(
        tester.element(find.text('Eliminar')),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.text('Eliminar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(await secureStorage.readGeminiApiKey(), isNull);

      await tester.scrollUntilVisible(
        find.text('v1.1.0'),
        150,
        scrollable: settingsScrollable,
      );
      expect(find.text('v1.1.0'), findsOneWidget);
    },
  );
}
