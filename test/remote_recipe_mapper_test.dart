import 'dart:convert';
import 'dart:typed_data';

import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/features/explore/data/recipe_api_mapper.dart';
import 'package:chef_ia/features/explore/data/remote_recipe_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubHttpClientAdapter implements HttpClientAdapter {
  _StubHttpClientAdapter(this.handler);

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

void main() {
  const mapper = RecipeApiMapper();

  group('RecipeApiMapper', () {
    test(
      'maps TheMealDB meal JSON and completes metric/household equivalents',
      () {
        final recipe = mapper.fromTheMealDb({
          'idMeal': '52772',
          'strMeal': 'Teriyaki Chicken Casserole',
          'strCategory': 'Chicken',
          'strArea': 'Japanese',
          'strInstructions':
              'STEP 1\r\nPreheat oven to 350 degrees.\r\nSTEP 2\r\nCook chicken with soy sauce and ginger.',
          'strMealThumb': 'https://example.com/chicken.jpg',
          'strSource': 'https://example.com/teriyaki',
          'strIngredient1': 'Harina',
          'strMeasure1': '1 1/2 cups',
          'strIngredient2': 'Arroz',
          'strMeasure2': '185g',
          'strIngredient3': 'Garlic',
          'strMeasure3': '2 cloves',
          'strIngredient4': '',
          'strMeasure4': '',
        });

        expect(recipe, isNotNull);
        expect(recipe!.id, 'mealdb_52772');
        expect(recipe.title, 'Teriyaki Chicken Casserole');
        expect(recipe.category, 'Almuerzos');
        expect(recipe.sourcePlatform, SourcePlatform.api);
        expect(recipe.ingredients.length, 3);

        // 1.5 cups flour -> 180 g via UnitConverterService density dictionary
        expect(recipe.ingredients[0].amount, closeTo(1.5, 0.01));
        expect(recipe.ingredients[0].unit, 'taza');
        expect(recipe.ingredients[0].metricAmount, closeTo(180, 0.5));
        expect(recipe.ingredients[0].metricUnit, 'g');

        // 185g rice -> 1 cup via UnitConverterService density dictionary
        expect(recipe.ingredients[1].metricAmount, closeTo(185, 0.1));
        expect(recipe.ingredients[1].amount, closeTo(1.0, 0.05));
        expect(recipe.ingredients[1].unit, 'taza');

        // Clean instructions split
        expect(recipe.instructions.length, 2);
        expect(recipe.instructions.first, 'Preheat oven to 350 degrees.');
      },
    );

    test(
      'rejects recipes with empty, short (< 20 chars), or generic instructions like "Make and enjoy"',
      () {
        final genericMeal = mapper.fromTheMealDb({
          'idMeal': '10001',
          'strMeal': 'Broken Recipe',
          'strCategory': 'Chicken',
          'strInstructions': 'Make and enjoy',
          'strIngredient1': 'Chicken',
          'strMeasure1': '200g',
        });
        expect(genericMeal, isNull);

        final emptyMeal = mapper.fromTheMealDb({
          'idMeal': '10002',
          'strMeal': 'Empty Recipe',
          'strCategory': 'Beef',
          'strInstructions': '',
          'strIngredient1': 'Beef',
          'strMeasure1': '300g',
        });
        expect(emptyMeal, isNull);

        final tooShortMeal = mapper.fromTheMealDb({
          'idMeal': '10003',
          'strMeal': 'Short Recipe',
          'strCategory': 'Dessert',
          'strInstructions': 'Mix well and serve.',
          'strIngredient1': 'Sugar',
          'strMeasure1': '50g',
        });
        expect(tooShortMeal, isNull);
      },
    );

    test('splits inline numbered enumerations and STEP markers cleanly', () {
      final numberedSteps = RecipeApiMapper.splitInstructions(
        '1. Preheat the oven to 200C. 2. Season the chicken with garlic and olive oil. 3. Bake for 25 minutes until golden.',
      );
      expect(numberedSteps.length, 3);
      expect(numberedSteps[0], 'Preheat the oven to 200C.');
      expect(
        numberedSteps[1],
        'Season the chicken with garlic and olive oil.',
      );
      expect(numberedSteps[2], 'Bake for 25 minutes until golden.');

      final stepMarkers = RecipeApiMapper.splitInstructions(
        'STEP 1: Chop onions and garlic. STEP 2: Saute in olive oil for 5 minutes.',
      );
      expect(stepMarkers.length, 2);
      expect(stepMarkers[0], 'Chop onions and garlic.');
      expect(stepMarkers[1], 'Saute in olive oil for 5 minutes.');
    });

    test('maps Spoonacular recipe JSON with real nutrition data', () {
      final recipe = mapper.fromSpoonacular({
        'id': 716429,
        'title': 'Pasta with Garlic and Scallions',
        'summary': '<b>Delicious</b> quick pasta.',
        'image': 'https://example.com/pasta.jpg',
        'sourceUrl': 'https://example.com/pasta',
        'servings': 2,
        'readyInMinutes': 20,
        'dishTypes': ['dinner'],
        'extendedIngredients': [
          {
            'nameClean': 'olive oil',
            'measures': {
              'us': {'amount': 2, 'unitShort': 'tbsp'},
              'metric': {'amount': 30, 'unitShort': 'ml'},
            },
          },
        ],
        'analyzedInstructions': [
          {
            'steps': [
              {'step': 'Boil salted water and cook pasta.'},
              {'step': 'Toss with garlic and olive oil.'},
            ],
          },
        ],
        'nutrition': {
          'nutrients': [
            {'name': 'Calories', 'amount': 540},
            {'name': 'Protein', 'amount': 18.5},
            {'name': 'Carbohydrates', 'amount': 72.0},
            {'name': 'Fat', 'amount': 19.2},
            {'name': 'Fiber', 'amount': 5.1},
            {'name': 'Sugar', 'amount': 3.4},
            {'name': 'Sodium', 'amount': 410},
          ],
        },
      });

      expect(recipe, isNotNull);
      expect(recipe!.id, 'sp_716429');
      expect(recipe.category, 'Cenas');
      expect(recipe.description, 'Delicious quick pasta.');
      expect(recipe.nutrition.calories, 540);
      expect(recipe.nutrition.proteinG, 18.5);
      expect(recipe.nutrition.sodiumMg, 410);
      expect(recipe.instructions.length, 2);
    });

    test('translates Spanish food search terms to English for TheMealDB', () {
      expect(mapper.translateToEnglishTerm('pollo'), 'chicken');
      expect(
        mapper.translateToEnglishTerm('Arroz con Pollo'),
        'rice con chicken',
      );
      expect(mapper.translateToEnglishTerm('champiñones'), 'mushroom');
    });
  });

  group('RemoteRecipeRepository', () {
    test(
      'falls back to TheMealDB on 402 and filters out incomplete meals like "Make and enjoy"',
      () async {
        final requestedUrls = <String>[];
        final dio = Dio();
        dio.httpClientAdapter = _StubHttpClientAdapter((options) async {
          requestedUrls.add(options.uri.toString());

          if (options.uri.host.contains('spoonacular.com')) {
            return ResponseBody.fromString(
              jsonEncode({'message': 'Quota exceeded'}),
              402,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }

          return ResponseBody.fromString(
            jsonEncode({
              'meals': [
                {
                  'idMeal': '99999',
                  'strMeal': 'Incomplete Placeholder Meal',
                  'strCategory': 'Beef',
                  'strInstructions': 'Make and enjoy',
                  'strIngredient1': 'Beef',
                  'strMeasure1': '200g',
                },
                {
                  'idMeal': '52874',
                  'strMeal': 'Beef and Mustard Pie',
                  'strCategory': 'Beef',
                  'strArea': 'British',
                  'strInstructions':
                      '1. Brown the beef cubes in a hot pot with olive oil.\r\n2. Simmer with mustard and bake under pastry until crisp.',
                  'strMealThumb': 'https://example.com/pie.jpg',
                  'strIngredient1': 'Beef',
                  'strMeasure1': '500g',
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

        final repo = RemoteRecipeRepository(
          dio: dio,
          spoonacularApiKey: 'demo-key',
        );

        final recipes = await repo.searchRecipes(query: 'beef');

        expect(requestedUrls.first, contains('api.spoonacular.com'));
        expect(requestedUrls.last, contains('themealdb.com'));
        expect(recipes.length, 1);
        expect(recipes.first.id, 'mealdb_52874');
        expect(recipes.first.title, 'Beef and Mustard Pie');
      },
    );
  });
}
