import '../../../core/models/models.dart';

/// Domain exception raised when online recipe fetching fails.
class RecipeSearchException implements Exception {
  const RecipeSearchException(
    this.message, {
    this.isNetworkError = false,
  });

  final String message;
  final bool isNetworkError;

  @override
  String toString() => 'RecipeSearchException: $message';
}

/// Abstract contract for searching and retrieving recipes from remote APIs.
abstract interface class RecipeSearchRepository {
  Future<List<Recipe>> searchRecipes({
    String? query,
    String? category,
    Set<String>? dietTags,
    List<String>? pantryIngredients,
    int page = 1,
  });

  Future<Recipe?> getRecipeById(String id);

  Future<List<Recipe>> getRandomRecipes({int limit = 10});
}
