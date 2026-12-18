import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/recipes_provider.dart';
import '../../core/widgets/recipe_card.dart';

class SavedRecipesScreen extends ConsumerWidget {
  const SavedRecipesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final savedRecipes = ref.watch(savedRecipesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis Recetas'),
        actions: [
          if (savedRecipes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${savedRecipes.length} ${savedRecipes.length == 1 ? 'guardada' : 'guardadas'}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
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
