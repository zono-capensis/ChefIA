from __future__ import annotations

import json
import os
import re
import threading
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import asdict, dataclass
from pathlib import Path

_UNSPLASH_SEARCH_URL = "https://api.unsplash.com/search/photos"
_UTM_PARAMS = {
    "utm_source": "ChefIA",
    "utm_medium": "referral",
}
DEFAULT_UNSPLASH_CACHE_PATH = (
    Path(__file__).resolve().parent.parent / "cache" / "unsplash_cache.json"
)


class UnsplashRateLimitError(Exception):
    """Raised when Unsplash Demo/Production hourly rate limit is exhausted."""


@dataclass(frozen=True)
class UnsplashPhoto:
    imageUrl: str
    imageAuthor: str
    imageAuthorUrl: str


def _normalize_query_key(query: str) -> str:
    lower = query.strip().lower()
    decomposed = unicodedata.normalize("NFKD", lower)
    no_accents = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9\s]", " ", no_accents)).strip()


def _append_utm_referral(raw_url: str) -> str:
    cleaned = raw_url.strip()
    if not cleaned:
        return "https://unsplash.com/?utm_source=ChefIA&utm_medium=referral"
    parsed = urllib.parse.urlparse(cleaned)
    query_dict = dict(urllib.parse.parse_qsl(parsed.query, keep_blank_values=True))
    query_dict.update(_UTM_PARAMS)
    updated_query = urllib.parse.urlencode(query_dict)
    return urllib.parse.urlunparse(parsed._replace(query=updated_query))


class UnsplashCache:
    """Thread-safe persistent JSON cache for Unsplash search results."""

    def __init__(self, cache_path: Path = DEFAULT_UNSPLASH_CACHE_PATH) -> None:
        self._path = cache_path
        self._lock = threading.Lock()
        self._store: dict[str, dict | None] = {}
        self._load()

    def _load(self) -> None:
        if not self._path.exists():
            return
        try:
            raw = json.loads(self._path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                self._store = {str(k): v for k, v in raw.items()}
        except (OSError, json.JSONDecodeError):
            self._store = {}

    def _save(self) -> None:
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path = self._path.with_suffix(".json.tmp")
            tmp_path.write_text(
                json.dumps(self._store, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
            tmp_path.replace(self._path)
        except OSError:
            # Si el disco no permite escritura, conservamos el caché en memoria.
            pass

    def has_key(self, query: str) -> bool:
        key = _normalize_query_key(query)
        with self._lock:
            return key in self._store

    def get(self, query: str) -> UnsplashPhoto | None:
        key = _normalize_query_key(query)
        if not key:
            return None
        with self._lock:
            entry = self._store.get(key)
            if not isinstance(entry, dict):
                return None
            url = str(entry.get("imageUrl") or "").strip()
            author = str(entry.get("imageAuthor") or "").strip()
            author_url = str(entry.get("imageAuthorUrl") or "").strip()
            if not url:
                return None
            return UnsplashPhoto(
                imageUrl=url,
                imageAuthor=author,
                imageAuthorUrl=author_url,
            )

    def put(self, query: str, photo: UnsplashPhoto | None) -> None:
        key = _normalize_query_key(query)
        if not key:
            return
        with self._lock:
            self._store[key] = asdict(photo) if photo is not None else None
            self._save()


_default_cache = UnsplashCache()


def _trigger_download_location(
    download_location: str,
    access_key: str,
) -> None:
    """Fires a silent GET to Unsplash's `download_location` endpoint as required for production."""
    url = download_location.strip()
    if not url:
        return
    try:
        req = urllib.request.Request(
            url,
            headers={
                "Authorization": f"Client-ID {access_key}",
                "Accept-Version": "v1",
                "User-Agent": "ChefIA/1.0",
            },
            method="GET",
        )
        with urllib.request.urlopen(req, timeout=6):
            pass
    except (urllib.error.URLError, TimeoutError, OSError):
        # Silent best-effort telemetry ping per Unsplash guidelines.
        pass


def fetch_unsplash_photo(
    query: str,
    *,
    access_key: str | None = None,
    cache: UnsplashCache | None = None,
    raise_on_rate_limit: bool = False,
) -> UnsplashPhoto | None:
    """
    Searches Unsplash for a landscape food photo matching [query], triggers the required
    `download_location` endpoint, caches the result in `backend/cache/unsplash_cache.json`,
    and returns hotlink URL + photographer attribution with UTM parameters.
    """
    cleaned_query = query.strip()
    if not cleaned_query:
        return None

    active_cache = cache or _default_cache
    if active_cache.has_key(cleaned_query):
        return active_cache.get(cleaned_query)

    key = (access_key if access_key is not None else os.getenv("UNSPLASH_ACCESS_KEY", "")).strip()
    if not key:
        return None

    params = urllib.parse.urlencode(
        {
            "query": cleaned_query,
            "per_page": 1,
            "orientation": "landscape",
            "content_filter": "high",
        }
    )
    request = urllib.request.Request(
        f"{_UNSPLASH_SEARCH_URL}?{params}",
        headers={
            "Authorization": f"Client-ID {key}",
            "Accept-Version": "v1",
            "User-Agent": "ChefIA/1.0",
        },
        method="GET",
    )

    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            remaining = response.headers.get("X-Ratelimit-Remaining")
            raw_body = response.read().decode("utf-8", errors="ignore")
            payload = json.loads(raw_body)
            if remaining is not None and remaining.isdigit() and int(remaining) == 0 and not payload.get("results"):
                if raise_on_rate_limit:
                    raise UnsplashRateLimitError("Límite horario de Unsplash alcanzado.")
    except urllib.error.HTTPError as exc:
        if exc.code in (403, 429):
            if raise_on_rate_limit:
                raise UnsplashRateLimitError(
                    f"Límite horario de Unsplash alcanzado (HTTP {exc.code})."
                ) from exc
            return None
        return None
    except (urllib.error.URLError, TimeoutError, OSError, json.JSONDecodeError):
        return None

    results = payload.get("results")
    if not isinstance(results, list) or not results:
        active_cache.put(cleaned_query, None)
        return None

    photo_obj = results[0]
    if not isinstance(photo_obj, dict):
        return None

    urls = photo_obj.get("urls") or {}
    links = photo_obj.get("links") or {}
    user = photo_obj.get("user") or {}
    user_links = user.get("links") or {}

    regular_url = str(urls.get("regular") or "").strip()
    if not regular_url:
        return None

    download_location = str(links.get("download_location") or "").strip()
    if download_location:
        _trigger_download_location(download_location, key)

    author_name = str(user.get("name") or "Unsplash").strip()
    author_html = str(user_links.get("html") or "https://unsplash.com").strip()
    author_url = _append_utm_referral(author_html)

    photo = UnsplashPhoto(
        imageUrl=regular_url,
        imageAuthor=author_name,
        imageAuthorUrl=author_url,
    )
    active_cache.put(cleaned_query, photo)
    return photo
