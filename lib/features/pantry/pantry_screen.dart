import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/text_normalizer.dart';
import 'pantry_provider.dart';

class PantryScreen extends ConsumerStatefulWidget {
  const PantryScreen({super.key});

  @override
  ConsumerState<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends ConsumerState<PantryScreen> {
  final TextEditingController _addController = TextEditingController();
  final TextEditingController _filterController = TextEditingController();
  String _filterQuery = '';

  @override
  void dispose() {
    _addController.dispose();
    _filterController.dispose();
    super.dispose();
  }

  void _handleAddItem() {
    final raw = _addController.text.trim();
    if (raw.isEmpty) return;

    final added = ref.read(pantryProvider.notifier).addItem(raw);
    _addController.clear();

    if (!added && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '"${TextNormalizer.formatDisplayLabel(raw)}" ya está en Mi Despensa.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final pantryItems = ref.watch(pantryProvider);

    final normalizedFilter = TextNormalizer.normalize(_filterQuery);

    final filteredPantryItems = normalizedFilter.isEmpty
        ? pantryItems
        : pantryItems
              .where((item) => item.contains(normalizedFilter))
              .toList();

    final filteredStaples = normalizedFilter.isEmpty
        ? commonPantryStaples
        : commonPantryStaples
              .where(
                (label) =>
                    TextNormalizer.normalize(label).contains(normalizedFilter),
              )
              .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi Despensa'),
        actions: [
          if (pantryItems.isNotEmpty)
            TextButton(
              onPressed: () {
                ref.read(pantryProvider.notifier).clearAll();
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('Se vació Mi Despensa.'),
                    ),
                  );
              },
              child: const Text('Vaciar'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.kitchen_rounded,
                  color: colorScheme.onSecondaryContainer,
                  size: 26,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cocina con lo que ya tienes',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Agrega los alimentos de tu casa y en Explorar verás primero las recetas con más ingredientes disponibles.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSecondaryContainer.withValues(
                            alpha: 0.9,
                          ),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Agregar alimento',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addController,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _handleAddItem(),
                  decoration: const InputDecoration(
                    hintText: 'Ej. pollo, tomate, ajo, avena...',
                    prefixIcon: Icon(Icons.add_shopping_cart_rounded),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _handleAddItem,
                child: const Text('Agregar'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _filterController,
            onChanged: (value) => setState(() => _filterQuery = value),
            decoration: InputDecoration(
              hintText: 'Buscar o filtrar en tu despensa y sugerencias...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _filterQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Limpiar filtro',
                      onPressed: () {
                        _filterController.clear();
                        setState(() => _filterQuery = '');
                      },
                      icon: const Icon(Icons.close_rounded),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Text(
                'En tu despensa',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${pantryItems.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (pantryItems.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'Todavía no has agregado alimentos. Toca cualquiera de los básicos sugeridos abajo o escribe uno manualmente.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
            )
          else if (filteredPantryItems.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Ningún alimento de tu despensa coincide con "$_filterQuery".',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: filteredPantryItems.map((item) {
                return InputChip(
                  label: Text(formatPantryItemLabel(item)),
                  selected: true,
                  showCheckmark: false,
                  avatar: Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: colorScheme.secondary,
                  ),
                  deleteIcon: const Icon(Icons.close_rounded, size: 18),
                  deleteButtonTooltipMessage: 'Quitar de Mi Despensa',
                  onPressed: () {
                    ref.read(pantryProvider.notifier).removeItem(item);
                  },
                  onDeleted: () {
                    ref.read(pantryProvider.notifier).removeItem(item);
                  },
                );
              }).toList(),
            ),
          const SizedBox(height: 24),
          Text(
            'Sugerencias rápidas de básicos',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Toca un ingrediente para agregarlo o quitarlo rápidamente.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          if (filteredStaples.isEmpty)
            Text(
              'No hay sugerencias que coincidan con "$_filterQuery". Puedes agregarlo arriba.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: filteredStaples.map((label) {
                final normalized = TextNormalizer.normalize(label);
                final isAdded = pantryItems.contains(normalized);
                return FilterChip(
                  label: Text(label),
                  selected: isAdded,
                  onSelected: (_) {
                    ref.read(pantryProvider.notifier).toggleItem(label);
                  },
                );
              }).toList(),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.restaurant_menu_rounded),
            label: Text(
              pantryItems.isEmpty
                  ? 'Volver a Explorar'
                  : 'Ver recetas sugeridas (${pantryItems.length})',
            ),
          ),
        ),
      ),
    );
  }
}
