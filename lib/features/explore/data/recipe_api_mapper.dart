import '../../../core/models/models.dart';
import '../../../core/services/unit_converter_service.dart';
import '../../../core/utils/text_normalizer.dart';

/// Maps Spoonacular and TheMealDB API payloads into ChefIA's unified [Recipe] model.
class RecipeApiMapper {
  const RecipeApiMapper({
    this.converter = const UnitConverterService(),
  });

  final UnitConverterService converter;

  static const Map<String, String> spanishToEnglishTerms = {
    'pollo': 'chicken',
    'carne': 'beef',
    'carne de res': 'beef',
    'res': 'beef',
    'cerdo': 'pork',
    'pescado': 'fish',
    'salmon': 'salmon',
    'atun': 'tuna',
    'camarones': 'shrimp',
    'camaron': 'shrimp',
    'tofu': 'tofu',
    'lenteja': 'lentil',
    'lentejas': 'lentil',
    'garbanzo': 'chickpea',
    'garbanzos': 'chickpea',
    'frijol': 'bean',
    'frijoles': 'bean',
    'jamon': 'ham',
    'salchicha': 'sausage',
    'salchichas': 'sausage',
    'chorizo': 'chorizo',
    'tocino': 'bacon',
    'tocineta': 'bacon',
    'costilla': 'ribs',
    'costillas': 'ribs',
    'alitas': 'chicken',
    'pechuga': 'chicken',
    'huevo': 'egg',
    'huevos': 'egg',
    'arroz': 'rice',
    'pasta': 'pasta',
    'fideos': 'noodles',
    'espagueti': 'spaghetti',
    'lasana': 'lasagna',
    'pan': 'bread',
    'tortilla': 'tortilla',
    'papa': 'potato',
    'papas': 'potato',
    'patata': 'potato',
    'patatas': 'potato',
    'yuca': 'cassava',
    'platano': 'plantain',
    'avena': 'oats',
    'quinua': 'quinoa',
    'quinoa': 'quinoa',
    'maiz': 'corn',
    'batata': 'sweet potato',
    'tomate': 'tomato',
    'tomates': 'tomato',
    'cebolla': 'onion',
    'cebollas': 'onion',
    'ajo': 'garlic',
    'zanahoria': 'carrot',
    'zanahorias': 'carrot',
    'brocoli': 'broccoli',
    'coliflor': 'cauliflower',
    'espinaca': 'spinach',
    'espinacas': 'spinach',
    'lechuga': 'lettuce',
    'pimenton': 'bell pepper',
    'pepino': 'cucumber',
    'calabacin': 'zucchini',
    'calabaza': 'pumpkin',
    'berenjena': 'eggplant',
    'champinon': 'mushroom',
    'champinones': 'mushroom',
    'hongos': 'mushroom',
    'aguacate': 'avocado',
    'repollo': 'cabbage',
    'apio': 'celery',
    'cilantro': 'cilantro',
    'esparragos': 'asparagus',
    'banano': 'banana',
    'manzana': 'apple',
    'naranja': 'orange',
    'limon': 'lemon',
    'fresa': 'strawberry',
    'mango': 'mango',
    'pina': 'pineapple',
    'uvas': 'grapes',
    'pera': 'pear',
    'arandanos': 'blueberries',
    'papaya': 'papaya',
    'maracuya': 'passion fruit',
    'leche': 'milk',
    'queso': 'cheese',
    'yogur': 'yogurt',
    'mantequilla': 'butter',
    'crema de leche': 'heavy cream',
    'queso crema': 'cream cheese',
    'aceite de oliva': 'olive oil',
    'aceite vegetal': 'vegetable oil',
    'aceite': 'oil',
    'salsa de soya': 'soy sauce',
    'vinagre': 'vinegar',
    'mayonesa': 'mayonnaise',
    'mostaza': 'mustard',
    'salsa de tomate': 'tomato sauce',
    'sal': 'salt',
    'pimienta': 'pepper',
    'azucar': 'sugar',
    'harina': 'flour',
    'polvo de hornear': 'baking powder',
    'canela': 'cinnamon',
    'comino': 'cumin',
    'oregano': 'oregano',
    'pimenton paprika': 'paprika',
    'paprika': 'paprika',
    'miel': 'honey',
    'cafe': 'coffee',
    'cacao': 'cocoa',
    'chocolate': 'chocolate',
    'sopa': 'soup',
    'ensalada': 'salad',
    'tarta': 'cake',
    'pastel': 'cake',
    'galletas': 'cookies',
    'panqueques': 'pancake',
    'tacos': 'tacos',
    'curry': 'curry',
    'pizza': 'pizza',
    'hamburguesa': 'burger',
  };

