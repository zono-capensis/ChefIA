import '../services/unit_converter_service.dart';
import '../utils/text_normalizer.dart';
import 'ingredient.dart';
import 'nutrition_info.dart';
import 'source_platform.dart';

/// Weight calculation metadata used to compute per-100g nutrition safely.
class RecipeWeightEstimate {
  const RecipeWeightEstimate({
    required this.grams,
    required this.isEstimated,
    required this.isLowConfidence,
  });

  final double grams;
  final bool isEstimated;
  final bool isLowConfidence;
}

/// Unified recipe model used across Explore, Importer, Saved, and Recipe Detail.
class Recipe {
  const Recipe({
    required this.id,
    required this.title,
    required this.description,
    required this.imageUrl,
    this.imageAuthor,
    this.imageAuthorUrl,
    required this.sourceUrl,
    required this.sourcePlatform,
    required this.servings,
    required this.prepTimeMinutes,
    required this.cookTimeMinutes,
    required this.category,
    this.region,
    this.totalWeightGrams,
    this.dietTags = const [],
    required this.ingredients,
    required this.instructions,
    required this.nutrition,
  });

  final String id;
  final String title;
  final String description;
  final String imageUrl;
  final String? imageAuthor;
  final String? imageAuthorUrl;
  final String sourceUrl;
  final SourcePlatform sourcePlatform;
  final int servings;
  final int prepTimeMinutes;
  final int cookTimeMinutes;
  final String category;
  final String? region;
  final double? totalWeightGrams;
  final List<String> dietTags;
  final List<Ingredient> ingredients;
  final List<String> instructions;
  final NutritionInfo nutrition;

  int get totalTimeMinutes => prepTimeMinutes + cookTimeMinutes;

  /// Returns the recipe's total weight in grams (either explicit `totalWeightGrams`
  /// or safely estimated from ingredients) avoiding zero-division.
  RecipeWeightEstimate resolveTotalWeight({
    UnitConverterService converter = const UnitConverterService(),
  }) {
    final explicit = totalWeightGrams;
    if (explicit != null && explicit >= 20) {
      return RecipeWeightEstimate(
        grams: explicit,
        isEstimated: false,
        isLowConfidence: false,
      );
    }

    var sumGrams = 0.0;
    var approximatedCount = 0;

    for (final ingredient in ingredients) {
      if (ingredient.metricAmount > 0) {
        sumGrams += ingredient.metricAmount;
        continue;
      }

      if (ingredient.amount > 0) {
        final converted = converter.convertVolumetricToMetric(
          ingredientName: ingredient.name,
          amount: ingredient.amount,
          unit: ingredient.unit,
        );
        if (converted != null && converted.amount > 0) {
          sumGrams += converted.amount;
          approximatedCount += 1;
          continue;
        }
        sumGrams += ingredient.amount * _approximateUnitGrams(ingredient.unit);
        approximatedCount += 1;
      }
    }

    if (sumGrams < 20) {
      final fallbackGrams = (servings > 0 ? servings : 1) * 250.0;
      return RecipeWeightEstimate(
        grams: fallbackGrams,
        isEstimated: true,
        isLowConfidence: true,
      );
    }

    return RecipeWeightEstimate(
      grams: sumGrams,
      isEstimated: true,
      isLowConfidence:
          ingredients.isEmpty || approximatedCount > (ingredients.length / 2),
    );
  }

  /// Calculates proportional nutritional values per 100 g using
  /// `(valor_total / totalWeightGrams) * 100` where `valor_total = perServing * servings`.
  NutritionInfo nutritionPer100g({
    UnitConverterService converter = const UnitConverterService(),
  }) {
    final weight = resolveTotalWeight(converter: converter);
    final safeGrams = weight.grams <= 0 ? 100.0 : weight.grams;
    final safeServings = servings > 0 ? servings : 1;
    final factor = (safeServings / safeGrams) * 100.0;

    double round1(double value) => (value * 10).round() / 10.0;

    return NutritionInfo(
      calories: (nutrition.calories * factor).round(),
      proteinG: round1(nutrition.proteinG * factor),
      carbsG: round1(nutrition.carbsG * factor),
      fatG: round1(nutrition.fatG * factor),
      fiberG: round1(nutrition.fiberG * factor),
      sugarG: round1(nutrition.sugarG * factor),
      sodiumMg: (nutrition.sodiumMg * factor).round(),
    );
  }

  static double _approximateUnitGrams(String rawUnit) {
    final unit = TextNormalizer.normalize(rawUnit);
    return switch (unit) {
      'diente' || 'dientes' => 5.0,
      'pizca' || 'pizcas' || 'al gusto' => 2.0,
      'rebanada' || 'rebanadas' => 25.0,
      'lata' || 'latas' => 400.0,
      'taza' || 'tazas' => 180.0,
      'cda' || 'cdas' || 'cucharada' || 'cucharadas' => 15.0,
      'cdta' || 'cdtas' || 'cucharadita' || 'cucharaditas' => 5.0,
      _ => 80.0,
    };
  }

