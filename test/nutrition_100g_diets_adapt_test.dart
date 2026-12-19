import 'dart:convert';

import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/core/services/secure_storage_service.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/features/importer/data/recipe_import_service.dart';
import 'package:chef_ia/features/importer/importer_providers.dart';
import 'package:chef_ia/features/recipe_detail/recipe_detail_screen.dart';
import 'package:chef_ia/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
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

class _FakeAdaptService extends RecipeImportService {
  _FakeAdaptService(this.result);

  RecipeAdaptationResult result;
  DietTag? lastTargetDiet;

  @override
  Future<RecipeAdaptationResult> adaptRecipe({
    required String baseUrl,
    required Recipe recipe,
    required DietTag targetDiet,
  }) async {
    lastTargetDiet = targetDiet;
    return result;
  }
}

const _adaptedVeganTacos = Recipe(
  id: 'tacos-al-pastor-caseros_adapt_vegana',
  title: 'Tacos al Pastor Veganos de Tofu y Piña',
  description: 'Versión 100% vegetal marinada en achiote y naranja.',
  imageUrl: '',
  sourceUrl: '',
  sourcePlatform: SourcePlatform.youtube,
  servings: 4,
  prepTimeMinutes: 20,
  cookTimeMinutes: 20,
  category: 'Almuerzo',
  region: 'México',
  totalWeightGrams: 1200,
  dietTags: ['vegana', 'vegetariana'],
  ingredients: [
    Ingredient(
      name: 'Tofu firme en láminas',
      amount: 2,
      unit: 'tazas',
      metricAmount: 450,
      metricUnit: 'g',
    ),
  ],
  instructions: [
    'Marina el tofu en achiote y naranja durante 15 minutos.',
    'Dora en sartén caliente y sirve en tortillas de maíz con piña.',
  ],
  nutrition: NutritionInfo(
    calories: 390,
    proteinG: 22.0,
    carbsG: 44.0,
    fatG: 14.0,
    fiberG: 7.0,
    sugarG: 8.0,
    sodiumMg: 510,
  ),
);

