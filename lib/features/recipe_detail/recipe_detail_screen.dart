import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/models.dart';
import '../../core/providers/gemini_key_provider.dart';
import '../../core/providers/recipes_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/utils/macrolab_link_builder.dart';
import '../../core/utils/recipe_share_formatter.dart';
import '../../core/widgets/platform_badge.dart';
import '../../core/widgets/recipe_image.dart';
import '../../core/widgets/region_badge.dart';
import '../explore/explore_providers.dart';
import '../importer/data/recipe_import_service.dart';
import '../importer/importer_providers.dart';
import '../pantry/pantry_provider.dart';
import '../shopping_list/shopping_list_provider.dart';
import 'cooking_mode_screen.dart';

enum _NutritionBasis { perServing, per100g }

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
  static const int _minServings = 1;
  static const int _maxServings = 24;

  MeasurementUnit? _selectedUnitOverride;
  int? _targetServings;
  _NutritionBasis _nutritionBasis = _NutritionBasis.perServing;
  final Set<int> _checkedIngredients = {};
  final Set<int> _completedSteps = {};

  bool _isTranslating = false;
  bool _wasTranslatedInSession = false;

  bool _isAdapting = false;
  Recipe? _adaptedRecipe;
  DietTag? _adaptedDiet;
  String? _adaptationNote;
  DietTag? _infeasibleDiet;
  String? _infeasibleMessage;

  bool _canShowTranslateButton(Recipe recipe) {
    if (_wasTranslatedInSession || _adaptedRecipe != null) return false;
    return recipe.id.startsWith('mealdb_') || recipe.id.startsWith('sp_');
  }

  Future<void> _showMissingApiKeyDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.vpn_key_outlined),
          title: const Text('API Key de Gemini requerida'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                context.go('/settings');
              },
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Ir a Ajustes'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _translateRecipe(Recipe recipe) async {
    if (_isTranslating) return;

    final userApiKey = await ref
        .read(geminiApiKeyProvider.notifier)
        .ensureLoaded();
    if (!mounted) return;
    if (userApiKey == null || userApiKey.isEmpty) {
      await _showMissingApiKeyDialog(RecipeImportService.missingApiKeyMessage);
      return;
    }

    setState(() => _isTranslating = true);

    final baseUrl = ref.read(settingsProvider).importApiBaseUrl;
    final service = ref.read(recipeImportServiceProvider);

    try {
      final translated = await service.translateRecipe(
        baseUrl: baseUrl,
        recipe: recipe,
      );
      if (!mounted) return;

      ref.read(remoteRecipesCacheProvider.notifier).putAll([translated]);
      final isStoredLocally = ref
          .read(recipesProvider)
          .any((item) => item.id == translated.id);
      if (isStoredLocally) {
        ref.read(recipesProvider.notifier).addRecipe(translated);
      }

      setState(() {
        _isTranslating = false;
        _wasTranslatedInSession = true;
      });

      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: Duration(seconds: 2),
            content: Text(
              'Receta traducida al español. Puedes guardarla en Mis recetas.',
            ),
          ),
        );
    } on RecipeImportException catch (error) {
      if (!mounted) return;
      setState(() => _isTranslating = false);
      if (error.isAuthError) {
        await _showMissingApiKeyDialog(error.message);
        return;
      }
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: const Duration(seconds: 3),
            content: Text(error.message),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isTranslating = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: Duration(seconds: 2),
            content: Text(
              'No pudimos traducir la receta en este momento. Inténtalo de nuevo.',
            ),
          ),
        );
    }
  }

  Future<void> _openAdaptSheet(Recipe baseRecipe) async {
    if (_isAdapting) return;

    final selectedDiet = await showModalBottomSheet<DietTag>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colorScheme = theme.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Adaptar receta con ChefIA',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Elige la dieta objetivo. ChefIA evaluará primero si es culinariamente viable.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                for (final diet in DietTag.values)
                  ListTile(
                    dense: true,
                    leading: Text(
                      diet.emoji,
                      style: const TextStyle(fontSize: 22),
                    ),
                    title: Text(
                      diet.label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: baseRecipe.dietTags.contains(diet.key)
                        ? const Text('Esta receta ya cumple esta dieta')
                        : null,
                    trailing: baseRecipe.dietTags.contains(diet.key)
                        ? Icon(
                            Icons.check_circle_rounded,
                            color: colorScheme.secondary,
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(sheetContext).pop(diet),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (selectedDiet == null || !mounted) return;
    await _runRecipeAdaptation(baseRecipe: baseRecipe, targetDiet: selectedDiet);
  }

  Future<void> _runRecipeAdaptation({
    required Recipe baseRecipe,
    required DietTag targetDiet,
  }) async {
    final userApiKey = await ref
        .read(geminiApiKeyProvider.notifier)
        .ensureLoaded();
    if (!mounted) return;
    if (userApiKey == null || userApiKey.isEmpty) {
      await _showMissingApiKeyDialog(RecipeImportService.missingApiKeyMessage);
      return;
    }

    setState(() {
      _isAdapting = true;
      _infeasibleDiet = null;
      _infeasibleMessage = null;
    });

    final baseUrl = ref.read(settingsProvider).importApiBaseUrl;
    final service = ref.read(recipeImportServiceProvider);

    try {
      final result = await service.adaptRecipe(
        baseUrl: baseUrl,
        recipe: baseRecipe,
        targetDiet: targetDiet,
      );
      if (!mounted) return;

      if (result.feasible && result.adaptedRecipe != null) {
        final adapted = result.adaptedRecipe!;
        ref.read(remoteRecipesCacheProvider.notifier).putAll([adapted]);
        setState(() {
          _isAdapting = false;
          _adaptedRecipe = adapted;
          _adaptedDiet = targetDiet;
          _adaptationNote =
              (result.adaptationNote != null &&
                  result.adaptationNote!.isNotEmpty)
              ? result.adaptationNote
              : result.message;
          _targetServings = null;
          _checkedIngredients.clear();
          _completedSteps.clear();
        });
      } else {
        setState(() {
          _isAdapting = false;
          _infeasibleDiet = targetDiet;
          _infeasibleMessage = result.message.isNotEmpty
              ? result.message
              : 'Esta receta no se puede adaptar a ${targetDiet.label} sin arruinar su resultado. Te recomendamos buscar una receta nativa.';
        });
      }
    } on RecipeImportException catch (error) {
      if (!mounted) return;
      setState(() => _isAdapting = false);
      if (error.isAuthError) {
        await _showMissingApiKeyDialog(error.message);
        return;
      }
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: const Duration(seconds: 3),
            content: Text(error.message),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isAdapting = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: Duration(seconds: 2),
            content: Text(
              'No pudimos adaptar la receta en este momento. Inténtalo de nuevo.',
            ),
          ),
        );
    }
  }

  void _exploreNativeDiet(DietTag diet) {
    ref.read(exploreFilterProvider.notifier).filterBySingleDiet(diet.key);
    ref.read(exploreRemoteProvider.notifier).fetchNow();
    context.go('/explore');
  }

  static const String _unsplashReferralHome =
      'https://unsplash.com/?utm_source=ChefIA&utm_medium=referral';

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Ignore gracefully if no browser is available in test environments.
    }
  }

  Future<void> _registerInMacroLab({
    required Recipe recipe,
    required NutritionInfo displayedNutrition,
    required bool isPer100g,
    required int activeServings,
  }) async {
    final converter = ref.read(unitConverterProvider);
    final uri = buildMacroLabDeepLinkUri(
      recipe: recipe,
      displayedNutrition: displayedNutrition,
      isPer100g: isPer100g,
      activeServings: activeServings,
      converter: converter,
    );

    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      launched = false;
    } on MissingPluginException {
      launched = false;
    } catch (_) {
      launched = false;
    }

    if (!launched && mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: Duration(seconds: 2),
            content: Text('MacroLab no está instalada en este dispositivo'),
          ),
        );
    }
  }

  Future<void> _shareRecipe({
    required Recipe recipe,
    required int activeServings,
    required MeasurementUnit activeUnit,
  }) async {
    final converter = ref.read(unitConverterProvider);
    final shareText = formatRecipeForSharing(
      recipe: recipe,
      servings: activeServings,
      unit: activeUnit,
      converter: converter,
    );

    try {
      await SharePlus.instance.share(
        ShareParams(
          text: shareText,
          subject: recipe.title,
        ),
      );
    } on MissingPluginException {
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: shareText));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: Duration(seconds: 2),
            content: Text('Receta copiada al portapapeles para compartir.'),
          ),
        );
    }
  }

  Future<void> _openCookingMode({
    required Recipe recipe,
    required int activeServings,
    required MeasurementUnit activeUnit,
  }) async {
    final converter = ref.read(unitConverterProvider);
    final updatedSteps = await Navigator.of(context).push<Set<int>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => CookingModeScreen(
          recipe: recipe,
          targetServings: activeServings,
          activeUnit: activeUnit,
          initialCompletedSteps: _completedSteps,
          converter: converter,
        ),
      ),
    );

    if (updatedSteps != null && mounted) {
      setState(() {
        _completedSteps
          ..clear()
          ..addAll(updatedSteps);
      });
    }
  }

  void _addMissingToShoppingList({
    required Recipe recipe,
    required List<String> pantryItems,
    required MeasurementUnit activeUnit,
    required int activeServings,
  }) {
    final missing = recipe.ingredients
        .where(
          (ingredient) => !isIngredientInPantry(ingredient.name, pantryItems),
        )
        .toList();

    if (missing.isEmpty) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: Duration(seconds: 2),
            content: Text(
              '¡Ya tienes todos los ingredientes en Mi Despensa!',
            ),
          ),
        );
      return;
    }

    final converter = ref.read(unitConverterProvider);
    final addedCount = ref
        .read(shoppingListProvider.notifier)
        .addMissingIngredients(
          recipe: recipe,
          missingIngredients: missing,
          preferredUnit: activeUnit,
          targetServings: activeServings,
          converter: converter,
        );

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.fixed,
          duration: const Duration(seconds: 3),
          content: Text(
            addedCount > 0
                ? 'Se ${addedCount == 1 ? 'agregó 1 ingrediente faltante' : 'agregaron $addedCount ingredientes faltantes'} a tu Lista de Compras.'
                : 'Esos ingredientes faltantes ya estaban en tu Lista de Compras.',
          ),
          action: SnackBarAction(
            label: 'Ver lista',
            onPressed: () => context.push('/shopping-list'),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final originalRecipe = ref.watch(recipeByIdProvider(widget.recipeId));
    if (originalRecipe == null) {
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

    final recipe = _adaptedRecipe ?? originalRecipe;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final defaultUnit = ref.watch(
      settingsProvider.select((settings) => settings.defaultUnit),
    );
    final activeUnit = _selectedUnitOverride ?? defaultUnit;
    final activeServings = (_targetServings ?? recipe.servings).clamp(
      _minServings,
      _maxServings,
    );
    final converter = ref.watch(unitConverterProvider);
    final pantryItems = ref.watch(pantryProvider);
    final pantryMatchCount = countRecipePantryMatches(recipe, pantryItems);
    final missingCount = recipe.ingredients.length - pantryMatchCount;
    final isSaved = ref.watch(
      savedRecipeIdsProvider.select((ids) => ids.contains(recipe.id)),
    );
    final showTranslate = _canShowTranslateButton(originalRecipe);

    final weightEstimate = recipe.resolveTotalWeight(converter: converter);
    final displayedNutrition = _nutritionBasis == _NutritionBasis.per100g
        ? recipe.nutritionPer100g(converter: converter)
        : recipe.nutrition;

    void updateServings(int next) {
      final clamped = next.clamp(_minServings, _maxServings);
      if (clamped == activeServings) return;
      setState(() => _targetServings = clamped);
    }

    void toggleSave() {
      ref.read(savedRecipeIdsProvider.notifier).toggleRecipe(recipe);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.fixed,
            duration: const Duration(seconds: 2),
            content: Text(
              isSaved
                  ? 'Receta quitada de Mis recetas.'
                  : 'Receta guardada en Mis recetas.',
            ),
          ),
        );
    }

    final totalSteps = recipe.instructions.length;
    final completedStepsCount = _completedSteps.length;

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
                padding: const EdgeInsets.only(right: 4, top: 8, bottom: 8),
                child: _CircleHeaderButton(
                  tooltip: 'Compartir receta',
                  icon: Icons.share_rounded,
                  onPressed: () => _shareRecipe(
                    recipe: recipe,
                    activeServings: activeServings,
                    activeUnit: activeUnit,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
                child: _CircleHeaderButton(
                  tooltip: isSaved
                      ? 'Quitar de Mis recetas'
                      : 'Guardar en Mis recetas',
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
                      child: RecipeImage(
                        imageUrl: recipe.imageUrl,
                        category: recipe.category,
                      ),
                    )
                  else
                    RecipeImage(
                      imageUrl: recipe.imageUrl,
                      category: recipe.category,
                    ),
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
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (recipe.imageAuthor != null &&
                      recipe.imageAuthor!.isNotEmpty) ...[
                    _UnsplashAttributionLine(
                      authorName: recipe.imageAuthor!,
                      onTapAuthor: () => _openExternalUrl(
                        recipe.imageAuthorUrl ?? _unsplashReferralHome,
                      ),
                      onTapUnsplash: () =>
                          _openExternalUrl(_unsplashReferralHome),
                    ),
                    const SizedBox(height: 10),
                  ],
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
                            '$activeServings ${activeServings == 1 ? 'porción' : 'porciones'}',
                      ),
                      if (recipe.region != null)
                        RegionBadge(region: recipe.region!),
                      PlatformBadge(platform: recipe.sourcePlatform),
                      for (final tag in recipe.dietTags
                          .map(DietTag.fromKey)
                          .whereType<DietTag>())
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${tag.emoji} ${tag.label}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _openCookingMode(
                            recipe: recipe,
                            activeServings: activeServings,
                            activeUnit: activeUnit,
                          ),
                          icon: const Icon(Icons.restaurant_rounded),
                          label: const Text('Modo Cocina'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: isSaved
                            ? FilledButton.tonalIcon(
                                onPressed: toggleSave,
                                icon: const Icon(Icons.bookmark_rounded),
                                label: const Text('Guardada'),
                              )
                            : OutlinedButton.icon(
                                onPressed: toggleSave,
                                icon: const Icon(Icons.bookmark_add_outlined),
                                label: const Text('Guardar'),
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isAdapting
                            ? null
                            : () => _openAdaptSheet(originalRecipe),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        icon: _isAdapting
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colorScheme.primary,
                                ),
                              )
                            : const Icon(
                                Icons.auto_fix_high_rounded,
                                size: 18,
                              ),
                        label: Text(
                          _isAdapting
                              ? 'Evaluando adaptación...'
                              : 'Adaptar receta',
                        ),
                      ),
                      if (showTranslate)
                        OutlinedButton.icon(
                          onPressed: _isTranslating
                              ? null
                              : () => _translateRecipe(originalRecipe),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                          ),
                          icon: _isTranslating
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colorScheme.primary,
                                  ),
                                )
                              : const Icon(Icons.translate_rounded, size: 18),
                          label: Text(
                            _isTranslating
                                ? 'Traduciendo...'
                                : 'Traducir al español',
                          ),
                        ),
                    ],
                  ),
                  if (_adaptedRecipe != null && _adaptedDiet != null) ...[
                    const SizedBox(height: 14),
                    _AdaptedNoticeCard(
                      diet: _adaptedDiet!,
                      note:
                          _adaptationNote ??
                          'Receta adaptada a ${_adaptedDiet!.label}.',
                      isSaved: isSaved,
                      onSaveAdapted: toggleSave,
                      onRestoreOriginal: () {
                        setState(() {
                          _adaptedRecipe = null;
                          _adaptedDiet = null;
                          _adaptationNote = null;
                          _targetServings = null;
                          _checkedIngredients.clear();
                          _completedSteps.clear();
                        });
                      },
                    ),
                  ],
                  if (_infeasibleMessage != null &&
                      _infeasibleDiet != null) ...[
                    const SizedBox(height: 14),
                    _InfeasibleAdaptationCard(
                      diet: _infeasibleDiet!,
                      message: _infeasibleMessage!,
                      onExploreNative: () =>
                          _exploreNativeDiet(_infeasibleDiet!),
                      onDismiss: () {
                        setState(() {
                          _infeasibleDiet = null;
                          _infeasibleMessage = null;
                        });
                      },
                    ),
                  ],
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
                              pantryMatchCount > 0
                                  ? '${recipe.ingredients.length} ingredientes · tienes $pantryMatchCount en tu despensa'
                                  : '${recipe.ingredients.length} ingredientes · toca para marcar',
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
                  _ServingsScalerCard(
                    activeServings: activeServings,
                    originalServings: recipe.servings,
                    minServings: _minServings,
                    maxServings: _maxServings,
                    onDecrement: () => updateServings(activeServings - 1),
                    onIncrement: () => updateServings(activeServings + 1),
                    onReset: () => updateServings(recipe.servings),
                  ),
                  const SizedBox(height: 10),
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
                        final inPantry = isIngredientInPantry(
                          ingredient.name,
                          pantryItems,
                        );
                        final formattedQty = converter.formatIngredient(
                          ingredient,
                          preferredUnit: activeUnit,
                          baseServings: recipe.servings,
                          targetServings: activeServings,
                        );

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
                                      if (inPantry || ingredient.optional)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              if (inPantry)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: colorScheme
                                                        .secondaryContainer,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.kitchen_rounded,
                                                        size: 12,
                                                        color: colorScheme
                                                            .onSecondaryContainer,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        'En tu despensa',
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: colorScheme
                                                                  .onSecondaryContainer,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              if (ingredient.optional)
                                                Text(
                                                  'Opcional',
                                                  style: theme
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: colorScheme
                                                            .tertiary,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                            ],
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
                                    formattedQty,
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
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _addMissingToShoppingList(
                        recipe: recipe,
                        pantryItems: pantryItems,
                        activeUnit: activeUnit,
                        activeServings: activeServings,
                      ),
                      icon: const Icon(Icons.add_shopping_cart_rounded),
                      label: Text(
                        missingCount > 0 && pantryMatchCount > 0
                            ? 'Agregar a lista de compras ($missingCount faltantes)'
                            : 'Agregar a lista de compras',
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Preparación',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '$completedStepsCount de $totalSteps pasos completados',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (completedStepsCount > 0)
                        TextButton(
                          onPressed: () {
                            setState(() => _completedSteps.clear());
                          },
                          child: const Text('Reiniciar'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: totalSteps == 0
                          ? 0
                          : completedStepsCount / totalSteps,
                      minHeight: 6,
                      backgroundColor: colorScheme.surfaceContainerHigh,
                      color: colorScheme.secondary,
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
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Paso ${index + 1}',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: isDone
                                                  ? colorScheme.secondary
                                                  : colorScheme.primary,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        stepText,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              height: 1.45,
                                              decoration: isDone
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                              color: isDone
                                                  ? colorScheme.onSurfaceVariant
                                                  : colorScheme.onSurface,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Checkbox(
                                  value: isDone,
                                  onChanged: (_) {
                                    setState(() {
                                      if (!isDone) {
                                        _completedSteps.add(index);
                                      } else {
                                        _completedSteps.remove(index);
                                      }
                                    });
                                  },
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
                    _nutritionBasis == _NutritionBasis.per100g
                        ? 'Valores estimados por cada 100 g'
                        : 'Valores estimados por porción',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<_NutritionBasis>(
                      segments: const [
                        ButtonSegment(
                          value: _NutritionBasis.perServing,
                          label: Text('Por porción'),
                        ),
                        ButtonSegment(
                          value: _NutritionBasis.per100g,
                          label: Text('Por 100 g'),
                        ),
                      ],
                      selected: {_nutritionBasis},
                      onSelectionChanged: (selection) {
                        setState(() => _nutritionBasis = selection.first);
                      },
                    ),
                  ),
                  if (_nutritionBasis == _NutritionBasis.per100g &&
                      weightEstimate.isEstimated) ...[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            weightEstimate.isLowConfidence
                                ? 'Estimación aproximada basada en peso estándar (~${weightEstimate.grams.round()} g totales).'
                                : 'Estimación calculada con el peso total de los ingredientes (~${weightEstimate.grams.round()} g).',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  _NutritionTableCard(nutrition: displayedNutrition),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _registerInMacroLab(
                        recipe: recipe,
                        displayedNutrition: displayedNutrition,
                        isPer100g: _nutritionBasis == _NutritionBasis.per100g,
                        activeServings: activeServings,
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Registrar en MacroLab'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnsplashAttributionLine extends StatelessWidget {
  const _UnsplashAttributionLine({
    required this.authorName,
    required this.onTapAuthor,
    required this.onTapUnsplash,
  });

  final String authorName;
  final VoidCallback onTapAuthor;
  final VoidCallback onTapUnsplash;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mutedStyle = theme.textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final linkStyle = theme.textTheme.labelSmall?.copyWith(
      color: colorScheme.primary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(
          Icons.photo_camera_outlined,
          size: 13,
          color: colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 5),
        Text('Foto por ', style: mutedStyle),
        InkWell(
          onTap: onTapAuthor,
          child: Text(authorName, style: linkStyle),
        ),
        Text(' en ', style: mutedStyle),
        InkWell(
          onTap: onTapUnsplash,
          child: Text('Unsplash', style: linkStyle),
        ),
      ],
    );
  }
}

class _AdaptedNoticeCard extends StatelessWidget {
  const _AdaptedNoticeCard({
    required this.diet,
    required this.note,
    required this.isSaved,
    required this.onSaveAdapted,
    required this.onRestoreOriginal,
  });

  final DietTag diet;
  final String note;
  final bool isSaved;
  final VoidCallback onSaveAdapted;
  final VoidCallback onRestoreOriginal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      color: colorScheme.secondaryContainer.withValues(alpha: 0.7),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(diet.emoji, style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Receta adaptada a ${diet.label}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSecondaryContainer,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onSaveAdapted,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                  ),
                  icon: Icon(
                    isSaved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_add_outlined,
                    size: 18,
                  ),
                  label: Text(
                    isSaved ? 'Guardada en Mis recetas' : 'Guardar adaptada',
                  ),
                ),
                TextButton(
                  onPressed: onRestoreOriginal,
                  child: const Text('Volver a la original'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfeasibleAdaptationCard extends StatelessWidget {
  const _InfeasibleAdaptationCard({
    required this.diet,
    required this.message,
    required this.onExploreNative,
    required this.onDismiss,
  });

  final DietTag diet;
  final String message;
  final VoidCallback onExploreNative;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      color: colorScheme.tertiaryContainer.withValues(alpha: 0.7),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: colorScheme.onTertiaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No recomendamos adaptarla a ${diet.label}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.onTertiaryContainer,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar aviso',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onTertiaryContainer,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: onExploreNative,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
              ),
              icon: const Icon(Icons.explore_outlined, size: 18),
              label: Text('Buscar recetas ${diet.label}'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServingsScalerCard extends StatelessWidget {
  const _ServingsScalerCard({
    required this.activeServings,
    required this.originalServings,
    required this.minServings,
    required this.maxServings,
    required this.onDecrement,
    required this.onIncrement,
    required this.onReset,
  });

  final int activeServings;
  final int originalServings;
  final int minServings;
  final int maxServings;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isScaled = activeServings != originalServings;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.people_outline_rounded, color: colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Porciones',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (isScaled)
                    GestureDetector(
                      onTap: onReset,
                      child: Text(
                        'Original: $originalServings · Restablecer',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    Text(
                      'Ajusta las cantidades al instante',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Reducir porciones',
              visualDensity: VisualDensity.compact,
              onPressed: activeServings > minServings ? onDecrement : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '$activeServings',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Aumentar porciones',
              visualDensity: VisualDensity.compact,
              onPressed: activeServings < maxServings ? onIncrement : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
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