  Recipe copyWith({
    String? id,
    String? title,
    String? description,
    String? imageUrl,
    String? imageAuthor,
    String? imageAuthorUrl,
    String? sourceUrl,
    SourcePlatform? sourcePlatform,
    int? servings,
    int? prepTimeMinutes,
    int? cookTimeMinutes,
    String? category,
    String? region,
    double? totalWeightGrams,
    List<String>? dietTags,
    List<Ingredient>? ingredients,
    List<String>? instructions,
    NutritionInfo? nutrition,
  }) {
    return Recipe(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      imageUrl: imageUrl ?? this.imageUrl,
      imageAuthor: imageAuthor ?? this.imageAuthor,
      imageAuthorUrl: imageAuthorUrl ?? this.imageAuthorUrl,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      sourcePlatform: sourcePlatform ?? this.sourcePlatform,
      servings: servings ?? this.servings,
      prepTimeMinutes: prepTimeMinutes ?? this.prepTimeMinutes,
      cookTimeMinutes: cookTimeMinutes ?? this.cookTimeMinutes,
      category: category ?? this.category,
      region: region ?? this.region,
      totalWeightGrams: totalWeightGrams ?? this.totalWeightGrams,
      dietTags: dietTags ?? this.dietTags,
      ingredients: ingredients ?? this.ingredients,
      instructions: instructions ?? this.instructions,
      nutrition: nutrition ?? this.nutrition,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'imageUrl': imageUrl,
    if (imageAuthor != null && imageAuthor!.isNotEmpty)
      'imageAuthor': imageAuthor,
    if (imageAuthorUrl != null && imageAuthorUrl!.isNotEmpty)
      'imageAuthorUrl': imageAuthorUrl,
    'sourceUrl': sourceUrl,
    'sourcePlatform': sourcePlatform.name,
    'servings': servings,
    'prepTimeMinutes': prepTimeMinutes,
    'cookTimeMinutes': cookTimeMinutes,
    'category': category,
    if (region != null && region!.isNotEmpty) 'region': region,
    if (totalWeightGrams != null && totalWeightGrams! > 0)
      'totalWeightGrams': totalWeightGrams,
    if (dietTags.isNotEmpty) 'dietTags': dietTags,
    'ingredients': ingredients.map((e) => e.toJson()).toList(),
    'instructions': instructions,
    'nutrition': nutrition.toJson(),
  };

  factory Recipe.fromJson(Map<String, dynamic> json) {
    final platformName = json['sourcePlatform'] as String? ?? 'manual';
    final platform = SourcePlatform.values.firstWhere(
      (value) => value.name == platformName,
      orElse: () => SourcePlatform.manual,
    );

    final rawIngredients = json['ingredients'] as List<dynamic>? ?? const [];
    final rawInstructions = json['instructions'] as List<dynamic>? ?? const [];
    final rawDietTags = json['dietTags'] as List<dynamic>? ?? const [];
    final rawNutrition =
        json['nutrition'] as Map<String, dynamic>? ?? const <String, dynamic>{};

    final rawWeight = (json['totalWeightGrams'] as num?)?.toDouble();

    return Recipe(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      imageUrl: json['imageUrl'] as String? ?? '',
      imageAuthor: (json['imageAuthor'] as String?)?.trim().isNotEmpty == true
          ? (json['imageAuthor'] as String).trim()
          : null,
      imageAuthorUrl:
          (json['imageAuthorUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['imageAuthorUrl'] as String).trim()
          : null,
      sourceUrl: json['sourceUrl'] as String? ?? '',
      sourcePlatform: platform,
      servings: (json['servings'] as num?)?.toInt() ?? 1,
      prepTimeMinutes: (json['prepTimeMinutes'] as num?)?.toInt() ?? 0,
      cookTimeMinutes: (json['cookTimeMinutes'] as num?)?.toInt() ?? 0,
      category: json['category'] as String? ?? 'Almuerzo',
      region: (json['region'] as String?)?.trim().isNotEmpty == true
          ? (json['region'] as String).trim()
          : null,
      totalWeightGrams: rawWeight != null && rawWeight > 0 ? rawWeight : null,
      dietTags: rawDietTags
          .map((e) => e.toString().trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList(),
      ingredients: rawIngredients
          .whereType<Map<String, dynamic>>()
          .map(Ingredient.fromJson)
          .toList(),
      instructions: rawInstructions.map((e) => e.toString()).toList(),
      nutrition: NutritionInfo.fromJson(rawNutrition),
    );
  }
}
