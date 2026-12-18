import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/widgets/platform_badge.dart';
import '../../core/widgets/recipe_image.dart';
import 'importer_providers.dart';

class ImporterScreen extends ConsumerStatefulWidget {
  const ImporterScreen({super.key});

  @override
  ConsumerState<ImporterScreen> createState() => _ImporterScreenState();
}

class _ImporterScreenState extends ConsumerState<ImporterScreen> {
  late final TextEditingController _urlController;

  static const List<SourcePlatform> _supportedPlatforms = [
    SourcePlatform.youtube,
    SourcePlatform.instagram,
    SourcePlatform.tiktok,
    SourcePlatform.facebook,
  ];

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ref.read(importerProvider).url,
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El portapapeles está vacío.')),
      );
      return;
    }
    _urlController.text = text;
    ref.read(importerProvider.notifier).updateUrl(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final state = ref.watch(importerProvider);
    final serverUrl = ref.watch(
      settingsProvider.select((settings) => settings.importApiBaseUrl),
    );
    final isLoading = state.status == ImportStatus.loading;

    // Keep text field synced when a shared URL arrives via Android Share Intent.
    ref.listen<String>(
      importerProvider.select((value) => value.url),
      (previous, next) {
        if (_urlController.text != next) {
          _urlController.text = next;
          _urlController.selection = TextSelection.collapsed(
            offset: next.length,
          );
        }
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Importar receta'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colorScheme.primaryContainer,
                  colorScheme.tertiaryContainer.withValues(alpha: 0.75),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Convierte cualquier video en una receta clara',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Pega un enlace o compártelo directamente desde YouTube, Instagram, TikTok o Facebook hacia ChefIA.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer.withValues(
                      alpha: 0.9,
                    ),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _supportedPlatforms
                      .map(
                        (platform) => PlatformBadge(
                          platform: platform,
                          compact: true,
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
          if (state.receivedFromShare) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.share_rounded,
                    size: 18,
                    color: colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Enlace recibido desde otra aplicación.',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            'Enlace del video',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _urlController,
            enabled: !isLoading,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              ref.read(importerProvider.notifier).updateUrl(value);
            },
            onSubmitted: (_) {
              ref.read(importerProvider.notifier).importRecipe();
            },
            decoration: InputDecoration(
              hintText: 'https://www.youtube.com/watch?v=...',
              prefixIcon: const Icon(Icons.link_rounded),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.url.isNotEmpty)
                    IconButton(
                      tooltip: 'Borrar enlace',
                      onPressed: isLoading
                          ? null
                          : () {
                              _urlController.clear();
                              ref.read(importerProvider.notifier).reset();
                            },
                      icon: const Icon(Icons.close_rounded),
                    ),
                  IconButton(
                    tooltip: 'Pegar del portapapeles',
                    onPressed: isLoading ? null : _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste_rounded),
                  ),
                ],
              ),
            ),
          ),
          if (state.detectedPlatform != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Plataforma detectada:',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                PlatformBadge(
                  platform: state.detectedPlatform!,
                  compact: true,
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: isLoading
                      ? null
                      : () =>
                            ref.read(importerProvider.notifier).importRecipe(),
                  icon: isLoading
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.download_for_offline_outlined),
                  label: Text(
                    isLoading ? 'Importando...' : 'Importar receta',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: isLoading ? null : _pasteFromClipboard,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: const Text('Pegar'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.dns_outlined,
                size: 15,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Servidor: $serverUrl',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => context.go('/settings'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Cambiar'),
              ),
            ],
          ),
          if (state.status == ImportStatus.error &&
              state.errorMessage != null) ...[
            const SizedBox(height: 12),
            _ImportErrorCard(
              message: state.errorMessage!,
              isConnectionError: state.isConnectionError,
              onRetry: () => ref.read(importerProvider.notifier).importRecipe(),
              onOpenSettings: () => context.go('/settings'),
            ),
          ],
          if (isLoading) ...[
            const SizedBox(height: 18),
            _ExtractionProgressCard(
              stage: state.stage,
              progress: state.progress,
              etaSeconds: state.etaSeconds,
              statusMessage: state.statusMessage,
              showSlowNotice: state.showSlowNotice,
              platform: state.detectedPlatform,
            ),
          ],
          if (state.status == ImportStatus.review &&
              state.draftRecipe != null) ...[
            const SizedBox(height: 20),
            _EditableRecipePreviewCard(
              key: ValueKey(state.draftRecipe!.id),
              recipe: state.draftRecipe!,
              isSaved:
                  state.savedNotice ||
                  ref
                      .watch(savedRecipeIdsProvider)
                      .contains(state.draftRecipe!.id),
              onChanged: (updated) {
                ref.read(importerProvider.notifier).updateDraftRecipe(updated);
              },
              onSave: () {
                final saved = ref
                    .read(importerProvider.notifier)
                    .saveDraftToLibrary();
                if (saved == null) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        '"${saved.title}" guardada en Mis Recetas',
                      ),
                      action: SnackBarAction(
                        label: 'Ver',
                        onPressed: () => context.push('/recipe/${saved.id}'),
                      ),
                    ),
                  );
              },
              onOpenDetail: () {
                final draft = ref.read(importerProvider).draftRecipe;
                if (draft == null) return;
                ref.read(remoteRecipesCacheProvider.notifier).putAll([draft]);
                context.push('/recipe/${draft.id}');
              },
              onReset: () {
                _urlController.clear();
                ref.read(importerProvider.notifier).reset();
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _ExtractionProgressCard extends StatelessWidget {
  const _ExtractionProgressCard({
    required this.stage,
    required this.progress,
    required this.etaSeconds,
    required this.statusMessage,
    required this.showSlowNotice,
    this.platform,
  });

  final String stage;
  final double progress;
  final int etaSeconds;
  final String statusMessage;
  final bool showSlowNotice;
  final SourcePlatform? platform;

  String get _stageBadge => switch (stage) {
    'level1_meta' || 'level1_ai' => 'Nivel 1 · Texto',
    'level2a_audio' => 'Nivel 2A · Audio',
    'level2b_video' => 'Nivel 2B · Video',
    _ => 'Conectando',
  };

  IconData get _stageIcon => switch (stage) {
    'level2a_audio' => Icons.graphic_eq_rounded,
    'level2b_video' => Icons.videocam_outlined,
    _ => Icons.auto_awesome_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final clampedProgress = progress.clamp(0.05, 1.0);
    final percent = (clampedProgress * 100).round();
    final displayMessage = statusMessage.isNotEmpty
        ? statusMessage
        : 'Leyendo descripción y subtítulos...';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_stageIcon, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Procesando video de ${platform?.label ?? 'red social'}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _stageBadge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: clampedProgress),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (context, animatedValue, _) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: animatedValue,
                    minHeight: 8,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    displayMessage,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '$percent%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  'Tiempo estimado: ~${etaSeconds > 0 ? etaSeconds : 1} s',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (showSlowNotice) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.65,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'El servidor puede tardar un poco si estaba en reposo o si el video requiere análisis visual; no cierres la app.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ImportErrorCard extends StatelessWidget {
  const _ImportErrorCard({
    required this.message,
    required this.isConnectionError,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final String message;
  final bool isConnectionError;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      color: colorScheme.errorContainer.withValues(alpha: 0.6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isConnectionError
                      ? Icons.wifi_off_rounded
                      : Icons.error_outline_rounded,
                  color: colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                      if (!isConnectionError &&
                          !message.toLowerCase().contains('manualmente')) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Sugerencia: si la plataforma bloqueó la descarga desde la nube, prueba copiando y pegando la descripción manualmente.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer.withValues(
                              alpha: 0.9,
                            ),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Reintentar'),
                ),
                if (isConnectionError)
                  OutlinedButton.icon(
                    onPressed: onOpenSettings,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: const Text('Configurar servidor'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EditableRecipePreviewCard extends StatefulWidget {
  const _EditableRecipePreviewCard({
    super.key,
    required this.recipe,
    required this.isSaved,
    required this.onChanged,
    required this.onSave,
    required this.onOpenDetail,
    required this.onReset,
  });

  final Recipe recipe;
  final bool isSaved;
  final ValueChanged<Recipe> onChanged;
  final VoidCallback onSave;
  final VoidCallback onOpenDetail;
  final VoidCallback onReset;

  @override
  State<_EditableRecipePreviewCard> createState() =>
      _EditableRecipePreviewCardState();
}

class _EditableRecipePreviewCardState
    extends State<_EditableRecipePreviewCard> {
  late final TextEditingController _titleController;
  final TextEditingController _newIngredientController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.recipe.title);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _newIngredientController.dispose();
    super.dispose();
  }

  void _updateServings(int next) {
    final clamped = next.clamp(1, 24);
    if (clamped == widget.recipe.servings) return;
    widget.onChanged(widget.recipe.copyWith(servings: clamped));
  }

  void _removeIngredientAt(int index) {
    if (widget.recipe.ingredients.length <= 1) return;
    final next = List<Ingredient>.from(widget.recipe.ingredients)
      ..removeAt(index);
    widget.onChanged(widget.recipe.copyWith(ingredients: next));
  }

  void _addQuickIngredient() {
    final name = _newIngredientController.text.trim();
    if (name.isEmpty) return;
    final next = [
      ...widget.recipe.ingredients,
      Ingredient(
        name: name,
        amount: 1,
        unit: 'al gusto',
        metricAmount: 10,
        metricUnit: 'g',
      ),
    ];
    _newIngredientController.clear();
    widget.onChanged(widget.recipe.copyWith(ingredients: next));
  }

  Future<void> _editIngredientDialog(int index) async {
    final current = widget.recipe.ingredients[index];
    final nameController = TextEditingController(text: current.name);
    final amountController = TextEditingController(
      text: current.amount == current.amount.roundToDouble()
          ? current.amount.toInt().toString()
          : current.amount.toString(),
    );
    final unitController = TextEditingController(text: current.unit);

    final updated = await showDialog<Ingredient>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Editar ingrediente'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Ingrediente'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Cantidad'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: unitController,
                      decoration: const InputDecoration(labelText: 'Unidad'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final newName = nameController.text.trim();
                final newAmount =
                    double.tryParse(
                      amountController.text.trim().replaceAll(',', '.'),
                    ) ??
                    current.amount;
                final newUnit = unitController.text.trim();
                final scale = current.amount > 0
                    ? newAmount / current.amount
                    : 1.0;

                Navigator.of(dialogContext).pop(
                  Ingredient(
                    name: newName.isEmpty ? current.name : newName,
                    amount: newAmount,
                    unit: newUnit.isEmpty ? current.unit : newUnit,
                    metricAmount: current.metricAmount * scale,
                    metricUnit: current.metricUnit,
                    optional: current.optional,
                  ),
                );
              },
              child: const Text('Aplicar'),
            ),
          ],
        );
      },
    );

    nameController.dispose();
    amountController.dispose();
    unitController.dispose();

    if (updated != null && mounted) {
      final next = List<Ingredient>.from(widget.recipe.ingredients);
      next[index] = updated;
      widget.onChanged(widget.recipe.copyWith(ingredients: next));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final recipe = widget.recipe;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: colorScheme.secondaryContainer,
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Receta extraída · revisa o edita antes de guardar',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          AspectRatio(
            aspectRatio: 16 / 9,
            child: RecipeImage(
              imageUrl: recipe.imageUrl,
              category: recipe.category,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PlatformBadge(
                      platform: recipe.sourcePlatform,
                      compact: true,
                    ),
                    Chip(
                      label: Text(recipe.category),
                      visualDensity: VisualDensity.compact,
                    ),
                    Text(
                      '${recipe.instructions.length} pasos · ${recipe.nutrition.calories} kcal',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _titleController,
                  onChanged: (value) {
                    if (value.trim().isNotEmpty) {
                      widget.onChanged(recipe.copyWith(title: value.trim()));
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Título de la receta',
                    prefixIcon: Icon(Icons.edit_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      Icons.people_outline_rounded,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Porciones',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Reducir porciones',
                      visualDensity: VisualDensity.compact,
                      onPressed: recipe.servings > 1
                          ? () => _updateServings(recipe.servings - 1)
                          : null,
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '${recipe.servings}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Aumentar porciones',
                      visualDensity: VisualDensity.compact,
                      onPressed: recipe.servings < 24
                          ? () => _updateServings(recipe.servings + 1)
                          : null,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Ingredientes rápidos (${recipe.ingredients.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Toca un ingrediente para editarlo o agrega los que falten.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < recipe.ingredients.length; i++) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: () => _editIngredientDialog(i),
                    title: Text(
                      recipe.ingredients[i].name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${recipe.ingredients[i].formatQuantity(MeasurementUnit.cups)} · ${recipe.ingredients[i].formatQuantity(MeasurementUnit.metric)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Editar ingrediente',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () => _editIngredientDialog(i),
                        ),
                        if (recipe.ingredients.length > 1)
                          IconButton(
                            tooltip: 'Quitar ingrediente',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            onPressed: () => _removeIngredientAt(i),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _newIngredientController,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addQuickIngredient(),
                        decoration: const InputDecoration(
                          hintText: 'Agregar ingrediente rápido...',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: _addQuickIngredient,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      child: const Text('Añadir'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: widget.onSave,
                    icon: Icon(
                      widget.isSaved
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_add_outlined,
                    ),
                    label: Text(
                      widget.isSaved
                          ? 'Guardada en Mis Recetas'
                          : 'Guardar en Mis Recetas',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: widget.onOpenDetail,
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Abrir detalle'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: widget.onReset,
                      child: const Text('Nuevo enlace'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
