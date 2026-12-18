import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/mock_recipes.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/widgets/recipe_card.dart';
import '../pantry/pantry_provider.dart';
import 'explore_providers.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(exploreFilterProvider).query,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    ref.read(exploreFilterProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final filter = ref.watch(exploreFilterProvider);
    final suggestions = ref.watch(exploreSuggestionsProvider);
    final savedIds = ref.watch(savedRecipeIdsProvider);
    final pantryItems = ref.watch(pantryProvider);
    final hasPantryItems = pantryItems.isNotEmpty;
    final matchingCount = suggestions
        .where((item) => item.pantryMatchCount > 0)
        .length;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            titleSpacing: 16,
            title: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    Icons.soup_kitchen_rounded,
                    color: colorScheme.onPrimaryContainer,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ChefIA',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      Text(
                        '¿Qué vamos a cocinar hoy?',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: ActionChip(
                  avatar: Icon(
                    Icons.kitchen_rounded,
                    size: 17,
                    color: hasPantryItems
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.primary,
                  ),
                  label: Text(
                    hasPantryItems
                        ? 'Mi despensa (${pantryItems.length})'
                        : 'Mi despensa',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: hasPantryItems
                          ? colorScheme.onSecondaryContainer
                          : colorScheme.onSurface,
                    ),
                  ),
                  backgroundColor: hasPantryItems
                      ? colorScheme.secondaryContainer
                      : colorScheme.surfaceContainerLow,
                  side: BorderSide(
                    color: hasPantryItems
                        ? colorScheme.secondary.withValues(alpha: 0.4)
                        : colorScheme.outlineVariant,
                  ),
                  onPressed: () => context.push('/pantry'),
                ),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _searchController,
                onChanged: (value) {
                  ref.read(exploreFilterProvider.notifier).setQuery(value);
                },
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Buscar recetas, ingredientes o plataformas...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: filter.query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpiar búsqueda',
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(exploreFilterProvider.notifier)
                                .setQuery('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 54,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                scrollDirection: Axis.horizontal,
                itemCount: exploreCategories.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final category = exploreCategories[index];
                  final isSelected = filter.selectedCategory == category;
                  return FilterChip(
                    label: Text(category),
                    selected: isSelected,
                    showCheckmark: false,
                    onSelected: (_) {
                      ref
                          .read(exploreFilterProvider.notifier)
                          .setCategory(category);
                    },
                  );
                },
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasPantryItems
                              ? (filter.selectedCategory == 'Todas'
                                    ? 'Sugeridas para tu despensa'
                                    : '${filter.selectedCategory} · tu despensa')
                              : (filter.selectedCategory == 'Todas'
                                    ? 'Descubre recetas'
                                    : filter.selectedCategory),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (hasPantryItems)
                          Text(
                            matchingCount > 0
                                ? '$matchingCount ${matchingCount == 1 ? 'receta coincide' : 'recetas coinciden'} con tus ingredientes'
                                : 'Sin coincidencias directas; mostrando todas',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!hasPantryItems && suggestions.length > 1)
                    TextButton.icon(
                      onPressed: () {
                        ref
                            .read(exploreShuffleSeedProvider.notifier)
                            .reshuffle();
                      },
                      icon: const Icon(Icons.shuffle_rounded, size: 18),
                      label: const Text('Mezclar'),
                    )
                  else
                    Text(
                      '${suggestions.length} ${suggestions.length == 1 ? 'receta' : 'recetas'}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (suggestions.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.search_off_rounded,
                        size: 56,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No encontramos recetas con ese filtro',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Prueba con otro ingrediente o vuelve a explorar todas las categorías.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.tonalIcon(
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Limpiar filtros'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final crossAxisCount = width >= 900
                      ? 3
                      : width >= 600
                      ? 2
                      : 1;

                  if (crossAxisCount == 1) {
                    return SliverList.separated(
                      itemCount: suggestions.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 16),
                      itemBuilder: (context, index) {
                        final item = suggestions[index];
                        final recipe = item.recipe;
                        final isSaved = savedIds.contains(recipe.id);
                        final heroTag = 'explore-${recipe.id}';
                        return RecipeCard(
                          recipe: recipe,
                          isSaved: isSaved,
                          heroTag: heroTag,
                          pantryMatchCount: item.pantryMatchCount,
                          onTap: () => context.push(
                            '/recipe/${recipe.id}',
                            extra: heroTag,
                          ),
                          onToggleSave: () {
                            ref
                                .read(savedRecipeIdsProvider.notifier)
                                .toggle(recipe.id);
                          },
                        );
                      },
                    );
                  }

                  return SliverGrid.builder(
                    itemCount: suggestions.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 0.86,
                    ),
                    itemBuilder: (context, index) {
                      final item = suggestions[index];
                      final recipe = item.recipe;
                      final isSaved = savedIds.contains(recipe.id);
                      final heroTag = 'explore-${recipe.id}';
                      return RecipeCard(
                        recipe: recipe,
                        isSaved: isSaved,
                        heroTag: heroTag,
                        pantryMatchCount: item.pantryMatchCount,
                        onTap: () => context.push(
                          '/recipe/${recipe.id}',
                          extra: heroTag,
                        ),
                        onToggleSave: () {
                          ref
                              .read(savedRecipeIdsProvider.notifier)
                              .toggle(recipe.id);
                        },
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
