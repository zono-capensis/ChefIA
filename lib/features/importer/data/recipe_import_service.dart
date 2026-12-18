import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/constants/api_config.dart';
import '../../../core/models/models.dart';

/// User-facing Spanish exception raised during recipe extraction from the backend.
class RecipeImportException implements Exception {
  const RecipeImportException(
    this.message, {
    this.statusCode,
    this.isConnectionError = false,
  });

  final String message;
  final int? statusCode;
  final bool isConnectionError;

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

/// Real-time progress event emitted by `POST /import-stream` (NDJSON).
class ImportProgressEvent {
  const ImportProgressEvent({
    required this.stage,
    required this.progress,
    required this.etaSeconds,
    required this.message,
    this.recipe,
    this.statusCode,
  });

  final String stage;
  final double progress;
  final int etaSeconds;
  final String message;
  final Recipe? recipe;
  final int? statusCode;

  bool get isDone => stage == 'done' && recipe != null;
  bool get isError => stage == 'error';

  factory ImportProgressEvent.fromJson(Map<String, dynamic> json) {
    final rawProgress = json['progress'];
    final parsedProgress = rawProgress is num
        ? rawProgress.toDouble().clamp(0.0, 1.0)
        : 0.0;
    final rawEta = json['eta_seconds'];
    final parsedEta = rawEta is num ? rawEta.round().clamp(0, 600) : 0;
    final rawRecipe = json['recipe'];

    return ImportProgressEvent(
      stage: (json['stage'] as String? ?? '').trim(),
      progress: parsedProgress,
      etaSeconds: parsedEta,
      message: (json['message'] as String? ?? '').trim(),
      recipe: rawRecipe is Map<String, dynamic>
          ? Recipe.fromJson(rawRecipe)
          : null,
      statusCode: (json['status_code'] as num?)?.toInt(),
    );
  }
}

/// Client for ChefIA's FastAPI RecipeMe backend (`POST /import-stream`, `/extract`, `/import`, `/translate`, `/generate`, `/adapt`).
class RecipeImportService {
  RecipeImportService({Dio? dio})
    : _dio =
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

  final Dio _dio;

  /// Streams real-time stage/progress/ETA events from `POST {baseUrl}/import-stream` (NDJSON).
  /// Falls back cleanly to `extractRecipe` if an older server returns HTTP 404/405.
  Stream<ImportProgressEvent> importRecipeStream({
    required String baseUrl,
    required String url,
  }) async* {
    final normalizedBaseUrl = ApiConfig.normalizeBaseUrl(baseUrl);
    final endpoint = '$normalizedBaseUrl/import-stream';

    try {
      final response = await _dio.post<ResponseBody>(
        endpoint,
        data: {'url': url.trim()},
        options: Options(
          responseType: ResponseType.stream,
          sendTimeout: ApiConfig.sendTimeout,
          receiveTimeout: ApiConfig.streamImportReceiveTimeout,
          headers: const {
            'Accept': 'application/x-ndjson, application/json',
          },
        ),
      );

      final body = response.data;
      if (body == null) {
        throw const RecipeImportException(
          'El servidor respondió sin flujo de datos. Inténtalo nuevamente.',
        );
      }

      var receivedDone = false;
      final lines = body.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final rawLine in lines) {
        var cleaned = rawLine.trim();
        if (cleaned.isEmpty) continue;
        if (cleaned.startsWith('data:')) {
          cleaned = cleaned.substring(5).trim();
          if (cleaned.isEmpty || cleaned == '[DONE]') continue;
        }

        final decoded = jsonDecode(cleaned);
        if (decoded is! Map<String, dynamic>) continue;

        final event = ImportProgressEvent.fromJson(decoded);
        if (event.isError) {
          throw RecipeImportException(
            event.message.isNotEmpty
                ? event.message
                : 'No pudimos importar la receta de este enlace. Prueba pegando la descripción manualmente.',
            statusCode: event.statusCode,
          );
        }

        if (event.isDone) {
          final recipe = event.recipe!;
          if (recipe.id.isEmpty || recipe.title.isEmpty) {
            throw const RecipeImportException(
              'La respuesta del servidor no contiene una receta válida.',
            );
          }
          receivedDone = true;
        }

        yield event;
      }

      if (!receivedDone) {
        throw const RecipeImportException(
          'La conexión se cerró antes de completar la importación. Inténtalo nuevamente.',
          isConnectionError: true,
        );
      }
    } on RecipeImportException {
      rethrow;
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      if (code == 404 || code == 405) {
        yield const ImportProgressEvent(
          stage: 'level1_meta',
          progress: 0.25,
          etaSeconds: 8,
          message: 'Leyendo descripción y subtítulos...',
        );
        final fallbackRecipe = await extractRecipe(
          baseUrl: normalizedBaseUrl,
          url: url,
        );
        yield ImportProgressEvent(
          stage: 'done',
          progress: 1.0,
          etaSeconds: 0,
          message: '¡Receta lista!',
          recipe: fallbackRecipe,
        );
        return;
      }
      throw await _mapStreamDioError(error, normalizedBaseUrl);
    } catch (_) {
      throw const RecipeImportException(
        'Ocurrió un error inesperado al importar la receta. Inténtalo nuevamente.',
      );
    }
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

  static Future<RecipeImportException> _mapStreamDioError(
    DioException error,
    String normalizedBaseUrl,
  ) async {
    final rawData = error.response?.data;
    if (rawData is ResponseBody) {
      try {
        final rawText = await utf8.decoder
            .bind(rawData.stream.cast<List<int>>())
            .join();
        final decoded = jsonDecode(rawText);
        if (decoded is Map<String, dynamic>) {
          final syntheticResponse = Response<dynamic>(
            requestOptions: error.requestOptions,
            statusCode: error.response?.statusCode,
            data: decoded,
          );
          return _mapDioError(
            error.copyWith(response: syntheticResponse),
            normalizedBaseUrl,
          );
        }
      } catch (_) {
        // Fall through to standard Dio error mapping.
      }
    }
    return _mapDioError(error, normalizedBaseUrl);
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
