import 'dart:async';

import 'package:chef_ia/core/models/models.dart';
import 'package:chef_ia/core/services/deep_link_handler.dart';
import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/features/explore/data/recipe_search_repository.dart';
import 'package:chef_ia/features/explore/explore_providers.dart';
import 'package:chef_ia/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

void main() {
  group('DeepLinkHandler.parseUri', () {
    test('parses FormLab chefia://recipes link with all parameters', () {
      final uri = Uri.parse(
        'chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=350',
      );
      final parsed = DeepLinkHandler.parseUri(uri);

      expect(parsed, isNotNull);
      expect(parsed!.filter, 'high_protein');
      expect(parsed.resolvedDietTagKey, DietTag.altaProteina.key);
      expect(parsed.postWorkout, isTrue);
      expect(parsed.kcalBurned, 350);
      expect(
        parsed.postWorkoutBannerLabel,
        'Post-entreno: ~350 kcal quemadas',
      );
    });

    test('handles post_workout=true without kcal_burned cleanly', () {
      final uri = Uri.parse(
        'chefia://recipes?filter=high_protein&post_workout=true',
      );
      final parsed = DeepLinkHandler.parseUri(uri);

      expect(parsed, isNotNull);
      expect(parsed!.postWorkout, isTrue);
      expect(parsed.kcalBurned, isNull);
      expect(
        parsed.postWorkoutBannerLabel,
        'Post-entreno: recetas recomendadas para recuperarte',
      );
    });

    test('ignores unrelated schemes and hosts', () {
      expect(
        DeepLinkHandler.parseUri(
          Uri.parse('https://chefia.app/recipes?filter=high_protein'),
        ),
        isNull,
      );
      expect(
        DeepLinkHandler.parseUri(Uri.parse('chefia://settings')),
        isNull,
      );
    });
  });

  group('DeepLinkHandler lifecycle', () {
    test('handles both initial cold-start link and warm stream links', () async {
      final controller = StreamController<Uri>.broadcast();
      addTearDown(controller.close);

      final received = <FormLabRecipesDeepLink>[];
      final initialUri = Uri.parse(
        'chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=420',
      );

      final handler = DeepLinkHandler(
        initialLinkLoader: () async => initialUri,
        uriStreamProvider: () => controller.stream,
      );
      addTearDown(handler.dispose);

      await handler.initialize(onRecipesLink: received.add);
      expect(received.length, 1);
      expect(received.first.kcalBurned, 420);

      // Duplicate of initial URI arriving immediately on stream is ignored once.
      controller.add(initialUri);
      await Future<void>.delayed(Duration.zero);
      expect(received.length, 1);

      // Subsequent warm link is processed.
      controller.add(
        Uri.parse(
          'chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=350',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(received.length, 2);
      expect(received.last.kcalBurned, 350);
    });
  });

  testWidgets(
    'FormLab deep link navigates to Explore, activates Alta en proteína, and shows dismissible post-workout banner',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final uriController = StreamController<Uri>.broadcast();
      addTearDown(uriController.close);

      final testDeepLinkHandler = DeepLinkHandler(
        initialLinkLoader: () async => null,
        uriStreamProvider: () => uriController.stream,
      );
      addTearDown(testDeepLinkHandler.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recipeSearchRepositoryProvider.overrideWithValue(_EmptySearchRepo()),
            deepLinkHandlerProvider.overrideWithValue(testDeepLinkHandler),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Navigate away to Ajustes first so we also verify warm navigation back to Explorar.
      await tester.tap(find.text('Ajustes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Emit FormLab deep link in warm state.
      uriController.add(
        Uri.parse(
          'chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=350',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify post-workout banner and Alta en proteína chip selected.
      expect(find.text('Post-entreno: ~350 kcal quemadas'), findsOneWidget);
      final highProteinChip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '💪 Alta en proteína'),
      );
      expect(highProteinChip.selected, isTrue);

      // Dismissing the banner hides it cleanly.
      await tester.tap(find.byTooltip('Ocultar aviso post-entreno'));
      await tester.pump();
      expect(find.text('Post-entreno: ~350 kcal quemadas'), findsNothing);
    },
  );
}
