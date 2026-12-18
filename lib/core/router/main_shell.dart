import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/pantry/pantry_provider.dart';

/// Root shell displaying the 5-tab Material 3 NavigationBar for ChefIA.
class MainShell extends ConsumerWidget {
  const MainShell({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  void _onDestinationSelected(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantryCount = ref.watch(pantryProvider.select((list) => list.length));

    Widget pantryIcon(IconData icon) {
      if (pantryCount <= 0) return Icon(icon);
      return Badge(
        label: Text('$pantryCount'),
        child: Icon(icon),
      );
    }

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: _onDestinationSelected,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded),
            label: 'Explorar',
          ),
          const NavigationDestination(
            icon: Icon(Icons.add_link_outlined),
            selectedIcon: Icon(Icons.add_link_rounded),
            label: 'Importar',
          ),
          const NavigationDestination(
            icon: Icon(Icons.bookmark_border_rounded),
            selectedIcon: Icon(Icons.bookmark_rounded),
            label: 'Mis recetas',
          ),
          NavigationDestination(
            icon: pantryIcon(Icons.kitchen_outlined),
            selectedIcon: pantryIcon(Icons.kitchen_rounded),
            label: 'Mi despensa',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }
}
