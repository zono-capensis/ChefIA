from __future__ import annotations

import json
import os
import re
import time
import uuid
from typing import Callable, TypeVar

from google import genai
from google.genai import types
from pydantic import BaseModel

from extractor import ExtractedVideoMetadata
from schemas import (
    AdaptResponse,
    DietTagLiteral,
    GeminiRecipeAdaptation,
    GeminiRecipeExtraction,
    GeminiRecipeTranslation,
    IngredientSchema,
    RecipeSchema,
    SourcePlatform,
)
from services.unsplash import fetch_unsplash_photo

DEFAULT_GEMINI_MODEL = "gemini-3.5-flash-lite"
DEFAULT_GENERATE_MODEL = "gemini-3.5-flash-lite"
RETRY_BACKOFF_SECONDS: tuple[float, ...] = (1.0, 2.0, 4.0)

_SYSTEM_INSTRUCTION = """
Eres ChefIA, un chef profesional y nutricionista especializado en estructurar recetas a partir de
videos de redes sociales (YouTube, Instagram, TikTok y Facebook).

Reglas estrictas:
1. Idioma: Redacta y traduce SIEMPRE el resultado completo en español natural y claro, sin importar
   el idioma original del video.
2. Detección de receta: Si el contenido del video NO contiene una receta de cocina real (por ejemplo,
   es música, humor, noticias, deportes o solo muestra comida sin explicar ingredientes ni preparación),
   responde con isRecipe=false y una explicación breve en español en "reason".
3. Ingredientes completos en ambos sistemas:
   - Cada ingrediente debe incluir "amount" y "unit" en medidas caseras en español
     (taza, tazas, cda, cdas, cdta, cdtas, unidad, unidades, pizca, diente, rebanada).
   - Y además su equivalente exacto o bien estimado en "metricAmount" y "metricUnit"
     (estrictamente "g" o "ml").
   - Si el video solo menciona tazas/cucharadas, calcula el equivalente en g/ml; si solo menciona
     gramos/ml, calcula el equivalente en tazas/cdas/cdtas.
4. Pasos claros: Escribe "instructions" como pasos concretos, ordenados y fáciles de seguir sin
   numeración duplicada al inicio de cada texto.
5. Categoría: Elige exactamente una de: "Desayunos", "Almuerzos", "Cenas", "Saludable" o "Postres".
6. Nutrición: Estima valores realistas por porción para calories (int), proteinG, carbsG, fatG,
   fiberG, sugarG y sodiumMg (int).
7. Porciones y tiempos: servings entre 1 y 24; prepTimeMinutes y cookTimeMinutes realistas (>= 0).
""".strip()

_TRANSLATE_SYSTEM_INSTRUCTION = """
Eres ChefIA, un traductor culinario experto en español neutro y natural.

Reglas estrictas de traducción:
1. Traduce naturalmente al español el título, la descripción, los nombres de los ingredientes y cada
   paso de preparación.
2. Mantén exactamente el mismo orden y cantidad de elementos en "ingredientNames" y en "instructions".
3. NO modifiques, inventes ni alteres temperaturas, tiempos, cantidades ni referencias numéricas
   dentro de los pasos (si el texto menciona °F puedes conservar el número o añadir su equivalente °C).
4. Usa términos culinarios naturales en español (ej. "pechuga de pollo", "diente de ajo",
   "aceite de oliva virgen extra", "saltear", "hornear").
5. Elige una categoría válida entre: "Desayunos", "Almuerzos", "Cenas", "Saludable" o "Postres".
""".strip()

_GENERATE_SYSTEM_INSTRUCTION = """
Eres ChefIA, un chef profesional experto en cocina latinoamericana e internacional.

Reglas estrictas para generar recetas:
1. Redacta SIEMPRE en español natural, claro y auténtico.
2. Si la solicitud NO tiene sentido como comida o receta (por ejemplo texto sin sentido), responde
   con isRecipe=false y explica brevemente por qué en "reason".
3. Crea una receta real, práctica y deliciosa para la búsqueda solicitada (respetando recetas
   tradicionales como el ajiaco santafereño, bandeja paisa, arepas, etc., o creando un plato
   sabroso si el usuario buscó un ingrediente como "salchicha").
4. Cada ingrediente debe incluir medidas caseras ("amount", "unit" en español: taza, tazas, cda,
   cdas, cdta, cdtas, unidad, unidades, pizca) Y su equivalente exacto o realista en
   "metricAmount" y "metricUnit" (estrictamente "g" o "ml").
5. Incluye pasos numerados mentalmente pero sin prefijos repetidos en "instructions" (mínimo 4 pasos claros).
6. Estima "nutrition" realista por porción (calories, proteinG, carbsG, fatG, fiberG, sugarG, sodiumMg).
7. Elige exactamente una categoría: "Desayunos", "Almuerzos", "Cenas", "Saludable" o "Postres" (o "Dulce" para postres/dulces).
8. Incluye "imageQuery": una frase corta y precisa en inglés de 2 a 5 palabras describiendo el plato terminado para buscar una fotografía gastronómica en Unsplash (ej. "chicken potato soup bowl", "grilled sausages skillet dish").
""".strip()

