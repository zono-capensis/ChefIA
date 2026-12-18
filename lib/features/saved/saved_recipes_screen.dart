import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/recipes_provider.dart';
import '../../core/widgets/recipe_card.dart';
import '../shopping_list/shopping_list_provider.dart';

class SavedRecipesScreen extends ConsumerWidget {
  const SavedRecipesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final savedRecipes = ref.watch(savedRecipesProvider);
    final pendingShoppingCount = ref.watch(pendingShoppingCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis Recetas'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              avatar: Icon(
                Icons.shopping_cart_outlined,
                size: 17,
                color: pendingShoppingCount > 0
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.primary,
              ),
              label: Text(
                pendingShoppingCount > 0
                    ? 'Compras ($pendingShoppingCount)'
                    : 'Compras',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: pendingShoppingCount > 0
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurface,
                ),
              ),
              backgroundColor: pendingShoppingCount > 0
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerLow,
              onPressed: () => context.push('/shopping-list'),
            ),
          ),
        ],
      ),
      body: savedRecipes.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer.withValues(
                          alpha: 0.7,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.bookmark_border_rounded,
                        size: 38,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Aún no tienes recetas guardadas',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Guarda tus platos favoritos desde Explorar o importa un enlace para tenerlos siempre a mano.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => context.go('/explore'),
                      icon: const Icon(Icons.explore_outlined),
                      label: const Text('Explorar recetas'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: savedRecipes.length,
              separatorBuilder: (context, index) => const SizedBox(height: 16),
              itemBuilder: (context, index) {
                final recipe = savedRecipes[index];
                final heroTag = 'saved-${recipe.id}';
                return RecipeCard(
                  recipe: recipe,
                  isSaved: true,
                  heroTag: heroTag,
                  onTap: () => context.push(
                    '/recipe/${recipe.id}',
                    extra: heroTag,
                  ),
                  onToggleSave: () {
                    ref.read(savedRecipeIdsProvider.notifier).toggle(recipe.id);
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            'Quitaste "${recipe.title}" de Mis Recetas',
                          ),
                          action: SnackBarAction(
                            label: 'Deshacer',
                            onPressed: () {
                              ref
                                  .read(savedRecipeIdsProvider.notifier)
                                  .save(recipe.id);
                            },
                          ),
                        ),
                      );
                  },
                );
              },
            ),
    );
  }
}
