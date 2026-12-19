import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/explore/explore_screen.dart';
import '../../features/importer/importer_screen.dart';
import '../../features/pantry/pantry_screen.dart';
import '../../features/recipe_detail/recipe_detail_screen.dart';
import '../../features/saved/saved_recipes_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shopping_list/shopping_list_screen.dart';
import 'main_shell.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Application GoRouter with a 5-branch StatefulShellRoute and root detail/shopping routes.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/explore',
    redirect: (context, state) {
      if (state.uri.path == '/recipes') {
        return '/explore';
      }
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/explore',
                name: 'explore',
                builder: (context, state) =>
                    const ScaffoldMessenger(child: ExploreScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/import',
                name: 'import',
                builder: (context, state) =>
                    const ScaffoldMessenger(child: ImporterScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/saved',
                name: 'saved',
                builder: (context, state) =>
                    const ScaffoldMessenger(child: SavedRecipesScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/pantry',
                name: 'pantry',
                builder: (context, state) =>
                    const ScaffoldMessenger(child: PantryScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                name: 'settings',
                builder: (context, state) =>
                    const ScaffoldMessenger(child: SettingsScreen()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: _rootNavigatorKey,
        path: '/recipe/:id',
        name: 'recipe-detail',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final heroTag = state.extra is String ? state.extra as String : null;
          return ScaffoldMessenger(
            child: RecipeDetailScreen(recipeId: id, heroTag: heroTag),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: _rootNavigatorKey,
        path: '/shopping-list',
        name: 'shopping-list',
        builder: (context, state) =>
            const ScaffoldMessenger(child: ShoppingListScreen()),
      ),
    ],
  );
});