_T = TypeVar("_T", bound=BaseModel)


class MissingApiKeyError(Exception):
    """Raised when GEMINI_API_KEY is missing from the environment."""


class NotARecipeError(Exception):
    """Raised when the extracted video does not contain a clear culinary recipe."""


class AIParserError(Exception):
    """Raised when Gemini fails to return a valid structured response."""


class AIServiceBusyError(AIParserError):
    """Raised when Gemini remains unavailable (429/503) after exponential retries."""


class InvalidApiKeyError(AIParserError):
    """Raised when Gemini rejects the API key with HTTP 401/403 or invalid key status."""


def _is_invalid_api_key_error(exc: Exception) -> bool:
    """Detects Gemini 401/403 authentication and invalid API key errors."""
    for attr in ("code", "status_code"):
        status = getattr(exc, attr, None)
        if status in (401, 403):
            return True

    response = getattr(exc, "response", None)
    if response is not None:
        resp_status = getattr(response, "status_code", None)
        if resp_status in (401, 403):
            return True

    message = str(exc).upper()
    auth_markers = (
        "API_KEY_INVALID",
        "API KEY NOT VALID",
        "INVALID API KEY",
        "PERMISSION_DENIED",
        "UNAUTHENTICATED",
        "401",
        "403",
    )
    return any(marker in message for marker in auth_markers)


def _is_retryable_gemini_error(exc: Exception) -> bool:
    """Detects transient Gemini 429 (rate limit) and 503 (high demand) errors."""
    for attr in ("code", "status_code"):
        status = getattr(exc, attr, None)
        if status in (429, 503):
            return True

    response = getattr(exc, "response", None)
    if response is not None:
        resp_status = getattr(response, "status_code", None)
        if resp_status in (429, 503):
            return True

    message = str(exc).upper()
    retry_markers = (
        "429",
        "503",
        "RESOURCE_EXHAUSTED",
        "UNAVAILABLE",
        "OVERLOADED",
        "RATE LIMIT",
        "TOO MANY REQUESTS",
        "SERVICE UNAVAILABLE",
    )
    return any(marker in message for marker in retry_markers)


def _generate_with_retries(
    *,
    client: genai.Client,
    model_name: str,
    contents: str,
    config: types.GenerateContentConfig,
    retry_delays: tuple[float, ...] = RETRY_BACKOFF_SECONDS,
    sleep_fn: Callable[[float], None] = time.sleep,
    using_user_key: bool = False,
) -> types.GenerateContentResponse:
    """Calls Gemini with up to 3 automatic exponential backoff retries (1s, 2s, 4s) on 429/503."""
    last_error: Exception | None = None
    total_attempts = 1 + len(retry_delays)

    for attempt in range(total_attempts):
        try:
            return client.models.generate_content(
                model=model_name,
                contents=contents,
                config=config,
            )
        except Exception as exc:  # noqa: BLE001
            last_error = exc
            if _is_invalid_api_key_error(exc):
                if using_user_key:
                    raise InvalidApiKeyError(
                        "Tu API key de Gemini no es válida o no tiene permisos (401/403). "
                        "Revísala en Ajustes o elimínala para usar la del servidor."
                    ) from exc
                raise InvalidApiKeyError(
                    "La API key de Gemini configurada en el servidor no es válida (401/403). "
                    "Puedes configurar tu propia API key en Ajustes."
                ) from exc

            is_retryable = _is_retryable_gemini_error(exc)
            if not is_retryable:
                raise AIParserError(
                    "No pudimos procesar la solicitud con Gemini en este momento."
                ) from exc

            if attempt < len(retry_delays):
                sleep_fn(retry_delays[attempt])
                continue

            raise AIServiceBusyError(
                "El servicio de IA está con alta demanda en este momento (429/503). "
                "Inténtalo nuevamente en unos segundos."
            ) from exc

    raise AIParserError(f"Error inesperado al consultar Gemini: {last_error}")


