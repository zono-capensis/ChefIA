import 'dart:convert';
import 'dart:typed_data';

import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/core/services/secure_storage_service.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/features/importer/data/recipe_import_service.dart';
import 'package:chef_ia/features/importer/importer_providers.dart';
import 'package:chef_ia/features/recipe_detail/cooking_mode_screen.dart';
import 'package:chef_ia/features/recipe_detail/recipe_detail_screen.dart';
import 'package:chef_ia/features/shopping_list/shopping_list_screen.dart';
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

class _FixedSearchRepo implements RecipeSearchRepository {
  const _FixedSearchRepo(this.recipes);

  final List<Recipe> recipes;

  @override
  Future<Recipe?> getRecipeById(String id) async {
    for (final r in recipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  Future<List<Recipe>> getRandomRecipes({int limit = 10}) async => recipes;

  @override
  Future<List<Recipe>> searchRecipes({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int page = 1,
  }) async => recipes;
}

class _FakeTranslateImportService extends RecipeImportService {
  _FakeTranslateImportService(this.translatedRecipe);

  final Recipe translatedRecipe;
  int translateCalls = 0;

  @override
  Future<Recipe> translateRecipe({
    required String baseUrl,
    required Recipe recipe,
  }) async {
    translateCalls += 1;
    return translatedRecipe;
  }
}

const _englishApiRecipe = Recipe(
  id: 'mealdb_52772',
  title: 'Teriyaki Chicken Casserole',
  description: 'Japanese chicken dish with ginger and soy sauce.',
  imageUrl: '',
  sourceUrl: 'https://example.com/teriyaki',
  sourcePlatform: SourcePlatform.api,
  servings: 4,
  prepTimeMinutes: 15,
  cookTimeMinutes: 25,
  category: 'Almuerzos',
  ingredients: [
    Ingredient(
      name: 'Chicken breast',
      amount: 2,
      unit: 'tazas',
      metricAmount: 400,
      metricUnit: 'g',
    ),
    Ingredient(
      name: 'Soy sauce',
      amount: 3,
      unit: 'cdas',
      metricAmount: 45,
      metricUnit: 'ml',
    ),
  ],
  instructions: [
    'Preheat oven to 180 C.',
    'Bake chicken with teriyaki sauce for 25 minutes.',
  ],
  nutrition: NutritionInfo(
    calories: 480,
    proteinG: 38.0,
    carbsG: 32.0,
    fatG: 16.5,
    fiberG: 2.0,
    sugarG: 9.0,
    sodiumMg: 720,
  ),
);

const _spanishTranslatedRecipe = Recipe(
  id: 'mealdb_52772',
  title: 'Cazuela de Pollo Teriyaki',
  description: 'Plato japonés de pollo con jengibre y salsa de soya.',
  imageUrl: '',
  sourceUrl: 'https://example.com/teriyaki',
  sourcePlatform: SourcePlatform.api,
  servings: 4,
  prepTimeMinutes: 15,
  cookTimeMinutes: 25,
  category: 'Almuerzos',
  ingredients: [
    Ingredient(
      name: 'Pechuga de pollo',
      amount: 2,
      unit: 'tazas',
      metricAmount: 400,
      metricUnit: 'g',
    ),
    Ingredient(
      name: 'Salsa de soya',
      amount: 3,
      unit: 'cdas',
      metricAmount: 45,
      metricUnit: 'ml',
    ),
  ],
  instructions: [
    'Precalienta el horno a 180 °C.',
    'Hornea el pollo con la salsa teriyaki durante 25 minutos.',
  ],
  nutrition: NutritionInfo(
    calories: 480,
    proteinG: 38.0,
    carbsG: 32.0,
    fatG: 16.5,
    fiberG: 2.0,
    sugarG: 9.0,
    sodiumMg: 720,
  ),
);

void main() {
  test('RecipeImportService.translateRecipe posts to /translate and parses Spanish recipe', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter((options) async {
      expect(options.path, 'http://localhost:8000/translate');
      return ResponseBody.fromString(
        jsonEncode(_spanishTranslatedRecipe.toJson()),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });

    final service = RecipeImportService(dio: dio);
    final translated = await service.translateRecipe(
      baseUrl: 'http://localhost:8000',
      recipe: _englishApiRecipe,
    );

    expect(translated.title, 'Cazuela de Pollo Teriyaki');
    expect(translated.ingredients.first.name, 'Pechuga de pollo');
    expect(translated.ingredients.first.metricAmount, 400);
    expect(translated.nutrition.calories, 480);
  });

  testWidgets(
    'RecipeDetailScreen translates English API recipe to Spanish and saves translated version',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeService = _FakeTranslateImportService(_spanishTranslatedRecipe);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            secureKeyStorageProvider.overrideWithValue(
              InMemorySecureKeyStorage(initialKey: 'test_gemini_key'),
            ),
            recipeSearchRepositoryProvider.overrideWithValue(
              const _FixedSearchRepo([_englishApiRecipe]),
            ),
            recipeImportServiceProvider.overrideWithValue(fakeService),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Search for the English API recipe in Explorar and open it.
      await tester.enterText(find.byType(TextField).first, 'teriyaki');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Teriyaki Chicken Casserole').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RecipeDetailScreen), findsOneWidget);
      expect(find.text('Traducir al español'), findsOneWidget);

      await tester.tap(find.text('Traducir al español'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(fakeService.translateCalls, 1);
      expect(find.text('Cazuela de Pollo Teriyaki'), findsOneWidget);
      expect(find.text('Traducir al español'), findsNothing);

      // Save translated recipe to Mis Recetas.
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      expect(find.text('Guardada'), findsOneWidget);
    },
  );

  testWidgets(
    'Cooking Mode syncs completed steps and Shopping List adds only missing ingredients',
    (WidgetTester tester) async {
      // User already has Avena in Mi Despensa -> Avena en hojuelas should NOT be added to shopping list.
      SharedPreferences.setMockInitialValues({
        'chefia_pantry_items_v1': ['avena'],
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(
              const _FixedSearchRepo([]),
            ),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final pancakes = find.text('Panqueques Esponjosos de Banano y Avena');
      await tester.scrollUntilVisible(
        pancakes,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(pancakes.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RecipeDetailScreen), findsOneWidget);

      // 1. Open Cooking Mode, toggle screen-on, complete Step 1, and exit.
      await tester.ensureVisible(find.text('Modo Cocina'));
      await tester.pump();
      await tester.tap(find.text('Modo Cocina'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(CookingModeScreen), findsOneWidget);
      expect(find.text('PASO 1'), findsOneWidget);
      expect(find.text('Pantalla encendida'), findsOneWidget);

      await tester.tap(find.text('Completar paso y continuar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Exit Cooking Mode and verify completed step synced back to RecipeDetailScreen.
      await tester.tap(find.byTooltip('Salir de Modo Cocina'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      final detailScrollable = find
          .descendant(
            of: find.byType(RecipeDetailScreen),
            matching: find.byType(Scrollable),
          )
          .first;

      // 2. Add missing ingredients to Shopping List (6 of 7 ingredients; Avena is already in pantry).
      await tester.scrollUntilVisible(
        find.text('Agregar a lista de compras (6 faltantes)'),
        250,
        scrollable: detailScrollable,
      );
      await tester.pump();
      await tester.tap(find.text('Agregar a lista de compras (6 faltantes)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Open Shopping List via SnackBar action and verify persisted items.
      await tester.tap(find.text('Ver lista'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(ShoppingListScreen), findsOneWidget);
      expect(find.text('Banano maduro'), findsOneWidget);
      expect(find.text('Avena en hojuelas'), findsNothing);

      final persistedShopping = prefs.getStringList('chefia_shopping_list_v1');
      expect(persistedShopping, isNotNull);
      expect(persistedShopping!.length, 6);
    },
  );
}