  /// Generic placeholder instruction texts that should never be accepted as real recipes.
  static const Set<String> _genericPlaceholderInstructions = {
    'make and enjoy',
    'cook and enjoy',
    'prepare and enjoy',
    'mix and enjoy',
    'serve and enjoy',
    'bake and enjoy',
    'eat and enjoy',
    'enjoy',
    'enjoy your meal',
    'n a',
    'na',
    'none',
    'null',
    'todo',
    'tbd',
    'coming soon',
    'instructions coming soon',
    'see video',
    'watch video',
    'watch the video',
    'check video',
    'follow the video',
    'haz y disfruta',
    'prepara y disfruta',
    'cocina y disfruta',
    'sin instrucciones',
  };

  /// Returns `true` only when [instructions] represent real, usable cooking steps
  /// (at least 20 characters total and not a generic placeholder like "Make and enjoy").
  static bool hasValidInstructions(List<String> instructions) {
    if (instructions.isEmpty) return false;

    final cleaned = instructions
        .map((step) => step.trim())
        .where((step) => step.isNotEmpty)
        .toList();
    if (cleaned.isEmpty) return false;

    final joined = cleaned.join(' ').trim();
    if (joined.length < 20) return false;

    final normalized = TextNormalizer.normalize(joined);
    if (normalized.length < 20) return false;
    if (_genericPlaceholderInstructions.contains(normalized)) return false;

    // Also reject single short sentences that are just variations of "make and enjoy".
    if (cleaned.length == 1 &&
        (normalized.startsWith('make and enjoy') ||
            normalized.startsWith('cook and enjoy') ||
            normalized.startsWith('just make and enjoy') ||
            normalized.startsWith('watch the video') ||
            normalized.split(' ').length < 5)) {
      return false;
    }

    return true;
  }

  /// Translates common Spanish food terms to English for English-only APIs like TheMealDB.
  String? translateToEnglishTerm(String rawQuery) {
    final normalized = TextNormalizer.normalize(rawQuery);
    if (normalized.isEmpty) return null;

    final direct = spanishToEnglishTerms[normalized];
    if (direct != null) return direct;

    final words = normalized.split(' ');
    final translatedWords = <String>[];
    var changed = false;
    for (final word in words) {
      final mapped = spanishToEnglishTerms[word];
      if (mapped != null) {
        translatedWords.add(mapped);
        changed = true;
      } else {
        translatedWords.add(word);
      }
    }
    return changed ? translatedWords.join(' ') : null;
  }

