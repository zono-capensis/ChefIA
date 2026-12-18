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
  final List<Ingredient> ingredients;
  final List<String> instructions;
  final NutritionInfo nutrition;

  int get totalTimeMinutes => prepTimeMinutes + cookTimeMinutes;
}
