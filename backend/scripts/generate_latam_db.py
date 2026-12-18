#!/usr/bin/env python3
"""
Generador incremental del catálogo semilla de 200 recetas latinoamericanas para ChefIA
(100 recetas colombianas + 100 recetas del resto de Latinoamérica).

Uso:
    cd backend
    source .venv/bin/activate
    python scripts/generate_latam_db.py

Opciones:
    --delay 2.0        Segundos de espera entre lotes (por defecto 2.0)
    --max-batches N    Límite opcional de lotes a ejecutar en esta corrida
    --model NAME       Modelo de Gemini (por defecto gemini-3.5-flash-lite)
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import unicodedata
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

from dotenv import load_dotenv
from google import genai
from google.genai import types
from pydantic import BaseModel, Field

BACKEND_DIR = Path(__file__).resolve().parent.parent
PROJECT_ROOT = BACKEND_DIR.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from schemas import (  # noqa: E402
    DietTagLiteral,
    IngredientSchema,
    NutritionInfoSchema,
    RecipeCategory,
    RecipeSchema,
    SourcePlatform,
)

OUTPUT_JSON_PATH = PROJECT_ROOT / "assets" / "recipes" / "latam_recipes.json"
DEFAULT_MODEL = "gemini-3.5-flash-lite"
RETRY_BACKOFF_SECONDS: tuple[float, ...] = (2.0, 4.0, 8.0, 16.0)

_SYSTEM_INSTRUCTION = """
Eres ChefIA, un chef especialista en gastronomía colombiana y latinoamericana.
Tu tarea es generar lotes de recetas auténticas, reales y listas para cocinar en casa, 100% en español.

Reglas estrictas para CADA receta:
1. Redacta todo en español natural y claro.
2. Usa exactamente la categoría de ChefIA que mejor encaje: "Desayunos", "Almuerzos", "Cenas",
   "Saludable" o "Postres".
3. Define "region" con el país correspondiente ("Colombia", "Perú", "México", "Argentina",
   "Uruguay", "Venezuela", "Brasil", "Chile", "Ecuador", "Costa Rica", "El Salvador",
   "Honduras", "Guatemala", "Nicaragua", "Panamá", "Cuba", "República Dominicana" o "Puerto Rico").
4. Incluye entre 6 y 10 ingredientes reales por receta. Cada ingrediente DEBE tener:
   - "amount" (> 0) y "unit" en español (taza, tazas, cda, cdas, cdta, cdtas, unidad, unidades, pizca, diente)
   - "metricAmount" (> 0) y "metricUnit" estrictamente "g" o "ml".
5. Incluye entre 4 y 7 pasos claros y detallados en "instructions" (SIN numeración al inicio del string,
   mínimo 4 pasos reales; NUNCA textos genéricos como "Make and enjoy" o "Mezcla y sirve").
6. Estima valores nutricionales realistas por porción en "nutrition" (calories, proteinG, carbsG,
   fatG, fiberG, sugarG, sodiumMg).
