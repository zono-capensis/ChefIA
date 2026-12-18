import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/models.dart';
import '../../core/providers/recipes_provider.dart';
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

  static const Map<SourcePlatform, String> _sampleUrls = {
    SourcePlatform.youtube: 'https://www.youtube.com/watch?v=chefia-pollo-limon',
    SourcePlatform.instagram: 'https://www.instagram.com/reel/chefia-tostadas/',
    SourcePlatform.tiktok: 'https://www.tiktok.com/@chefia/video/740981234',
    SourcePlatform.facebook: 'https://www.facebook.com/watch/?v=chefia-empanadas',
  };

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

  void _fillSampleUrl(SourcePlatform platform) {
    final sample = _sampleUrls[platform]!;
    _urlController.text = sample;
    ref.read(importerProvider.notifier).updateUrl(sample);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final state = ref.watch(importerProvider);
    final savedIds = ref.watch(savedRecipeIdsProvider);
    final isAnalyzing = state.status == ImportStatus.analyzing;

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
                  'Pega un enlace de YouTube, Instagram, TikTok o Facebook. Extraeremos los ingredientes en tazas y gramos, los pasos y la tabla nutricional.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer.withValues(
                      alpha: 0.9,
                    ),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Enlace de la receta',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _urlController,
            enabled: !isAnalyzing,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              ref.read(importerProvider.notifier).updateUrl(value);
            },
            onSubmitted: (_) {
              ref.read(importerProvider.notifier).importMockRecipe();
            },
            decoration: InputDecoration(
              hintText: 'https://www.instagram.com/reel/...',
              prefixIcon: const Icon(Icons.link_rounded),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.url.isNotEmpty)
                    IconButton(
                      tooltip: 'Borrar enlace',
                      onPressed: isAnalyzing
                          ? null
                          : () {
                              _urlController.clear();
                              ref.read(importerProvider.notifier).reset();
                            },
                      icon: const Icon(Icons.close_rounded),
                    ),
                  IconButton(
                    tooltip: 'Pegar desde el portapapeles',
                    onPressed: isAnalyzing ? null : _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste_rounded),
                  ),
                ],
              ),
              errorText: state.errorMessage,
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
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: isAnalyzing
                ? null
                : () => ref.read(importerProvider.notifier).importMockRecipe(),
            icon: isAnalyzing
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
              isAnalyzing ? 'Analizando enlace...' : 'Importar receta',
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Plataformas compatibles (toca para probar un ejemplo)',
            style: theme.textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _sampleUrls.keys.map((platform) {
              final isSelected = state.detectedPlatform == platform;
              return ActionChip(
                avatar: Icon(platform.icon, size: 18),
                label: Text(platform.label),
                backgroundColor: isSelected
                    ? colorScheme.primaryContainer
                    : null,
                onPressed: isAnalyzing ? null : () => _fillSampleUrl(platform),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          if (isAnalyzing) _AnalyzingMockCard(platform: state.detectedPlatform),
          if (state.status == ImportStatus.success &&
              state.importedRecipe != null)
            _ImportedResultCard(
              recipe: state.importedRecipe!,
              isSaved: savedIds.contains(state.importedRecipe!.id),
              onViewDetail: () {
                context.push('/recipe/${state.importedRecipe!.id}');
              },
              onToggleSave: () {
                final recipe = state.importedRecipe!;
                final wasSaved = savedIds.contains(recipe.id);
                ref.read(savedRecipeIdsProvider.notifier).toggle(recipe.id);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      wasSaved
                          ? 'Receta quitada de Mis Recetas'
                          : 'Receta guardada en Mis Recetas',
                    ),
                  ),
                );
              },
              onReset: () {
                _urlController.clear();
                ref.read(importerProvider.notifier).reset();
              },
            ),
        ],
      ),
    );
  }
}

class _AnalyzingMockCard extends StatelessWidget {
  const _AnalyzingMockCard({this.platform});

  final SourcePlatform? platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Procesando enlace de ${platform?.label ?? 'red social'}...',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Simulación Fase 1: preparando ingredientes, medidas y nutrición.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportedResultCard extends StatelessWidget {
  const _ImportedResultCard({
    required this.recipe,
    required this.isSaved,
    required this.onViewDetail,
    required this.onToggleSave,
    required this.onReset,
  });

  final Recipe recipe;
  final bool isSaved;
  final VoidCallback onViewDetail;
  final VoidCallback onToggleSave;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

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
                    'Vista previa simulada lista (datos mock Fase 1)',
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
            child: RecipeImage(imageUrl: recipe.imageUrl),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PlatformBadge(platform: recipe.sourcePlatform, compact: true),
                const SizedBox(height: 10),
                Text(
                  recipe.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  recipe.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: onViewDetail,
                        child: const Text('Ver receta'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: onToggleSave,
                      icon: Icon(
                        isSaved
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                      ),
                      label: Text(isSaved ? 'Guardada' : 'Guardar'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onReset,
                    child: const Text('Importar otro enlace'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
