from __future__ import annotations

import json
import os
import re
import time
import uuid
from typing import Any, Callable, TypeVar

from google import genai
from google.genai import types
from pydantic import BaseModel

from extractor import (
    DownloadedMedia,
    ExtractedVideoMetadata,
    MAX_MEDIA_DURATION_SECONDS,
    MediaDurationExceededError,
    PlatformBlockedDownloadError,
    VideoExtractionError,
    download_audio_to_tmp,
    download_lowres_video_to_tmp,
    extract_video_content,
)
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
DEFAULT_IMPORT_MODEL = "gemini-3.5-flash-lite"
RETRY_BACKOFF_SECONDS: tuple[float, ...] = (3.0, 6.0)
_FILE_POLL_INTERVAL_SECONDS = 1.5
_FILE_POLL_TIMEOUT_SECONDS = 60.0

_SYSTEM_INSTRUCTION = """
Eres ChefIA, un chef profesional y nutricionista especializado en estructurar recetas a partir de
videos de redes sociales (YouTube, Instagram, TikTok y Facebook).

Reglas estrictas:
1. Idioma: Redacta y traduce SIEMPRE el resultado completo en español natural y claro, sin importar
   el idioma original del video.
2. Detección estricta de receta (NO inventes): Si el texto, audio o video proporcionado NO contiene
   al menos 1 ingrediente/cantidad real o pasos reconocibles de cocina (por ejemplo: solo tiene
   hashtags, título genérico como "Receta fácil #fyp", solo música de fondo sin narración ni texto
   en pantalla, o no es cocina), responde OBLIGATORIAMENTE con isRecipe=false y una explicación
   breve en español en "reason". NUNCA inventes una receta a partir del título únicamente.
3. Ingredientes completos en ambos sistemas:
   - Cada ingrediente debe incluir "amount" y "unit" en medidas caseras en español
     (taza, tazas, cda, cdas, cdta, cdtas, unidad, unidades, pizca, diente, rebanada).
   - Y además su equivalente exacto o bien estimado en "metricAmount" y "metricUnit"
     (estrictamente "g" o "ml").
   - Si el contenido solo menciona tazas/cucharadas, calcula el equivalente en g/ml; si solo menciona
     gramos/ml, calcula el equivalente en tazas/cdas/cdtas.
4. Pasos claros: Escribe "instructions" como pasos concretos, ordenados y fáciles de seguir sin
   numeración duplicada al inicio de cada texto.
5. Categoría: Elige exactamente una de: "Desayunos", "Almuerzos", "Cenas", "Saludable", "Postres" o "Dulce".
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
_R = TypeVar("_R")


class MissingApiKeyError(Exception):
    """Raised when GEMINI_API_KEY is missing from the environment."""


class NotARecipeError(Exception):
    """Raised when the extracted video does not contain a clear culinary recipe."""


class AIParserError(Exception):
    """Raised when Gemini fails to return a valid structured response."""


class AIServiceBusyError(AIParserError):
    """Raised when Gemini remains unavailable (429/503) after exponential retries."""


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


def call_gemini_with_retries(
    operation: Callable[[], _R],
    *,
    retry_delays: tuple[float, ...] = RETRY_BACKOFF_SECONDS,
    sleep_fn: Callable[[float], None] | None = None,
    on_retry: Callable[[int, float], None] | None = None,
) -> _R:
    """
    Executes a Gemini API operation with up to 2 automatic retries (3 s, then 6 s)
    when Gemini responds with HTTP 429 (rate limit) or HTTP 503 (service unavailable).
    Raises `AIServiceBusyError` if retries are exhausted so callers do NOT escalate
    to heavier video/audio download tiers on transient API overload.
    """
    sleeper = sleep_fn or time.sleep
    last_error: Exception | None = None
    total_attempts = 1 + len(retry_delays)

    for attempt in range(total_attempts):
        try:
            return operation()
        except Exception as exc:  # noqa: BLE001
            last_error = exc
            if not _is_retryable_gemini_error(exc):
                raise AIParserError(
                    f"No pudimos procesar la solicitud con Gemini en este momento: {exc}"
                ) from exc

            if attempt < len(retry_delays):
                delay = retry_delays[attempt]
                if on_retry is not None:
                    on_retry(attempt + 1, delay)
                sleeper(delay)
                continue

            raise AIServiceBusyError(
                "El servicio de IA está con alta demanda en este momento (429/503). "
                "Inténtalo nuevamente en unos segundos."
            ) from exc

    raise AIParserError(f"Error inesperado al consultar Gemini: {last_error}")


def _generate_with_retries(
    *,
    client: genai.Client,
    model_name: str,
    contents: Any,
    config: types.GenerateContentConfig,
    retry_delays: tuple[float, ...] = RETRY_BACKOFF_SECONDS,
    sleep_fn: Callable[[float], None] | None = None,
    on_retry: Callable[[int, float], None] | None = None,
) -> types.GenerateContentResponse:
    """Calls Gemini `generate_content` via `call_gemini_with_retries` (max 2 retries: 3 s, 6 s)."""
    return call_gemini_with_retries(
        lambda: client.models.generate_content(
            model=model_name,
            contents=contents,
            config=config,
        ),
        retry_delays=retry_delays,
        sleep_fn=sleep_fn,
        on_retry=on_retry,
    )


def _get_api_key_and_model() -> tuple[str, str]:
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise MissingApiKeyError(
            "Falta configurar la variable de entorno GEMINI_API_KEY."
        )
    model_name = (
        os.getenv("GEMINI_MODEL", DEFAULT_GEMINI_MODEL).strip() or DEFAULT_GEMINI_MODEL
    )
    return api_key, model_name


def _get_import_api_key_and_model() -> tuple[str, str]:
    api_key, _ = _get_api_key_and_model()
    model_name = (
        os.getenv("GEMINI_IMPORT_MODEL", "").strip()
        or os.getenv("GEMINI_MODEL", "").strip()
        or DEFAULT_IMPORT_MODEL
    )
    return api_key, model_name


def _is_valid_recipe_extraction(extraction: GeminiRecipeExtraction) -> bool:
    """Strict gate deciding whether a tier extracted enough real recipe info to early-return."""
    if not extraction.isRecipe:
        return False
    if not extraction.title.strip():
        return False
    valid_ingredients = [
        item for item in extraction.ingredients if item.name.strip()
    ]
    valid_steps = [
        step.strip() for step in extraction.instructions if len(step.strip()) >= 8
    ]
    return len(valid_ingredients) >= 1 and len(valid_steps) >= 1


def _build_recipe_schema_from_extraction(
    metadata: ExtractedVideoMetadata,
    extraction: GeminiRecipeExtraction,
) -> RecipeSchema:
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


def _wait_for_gemini_file_active(
    client: genai.Client,
    uploaded_file: types.File,
    *,
    poll_interval: float = _FILE_POLL_INTERVAL_SECONDS,
    timeout_seconds: float = _FILE_POLL_TIMEOUT_SECONDS,
    sleep_fn: Callable[[float], None] | None = None,
    on_retry: Callable[[int, float], None] | None = None,
) -> types.File:
    """Polls Gemini Files API until the uploaded audio/video reaches ACTIVE state."""
    sleeper = sleep_fn or time.sleep
    current = uploaded_file
    file_name = getattr(current, "name", None)
    if not file_name:
        return current

    deadline = time.monotonic() + timeout_seconds
    while True:
        state = getattr(current, "state", None)
        state_name = (
            state.value if hasattr(state, "value") else str(state or "")
        ).upper()
        if state == types.FileState.ACTIVE or state_name.endswith("ACTIVE"):
            return current
        if state == types.FileState.FAILED or state_name.endswith("FAILED"):
            raise AIParserError(
                "Gemini no pudo procesar el archivo multimedia del video."
            )
        if time.monotonic() >= deadline:
            raise AIParserError(
                "El procesamiento del archivo multimedia tardó demasiado. Intenta nuevamente."
            )
        sleeper(poll_interval)
        current = call_gemini_with_retries(
            lambda: client.files.get(name=file_name),
            sleep_fn=sleeper,
            on_retry=on_retry,
        )


def _extract_with_gemini_media_file(
    *,
    client: genai.Client,
    model_name: str,
    media: DownloadedMedia,
    prompt: str,
    on_retry: Callable[[int, float], None] | None = None,
) -> GeminiRecipeExtraction:
    """Uploads local /tmp media to Gemini Files API, waits for ACTIVE, runs model, and cleans up."""
    uploaded_file: types.File | None = None
    try:
        uploaded_file = call_gemini_with_retries(
            lambda: client.files.upload(
                file=str(media.file_path),
                config={"mime_type": media.mime_type},
            ),
            on_retry=on_retry,
        )
        active_file = _wait_for_gemini_file_active(
            client,
            uploaded_file,
            on_retry=on_retry,
        )
        response = _generate_with_retries(
            client=client,
            model_name=model_name,
            contents=[active_file, prompt],
            config=types.GenerateContentConfig(
                system_instruction=_SYSTEM_INSTRUCTION,
                response_mime_type="application/json",
                response_schema=GeminiRecipeExtraction,
                temperature=0.2,
            ),
            on_retry=on_retry,
        )
        return _parse_structured_response(response, GeminiRecipeExtraction)
    finally:
        remote_name = (
            getattr(uploaded_file, "name", None) if uploaded_file is not None else None
        )
        if remote_name:
            try:
                client.files.delete(name=remote_name)
            except Exception:  # noqa: BLE001
                pass
        media.cleanup()


def _emit_progress(
    on_progress: Callable[[dict[str, Any]], None] | None,
    *,
    stage: str,
    progress: float,
    eta_seconds: int,
    message: str,
) -> None:
    if on_progress is None:
        return
    on_progress(
        {
            "stage": stage,
            "progress": round(progress, 2),
            "eta_seconds": max(0, int(eta_seconds)),
            "message": message,
        }
    )


def parse_recipe_with_gemini(metadata: ExtractedVideoMetadata) -> RecipeSchema:
    """Level 1 text-only extraction using Gemini API (`google-genai`) with structured JSON output."""
    api_key, model_name = _get_import_api_key_and_model()
    prompt = _build_user_prompt(metadata)
    client = genai.Client(api_key=api_key)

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
    )

    extraction = _parse_structured_response(response, GeminiRecipeExtraction)

    if not _is_valid_recipe_extraction(extraction):
        reason = (extraction.reason or "").strip()
        raise NotARecipeError(
            reason
            or "No detectamos una receta de cocina clara en el texto de este video."
        )

    return _build_recipe_schema_from_extraction(metadata, extraction)


def extract_recipe_tiered(
    raw_url: str,
    *,
    on_progress: Callable[[dict[str, Any]], None] | None = None,
) -> RecipeSchema:
    """
    Strict multi-tier video recipe extractor with immediate early return:
    - Level 1: yt-dlp metadata + description + subtitles (no media download) -> gemini-3.5-flash-lite.
      If valid recipe -> RETURN IMMEDIATELY.
    - Level 2A: Lightweight audio in /tmp (<= 3 min) -> Gemini Files API -> gemini-3.5-flash-lite.
      If valid recipe -> RETURN IMMEDIATELY.
    - Level 2B: Low-res video (360p-480p) in /tmp -> Gemini Files API -> gemini-3.5-flash-lite.
    """
    api_key, model_name = _get_import_api_key_and_model()
    client = genai.Client(api_key=api_key)

    # --- LEVEL 1: Metadata + Description + Subtitles (NO media download) ---
    _emit_progress(
        on_progress,
        stage="level1_meta",
        progress=0.2,
        eta_seconds=8,
        message="Leyendo descripción y subtítulos...",
    )
    metadata = extract_video_content(raw_url)
    last_reason = ""

    if metadata.has_meaningful_text:
        _emit_progress(
            on_progress,
            stage="level1_ai",
            progress=0.55,
            eta_seconds=4,
            message="Analizando texto con ChefIA...",
        )
        # Reintenta hasta 2 veces (3 s, 6 s) en 429/503 sin escalar a descarga multimedia.
        level1_response = _generate_with_retries(
            client=client,
            model_name=model_name,
            contents=_build_user_prompt(metadata),
            config=types.GenerateContentConfig(
                system_instruction=_SYSTEM_INSTRUCTION,
                response_mime_type="application/json",
                response_schema=GeminiRecipeExtraction,
                temperature=0.2,
            ),
            on_retry=lambda retry_num, delay: _emit_progress(
                on_progress,
                stage="level1_ai",
                progress=0.55,
                eta_seconds=int(delay) + 4,
                message=(
                    f"ChefIA está con alta demanda. Reintentando análisis de texto "
                    f"({retry_num}/{len(RETRY_BACKOFF_SECONDS)}) en {int(delay)} s..."
                ),
            ),
        )
        level1_extraction = _parse_structured_response(
            level1_response, GeminiRecipeExtraction
        )
        if _is_valid_recipe_extraction(level1_extraction):
            # Strict early return: never download audio or video if Level 1 succeeded.
            return _build_recipe_schema_from_extraction(metadata, level1_extraction)
        last_reason = (level1_extraction.reason or "").strip()

    # Guardrail before downloading media for Level 2A/2B.
    if (
        metadata.duration_seconds is not None
        and metadata.duration_seconds > MAX_MEDIA_DURATION_SECONDS
    ):
        raise MediaDurationExceededError(
            f"El video no incluye receta en la descripción y dura más de "
            f"{MAX_MEDIA_DURATION_SECONDS // 60} minutos ({metadata.duration_seconds} s), "
            "superando el límite para análisis de audio/video. "
            "Prueba pegando la descripción o los ingredientes manualmente."
        )

    # --- LEVEL 2A: Lightweight audio only (fallback ONLY if Level 1 failed) ---
    _emit_progress(
        on_progress,
        stage="level2a_audio",
        progress=0.4,
        eta_seconds=20,
        message="Sin texto suficiente. Escuchando audio del video...",
    )
    audio_media: DownloadedMedia | None = None
    try:
        audio_media = download_audio_to_tmp(metadata.url)
    except (PlatformBlockedDownloadError, MediaDurationExceededError):
        raise
    except VideoExtractionError:
        # Some clips have no standalone audio track; allow Level 2B fallback.
        audio_media = None

    if audio_media is not None:
        # Reintenta hasta 2 veces (3 s, 6 s) en 429/503 sin escalar a descarga de video.
        audio_extraction = _extract_with_gemini_media_file(
            client=client,
            model_name=model_name,
            media=audio_media,
            prompt=_build_audio_prompt(metadata),
            on_retry=lambda retry_num, delay: _emit_progress(
                on_progress,
                stage="level2a_audio",
                progress=0.45,
                eta_seconds=int(delay) + 12,
                message=(
                    f"ChefIA está con alta demanda. Reintentando análisis de audio "
                    f"({retry_num}/{len(RETRY_BACKOFF_SECONDS)}) en {int(delay)} s..."
                ),
            ),
        )
        if _is_valid_recipe_extraction(audio_extraction):
            # Strict early return: never download video if Level 2A audio succeeded.
            return _build_recipe_schema_from_extraction(metadata, audio_extraction)
        if audio_extraction.reason:
            last_reason = audio_extraction.reason.strip()

    # --- LEVEL 2B: Low-res video 360p-480p (LAST RESORT) ---
    _emit_progress(
        on_progress,
        stage="level2b_video",
        progress=0.65,
        eta_seconds=35,
        message="Analizando texto en pantalla del video...",
    )
    video_media = download_lowres_video_to_tmp(metadata.url)
    video_extraction = _extract_with_gemini_media_file(
        client=client,
        model_name=model_name,
        media=video_media,
        prompt=_build_video_prompt(metadata),
        on_retry=lambda retry_num, delay: _emit_progress(
            on_progress,
            stage="level2b_video",
            progress=0.7,
            eta_seconds=int(delay) + 18,
            message=(
                f"ChefIA está con alta demanda. Reintentando análisis visual "
                f"({retry_num}/{len(RETRY_BACKOFF_SECONDS)}) en {int(delay)} s..."
            ),
        ),
    )
    if _is_valid_recipe_extraction(video_extraction):
        return _build_recipe_schema_from_extraction(metadata, video_extraction)

    final_reason = (video_extraction.reason or "").strip() or last_reason
    raise NotARecipeError(
        final_reason
        or "No detectamos una receta de cocina clara en el texto, audio ni video. "
        "Prueba pegando la descripción manualmente o intentando con otro enlace."
    )


def translate_recipe_with_gemini(recipe: RecipeSchema) -> RecipeSchema:
    """Translates a Recipe naturally into Spanish while keeping all numbers, units, and macros intact."""
    api_key, model_name = _get_api_key_and_model()
    client = genai.Client(api_key=api_key)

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
) -> RecipeSchema:
    """Generates an authentic Spanish Recipe from a search query using `gemini-3.5-flash-lite`."""
    api_key, _ = _get_api_key_and_model()
    model_name = (
        os.getenv("GEMINI_GENERATE_MODEL", DEFAULT_GENERATE_MODEL).strip()
        or DEFAULT_GENERATE_MODEL
    )
    client = genai.Client(api_key=api_key)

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
) -> AdaptResponse:
    """Evaluates culinary feasibility and adapts a Recipe to [target_diet] using `gemini-3.5-flash-lite`."""
    api_key, _ = _get_api_key_and_model()
    model_name = (
        os.getenv("GEMINI_GENERATE_MODEL", DEFAULT_GENERATE_MODEL).strip()
        or DEFAULT_GENERATE_MODEL
    )
    client = genai.Client(api_key=api_key)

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
        "Extrae la receta completa en español siguiendo estrictamente el esquema JSON solicitado. "
        "Si el texto no contiene ingredientes ni pasos reales de cocina, responde isRecipe=false."
    )
    return "\n\n".join(sections)


def _build_audio_prompt(metadata: ExtractedVideoMetadata) -> str:
    return (
        f"Plataforma: {metadata.platform.value}\n"
        f"Título del video: {metadata.title or '(sin título)'}\n"
        f"Descripción disponible: {metadata.description or '(sin descripción)'}\n\n"
        "Escucha con atención el audio adjunto de este video de cocina y extrae la receta completa "
        "en español siguiendo estrictamente el esquema JSON solicitado (ingredientes en tazas/cdas y "
        "g/ml, pasos claros y tabla nutricional estimada). "
        "Si el audio es únicamente música, silencio o no explica ingredientes ni preparación, "
        "responde OBLIGATORIAMENTE con isRecipe=false sin inventar ingredientes."
    )


def _build_video_prompt(metadata: ExtractedVideoMetadata) -> str:
    return (
        f"Plataforma: {metadata.platform.value}\n"
        f"Título del video: {metadata.title or '(sin título)'}\n"
        f"Descripción disponible: {metadata.description or '(sin descripción)'}\n\n"
        "Observa el video adjunto y lee cuidadosamente todo el texto superpuesto en pantalla, "
        "cantidades, ingredientes mostrados y pasos visuales de preparación. "
        "Extrae la receta completa en español siguiendo estrictamente el esquema JSON solicitado "
        "(ingredientes en tazas/cdas y g/ml, pasos claros y tabla nutricional estimada). "
        "Si el video no muestra una receta reconocible, responde con isRecipe=false."
    )


def _build_recipe_id(metadata: ExtractedVideoMetadata) -> str:
    clean_video_id = re.sub(r"[^a-zA-Z0-9_-]", "", metadata.video_id)
    if clean_video_id:
        return f"{metadata.platform.value}_{clean_video_id}"
    return f"{metadata.platform.value}_{uuid.uuid4().hex[:12]}"
