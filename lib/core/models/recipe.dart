import 'ingredient.dart';
import 'nutrition_info.dart';
import 'source_platform.dart';

/// Unified recipe model used across Explore, Importer, Saved, and Recipe Detail.
class Recipe {
  const Recipe({
    required this.id,
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.sourceUrl,
    required this.sourcePlatform,
    required this.servings,
    required this.prepTimeMinutes,
    required this.cookTimeMinutes,
    required this.category,
    this.region,
    required this.ingredients,
    required this.instructions,
    required this.nutrition,
  });

  final String id;
  final String title;
  final String description;
  final String imageUrl;
  final String sourceUrl;
  final SourcePlatform sourcePlatform;
  final int servings;
  final int prepTimeMinutes;
  final int cookTimeMinutes;
  final String category;
  final String? region;
  final List<Ingredient> ingredients;
  final List<String> instructions;
  final NutritionInfo nutrition;

  int get totalTimeMinutes => prepTimeMinutes + cookTimeMinutes;

  Recipe copyWith({
    String? id,
    String? title,
    String? description,
    String? imageUrl,
    String? sourceUrl,
    SourcePlatform? sourcePlatform,
    int? servings,
    int? prepTimeMinutes,
    int? cookTimeMinutes,
    String? category,
    String? region,
    List<Ingredient>? ingredients,
    List<String>? instructions,
    NutritionInfo? nutrition,
  }) {
    return Recipe(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      imageUrl: imageUrl ?? this.imageUrl,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      sourcePlatform: sourcePlatform ?? this.sourcePlatform,
      servings: servings ?? this.servings,
      prepTimeMinutes: prepTimeMinutes ?? this.prepTimeMinutes,
      cookTimeMinutes: cookTimeMinutes ?? this.cookTimeMinutes,
      category: category ?? this.category,
      region: region ?? this.region,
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
    'sourceUrl': sourceUrl,
    'sourcePlatform': sourcePlatform.name,
    'servings': servings,
    'prepTimeMinutes': prepTimeMinutes,
    'cookTimeMinutes': cookTimeMinutes,
    'category': category,
    if (region != null && region!.isNotEmpty) 'region': region,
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
    final rawNutrition =
        json['nutrition'] as Map<String, dynamic>? ?? const <String, dynamic>{};

    return Recipe(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      imageUrl: json['imageUrl'] as String? ?? '',
      sourceUrl: json['sourceUrl'] as String? ?? '',
      sourcePlatform: platform,
      servings: (json['servings'] as num?)?.toInt() ?? 1,
      prepTimeMinutes: (json['prepTimeMinutes'] as num?)?.toInt() ?? 0,
      cookTimeMinutes: (json['cookTimeMinutes'] as num?)?.toInt() ?? 0,
      category: json['category'] as String? ?? 'Almuerzos',
      region: (json['region'] as String?)?.trim().isNotEmpty == true
          ? (json['region'] as String).trim()
          : null,
      ingredients: rawIngredients
          .whereType<Map<String, dynamic>>()
          .map(Ingredient.fromJson)
          .toList(),
      instructions: rawInstructions.map((e) => e.toString()).toList(),
      nutrition: NutritionInfo.fromJson(rawNutrition),
    );
  }
}
