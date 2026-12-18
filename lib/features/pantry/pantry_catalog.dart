import '../../core/utils/text_normalizer.dart';

/// Single catalog ingredient with display name and identifying emoji.
class PantryCatalogItem {
  const PantryCatalogItem({
    required this.name,
    required this.emoji,
  });

  final String name;
  final String emoji;

  String get normalizedKey => TextNormalizer.normalize(name);
}

/// Visual category of pantry ingredients.
class PantryCategory {
  const PantryCategory({
    required this.id,
    required this.title,
    required this.emoji,
    required this.items,
  });

  final String id;
  final String title;
  final String emoji;
  final List<PantryCatalogItem> items;
}

/// Default emoji used for user-added custom ingredients not in the predefined catalog.
const String defaultCustomPantryEmoji = '🛒';

/// Curated Spanish pantry catalog organized into 7 clear culinary categories.
const List<PantryCategory> pantryCategories = [
  PantryCategory(
    id: 'proteinas',
    title: 'Proteínas',
    emoji: '🍖',
    items: [
      PantryCatalogItem(name: 'Pollo', emoji: '🍗'),
      PantryCatalogItem(name: 'Carne de res', emoji: '🥩'),
      PantryCatalogItem(name: 'Cerdo', emoji: '🥓'),
      PantryCatalogItem(name: 'Pescado', emoji: '🐟'),
      PantryCatalogItem(name: 'Salmón', emoji: '🐟'),
      PantryCatalogItem(name: 'Atún', emoji: '🥫'),
      PantryCatalogItem(name: 'Camarones', emoji: '🦐'),
      PantryCatalogItem(name: 'Huevo', emoji: '🥚'),
      PantryCatalogItem(name: 'Tofu', emoji: '🧈'),
      PantryCatalogItem(name: 'Lentejas', emoji: '🫘'),
      PantryCatalogItem(name: 'Garbanzos', emoji: '🧆'),
      PantryCatalogItem(name: 'Frijoles', emoji: '🫘'),
      PantryCatalogItem(name: 'Jamón', emoji: '🍖'),
      PantryCatalogItem(name: 'Salchicha', emoji: '🌭'),
    ],
  ),
  PantryCategory(
    id: 'carbohidratos',
    title: 'Carbohidratos complejos',
    emoji: '🌾',
    items: [
      PantryCatalogItem(name: 'Arroz', emoji: '🍚'),
      PantryCatalogItem(name: 'Pasta', emoji: '🍝'),
      PantryCatalogItem(name: 'Pan', emoji: '🍞'),
      PantryCatalogItem(name: 'Tortilla', emoji: '🫓'),
      PantryCatalogItem(name: 'Papa', emoji: '🥔'),
      PantryCatalogItem(name: 'Yuca', emoji: '🥔'),
      PantryCatalogItem(name: 'Plátano', emoji: '🍌'),
      PantryCatalogItem(name: 'Avena', emoji: '🌾'),
      PantryCatalogItem(name: 'Quinua', emoji: '🥣'),
      PantryCatalogItem(name: 'Maíz', emoji: '🌽'),
      PantryCatalogItem(name: 'Batata', emoji: '🍠'),
    ],
  ),
  PantryCategory(
    id: 'verduras',
    title: 'Verduras',
    emoji: '🥦',
    items: [
      PantryCatalogItem(name: 'Tomate', emoji: '🍅'),
      PantryCatalogItem(name: 'Cebolla', emoji: '🧅'),
      PantryCatalogItem(name: 'Ajo', emoji: '🧄'),
      PantryCatalogItem(name: 'Zanahoria', emoji: '🥕'),
      PantryCatalogItem(name: 'Brócoli', emoji: '🥦'),
      PantryCatalogItem(name: 'Espinaca', emoji: '🥬'),
      PantryCatalogItem(name: 'Lechuga', emoji: '🥗'),
      PantryCatalogItem(name: 'Pimentón', emoji: '🫑'),
      PantryCatalogItem(name: 'Pepino', emoji: '🥒'),
      PantryCatalogItem(name: 'Calabacín', emoji: '🥒'),
      PantryCatalogItem(name: 'Champiñones', emoji: '🍄'),
      PantryCatalogItem(name: 'Aguacate', emoji: '🥑'),
      PantryCatalogItem(name: 'Repollo', emoji: '🥬'),
      PantryCatalogItem(name: 'Apio', emoji: '🥬'),
      PantryCatalogItem(name: 'Cilantro', emoji: '🌿'),
    ],
  ),
  PantryCategory(
    id: 'frutas',
    title: 'Frutas',
    emoji: '🍓',
    items: [
      PantryCatalogItem(name: 'Banano', emoji: '🍌'),
      PantryCatalogItem(name: 'Manzana', emoji: '🍎'),
      PantryCatalogItem(name: 'Naranja', emoji: '🍊'),
      PantryCatalogItem(name: 'Limón', emoji: '🍋'),
      PantryCatalogItem(name: 'Fresa', emoji: '🍓'),
      PantryCatalogItem(name: 'Mango', emoji: '🥭'),
      PantryCatalogItem(name: 'Piña', emoji: '🍍'),
      PantryCatalogItem(name: 'Uvas', emoji: '🍇'),
      PantryCatalogItem(name: 'Pera', emoji: '🍐'),
      PantryCatalogItem(name: 'Arándanos', emoji: '🫐'),
      PantryCatalogItem(name: 'Papaya', emoji: '🍈'),
      PantryCatalogItem(name: 'Maracuyá', emoji: '🥭'),
    ],
  ),
  PantryCategory(
    id: 'lacteos',
    title: 'Lácteos y huevos',
    emoji: '🥛',
    items: [
      PantryCatalogItem(name: 'Leche', emoji: '🥛'),
      PantryCatalogItem(name: 'Queso', emoji: '🧀'),
      PantryCatalogItem(name: 'Yogur', emoji: '🥛'),
      PantryCatalogItem(name: 'Mantequilla', emoji: '🧈'),
      PantryCatalogItem(name: 'Crema de leche', emoji: '🍶'),
      PantryCatalogItem(name: 'Queso crema', emoji: '🧀'),
      PantryCatalogItem(name: 'Huevo', emoji: '🥚'),
    ],
  ),
  PantryCategory(
    id: 'grasas_salsas',
    title: 'Grasas, aceites y salsas',
    emoji: '🫒',
    items: [
      PantryCatalogItem(name: 'Aceite de oliva', emoji: '🫒'),
      PantryCatalogItem(name: 'Aceite vegetal', emoji: '🫙'),
      PantryCatalogItem(name: 'Salsa de soya', emoji: '🥢'),
      PantryCatalogItem(name: 'Vinagre', emoji: '🫙'),
      PantryCatalogItem(name: 'Mayonesa', emoji: '🫙'),
      PantryCatalogItem(name: 'Mostaza', emoji: '🟡'),
      PantryCatalogItem(name: 'Salsa de tomate', emoji: '🍅'),
    ],
  ),
  PantryCategory(
    id: 'basicos_especias',
    title: 'Básicos y especias',
    emoji: '🧂',
    items: [
      PantryCatalogItem(name: 'Sal', emoji: '🧂'),
      PantryCatalogItem(name: 'Pimienta', emoji: '🌶️'),
      PantryCatalogItem(name: 'Azúcar', emoji: '🍚'),
      PantryCatalogItem(name: 'Harina', emoji: '🌾'),
      PantryCatalogItem(name: 'Polvo de hornear', emoji: '🥄'),
      PantryCatalogItem(name: 'Canela', emoji: '🌿'),
      PantryCatalogItem(name: 'Comino', emoji: '🌿'),
      PantryCatalogItem(name: 'Orégano', emoji: '🌿'),
      PantryCatalogItem(name: 'Pimentón/Paprika', emoji: '🌶️'),
      PantryCatalogItem(name: 'Miel', emoji: '🍯'),
      PantryCatalogItem(name: 'Café', emoji: '☕'),
      PantryCatalogItem(name: 'Cacao', emoji: '🍫'),
    ],
  ),
];

/// Indexed lookup from normalized key -> [PantryCatalogItem].
final Map<String, PantryCatalogItem> pantryCatalogByNormalizedKey = {
  for (final category in pantryCategories)
    for (final item in category.items) item.normalizedKey: item,
};

/// Returns the emoji associated with a normalized pantry item, or `🛒` if custom.
String pantryEmojiFor(String normalizedItem) {
  final catalogItem = pantryCatalogByNormalizedKey[normalizedItem];
  if (catalogItem != null) return catalogItem.emoji;
  return defaultCustomPantryEmoji;
}

/// Returns the human-readable Spanish display name for a normalized pantry item.
String pantryLabelFor(String normalizedItem) {
  final catalogItem = pantryCatalogByNormalizedKey[normalizedItem];
  if (catalogItem != null) return catalogItem.name;
  return TextNormalizer.formatDisplayLabel(normalizedItem);
}

/// Returns `true` if [normalizedItem] is not part of the predefined catalog.
bool isCustomPantryItem(String normalizedItem) {
  return !pantryCatalogByNormalizedKey.containsKey(normalizedItem);
}