def _get_api_key_and_model(
    api_key: str | None = None,
    *,
    model_env_var: str = "GEMINI_MODEL",
    default_model: str = DEFAULT_GEMINI_MODEL,
) -> tuple[str, str, bool]:
    """Resolves per-request user API key (BYOK) or falls back to `GEMINI_API_KEY` env var."""
    cleaned_user_key = (api_key or "").strip()
    using_user_key = bool(cleaned_user_key)
    resolved_key = (
        cleaned_user_key if using_user_key else os.getenv("GEMINI_API_KEY", "").strip()
    )
    if not resolved_key:
        raise MissingApiKeyError(
            "Falta configurar la variable de entorno GEMINI_API_KEY o tu API key en Ajustes."
        )
    model_name = os.getenv(model_env_var, default_model).strip() or default_model
    return resolved_key, model_name, using_user_key


def validate_gemini_api_key(api_key: str | None = None) -> None:
    """Validates a Gemini API key without logging or storing it."""
    resolved_key, model_name, using_user_key = _get_api_key_and_model(api_key=api_key)
    client = genai.Client(api_key=resolved_key)
    try:
        client.models.get(model=model_name)
    except Exception as exc:  # noqa: BLE001
        if _is_invalid_api_key_error(exc):
            if using_user_key:
                raise InvalidApiKeyError(
                    "Tu API key de Gemini no es válida o no tiene permisos (401/403). "
                    "Revísala en Ajustes."
                ) from exc
            raise InvalidApiKeyError(
                "La API key de Gemini del servidor no es válida (401/403)."
            ) from exc
        if _is_retryable_gemini_error(exc):
            raise AIServiceBusyError(
                "Gemini está con alta demanda en este momento (429/503). Inténtalo nuevamente."
            ) from exc
        raise AIParserError(
            "No pudimos validar la API key de Gemini en este momento."
        ) from exc


def parse_recipe_with_gemini(
    metadata: ExtractedVideoMetadata,
    *,
    api_key: str | None = None,
) -> RecipeSchema:
    """Uses Gemini API (`google-genai`) with structured JSON output to build a RecipeSchema."""
    resolved_key, model_name, using_user_key = _get_api_key_and_model(api_key=api_key)
    prompt = _build_user_prompt(metadata)
    client = genai.Client(api_key=resolved_key)

    response = _generate_with_retries(
        client=client,
        model_name=model_name,
        contents=prompt,
        config=types.GenerateContentConfig(
            system_instruction=_SYSTEM_INSTRUCTION,
            response_mime_type="application/json",
            response_schema=GeminiRecipeExtraction,
            temperature=0.2,
        ),
        using_user_key=using_user_key,
    )

    extraction = _parse_structured_response(response, GeminiRecipeExtraction)

    if not extraction.isRecipe:
        reason = (extraction.reason or "").strip()
        raise NotARecipeError(
            reason
            or "No detectamos una receta de cocina clara en este video. Prueba con otro enlace."
        )

    if (
        not extraction.title.strip()
        or not extraction.ingredients
        or not extraction.instructions
    ):
        raise NotARecipeError(
            "El video no incluye suficientes ingredientes o pasos para construir una receta completa."
        )

    recipe_id = _build_recipe_id(metadata)

    return RecipeSchema(
        id=recipe_id,
        title=extraction.title.strip(),
        description=extraction.description.strip()
        or f"Receta importada desde {metadata.platform.value}.",
        imageUrl=metadata.thumbnail_url,
        sourceUrl=metadata.url,
        sourcePlatform=metadata.platform,
        servings=extraction.servings,
        prepTimeMinutes=extraction.prepTimeMinutes,
        cookTimeMinutes=extraction.cookTimeMinutes,
        category=extraction.category,
        ingredients=extraction.ingredients,
        instructions=[step.strip() for step in extraction.instructions if step.strip()],
        nutrition=extraction.nutrition,
    )


