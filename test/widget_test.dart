import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chef_ia/features/recipe_detail/recipe_detail_screen.dart';
import 'package:chef_ia/main.dart';

void main() {
  testWidgets('ChefIA renders 4 navigation tabs and opens recipe detail', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: ChefIaApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('ChefIA'), findsOneWidget);
    expect(find.text('Explorar'), findsOneWidget);
    expect(find.text('Importar'), findsOneWidget);
    expect(find.text('Mis Recetas'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);

    // Navigate to Importar tab.
    await tester.tap(find.text('Importar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Importar receta'), findsWidgets);

    // Navigate to Mis Recetas tab.
    await tester.tap(find.text('Mis Recetas'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tacos al Pastor Caseros con Piña Asada'), findsOneWidget);

    // Navigate to Ajustes tab.
    await tester.tap(find.text('Ajustes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Unidad predeterminada'), findsOneWidget);

    // Return to Explorar and open a recipe detail screen.
    await tester.tap(find.text('Explorar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final recipeTitle = find.text('Tacos al Pastor Caseros con Piña Asada');
    await tester.ensureVisible(recipeTitle.first);
    await tester.pump();
    await tester.tap(recipeTitle.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(RecipeDetailScreen), findsOneWidget);

    final detailScrollable = find.descendant(
      of: find.byType(RecipeDetailScreen),
      matching: find.byType(Scrollable),
    );

    await tester.scrollUntilVisible(
      find.text('3 tazas'),
      250,
      scrollable: detailScrollable.first,
    );
    await tester.pump();
    expect(find.text('Ingredientes'), findsOneWidget);
    expect(find.text('3 tazas'), findsOneWidget);

    // Toggle to metric units (g / ml).
    await tester.ensureVisible(find.text('g / ml'));
    await tester.pump();
    await tester.tap(find.text('g / ml'));
    await tester.pump();
    expect(find.text('600 g'), findsOneWidget);

    // Scroll to nutrition table and verify values render.
    await tester.scrollUntilVisible(
      find.text('690 mg'),
      300,
      scrollable: detailScrollable.first,
    );
    await tester.pump();
    expect(find.text('Información nutricional'), findsOneWidget);
    expect(find.text('690 mg'), findsOneWidget);
  });
}
