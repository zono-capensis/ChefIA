from __future__ import annotations

import html
import json
import mimetypes
import re
import shutil
import tempfile
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import yt_dlp

from schemas import SourcePlatform

_SUPPORTED_DOMAINS: dict[SourcePlatform, tuple[str, ...]] = {
    SourcePlatform.youtube: ("youtube.com", "youtu.be"),
    SourcePlatform.instagram: ("instagram.com", "instagr.am"),
    SourcePlatform.tiktok: ("tiktok.com",),
    SourcePlatform.facebook: ("facebook.com", "fb.watch"),
}

_PREFERRED_LANG_PREFIXES: tuple[str, ...] = (
    "es-419",
    "es-es",
    "es-mx",
    "es",
    "en-us",
    "en-gb",
    "en",
)

_PREFERRED_SUB_FORMATS: tuple[str, ...] = ("json3", "vtt", "srv3", "srv1", "ttml")
_MAX_SUBTITLE_BYTES = 512_000
_MAX_TRANSCRIPT_CHARS = 12_000
_MAX_DESCRIPTION_CHARS = 6_000
MAX_MEDIA_DURATION_SECONDS = 180
_MAX_AUDIO_BYTES = 25 * 1024 * 1024
_MAX_VIDEO_BYTES = 50 * 1024 * 1024


class UnsupportedPlatformError(Exception):
    """Raised when the provided URL is invalid or not from a supported platform."""


class VideoExtractionError(Exception):
    """Raised when yt-dlp cannot access or extract metadata from the video URL."""


class PlatformBlockedDownloadError(VideoExtractionError):
    """Raised when the source platform blocks cloud IP media downloads (login/bot check)."""


class MediaDurationExceededError(VideoExtractionError):
    """Raised when a video exceeds the maximum duration allowed for audio/video analysis."""


@dataclass(frozen=True)
class DownloadedMedia:
    """Temporary media file downloaded in /tmp for Gemini Files API analysis."""

    file_path: Path
    temp_dir: Path
    mime_type: str

    def cleanup(self) -> None:
        """Removes the downloaded file and its temporary directory safely."""
        shutil.rmtree(self.temp_dir, ignore_errors=True)


@dataclass(frozen=True)
class ExtractedVideoMetadata:
    url: str
    platform: SourcePlatform
    video_id: str
    title: str
    description: str
    thumbnail_url: str
    duration_seconds: int | None
    uploader: str
    transcript: str
    transcript_language: str | None

    @property
    def has_meaningful_text(self) -> bool:
        combined_len = len(self.title.strip()) + len(self.description.strip()) + len(
            self.transcript.strip()
        )
        return combined_len >= 15


def detect_platform(raw_url: str) -> SourcePlatform | None:
    """Validates an HTTP(S) URL and returns its supported social platform."""
    try:
        parsed = urlparse(raw_url.strip())
    except ValueError:
        return None

    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return None

    host = parsed.netloc.lower().split(":")[0]
    if host.startswith("www."):
        host = host[4:]

    for platform, domains in _SUPPORTED_DOMAINS.items():
        for domain in domains:
            if host == domain or host.endswith(f".{domain}"):
                return platform

    return None