def translate_recipe_with_gemini(
    recipe: RecipeSchema,
    *,
    api_key: str | None = None,
) -> RecipeSchema:
    """Translates a Recipe naturally into Spanish while keeping all numbers, units, and macros intact."""
    resolved_key, model_name, using_user_key = _get_api_key_and_model(api_key=api_key)
    client = genai.Client(api_key=resolved_key)

    payload_for_prompt = {
        "title": recipe.title,
        "description": recipe.description,
        "category": recipe.category,
        "ingredientNames": [item.name for item in recipe.ingredients],
        "instructions": recipe.instructions,
    }
    prompt = (
        "Traduce al español natural el siguiente JSON de receta manteniendo el mismo orden "
        "exacto de ingredientes y pasos:\n\n"
        f"{json.dumps(payload_for_prompt, ensure_ascii=False, indent=2)}"
    )

    response = _generate_with_retries(
        client=client,
        model_name=model_name,
        contents=prompt,
        config=types.GenerateContentConfig(
            system_instruction=_TRANSLATE_SYSTEM_INSTRUCTION,
            response_mime_type="application/json",
            response_schema=GeminiRecipeTranslation,
            temperature=0.15,
        ),
        using_user_key=using_user_key,
    )

    translated = _parse_structured_response(response, GeminiRecipeTranslation)

    # Preserve every numeric amount, unit, metric equivalent, and optional flag verbatim.
    translated_ingredients: list[IngredientSchema] = []
    for index, original in enumerate(recipe.ingredients):
        translated_name = (
            translated.ingredientNames[index].strip()
            if index < len(translated.ingredientNames)
            and translated.ingredientNames[index].strip()
            else original.name
        )
        translated_ingredients.append(
            original.model_copy(update={"name": translated_name})
        )

    translated_instructions = [
        step.strip() for step in translated.instructions if step.strip()
    ] or recipe.instructions

    return recipe.model_copy(
        update={
            "title": translated.title.strip() or recipe.title,
            "description": translated.description.strip() or recipe.description,
            "category": translated.category,
            "ingredients": translated_ingredients,
            "instructions": translated_instructions,
        }
    )


def generate_recipe_with_gemini(
    query: str,
    pantry_ingredients: list[str] | None = None,
    *,
    api_key: str | None = None,
) -> RecipeSchema:
    """Generates an authentic Spanish Recipe from a search query using `gemini-3.5-flash-lite`."""
    resolved_key, model_name, using_user_key = _get_api_key_and_model(
        api_key=api_key,
        model_env_var="GEMINI_GENERATE_MODEL",
        default_model=DEFAULT_GENERATE_MODEL,
    )
    client = genai.Client(api_key=resolved_key)

    pantry_note = ""
    if pantry_ingredients:
        cleaned_pantry = [item.strip() for item in pantry_ingredients if item.strip()]
        if cleaned_pantry:
            pantry_note = (
                "\nIngredientes que el usuario ya tiene en Mi despensa "
                f"(úsalos cuando encajen naturalmente): {', '.join(cleaned_pantry[:15])}."
            )

    prompt = (
        f'Genera una receta completa y auténtica en español para la búsqueda: "{query.strip()}".'
        f"{pantry_note}\n"
        "Devuelve estrictamente el esquema JSON solicitado con ingredientes en tazas/cdas y g/ml, "
        "pasos claros y tabla nutricional por porción."
    )

    response = _generate_with_retries(
        client=client,
        model_name=model_name,
        contents=prompt,
        config=types.GenerateContentConfig(
            system_instruction=_GENERATE_SYSTEM_INSTRUCTION,
            response_mime_type="application/json",
            response_schema=GeminiRecipeExtraction,
            temperature=0.35,
        ),
        using_user_key=using_user_key,
    )

    extraction = _parse_structured_response(response, GeminiRecipeExtraction)

    if not extraction.isRecipe:
        reason = (extraction.reason or "").strip()
        raise NotARecipeError(
            reason
            or f'No pudimos generar una receta válida para "{query}". Prueba con otro plato o ingrediente.'
        )

    if (
        not extraction.title.strip()
        or not extraction.ingredients
        or not extraction.instructions
    ):
        raise NotARecipeError(
            "La receta generada no incluyó suficientes ingredientes o pasos."
        )

    slug = re.sub(r"[^a-z0-9]+", "_", query.strip().lower()).strip("_")[:28] or "receta"
    recipe_id = f"ai_{slug}_{uuid.uuid4().hex[:6]}"

    image_query = (
        extraction.imageQuery or ""
    ).strip() or f"{extraction.title.strip()} food"
    unsplash_photo = fetch_unsplash_photo(image_query)

    return RecipeSchema(
        id=recipe_id,
        title=extraction.title.strip(),
        description=extraction.description.strip()
        or f"Receta generada con ChefIA para {query.strip()}.",
        imageUrl=unsplash_photo.imageUrl if unsplash_photo else "",
        imageAuthor=unsplash_photo.imageAuthor if unsplash_photo else None,
        imageAuthorUrl=unsplash_photo.imageAuthorUrl if unsplash_photo else None,
        sourceUrl="",
        sourcePlatform=SourcePlatform.api,
        servings=extraction.servings,
        prepTimeMinutes=extraction.prepTimeMinutes,
        cookTimeMinutes=extraction.cookTimeMinutes,
        category=extraction.category,
        ingredients=extraction.ingredients,
        instructions=[step.strip() for step in extraction.instructions if step.strip()],
        nutrition=extraction.nutrition,
    )


