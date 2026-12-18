#!/usr/bin/env python3
"""
Puebla progresivamente `imageUrl`, `imageAuthor` e `imageAuthorUrl` en
`assets/recipes/latam_recipes.json` usando la API oficial de Unsplash
(hotlinking `urls.regular`, disparando `download_location` y caché local).

Uso:
    cd backend
    source .venv/bin/activate
    python scripts/populate_unsplash_images.py --limit 40 --delay 1.5
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import unicodedata
from pathlib import Path

from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parent.parent
PROJECT_ROOT = BACKEND_DIR.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from services.unsplash import (  # noqa: E402
    UnsplashRateLimitError,
    fetch_unsplash_photo,
)

CATALOG_JSON_PATH = PROJECT_ROOT / "assets" / "recipes" / "latam_recipes.json"

_SPANISH_FOOD_HINTS: tuple[tuple[str, str], ...] = (
    ("ajiaco", "chicken potato soup"),
    ("sancocho", "latin chicken stew soup"),
    ("mondongo", "beef soup bowl"),
    ("changua", "poached egg milk soup"),
    ("caldo", "beef soup broth"),
    ("sopa", "homemade soup bowl"),
    ("bandeja paisa", "latin rice beans steak plate"),
    ("sobrebarriga", "braised beef stew"),
    ("posta negra", "braised beef roast"),
    ("sudado de pollo", "braised chicken potato stew"),
    ("sudado de carne", "beef potato stew"),
    ("cazuela de mariscos", "seafood stew bowl"),
    ("ceviche", "ceviche seafood lime"),
    ("empanada", "empanadas baked"),
    ("arepa", "corn arepa grilled"),
    ("patacon", "fried plantain tostones"),
    ("tostones", "fried plantain tostones"),
    ("pandebono", "cheese bread rolls"),
    ("almojabana", "cheese bread bun"),
    ("bunuelo", "fried dough cheese fritters"),
    ("tamal", "tamales wrapped corn"),
    ("lechona", "roast pork rice"),
    ("arroz con pollo", "chicken yellow rice"),
    ("arroz con coco", "coconut rice shrimp"),
    ("arroz chaufa", "chicken fried rice wok"),
    ("arroz con leche", "rice pudding cinnamon"),
    ("arroz", "rice dish plate"),
    ("tacos", "tacos mexican food"),
    ("enchilada", "chicken enchiladas"),
    ("chilaquiles", "chilaquiles eggs"),
    ("pozole", "mexican red soup pozole"),
    ("mole", "chicken mole sauce"),
    ("guacamole", "guacamole avocado bowl"),
    ("milanesa", "breaded steak cutlet"),
    ("asado", "grilled steak bbq"),
    ("feijoada", "brazilian black bean stew"),
    ("pao de queijo", "brazilian cheese bread"),
    ("moqueca", "brazilian fish stew"),
    ("pupusa", "stuffed corn tortilla"),
    ("mofongo", "mashed plantain shrimp"),
    ("ropa vieja", "shredded beef stew"),
    ("lomo saltado", "beef stir fry fries"),
    ("aji de gallina", "creamy shredded chicken"),
    ("cheesecake", "berry cheesecake dessert"),
    ("brownie", "chocolate brownie"),
    ("mousse", "chocolate mousse dessert"),
    ("helado", "chocolate banana ice cream"),
    ("panqueques", "pancakes stack breakfast"),
    ("flan", "caramel flan custard"),
    ("galletas", "peanut butter cookies"),
    ("trufas", "chocolate coconut truffles"),
    ("pudin", "chia pudding fruit"),
    ("torta", "homemade cake slice"),
    ("natilla", "caramel custard dessert"),
    ("merengon", "meringue cream berries"),
    ("tres leches", "tres leches cake"),
    ("churros", "churros caramel"),
    ("alfajor", "dulce de leche cookies"),
    ("chocolate", "hot chocolate cup"),
    ("limonada", "coconut limeade drink"),
    ("jugo", "fresh tropical fruit juice"),
    ("avena", "oatmeal cinnamon drink"),
    ("salmon", "grilled salmon asparagus"),
    ("camaron", "garlic shrimp skillet"),
    ("pescado", "grilled fish fillet"),
    ("mojarra", "fried whole fish"),
    ("trucha", "grilled trout garlic"),
    ("merluza", "baked white fish"),
    ("atun", "tuna avocado salad"),
    ("pollo", "grilled chicken dish"),
    ("carne", "grilled beef dish"),
    ("cerdo", "roast pork dish"),
    ("tofu", "crispy tofu stir fry"),
    ("garbanzo", "chickpea curry bowl"),
    ("lenteja", "lentil stew dish"),
    ("frijol", "black beans rice bowl"),
    ("risotto", "mushroom risotto bowl"),
    ("lasana", "eggplant lasagna baked"),
    ("shakshuka", "shakshuka poached eggs"),
    ("omelette", "spinach cheese omelette"),
    ("huevo", "eggs breakfast plate"),
    ("ensalada", "fresh healthy salad bowl"),
    ("hamburguesa", "veggie burger plate"),
)


def _normalize(text: str) -> str:
    lower = text.strip().lower()
    decomposed = unicodedata.normalize("NFKD", lower)
    no_accents = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9\s]", " ", no_accents)).strip()


def build_unsplash_query(recipe: dict) -> str:
    """Produces a concise English culinary query for Unsplash from a Spanish recipe dict."""
    norm_title = _normalize(str(recipe.get("title") or ""))
    for spanish_key, english_query in _SPANISH_FOOD_HINTS:
        if spanish_key in norm_title:
            return english_query

    category = _normalize(str(recipe.get("category") or ""))
    if category in ("dulce", "postres"):
        return "homemade dessert cake food"
    if category in ("desayuno", "desayunos"):
        return "healthy breakfast plate food"
    if category == "saludable":
        return "healthy salad bowl food"
    return "latin american homemade food dish"


def save_atomic(path: Path, recipes: list[dict]) -> None:
    tmp_path = path.with_suffix(".json.tmp")
    tmp_path.write_text(
        json.dumps(recipes, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    tmp_path.replace(path)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Puebla fotos de Unsplash con atribución en assets/recipes/latam_recipes.json."
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=40,
        help="Máximo de recetas a poblar en esta ejecución (por defecto 40 para respetar límite Demo 50/hora).",
    )
    parser.add_argument(
        "--delay",
        type=float,
        default=1.2,
        help="Pausa en segundos entre consultas nuevas a Unsplash (por defecto 1.2s).",
    )
    args = parser.parse_args()

    load_dotenv(dotenv_path=BACKEND_DIR / ".env")
    access_key = os.getenv("UNSPLASH_ACCESS_KEY", "").strip()
    if not access_key:
        print(
            "ERROR: Falta UNSPLASH_ACCESS_KEY en backend/.env.",
            file=sys.stderr,
        )
        return 1

    if not CATALOG_JSON_PATH.exists():
        print(
            f"ERROR: No existe {CATALOG_JSON_PATH}.",
            file=sys.stderr,
        )
        return 1

    recipes = json.loads(CATALOG_JSON_PATH.read_text(encoding="utf-8"))
    if not isinstance(recipes, list):
        print("ERROR: Formato JSON inválido en latam_recipes.json.", file=sys.stderr)
        return 1

    already_with_image = sum(
        1 for r in recipes if isinstance(r, dict) and str(r.get("imageUrl") or "").strip()
    )
    pending_total = len(recipes) - already_with_image
    print(
        f"Catálogo: {len(recipes)} recetas ({already_with_image} con imagen, {pending_total} pendientes). "
        f"Límite de esta tanda: {args.limit}.",
        flush=True,
    )

    processed = 0
    populated = 0

    for idx, recipe in enumerate(recipes, start=1):
        if processed >= args.limit:
            print(f"Límite --limit={args.limit} alcanzado. Puedes re-ejecutar luego para continuar.", flush=True)
            break

        if not isinstance(recipe, dict):
            continue
        if str(recipe.get("imageUrl") or "").strip():
            continue

        title = str(recipe.get("title") or "").strip()
        query = build_unsplash_query(recipe)
        print(f"[{processed + 1}/{min(args.limit, pending_total)}] {title} -> '{query}'", flush=True)

        try:
            photo = fetch_unsplash_photo(
                query,
                access_key=access_key,
                raise_on_rate_limit=True,
            )
        except UnsplashRateLimitError as exc:
            print(
                f"  AVISO: {exc} Progreso guardado ({populated} fotos nuevas agregadas).",
                flush=True,
            )
            break

        processed += 1
        if photo is not None:
            recipe["imageUrl"] = photo.imageUrl
            recipe["imageAuthor"] = photo.imageAuthor
            recipe["imageAuthorUrl"] = photo.imageAuthorUrl
            save_atomic(CATALOG_JSON_PATH, recipes)
            populated += 1
            print(f"  OK: Foto por {photo.imageAuthor}", flush=True)
        else:
            print("  Sin resultado en Unsplash para esta consulta.", flush=True)

        if args.delay > 0 and processed < args.limit:
            time.sleep(args.delay)

    total_with_images = sum(
        1 for r in recipes if isinstance(r, dict) and str(r.get("imageUrl") or "").strip()
    )
    print(
        f"\nFinalizado: +{populated} fotos nuevas. Total con imagen: {total_with_images}/{len(recipes)}.",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
