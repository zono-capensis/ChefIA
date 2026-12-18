from __future__ import annotations

import asyncio
import json
import os
from collections.abc import AsyncIterator
from pathlib import Path
from typing import Any

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse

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
    extract_recipe_tiered,
    generate_recipe_with_gemini,
    translate_recipe_with_gemini,
)
from extractor import (  # noqa: E402
    UnsupportedPlatformError,
    VideoExtractionError,
    detect_platform,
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


def _map_import_exception(exc: Exception) -> tuple[int, str]:
    if isinstance(exc, UnsupportedPlatformError):
        return status.HTTP_400_BAD_REQUEST, str(exc)
    if isinstance(exc, (VideoExtractionError, NotARecipeError)):
        return status.HTTP_422_UNPROCESSABLE_ENTITY, str(exc)
    if isinstance(exc, MissingApiKeyError):
        return status.HTTP_500_INTERNAL_SERVER_ERROR, str(exc)
    if isinstance(exc, AIServiceBusyError):
        return status.HTTP_503_SERVICE_UNAVAILABLE, str(exc)
    if isinstance(exc, AIParserError):
        return status.HTTP_502_BAD_GATEWAY, str(exc)
    return (
        status.HTTP_500_INTERNAL_SERVER_ERROR,
        "Ocurrió un error inesperado al importar la receta. "
        "Puedes intentarlo de nuevo o pegar la descripción manualmente.",
    )


async def _run_tiered_import(payload: ExtractRequest) -> RecipeSchema:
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
        return await asyncio.to_thread(extract_recipe_tiered, payload.url)
    except Exception as exc:  # noqa: BLE001
        code, detail = _map_import_exception(exc)
        raise HTTPException(status_code=code, detail=detail) from exc


@app.post(
    "/extract",
    response_model=RecipeSchema,
    tags=["Recetas"],
    summary="Extraer receta estructurada desde una URL de video",
)
async def extract_recipe(payload: ExtractRequest) -> RecipeSchema:
    """Recibe una URL pública de YouTube, Instagram, TikTok o Facebook y devuelve una receta en español."""
    return await _run_tiered_import(payload)


@app.post(
    "/import",
    response_model=RecipeSchema,
    tags=["Recetas"],
    summary="Importar receta estructurada desde una URL de video (alias compatible)",
)
async def import_recipe(payload: ExtractRequest) -> RecipeSchema:
    """Endpoint compatible con clientes anteriores; ejecuta el flujo por niveles con early return."""
    return await _run_tiered_import(payload)


@app.post(
    "/import-stream",
    tags=["Recetas"],
    summary="Importar receta con progreso en tiempo real (NDJSON)",
)
async def import_recipe_stream(payload: ExtractRequest) -> StreamingResponse:
    """Emite eventos NDJSON línea por línea con etapa, progreso (0.0-1.0), ETA y receta final."""
    platform = detect_platform(payload.url)
    if platform is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                "URL no soportada. Ingresa un enlace válido de YouTube, "
                "Instagram, TikTok o Facebook."
            ),
        )

    async def event_generator() -> AsyncIterator[str]:
        loop = asyncio.get_running_loop()
        queue: asyncio.Queue[dict[str, Any] | None] = asyncio.Queue()

        def emit(event: dict[str, Any]) -> None:
            loop.call_soon_threadsafe(queue.put_nowait, event)

        def worker() -> None:
            try:
                recipe = extract_recipe_tiered(payload.url, on_progress=emit)
                emit(
                    {
                        "stage": "done",
                        "progress": 1.0,
                        "eta_seconds": 0,
                        "message": "¡Receta lista!",
                        "recipe": recipe.model_dump(mode="json"),
                    }
                )
            except Exception as exc:  # noqa: BLE001
                code, detail = _map_import_exception(exc)
                emit(
                    {
                        "stage": "error",
                        "progress": 1.0,
                        "eta_seconds": 0,
                        "status_code": code,
                        "message": detail,
                    }
                )
            finally:
                loop.call_soon_threadsafe(queue.put_nowait, None)

        worker_task = asyncio.create_task(asyncio.to_thread(worker))
        try:
            while True:
                event = await queue.get()
                if event is None:
                    break
                yield f"{json.dumps(event, ensure_ascii=False)}\n"
        finally:
            await worker_task

    return StreamingResponse(
        event_generator(),
        media_type="application/x-ndjson",
        headers={
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )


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