  /// Maps a Spoonacular recipe JSON object into [Recipe], or returns `null`
  /// if it lacks real cooking instructions or ingredients.
  Recipe? fromSpoonacular(Map<String, dynamic> json) {
    final rawId = json['id']?.toString().trim() ?? '';
    final title = (json['title'] as String? ?? '').trim();
    if (rawId.isEmpty || title.isEmpty) return null;

    final rawIngredients =
        json['extendedIngredients'] as List<dynamic>? ?? const [];
    final ingredients = rawIngredients
        .whereType<Map<String, dynamic>>()
        .map(_parseSpoonacularIngredient)
        .where((item) => item.name.isNotEmpty)
        .toList();
    if (ingredients.isEmpty) return null;

    final instructions = _parseSpoonacularInstructions(json);
    if (!hasValidInstructions(instructions)) return null;

    final rawSummary = (json['summary'] as String? ?? '').trim();
    final description = _stripHtml(rawSummary).isNotEmpty
        ? _truncate(_stripHtml(rawSummary), 220)
        : 'Receta encontrada en línea con ingredientes y pasos detallados.';

    final servings = ((json['servings'] as num?)?.toInt() ?? 2).clamp(1, 24);
    final readyIn = (json['readyInMinutes'] as num?)?.toInt() ?? 30;
    final prepTime = (json['preparationMinutes'] as num?)?.toInt();
    final cookTime = (json['cookingMinutes'] as num?)?.toInt();

    final resolvedPrep = (prepTime != null && prepTime > 0)
        ? prepTime
        : (readyIn * 0.35).round().clamp(5, 60);
    final resolvedCook = (cookTime != null && cookTime > 0)
        ? cookTime
        : (readyIn - resolvedPrep).clamp(0, 180);

    final dishTypes = (json['dishTypes'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().toLowerCase())
        .toList();
    final category = _mapSpoonacularCategory(dishTypes);

    final nutrition = _parseSpoonacularNutrition(
      json['nutrition'] as Map<String, dynamic>?,
      ingredients.length,
    );

    return Recipe(
      id: 'sp_$rawId',
      title: title,
      description: description,
      imageUrl: (json['image'] as String? ?? '').trim(),
      sourceUrl:
          (json['sourceUrl'] as String? ??
                  json['spoonacularSourceUrl'] as String? ??
                  '')
              .trim(),
      sourcePlatform: SourcePlatform.api,
      servings: servings,
      prepTimeMinutes: resolvedPrep,
      cookTimeMinutes: resolvedCook,
      category: category,
      ingredients: ingredients,
      instructions: instructions,
      nutrition: nutrition,
    );
  }

  /// Maps a TheMealDB meal JSON object into [Recipe], or returns `null`
  /// if its instructions are missing, too short (< 20 chars), or generic placeholders.
  Recipe? fromTheMealDb(Map<String, dynamic> json) {
    final rawId = (json['idMeal']?.toString() ?? '').trim();
    final title = (json['strMeal'] as String? ?? '').trim();
    if (rawId.isEmpty || title.isEmpty) return null;

    final rawInstructions = (json['strInstructions'] as String? ?? '').trim();
    final instructions = splitInstructions(rawInstructions);
    if (!hasValidInstructions(instructions)) return null;

    final ingredients = <Ingredient>[];
    for (var i = 1; i <= 20; i++) {
      final rawName = (json['strIngredient$i'] as String? ?? '').trim();
      if (rawName.isEmpty) continue;
      final rawMeasure = (json['strMeasure$i'] as String? ?? '').trim();
      ingredients.add(
        parseMeasureString(
          ingredientName: rawName,
          rawMeasure: rawMeasure,
        ),
      );
    }
    if (ingredients.isEmpty) return null;

    final area = (json['strArea'] as String? ?? '').trim();
    final mealCategory = (json['strCategory'] as String? ?? '').trim();
    final category = _mapTheMealDbCategory(mealCategory);

    final descriptionParts = <String>[];
    if (area.isNotEmpty && area.toLowerCase() != 'unknown') {
      descriptionParts.add('Cocina $area');
    }
    if (mealCategory.isNotEmpty) {
      descriptionParts.add('Categoría $mealCategory');
    }
    final description = descriptionParts.isNotEmpty
        ? '${descriptionParts.join(' · ')} con ${ingredients.length} ingredientes y preparación paso a paso.'
        : 'Receta internacional con ${ingredients.length} ingredientes y preparación paso a paso.';

    final estimatedPrep = (10 + (ingredients.length * 1.2).round()).clamp(
      10,
      30,
    );
    final estimatedCook = (15 + (instructions.length * 3)).clamp(10, 50);

    final sourceUrl = (json['strSource'] as String? ?? '').trim();
    final youtubeUrl = (json['strYoutube'] as String? ?? '').trim();

    return Recipe(
      id: 'mealdb_$rawId',
      title: title,
      description: description,
      imageUrl: (json['strMealThumb'] as String? ?? '').trim(),
      sourceUrl: sourceUrl.isNotEmpty ? sourceUrl : youtubeUrl,
      sourcePlatform: SourcePlatform.api,
      servings: 4,
      prepTimeMinutes: estimatedPrep,
      cookTimeMinutes: estimatedCook,
      category: category,
      ingredients: ingredients,
      instructions: instructions,
      nutrition: _estimateNutrition(category, ingredients.length),
    );
  }

  /// Splits raw instruction text cleanly across line breaks (`\r\n`, `\n`),
  /// explicit step markers (`STEP 1`, `PASO 1`), and numbered enumerations (`1.`, `2)`).
  static List<String> splitInstructions(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];

    var normalized = trimmed
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        // Break before explicit STEP / PASO markers even when inline.
        .replaceAllMapped(
          RegExp(r'(?:^|\s+)(?:STEP|PASO)\s*\d+[:.\-\s]*', caseSensitive: false),
          (_) => '\n',
        )
        // Break before inline numbered steps like "1. Heat pan. 2. Add onion."
        .replaceAllMapped(
          RegExp(r'(?:^|(?<=[\s.!?]))\d{1,2}[.)]\s+(?=[A-Za-zÁÉÍÓÚáéíóúÑñ])'),
          (_) => '\n',
        );

    final rawLines = normalized
        .split('\n')
        .map((line) => line.trim())
        .map(
          (line) => line
              .replaceFirst(
                RegExp(
                  r'^(?:STEP|PASO)\s*\d+[:.\-\s]*',
                  caseSensitive: false,
                ),
                '',
              )
              .replaceFirst(RegExp(r'^\d{1,2}[.)]\s*'), '')
              .replaceFirst(RegExp(r'^[-•*]\s+'), '')
              .trim(),
        )
        .where((line) => line.length > 3)
        .toList();

    if (rawLines.isEmpty) return const [];
    if (rawLines.length >= 2) return rawLines;

    // Single long paragraph: split into readable steps by sentence boundaries.
    final single = rawLines.first;
    if (single.length > 140) {
      final sentences = single
          .split(RegExp(r'(?<=[.!?])\s+(?=[A-ZÁÉÍÓÚÑ])'))
          .map((s) => s.trim())
          .where((s) => s.length > 5)
          .toList();
      if (sentences.length >= 2) return sentences;
    }

    return rawLines;
  }

