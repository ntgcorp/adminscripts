#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""pyt_media.py - Modulo media per pyt.py (comando: qrcode).

Genera QR code dichiarativi da file JSON (PNG lossless o SVG vettoriale,
con eventuale logo PNG centrale). Specifica: prompt_pyt_media.md.
"""

from __future__ import annotations

import base64
import csv
import hashlib
import io
import json
import os
import re
import sys
import tempfile
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple
from urllib.parse import urlparse

VERSION = "20270101"
DEFAULT_IMAGE = "png"
DEFAULT_BOX_SIZE = 10
DEFAULT_BORDER = 4
DEFAULT_LOGO_RATIO = 0.20
DEFAULT_PADDING_RATIO = 0.04
MIN_BORDER = 4
MIN_LOGO_RATIO = 0.05
MAX_LOGO_RATIO = 0.25
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
ERROR_LEVELS = ("L", "M", "Q", "H")
MANIFEST_FIELDS = [
    "name", "image", "url", "logo", "output",
    "error_correction", "bytes", "sha256", "status",
]
VIDEO_MANIFEST_FIELDS = [
    "name", "markdown", "outformat", "slides", "output",
    "bytes", "sha256", "status",
]
OUT_FORMATS = ("mp4", "mkv", "webm")
SPLIT_MODES = ("heading", "page", "single")
DEFAULT_VIDEO_WIDTH = 1280
DEFAULT_VIDEO_HEIGHT = 720
DEFAULT_VIDEO_FPS = 24
DEFAULT_SLIDE_DURATION = 5.0
DEFAULT_LINES_PER_SLIDE = 12
DEFAULT_FONT_SIZE = 36
DEFAULT_MARGIN = 80
DEFAULT_BG_COLOR = "#0f172a"
DEFAULT_FG_COLOR = "#f8fafc"
DEFAULT_ACCENT_COLOR = "#38bdf8"
FFMPEG_FALLBACK_PATHS = (
    r"X:\_Applic\FFmpeg\ffmpeg.exe",
    r"C:\APPLIC\FFmpeg\ffmpeg.exe",
    r"C:\Program Files\FFmpeg\bin\ffmpeg.exe",
)
_VIEWBOX_RE = re.compile(r'viewBox\s*=\s*["\']([^"\']+)["\']', re.IGNORECASE)
_SIZE_RE = re.compile(r'\b(width|height)\s*=\s*["\']([0-9]+(?:\.[0-9]+)?)["\']', re.IGNORECASE)


def _msg(lang: str, it: str, en: str) -> str:
    """Seleziona il messaggio nella lingua richiesta."""
    sProc = '_msg'
    return it if str(lang).lower().startswith("it") else en


def _log(print_fn: Callable[[str], None], text: str) -> None:
    """Scrive una riga di log con prefisso [media]."""
    sProc = '_log'
    print_fn("[media] " + text)


def _help_qrcode(lang: str) -> str:
    """Restituisce l'help dettagliato del comando qrcode."""
    sProc = '_help_qrcode'
    if _msg(lang, "it", "en") == "it":
        return (
            "qrcode - Genera uno o piu' QR code da file JSON\n"
            "\n"
            "Uso:\n"
            "  pyt qrcode <file.json>        tutti i parametri sono nel JSON\n"
            "  pyt qrcode help                mostra questo aiuto\n"
            "  python pyt_media.py <file.json>\n"
            "\n"
            "Tutti i parametri di esecuzione vanno nel JSON (sezione config):\n"
            "  out_dir, force, manifest, suffix_hash, image, error_correction,\n"
            "  box_size, border, fill_color, back_color, logo_ratio, padding_ratio\n"
            "  (gli flag CLI --out-dir, --force, --manifest, --no-manifest,\n"
            "   --suffix-hash, --lang restano solo override opzionali)\n"
            "\n"
            "Schema JSON (obbligatorio):\n"
            "  config (opzionale): vedi parametri sopra; out_dir default = cartella del JSON\n"
            "  jobs (obbligatorio): array di oggetti con:\n"
            "    name    nome job e base del file di output (obbligatorio)\n"
            "    url     URL agganciato al QR, http/https (obbligatorio)\n"
            "    image   png (default) oppure svg (vettoriale)\n"
            "    logo    percorso di immagine .png da porre al centro\n"
            "    output, enabled, override dei parametri di config (opzionali)\n"
            "\n"
            "Esempio:\n"
            "  {\"config\": {\"out_dir\": \"G:\\\\Stampe\\\\QR\", \"force\": true},\n"
            "   \"jobs\": [\n"
            "    {\"name\": \"promo\", \"image\": \"png\", \"url\": \"https://esempio.it/promo\", \"logo\": \"logo.png\"},\n"
            "    {\"name\": \"menu\", \"image\": \"svg\", \"url\": \"https://esempio.it/menu\"}\n"
            "   ]}\n"
            "\n"
            "Dipendenze: pip install \"qrcode[pil]\"\n"
            "Specifiche: prompt_pyt_media.md"
        )
    return (
        "qrcode - Generate one or more QR codes from a JSON file\n"
        "\n"
        "Usage:\n"
        "  pyt qrcode <file.json>        all parameters come from the JSON\n"
        "  pyt qrcode help                show this help\n"
        "  python pyt_media.py <file.json>\n"
        "\n"
        "All execution parameters belong to the JSON (config section):\n"
        "  out_dir, force, manifest, suffix_hash, image, error_correction,\n"
        "  box_size, border, fill_color, back_color, logo_ratio, padding_ratio\n"
        "  (CLI flags --out-dir, --force, --manifest, --no-manifest,\n"
        "   --suffix-hash, --lang are optional overrides only)\n"
        "\n"
        "JSON schema (required):\n"
        "  config (optional): see parameters above; out_dir default = JSON file folder\n"
        "  jobs (required): array of objects with:\n"
        "    name    job name and output file base (required)\n"
        "    url     URL encoded in the QR, http/https (required)\n"
        "    image   png (default) or svg (vector)\n"
        "    logo    path to a .png image placed in the center\n"
        "    output, enabled, config overrides (optional)\n"
        "\n"
        "Example:\n"
        "  {\"config\": {\"out_dir\": \"/home/user/QR\", \"force\": true},\n"
        "   \"jobs\": [\n"
        "    {\"name\": \"promo\", \"image\": \"png\", \"url\": \"https://example.com/promo\", \"logo\": \"logo.png\"},\n"
        "    {\"name\": \"menu\", \"image\": \"svg\", \"url\": \"https://example.com/menu\"}\n"
        "   ]}\n"
        "\n"
        "Dependencies: pip install \"qrcode[pil]\"\n"
        "Specification: prompt_pyt_media.md"
    )


