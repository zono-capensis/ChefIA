from __future__ import annotations

import json
import re
import threading
import unicodedata
from pathlib import Path

from schemas import AdaptResponse, RecipeSchema

DEFAULT_CACHE_PATH = Path(__file__).resolve().parent / "cache" / "generated_recipes.json"
DEFAULT_ADAPT_CACHE_PATH = (
    Path(__file__).resolve().parent / "cache" / "adapted_recipes.json"
)


def normalize_cache_query(query: str) -> str:
    """Normalizes a Spanish/English query (lowercase, no accents, single spaces)."""
    cleaned = query.strip().lower()
    if not cleaned:
        return ""
    decomposed = unicodedata.normalize("NFKD", cleaned)
    without_accents = "".join(
        ch for ch in decomposed if not unicodedata.combining(ch)
    )
    without_punct = re.sub(r"[^a-z0-9\s]", " ", without_accents)
    return re.sub(r"\s+", " ", without_punct).strip()


class GeneratedRecipeCache:
    """Lightweight persistent JSON cache for `POST /generate` responses."""

    def __init__(self, cache_path: Path = DEFAULT_CACHE_PATH) -> None:
        self._path = cache_path
        self._lock = threading.Lock()
        self._store: dict[str, dict] = {}
        self._load_from_disk()

    def _load_from_disk(self) -> None:
        if not self._path.exists():
            return
        try:
            raw = json.loads(self._path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                self._store = {
                    str(k): v for k, v in raw.items() if isinstance(v, dict)
                }
        except (OSError, json.JSONDecodeError):
            self._store = {}

    def _save_to_disk(self) -> None:
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path = self._path.with_suffix(".json.tmp")
            tmp_path.write_text(
                json.dumps(self._store, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
            tmp_path.replace(self._path)
        except OSError:
            # En entornos efímeros o de solo lectura mantenemos el caché en memoria.
            pass

    def get(self, raw_query: str) -> RecipeSchema | None:
        key = normalize_cache_query(raw_query)
        if not key:
            return None
        with self._lock:
            cached = self._store.get(key)
            if cached is None:
                return None
            try:
                return RecipeSchema.model_validate(cached)
            except Exception:  # noqa: BLE001
                self._store.pop(key, None)
                return None

    def put(self, raw_query: str, recipe: RecipeSchema) -> None:
        key = normalize_cache_query(raw_query)
        if not key:
            return
        with self._lock:
            self._store[key] = recipe.model_dump(mode="json")
            self._save_to_disk()


class AdaptedRecipeCache:
    """Lightweight persistent JSON cache for `POST /adapt` keyed by recipe id/title + diet."""

    def __init__(self, cache_path: Path = DEFAULT_ADAPT_CACHE_PATH) -> None:
        self._path = cache_path
        self._lock = threading.Lock()
        self._store: dict[str, dict] = {}
        self._load_from_disk()

    def _load_from_disk(self) -> None:
        if not self._path.exists():
            return
        try:
            raw = json.loads(self._path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                self._store = {
                    str(k): v for k, v in raw.items() if isinstance(v, dict)
                }
        except (OSError, json.JSONDecodeError):
            self._store = {}

    def _save_to_disk(self) -> None:
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path = self._path.with_suffix(".json.tmp")
            tmp_path.write_text(
                json.dumps(self._store, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
            tmp_path.replace(self._path)
        except OSError:
            # En entornos efímeros o de solo lectura mantenemos el caché en memoria.
            pass

    @staticmethod
    def build_key(recipe_id: str, recipe_title: str, target_diet: str) -> str:
        base = recipe_id.strip() or recipe_title.strip()
        return f"{normalize_cache_query(base)}__{normalize_cache_query(target_diet)}"

    def get(
        self,
        *,
        recipe_id: str,
        recipe_title: str,
        target_diet: str,
    ) -> AdaptResponse | None:
        key = self.build_key(recipe_id, recipe_title, target_diet)
        if not key:
            return None
        with self._lock:
            cached = self._store.get(key)
            if cached is None:
                return None
            try:
                return AdaptResponse.model_validate(cached)
            except Exception:  # noqa: BLE001
                self._store.pop(key, None)
                return None

    def put(
        self,
        *,
        recipe_id: str,
        recipe_title: str,
        target_diet: str,
        response: AdaptResponse,
    ) -> None:
        key = self.build_key(recipe_id, recipe_title, target_diet)
        if not key:
            return
        with self._lock:
            self._store[key] = response.model_dump(mode="json")
            self._save_to_disk()