  /// Parses free-text measures (e.g. `"1 1/2 cups"`, `"200g"`, `"2 tbsp"`) into an [Ingredient]
  /// and uses [UnitConverterService] to fill missing household or metric equivalents.
  Ingredient parseMeasureString({
    required String ingredientName,
    required String rawMeasure,
  }) {
    final cleanedName = _capitalizeFirst(ingredientName.trim());
    final cleanedMeasure = _replaceUnicodeFractions(rawMeasure.trim());

    if (cleanedMeasure.isEmpty) {
      return Ingredient(
        name: cleanedName,
        amount: 1,
        unit: 'al gusto',
        metricAmount: 5,
        metricUnit: 'g',
      );
    }

    final lower = cleanedMeasure.toLowerCase();
    if (lower.contains('to taste') ||
        lower.contains('al gusto') ||
        lower.contains('as needed')) {
      return Ingredient(
        name: cleanedName,
        amount: 1,
        unit: 'pizca',
        metricAmount: 2,
        metricUnit: 'g',
        optional: false,
      );
    }
    if (lower.contains('pinch') || lower.contains('dash')) {
      return Ingredient(
        name: cleanedName,
        amount: 1,
        unit: 'pizca',
        metricAmount: 1,
        metricUnit: 'g',
      );
    }

    final parsed = _extractNumericAndUnit(cleanedMeasure);
    final numeric = parsed.$1;
    final rawUnit = parsed.$2;

    if (numeric == null || numeric <= 0) {
      return Ingredient(
        name: cleanedName,
        amount: 1,
        unit: cleanedMeasure,
        metricAmount: 15,
        metricUnit: 'g',
      );
    }

    final normalizedUnit = TextNormalizer.normalize(rawUnit);

    if (normalizedUnit == 'g' ||
        normalizedUnit == 'gr' ||
        normalizedUnit == 'gram' ||
        normalizedUnit == 'grams' ||
        normalizedUnit == 'gramo' ||
        normalizedUnit == 'gramos') {
      final household = converter.convertMetricToVolumetric(
        ingredientName: cleanedName,
        metricAmount: numeric,
        metricUnit: 'g',
      );
      return Ingredient(
        name: cleanedName,
        amount: household?.amount ?? 0,
        unit: household?.unit ?? 'g',
        metricAmount: numeric,
        metricUnit: 'g',
      );
    }

    if (normalizedUnit == 'kg' ||
        normalizedUnit == 'kilogram' ||
        normalizedUnit == 'kilograms') {
      final grams = numeric * 1000;
      final household = converter.convertMetricToVolumetric(
        ingredientName: cleanedName,
        metricAmount: grams,
        metricUnit: 'g',
      );
      return Ingredient(
        name: cleanedName,
        amount: household?.amount ?? 0,
        unit: household?.unit ?? 'g',
        metricAmount: grams,
        metricUnit: 'g',
      );
    }

    if (normalizedUnit == 'ml' ||
        normalizedUnit == 'milliliter' ||
        normalizedUnit == 'milliliters') {
      final household = converter.convertMetricToVolumetric(
        ingredientName: cleanedName,
        metricAmount: numeric,
        metricUnit: 'ml',
      );
      return Ingredient(
        name: cleanedName,
        amount: household?.amount ?? 0,
        unit: household?.unit ?? 'ml',
        metricAmount: numeric,
        metricUnit: 'ml',
      );
    }

    if (normalizedUnit == 'l' ||
        normalizedUnit == 'liter' ||
        normalizedUnit == 'liters' ||
        normalizedUnit == 'litre' ||
        normalizedUnit == 'litres' ||
        normalizedUnit == 'litro' ||
        normalizedUnit == 'litros') {
      final ml = numeric * 1000;
      final household = converter.convertMetricToVolumetric(
        ingredientName: cleanedName,
        metricAmount: ml,
        metricUnit: 'ml',
      );
      return Ingredient(
        name: cleanedName,
        amount: household?.amount ?? 0,
        unit: household?.unit ?? 'ml',
        metricAmount: ml,
        metricUnit: 'ml',
      );
    }

    if (normalizedUnit == 'oz' ||
        normalizedUnit == 'ounce' ||
        normalizedUnit == 'ounces') {
      final grams = numeric * 28.35;
      final household = converter.convertMetricToVolumetric(
        ingredientName: cleanedName,
        metricAmount: grams,
        metricUnit: 'g',
      );
      return Ingredient(
        name: cleanedName,
        amount: household?.amount ?? 0,
        unit: household?.unit ?? 'g',
        metricAmount: grams,
        metricUnit: 'g',
      );
    }

    if (normalizedUnit == 'lb' ||
        normalizedUnit == 'lbs' ||
        normalizedUnit == 'pound' ||
        normalizedUnit == 'pounds') {
      final grams = numeric * 453.6;
      final household = converter.convertMetricToVolumetric(
        ingredientName: cleanedName,
        metricAmount: grams,
        metricUnit: 'g',
      );
      return Ingredient(
        name: cleanedName,
        amount: household?.amount ?? 0,
        unit: household?.unit ?? 'g',
        metricAmount: grams,
        metricUnit: 'g',
      );
    }

    final spanishVolumetric = _mapVolumetricUnitToSpanish(normalizedUnit);
    if (spanishVolumetric != null) {
      final metric = converter.convertVolumetricToMetric(
        ingredientName: cleanedName,
        amount: numeric,
        unit: spanishVolumetric,
      );
      return Ingredient(
        name: cleanedName,
        amount: numeric,
        unit: spanishVolumetric,
        metricAmount: metric?.amount ?? 0,
        metricUnit: metric?.unit ?? 'ml',
      );
    }

    final estimatedUnitWeight = _estimateUnitWeightGrams(
      cleanedName,
      normalizedUnit,
    );
    final spanishCountUnit = _mapCountUnitToSpanish(normalizedUnit);

    return Ingredient(
      name: cleanedName,
      amount: numeric,
      unit: spanishCountUnit,
      metricAmount: numeric * estimatedUnitWeight,
      metricUnit: 'g',
    );
  }

