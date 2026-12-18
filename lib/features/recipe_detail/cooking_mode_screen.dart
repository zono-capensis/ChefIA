import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/models/models.dart';
import '../../core/services/unit_converter_service.dart';

/// Distraction-free Cooking Mode with large step typography, step completion toggles,
/// quick scaled ingredients sheet, and a keep-screen-on toggle powered by `wakelock_plus`.
class CookingModeScreen extends StatefulWidget {
  const CookingModeScreen({
    super.key,
    required this.recipe,
    required this.targetServings,
    required this.activeUnit,
    required this.initialCompletedSteps,
    this.converter = const UnitConverterService(),
  });

  final Recipe recipe;
  final int targetServings;
  final MeasurementUnit activeUnit;
  final Set<int> initialCompletedSteps;
  final UnitConverterService converter;

  @override
  State<CookingModeScreen> createState() => _CookingModeScreenState();
}

class _CookingModeScreenState extends State<CookingModeScreen> {
  late final PageController _pageController;
  late Set<int> _completedSteps;
  int _currentStep = 0;
  bool _keepScreenOn = true;

  @override
  void initState() {
    super.initState();
    _completedSteps = Set<int>.from(widget.initialCompletedSteps);
    // Start at the first uncompleted step if possible.
    final firstPending = List<int>.generate(
      widget.recipe.instructions.length,
      (i) => i,
    ).firstWhere((i) => !_completedSteps.contains(i), orElse: () => 0);
    _currentStep = firstPending;
    _pageController = PageController(initialPage: firstPending);
    _applyWakelock(true);
  }

  @override
  void dispose() {
    _applyWakelock(false);
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _applyWakelock(bool enable) async {
    try {
      if (enable) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } on MissingPluginException {
      // Safe fallback on environments without native wakelock channel (e.g. widget tests).
    } on PlatformException {
      // Ignore platform wakelock restrictions gracefully.
    }
  }

  void _toggleScreenOn() {
    final next = !_keepScreenOn;
    setState(() => _keepScreenOn = next);
    _applyWakelock(next);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            next
                ? 'Pantalla encendida activada mientras cocinas.'
                : 'Modo de pantalla normal restaurado.',
          ),
        ),
      );
  }

  void _toggleStepCompleted(int index) {
    setState(() {
      if (_completedSteps.contains(index)) {
        _completedSteps.remove(index);
      } else {
        _completedSteps.add(index);
      }
    });
  }

  void _goToStep(int index) {
    if (index < 0 || index >= widget.recipe.instructions.length) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _showIngredientsSheet() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.85,
          builder: (context, scrollController) {
            return ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              itemCount: widget.recipe.ingredients.length + 1,
              separatorBuilder: (context, index) =>
                  index == 0 ? const SizedBox(height: 12) : const Divider(),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    'Ingredientes (${widget.targetServings} ${widget.targetServings == 1 ? 'porción' : 'porciones'})',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  );
                }
                final ingredient = widget.recipe.ingredients[index - 1];
                final qty = widget.converter.formatIngredient(
                  ingredient,
                  preferredUnit: widget.activeUnit,
                  baseServings: widget.recipe.servings,
                  targetServings: widget.targetServings,
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          ingredient.name,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        qty,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final steps = widget.recipe.instructions;
    final total = steps.length;
    final isLast = _currentStep >= total - 1;
    final isCurrentDone = _completedSteps.contains(_currentStep);

    return PopScope<Set<int>>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          Navigator.of(context).pop(_completedSteps);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Salir de Modo Cocina',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(_completedSteps),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Modo Cocina',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                widget.recipe.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Ver ingredientes',
              onPressed: _showIngredientsSheet,
              icon: const Icon(Icons.list_alt_rounded),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton.filledTonal(
                tooltip: _keepScreenOn
                    ? 'Mantener pantalla encendida: activado'
                    : 'Mantener pantalla encendida: desactivado',
                onPressed: _toggleScreenOn,
                style: IconButton.styleFrom(
                  backgroundColor: _keepScreenOn
                      ? colorScheme.primaryContainer
                      : colorScheme.surfaceContainerHigh,
                  foregroundColor: _keepScreenOn
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                icon: Icon(
                  _keepScreenOn
                      ? Icons.wb_sunny_rounded
                      : Icons.wb_sunny_outlined,
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  Text(
                    'Paso ${_currentStep + 1} de $total',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _keepScreenOn
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_outlined,
                    size: 16,
                    color: _keepScreenOn
                        ? colorScheme.secondary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _keepScreenOn ? 'Pantalla encendida' : 'Pantalla normal',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: _keepScreenOn
                          ? colorScheme.secondary
                          : colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : _completedSteps.length / total,
                  minHeight: 7,
                  backgroundColor: colorScheme.surfaceContainerHigh,
                  color: colorScheme.secondary,
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: total,
                onPageChanged: (page) {
                  setState(() => _currentStep = page);
                },
                itemBuilder: (context, index) {
                  final stepText = steps[index];
                  final stepDone = _completedSteps.contains(index);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Card(
                      color: stepDone
                          ? colorScheme.secondaryContainer.withValues(
                              alpha: 0.4,
                            )
                          : null,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: stepDone
                                        ? colorScheme.secondary
                                        : colorScheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    'PASO ${index + 1}',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: stepDone
                                          ? colorScheme.onSecondary
                                          : colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                if (stepDone) ...[
                                  const SizedBox(width: 10),
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: colorScheme.secondary,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 22),
                            Text(
                              stepText,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontSize: 22,
                                height: 1.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: isCurrentDone
                          ? FilledButton.tonalIcon(
                              onPressed: () =>
                                  _toggleStepCompleted(_currentStep),
                              icon: const Icon(Icons.check_circle_rounded),
                              label: const Text('Paso completado'),
                            )
                          : FilledButton.icon(
                              onPressed: () {
                                _toggleStepCompleted(_currentStep);
                                if (!isLast) {
                                  _goToStep(_currentStep + 1);
                                }
                              },
                              icon: const Icon(
                                Icons.check_circle_outline_rounded,
                              ),
                              label: Text(
                                isLast
                                    ? 'Marcar último paso completado'
                                    : 'Completar paso y continuar',
                              ),
                            ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _currentStep > 0
                                ? () => _goToStep(_currentStep - 1)
                                : null,
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: const Text('Anterior'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isLast
                                ? () =>
                                      Navigator.of(context).pop(_completedSteps)
                                : () => _goToStep(_currentStep + 1),
                            icon: Icon(
                              isLast
                                  ? Icons.celebration_outlined
                                  : Icons.arrow_forward_rounded,
                            ),
                            label: Text(isLast ? 'Finalizar' : 'Siguiente'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
