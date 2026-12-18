/// Utilities for accent-insensitive Spanish text normalization and pantry matching.
abstract final class TextNormalizer {
  static const Map<String, String> _diacriticMap = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
  };

  /// Lowercases, strips diacritics, and collapses whitespace.
  static String normalize(String input) {
    final lower = input.trim().toLowerCase();
    if (lower.isEmpty) return '';

    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_diacriticMap[char] ?? char);
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Capitalizes the first character cleanly for UI display while keeping accents.
  static String formatDisplayLabel(String input) {
    final cleaned = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return '';
    return cleaned[0].toUpperCase() + cleaned.substring(1).toLowerCase();
  }

  /// Checks whether a recipe ingredient name matches a pantry item
  /// (accent-insensitive, case-insensitive, word-boundary & Spanish plural aware).
  static bool ingredientMatchesPantryItem({
    required String ingredientName,
    required String pantryItem,
  }) {
    final normalizedIngredient = normalize(ingredientName);
    final normalizedPantry = normalize(pantryItem);
    if (normalizedIngredient.isEmpty || normalizedPantry.isEmpty) {
      return false;
    }

    final pantryTokens = normalizedPantry.split(' ');
    final ingredientTokens = normalizedIngredient.split(' ');

    // Multi-word pantry item (e.g. "aceite de oliva", "azucar glass"):
    // every meaningful token in the pantry item must match a token in the ingredient.
    if (pantryTokens.length > 1) {
      final meaningfulPantryTokens = pantryTokens
          .where((token) => token.length > 2)
          .toList();
      if (meaningfulPantryTokens.isEmpty) return false;
      return meaningfulPantryTokens.every(
        (pToken) => ingredientTokens.any(
          (iToken) => _tokensMatch(iToken, pToken),
        ),
      );
    }

    final singlePantryToken = pantryTokens.first;
    return ingredientTokens.any(
      (iToken) => _tokensMatch(iToken, singlePantryToken),
    );
  }

  static bool _tokensMatch(String a, String b) {
    if (a == b) return true;
    if (a.length >= 3 && b.length >= 3) {
      if (a == '${b}s' || b == '${a}s') return true;
      if (a == '${b}es' || b == '${a}es') return true;
    }
    return false;
  }
}