  Ingredient _parseSpoonacularIngredient(Map<String, dynamic> json) {
    final rawName =
        (json['nameClean'] as String? ?? json['name'] as String? ?? '').trim();
    final name = _capitalizeFirst(rawName);
    final measures = json['measures'] as Map<String, dynamic>?;
    final us = measures?['us'] as Map<String, dynamic>?;
    final metric = measures?['metric'] as Map<String, dynamic>?;

    final usAmount =
        (us?['amount'] as num?)?.toDouble() ??
        (json['amount'] as num?)?.toDouble() ??
        1.0;
    final usRawUnit =
        (us?['unitShort'] as String? ?? json['unit'] as String? ?? '').trim();

    final metricAmount = (metric?['amount'] as num?)?.toDouble() ?? 0.0;
    final metricRawUnit = (metric?['unitShort'] as String? ?? '').trim();

    final spanishUnit =
        _mapVolumetricUnitToSpanish(TextNormalizer.normalize(usRawUnit)) ??
        _mapCountUnitToSpanish(TextNormalizer.normalize(usRawUnit));

    final normalizedMetricUnit = TextNormalizer.normalize(metricRawUnit);
    String resolvedMetricUnit = 'g';
    double resolvedMetricAmount = metricAmount;

    if (normalizedMetricUnit == 'ml' ||
        normalizedMetricUnit == 'milliliters' ||
        normalizedMetricUnit == 'milliliter') {
      resolvedMetricUnit = 'ml';
    } else if (normalizedMetricUnit == 'l' ||
        normalizedMetricUnit == 'liters') {
      resolvedMetricUnit = 'ml';
      resolvedMetricAmount = metricAmount * 1000;
    } else if (normalizedMetricUnit == 'kg') {
      resolvedMetricUnit = 'g';
      resolvedMetricAmount = metricAmount * 1000;
    } else if (normalizedMetricUnit == 'g' ||
        normalizedMetricUnit == 'grams') {
      resolvedMetricUnit = 'g';
    } else {
      final converted = converter.convertVolumetricToMetric(
        ingredientName: name,
        amount: usAmount,
        unit: spanishUnit,
      );
      if (converted != null) {
        resolvedMetricAmount = converted.amount;
        resolvedMetricUnit = converted.unit;
      } else if (resolvedMetricAmount <= 0) {
        resolvedMetricAmount = usAmount * 30;
        resolvedMetricUnit = 'g';
      }
    }

    return Ingredient(
      name: name,
      amount: usAmount,
      unit: spanishUnit,
      metricAmount: resolvedMetricAmount,
      metricUnit: resolvedMetricUnit,
    );
  }

