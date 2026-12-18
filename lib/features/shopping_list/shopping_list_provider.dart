import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/services/unit_converter_service.dart';
import '../../core/utils/text_normalizer.dart';

/// Persisted shopping list entry generated from missing recipe ingredients or manual input.
class ShoppingListItem {
  const ShoppingListItem({
    required this.id,
    required this.name,
    this.quantity = '',
    this.recipeTitle = '',
    this.checked = false,
  });

  final String id;
  final String name;
  final String quantity;
  final String recipeTitle;
  final bool checked;

  ShoppingListItem copyWith({
    String? id,
    String? name,
    String? quantity,
    String? recipeTitle,
    bool? checked,
  }) {
    return ShoppingListItem(
      id: id ?? this.id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      recipeTitle: recipeTitle ?? this.recipeTitle,
      checked: checked ?? this.checked,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'quantity': quantity,
    'recipeTitle': recipeTitle,
    'checked': checked,
  };

  factory ShoppingListItem.fromJson(Map<String, dynamic> json) {
    return ShoppingListItem(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      quantity: json['quantity'] as String? ?? '',
      recipeTitle: json['recipeTitle'] as String? ?? '',
      checked: json['checked'] as bool? ?? false,
    );
  }
}

class ShoppingListNotifier extends Notifier<List<ShoppingListItem>> {
  @override
  List<ShoppingListItem> build() {
    final storage = ref.watch(localStorageServiceProvider);
    final raw = storage.loadShoppingListRaw();
    return List<ShoppingListItem>.unmodifiable(
      raw
          .map(ShoppingListItem.fromJson)
          .where((item) => item.id.isNotEmpty && item.name.isNotEmpty),
    );
  }

  /// Adds missing ingredients from a recipe (already filtered against Mi Despensa).
  /// Returns the number of newly added items (skipping duplicates already pending).
  int addMissingIngredients({
    required Recipe recipe,
    required List<Ingredient> missingIngredients,
    required MeasurementUnit preferredUnit,
    required int targetServings,
    required UnitConverterService converter,
  }) {
    if (missingIngredients.isEmpty) return 0;

    final existingKeys = state
        .where((item) => !item.checked)
        .map(
          (item) =>
              '${TextNormalizer.normalize(item.name)}|${TextNormalizer.normalize(item.recipeTitle)}',
        )
        .toSet();

    final toAdd = <ShoppingListItem>[];
    final nowMicros = DateTime.now().microsecondsSinceEpoch;
    var index = 0;

    for (final ingredient in missingIngredients) {
      final normalizedKey =
          '${TextNormalizer.normalize(ingredient.name)}|${TextNormalizer.normalize(recipe.title)}';
      if (existingKeys.contains(normalizedKey)) continue;

      existingKeys.add(normalizedKey);
      final formattedQty = converter.formatIngredient(
        ingredient,
        preferredUnit: preferredUnit,
        baseServings: recipe.servings,
        targetServings: targetServings,
      );
      toAdd.add(
        ShoppingListItem(
          id: 'shop_${nowMicros}_${index++}',
          name: ingredient.name,
          quantity: formattedQty,
          recipeTitle: recipe.title,
        ),
      );
    }

    if (toAdd.isEmpty) return 0;

    final next = [...toAdd, ...state];
    _persist(next);
    return toAdd.length;
  }

  /// Adds a single manual item to the shopping list.
  bool addManualItem(String rawName, {String quantity = ''}) {
    final cleaned = rawName.trim();
    if (cleaned.isEmpty) return false;
    final item = ShoppingListItem(
      id: 'shop_manual_${DateTime.now().microsecondsSinceEpoch}',
      name: cleaned,
      quantity: quantity.trim(),
    );
    _persist([item, ...state]);
    return true;
  }

  void toggleChecked(String id) {
    final next = state
        .map(
          (item) =>
              item.id == id ? item.copyWith(checked: !item.checked) : item,
        )
        .toList();
    _persist(next);
  }

  void removeItem(String id) {
    final next = state.where((item) => item.id != id).toList();
    _persist(next);
  }

  void clearChecked() {
    final next = state.where((item) => !item.checked).toList();
    _persist(next);
  }

  void clearAll() {
    if (state.isEmpty) return;
    _persist(const []);
  }

  void _persist(List<ShoppingListItem> items) {
    state = List<ShoppingListItem>.unmodifiable(items);
    ref
        .read(localStorageServiceProvider)
        .saveShoppingListRaw(items.map((item) => item.toJson()).toList());
  }
}

final shoppingListProvider =
    NotifierProvider<ShoppingListNotifier, List<ShoppingListItem>>(
      ShoppingListNotifier.new,
    );

/// Count of unchecked (pending) shopping list items.
final pendingShoppingCountProvider = Provider<int>((ref) {
  final items = ref.watch(shoppingListProvider);
  return items.where((item) => !item.checked).length;
});