void main() {
  group('Recipe 100g nutrition & weight estimation', () {
    test('calculates exact per-100g nutrition from explicit totalWeightGrams', () {
      // 4 servings * 400 kcal = 1600 kcal total / 800 g * 100 = 200 kcal / 100 g
      const recipe = Recipe(
        id: 'test-100g',
        title: 'Receta de Prueba',
        description: 'Descripción de prueba.',
        imageUrl: '',
        sourceUrl: '',
        sourcePlatform: SourcePlatform.manual,
        servings: 4,
        prepTimeMinutes: 10,
        cookTimeMinutes: 10,
        category: 'Almuerzo',
        totalWeightGrams: 800,
        dietTags: ['keto', 'alta_proteina'],
        ingredients: [
          Ingredient(
            name: 'Pollo',
            amount: 2,
            unit: 'tazas',
            metricAmount: 500,
            metricUnit: 'g',
          ),
        ],
        instructions: ['Cocina y sirve.'],
        nutrition: NutritionInfo(
          calories: 400,
          proteinG: 40.0,
          carbsG: 8.0,
          fatG: 20.0,
          fiberG: 2.0,
          sugarG: 1.0,
          sodiumMg: 400,
        ),
      );

      final weight = recipe.resolveTotalWeight();
      expect(weight.grams, 800);
      expect(weight.isEstimated, isFalse);

      final per100 = recipe.nutritionPer100g();
      expect(per100.calories, 200);
      expect(per100.proteinG, 20.0);
      expect(per100.carbsG, 4.0);
      expect(per100.fatG, 10.0);
      expect(per100.sodiumMg, 200);
    });

    test('estimates weight from metric ingredients and avoids zero division', () {
      const noWeightRecipe = Recipe(
        id: 'no-weight',
        title: 'Sin Peso Explícito',
        description: 'Prueba',
        imageUrl: '',
        sourceUrl: '',
        sourcePlatform: SourcePlatform.manual,
        servings: 2,
        prepTimeMinutes: 5,
        cookTimeMinutes: 5,
        category: 'Cena',
        ingredients: [
          Ingredient(
            name: 'Salmón',
            amount: 2,
            unit: 'unidades',
            metricAmount: 400,
            metricUnit: 'g',
          ),
          Ingredient(
            name: 'Aceite',
            amount: 1,
            unit: 'cda',
            metricAmount: 100,
            metricUnit: 'ml',
          ),
        ],
        instructions: ['Hornea 15 min.'],
        nutrition: NutritionInfo(
          calories: 500,
          proteinG: 30,
          carbsG: 0,
          fatG: 40,
          fiberG: 0,
          sugarG: 0,
          sodiumMg: 250,
        ),
      );

      // Total estimated weight = 500g; total calories = 1000 -> 200 kcal / 100g.
      final weight = noWeightRecipe.resolveTotalWeight();
      expect(weight.grams, 500);
      expect(weight.isEstimated, isTrue);
      expect(noWeightRecipe.nutritionPer100g().calories, 200);

      // Empty ingredients fallback avoids division by zero.
      final emptyIngRecipe = noWeightRecipe.copyWith(ingredients: const []);
      final fallbackWeight = emptyIngRecipe.resolveTotalWeight();
      expect(fallbackWeight.grams, greaterThan(0));
      expect(fallbackWeight.isLowConfidence, isTrue);
      expect(emptyIngRecipe.nutritionPer100g().calories, greaterThan(0));
    });
  });

  group('RecipeImportService.adaptRecipe', () {
    test('parses feasible and infeasible POST /adapt responses', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        expect(options.path, 'http://localhost:8000/adapt');
        return ResponseBody.fromString(
          jsonEncode({
            'feasible': true,
            'message': 'Receta adaptada.',
            'adaptationNote': 'Se reemplazó el cerdo por tofu firme.',
            'adaptedRecipe': _adaptedVeganTacos.toJson(),
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final service = RecipeImportService(dio: dio);
      final res = await service.adaptRecipe(
        baseUrl: 'http://localhost:8000',
        recipe: _adaptedVeganTacos,
        targetDiet: DietTag.vegana,
      );

      expect(res.feasible, isTrue);
      expect(res.adaptationNote, contains('tofu'));
      expect(res.adaptedRecipe?.title, _adaptedVeganTacos.title);
    });
  });

  testWidgets(
    'Explore combines Dulce + Diet filters, Detail toggles Por 100 g and adapts recipe',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeAdapt = _FakeAdaptService(
        const RecipeAdaptationResult(
          feasible: true,
          message: 'Adaptación lista.',
          adaptationNote: 'Se reemplazó el cerdo por tofu firme marinado.',
          adaptedRecipe: _adaptedVeganTacos,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            secureKeyStorageProvider.overrideWithValue(
              InMemorySecureKeyStorage(initialKey: 'test_gemini_key'),
            ),
            recipeSearchRepositoryProvider.overrideWithValue(_EmptySearchRepo()),
            recipeImportServiceProvider.overrideWithValue(fakeAdapt),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify meal-type chips including Dulce and all 5 diet chips render in Explorar.
      expect(find.widgetWithText(FilterChip, 'Desayuno'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Almuerzo'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Cena'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Dulce'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, '🥑 Keto'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, '🚫 Sin azúcar'), findsOneWidget);

      // Filter by Dulce -> Tarta Vasca shows up!
      await tester.tap(find.widgetWithText(FilterChip, 'Dulce'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final tartaTitle = find.text(
        'Tarta Vasca de Queso (Estilo San Sebastián)',
      );
      await tester.scrollUntilVisible(
        tartaTitle,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(tartaTitle, findsOneWidget);

      // Open Tarta Vasca detail screen.
      await tester.tap(tartaTitle.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(RecipeDetailScreen), findsOneWidget);

      // 1. Test "Adaptar receta" flow (feasible -> note shown -> restore original).
      await tester.ensureVisible(find.text('Adaptar receta'));
      await tester.pump();
      await tester.tap(find.text('Adaptar receta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Vegana'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(fakeAdapt.lastTargetDiet, DietTag.vegana);
      expect(find.text('Receta adaptada a Vegana'), findsOneWidget);
      expect(
        find.text('Se reemplazó el cerdo por tofu firme marinado.'),
        findsOneWidget,
      );
      expect(find.text('Volver a la original'), findsOneWidget);

      // 2. Test "Por porción" | "Por 100 g" nutrition toggle.
      final detailScrollable = find
          .descendant(
            of: find.byType(RecipeDetailScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Por 100 g'),
        300,
        scrollable: detailScrollable,
      );
      await tester.pump();
      expect(find.text('Valores estimados por porción'), findsOneWidget);
      expect(find.text('390 kcal'), findsOneWidget);

      await tester.tap(find.text('Por 100 g'));
      await tester.pump();
      expect(find.text('Valores estimados por cada 100 g'), findsOneWidget);
      // 4 servings * 390 kcal = 1560 kcal / 1200 g * 100 = 130 kcal / 100 g
      expect(find.text('130 kcal'), findsOneWidget);

      // 3. Test infeasible adaptation -> recommends searching native diet recipes.
      fakeAdapt.result = const RecipeAdaptationResult(
        feasible: false,
        message: 'No conviene adaptarla a Keto sin arruinar la textura.',
      );
      await tester.drag(detailScrollable, const Offset(0, 900));
      await tester.pump();
      await tester.ensureVisible(find.text('Adaptar receta'));
      await tester.tap(find.text('Adaptar receta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Keto'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('No recomendamos adaptarla a Keto'), findsOneWidget);
      expect(find.text('Buscar recetas Keto'), findsOneWidget);
    },
  );
}