  List<String> _parseSpoonacularInstructions(Map<String, dynamic> json) {
    final analyzed =
        json['analyzedInstructions'] as List<dynamic>? ?? const [];
    final steps = <String>[];
    for (final group in analyzed.whereType<Map<String, dynamic>>()) {
      final groupSteps = group['steps'] as List<dynamic>? ?? const [];
      for (final step in groupSteps.whereType<Map<String, dynamic>>()) {
        final text = (step['step'] as String? ?? '').trim();
        if (text.isNotEmpty) {
          steps.add(text);
        }
      }
    }
    if (steps.isNotEmpty) return steps;

    final plain = (json['instructions'] as String? ?? '').trim();
    return splitInstructions(_stripHtml(plain));
  }

  NutritionInfo _parseSpoonacularNutrition(
    Map<String, dynamic>? nutritionJson,
    int ingredientCount,
  ) {
    final nutrients =
        nutritionJson?['nutrients'] as List<dynamic>? ?? const [];
    if (nutrients.isEmpty) {
      return _estimateNutrition('Almuerzos', ingredientCount);
    }

    double findNutrient(String target) {
      for (final item in nutrients.whereType<Map<String, dynamic>>()) {
        final name = (item['name'] as String? ?? '').toLowerCase();
        if (name == target.toLowerCase()) {
          return (item['amount'] as num?)?.toDouble() ?? 0;
        }
      }
      return 0;
    }

    final calories = findNutrient('Calories').round();
    if (calories <= 0) {
      return _estimateNutrition('Almuerzos', ingredientCount);
    }

    return NutritionInfo(
      calories: calories,
      proteinG: findNutrient('Protein'),
      carbsG: findNutrient('Carbohydrates'),
      fatG: findNutrient('Fat'),
      fiberG: findNutrient('Fiber'),
      sugarG: findNutrient('Sugar'),
      sodiumMg: findNutrient('Sodium').round(),
    );
  }