def extract_video_content(raw_url: str) -> ExtractedVideoMetadata:
    """Extracts metadata, caption/description, and subtitles via yt-dlp without downloading video."""
    url = raw_url.strip()
    platform = detect_platform(url)
    if platform is None:
        raise UnsupportedPlatformError(
            "La URL no es válida o no pertenece a una plataforma compatible "
            "(YouTube, Instagram, TikTok o Facebook)."
        )

    ydl_opts: dict[str, Any] = {
        "skip_download": True,
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "writesubtitles": True,
        "writeautomaticsub": True,
        "subtitleslangs": ["es", "es-419", "es-ES", "es-MX", "en", "en-US", "en-GB"],
        "socket_timeout": 15,
        "extract_flat": False,
    }

    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(url, download=False)
    except yt_dlp.utils.DownloadError as exc:
        raise VideoExtractionError(_friendly_ytdlp_error(str(exc))) from exc
    except Exception as exc:  # noqa: BLE001
        raise VideoExtractionError(
            "No pudimos acceder a la información de este enlace. Verifica que el video sea público e inténtalo de nuevo."
        ) from exc

    if not isinstance(info, dict):
        raise VideoExtractionError(
            "No se encontraron metadatos legibles en el enlace proporcionado."
        )

    # Handle playlist/carousel wrappers returned by some social posts.
    if info.get("_type") == "playlist" and isinstance(info.get("entries"), list):
        entries = [entry for entry in info["entries"] if isinstance(entry, dict)]
        if entries:
            info = entries[0]

    video_id = str(info.get("id") or "").strip()
    title = str(info.get("title") or "").strip()
    description = str(info.get("description") or "").strip()[:_MAX_DESCRIPTION_CHARS]
    uploader = str(info.get("uploader") or info.get("channel") or "").strip()
    thumbnail_url = _select_best_thumbnail(info)

    raw_duration = info.get("duration")
    duration_seconds = int(raw_duration) if isinstance(raw_duration, (int, float)) else None

    transcript, transcript_language = _extract_subtitles(info)

    return ExtractedVideoMetadata(
        url=str(info.get("webpage_url") or url).strip(),
        platform=platform,
        video_id=video_id,
        title=title,
        description=description,
        thumbnail_url=thumbnail_url,
        duration_seconds=duration_seconds,
        uploader=uploader,
        transcript=transcript,
        transcript_language=transcript_language,
    )


def _select_best_thumbnail(info: dict[str, Any]) -> str:
    direct = info.get("thumbnail")
    if isinstance(direct, str) and direct.strip():
        return direct.strip()

    thumbnails = info.get("thumbnails")
    if isinstance(thumbnails, list):
        for item in reversed(thumbnails):
            if isinstance(item, dict):
                candidate = item.get("url")
                if isinstance(candidate, str) and candidate.strip():
                    return candidate.strip()
    return ""


def _extract_subtitles(info: dict[str, Any]) -> tuple[str, str | None]:
    """Fetches manual subtitles first, then automatic captions, prioritizing Spanish and English."""
    sources = (
        info.get("subtitles"),
        info.get("automatic_captions"),
    )

    for source in sources:
        if not isinstance(source, dict) or not source:
            continue

        selected = _pick_subtitle_track(source)
        if selected is None:
            continue

        lang_code, track_url, track_ext = selected
        text = _download_and_clean_subtitle(track_url, track_ext)
        if text:
            return text[:_MAX_TRANSCRIPT_CHARS], lang_code

    return "", None


def _pick_subtitle_track(
    tracks_by_lang: dict[str, Any],
) -> tuple[str, str, str] | None:
    normalized_keys = {k.lower(): k for k in tracks_by_lang}

    ordered_langs: list[str] = []
    for prefix in _PREFERRED_LANG_PREFIXES:
        if prefix in normalized_keys:
            ordered_langs.append(normalized_keys[prefix])
        else:
            for lower_key, original_key in normalized_keys.items():
                if lower_key.startswith(f"{prefix}-") and original_key not in ordered_langs:
                    ordered_langs.append(original_key)

    # Append any remaining available language as last resort.
    for original_key in tracks_by_lang:
        if original_key not in ordered_langs:
            ordered_langs.append(original_key)

    for lang in ordered_langs:
        entries = tracks_by_lang.get(lang)
        if not isinstance(entries, list):
            continue

        for preferred_ext in _PREFERRED_SUB_FORMATS:
            for entry in entries:
                if (
                    isinstance(entry, dict)
                    and str(entry.get("ext", "")).lower() == preferred_ext
                    and isinstance(entry.get("url"), str)
                    and entry["url"].strip()
                ):
                    return lang, entry["url"].strip(), preferred_ext

        # Fallback to first entry with a valid URL.
        for entry in entries:
            if (
                isinstance(entry, dict)
                and isinstance(entry.get("url"), str)
                and entry["url"].strip()
            ):
                ext = str(entry.get("ext", "")).lower()
                return lang, entry["url"].strip(), ext

    return None


def _download_and_clean_subtitle(url: str, ext: str) -> str:
    try:
        req = urllib.request.Request(
            url,
            headers={"User-Agent": "Mozilla/5.0 (compatible; ChefIA/1.0)"},
        )
        with urllib.request.urlopen(req, timeout=8) as response:
            raw_bytes = response.read(_MAX_SUBTITLE_BYTES)
    except (urllib.error.URLError, TimeoutError, OSError):
        return ""

    raw_text = raw_bytes.decode("utf-8", errors="ignore").strip()
    if not raw_text:
        return ""

    if ext == "json3":
        return _clean_json3_subtitles(raw_text)
    if ext == "vtt":
        return _clean_vtt_subtitles(raw_text)
    return _clean_xml_or_plain_subtitles(raw_text)