def _help_mdtovideo(lang: str) -> str:
    """Restituisce l'help dettagliato del comando mdtovideo."""
    sProc = '_help_mdtovideo'
    if _msg(lang, "it", "en") == "it":
        return (
            "mdtovideo - Converte Markdown in video (mp4, mkv, webm)\n"
            "\n"
            "Uso:\n"
            "  pyt mdtovideo <file.json>        tutti i parametri sono nel JSON\n"
            "  pyt mdtovideo help                mostra questo aiuto\n"
            "  python pyt_media.py mdtovideo <file.json>\n"
            "\n"
            "Tutti i parametri di esecuzione vanno nel JSON (sezione config, con override per job):\n"
            "  out_dir, ffmpeg, keep_frames, outformat, force, manifest, suffix_hash, title,\n"
            "  width, height, fps, slide_duration, split, lines_per_slide, font*, font_size,\n"
            "  margin, bg_color, fg_color, accent_color, audio, crf\n"
            "  (gli flag CLI --out-dir, --ffmpeg, --keep-frames, --force, --manifest,\n"
            "   --no-manifest, --suffix-hash, --lang restano solo override opzionali)\n"
            "\n"
            "Schema JSON (obbligatorio):\n"
            "  config (opzionale): vedi parametri sopra; ffmpeg puo' essere un percorso\n"
            "    assoluto, relativo al JSON, oppure 'ffmpeg' (cercato nel PATH)\n"
            "  jobs (obbligatorio): array di oggetti con:\n"
            "    name        nome job e base del video (obbligatorio)\n"
            "    markdown    file .md oppure testo Markdown inline (alias: markdwon)\n"
            "    outformat   mp4, mkv oppure webm\n"
            "    tutti i parametri di config sono sovrascrivibili per singolo job\n"
            "\n"
            "Esempio:\n"
            "  {\"config\": {\"out_dir\": \"G:\\\\Video\", \"ffmpeg\": \"X:\\\\_Applic\\\\FFmpeg\\\\ffmpeg.exe\",\n"
            "              \"keep_frames\": true},\n"
            "   \"jobs\": [\n"
            "    {\"name\": \"presentazione\", \"markdown\": \"doc.md\", \"outformat\": \"mp4\"},\n"
            "    {\"name\": \"note\", \"markdown\": \"# Note\\n- Punto 1\", \"outformat\": \"webm\"}\n"
            "   ]}\n"
            "\n"
            "Dipendenze: pip install pillow + FFmpeg (Windows e Linux)\n"
            "Specifiche: prompt_pyt_media.md"
        )
    return (
        "mdtovideo - Convert Markdown to video (mp4, mkv, webm)\n"
        "\n"
        "Usage:\n"
        "  pyt mdtovideo <file.json>        all parameters come from the JSON\n"
        "  pyt mdtovideo help                show this help\n"
        "  python pyt_media.py mdtovideo <file.json>\n"
        "\n"
        "All execution parameters belong to the JSON (config, overridable per job):\n"
        "  out_dir, ffmpeg, keep_frames, outformat, force, manifest, suffix_hash, title,\n"
        "  width, height, fps, slide_duration, split, lines_per_slide, font*, font_size,\n"
        "  margin, bg_color, fg_color, accent_color, audio, crf\n"
        "  (CLI flags --out-dir, --ffmpeg, --keep-frames, --force, --manifest,\n"
        "   --no-manifest, --suffix-hash, --lang are optional overrides only)\n"
        "\n"
        "JSON schema (required):\n"
        "  config (optional): see parameters above; ffmpeg may be an absolute path,\n"
        "    a path relative to the JSON, or 'ffmpeg' (looked up in PATH)\n"
        "  jobs (required): array of objects with:\n"
        "    name        job name and video file base (required)\n"
        "    markdown    .md file path or inline Markdown text (alias: markdwon)\n"
        "    outformat   mp4, mkv or webm\n"
        "    all config parameters can be overridden per job\n"
        "\n"
        "Example:\n"
        "  {\"config\": {\"out_dir\": \"/home/user/Videos\", \"ffmpeg\": \"ffmpeg\",\n"
        "              \"keep_frames\": true},\n"
        "   \"jobs\": [\n"
        "    {\"name\": \"presentation\", \"markdown\": \"doc.md\", \"outformat\": \"mp4\"},\n"
        "    {\"name\": \"notes\", \"markdown\": \"# Notes\\n- Item 1\", \"outformat\": \"webm\"}\n"
        "   ]}\n"
        "\n"
        "Dependencies: pip install pillow + FFmpeg (Windows and Linux)\n"
        "Specification: prompt_pyt_media.md"
    )


def help_text(lang: str = "it", command: Optional[str] = None) -> str:
    """Restituisce l'help dettagliato di un comando (o di tutti) nella lingua richiesta."""
    sProc = 'help_text'
    cmd = str(command or "").strip().lower()
    if cmd == "qrcode":
        return _help_qrcode(lang)
    if cmd == "mdtovideo":
        return _help_mdtovideo(lang)
    return _help_qrcode(lang) + "\n\n" + "-" * 60 + "\n\n" + _help_mdtovideo(lang)


def _read_text_any(path: Path) -> str:
    """Legge un file di testo gestendo BOM ed encoding Windows."""
    sProc = '_read_text_any'
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            return path.read_text(encoding=enc)
        except UnicodeDecodeError:
            continue
    return path.read_text(encoding="utf-8", errors="replace")


def _resolve_path(base_dir: Path, value: str) -> Path:
    """Risolve un percorso relativo rispetto alla cartella base del JSON."""
    sProc = '_resolve_path'
    p = Path(os.path.expanduser(str(value).strip().strip('"\'')))
    return p if p.is_absolute() else (base_dir / p)


def _sanitize_name(name: str) -> str:
    """Sanitizza il nome del job per usarlo come nome file sicuro."""
    sProc = '_sanitize_name'
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "_", str(name).strip())
    cleaned = cleaned.strip("._")
    return cleaned


def _short_hash(text: str) -> str:
    """Restituisce i primi 8 caratteri esadecimali dello SHA-256 del testo."""
    sProc = '_short_hash'
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:8]


def _validate_url(url: str, lang: str) -> str:
    """Valida che l'URL sia HTTP/HTTPS con host valido."""
    sProc = '_validate_url'
    value = str(url).strip()
    parsed = urlparse(value)
    if parsed.scheme.lower() not in ("http", "https") or not parsed.netloc:
        raise ValueError(_msg(
            lang,
            f"URL non valido (servono http:// o https:// con host): {value}",
            f"Invalid URL (http:// or https:// with host required): {value}",
        ))
    return value


def _load_config(config_path: Path, lang: str) -> Tuple[Dict[str, Any], List[Dict[str, Any]], Path]:
    """Legge e valida il file JSON dei job; restituisce (config, jobs, base_dir)."""
    sProc = '_load_config'
    if not config_path.is_file():
        raise FileNotFoundError(_msg(
            lang,
            f"File JSON non trovato: {config_path}",
            f"JSON file not found: {config_path}",
        ))
    try:
        raw = json.loads(_read_text_any(config_path))
    except json.JSONDecodeError as exc:
        raise ValueError(_msg(
            lang,
            f"JSON malformato in {config_path}: {exc}",
            f"Malformed JSON in {config_path}: {exc}",
        )) from exc

    base_dir = config_path.resolve().parent
    if isinstance(raw, list):
        config: Dict[str, Any] = {}
        jobs: List[Dict[str, Any]] = raw
    elif isinstance(raw, dict):
        config = raw.get("config") or {}
        jobs = raw.get("jobs")
        if not isinstance(config, dict):
            raise ValueError(_msg(lang, "'config' deve essere un oggetto", "'config' must be an object"))
        if not isinstance(jobs, list):
            raise ValueError(_msg(lang, "Manca l'array obbligatorio 'jobs'", "Missing required 'jobs' array"))
    else:
        raise ValueError(_msg(
            lang,
            "La radice del JSON deve essere un oggetto con 'jobs' o un array di job",
            "JSON root must be an object with 'jobs' or an array of jobs",
        ))

    for idx, job in enumerate(jobs, 1):
        if not isinstance(job, dict):
            raise ValueError(_msg(
                lang,
                f"Job #{idx} non e' un oggetto",
                f"Job #{idx} is not an object",
            ))
    return config, jobs, base_dir


def _effective_options(config: Dict[str, Any], job: Dict[str, Any]) -> Dict[str, Any]:
    """Unisce le opzioni globali di config con gli override del singolo job."""
    sProc = '_effective_options'
    keys = (
        "image", "error_correction", "box_size", "border",
        "fill_color", "back_color", "logo_ratio", "padding_ratio",
        "force", "suffix_hash", "out_dir", "manifest", "output",
        "outformat", "split", "audio", "title", "keep_frames", "crf",
        "width", "height", "fps", "slide_duration", "lines_per_slide",
        "font_size", "margin", "bg_color", "fg_color", "accent_color",
        "font", "font_bold", "font_mono", "ffmpeg",
    )
    eff: Dict[str, Any] = {}
    for key in keys:
        if key in job:
            eff[key] = job[key]
        elif key in config:
            eff[key] = config[key]
    return eff


def _check_dependencies(image: str, has_logo: bool, lang: str) -> Tuple[Any, Any]:
    """Importa qrcode e (se servono) Pillow, con messaggio d'errore esplicito."""
    sProc = '_check_dependencies'
    try:
        import qrcode
    except ImportError as exc:
        raise ImportError(_msg(
            lang,
            "Libreria 'qrcode' non installata. Installarla con: pip install \"qrcode[pil]\"",
            "Library 'qrcode' not installed. Install it with: pip install \"qrcode[pil]\"",
        )) from exc

    pil_image = None
    if image == "png" or has_logo:
        try:
            from PIL import Image
            pil_image = Image
        except ImportError as exc:
            raise ImportError(_msg(
                lang,
                "Libreria 'Pillow' non installata (necessaria per PNG e logo). Installarla con: pip install \"qrcode[pil]\"",
                "Library 'Pillow' not installed (required for PNG and logo). Install it with: pip install \"qrcode[pil]\"",
            )) from exc
    return qrcode, pil_image


