from __future__ import annotations

import asyncio
import os
from pathlib import Path

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware

# Carga backend/.env únicamente si existe en desarrollo local, sin sobrescribir
# variables de entorno inyectadas por la plataforma (por ejemplo, Render).
_ENV_FILE = Path(__file__).resolve().parent / ".env"
if _ENV_FILE.is_file():
    load_dotenv(dotenv_path=_ENV_FILE, override=False)

from ai_parser import (  # noqa: E402
    AIParserError,
    AIServiceBusyError,
    MissingApiKeyError,
    NotARecipeError,
    adapt_recipe_with_gemini,
    generate_recipe_with_gemini,
    parse_recipe_with_gemini,
    translate_recipe_with_gemini,
)
from extractor import (  # noqa: E402
    UnsupportedPlatformError,
    VideoExtractionError,
    detect_platform,
    extract_video_content,
)
from recipe_cache import AdaptedRecipeCache, GeneratedRecipeCache  # noqa: E402
from schemas import (  # noqa: E402
    AdaptRequest,
    AdaptResponse,
    ExtractRequest,
    GenerateRequest,
    HealthResponse,
    RecipeSchema,
)

# Variables de entorno leídas directamente desde os.environ (Render las inyecta sin .env físico).
GEMINI_API_KEY: str = os.getenv("GEMINI_API_KEY", "").strip()
UNSPLASH_ACCESS_KEY: str = os.getenv("UNSPLASH_ACCESS_KEY", "").strip()

generated_recipe_cache = GeneratedRecipeCache()
adapted_recipe_cache = AdaptedRecipeCache()

app = FastAPI(
    title="ChefIA Extractor API",
    description="Microservicio para extraer y traducir recetas estructuradas en español desde YouTube, Instagram, TikTok, Facebook y APIs externas.",
    version="1.1.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health", response_model=HealthResponse, tags=["Sistema"])
async def health() -> HealthResponse:
    """Verifica que el servidor esté activo."""
    return HealthResponse(status="ok")


@app.post(
    "/extract",
    response_model=RecipeSchema,
    tags=["Recetas"],
    summary="Extraer receta estructurada desde una URL de video",
)
async def extract_recipe(payload: ExtractRequest) -> RecipeSchema:
    """Recibe una URL pública de YouTube, Instagram, TikTok o Facebook y devuelve una receta en español."""
    platform = detect_platform(payload.url)
    if platform is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                "URL no soportada. Ingresa un enlace válido de YouTube, "
                "Instagram, TikTok o Facebook."
            ),
        )

    try:
        metadata = await asyncio.to_thread(extract_video_content, payload.url)
    except UnsupportedPlatformError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc
    except VideoExtractionError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc

    if not metadata.has_meaningful_text:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=(
                "No pudimos extraer suficiente texto (descripción o subtítulos) "
                "de este video para identificar una receta."
            ),
        )

    try:
        return await asyncio.to_thread(parse_recipe_with_gemini, metadata)
    except NotARecipeError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc
    except MissingApiKeyError as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=str(exc),
        ) from exc
    except AIServiceBusyError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AIParserError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc


@app.post(
    "/translate",
    response_model=RecipeSchema,
    tags=["Recetas"],
    summary="Traducir una receta existente al español manteniendo números, unidades y macros",
)
async def translate_recipe(recipe: RecipeSchema) -> RecipeSchema:
    """Recibe una receta completa en JSON y la devuelve traducida naturalmente al español."""
    try:
        return await asyncio.to_thread(translate_recipe_with_gemini, recipe)
    except MissingApiKeyError as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=str(exc),
        ) from exc
    except AIServiceBusyError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AIParserError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc


@app.post(
    "/generate",
    response_model=RecipeSchema,
    tags=["Recetas"],
    summary="Generar una receta estructurada en español con Gemini a partir de una búsqueda",
)
async def generate_recipe(payload: GenerateRequest) -> RecipeSchema:
    """Devuelve la receta desde caché persistente si existe; si no, la genera con Gemini y la guarda."""
    cached = generated_recipe_cache.get(payload.query)
    if cached is not None:
        return cached

    try:
        generated = await asyncio.to_thread(
            generate_recipe_with_gemini,
            payload.query,
            payload.pantryIngredients,
        )
    except NotARecipeError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc
    except MissingApiKeyError as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=str(exc),
        ) from exc
    except AIServiceBusyError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AIParserError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    generated_recipe_cache.put(payload.query, generated)
    return generated


@app.post(
    "/adapt",
    response_model=AdaptResponse,
    tags=["Recetas"],
    summary="Evaluar y adaptar una receta a una dieta específica con Gemini",
)
async def adapt_recipe(payload: AdaptRequest) -> AdaptResponse:
    """Evalúa si la receta es adaptable a la dieta solicitada, usando caché persistente."""
    cached = adapted_recipe_cache.get(
        recipe_id=payload.recipe.id,
        recipe_title=payload.recipe.title,
        target_diet=payload.targetDiet,
    )
    if cached is not None:
        return cached

    try:
        result = await asyncio.to_thread(
            adapt_recipe_with_gemini,
            payload.recipe,
            payload.targetDiet,
        )
    except MissingApiKeyError as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=str(exc),
        ) from exc
    except AIServiceBusyError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AIParserError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    adapted_recipe_cache.put(
        recipe_id=payload.recipe.id,
        recipe_title=payload.recipe.title,
        target_diet=payload.targetDiet,
        response=result,
    )
    return result
