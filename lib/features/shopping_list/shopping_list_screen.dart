import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'shopping_list_provider.dart';

class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  final TextEditingController _addController = TextEditingController();

  @override
  void dispose() {
    _addController.dispose();
    super.dispose();
  }

  void _addManual() {
    final text = _addController.text.trim();
    if (text.isEmpty) return;
    ref.read(shoppingListProvider.notifier).addManualItem(text);
    _addController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final items = ref.watch(shoppingListProvider);
    final pending = items.where((item) => !item.checked).toList();
    final completed = items.where((item) => item.checked).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lista de Compras'),
        actions: [
          if (completed.isNotEmpty)
            TextButton(
              onPressed: () {
                ref.read(shoppingListProvider.notifier).clearChecked();
              },
              child: const Text('Limpiar comprados'),
            ),
          if (items.isNotEmpty)
            IconButton(
              tooltip: 'Vaciar lista',
              onPressed: () {
                ref.read(shoppingListProvider.notifier).clearAll();
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('Se vació la Lista de Compras.'),
                    ),
                  );
              },
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addController,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addManual(),
                  decoration: const InputDecoration(
                    hintText: 'Agregar producto manualmente...',
                    prefixIcon: Icon(Icons.add_shopping_cart_rounded),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _addManual,
                child: const Text('Agregar'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(
                        alpha: 0.7,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      size: 36,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Tu lista de compras está vacía',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Abre cualquier receta y pulsa "Agregar a lista de compras" para añadir automáticamente los ingredientes que te faltan.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (pending.isNotEmpty) ...[
              _ListSectionTitle(
                title: 'Por comprar',
                count: pending.length,
              ),
              const SizedBox(height: 8),
              Card(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: pending.length,
                  separatorBuilder: (context, index) => const Divider(),
                  itemBuilder: (context, index) {
                    return _ShoppingItemRow(item: pending[index]);
                  },
                ),
              ),
            ],
            if (completed.isNotEmpty) ...[
              const SizedBox(height: 20),
              _ListSectionTitle(
                title: 'Comprados',
                count: completed.length,
              ),
              const SizedBox(height: 8),
              Card(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: completed.length,
                  separatorBuilder: (context, index) => const Divider(),
                  itemBuilder: (context, index) {
                    return _ShoppingItemRow(item: completed[index]);
                  },
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ListSectionTitle extends StatelessWidget {
  const _ListSectionTitle({
    required this.title,
    required this.count,
  });

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '$count',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _ShoppingItemRow extends ConsumerWidget {
  const _ShoppingItemRow({required this.item});

  final ShoppingListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListTile(
      leading: Checkbox(
        value: item.checked,
        onChanged: (_) {
          ref.read(shoppingListProvider.notifier).toggleChecked(item.id);
        },
      ),
      title: Text(
        item.name,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          decoration: item.checked ? TextDecoration.lineThrough : null,
          color: item.checked
              ? colorScheme.onSurfaceVariant
              : colorScheme.onSurface,
        ),
      ),
      subtitle: (item.quantity.isNotEmpty || item.recipeTitle.isNotEmpty)
          ? Text(
              [
                if (item.quantity.isNotEmpty) item.quantity,
                if (item.recipeTitle.isNotEmpty) item.recipeTitle,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            )
          : null,
      trailing: IconButton(
        tooltip: 'Quitar de la lista',
        icon: const Icon(Icons.close_rounded, size: 18),
        onPressed: () {
          ref.read(shoppingListProvider.notifier).removeItem(item.id);
        },
      ),
      onTap: () {
        ref.read(shoppingListProvider.notifier).toggleChecked(item.id);
      },
    );
  }
}