def _validate_options(
    name: str, url: str, eff: Dict[str, Any],
    logo_path: Optional[Path], lang: str,
) -> Dict[str, Any]:
    """Valida e normalizza tutti i parametri effettivi di un job."""
    sProc = '_validate_options'
    safe_name = _sanitize_name(name)
    if not safe_name:
        raise ValueError(_msg(lang, f"Nome job non valido: {name}", f"Invalid job name: {name}"))
    _validate_url(url, lang)

    fmt = str(eff.get("image") or DEFAULT_IMAGE).strip().lower()
    if fmt not in ("png", "svg"):
        raise ValueError(_msg(
            lang,
            f"Formato image non supportato '{fmt}' per il job '{name}': ammessi solo png o svg (JPG vietato)",
            f"Unsupported image format '{fmt}' for job '{name}': only png or svg allowed (JPG forbidden)",
        ))

    ec = str(eff.get("error_correction") or ("H" if logo_path else "M")).strip().upper()
    if ec not in ERROR_LEVELS:
        raise ValueError(_msg(
            lang,
            f"Correzione errori non valida '{ec}' per il job '{name}': ammesse L, M, Q, H",
            f"Invalid error correction '{ec}' for job '{name}': allowed L, M, Q, H",
        ))
    if logo_path and "error_correction" not in eff:
        ec = "H"

    try:
        box_size = int(eff.get("box_size", DEFAULT_BOX_SIZE))
        border = int(eff.get("border", DEFAULT_BORDER))
    except (TypeError, ValueError) as exc:
        raise ValueError(_msg(
            lang,
            f"box_size/border non numerici nel job '{name}'",
            f"Non-numeric box_size/border in job '{name}'",
        )) from exc
    if box_size < 1:
        raise ValueError(_msg(lang, f"box_size deve essere >= 1 nel job '{name}'", f"box_size must be >= 1 in job '{name}'"))
    if border < MIN_BORDER:
        raise ValueError(_msg(
            lang,
            f"border deve essere >= {MIN_BORDER} (quiet zone) nel job '{name}'",
            f"border must be >= {MIN_BORDER} (quiet zone) in job '{name}'",
        ))

    try:
        logo_ratio = float(eff.get("logo_ratio", DEFAULT_LOGO_RATIO))
        padding_ratio = float(eff.get("padding_ratio", DEFAULT_PADDING_RATIO))
    except (TypeError, ValueError) as exc:
        raise ValueError(_msg(
            lang,
            f"logo_ratio/padding_ratio non numerici nel job '{name}'",
            f"Non-numeric logo_ratio/padding_ratio in job '{name}'",
        )) from exc
    if not (MIN_LOGO_RATIO <= logo_ratio <= MAX_LOGO_RATIO):
        raise ValueError(_msg(
            lang,
            f"logo_ratio {logo_ratio} fuori intervallo {MIN_LOGO_RATIO}-{MAX_LOGO_RATIO} nel job '{name}'",
            f"logo_ratio {logo_ratio} out of range {MIN_LOGO_RATIO}-{MAX_LOGO_RATIO} in job '{name}'",
        ))
    if padding_ratio < 0:
        raise ValueError(_msg(
            lang,
            f"padding_ratio non puo' essere negativo nel job '{name}'",
            f"padding_ratio cannot be negative in job '{name}'",
        ))

    return {
        "name": safe_name,
        "image": fmt,
        "error_correction": ec,
        "box_size": box_size,
        "border": border,
        "fill_color": str(eff.get("fill_color", "black")),
        "back_color": str(eff.get("back_color", "white")),
        "logo_ratio": logo_ratio,
        "padding_ratio": padding_ratio,
        "force": bool(eff.get("force", False)),
        "suffix_hash": bool(eff.get("suffix_hash", False)),
    }


def _make_qr_matrix(qrcode_mod: Any, url: str, opts: Dict[str, Any]) -> Any:
    """Costruisce l'oggetto QRCode con i parametri validati."""
    sProc = '_make_qr_matrix'
    ec_map = {
        "L": qrcode_mod.constants.ERROR_CORRECT_L,
        "M": qrcode_mod.constants.ERROR_CORRECT_M,
        "Q": qrcode_mod.constants.ERROR_CORRECT_Q,
        "H": qrcode_mod.constants.ERROR_CORRECT_H,
    }
    qr = qrcode_mod.QRCode(
        version=None,
        error_correction=ec_map[opts["error_correction"]],
        box_size=opts["box_size"],
        border=opts["border"],
    )
    qr.add_data(url)
    qr.make(fit=True)
    return qr


