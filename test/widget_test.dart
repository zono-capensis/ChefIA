import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/features/pantry/pantry_catalog.dart';
import 'package:chef_ia/features/pantry/pantry_screen.dart';
import 'package:chef_ia/features/recipe_detail/recipe_detail_screen.dart';
import 'package:chef_ia/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRecipeSearchRepository implements RecipeSearchRepository {
  _FakeRecipeSearchRepository({
    this.recipesToReturn = const [],
    this.shouldThrowNetworkError = false,
  });

  List<Recipe> recipesToReturn;
  bool shouldThrowNetworkError;
  int searchCallCount = 0;
  String? lastQuery;

  @override
  Future<List<Recipe>> searchRecipes({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int page = 1,
  }) async {
    searchCallCount += 1;
    lastQuery = query;
    if (shouldThrowNetworkError) {
      throw const RecipeSearchException(
        'Sin conexión a internet. Mostrando tus recetas locales y guardadas.',
        isNetworkError: true,
      );
    }
    return recipesToReturn;
  }

  @override
  Future<Recipe?> getRecipeById(String id) async {
    for (final r in recipesToReturn) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  Future<List<Recipe>> getRandomRecipes({int limit = 10}) async {
    if (shouldThrowNetworkError) {
      throw const RecipeSearchException(
        'Sin conexión a internet. Mostrando tus recetas locales y guardadas.',
        isNetworkError: true,
      );
    }
    return recipesToReturn;
  }
}

const _onlineDemoRecipe = Recipe(
  id: 'mealdb_99901',
  title: 'Pollo Teriyaki Online',
  description: 'Receta remota de prueba traída desde internet.',
  imageUrl: '',
  sourceUrl: 'https://example.com/pollo-teriyaki',
  sourcePlatform: SourcePlatform.api,
  servings: 2,
  prepTimeMinutes: 10,
  cookTimeMinutes: 15,
  category: 'Almuerzos',
  ingredients: [
    Ingredient(
      name: 'Chicken breast',
      amount: 1,
      unit: 'taza',
      metricAmount: 200,
      metricUnit: 'g',
    ),
    Ingredient(
      name: 'Garlic',
      amount: 2,
      unit: 'diente',
      metricAmount: 10,
      metricUnit: 'g',
    ),
  ],
  instructions: ['Saltea el pollo con el ajo y sirve caliente.'],
  nutrition: NutritionInfo(
    calories: 420,
    proteinG: 34,
    carbsG: 22,
    fatG: 14,
    fiberG: 2,
    sugarG: 8,
    sodiumMg: 540,
  ),
);

