import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/core/utils/macrolab_link_builder.dart';
import 'package:chef_ia/core/widgets/recipe_image.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/features/recipe_detail/recipe_detail_screen.dart';
import 'package:chef_ia/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SingleRecipeSearchRepo implements RecipeSearchRepository {
  const _SingleRecipeSearchRepo(this.recipe);

  final Recipe recipe;

  @override
  Future<Recipe?> getRecipeById(String id) async =>
      id == recipe.id ? recipe : null;

  @override
  Future<List<Recipe>> getRandomRecipes({int limit = 10}) async => [recipe];

  @override
  Future<List<Recipe>> searchRecipes({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int page = 1,
  }) async => [recipe];
}

const _unsplashRecipe = Recipe(
  id: 'ai_mousse_keto',
  title: 'Mousse Keto de Cacao',
  description: 'Postre cremoso sin azúcar añadido.',
  imageUrl: '',
  imageAuthor: 'Ana Fotógrafa',
  imageAuthorUrl:
      'https://unsplash.com/@anafoto?utm_source=ChefIA&utm_medium=referral',
  sourceUrl: '',
  sourcePlatform: SourcePlatform.api,
  servings: 4,
  prepTimeMinutes: 10,
  cookTimeMinutes: 0,
  category: 'Dulce',
  totalWeightGrams: 800,
  dietTags: ['keto', 'sin_azucar'],
  ingredients: [
    Ingredient(
      name: 'Aguacate maduro',
      amount: 2,
      unit: 'unidades',
      metricAmount: 400,
      metricUnit: 'g',
    ),
    Ingredient(
      name: 'Cacao en polvo sin azúcar',
      amount: 0.5,
      unit: 'taza',
      metricAmount: 45,
      metricUnit: 'g',
    ),
  ],
  instructions: [
    'Tritura el aguacate con el cacao hasta obtener una crema suave.',
    'Refrigera 30 minutos y sirve frío.',
  ],
  nutrition: NutritionInfo(
    calories: 240,
    proteinG: 5.5,
    carbsG: 10.0,
    fatG: 20.0,
    fiberG: 7.0,
    sugarG: 1.5,
    sodiumMg: 40,
  ),
);

void main() {
  group('buildMacroLabDeepLinkUri', () {
    test('builds exact macrolab://add-food URI for per-serving and per-100g views', () {
      // Per serving: 800g / 4 servings = 200g per serving.
      final perServingUri = buildMacroLabDeepLinkUri(
        recipe: _unsplashRecipe,
        displayedNutrition: _unsplashRecipe.nutrition,
        isPer100g: false,
        activeServings: 4,
      );

      expect(perServingUri.scheme, 'macrolab');
      expect(perServingUri.host, 'add-food');
      expect(perServingUri.queryParameters['name'], 'Mousse Keto de Cacao');
      expect(perServingUri.queryParameters['calories'], '240');
      expect(perServingUri.queryParameters['protein'], '5.5');
      expect(perServingUri.queryParameters['carbs'], '10');
      expect(perServingUri.queryParameters['fat'], '20');
      expect(perServingUri.queryParameters['serving'], '1 porción');
      expect(perServingUri.queryParameters['weight'], '200');

      // Per 100g: (240 * 4 / 800) * 100 = 120 kcal; weight = 100.
      final per100Nutrition = _unsplashRecipe.nutritionPer100g();
      final per100Uri = buildMacroLabDeepLinkUri(
        recipe: _unsplashRecipe,
        displayedNutrition: per100Nutrition,
        isPer100g: true,
        activeServings: 4,
      );

      expect(per100Uri.queryParameters['calories'], '120');
      expect(per100Uri.queryParameters['serving'], '100 g');
      expect(per100Uri.queryParameters['weight'], '100');
    });
  });

  group('RecipeImage fallback & Recipe attribution JSON', () {
    test('maps categories to warm food emojis and round-trips imageAuthor JSON', () {
      expect(RecipeImage.emojiForCategory('Desayuno'), '🍳');
      expect(RecipeImage.emojiForCategory('Dulce'), '🍰');
      expect(RecipeImage.emojiForCategory('Postres'), '🍰');
      expect(RecipeImage.emojiForCategory('Saludable'), '🥗');
      expect(RecipeImage.emojiForCategory('Almuerzo'), '🍲');

      final roundTripped = Recipe.fromJson(_unsplashRecipe.toJson());
      expect(roundTripped.imageAuthor, 'Ana Fotógrafa');
      expect(
        roundTripped.imageAuthorUrl,
        'https://unsplash.com/@anafoto?utm_source=ChefIA&utm_medium=referral',
      );
    });
  });

  testWidgets(
    'RecipeDetailScreen renders Unsplash attribution, category emoji fallback, and MacroLab button',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(
              const _SingleRecipeSearchRepo(_unsplashRecipe),
            ),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Search for our Dulce recipe with Unsplash attribution and open it.
      await tester.enterText(find.byType(TextField).first, 'mousse');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));

      final titleFinder = find.text('Mousse Keto de Cacao');
      await tester.scrollUntilVisible(
        titleFinder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(titleFinder.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RecipeDetailScreen), findsOneWidget);
      // Emoji fallback for Dulce when imageUrl is empty.
      expect(find.text('🍰'), findsOneWidget);
      // Clickable Unsplash attribution below the hero image.
      expect(find.text('Foto por '), findsOneWidget);
      expect(find.text('Ana Fotógrafa'), findsOneWidget);
      expect(find.text('Unsplash'), findsOneWidget);

      // Scroll to MacroLab button and verify fallback SnackBar when MacroLab isn't installed.
      const urlChannel = MethodChannel('plugins.flutter.io/url_launcher');
      String? launchedUrl;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlChannel, (call) async {
            if (call.arguments is Map && call.arguments['url'] is String) {
              launchedUrl = call.arguments['url'] as String;
            }
            return false;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(urlChannel, null);
      });

      final detailScrollable = find
          .descendant(
            of: find.byType(RecipeDetailScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Registrar en MacroLab'),
        300,
        scrollable: detailScrollable,
      );
      await tester.pump();
      await tester.tap(find.text('Registrar en MacroLab'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(launchedUrl, isNotNull);
      expect(launchedUrl, startsWith('macrolab://add-food?'));
      expect(
        find.text('MacroLab no está instalada en este dispositivo'),
        findsOneWidget,
      );
    },
  );
}
