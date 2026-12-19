import 'package:dio/dio.dart';

import '../../../core/constants/api_config.dart';
import '../../../core/models/models.dart';

/// User-facing Spanish exception raised during recipe extraction from the backend.
class RecipeImportException implements Exception {
  const RecipeImportException(
    this.message, {
    this.statusCode,
    this.isConnectionError = false,
    this.isAuthError = false,
  });

  final String message;
  final int? statusCode;
  final bool isConnectionError;
  final bool isAuthError;

  @override
  String toString() => 'RecipeImportException($statusCode): $message';
}

/// Result returned by `POST /adapt` indicating whether a recipe can be culinarily adapted.
class RecipeAdaptationResult {
  const RecipeAdaptationResult({
    required this.feasible,
    required this.message,
    this.adaptationNote,
    this.adaptedRecipe,
  });

  final bool feasible;
  final String message;
  final String? adaptationNote;
  final Recipe? adaptedRecipe;

  factory RecipeAdaptationResult.fromJson(Map<String, dynamic> json) {
    final rawAdapted = json['adaptedRecipe'];
    return RecipeAdaptationResult(
      feasible: json['feasible'] as bool? ?? false,
      message: (json['message'] as String? ?? '').trim(),
      adaptationNote: (json['adaptationNote'] as String?)?.trim(),
      adaptedRecipe: rawAdapted is Map<String, dynamic>
          ? Recipe.fromJson(rawAdapted)
          : null,
    );
  }
}