def _compose_logo_png(qr_img: Any, pil_image: Any, logo_path: Path, opts: Dict[str, Any]) -> Any:
    """Sovrappone il logo PNG al centro del QR con badge bianco e padding arrotondato."""
    sProc = '_compose_logo_png'
    qr_w, qr_h = qr_img.size
    max_logo_size = max(1, int(min(qr_w, qr_h) * opts["logo_ratio"]))
    logo = pil_image.open(logo_path).convert("RGBA")
    resample = getattr(pil_image, "Resampling", pil_image).LANCZOS
    logo.thumbnail((max_logo_size, max_logo_size), resample)

    pad = int(max(logo.size) * opts["padding_ratio"])
    plate_w = logo.width + pad * 2
    plate_h = logo.height + pad * 2
    plate = pil_image.new("RGBA", (plate_w, plate_h), (255, 255, 255, 0))

    draw_mod = __import__("PIL.ImageDraw", fromlist=["Draw"]).Draw
    mask = pil_image.new("L", (plate_w, plate_h), 0)
    draw = draw_mod(mask)
    radius = max(4, min(plate_w, plate_h) // 6)
    draw.rounded_rectangle((0, 0, plate_w, plate_h), radius=radius, fill=255)
    badge = pil_image.new("RGBA", (plate_w, plate_h), (255, 255, 255, 255))
    badge.putalpha(mask)
    plate.alpha_composite(badge)
    plate.paste(logo, (pad, pad), logo)

    pos_x = (qr_w - plate_w) // 2
    pos_y = (qr_h - plate_h) // 2
    qr_img.alpha_composite(plate, (pos_x, pos_y))
    return qr_img


def _save_png_atomic(img: Any, out_path: Path) -> None:
    """Salva un'immagine PNG in modo atomico (temp + os.replace)."""
    sProc = '_save_png_atomic'
    fd, tmp_name = tempfile.mkstemp(prefix=".qr_", suffix=".png", dir=str(out_path.parent))
    os.close(fd)
    try:
        img.convert("RGB").save(tmp_name, format="PNG", optimize=True)
        os.replace(tmp_name, out_path)
    except Exception:
        try:
            os.remove(tmp_name)
        except OSError:
            pass
        raise


def _save_bytes_atomic(data: bytes, out_path: Path) -> None:
    """Scrive byte in modo atomico (temp + os.replace)."""
    sProc = '_save_bytes_atomic'
    fd, tmp_name = tempfile.mkstemp(prefix=".qr_", suffix=out_path.suffix, dir=str(out_path.parent))
    try:
        with os.fdopen(fd, "wb") as tmp:
            tmp.write(data)
        os.replace(tmp_name, out_path)
    except Exception:
        try:
            os.remove(tmp_name)
        except OSError:
            pass
        raise


def _insert_svg_logo(svg_text: str, logo_path: Path, opts: Dict[str, Any], pil_image: Any) -> str:
    """Incorpora il logo PNG come data-URI in un SVG vettoriale, con badge di padding."""
    sProc = '_insert_svg_logo'
    m_vb = _VIEWBOX_RE.search(svg_text)
    if m_vb:
        parts = [float(p) for p in re.split(r"[\s,]+", m_vb.group(1).strip()) if p]
        if len(parts) != 4:
            raise ValueError("viewBox SVG non valido")
        ox, oy, vb_w, vb_h = parts
    else:
        sizes = dict((k.lower(), float(v)) for k, v in _SIZE_RE.findall(svg_text))
        vb_w = sizes.get("width", 0.0)
        vb_h = sizes.get("height", 0.0)
        ox, oy = 0.0, 0.0
        if vb_w <= 0 or vb_h <= 0:
            raise ValueError("Impossibile determinare dimensioni SVG per il logo")

    side = min(vb_w, vb_h)
    plate_side = side * opts["logo_ratio"]
    pad = plate_side * opts["padding_ratio"]
    logo_side = max(1.0, plate_side - 2 * pad)
    plate_x = ox + (vb_w - plate_side) / 2
    plate_y = oy + (vb_h - plate_side) / 2
    logo_x = plate_x + pad
    logo_y = plate_y + pad
    radius = max(1.0, plate_side / 6.0)

    raw = logo_path.read_bytes()
    if pil_image is not None:
        # Riduce il logo per mantenere l'SVG leggero, senza alterarne il formato PNG.
        px = max(16, min(512, int(logo_side * 4)))
        img = pil_image.open(io.BytesIO(raw)).convert("RGBA")
        resample = getattr(pil_image, "Resampling", pil_image).LANCZOS
        img.thumbnail((px, px), resample)
        buf = io.BytesIO()
        img.save(buf, format="PNG", optimize=True)
        raw = buf.getvalue()
    b64 = base64.b64encode(raw).decode("ascii")
    uri = "data:image/png;base64," + b64

    snippet = (
        f'<rect x="{plate_x:.3f}" y="{plate_y:.3f}" width="{plate_side:.3f}" '
        f'height="{plate_side:.3f}" rx="{radius:.3f}" ry="{radius:.3f}" '
        f'fill="white"/>\n'
        f'<image x="{logo_x:.3f}" y="{logo_y:.3f}" width="{logo_side:.3f}" '
        f'height="{logo_side:.3f}" preserveAspectRatio="xMidYMid meet" '
        f'href="{uri}" xlink:href="{uri}"/>\n'
    )
    if "</svg>" in svg_text:
        if 'xmlns:xlink=' not in svg_text:
            svg_text = svg_text.replace("<svg", '<svg xmlns:xlink="http://www.w3.org/1999/xlink"', 1)
        return svg_text.replace("</svg>", snippet + "</svg>", 1)
    return svg_text


def _generate_qr(
    qrcode_mod: Any, pil_image: Any, url: str,
    opts: Dict[str, Any], logo_path: Optional[Path], out_path: Path,
) -> bytes:
    """Genera il QR code (PNG o SVG) con eventuale logo e lo scrive atomicamente."""
    sProc = '_generate_qr'
    qr = _make_qr_matrix(qrcode_mod, url, opts)
    if opts["image"] == "png":
        img = qr.make_image(
            fill_color=opts["fill_color"], back_color=opts["back_color"]
        ).convert("RGBA")
        if logo_path is not None:
            img = _compose_logo_png(img, pil_image, logo_path, opts)
        _save_png_atomic(img, out_path)
    else:
        from qrcode.image.svg import SvgPathImage
        img = qr.make_image(
            image_factory=SvgPathImage,
            fill_color=opts["fill_color"], back_color=opts["back_color"],
        )
        buf = io.BytesIO()
        img.save(buf)
        svg_text = buf.getvalue().decode("utf-8")
        if logo_path is not None:
            svg_text = _insert_svg_logo(svg_text, logo_path, opts, pil_image)
        _save_bytes_atomic(svg_text.encode("utf-8"), out_path)
    return out_path.read_bytes()


def _resolve_output_path(
    out_dir: Path, job: Dict[str, Any], opts: Dict[str, Any], url: str, lang: str,
) -> Path:
    """Determina il percorso di output gestendo collisioni e hash dell'URL."""
    sProc = '_resolve_output_path'
    ext = opts.get("image") or opts.get("outformat") or ""
    if job.get("output"):
        target = _resolve_path(out_dir, str(job["output"]))
    else:
        stem = opts["name"]
        if opts["suffix_hash"]:
            stem += "_" + _short_hash(url)
        target = out_dir / (stem + "." + ext)

    if target.exists() and not opts["force"] and not job.get("output"):
        alt = out_dir / (opts["name"] + "_" + _short_hash(url) + "." + ext)
        if alt.exists():
            raise FileExistsError(_msg(
                lang,
                f"File gia' esistente: {target} (e anche {alt}). Usare --force.",
                f"File already exists: {target} (and also {alt}). Use --force.",
            ))
        return alt
    return target


def _write_manifest(
    manifest_path: Path, rows: List[Dict[str, Any]],
    fields: Optional[List[str]] = None,
) -> None:
    """Scrive il manifest CSV in modo atomico con encoding utf-8-sig."""
    sProc = '_write_manifest'
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".qr_manifest_", suffix=".csv", dir=str(manifest_path.parent))
    os.close(fd)
    try:
        with open(tmp_name, "w", encoding="utf-8-sig", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields or MANIFEST_FIELDS)
            writer.writeheader()
            for row in rows:
                writer.writerow(row)
        os.replace(tmp_name, manifest_path)
    except Exception:
        try:
            os.remove(tmp_name)
        except OSError:
            pass
        raise


def parse_media_args(params: List[str], lang: str) -> Dict[str, Any]:
    """Analizza gli argomenti comuni delle direttive qrcode e mdtovideo."""
    sProc = 'parse_media_args'
    result: Dict[str, Any] = {
        "json": None, "out_dir": None, "force": False,
        "manifest": None, "no_manifest": False, "suffix_hash": False,
        "ffmpeg": None, "keep_frames": False,
        "lang": lang, "help": False,
    }
    i = 0
    while i < len(params):
        arg = params[i].strip('"\'')
        low = arg.lower()
        if low in ("help", "h", "-h", "--help"):
            result["help"] = True
        elif low == "--force":
            result["force"] = True
        elif low == "--no-manifest":
            result["no_manifest"] = True
        elif low == "--suffix-hash":
            result["suffix_hash"] = True
        elif low == "--keep-frames":
            result["keep_frames"] = True
        elif low in ("--out-dir", "--manifest", "--lang", "--ffmpeg"):
            if i + 1 >= len(params):
                raise ValueError(_msg(
                    lang,
                    f"Parametro mancante dopo {arg}",
                    f"Missing value after {arg}",
                ))
            val = params[i + 1].strip('"\'')
            if low == "--out-dir":
                result["out_dir"] = val
            elif low == "--manifest":
                result["manifest"] = val
            elif low == "--ffmpeg":
                result["ffmpeg"] = val
            else:
                result["lang"] = val.lower()
            i += 1
        elif low.startswith("--"):
            raise ValueError(_msg(lang, f"Opzione sconosciuta: {arg}", f"Unknown option: {arg}"))
        elif result["json"] is None:
            result["json"] = arg
        else:
            raise ValueError(_msg(lang, f"Parametro inatteso: {arg}", f"Unexpected argument: {arg}"))
        i += 1
    return result


def parse_qrcode_args(params: List[str], lang: str) -> Dict[str, Any]:
    """Alias di parse_media_args per compatibilita'."""
    sProc = 'parse_qrcode_args'
    return parse_media_args(params, lang)


