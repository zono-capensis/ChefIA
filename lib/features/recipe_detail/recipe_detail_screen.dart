import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/widgets/platform_badge.dart';
import '../../core/widgets/recipe_image.dart';

class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({
    super.key,
    required this.recipeId,
    this.heroTag,
  });

  final String recipeId;
  final String? heroTag;

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  MeasurementUnit? _selectedUnitOverride;
  final Set<int> _checkedIngredients = {};
  final Set<int> _completedSteps = {};

  @override
  Widget build(BuildContext context) {
    final recipe = ref.watch(recipeByIdProvider(widget.recipeId));
    if (recipe == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Receta no encontrada')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No pudimos encontrar esta receta. Vuelve a Explorar para elegir otra.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final defaultUnit = ref.watch(
      settingsProvider.select((settings) => settings.defaultUnit),
    );
    final activeUnit = _selectedUnitOverride ?? defaultUnit;
    final isSaved = ref.watch(
      savedRecipeIdsProvider.select((ids) => ids.contains(recipe.id)),
    );

    void toggleSave() {
      ref.read(savedRecipeIdsProvider.notifier).toggle(recipe.id);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isSaved
                  ? 'Receta quitada de Mis Recetas'
                  : 'Receta guardada en Mis Recetas',
            ),
          ),
        );
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 300,
            pinned: true,
            stretch: true,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: _CircleHeaderButton(
                tooltip: 'Volver',
                icon: Icons.arrow_back_rounded,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
                child: _CircleHeaderButton(
                  tooltip: isSaved
                      ? 'Quitar de Mis Recetas'
                      : 'Guardar en Mis Recetas',
                  icon: isSaved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  iconColor: isSaved ? colorScheme.primary : null,
                  onPressed: toggleSave,
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.heroTag != null)
                    Hero(
                      tag: widget.heroTag!,
                      child: RecipeImage(imageUrl: recipe.imageUrl),
                    )
                  else
                    RecipeImage(imageUrl: recipe.imageUrl),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.35),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.55),
                        ],
                        stops: const [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    bottom: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        recipe.category,
                        style: TextStyle(
                          color: colorScheme.onPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipe.title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    recipe.description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _DetailChip(
                        icon: Icons.schedule_rounded,
                        label: '${recipe.totalTimeMinutes} min totales',
                      ),
                      if (recipe.prepTimeMinutes > 0)
                        _DetailChip(
                          icon: Icons.kitchen_outlined,
                          label: 'Prep ${recipe.prepTimeMinutes} min',
                        ),
                      if (recipe.cookTimeMinutes > 0)
                        _DetailChip(
                          icon: Icons.local_fire_department_outlined,
                          label: 'Cocción ${recipe.cookTimeMinutes} min',
                        ),
                      _DetailChip(
                        icon: Icons.people_outline_rounded,
                        label:
                            '${recipe.servings} ${recipe.servings == 1 ? 'porción' : 'porciones'}',
                      ),
                      PlatformBadge(platform: recipe.sourcePlatform),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: isSaved
                        ? FilledButton.tonalIcon(
                            onPressed: toggleSave,
                            icon: const Icon(Icons.bookmark_rounded),
                            label: const Text('Guardada en Mis Recetas'),
                          )
                        : FilledButton.icon(
                            onPressed: toggleSave,
                            icon: const Icon(Icons.bookmark_add_outlined),
                            label: const Text('Guardar en Mis Recetas'),
                          ),
                  ),
                  const SizedBox(height: 26),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ingredientes',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${recipe.ingredients.length} ingredientes · toca para marcar',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<MeasurementUnit>(
                      segments: const [
                        ButtonSegment(
                          value: MeasurementUnit.cups,
                          icon: Icon(Icons.local_cafe_outlined, size: 18),
                          label: Text('Tazas'),
                        ),
                        ButtonSegment(
                          value: MeasurementUnit.metric,
                          icon: Icon(Icons.scale_outlined, size: 18),
                          label: Text('g / ml'),
                        ),
                      ],
                      selected: {activeUnit},
                      onSelectionChanged: (selection) {
                        setState(() {
                          _selectedUnitOverride = selection.first;
                        });
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: recipe.ingredients.length,
                      separatorBuilder: (context, index) => const Divider(),
                      itemBuilder: (context, index) {
                        final ingredient = recipe.ingredients[index];
                        final checked = _checkedIngredients.contains(index);
                        return InkWell(
                          onTap: () {
                            setState(() {
                              if (!checked) {
                                _checkedIngredients.add(index);
                              } else {
                                _checkedIngredients.remove(index);
                              }
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  checked
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 22,
                                  color: checked
                                      ? colorScheme.secondary
                                      : colorScheme.outline,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        ingredient.name,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                              decoration: checked
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                              color: checked
                                                  ? colorScheme.onSurfaceVariant
                                                  : colorScheme.onSurface,
                                            ),
                                      ),
                                      if (ingredient.optional)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            'Opcional',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: colorScheme.tertiary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainer,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    ingredient.formatQuantity(activeUnit),
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'Preparación',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${recipe.instructions.length} pasos · toca un paso para marcarlo como listo',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: recipe.instructions.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final stepText = recipe.instructions[index];
                      final isDone = _completedSteps.contains(index);
                      return Card(
                        color: isDone
                            ? colorScheme.secondaryContainer.withValues(
                                alpha: 0.45,
                              )
                            : null,
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              if (!isDone) {
                                _completedSteps.add(index);
                              } else {
                                _completedSteps.remove(index);
                              }
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: isDone
                                        ? colorScheme.secondary
                                        : colorScheme.primaryContainer,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: isDone
                                      ? Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: colorScheme.onSecondary,
                                        )
                                      : Text(
                                          '${index + 1}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color:
                                                colorScheme.onPrimaryContainer,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    stepText,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      height: 1.45,
                                      color: isDone
                                          ? colorScheme.onSurfaceVariant
                                          : colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'Información nutricional',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Valores estimados por porción',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _NutritionTableCard(nutrition: recipe.nutrition),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleHeaderButton extends StatelessWidget {
  const _CircleHeaderButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.iconColor,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface.withValues(alpha: 0.9),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: iconColor ?? colorScheme.onSurface),
      ),
    );
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _NutritionTableCard extends StatelessWidget {
  const _NutritionTableCard({required this.nutrition});

  final NutritionInfo nutrition;

  String _formatGrams(double value) {
    final text = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
    return '$text g';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final rows = [
      ('Calorías', '${nutrition.calories} kcal', true),
      ('Proteína', _formatGrams(nutrition.proteinG), false),
      ('Carbohidratos', _formatGrams(nutrition.carbsG), false),
      ('Grasas', _formatGrams(nutrition.fatG), false),
      ('Fibra', _formatGrams(nutrition.fiberG), false),
      ('Azúcar', _formatGrams(nutrition.sugarG), false),
      ('Sodio', '${nutrition.sodiumMg} mg', false),
    ];

    return Card(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            color: colorScheme.surfaceContainerLow,
            child: Row(
              children: [
                _MacroTile(
                  label: 'Calorías',
                  value: '${nutrition.calories}',
                  unit: 'kcal',
                  highlight: true,
                ),
                _MacroTile(
                  label: 'Proteína',
                  value: nutrition.proteinG.toStringAsFixed(1),
                  unit: 'g',
                ),
                _MacroTile(
                  label: 'Carbos',
                  value: nutrition.carbsG.toStringAsFixed(1),
                  unit: 'g',
                ),
                _MacroTile(
                  label: 'Grasas',
                  value: nutrition.fatG.toStringAsFixed(1),
                  unit: 'g',
                ),
              ],
            ),
          ),
          const Divider(),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: rows[i].$3
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    rows[i].$2,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: rows[i].$3
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MacroTile extends StatelessWidget {
  const _MacroTile({
    required this.label,
    required this.value,
    required this.unit,
    this.highlight = false,
  });

  final String label;
  final String value;
  final String unit;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: highlight ? colorScheme.primary : colorScheme.onSurface,
            ),
          ),
          Text(
            unit,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