/// Client for ChefIA's FastAPI RecipeMe backend (`POST /extract`, `/translate`, `/generate`, `/adapt`).
class RecipeImportService {
  RecipeImportService({
    Dio? dio,
    String? Function()? geminiApiKeyProvider,
  }) : _readGeminiApiKey = geminiApiKeyProvider,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: ApiConfig.connectTimeout,
               sendTimeout: ApiConfig.sendTimeout,
               receiveTimeout: ApiConfig.extractReceiveTimeout,
               headers: const {
                 'Content-Type': 'application/json',
                 'Accept': 'application/json',
               },
             ),
           );

  static const String geminiApiKeyHeader = 'X-Gemini-Api-Key';
  static const String missingApiKeyMessage =
      'Configura tu propia API key de Gemini en Ajustes para usar esta función.';

  final Dio _dio;
  final String? Function()? _readGeminiApiKey;

  Map<String, dynamic>? _buildAuthHeaders({String? overrideApiKey}) {
    final resolved = (overrideApiKey ?? _readGeminiApiKey?.call() ?? '').trim();
    if (resolved.isEmpty) return null;
    return {geminiApiKeyHeader: resolved};
  }

  /// Sends a video URL to `POST {baseUrl}/extract` and maps the JSON payload into [Recipe].
  Future<Recipe> extractRecipe({
    required String baseUrl,
    required String url,
  }) async {
    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    final endpoint = '$normalizedBaseUrl/extract';

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        endpoint,
        data: {'url': url.trim()},
        options: Options(headers: _buildAuthHeaders()),
      );

      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const RecipeImportException(
          'El servidor respondió sin datos de receta. Inténtalo nuevamente.',
        );
      }

      final recipe = Recipe.fromJson(data);
      if (recipe.id.isEmpty || recipe.title.isEmpty) {
        throw const RecipeImportException(
          'La respuesta del servidor no contiene una receta válida.',
        );
      }
      return recipe;
    } on RecipeImportException {
      rethrow;
    } on DioException catch (error) {
      throw _mapDioError(error, normalizedBaseUrl);
    } catch (_) {
      throw const RecipeImportException(
        'Ocurrió un error inesperado al importar la receta. Inténtalo nuevamente.',
      );
    }
  }

  /// Sends a [Recipe] JSON to `POST {baseUrl}/translate` and returns the Spanish translation
  /// while keeping numbers, units, and nutrition macros intact.
  Future<Recipe> translateRecipe({
    required String baseUrl,
    required Recipe recipe,
  }) async {
    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    final endpoint = '$normalizedBaseUrl/translate';

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        endpoint,
        data: recipe.toJson(),
        options: Options(headers: _buildAuthHeaders()),
      );

      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const RecipeImportException(
          'El servidor respondió sin datos traducidos. Inténtalo nuevamente.',
        );
      }

      final translated = Recipe.fromJson(data);
      if (translated.title.isEmpty) {
        throw const RecipeImportException(
          'No pudimos leer la traducción recibida del servidor.',
        );
      }
      return translated;
    } on RecipeImportException {
      rethrow;
    } on DioException catch (error) {
      throw _mapDioError(error, normalizedBaseUrl);
    } catch (_) {
      throw const RecipeImportException(
        'Ocurrió un error inesperado al traducir la receta. Inténtalo nuevamente.',
      );
    }
  }

  /// Generates a complete Spanish [Recipe] via `POST {baseUrl}/generate` (Gemini fallback)
  /// when external recipe APIs return no results for a query like "ajiaco" or "salchicha".
  Future<Recipe> generateRecipe({
    required String baseUrl,
    required String query,
    List<String> pantryIngredients = const [],
  }) async {
    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    final endpoint = '$normalizedBaseUrl/generate';

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        endpoint,
        data: {
          'query': query.trim(),
          'pantryIngredients': pantryIngredients,
        },
        options: Options(
          sendTimeout: ApiConfig.sendTimeout,
          receiveTimeout: ApiConfig.aiReceiveTimeout,
          headers: _buildAuthHeaders(),
        ),
      );

      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const RecipeImportException(
          'El servidor respondió sin datos de receta. Inténtalo nuevamente.',
        );
      }

      final generated = Recipe.fromJson(data);
      if (generated.id.isEmpty || generated.title.isEmpty) {
        throw const RecipeImportException(
          'No pudimos leer la receta generada por ChefIA.',
        );
      }
      return generated;
    } on RecipeImportException {
      rethrow;
    } on DioException catch (error) {
      throw _mapDioError(error, normalizedBaseUrl);
    } catch (_) {
      throw const RecipeImportException(
        'Ocurrió un error inesperado al generar la receta. Inténtalo nuevamente.',
      );
    }
  }

  /// Evaluates culinary feasibility and adapts [recipe] to [targetDiet] via `POST {baseUrl}/adapt`.
  Future<RecipeAdaptationResult> adaptRecipe({
    required String baseUrl,
    required Recipe recipe,
    required DietTag targetDiet,
  }) async {
    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    final endpoint = '$normalizedBaseUrl/adapt';

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        endpoint,
        data: {
          'recipe': recipe.toJson(),
          'targetDiet': targetDiet.key,
        },
        options: Options(
          sendTimeout: ApiConfig.sendTimeout,
          receiveTimeout: ApiConfig.aiReceiveTimeout,
          headers: _buildAuthHeaders(),
        ),
      );

      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const RecipeImportException(
          'El servidor respondió sin datos de adaptación. Inténtalo nuevamente.',
        );
      }

      return RecipeAdaptationResult.fromJson(data);
    } on RecipeImportException {
      rethrow;
    } on DioException catch (error) {
      throw _mapDioError(error, normalizedBaseUrl);
    } catch (_) {
      throw const RecipeImportException(
        'Ocurrió un error inesperado al adaptar la receta. Inténtalo nuevamente.',
      );
    }
  }

  /// Validates a user-provided Gemini API key via `POST {baseUrl}/validate-key`.
  Future<({bool valid, String message})> validateGeminiKey({
    required String baseUrl,
    required String apiKey,
  }) async {
    final cleanedKey = apiKey.trim();
    if (cleanedKey.isEmpty) {
      return (
        valid: false,
        message: 'Escribe una API key de Gemini antes de probarla.',
      );
    }

    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$normalizedBaseUrl/validate-key',
        options: Options(
          sendTimeout: ApiConfig.healthTimeout,
          receiveTimeout: ApiConfig.healthTimeout,
          headers: _buildAuthHeaders(overrideApiKey: cleanedKey),
        ),
      );
      final isValid = response.statusCode == 200 &&
          (response.data?['valid'] as bool? ?? true);
      final message = (response.data?['message'] as String?)?.trim();
      return (
        valid: isValid,
        message: (message != null && message.isNotEmpty)
            ? message
            : 'API key de Gemini verificada correctamente.',
      );
    } on DioException catch (error) {
      final mapped = _mapDioError(error, normalizedBaseUrl);
      return (valid: false, message: mapped.message);
    } catch (_) {
      return (
        valid: false,
        message: 'No se pudo validar la API key en este momento.',
      );
    }
  }

  /// Checks `GET {baseUrl}/health` to verify backend reachability from Settings.
  Future<bool> checkHealth(String baseUrl) async {
    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$normalizedBaseUrl/health',
        options: Options(
          sendTimeout: ApiConfig.healthTimeout,
          receiveTimeout: ApiConfig.healthTimeout,
        ),
      );
      return response.statusCode == 200 &&
          response.data?['status']?.toString().toLowerCase() == 'ok';
    } catch (_) {
      return false;
    }
  }

  static RecipeImportException _mapDioError(
    DioException error,
    String normalizedBaseUrl,
  ) {
    final isConnectionFailure =
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout;

    if (isConnectionFailure) {
      return RecipeImportException(
        'No se pudo conectar al servidor ($normalizedBaseUrl). '
        'Si el servidor estaba en reposo puede tardar unos segundos en despertar; inténtalo de nuevo o revisa la URL en Ajustes.',
        isConnectionError: true,
      );
    }

    final statusCode = error.response?.statusCode;
    final backendDetail = _extractBackendDetail(error.response?.data);

    if (statusCode == 401 || statusCode == 403) {
      return RecipeImportException(
        backendDetail ??
            'Tu API key de Gemini no es válida o no está configurada ($statusCode). Revísala en Ajustes.',
        statusCode: statusCode,
        isAuthError: true,
      );
    }

    if (statusCode == 400) {
      return RecipeImportException(
        backendDetail ??
            'URL no soportada. Ingresa un enlace válido de YouTube, Instagram, TikTok o Facebook.',
        statusCode: 400,
      );
    }

    if (statusCode == 422) {
      return RecipeImportException(
        backendDetail ??
            'El video no contiene una receta de cocina clara o no es accesible públicamente.',
        statusCode: 422,
      );
    }

    return RecipeImportException(
      backendDetail ??
          'El servidor de extracción devolvió un error (${statusCode ?? 'desconocido'}). Inténtalo más tarde.',
      statusCode: statusCode,
    );
  }

  static String? _extractBackendDetail(dynamic responseData) {
    if (responseData is Map<String, dynamic>) {
      final detail = responseData['detail'];
      if (detail is String && detail.trim().isNotEmpty) {
        return detail.trim();
      }
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map<String, dynamic> && first['msg'] is String) {
          return (first['msg'] as String).trim();
        }
      }
    }
    return null;
  }
}