  static (double?, String) _extractNumericAndUnit(String input) {
    final trimmed = input.trim();

    final mixedMatch = RegExp(
      r'^(\d+)\s+(\d+)\s*/\s*(\d+)\s*(.*)$',
    ).firstMatch(trimmed);
    if (mixedMatch != null) {
      final whole = double.tryParse(mixedMatch.group(1)!) ?? 0;
      final num = double.tryParse(mixedMatch.group(2)!) ?? 0;
      final den = double.tryParse(mixedMatch.group(3)!) ?? 1;
      final unit = (mixedMatch.group(4) ?? '').trim();
      return (den == 0 ? whole : whole + (num / den), unit);
    }

    final fracMatch = RegExp(
      r'^(\d+)\s*/\s*(\d+)\s*(.*)$',
    ).firstMatch(trimmed);
    if (fracMatch != null) {
      final num = double.tryParse(fracMatch.group(1)!) ?? 0;
      final den = double.tryParse(fracMatch.group(2)!) ?? 1;
      final unit = (fracMatch.group(3) ?? '').trim();
      return (den == 0 ? 0 : num / den, unit);
    }

    final numMatch = RegExp(
      r'^(\d+(?:[.,]\d+)?)(?:\s*-\s*\d+(?:[.,]\d+)?)?\s*(.*)$',
    ).firstMatch(trimmed);
    if (numMatch != null) {
      final rawNum = numMatch.group(1)!.replaceAll(',', '.');
      final value = double.tryParse(rawNum);
      final unit = (numMatch.group(2) ?? '').trim();
      return (value, unit);
    }

    return (null, trimmed);
  }

  static String? _mapVolumetricUnitToSpanish(String normalizedUnit) {
    return switch (normalizedUnit) {
      'cup' || 'cups' || 'taza' || 'tazas' => 'taza',
      'tbsp' ||
      'tbs' ||
      'tblsp' ||
      'tablespoon' ||
      'tablespoons' ||
      'cda' ||
      'cdas' ||
      'cucharada' ||
      'cucharadas' => 'cda',
      'tsp' ||
      'teaspoon' ||
      'teaspoons' ||
      'cdta' ||
      'cdtas' ||
      'cucharadita' ||
      'cucharaditas' => 'cdta',
      _ => null,
    };
  }