void main() {
  testWidgets(
    '5-tab nav, categorized Mi despensa with toggle-all and custom emoji, Explore divider, and debounced search',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeRepo = _FakeRecipeSearchRepository(
        recipesToReturn: const [_onlineDemoRecipe],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify all 5 bottom navigation destinations exist.
      expect(find.text('Explorar'), findsOneWidget);
      expect(find.text('Importar'), findsOneWidget);
      expect(find.text('Mis recetas'), findsOneWidget);
      expect(find.text('Mi despensa'), findsWidgets);
      expect(find.text('Ajustes'), findsOneWidget);

      // Empty pantry mode: random order, no pantry divider headers, Mezclar button shown.
      expect(find.text('¿Qué vamos a cocinar hoy?'), findsOneWidget);
      expect(find.text('Mezclar'), findsOneWidget);
      expect(find.text('Con tus ingredientes'), findsNothing);
      expect(find.text('Otras recetas para descubrir'), findsNothing);

      // Debounced search (500ms): typing should not immediately fire searchRecipes.
      final initialCalls = fakeRepo.searchCallCount;
      await tester.enterText(
        find.byType(TextField).first,
        'teriyaki',
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(fakeRepo.searchCallCount, initialCalls);

      // After 500ms debounce elapses, search executes and remote recipe renders.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fakeRepo.searchCallCount, initialCalls + 1);
      expect(fakeRepo.lastQuery, 'teriyaki');
      expect(find.text('Pollo Teriyaki Online'), findsOneWidget);

      // Save remote recipe from Explore card and verify it persists in Mis recetas.
      await tester.tap(find.byTooltip('Guardar en Mis Recetas').first);
      await tester.pump();
      await tester.tap(find.text('Mis recetas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Pollo Teriyaki Online'), findsOneWidget);

      // Return to Explorar and clear search.
      await tester.tap(find.text('Explorar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Limpiar búsqueda'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Open Mi despensa via the dedicated 4th bottom navigation tab.
      await tester.tap(find.byIcon(Icons.kitchen_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PantryScreen), findsOneWidget);

      // Verify categories & emojis render, and "Marcar todas" toggles dynamically to "Desmarcar todas".
      expect(find.text('Proteínas'), findsOneWidget);
      expect(find.text('🍗 Pollo'), findsOneWidget);
      expect(find.text('Marcar todas'), findsWidgets);

      await tester.tap(find.text('Marcar todas').first);
      await tester.pump();
      expect(find.text('Desmarcar todas'), findsOneWidget);

      // Uncheck Proteínas category again via "Desmarcar todas".
      await tester.tap(find.text('Desmarcar todas').first);
      await tester.pump();
      expect(find.text('Desmarcar todas'), findsNothing);

      // Search & add a custom ingredient not in catalog (uses default 🛒 emoji).
      final pantrySearchField = find.descendant(
        of: find.byType(PantryScreen),
        matching: find.byType(TextField),
      );
      await tester.enterText(pantrySearchField, 'Trufa negra');
      await tester.pump();
      await tester.tap(find.text('Añadir'));
      await tester.pump();
      expect(find.text('$defaultCustomPantryEmoji Trufa negra'), findsOneWidget);

      // Also pick Avena and Banano using search filter so Explore highlights matches.
      await tester.enterText(pantrySearchField, 'avena');
      await tester.pump();
      await tester.tap(find.text('🌾 Avena').last);
      await tester.pump();

      await tester.enterText(pantrySearchField, 'banano');
      await tester.pump();
      await tester.tap(find.text('🍌 Banano').last);
      await tester.pump();

      // Switch back to Explorar tab and verify two-section pantry layout + divider.
      await tester.tap(find.text('Explorar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Mi despensa (3)'), findsOneWidget);
      expect(find.text('Con tus ingredientes'), findsOneWidget);
      expect(find.text('Tienes 2 ingredientes'), findsWidgets);

      final exploreScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Más inspiración'),
        200,
        scrollable: exploreScrollable,
      );
      await tester.pump();
      expect(find.text('Más inspiración'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Otras recetas para descubrir'),
        200,
        scrollable: exploreScrollable,
      );
      await tester.pump();
      expect(find.text('Otras recetas para descubrir'), findsOneWidget);
    },
  );

  testWidgets(
    'Explore shows retry banner on network error while keeping local recipes visible',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeRepo = _FakeRecipeSearchRepository(
        recipesToReturn: const [_onlineDemoRecipe],
        shouldThrowNetworkError: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Reintentar'), findsOneWidget);
      expect(
        find.textContaining('Sin conexión a internet'),
        findsOneWidget,
      );
      expect(find.text('Descubre recetas'), findsOneWidget);

      fakeRepo.shouldThrowNetworkError = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Reintentar'), findsNothing);
    },
  );

  testWidgets(
    'RecipeDetailScreen scales servings and tracks preparation checklist',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'chefia_pantry_items_v1': ['avena', 'banano'],
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeRepo = _FakeRecipeSearchRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(fakeRepo),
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

      final detailScrollable = find.descendant(
        of: find.byType(RecipeDetailScreen),
        matching: find.byType(Scrollable),
      );

      await tester.scrollUntilVisible(
        find.text('En tu despensa').first,
        250,
        scrollable: detailScrollable.first,
      );
      await tester.pump();
      expect(find.text('1 taza'), findsOneWidget);

      final incrementButton = find.byTooltip('Aumentar porciones');
      await tester.ensureVisible(incrementButton);
      await tester.pump();
      await tester.tap(incrementButton);
      await tester.pump();
      expect(find.text('1 1/2 tazas'), findsOneWidget);

      await tester.ensureVisible(find.text('g / ml'));
      await tester.pump();
      await tester.tap(find.text('g / ml'));
      await tester.pump();
      expect(find.text('135 g'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Paso 1'),
        300,
        scrollable: detailScrollable.first,
      );
      await tester.pump();
      await tester.tap(find.text('Paso 1'));
      await tester.pump();
      expect(find.text('1 de 5 pasos completados'), findsOneWidget);
    },
  );
}
