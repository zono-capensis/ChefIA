import 'dart:convert';
import 'dart:math';

import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/features/explore/data/latam_recipe_catalog.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/data/remote_recipe_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/features/splash/app_bootstrap.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAssetBundle extends CachingAssetBundle {
  _StubAssetBundle(this.jsonPayload);

  final String jsonPayload;

  @override
  Future<ByteData> load(String key) async => ByteData(0);

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      jsonPayload;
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

const _sampleLatamRecipes = [
  Recipe(
    id: 'latam_co_01_ajiaco_santafereno',
    title: 'Ajiaco santafereño',
    description: 'Sopa tradicional bogotana con pollo, tres papas y guascas.',
    imageUrl: '',
    sourceUrl: '',
    sourcePlatform: SourcePlatform.api,
    servings: 4,
    prepTimeMinutes: 20,
    cookTimeMinutes: 45,
    category: 'Almuerzos',
    region: 'Colombia',
    ingredients: [
      Ingredient(
        name: 'Pechuga de pollo',
        amount: 2,
        unit: 'unidades',
        metricAmount: 500,
        metricUnit: 'g',
      ),
      Ingredient(
        name: 'Papa criolla',
        amount: 2,
        unit: 'tazas',
        metricAmount: 350,
        metricUnit: 'g',
      ),
      Ingredient(
        name: 'Guascas',
        amount: 3,
        unit: 'cdas',
        metricAmount: 20,
        metricUnit: 'g',
      ),
    ],
    instructions: [
      'Cocina el pollo con cebolla y ajo hasta que esté tierno.',
      'Agrega las papas peladas al caldo hirviendo.',
      'Incorpora las guascas al final y sirve caliente.',
    ],
    nutrition: NutritionInfo(
      calories: 420,
      proteinG: 32,
      carbsG: 52,
      fatG: 9,
      fiberG: 6,
      sugarG: 3,
      sodiumMg: 580,
    ),
  ),
  Recipe(
    id: 'latam_latam_01_ceviche_peruano',
    title: 'Ceviche clásico peruano',
    description: 'Pescado fresco marinado en jugo de limón, cebolla morada y ají.',
    imageUrl: '',
    sourceUrl: '',
    sourcePlatform: SourcePlatform.api,
    servings: 4,
    prepTimeMinutes: 20,
    cookTimeMinutes: 0,
    category: 'Saludable',
    region: 'Perú',
    ingredients: [
      Ingredient(
        name: 'Filete de pescado blanco',
        amount: 2,
        unit: 'tazas',
        metricAmount: 500,
        metricUnit: 'g',
      ),
      Ingredient(
        name: 'Jugo de limón',
        amount: 0.75,
        unit: 'taza',
        metricAmount: 180,
        metricUnit: 'ml',
      ),
      Ingredient(
        name: 'Cebolla morada en plumas',
        amount: 1,
        unit: 'taza',
        metricAmount: 120,
        metricUnit: 'g',
      ),
    ],
    instructions: [
      'Corta el pescado fresco en cubos uniformes y sazona con sal.',
      'Añade el jugo de limón recién exprimido y deja curar 5 minutos.',
      'Mezcla con cebolla morada, cilantro y sirve frío.',
    ],
    nutrition: NutritionInfo(
      calories: 290,
      proteinG: 30,
      carbsG: 16,
      fatG: 6,
      fiberG: 2,
      sugarG: 3,
      sodiumMg: 480,
    ),
  ),
];

void main() {
  group('LatamRecipeCatalog', () {
    final catalog = LatamRecipeCatalog(preloadedRecipes: _sampleLatamRecipes);

    test('searches ignoring accents across titles, ingredients, and regions', () async {
      final byTitle = await catalog.search(query: 'ajiaco santafereno');
      expect(byTitle.length, 1);
      expect(byTitle.first.id, 'latam_co_01_ajiaco_santafereno');

      final byIngredient = await catalog.search(query: 'guascas');
      expect(byIngredient.length, 1);
      expect(byIngredient.first.title, 'Ajiaco santafereño');

      final byRegion = await catalog.search(query: 'peru');
      expect(byRegion.length, 1);
      expect(byRegion.first.title, 'Ceviche clásico peruano');
    });

    test('matches pantry ingredients and interleaves Colombia + Latam variety', () async {
      final pantryResults = await catalog.search(
        pantryIngredients: const ['pollo', 'papa'],
      );
      expect(pantryResults.length, 1);
      expect(pantryResults.first.title, 'Ajiaco santafereño');

      final varied = await catalog.getVariedRecipes(
        limit: 2,
        random: Random(42),
      );
      expect(varied.length, 2);
      expect(varied.map((r) => r.region), containsAll(['Colombia', 'Perú']));
    });
  });

  group('RemoteRecipeRepository hybrid search', () {
    test('combines local Latam catalog with TheMealDB without duplicating titles', () async {
      final catalog = LatamRecipeCatalog(preloadedRecipes: _sampleLatamRecipes);
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.uri.path.endsWith('search.php')) {
          return ResponseBody.fromString(
            jsonEncode({
              'meals': [
                {
                  'idMeal': '77777',
                  'strMeal': 'Ajiaco santafereño',
                  'strCategory': 'Chicken',
                  'strInstructions':
                      '1. Cook chicken in pot with herbs. 2. Add potatoes and simmer.',
                  'strIngredient1': 'Chicken',
                  'strMeasure1': '400g',
                },
                {
                  'idMeal': '77778',
                  'strMeal': 'Chicken Potato Soup',
                  'strCategory': 'Chicken',
                  'strInstructions':
                      '1. Brown chicken pieces in olive oil. 2. Simmer with potatoes and broth until tender.',
                  'strIngredient1': 'Chicken',
                  'strMeasure1': '400g',
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({'meals': null}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = RemoteRecipeRepository(
        dio: dio,
        latamCatalog: catalog,
        spoonacularApiKey: '',
      );
      final results = await repo.searchRecipes(query: 'ajiaco');

      // Local Ajiaco is kept first, duplicate title from remote is skipped, unique remote is appended.
      expect(results.length, 2);
      expect(results.first.id, 'latam_co_01_ajiaco_santafereno');
      expect(results.last.id, 'mealdb_77778');
    });

    test('returns local Latam catalog matches gracefully when offline', () async {
      final catalog = LatamRecipeCatalog(preloadedRecipes: _sampleLatamRecipes);
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      });

      final repo = RemoteRecipeRepository(
        dio: dio,
        latamCatalog: catalog,
        spoonacularApiKey: '',
      );

      final offlineSearch = await repo.searchRecipes(query: 'ceviche');
      expect(offlineSearch.length, 1);
      expect(offlineSearch.first.title, 'Ceviche clásico peruano');

      final offlineDiscover = await repo.getRandomRecipes(limit: 4);
      expect(offlineDiscover.length, 2);
    });
  });

  group('Startup & isolate loading', () {
    test('LatamRecipeCatalog parses JSON off the UI thread via compute()', () async {
      final rawJson = jsonEncode(
        _sampleLatamRecipes.map((r) => r.toJson()).toList(),
      );
      final catalog = LatamRecipeCatalog(bundle: _StubAssetBundle(rawJson));
      final loaded = await catalog.loadAll();
      expect(loaded.length, 2);
      expect(loaded.first.title, 'Ajiaco santafereño');
    });

    testWidgets(
      'ChefIaBootstrapApp renders animated splash immediately then transitions to Explore',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ChefIaBootstrapApp(
            prefsLoader: () async => prefs,
            minSplashDuration: const Duration(milliseconds: 300),
            extraOverrides: [
              recipeSearchRepositoryProvider.overrideWithValue(
                _EmptySearchRepo(),
              ),
            ],
          ),
        );

        // Immediately shows animated splash on frame 0 without blocking main().
        expect(find.byType(ChefIaSplashView), findsOneWidget);
        expect(find.text('ChefIA'), findsOneWidget);
        expect(find.text('Tu cocina inteligente'), findsOneWidget);

        // After bootstrap completes, smoothly transitions into Explorar.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(ChefIaSplashView), findsNothing);
        expect(find.text('¿Qué vamos a cocinar hoy?'), findsOneWidget);
      },
    );
  });
}
