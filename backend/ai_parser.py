from __future__ import annotations

import os
import re
import uuid

from google import genai
from google.genai import types

from extractor import ExtractedVideoMetadata
from schemas import GeminiRecipeExtraction, RecipeSchema

DEFAULT_GEMINI_MODEL = "gemini-3.5-flash-lite"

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


class MissingApiKeyError(Exception):
    """Raised when GEMINI_API_KEY is missing from the environment."""


class NotARecipeError(Exception):
    """Raised when the extracted video does not contain a clear culinary recipe."""


class AIParserError(Exception):
    """Raised when Gemini fails to return a valid structured response."""


def parse_recipe_with_gemini(metadata: ExtractedVideoMetadata) -> RecipeSchema:
    """Uses Gemini API (`google-genai`) with structured JSON output to build a RecipeSchema."""
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise MissingApiKeyError(
            "Falta configurar GEMINI_API_KEY en el archivo backend/.env."
        )

    model_name = os.getenv("GEMINI_MODEL", DEFAULT_GEMINI_MODEL).strip() or DEFAULT_GEMINI_MODEL
    prompt = _build_user_prompt(metadata)

    try:
        client = genai.Client(api_key=api_key)
        response = client.models.generate_content(
            model=model_name,
            contents=prompt,
            config=types.GenerateContentConfig(
                system_instruction=_SYSTEM_INSTRUCTION,
                response_mime_type="application/json",
                response_schema=GeminiRecipeExtraction,
                temperature=0.2,
            ),
        )
    except Exception as exc:  # noqa: BLE001
        raise AIParserError(
            f"No pudimos procesar la receta con Gemini en este momento: {exc}"
        ) from exc

    extraction = _parse_gemini_response(response)

    if not extraction.isRecipe:
        reason = (extraction.reason or "").strip()
        raise NotARecipeError(
            reason
            or "No detectamos una receta de cocina clara en este video. Prueba con otro enlace."
        )

    if not extraction.title.strip() or not extraction.ingredients or not extraction.instructions:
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


def _parse_gemini_response(response: types.GenerateContentResponse) -> GeminiRecipeExtraction:
    parsed = getattr(response, "parsed", None)
    if isinstance(parsed, GeminiRecipeExtraction):
        return parsed

    raw_text = (getattr(response, "text", None) or "").strip()
    if not raw_text:
        raise AIParserError("Gemini devolvió una respuesta vacía.")

    try:
        return GeminiRecipeExtraction.model_validate_json(raw_text)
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
        lang_note = f" ({metadata.transcript_language})" if metadata.transcript_language else ""
        sections.append(f"Subtítulos / transcripción{lang_note}:\n{metadata.transcript}")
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
