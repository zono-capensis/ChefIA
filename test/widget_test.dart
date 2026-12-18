import 'package:chef_ia/core/services/local_storage_service.dart';
import 'package:chef_ia/features/pantry/pantry_screen.dart';
import 'package:chef_ia/features/recipe_detail/recipe_detail_screen.dart';
import 'package:chef_ia/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'ChefIA supports 4 tabs, Mi Despensa suggestions, servings scaler, and step checklist',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: const ChefIaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Empty pantry mode shows Mi despensa button and Mezclar shuffle button.
      expect(find.text('ChefIA'), findsOneWidget);
      expect(find.text('Mi despensa'), findsOneWidget);
      expect(find.text('Mezclar'), findsOneWidget);
      expect(find.text('Explorar'), findsOneWidget);
      expect(find.text('Importar'), findsOneWidget);
      expect(find.text('Mis Recetas'), findsOneWidget);
      expect(find.text('Ajustes'), findsOneWidget);

      // Open Mi Despensa and add Avena + Banano.
      await tester.tap(find.text('Mi despensa'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PantryScreen), findsOneWidget);

      final pantryScrollable = find.descendant(
        of: find.byType(PantryScreen),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Avena'),
        200,
        scrollable: pantryScrollable.first,
      );
      await tester.tap(find.text('Avena'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Banano'),
        200,
        scrollable: pantryScrollable.first,
      );
      await tester.tap(find.text('Banano'));
      await tester.pump();

      // Return to Explorar via CTA button.
      await tester.tap(find.text('Ver recetas sugeridas (2)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(PantryScreen), findsNothing);
      expect(find.text('Mi despensa (2)'), findsOneWidget);
      expect(find.text('Tienes 2 ingredientes'), findsWidgets);

      // Open the top matching recipe (Panqueques Esponjosos de Banano y Avena: base 2 servings).
      final pancakesTitle = find.text(
        'Panqueques Esponjosos de Banano y Avena',
      );
      await tester.tap(pancakesTitle.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RecipeDetailScreen), findsOneWidget);

      final detailScrollable = find.descendant(
        of: find.byType(RecipeDetailScreen),
        matching: find.byType(Scrollable),
      );

      // Verify pantry indicator & initial quantities (base 2 servings -> 1 taza, 90 g).
      await tester.scrollUntilVisible(
        find.text('En tu despensa').first,
        250,
        scrollable: detailScrollable.first,
      );
      await tester.pump();
      expect(find.text('En tu despensa'), findsWidgets);
      expect(find.text('1 taza'), findsOneWidget);

      // Scale servings from 2 -> 4 (2x) and verify real-time recalculation.
      final incrementButton = find.byTooltip('Aumentar porciones');
      await tester.ensureVisible(incrementButton);
      await tester.pump();
      await tester.tap(incrementButton); // 3 servings
      await tester.pump();
      expect(find.text('1 1/2 tazas'), findsOneWidget);

      await tester.tap(incrementButton); // 4 servings
      await tester.pump();
      expect(find.text('2 tazas'), findsOneWidget);

      // Toggle to metric units (g / ml): 90g * 2 = 180 g.
      await tester.ensureVisible(find.text('g / ml'));
      await tester.pump();
      await tester.tap(find.text('g / ml'));
      await tester.pump();
      expect(find.text('180 g'), findsOneWidget);

      // Check off Step 1 in preparation checklist.
      await tester.scrollUntilVisible(
        find.text('Paso 1'),
        300,
        scrollable: detailScrollable.first,
      );
      await tester.pump();
      expect(find.text('0 de 5 pasos completados'), findsOneWidget);
      await tester.tap(find.text('Paso 1'));
      await tester.pump();
      expect(find.text('1 de 5 pasos completados'), findsOneWidget);

      // Verify pantry items persisted to SharedPreferences.
      final persistedPantry = prefs.getStringList('chefia_pantry_items_v1');
      expect(persistedPantry, containsAll(['avena', 'banano']));
    },
  );
}