def run_qrcode(
    params: Optional[List[str]] = None,
    print_fn: Optional[Callable[[str], None]] = None,
    timestamp_fn: Optional[Callable[[], str]] = None,
    lang: str = "it",
) -> int:
    """Esegue la direttiva qrcode: genera tutti i QR definiti nel file JSON.

    Restituisce il numero di QR code generati; solleva RuntimeError se uno o piu'
    job falliscono, dopo aver completato gli altri e stampato il riepilogo.
    """
    sProc = 'run_qrcode'
    params = list(params or [])
    printer = print_fn or print
    ts = timestamp_fn or (lambda: "")
    args = parse_media_args(params, lang)
    lang = args["lang"]

    if args["help"]:
        printer(help_text(lang, "qrcode"))
        return 0
    if not args["json"]:
        printer(help_text(lang, "qrcode"))
        raise ValueError(_msg(
            lang,
            "Sintassi errata. Uso: qrcode <file.json> [opzioni]",
            "Invalid syntax. Usage: qrcode <file.json> [options]",
        ))

    config_path = Path(os.path.expanduser(args["json"])).resolve()
    config, jobs, base_dir = _load_config(config_path, lang)
    _log(printer, f"QRCODE.START: {ts()} - JSON: {config_path} - job: {len(jobs)}")

    if not jobs:
        _log(printer, _msg(lang, "Nessun job presente nel JSON", "No jobs found in JSON"))
        _log(printer, f"QRCODE.END: {ts()} - generati: 0, saltati: 0, errori: 0")
        return 0

    out_dir = _resolve_path(
        base_dir, str(args["out_dir"] or config.get("out_dir") or ".")
    )
    out_dir.mkdir(parents=True, exist_ok=True)

    manifest_val: Any = config.get("manifest", "qrcode_manifest.csv")
    if args["no_manifest"]:
        manifest_val = False
    elif args["manifest"]:
        manifest_val = args["manifest"]
    manifest_path = _resolve_path(out_dir, str(manifest_val)) if manifest_val else None

    generated = 0
    skipped = 0
    failures: List[str] = []
    rows: List[Dict[str, Any]] = []

    for idx, job in enumerate(jobs, 1):
        name = str(job.get("name") or f"job_{idx}")
        if job.get("enabled", True) is False:
            skipped += 1
            _log(printer, _msg(
                lang,
                f"job {idx}/{len(jobs)} '{name}' SALTATO (enabled=false)",
                f"job {idx}/{len(jobs)} '{name}' SKIPPED (enabled=false)",
            ))
            continue

        try:
            url = _validate_url(job.get("url") or "", lang)
            eff = _effective_options(config, job)
            if args["force"]:
                eff["force"] = True
            if args["suffix_hash"]:
                eff["suffix_hash"] = True

            logo_val = job.get("logo")
            logo_path: Optional[Path] = None
            if logo_val:
                candidate = _resolve_path(base_dir, str(logo_val))
                if not candidate.is_file():
                    # Fallback: percorso relativo alla directory corrente.
                    alt = Path(os.path.expanduser(str(logo_val).strip('"\'')))
                    if alt.is_file():
                        candidate = alt
                if candidate.suffix.lower() != ".png" or candidate.read_bytes()[:8] != PNG_MAGIC:
                    raise ValueError(_msg(
                        lang,
                        f"Logo non valido (deve essere un file .png): {candidate}",
                        f"Invalid logo (must be a .png file): {candidate}",
                    ))
                logo_path = candidate

            opts = _validate_options(name, url, eff, logo_path, lang)
            qrcode_mod, pil_image = _check_dependencies(opts["image"], logo_path is not None, lang)
            out_path = _resolve_output_path(out_dir, job, opts, url, lang)
            out_path.parent.mkdir(parents=True, exist_ok=True)

            _log(printer, _msg(
                lang,
                f"job {idx}/{len(jobs)} '{name}' -> {opts['image']} | url={url}"
                + (f" | logo={logo_path}" if logo_path else "")
                + f" | EC={opts['error_correction']}",
                f"job {idx}/{len(jobs)} '{name}' -> {opts['image']} | url={url}"
                + (f" | logo={logo_path}" if logo_path else "")
                + f" | EC={opts['error_correction']}",
            ))
            data = _generate_qr(qrcode_mod, pil_image, url, opts, logo_path, out_path)
            generated += 1
            _log(printer, _msg(
                lang,
                f"  generato {out_path} ({len(data)} byte)",
                f"  generated {out_path} ({len(data)} bytes)",
            ))
            rows.append({
                "name": opts["name"],
                "image": opts["image"],
                "url": url,
                "logo": str(logo_path) if logo_path else "",
                "output": str(out_path),
                "error_correction": opts["error_correction"],
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
                "status": "OK",
            })
        except Exception as exc:
            failures.append(f"{name}: {exc}")
            _log(printer, _msg(
                lang,
                f"ERRORE job {idx}/{len(jobs)} '{name}': {exc}",
                f"ERROR job {idx}/{len(jobs)} '{name}': {exc}",
            ))
            rows.append({
                "name": name,
                "image": str((_effective_options(config, job)).get("image") or DEFAULT_IMAGE),
                "url": str(job.get("url") or ""),
                "logo": str(job.get("logo") or ""),
                "output": "",
                "error_correction": "",
                "bytes": 0,
                "sha256": "",
                "status": "ERROR",
            })

    if manifest_path is not None and rows:
        _write_manifest(manifest_path, rows)
        _log(printer, _msg(
            lang,
            f"manifest scritto: {manifest_path}",
            f"manifest written: {manifest_path}",
        ))

    _log(printer, _msg(
        lang,
        f"QRCODE.END: {ts()} - generati: {generated}, saltati: {skipped}, errori: {len(failures)}",
        f"QRCODE.END: {ts()} - generated: {generated}, skipped: {skipped}, errors: {len(failures)}",
    ))
    if failures:
        raise RuntimeError(_msg(
            lang,
            f"{len(failures)} job falliti: " + "; ".join(failures),
            f"{len(failures)} failed jobs: " + "; ".join(failures),
        ))
    return generated


_INLINE_RE = re.compile(r"(\*\*[^*]+\*\*|`[^`]+`|\*[^*]+\*|\[[^\]]+\]\([^)]+\))")
_LINK_RE = re.compile(r"\[([^\]]+)\]\(([^)]+)\)")
_HEADING_RE = re.compile(r"^(#{1,3})\s+(.*)$")
_BULLET_RE = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s+(.*)$")


def _parse_color(value: Any, lang: str) -> str:
    """Valida un colore esadecimale #RGB o #RRGGBB."""
    sProc = '_parse_color'
    text = str(value or "").strip()
    if re.fullmatch(r"#[0-9A-Fa-f]{6}", text):
        return text.lower()
    if re.fullmatch(r"#[0-9A-Fa-f]{3}", text):
        return "#" + "".join(ch * 2 for ch in text[1:]).lower()
    raise ValueError(_msg(
        lang,
        f"Colore non valido '{text}': usare #RGB o #RRGGBB",
        f"Invalid color '{text}': use #RGB or #RRGGBB",
    ))


def _shade_color(hex_color: str, delta: int) -> Tuple[int, int, int]:
    """Schiarisce/scurisce un colore esadecimale di delta (-255..255)."""
    sProc = '_shade_color'
    r = int(hex_color[1:3], 16)
    g = int(hex_color[3:5], 16)
    b = int(hex_color[5:7], 16)
    return (
        max(0, min(255, r + delta)),
        max(0, min(255, g + delta)),
        max(0, min(255, b + delta)),
    )


def _resolve_font(pil_image: Any, kind: str, custom: Optional[str], size: int) -> Any:
    """Carica un font TTF con rilevamento automatico e fallback."""
    sProc = '_resolve_font'
    candidates: List[str] = []
    if custom:
        candidates.append(os.path.expanduser(str(custom)))
    elif os.name == "nt":
        fonts = os.environ.get("WINDIR", r"C:\Windows")
        if kind == "bold":
            candidates += [os.path.join(fonts, "Fonts", "segoeuib.ttf"), os.path.join(fonts, "Fonts", "arialbd.ttf")]
        elif kind == "mono":
            candidates += [os.path.join(fonts, "Fonts", "consola.ttf"), os.path.join(fonts, "Fonts", "cour.ttf")]
        else:
            candidates += [os.path.join(fonts, "Fonts", "segoeui.ttf"), os.path.join(fonts, "Fonts", "arial.ttf")]
    else:
        if kind == "bold":
            candidates += ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]
        elif kind == "mono":
            candidates += ["/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"]
        else:
            candidates += ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]
    from PIL import ImageFont
    image_font = ImageFont
    for path in candidates:
        if os.path.isfile(path):
            try:
                return image_font.truetype(path, size)
            except OSError:
                continue
    try:
        return image_font.load_default(size=size)
    except TypeError:
        return image_font.load_default()


def _tokenize_inline(text: str) -> List[Tuple[str, str]]:
    """Suddivide una riga in segmenti (stile, testo) per **bold**, *italic*, `code`, [link](url)."""
    sProc = '_tokenize_inline'
    tokens: List[Tuple[str, str]] = []
    pos = 0
    for m in _INLINE_RE.finditer(text):
        if m.start() > pos:
            tokens.append(("text", text[pos:m.start()]))
        frag = m.group(0)
        if frag.startswith("**"):
            tokens.append(("bold", frag[2:-2]))
        elif frag.startswith("`"):
            tokens.append(("code", frag[1:-1]))
        elif frag.startswith("*"):
            tokens.append(("italic", frag[1:-1]))
        else:
            link = _LINK_RE.match(frag)
            tokens.append(("link", link.group(1) if link else frag))
        pos = m.end()
    if pos < len(text):
        tokens.append(("text", text[pos:]))
    return tokens or [("text", "")]