_DIET_LABELS: dict[str, str] = {
    "keto": "Keto (cetogénica, muy baja en carbohidratos)",
    "sin_azucar": "Sin azúcar añadido",
    "vegetariana": "Vegetariana (sin carne, pollo ni pescado)",
    "vegana": "Vegana (100% origen vegetal, sin carnes, lácteos, huevos ni miel)",
    "alta_proteina": "Alta en proteína (mínimo ~25 g de proteína por porción)",
}

_ADAPT_SYSTEM_INSTRUCTION = """
Eres ChefIA, un chef nutricionista honesto y realista especializado en adaptar recetas a dietas específicas.

Reglas estrictas de adaptación:
1. Evalúa PRIMERO si la adaptación tiene verdadero sentido culinario:
   - SÍ es viable (`feasible=true`): cuando se puede lograr un resultado delicioso y fiel sin destruir
     la esencia del plato (por ejemplo: reemplazar azúcar por eritritol/stevia/fruta en un postre o salsa
     simple, sustituir carne por tofu/legumbres/champiñones en un guiso o salteado, o reforzar la proteína
     añadiendo pechuga, claras, yogur griego o legumbres).
   - NO es viable (`feasible=false`): cuando la identidad química/estructural del plato depende
     completamente del ingrediente prohibido y adaptarlo daría un resultado irreal o malo (por ejemplo:
     convertir un pandebono tradicional o arroz con leche clásico a keto estricto, o un asado de tira a vegano).
     En ese caso, devuelve `feasible=false`, `adaptedRecipe=null` y un `message` claro en español
     recomendando buscar una receta nativa de esa dieta en ChefIA.
2. Si `feasible=true`:
   - Devuelve `adaptedRecipe` completa en español natural, con ingredientes en medidas caseras
     ("amount", "unit") Y métricas ("metricAmount", "metricUnit": "g" o "ml"), pasos actualizados,
     `totalWeightGrams` estimado, `nutrition` recalculada coherentemente con los nuevos ingredientes,
     y `dietTags` incluyendo la dieta objetivo.
   - Escribe `adaptationNote` breve (1-2 frases en español) explicando exactamente qué se sustituyó o ajustó.
""".strip()