  static String _mapCountUnitToSpanish(String normalizedUnit) {
    if (normalizedUnit.isEmpty ||
        normalizedUnit == 'large' ||
        normalizedUnit == 'medium' ||
        normalizedUnit == 'small' ||
        normalizedUnit == 'whole' ||
        normalizedUnit == 'piece' ||
        normalizedUnit == 'pieces' ||
        normalizedUnit == 'unidad' ||
        normalizedUnit == 'unidades') {
      return 'unidad';
    }
    if (normalizedUnit == 'clove' || normalizedUnit == 'cloves') {
      return 'diente';
    }
    if (normalizedUnit == 'slice' || normalizedUnit == 'slices') {
      return 'rebanada';
    }
    if (normalizedUnit == 'can' || normalizedUnit == 'cans') {
      return 'lata';
    }
    return normalizedUnit;
  }

  static double _estimateUnitWeightGrams(
    String ingredientName,
    String normalizedUnit,
  ) {
    final normalizedName = TextNormalizer.normalize(ingredientName);
    if (normalizedUnit == 'clove' ||
        normalizedUnit == 'cloves' ||
        normalizedName.contains('garlic') ||
        normalizedName.contains('ajo')) {
      return 5;
    }
    if (normalizedName.contains('egg') || normalizedName.contains('huevo')) {
      return 55;
    }
    if (normalizedUnit == 'can' || normalizedUnit == 'cans') {
      return 400;
    }
    if (normalizedUnit == 'slice' || normalizedUnit == 'slices') {
      return 25;
    }
    return 80;
  }

  static String _mapTheMealDbCategory(String rawCategory) {
    final lower = rawCategory.trim().toLowerCase();
    return switch (lower) {
      'breakfast' => 'Desayunos',
      'dessert' => 'Postres',
      'vegetarian' || 'vegan' || 'side' => 'Saludable',
      'pasta' || 'seafood' => 'Cenas',
      _ => 'Almuerzos',
    };
  }

  static String _mapSpoonacularCategory(List<String> dishTypes) {
    if (dishTypes.any((t) => t.contains('breakfast') || t.contains('morning'))) {
      return 'Desayunos';
    }
    if (dishTypes.any((t) => t.contains('dessert'))) {
      return 'Postres';
    }
    if (dishTypes.any((t) => t.contains('salad') || t.contains('healthy'))) {
      return 'Saludable';
    }
    if (dishTypes.any((t) => t.contains('dinner'))) {
      return 'Cenas';
    }
    return 'Almuerzos';
  }

  static NutritionInfo _estimateNutrition(String category, int ingredientCount) {
    final baseCalories = switch (category) {
      'Desayunos' => 350,
      'Postres' => 390,
      'Saludable' => 360,
      'Cenas' => 470,
      _ => 510,
    };
    final adjusted = (baseCalories + (ingredientCount * 8)).clamp(240, 760);
    return NutritionInfo(
      calories: adjusted,
      proteinG: category == 'Postres' ? 7.5 : 24.0,
      carbsG: category == 'Postres' ? 48.0 : 42.0,
      fatG: category == 'Saludable' ? 14.0 : 19.5,
      fiberG: category == 'Saludable' ? 8.5 : 4.5,
      sugarG: category == 'Postres' ? 26.0 : 6.0,
      sodiumMg: category == 'Postres' ? 210 : 520,
    );
  }

  static String _replaceUnicodeFractions(String input) {
    return input
        .replaceAll('¼', '1/4')
        .replaceAll('½', '1/2')
        .replaceAll('¾', '3/4')
        .replaceAll('⅓', '1/3')
        .replaceAll('⅔', '2/3')
        .replaceAll('⅛', '1/8');
  }

  static String _stripHtml(String html) {
    return html
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _truncate(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength - 1).trimRight()}…';
  }

  static String _capitalizeFirst(String text) {
    if (text.isEmpty) return '';
    return text[0].toUpperCase() + text.substring(1);
  }
}