def _parse_markdown_blocks(text: str) -> List[Dict[str, Any]]:
    """Converte il Markdown in blocchi logici (stile, rientro, segmenti inline)."""
    sProc = '_parse_markdown_blocks'
    blocks: List[Dict[str, Any]] = []
    in_code = False
    for raw_line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        line = raw_line.rstrip()
        stripped = line.strip()
        if stripped.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            blocks.append({"style": "code", "indent": 1, "tokens": [("code", line if line else " ")]})
            continue
        if not stripped:
            continue
        if re.fullmatch(r"[-*_]{3,}", stripped):
            blocks.append({"style": "rule", "indent": 0, "tokens": []})
            continue
        m_head = _HEADING_RE.match(stripped)
        if m_head:
            level = len(m_head.group(1))
            blocks.append({
                "style": f"h{level}", "indent": 0,
                "tokens": _tokenize_inline(m_head.group(2).strip()),
            })
            continue
        if stripped.startswith(">"):
            blocks.append({
                "style": "quote", "indent": 1,
                "tokens": _tokenize_inline(stripped.lstrip("> ").strip()),
            })
            continue
        m_bul = _BULLET_RE.match(line)
        if m_bul:
            blocks.append({
                "style": "bullet", "indent": 1,
                "tokens": [("text", "• ")] + _tokenize_inline(m_bul.group(1).strip()),
            })
            continue
        blocks.append({"style": "text", "indent": 0, "tokens": _tokenize_inline(stripped)})
    return blocks


def _wrap_block(
    block: Dict[str, Any], pil_image: Any, fonts: Dict[str, Any], max_width: int,
) -> List[Dict[str, Any]]:
    """Spezza un blocco logico in righe visive che rientrano nella larghezza disponibile."""
    sProc = '_wrap_block'
    style = block["style"]
    font_key = {
        "h1": "title", "h2": "title", "h3": "subtitle",
        "code": "mono", "quote": "italic",
    }.get(style, "body")
    font = fonts[font_key]
    words: List[Tuple[str, str]] = []
    for seg_text, seg_style in block["tokens"]:
        for chunk in re.split(r"(\s+)", seg_text):
            if chunk:
                words.append((chunk, seg_style))

    if not words:
        return [{"style": style, "indent": block["indent"], "segments": []}]

    lines: List[List[Tuple[str, str]]] = [[]]
    cur_width = 0
    from PIL import ImageDraw
    measurer = ImageDraw.Draw(pil_image.new("RGB", (1, 1)))
    for word, seg_style in words:
        w = measurer.textlength(word, font=font)
        if cur_width + w > max_width and lines[-1]:
            lines.append([])
            cur_width = 0
            if word.isspace():
                continue
        lines[-1].append((word, seg_style))
        cur_width += w
    return [
        {"style": style, "indent": block["indent"], "segments": segs}
        for segs in lines
    ]


def _paginate_lines(
    visual_lines: List[Dict[str, Any]], opts: Dict[str, Any],
    max_height: float, line_height: float,
) -> List[List[Dict[str, Any]]]:
    """Impagina le righe visive in slide rispettando split e altezza massima."""
    sProc = '_paginate_lines'
    slides: List[List[Dict[str, Any]]] = []
    current: List[Dict[str, Any]] = []
    current_height = 0.0
    split = opts["split"]
    line_count = 0

    for vline in visual_lines:
        style = vline["style"]
        h = line_height * (1.4 if style in ("h1", "h2") else 1.15)
        force_new = False
        if split == "heading" and style in ("h1", "h2", "h3") and current:
            force_new = True
        elif split == "page" and line_count >= opts["lines_per_slide"] and current:
            force_new = True
        if current and (force_new or current_height + h > max_height):
            slides.append(current)
            current = []
            current_height = 0.0
            line_count = 0
        current.append(vline)
        current_height += h
        line_count += 1
    if current:
        slides.append(current)
    return slides or [[]]