def _clean_json3_subtitles(raw_text: str) -> str:
    try:
        payload = json.loads(raw_text)
    except json.JSONDecodeError:
        return ""

    events = payload.get("events")
    if not isinstance(events, list):
        return ""

    lines: list[str] = []
    for event in events:
        if not isinstance(event, dict):
            continue
        segs = event.get("segs")
        if not isinstance(segs, list):
            continue
        chunk = "".join(
            str(seg.get("utf8", "")) for seg in segs if isinstance(seg, dict)
        ).strip()
        chunk = re.sub(r"\s+", " ", chunk)
        if chunk and (not lines or lines[-1] != chunk):
            lines.append(chunk)

    return " ".join(lines).strip()


def _clean_vtt_subtitles(raw_text: str) -> str:
    lines: list[str] = []
    for raw_line in raw_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith(("WEBVTT", "Kind:", "Language:", "NOTE")):
            continue
        if "-->" in line or line.isdigit():
            continue
        line = re.sub(r"<[^>]+>", "", line)
        line = html.unescape(line)
        line = re.sub(r"\s+", " ", line).strip()
        if line and (not lines or lines[-1] != line):
            lines.append(line)

    return " ".join(lines).strip()


def _clean_xml_or_plain_subtitles(raw_text: str) -> str:
    without_tags = re.sub(r"<[^>]+>", " ", raw_text)
    unescaped = html.unescape(without_tags)
    return re.sub(r"\s+", " ", unescaped).strip()


def _friendly_ytdlp_error(raw_error: str) -> str:
    lower = raw_error.lower()
    if (
        "sign in to confirm" in lower
        or "not a bot" in lower
        or "cookies" in lower
        or "rate-limit" in lower
        or "rate limit" in lower
        or "http error 429" in lower
        or "http error 403" in lower
        or "blocked" in lower
        or "challenge" in lower
    ):
        return (
            "La plataforma bloqueó la descarga automática desde el servidor en la nube. "
            "Puedes copiar y pegar manualmente la descripción o los ingredientes del video."
        )
    if "private" in lower or "login required" in lower or "sign in" in lower:
        return (
            "Este video es privado o requiere iniciar sesión. "
            "Prueba con un enlace público o pega la descripción manualmente."
        )
    if "unavailable" in lower or "not available" in lower or "404" in lower:
        return "El video no está disponible o fue eliminado."
    return (
        "No pudimos extraer los datos de este enlace. "
        "Asegúrate de que sea un video público o pega la descripción manualmente."
    )


def _is_platform_block_error(raw_error: str) -> bool:
    lower = raw_error.lower()
    block_markers = (
        "sign in to confirm",
        "not a bot",
        "cookies",
        "login required",
        "private",
        "rate-limit",
        "rate limit",
        "http error 429",
        "http error 403",
        "blocked",
        "challenge",
    )
    return any(marker in lower for marker in block_markers)


def _resolve_tmp_base_dir() -> str:
    tmp_path = Path("/tmp")
    if tmp_path.is_dir():
        return str(tmp_path)
    return tempfile.gettempdir()


def _guess_mime_type(file_path: Path, *, fallback: str) -> str:
    ext = file_path.suffix.lower()
    known = {
        ".m4a": "audio/mp4",
        ".mp3": "audio/mpeg",
        ".ogg": "audio/ogg",
        ".opus": "audio/ogg",
        ".wav": "audio/wav",
        ".aac": "audio/aac",
        ".webm": "video/webm" if fallback.startswith("video/") else "audio/webm",
        ".mp4": "video/mp4",
        ".mov": "video/quicktime",
        ".mkv": "video/x-matroska",
        ".3gp": "video/3gpp",
    }
    if ext in known:
        return known[ext]
    guessed, _ = mimetypes.guess_type(str(file_path))
    return guessed or fallback