7. Define porciones ("servings") entre 2 y 8, y tiempos realistas ("prepTimeMinutes" y "cookTimeMinutes").
""".strip()


class GeneratedSeedRecipe(BaseModel):
    title: str = Field(..., min_length=3)
    description: str = Field(..., min_length=15)
    region: str = Field(..., min_length=2)
    category: RecipeCategory
    servings: int = Field(..., ge=1, le=24)
    prepTimeMinutes: int = Field(..., ge=0)
    cookTimeMinutes: int = Field(..., ge=0)
    totalWeightGrams: float | None = Field(default=None, ge=0)
    dietTags: list[DietTagLiteral] = Field(default_factory=list)
    ingredients: list[IngredientSchema] = Field(..., min_length=3)
    instructions: list[str] = Field(..., min_length=3)
    nutrition: NutritionInfoSchema


class RecipeBatchResponse(BaseModel):
    recipes: list[GeneratedSeedRecipe] = Field(..., min_length=1)


@dataclass(frozen=True)
class RecipeBatchPlan:
    batch_id: str
    region_label: str
    theme: str
    dishes: tuple[str, ...]
    diet_instructions: str = ""
    is_diet_extension: bool = False


# 20 lotes x 10 recetas = 200 recetas (100 Colombia + 100 resto de Latinoamérica)
BATCH_PLANS: tuple[RecipeBatchPlan, ...] = (
    # --- COLOMBIA (10 lotes = 100 recetas) ---
    RecipeBatchPlan(
        batch_id="co_01",
        region_label="Colombia",
        theme="Sopas y caldos emblemáticos de Colombia",
        dishes=(
            "Ajiaco santafereño",
            "Sancocho de gallina",
            "Sancocho de costilla de res",
            "Sancocho trifásico colombiano",
            "Mondongo antioqueño",
            "Mute santandereano",
            "Changua bogotana",
            "Caldo de costilla colombiano",
            "Cuchuco de trigo con espinazo",
            "Sopa de guandú con carne salada",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_02",
        region_label="Colombia",
        theme="Platos fuertes tradicionales colombianos",
        dishes=(
            "Bandeja paisa",
            "Sobrebarriga en salsa criolla",
            "Sobrebarriga al horno con cerveza",
            "Posta negra cartagenera",
            "Sudado de pollo colombiano",
            "Sudado de carne con papa y yuca",
            "Cazuela de mariscos del Caribe",
            "Lengua en salsa criolla",
            "Bistec a caballo colombiano",
            "Hígado encebollado al estilo colombiano",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_03",
        region_label="Colombia",
        theme="Arroces y legumbres regionales de Colombia",
        dishes=(
            "Arroz con pollo colombiano",
            "Arroz con coco y camarones",
            "Arroz atollado valluno",
            "Arroz apastelado costeño",
            "Arroz con chipi chipi",
            "Arroz de lisa barranquillero",
            "Cazuela de frijoles antioqueños",
            "Lentejas guisadas con plátano maduro",
            "Garbanzos guisados con callo",
            "Pepitoria santandereana",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_04",
        region_label="Colombia",
        theme="Desayunos típicos, arepas y tamales colombianos",
        dishes=(
            "Calentado paisa con huevo y arepa",
            "Migas de arepa con huevo y queso",
            "Arepa de choclo con queso campesino",
            "Arepa e' huevo costeña",
            "Arepa rellena de carne desmechada y hogao",
            "Arepa boyacense rellena de cuajada",
            "Arepa santandereana de maíz pelado",
            "Huevos pericos colombianos",
            "Tamal tolimense",
            "Tamal santandereano",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_05",
        region_label="Colombia",
        theme="Fritangas, amasijos y pasabocas colombianos",
        dishes=(
            "Empanadas colombianas de carne y papa",
            "Patacones crujientes con hogao",
            "Aborrajados vallunos de plátano maduro",
            "Marranitas vallunas rellenas de chicharrón",
            "Carimañolas costeñas rellenas de carne",
            "Pandebono valluno",
            "Almojábana cundiboyacense",
            "Buñuelos colombianos de queso",
            "Pan de yuca casero",
            "Deditos de queso costeños",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_06",
        region_label="Colombia",
        theme="Envueltos, asados y pescados de Colombia",
        dishes=(
            "Lechona tolimense casera",
            "Envueltos de mazorca tierna",
            "Bollos limpios con queso costeño",
            "Bollos de yuca tradicionales",
            "Carne oreada santandereana",
            "Ternera a la llanera estilo mamona",
            "Chuleta valluna apanada",
            "Trucha al ajillo de montaña",
            "Mojarra frita con arroz con coco y patacón",
            "Pargo rojo frito caribeño",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_07",
        region_label="Colombia",
        theme="Ensaladas, acompañamientos y salsas colombianas",
        dishes=(
            "Ensalada colombiana de aguacate y mango",
            "Ensalada de repollo cremoso con piña",
            "Hogao tradicional colombiano",
            "Ají casero colombiano de cilantro y cebolla",
            "Guacamole colombiano con huevo cocido",
            "Papas chorreadas con queso y hogao",
            "Yuca frita crujiente con suero costeño",
            "Plátano maduro calado con queso y bocadillo",
            "Ensalada rusa colombiana con remolacha",
            "Maicitos gratinados con pollo y tocineta",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_08",
        region_label="Colombia",
        theme="Cocina del Pacífico, Caribe y Amazonía colombiana",
        dishes=(
            "Encocado de pescado del Pacífico",
            "Tapao de pescado chocoano",
            "Arroz clavado con queso del Pacífico",
            "Cayeye costeño con queso y mantequilla",
            "Mote de queso costeño",
            "Viuda de pescado con yuca y plátano",
            "Sopa de patacón del Caribe",
            "Ceviche de camarón cartagenero en salsa rosada",
            "Pescado en salsa de lulo y cilantro",
            "Patarashca amazónica de pescado al horno",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_09",
        region_label="Colombia",
        theme="Postres típicos colombianos",
        dishes=(
            "Arroz con leche colombiano con pasas y canela",
            "Natilla antioqueña de panela",
            "Postre de natas tradicional",
            "Merengón colombiano de guanábana y fresa",
            "Brevas caladas con arequipe y queso",
            "Postre de tres leches casero",
            "Cuajada fresca con melao de panela",
            "Flan de coco colombiano",
            "Dulce de papaya verde en almíbar",
            "Torta de banano y bocadillo veleño",
        ),
    ),
    RecipeBatchPlan(
        batch_id="co_10",
        region_label="Colombia",
        theme="Bebidas tradicionales, onces y refrescos colombianos",
        dishes=(
            "Chocolate santafereño con queso doble crema",
            "Agua de panela caliente con limón",
            "Lulada valluna refrescante",
            "Cholado valluno de frutas",
            "Champús valluno de maíz y lulo",
            "Limonada de coco cartagenera",
            "Jugo de lulo en leche",
            "Jugo natural de maracuyá frío",
            "Avena fría colombiana con canela",
            "Mazamorra paisa con leche y panela",
        ),
    ),
    # --- RESTO DE LATINOAMÉRICA (10 lotes = 100 recetas) ---
    RecipeBatchPlan(
        batch_id="latam_01",
        region_label="Perú",
        theme="Clásicos de la cocina peruana",
        dishes=(
            "Ceviche clásico peruano de pescado",
            "Lomo saltado peruano",
            "Ají de gallina limeño",
            "Arroz chaufa peruano de pollo",
            "Causa limeña rellena de pollo",
            "Papa a la huancaína",
            "Seco de carne con frejoles",
            "Anticuchos peruanos a la plancha",
            "Rocoto relleno arequipeño",
            "Suspiro a la limeña",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_02",
        region_label="México",
        theme="Platos fuertes y antojitos mexicanos",
        dishes=(
            "Tacos al pastor tradicionales",
            "Enchiladas verdes de pollo con crema",
            "Chilaquiles rojos con huevo estrellado",
            "Pozole rojo de cerdo",
            "Mole poblano con pollo",
            "Cochinita pibil yucateca",
            "Chiles poblanos rellenos de queso",
            "Carnitas estilo Michoacán",
            "Quesadillas de hongos y queso Oaxaca",
            "Sopes mexicanos de frijol y chorizo",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_03",
        region_label="México",
        theme="Sopas, mariscos y postres mexicanos",
        dishes=(
            "Sopa de tortilla azteca",
            "Birria de res con consomé",
            "Tinga de pollo en salsa chipotle",
            "Aguachile verde de camarón",
            "Esquites mexicanos con epazote y queso",
            "Guacamole tradicional mexicano",
            "Enfrijoladas de queso fresco",
            "Flautas crujientes de pollo",
            "Churros caseros con cajeta",
            "Flan napolitano cremoso",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_04",
        region_label="Argentina",
        theme="Clásicos de Argentina y Uruguay",
        dishes=(
            "Asado de tira con chimichurri casero",
            "Milanesa a la napolitana con papas",
            "Empanadas argentinas de carne cortada a cuchillo",
            "Locro criollo argentino",
            "Choripán con salsa criolla fresca",
            "Matambre tiernizado a la pizza",
            "Pastel de papas argentino gratinado",
            "Ñoquis de papa caseros con salsa fileto",
            "Alfajores de maicena con dulce de leche",
            "Chivito uruguayo completo",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_05",
        region_label="Venezuela",
        theme="Recetas emblemáticas de Venezuela",
        dishes=(
            "Arepas reina pepiada",
            "Pabellón criollo venezolano",
            "Tequeños de queso blanco",
            "Cachapas de maíz tierno con queso de mano",
            "Asado negro venezolano",
            "Hallacas tradicionales venezolanas",
            "Patacón zuliano relleno de carne",
            "Pisca andina venezolana",
            "Bollos pelones en salsa de tomate",
            "Quesillo venezolano de caramelo",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_06",
        region_label="Brasil",
        theme="Recetas tradicionales de Brasil",
        dishes=(
            "Feijoada brasileña tradicional",
            "Pão de queijo brasileño",
            "Moqueca de pescado baiana",
            "Coxinha de pollo brasileña",
            "Strogonoff de pollo al estilo brasileño",
            "Picanha a la plancha con farofa crujiente",
            "Bobó de camarones cremoso",
            "Escondidinho de carne seca y yuca",
            "Brigadeiros tradicionales de chocolate",
            "Pudim brasileño de leche condensada",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_07",
        region_label="Chile",
        theme="Platos típicos de Chile",
        dishes=(
            "Pastel de choclo chileno",
            "Cazuela chilena de vacuno",
            "Empanadas chilenas de pino al horno",
            "Porotos granados con mazamorra",
            "Curanto en olla al estilo chilote",
            "Caldillo de congrio o merluza",
            "Humitas chilenas en hoja de choclo",
            "Charquicán chileno con huevo frito",
            "Sopaipillas chilenas con pebre fresco",
            "Mote con huesillo tradicional",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_08",
        region_label="Ecuador",
        theme="Gastronomía tradicional de Ecuador",
        dishes=(
            "Encebollado ecuatoriano de albacora",
            "Llapingachos con chorizo y huevo frito",
            "Seco de pollo ecuatoriano con arroz amarillo",
            "Bolón de verde relleno de queso y chicharrón",
            "Ceviche ecuatoriano de camarón",
            "Locro de papa ecuatoriano con aguacate",
            "Tigrillo zarumeño de plátano verde",
            "Hornado ecuatoriano de cerdo con mote",
            "Fritada ecuatoriana de cerdo",
            "Espumilla tradicional de guayaba",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_09",
        region_label="Centroamérica",
        theme="Clásicos de Costa Rica, El Salvador, Honduras, Guatemala, Nicaragua y Panamá",
        dishes=(
            "Gallo pinto costarricense",
            "Pupusas salvadoreñas de queso y frijol con curtido",
            "Baleadas hondureñas tradicionales",
            "Pepián de pollo guatemalteco",
            "Casado típico costarricense",
            "Vigorón nicaragüense con chicharrón y ensalada",
            "Nacatamal nicaragüense casero",
            "Sancocho panameño de gallina con culantro",
            "Sopa de caracol hondureña con leche de coco",
            "Arroz con guandú y coco panameño",
        ),
    ),
    RecipeBatchPlan(
        batch_id="latam_10",
        region_label="Caribe",
        theme="Cocina de Cuba, República Dominicana y Puerto Rico",
        dishes=(
            "Ropa vieja cubana desmechada",
            "Mofongo puertorriqueño con camarones al ajillo",
            "Arroz moros y cristianos cubano",
            "Mangú dominicano con los tres golpes",
            "Sancocho dominicano de siete carnes simplificado",
            "Arroz con gandules puertorriqueño",
            "Pollo guisado dominicano",
            "Picadillo a la habanera con aceitunas y pasas",
            "Tostones rellenos de pollo al estilo caribeño",
            "Tembleque puertorriqueño de coco",
        ),
    ),
    # --- LOTES EXTRA: DULCE Y 5 DIETAS NATIVAS ESTRICTAS (3 lotes = 30 recetas) ---
    RecipeBatchPlan(
        batch_id="diet_01",
        region_label="Latinoamérica",
        theme="Recetas Dulce nativas: Sin azúcar añadido y Keto dulces",
        diet_instructions=(
            "TODAS las recetas de este lote deben usar category='Dulce', NO llevar azúcar blanco, "
            "panela, miel ni leche condensada (usa eritritol, stevia, fruto del monje o dulzor "
            "natural de fruta según el plato), e incluir las etiquetas exactas en dietTags "
            "('sin_azucar', y además 'keto' / 'vegetariana' / 'vegana' / 'alta_proteina' cuando cumplan estrictamente)."
        ),
        is_diet_extension=True,
        dishes=(
            "Mousse keto de cacao y aguacate sin azúcar",
            "Cheesecake keto de frutos rojos sin azúcar",
            "Brownie keto de almendra y cacao sin azúcar",
            "Helado cremoso de banano y cacao sin azúcar",
            "Panqueques de avena y manzana sin azúcar añadido",
            "Trufas veganas de coco y cacao sin azúcar",
            "Flan de vainilla keto sin azúcar",
            "Galletas keto de mantequilla de maní sin azúcar",
            "Pudín vegano de chía, coco y maracuyá sin azúcar",
            "Mug cake proteico de chocolate sin azúcar",
        ),
    ),
    RecipeBatchPlan(
        batch_id="diet_02",
        region_label="Latinoamérica",
        theme="Recetas nativas Keto y Alta en proteína",
        diet_instructions=(
            "Recetas estrictas bajas en carbohidratos (keto: <=10g carbohidratos netos, sin arroz, "
            "papa, harina, maíz ni azúcar) y/o altas en proteína (>=28g proteína por porción). "
            "Usa categorías 'Desayuno', 'Almuerzo' o 'Cena' y etiqueta exactamente dietTags con "
            "'keto', 'alta_proteina', 'sin_azucar' o 'vegetariana' según corresponda estrictamente."
        ),
        is_diet_extension=True,
        dishes=(
            "Pollo al ajillo con brócoli salteado keto",
            "Salmón a la plancha con espárragos y mantequilla de limón keto",
            "Omelette alto en proteína de claras, espinaca y queso fresco",
            "Bowl keto de carne molida, aguacate y huevo pochado",
            "Pechuga rellena de espinaca y ricotta alta en proteína",
            "Camarones al ajillo con fideos de calabacín keto",
            "Ensalada alta en proteína de atún, huevo cocido y aguacate",
            "Tacos keto en hojas de lechuga con carne desmechada",
            "Bowl alto en proteína de pollo a la plancha, quinua y garbanzos",
            "Filete de merluza al horno con puré de coliflor keto",
        ),
    ),
    RecipeBatchPlan(
        batch_id="diet_03",
        region_label="Latinoamérica",
        theme="Recetas nativas Vegetarianas y Veganas",
        diet_instructions=(
            "Recetas estrictamente vegetarianas o 100% veganas (las veganas NO deben llevar lácteos, "
            "huevos, miel ni carnes). Usa categorías 'Desayuno', 'Almuerzo' o 'Cena' y etiqueta "
            "exactamente dietTags con 'vegetariana', 'vegana', 'sin_azucar' o 'alta_proteina' según corresponda."
        ),
        is_diet_extension=True,
        dishes=(
            "Curry vegano cremoso de garbanzos, leche de coco y espinaca",
            "Tacos veganos de lentejas especiadas y aguacate",
            "Bowl vegano de tofu crujiente con verduras al wok",
            "Ceviche vegano de champiñones, mango y limón",
            "Estofado vegano de frijoles negros con plátano maduro",
            "Risotto vegetariano cremoso de champiñones y parmesano",
            "Lasaña vegetariana de berenjena, tomate y ricotta",
            "Hamburguesas veganas caseras de lentejas y avena",
            "Shakshuka vegetariana de tomate especiado y huevos",
            "Ensalada tibia vegana de quinua, garbanzos crujientes y tahini",
        ),
    ),
)

_GENERIC_BAD_PHRASES = {
    "make and enjoy",
    "cook and enjoy",
    "haz y disfruta",
    "prepara y disfruta",
    "mezcla y sirve",
}


def normalize_key(text: str) -> str:
    lower = text.strip().lower()
    decomposed = unicodedata.normalize("NFKD", lower)
    no_accents = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9\s]", " ", no_accents)).strip()


def slugify(text: str) -> str:
    norm = normalize_key(text)
    return re.sub(r"\s+", "_", norm)[:42] or "receta"


def is_retryable_error(exc: Exception) -> bool:
    for attr in ("code", "status_code"):
        if getattr(exc, attr, None) in (429, 503):
            return True
    response = getattr(exc, "response", None)
    if response is not None and getattr(response, "status_code", None) in (429, 503):
        return True
    upper = str(exc).upper()
    return any(
        token in upper
        for token in (
            "429",
            "503",
            "RESOURCE_EXHAUSTED",
            "UNAVAILABLE",
            "OVERLOADED",
            "RATE LIMIT",
        )
    )


def validate_seed_recipe(item: GeneratedSeedRecipe) -> bool:
    if len(item.title.strip()) < 3:
        return False
    if len(item.ingredients) < 3:
        return False
    clean_steps = [s.strip() for s in item.instructions if len(s.strip()) >= 10]
    if len(clean_steps) < 3:
        return False
    joined = normalize_key(" ".join(clean_steps))
    if len(joined) < 40 or joined in _GENERIC_BAD_PHRASES:
        return False
    return True


def load_existing_recipes(path: Path) -> list[dict]:
    if not path.exists():
        return []
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(raw, list):
            return [entry for entry in raw if isinstance(entry, dict)]
    except (OSError, json.JSONDecodeError):
        pass
    return []


def save_recipes_atomic(path: Path, recipes: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_suffix(".json.tmp")
    tmp_path.write_text(
        json.dumps(recipes, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    tmp_path.replace(path)


def generate_batch(
    *,
    client: genai.Client,
    model_name: str,
    plan: RecipeBatchPlan,
    pending_dishes: list[str],
) -> list[GeneratedSeedRecipe]:
    dishes_bulleted = "\n".join(f"- {dish}" for dish in pending_dishes)
    extra_diet_rules = (
        f"\nReglas dietéticas estrictas del lote: {plan.diet_instructions}\n"
        if plan.diet_instructions
        else ""
    )
    prompt = (
        f"Genera exactamente {len(pending_dishes)} recetas auténticas en español para el lote "
        f"'{plan.theme}' (región principal: {plan.region_label}).{extra_diet_rules}\n"
        f"Platos exactos a generar:\n{dishes_bulleted}\n\n"
        "Asegúrate de devolver cada receta completa con ingredientes en tazas/cdas/unidades y g/ml, "
        "totalWeightGrams estimado, dietTags estrictas que realmente cumpla, mínimo 4 pasos reales "
        "y detallados, y tabla nutricional estimada por porción."
    )

    for attempt in range(1 + len(RETRY_BACKOFF_SECONDS)):
        try:
            response = client.models.generate_content(
                model=model_name,
                contents=prompt,
                config=types.GenerateContentConfig(
                    system_instruction=_SYSTEM_INSTRUCTION,
                    response_mime_type="application/json",
                    response_schema=RecipeBatchResponse,
                    temperature=0.3,
                ),
            )
            parsed = getattr(response, "parsed", None)
            if isinstance(parsed, RecipeBatchResponse):
                return parsed.recipes
            raw_text = (getattr(response, "text", None) or "").strip()
            if not raw_text:
                raise RuntimeError("Respuesta vacía de Gemini.")
            return RecipeBatchResponse.model_validate_json(raw_text).recipes
        except Exception as exc:  # noqa: BLE001
            if is_retryable_error(exc) and attempt < len(RETRY_BACKOFF_SECONDS):
                delay = RETRY_BACKOFF_SECONDS[attempt]
                print(
                    f"  [Reintento {attempt + 1}/{len(RETRY_BACKOFF_SECONDS)}] "
                    f"Error temporal ({exc}); esperando {delay:.0f}s...",
                    flush=True,
                )
                time.sleep(delay)
                continue
            raise

    return []


def to_flutter_recipe_dict(
    item: GeneratedSeedRecipe,
    *,
    batch_id: str,
    fallback_region: str,
) -> dict:
    region = item.region.strip() or fallback_region
    recipe_id = f"latam_{batch_id}_{slugify(item.title)}"
    clean_steps = [
        re.sub(r"^\d+[.)]\s*", "", step.strip())
        for step in item.instructions
        if step.strip()
    ]
    estimated_weight = item.totalWeightGrams
    if not estimated_weight or estimated_weight <= 0:
        estimated_weight = round(
            sum(ing.metricAmount for ing in item.ingredients if ing.metricAmount > 0),
            1,
        ) or None

    schema = RecipeSchema(
        id=recipe_id,
        title=item.title.strip(),
        description=item.description.strip(),
        imageUrl="",
        sourceUrl="",
        sourcePlatform=SourcePlatform.api,
        servings=item.servings,
        prepTimeMinutes=item.prepTimeMinutes,
        cookTimeMinutes=item.cookTimeMinutes,
        category=item.category,
        region=region,
        totalWeightGrams=estimated_weight,
        dietTags=list(dict.fromkeys(item.dietTags)),
        ingredients=item.ingredients,
        instructions=clean_steps,
        nutrition=item.nutrition,
    )
    return schema.model_dump(mode="json")


_NON_VEGETARIAN_KEYWORDS = (
    "pollo", "gallina", "carne", "res", "cerdo", "lomo", "costilla", "chicharron",
    "tocineta", "tocino", "jamon", "salchicha", "chorizo", "morcilla", "pescado",
    "mojarra", "pargo", "trucha", "salmon", "atun", "merluza", "albacora", "congrio",
    "camaron", "marisco", "calamar", "pulpo", "langostino", "caracol", "lisa",
    "chipi", "callo", "mondongo", "lengua", "higado", "corazon", "espinazo",
    "sobrebarriga", "posta", "ternera", "picanha", "matambre", "chivo", "gelatina",
    "manteca de cerdo", "caldo de pollo", "caldo de res", "caldo de carne",
)

_ANIMAL_DERIVED_KEYWORDS = (
    "leche", "queso", "yogur", "mantequilla", "crema de leche", "nata", "suero",
    "cuajada", "ricotta", "parmesano", "mozzarella", "huevo", "clara", "yema",
    "miel", "arequipe", "dulce de leche", "cajeta", "leche condensada", "mayonesa",
)

_ADDED_SUGAR_KEYWORDS = (
    "azucar", "panela", "miel", "arequipe", "dulce de leche", "cajeta",
    "leche condensada", "bocadillo", "almibar", "caramelo", "sirope", "mermelada",
)

_HIGH_CARB_KEYWORDS = (
    "arroz", "pasta", "fideos", "espagueti", "papa", "patata", "yuca", "platano",
    "banano", "maiz", "mazorca", "choclo", "harina de trigo", "harina de maiz",
    "pan", "tortilla", "avena", "quinua", "quinoa", "frijol", "lenteja", "garbanzo",
    "gandul", "guandu", "poroto", "mote", "azucar", "panela", "almidon", "maicena",
)


def enrich_existing_recipes(recipes: list[dict]) -> int:
    """Auto-tags existing recipes conservatively with dietTags and totalWeightGrams."""
    updated_count = 0
    for recipe in recipes:
        changed = False
        ingredients = recipe.get("ingredients") or []
        nutrition = recipe.get("nutrition") or {}

        # 1. Populate totalWeightGrams if missing.
        if not recipe.get("totalWeightGrams"):
            metric_sum = sum(
                float(ing.get("metricAmount", 0) or 0)
                for ing in ingredients
                if isinstance(ing, dict)
            )
            if metric_sum >= 20:
                recipe["totalWeightGrams"] = round(metric_sum, 1)
                changed = True

        # 2. Conservative diet auto-tagging (preserve any explicit tags already present).
        existing_tags = list(recipe.get("dietTags") or [])
        ing_text = " ".join(
            normalize_key(str(ing.get("name", "")))
            for ing in ingredients
            if isinstance(ing, dict)
        )
        title_text = normalize_key(str(recipe.get("title", "")))
        combined_text = f"{title_text} {ing_text}"

        has_meat = any(kw in combined_text for kw in _NON_VEGETARIAN_KEYWORDS)
        has_dairy_egg = any(
            kw in combined_text and "leche de coco" not in combined_text and "bebida vegetal" not in combined_text
            for kw in _ANIMAL_DERIVED_KEYWORDS
        )
        # Re-check dairy/egg per individual ingredient so "leche de coco" doesn't hide real milk/cheese/eggs
        if not has_dairy_egg:
            for ing in ingredients:
                if not isinstance(ing, dict):
                    continue
                n = normalize_key(str(ing.get("name", "")))
                if "coco" in n or "almendra" in n or "vegetal" in n or "soya" in n:
                    continue
                if any(kw in n for kw in _ANIMAL_DERIVED_KEYWORDS):
                    has_dairy_egg = True
                    break

        has_added_sugar = any(kw in ing_text for kw in _ADDED_SUGAR_KEYWORDS)
        has_high_carb = any(kw in ing_text for kw in _HIGH_CARB_KEYWORDS)

        protein_g = float(nutrition.get("proteinG", 0) or 0)
        carbs_g = float(nutrition.get("carbsG", 0) or 0)
        fiber_g = float(nutrition.get("fiberG", 0) or 0)
        sugar_g = float(nutrition.get("sugarG", 0) or 0)
        net_carbs = max(0.0, carbs_g - fiber_g)

        inferred: list[str] = list(existing_tags)
        if protein_g >= 25.0 and "alta_proteina" not in inferred:
            inferred.append("alta_proteina")
        if not has_meat and "vegetariana" not in inferred:
            inferred.append("vegetariana")
        if not has_meat and not has_dairy_egg and "vegana" not in inferred:
            inferred.append("vegana")
        if not has_added_sugar and sugar_g <= 5.0 and "sin_azucar" not in inferred:
            inferred.append("sin_azucar")
        if not has_high_carb and net_carbs <= 10.0 and carbs_g <= 14.0 and "keto" not in inferred:
            inferred.append("keto")

        deduped = list(dict.fromkeys(inferred))
        if deduped != existing_tags:
            recipe["dietTags"] = deduped
            changed = True

        if changed:
            updated_count += 1

    return updated_count


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Genera el catálogo de 200 recetas (100 Colombia + 100 Latam) con Gemini."
    )
    parser.add_argument(
        "--delay",
        type=float,
        default=2.0,
        help="Segundos de pausa entre lotes (por defecto 2.0).",
    )
    parser.add_argument(
        "--max-batches",
        type=int,
        default=0,
        help="Opcional: máximo de lotes nuevos a ejecutar (0 = todos).",
    )
    parser.add_argument(
        "--model",
        type=str,
        default="",
        help="Modelo Gemini a utilizar (por defecto GEMINI_GENERATE_MODEL o gemini-3.5-flash-lite).",
    )
    parser.add_argument(
        "--diets-only",
        action="store_true",
        help="Ejecuta solo los lotes extra de Dulce y 5 dietas nativas + auto-etiquetado del catálogo existente.",
    )
    args = parser.parse_args()

    load_dotenv(dotenv_path=BACKEND_DIR / ".env")
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        print(
            "ERROR: Falta GEMINI_API_KEY en backend/.env.",
            file=sys.stderr,
        )
        return 1

    model_name = (
        args.model.strip()
        or os.getenv("GEMINI_GENERATE_MODEL", "").strip()
        or DEFAULT_MODEL
    )

    recipes = load_existing_recipes(OUTPUT_JSON_PATH)
    enriched_count = enrich_existing_recipes(recipes)
    if enriched_count > 0:
        save_recipes_atomic(OUTPUT_JSON_PATH, recipes)
        print(
            f"Auto-etiquetadas {enriched_count} recetas existentes con dietTags y totalWeightGrams.",
            flush=True,
        )

    seen_titles = {
        normalize_key(str(r.get("title", "")))
        for r in recipes
        if r.get("title")
    }
    seen_ids = {str(r.get("id", "")) for r in recipes if r.get("id")}

    active_plans = tuple(
        plan
        for plan in BATCH_PLANS
        if (not args.diets_only or plan.is_diet_extension)
    )
    target_total = sum(len(plan.dishes) for plan in BATCH_PLANS)

    print(
        f"Iniciando generación con modelo '{model_name}'. "
        f"Recetas ya guardadas en {OUTPUT_JSON_PATH.relative_to(PROJECT_ROOT)}: {len(recipes)}/{target_total}",
        flush=True,
    )

    client = genai.Client(api_key=api_key)
    batches_executed = 0
    total_batches = len(active_plans)

    for idx, plan in enumerate(active_plans, start=1):
        # Determine which dishes in this batch are still missing.
        pending_dishes = [
            dish for dish in plan.dishes if normalize_key(dish) not in seen_titles
        ]
        # Also skip if batch already contributed >= len(plan.dishes) recipes (resumable even if titles slightly varied).
        existing_from_batch = sum(
            1
            for r in recipes
            if str(r.get("id", "")).startswith(f"latam_{plan.batch_id}_")
        )
        if not pending_dishes or existing_from_batch >= len(plan.dishes):
            print(
                f"[Lote {idx}/{total_batches}] {plan.batch_id} ya completo "
                f"({existing_from_batch}/{len(plan.dishes)}) — omitido.",
                flush=True,
            )
            continue

        if args.max_batches > 0 and batches_executed >= args.max_batches:
            print(
                f"Límite --max-batches={args.max_batches} alcanzado. "
                f"Progreso guardado: {len(recipes)} recetas.",
                flush=True,
            )
            break

        print(
            f"[Lote {idx}/{total_batches}] Generando {len(pending_dishes)} recetas "
            f"({plan.region_label} · {plan.theme})...",
            flush=True,
        )

        try:
            generated = generate_batch(
                client=client,
                model_name=model_name,
                plan=plan,
                pending_dishes=pending_dishes,
            )
        except Exception as exc:  # noqa: BLE001
            print(
                f"  ERROR en lote {plan.batch_id}: {exc}. "
                f"Progreso previo conservado ({len(recipes)} recetas).",
                file=sys.stderr,
                flush=True,
            )
            return 1

        added_in_batch = 0
        for item in generated:
            if not validate_seed_recipe(item):
                continue
            title_key = normalize_key(item.title)
            if not title_key or title_key in seen_titles:
                continue

            recipe_dict = to_flutter_recipe_dict(
                item,
                batch_id=plan.batch_id,
                fallback_region=plan.region_label,
            )
            if recipe_dict["id"] in seen_ids:
                continue

            recipes.append(recipe_dict)
            seen_titles.add(title_key)
            seen_ids.add(recipe_dict["id"])
            added_in_batch += 1

        save_recipes_atomic(OUTPUT_JSON_PATH, recipes)
        batches_executed += 1
        print(
            f"  +{added_in_batch} recetas válidas guardadas. Total acumulado: {len(recipes)}/200",
            flush=True,
        )

        if idx < total_batches and args.delay > 0:
            time.sleep(args.delay)

    print(
        f"\nFinalizado. Total en {OUTPUT_JSON_PATH.relative_to(PROJECT_ROOT)}: "
        f"{len(recipes)} recetas ({batches_executed} lotes ejecutados en esta corrida).",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