def adapt_recipe_with_gemini(
    recipe: RecipeSchema,
    target_diet: DietTagLiteral,
    *,
    api_key: str | None = None,
) -> AdaptResponse:
    """Evaluates culinary feasibility and adapts a Recipe to [target_diet] using `gemini-3.5-flash-lite`."""
    resolved_key, model_name, using_user_key = _get_api_key_and_model(
        api_key=api_key,
        model_env_var="GEMINI_GENERATE_MODEL",
        default_model=DEFAULT_GENERATE_MODEL,
    )
    client = genai.Client(api_key=resolved_key)

    diet_description = _DIET_LABELS.get(target_diet, target_diet)
    recipe_summary = recipe.model_dump(mode="json")

    prompt = (
        f"Dieta objetivo: {target_diet} ({diet_description}).\n"
        "Evalúa si esta receta puede adaptarse de forma realista y sabrosa a esa dieta. "
        "Si es viable, devuelve la receta adaptada completa con nutrición recalculada y una nota corta "
        "de cambios. Si no es viable sin arruinar el plato, responde feasible=false recomendando buscar "
        "una receta nativa de esa dieta.\n\n"
        f"Receta original:\n{json.dumps(recipe_summary, ensure_ascii=False, indent=2)}"
    )

    response = _generate_with_retries(
        client=client,
        model_name=model_name,
        contents=prompt,
        config=types.GenerateContentConfig(
            system_instruction=_ADAPT_SYSTEM_INSTRUCTION,
            response_mime_type="application/json",
            response_schema=GeminiRecipeAdaptation,
            temperature=0.25,
        ),
        using_user_key=using_user_key,
    )

    parsed = _parse_structured_response(response, GeminiRecipeAdaptation)

    if not parsed.feasible or parsed.adaptedRecipe is None:
        return AdaptResponse(
            feasible=False,
            message=parsed.message.strip()
            or f"Esta receta no se puede adaptar a {diet_description} sin perder su esencia. "
            "Te recomendamos explorar recetas nativas de esa dieta.",
            adaptationNote=None,
            adaptedRecipe=None,
        )

    body = parsed.adaptedRecipe
    merged_tags = list(dict.fromkeys([*body.dietTags, target_diet]))
    adapted_id = f"{recipe.id}_adapt_{target_diet}"

    adapted_schema = RecipeSchema(
        id=adapted_id,
        title=body.title.strip() or f"{recipe.title} ({target_diet})",
        description=body.description.strip() or recipe.description,
        imageUrl=recipe.imageUrl,
        imageAuthor=recipe.imageAuthor,
        imageAuthorUrl=recipe.imageAuthorUrl,
        sourceUrl=recipe.sourceUrl,
        sourcePlatform=recipe.sourcePlatform,
        servings=body.servings,
        prepTimeMinutes=body.prepTimeMinutes,
        cookTimeMinutes=body.cookTimeMinutes,
        category=body.category,
        region=recipe.region,
        totalWeightGrams=body.totalWeightGrams,
        dietTags=merged_tags,
        ingredients=body.ingredients,
        instructions=[step.strip() for step in body.instructions if step.strip()]
        or recipe.instructions,
        nutrition=body.nutrition,
    )

    return AdaptResponse(
        feasible=True,
        message=parsed.message.strip() or "Receta adaptada correctamente.",
        adaptationNote=(parsed.adaptationNote or "").strip()
        or f"Receta ajustada para dieta {diet_description}.",
        adaptedRecipe=adapted_schema,
    )


def _parse_structured_response(
    response: types.GenerateContentResponse,
    schema_cls: type[_T],
) -> _T:
    parsed = getattr(response, "parsed", None)
    if isinstance(parsed, schema_cls):
        return parsed

    raw_text = (getattr(response, "text", None) or "").strip()
    if not raw_text:
        raise AIParserError("Gemini devolvió una respuesta vacía.")

    try:
        return schema_cls.model_validate_json(raw_text)
    except Exception as exc:  # noqa: BLE001
        raise AIParserError(
            "La respuesta de Gemini no cumplió con el formato JSON esperado."
        ) from exc


def _build_user_prompt(metadata: ExtractedVideoMetadata) -> str:
    duration_text = (
        f"{metadata.duration_seconds} segundos"
        if metadata.duration_seconds is not None
        else "desconocida"
    )
    sections = [
        f"Plataforma: {metadata.platform.value}",
        f"Creador: {metadata.uploader or 'Desconocido'}",
        f"Duración del video: {duration_text}",
        f"Título del video:\n{metadata.title or '(sin título)'}",
        f"Descripción / texto de la publicación:\n{metadata.description or '(sin descripción)'}",
    ]

    if metadata.transcript:
        lang_note = (
            f" ({metadata.transcript_language})" if metadata.transcript_language else ""
        )
        sections.append(
            f"Subtítulos / transcripción{lang_note}:\n{metadata.transcript}"
        )
    else:
        sections.append("Subtítulos / transcripción:\n(no disponibles)")

    sections.append(
        "Extrae la receta completa en español siguiendo estrictamente el esquema JSON solicitado."
    )
    return "\n\n".join(sections)


def _build_recipe_id(metadata: ExtractedVideoMetadata) -> str:
    clean_video_id = re.sub(r"[^a-zA-Z0-9_-]", "", metadata.video_id)
    if clean_video_id:
        return f"{metadata.platform.value}_{clean_video_id}"
    return f"{metadata.platform.value}_{uuid.uuid4().hex[:12]}"