def _download_media_to_tmp(
    raw_url: str,
    *,
    prefix: str,
    format_selector: str,
    max_filesize: int,
    fallback_mime: str,
    max_duration_seconds: int = MAX_MEDIA_DURATION_SECONDS,
) -> DownloadedMedia:
    url = raw_url.strip()
    platform = detect_platform(url)
    if platform is None:
        raise UnsupportedPlatformError(
            "La URL no es válida o no pertenece a una plataforma compatible "
            "(YouTube, Instagram, TikTok o Facebook)."
        )

    temp_dir = Path(tempfile.mkdtemp(prefix=prefix, dir=_resolve_tmp_base_dir()))

    def _duration_filter(info_dict: dict[str, Any], *, incomplete: bool = False) -> str | None:
        del incomplete
        duration = info_dict.get("duration")
        if isinstance(duration, (int, float)) and duration > max_duration_seconds:
            return (
                f"El video dura más de {max_duration_seconds // 60} minutos "
                f"({int(duration)} s), superando el límite para análisis multimedia."
            )
        return None

    ydl_opts: dict[str, Any] = {
        "format": format_selector,
        "outtmpl": str(temp_dir / "media.%(ext)s"),
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "socket_timeout": 20,
        "max_filesize": max_filesize,
        "match_filter": _duration_filter,
        "restrictfilenames": True,
    }

    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(url, download=True)
    except yt_dlp.utils.DownloadError as exc:
        shutil.rmtree(temp_dir, ignore_errors=True)
        raw_msg = str(exc)
        if _is_platform_block_error(raw_msg):
            raise PlatformBlockedDownloadError(_friendly_ytdlp_error(raw_msg)) from exc
        raise VideoExtractionError(_friendly_ytdlp_error(raw_msg)) from exc
    except Exception as exc:  # noqa: BLE001
        shutil.rmtree(temp_dir, ignore_errors=True)
        raise VideoExtractionError(
            "No pudimos descargar el archivo multimedia desde la nube. "
            "Prueba pegando manualmente la descripción del video."
        ) from exc

    if isinstance(info, dict):
        raw_duration = info.get("duration")
        if isinstance(raw_duration, (int, float)) and raw_duration > max_duration_seconds:
            shutil.rmtree(temp_dir, ignore_errors=True)
            raise MediaDurationExceededError(
                f"El video supera el límite de {max_duration_seconds // 60} minutos para análisis "
                "de audio/video. Prueba con un video más corto o pega la descripción manualmente."
            )

    downloaded_files = [
        p for p in temp_dir.iterdir()
        if p.is_file() and not p.name.endswith(".part") and p.stat().st_size > 0
    ]
    if not downloaded_files:
        shutil.rmtree(temp_dir, ignore_errors=True)
        raise VideoExtractionError(
            "No se pudo obtener un archivo multimedia legible para este video. "
            "Si el video es muy largo o privado, pega la descripción manualmente."
        )

    file_path = downloaded_files[0]
    mime_type = _guess_mime_type(file_path, fallback=fallback_mime)
    return DownloadedMedia(
        file_path=file_path,
        temp_dir=temp_dir,
        mime_type=mime_type,
    )


def download_audio_to_tmp(
    raw_url: str,
    *,
    max_duration_seconds: int = MAX_MEDIA_DURATION_SECONDS,
) -> DownloadedMedia:
    """Level 2A fallback: downloads lightweight audio only into `/tmp/` (<= 3 min)."""
    return _download_media_to_tmp(
        raw_url,
        prefix="chefia_audio_",
        format_selector=(
            "worstaudio[ext=m4a][filesize<=25M]/"
            "worstaudio[filesize<=25M]/"
            "bestaudio[abr<=96]/"
            "bestaudio[ext=m4a]/"
            "bestaudio"
        ),
        max_filesize=_MAX_AUDIO_BYTES,
        fallback_mime="audio/mp4",
        max_duration_seconds=max_duration_seconds,
    )


def download_lowres_video_to_tmp(
    raw_url: str,
    *,
    max_duration_seconds: int = MAX_MEDIA_DURATION_SECONDS,
) -> DownloadedMedia:
    """Level 2B last resort: downloads low-resolution video (360p-480p) into `/tmp/`."""
    return _download_media_to_tmp(
        raw_url,
        prefix="chefia_video_",
        format_selector=(
            "best[height<=480][ext=mp4]/"
            "best[height<=480]/"
            "best[height<=360]/"
            "worst"
        ),
        max_filesize=_MAX_VIDEO_BYTES,
        fallback_mime="video/mp4",
        max_duration_seconds=max_duration_seconds,
    )