def _render_slide(
    pil_image: Any, slide: List[Dict[str, Any]], opts: Dict[str, Any],
    fonts: Dict[str, Any], out_file: Path,
) -> None:
    """Disegna una singola slide e la salva come PNG."""
    sProc = '_render_slide'
    w, h = opts["width"], opts["height"]
    bg = _parse_color(opts["bg_color"], "it")
    fg = _parse_color(opts["fg_color"], "it")
    accent = _parse_color(opts["accent_color"], "it")
    margin = opts["margin"]
    line_height = fonts["body"].size * 1.5

    from PIL import ImageDraw
    img = pil_image.new("RGB", (w, h), _shade_color(bg, 0))
    draw = ImageDraw.Draw(img)
    y = float(margin)
    content_bottom = h - margin

    if opts["title"]:
        draw.text((margin, y), opts["title"], font=fonts["title"], fill=accent)
        y += fonts["title"].size * 1.35
        draw.rectangle((margin, y, w - margin, y + 2), fill=accent)
        y += 18

    for vline in slide:
        style = vline["style"]
        font_key = {"h1": "title", "h2": "title", "h3": "subtitle", "code": "mono", "quote": "italic"}.get(style, "body")
        font = fonts[font_key]
        color = accent if style in ("h1", "h2", "h3") else (accent if style == "link" else fg)
        x = margin + vline["indent"] * (margin // 4)

        if style == "rule":
            draw.rectangle((margin, y + 6, w - margin, y + 8), fill=accent)
            y += line_height * 0.7
            continue
        if style == "code":
            box_h = int(font.size * 1.5)
            draw.rectangle((x - 8, y, w - margin, y + box_h), fill=_shade_color(bg, 18))
        elif style == "quote":
            draw.rectangle((x - 10, y, x - 6, y + int(font.size * 1.4)), fill=accent)

        seg_x = x
        for seg_text, seg_style in vline["segments"]:
            seg_font = fonts["mono"] if seg_style == "code" else (fonts["bold"] if seg_style == "bold" else font)
            seg_color = accent if seg_style == "link" else color
            draw.text((seg_x, y), seg_text, font=seg_font, fill=seg_color)
            seg_x += draw.textlength(seg_text, font=seg_font)
        y += line_height * (1.4 if style in ("h1", "h2") else 1.15)
        if y > content_bottom:
            break

    img.save(out_file, format="PNG")


def _find_ffmpeg(explicit: Optional[str], lang: str, base_dir: Optional[Path] = None) -> str:
    """Individua FFmpeg: percorso assoluto, relativo al JSON, PATH o cartelle note."""
    sProc = '_find_ffmpeg'
    import shutil
    if explicit:
        raw = str(explicit).strip('"\'')
        candidate = Path(os.path.expanduser(raw))
        if not candidate.is_absolute() and base_dir is not None:
            rel_candidate = base_dir / candidate
            if rel_candidate.is_file():
                return str(rel_candidate.resolve())
        if candidate.is_file():
            return str(candidate.resolve())
        found = shutil.which(raw)
        if found:
            return found
        raise FileNotFoundError(_msg(
            lang,
            f"FFmpeg non trovato: {explicit} (config.ffmpeg o --ffmpeg PATH)",
            f"FFmpeg not found: {explicit} (config.ffmpeg or --ffmpeg PATH)",
        ))
    for name in ("ffmpeg", "ffmpeg.exe"):
        found = shutil.which(name)
        if found:
            return found
    for path in FFMPEG_FALLBACK_PATHS:
        if Path(path).is_file():
            return path
    raise FileNotFoundError(_msg(
        lang,
        "FFmpeg non trovato. Impostare config.ffmpeg nel JSON oppure installarlo "
        "(Windows: winget install Gyan.FFmpeg | Linux: sudo apt install ffmpeg)",
        "FFmpeg not found. Set config.ffmpeg in the JSON or install it "
        "(Windows: winget install Gyan.FFmpeg | Linux: sudo apt install ffmpeg)",
    ))


def _encode_video(
    ffmpeg: str, frames_dir: Path, slide_files: List[Path],
    opts: Dict[str, Any], out_path: Path, audio_path: Optional[Path], lang: str,
) -> None:
    """Codifica le slide in video tramite FFmpeg e sostituisce il file atomicamente."""
    sProc = '_encode_video'
    import subprocess

    concat_file = frames_dir / "concat.txt"
    lines: List[str] = []
    for frame in slide_files:
        escaped = str(frame.resolve()).replace("'", "'\\''")
        lines.append("file '" + escaped + "'")
        lines.append("duration " + f"{opts['slide_duration']:.3f}")
    lines.append("file '" + str(slide_files[-1].resolve()).replace("'", "'\\''") + "'")
    concat_file.write_text("\n".join(lines) + "\n", encoding="utf-8")

    fmt = opts["outformat"]
    crf = opts["crf"]
    tmp_out = out_path.with_name(out_path.stem + ".tmp" + out_path.suffix)
    cmd = [
        ffmpeg, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "concat", "-safe", "0", "-i", str(concat_file),
    ]
    if audio_path is not None:
        cmd += ["-i", str(audio_path.resolve())]
    if fmt == "webm":
        import subprocess
        enc_out = subprocess.run(
            [ffmpeg, "-hide_banner", "-encoders"],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        ).stdout
        if "libvpx-vp9" in enc_out:
            cmd += [
                "-c:v", "libvpx-vp9", "-b:v", "0",
                "-crf", str(max(0, min(63, crf + 9))),
                "-deadline", "good", "-cpu-used", "4",
            ]
        elif "libvpx" in enc_out:
            cmd += ["-c:v", "libvpx", "-b:v", "2M", "-crf", str(max(0, min(51, int(crf))))]
        else:
            raise RuntimeError(_msg(
                lang,
                "Questo FFmpeg non supporta encoder VP8/VP9 per WEBM: aggiornare FFmpeg",
                "This FFmpeg has no VP8/VP9 encoder for WEBM: please update FFmpeg",
            ))
        audio_codec = "libvorbis"
    else:
        cmd += ["-c:v", "libx264", "-crf", str(max(0, min(51, crf))), "-preset", "medium"]
        if fmt == "mp4":
            cmd += ["-movflags", "+faststart"]
        audio_codec = "aac"
    cmd += ["-pix_fmt", "yuv420p", "-r", str(opts["fps"])]
    if audio_path is not None:
        cmd += ["-c:a", audio_codec, "-shortest"]
    cmd += [str(tmp_out)]

    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    except OSError as exc:
        raise RuntimeError(_msg(
            lang,
            f"Impossibile avviare FFmpeg: {exc}",
            f"Unable to start FFmpeg: {exc}",
        )) from exc
    if proc.returncode != 0 or not tmp_out.is_file():
        detail = (proc.stderr or "").strip()[-1200:]
        try:
            tmp_out.unlink()
        except OSError:
            pass
        raise RuntimeError(_msg(
            lang,
            f"FFmpeg fallito (codice {proc.returncode}): {detail}",
            f"FFmpeg failed (code {proc.returncode}): {detail}",
        ))
    os.replace(tmp_out, out_path)


def _validate_video_options(name: str, eff: Dict[str, Any], lang: str) -> Dict[str, Any]:
    """Valida e normalizza i parametri effettivi di un job mdtovideo."""
    sProc = '_validate_video_options'
    safe_name = _sanitize_name(name)
    if not safe_name:
        raise ValueError(_msg(lang, f"Nome job non valido: {name}", f"Invalid job name: {name}"))

    fmt = str(eff.get("outformat") or "mp4").strip().lower()
    if fmt not in OUT_FORMATS:
        raise ValueError(_msg(
            lang,
            f"outformat non valido '{fmt}' per il job '{name}': ammessi mp4, mkv, webm",
            f"Invalid outformat '{fmt}' for job '{name}': allowed mp4, mkv, webm",
        ))
    split = str(eff.get("split") or "heading").strip().lower()
    if split not in SPLIT_MODES:
        raise ValueError(_msg(
            lang,
            f"split non valido '{split}' per il job '{name}': ammessi heading, page, single",
            f"Invalid split '{split}' for job '{name}': allowed heading, page, single",
        ))

    def _to_int(key: str, default: int, minimum: int) -> int:
        try:
            val = int(eff.get(key, default))
        except (TypeError, ValueError) as exc:
            raise ValueError(_msg(
                lang,
                f"Parametro '{key}' non numerico nel job '{name}'",
                f"Non-numeric parameter '{key}' in job '{name}'",
            )) from exc
        if val < minimum:
            raise ValueError(_msg(
                lang,
                f"Parametro '{key}' deve essere >= {minimum} nel job '{name}'",
                f"Parameter '{key}' must be >= {minimum} in job '{name}'",
            ))
        return val

    try:
        slide_duration = float(eff.get("slide_duration", DEFAULT_SLIDE_DURATION))
    except (TypeError, ValueError) as exc:
        raise ValueError(_msg(
            lang,
            f"slide_duration non numerico nel job '{name}'",
            f"Non-numeric slide_duration in job '{name}'",
        )) from exc
    if slide_duration <= 0:
        raise ValueError(_msg(
            lang,
            f"slide_duration deve essere > 0 nel job '{name}'",
            f"slide_duration must be > 0 in job '{name}'",
        ))

    try:
        crf = float(eff.get("crf", 32 if fmt == "webm" else 23))
    except (TypeError, ValueError) as exc:
        raise ValueError(_msg(
            lang,
            f"crf non numerico nel job '{name}'",
            f"Non-numeric crf in job '{name}'",
        )) from exc

    return {
        "name": safe_name,
        "outformat": fmt,
        "width": _to_int("width", DEFAULT_VIDEO_WIDTH, 64) & ~1,
        "height": _to_int("height", DEFAULT_VIDEO_HEIGHT, 64) & ~1,
        "fps": _to_int("fps", DEFAULT_VIDEO_FPS, 1),
        "lines_per_slide": _to_int("lines_per_slide", DEFAULT_LINES_PER_SLIDE, 1),
        "font_size": _to_int("font_size", DEFAULT_FONT_SIZE, 8),
        "margin": _to_int("margin", DEFAULT_MARGIN, 0),
        "slide_duration": slide_duration,
        "split": split,
        "crf": crf,
        "font": eff.get("font"),
        "font_bold": eff.get("font_bold"),
        "font_mono": eff.get("font_mono"),
        "title": str(eff.get("title") or ""),
        "bg_color": _parse_color(eff.get("bg_color", DEFAULT_BG_COLOR), lang),
        "fg_color": _parse_color(eff.get("fg_color", DEFAULT_FG_COLOR), lang),
        "accent_color": _parse_color(eff.get("accent_color", DEFAULT_ACCENT_COLOR), lang),
        "force": bool(eff.get("force", False)),
        "suffix_hash": bool(eff.get("suffix_hash", False)),
    }


def run_mdtovideo(
    params: Optional[List[str]] = None,
    print_fn: Optional[Callable[[str], None]] = None,
    timestamp_fn: Optional[Callable[[], str]] = None,
    lang: str = "it",
) -> int:
    """Esegue la direttiva mdtovideo: converte i Markdown dei job in video."""
    sProc = 'run_mdtovideo'
    params = list(params or [])
    printer = print_fn or print
    ts = timestamp_fn or (lambda: "")
    args = parse_media_args(params, lang)
    lang = args["lang"]

    if args["help"]:
        printer(help_text(lang, "mdtovideo"))
        return 0
    if not args["json"]:
        printer(help_text(lang, "mdtovideo"))
        raise ValueError(_msg(
            lang,
            "Sintassi errata. Uso: mdtovideo <file.json> [opzioni]",
            "Invalid syntax. Usage: mdtovideo <file.json> [options]",
        ))

    config_path = Path(os.path.expanduser(args["json"])).resolve()
    config, jobs, base_dir = _load_config(config_path, lang)
    _log(printer, f"MDTOVIDEO.START: {ts()} - JSON: {config_path} - job: {len(jobs)}")

    if not jobs:
        _log(printer, _msg(lang, "Nessun job presente nel JSON", "No jobs found in JSON"))
        _log(printer, f"MDTOVIDEO.END: {ts()} - generati: 0, saltati: 0, errori: 0")
        return 0

    out_dir = _resolve_path(base_dir, str(args["out_dir"] or config.get("out_dir") or "."))
    out_dir.mkdir(parents=True, exist_ok=True)

    manifest_val: Any = config.get("manifest", "mdtovideo_manifest.csv")
    if args["no_manifest"]:
        manifest_val = False
    elif args["manifest"]:
        manifest_val = args["manifest"]
    manifest_path = _resolve_path(out_dir, str(manifest_val)) if manifest_val else None

    try:
        from PIL import Image, ImageDraw, ImageFont
        pil_image = Image
    except ImportError as exc:
        raise ImportError(_msg(
            lang,
            "Libreria 'Pillow' non installata (necessaria per il rendering delle slide). Installarla con: pip install pillow",
            "Library 'Pillow' not installed (required for slide rendering). Install it with: pip install pillow",
        )) from exc

    ffmpeg_exe = _find_ffmpeg(args["ffmpeg"] or config.get("ffmpeg"), lang, base_dir)
    generated = 0
    skipped = 0
    failures: List[str] = []
    rows: List[Dict[str, Any]] = []

    for idx, job in enumerate(jobs, 1):
        name = str(job.get("name") or f"job_{idx}")
        if job.get("enabled", True) is False:
            skipped += 1
            _log(printer, _msg(
                lang,
                f"job {idx}/{len(jobs)} '{name}' SALTATO (enabled=false)",
                f"job {idx}/{len(jobs)} '{name}' SKIPPED (enabled=false)",
            ))
            continue
        try:
            markdown_val = job.get("markdown")
            if markdown_val is None:
                markdown_val = job.get("markdwon")
            if markdown_val is None or not str(markdown_val).strip():
                raise ValueError(_msg(
                    lang,
                    f"Parametro 'markdown' mancante nel job '{name}'",
                    f"Missing 'markdown' parameter in job '{name}'",
                ))

            md_source = str(markdown_val).strip()
            md_candidate = _resolve_path(base_dir, md_source)
            if md_candidate.is_file() and md_candidate.suffix.lower() in (".md", ".markdown", ".txt"):
                md_text = _read_text_any(md_candidate)
                md_label = str(md_candidate)
            else:
                alt = Path(os.path.expanduser(md_source.strip('"\'')))
                if alt.is_file():
                    md_text = _read_text_any(alt)
                    md_label = str(alt)
                else:
                    md_text = md_source
                    md_label = "<inline>"

            eff = _effective_options(config, job)
            if "outformat" not in eff and config.get("outformat"):
                eff["outformat"] = config["outformat"]
            if args["force"]:
                eff["force"] = True
            if args["suffix_hash"]:
                eff["suffix_hash"] = True
            opts = _validate_video_options(name, eff, lang)
            seed = md_label if md_label != "<inline>" else md_text
            out_path = _resolve_output_path(out_dir, job, opts, seed, lang)
            out_path.parent.mkdir(parents=True, exist_ok=True)

            audio_val = eff.get("audio")
            audio_path = _resolve_path(base_dir, str(audio_val)) if audio_val else None
            if audio_path is not None and not audio_path.is_file():
                raise FileNotFoundError(_msg(
                    lang,
                    f"File audio non trovato: {audio_path}",
                    f"Audio file not found: {audio_path}",
                ))

            _log(printer, _msg(
                lang,
                f"job {idx}/{len(jobs)} '{name}' -> {opts['outformat']} | markdown={md_label}",
                f"job {idx}/{len(jobs)} '{name}' -> {opts['outformat']} | markdown={md_label}",
            ))

            body_size = opts["font_size"]
            fonts = {
                "body": _resolve_font(pil_image, "body", opts["font"], body_size),
                "bold": _resolve_font(pil_image, "bold", opts["font_bold"] or opts["font"], body_size),
                "italic": _resolve_font(pil_image, "body", opts["font"], body_size),
                "mono": _resolve_font(pil_image, "mono", opts["font_mono"], max(10, body_size - 4)),
                "title": _resolve_font(pil_image, "bold", opts["font_bold"] or opts["font"], int(body_size * 1.6)),
                "subtitle": _resolve_font(pil_image, "bold", opts["font_bold"] or opts["font"], int(body_size * 1.3)),
            }
            max_width = max(64, opts["width"] - 2 * opts["margin"] - (opts["margin"] // 4))
            visual_lines: List[Dict[str, Any]] = []
            for block in _parse_markdown_blocks(md_text):
                visual_lines.extend(_wrap_block(block, pil_image, fonts, max_width))

            title_h = fonts["title"].size * 1.35 + 18 if opts["title"] else 0
            max_height = max(64, opts["height"] - 2 * opts["margin"] - title_h)
            slides = _paginate_lines(visual_lines, opts, max_height, fonts["body"].size * 1.5)

            keep_frames = bool(args["keep_frames"] or eff.get("keep_frames", False))
            if keep_frames:
                frames_dir = out_dir / (opts["name"] + "_frames")
                frames_dir.mkdir(parents=True, exist_ok=True)
                temp_ctx = None
            else:
                temp_ctx = tempfile.TemporaryDirectory(prefix="pyt_media_")
                frames_dir = Path(temp_ctx.name)

            try:
                slide_files: List[Path] = []
                for s_idx, slide in enumerate(slides, 1):
                    frame = frames_dir / f"slide_{s_idx:04d}.png"
                    _render_slide(pil_image, slide, opts, fonts, frame)
                    slide_files.append(frame)
                _encode_video(ffmpeg_exe, frames_dir, slide_files, opts, out_path, audio_path, lang)
            finally:
                if temp_ctx is not None:
                    temp_ctx.cleanup()

            data = out_path.read_bytes()
            generated += 1
            _log(printer, _msg(
                lang,
                f"  generato {out_path} ({len(data)} byte, {opts['width']}x{opts['height']}, "
                f"{opts['fps']} fps, {len(slides)} slide)",
                f"  generated {out_path} ({len(data)} bytes, {opts['width']}x{opts['height']}, "
                f"{opts['fps']} fps, {len(slides)} slides)",
            ))
            rows.append({
                "name": opts["name"],
                "markdown": md_label,
                "outformat": opts["outformat"],
                "slides": len(slides),
                "output": str(out_path),
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
                "status": "OK",
            })
        except Exception as exc:
            failures.append(f"{name}: {exc}")
            _log(printer, _msg(
                lang,
                f"ERRORE job {idx}/{len(jobs)} '{name}': {exc}",
                f"ERROR job {idx}/{len(jobs)} '{name}': {exc}",
            ))
            rows.append({
                "name": name,
                "markdown": str(job.get("markdown") or job.get("markdwon") or ""),
                "outformat": str((_effective_options(config, job)).get("outformat") or config.get("outformat") or ""),
                "slides": 0,
                "output": "",
                "bytes": 0,
                "sha256": "",
                "status": "ERROR",
            })

    if manifest_path is not None and rows:
        _write_manifest(manifest_path, rows, VIDEO_MANIFEST_FIELDS)
        _log(printer, _msg(
            lang,
            f"manifest scritto: {manifest_path}",
            f"manifest written: {manifest_path}",
        ))

    _log(printer, _msg(
        lang,
        f"MDTOVIDEO.END: {ts()} - generati: {generated}, saltati: {skipped}, errori: {len(failures)}",
        f"MDTOVIDEO.END: {ts()} - generated: {generated}, skipped: {skipped}, errors: {len(failures)}",
    ))
    if failures:
        raise RuntimeError(_msg(
            lang,
            f"{len(failures)} job falliti: " + "; ".join(failures),
            f"{len(failures)} failed jobs: " + "; ".join(failures),
        ))
    return generated


def main(argv: Optional[List[str]] = None) -> None:
    """Entry point standalone: python pyt_media.py [qrcode|mdtovideo] <file.json> [opzioni]."""
    sProc = 'main'
    args = list(sys.argv[1:] if argv is None else argv)
    lang = os.environ.get("PYT_LANG", "it").strip().lower()
    if not args:
        print(help_text(lang))
        print()
        print(help_text("en" if lang.startswith("it") else "it"))
        return
    first = args[0].strip('"\'').lower()
    if first in ("help", "h", "-h", "--help"):
        print(help_text(lang))
        if "--both" in args:
            print()
            print(help_text("en" if lang.startswith("it") else "it"))
        return
    if first in ("qrcode", "mdtovideo"):
        command = first
        args = args[1:]
    else:
        command = "qrcode"
    try:
        if command == "mdtovideo":
            run_mdtovideo(args, print, None, lang)
        else:
            run_qrcode(args, print, None, lang)
    except Exception as exc:
        print(f"[media] ERRORE: {exc}")
        sys.exit(1)


if __name__ == "__main__":
    main()
