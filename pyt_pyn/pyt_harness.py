#!/usr/bin/env python3
"""pyt_harness.py - Plugin esterno per le direttive orouter e ocode di pyt.

Contiene:
  - orouter models <file.html>                  catalogo modelli OpenRouter
  - ocode models <file.html>                    catalogo modelli OpenCode (models.dev)
  - ocode db.local                              ripristino su disco locale
  - ocode db.gdrive | db.cloud                  sync sessioni via symlink
  - ocode db.compact [gdrive|local]             VACUUM + integrity check di opencode.db
  - ocode server [--host H] [-p PORT] [-w PWD]  server OpenCode remoto
  - ocode client <target> [-p PORT] [-w PWD]    client OpenCode remoto
  - ocode help                                  help bilingue IT/EN

`pyt.py` importa questo modulo con _pyt_ImportPlugin("pyt_harness") e chiama:
  run_orouter(params, print_fn, timestamp_fn, lang)
  run_ocode(params, print_fn, timestamp_fn, lang)
  help_ocode(lang)

Sincronizzazione/compattazione (codice da opencode_cloud.py) e server/client
(codice da ocodesrv.py della chat Gemini) sono integrati qui: nessun programma
esterno viene eseguito. Solo libreria standard, eccetto le dipendenze opzionali
`requests` (orouter) e `openpyxl` (file XLSX).
"""

import ctypes
import datetime
import html as _html
import json
import locale
import os
import re
import shlex
import shutil
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

PLUGIN_DIR = os.path.dirname(os.path.abspath(__file__))

try:
    import requests
except ImportError:
    requests = None

try:
    import openpyxl
except ImportError:
    openpyxl = None



def plugin_missing_message(module_name, folder):
    """Messaggio IT (tradotto in EN da pyt.py) per un plugin mancante."""
    sProc = 'plugin_missing_message'
    return (f"Plugin mancante: {module_name}.py non trovato in {folder}. "
            f"Copiare il file accanto a pyt.py oppure installarlo con pip.")


def _orouter_price_value(pricing, key):
    """Restituisce il prezzo per token come float, oppure None se non disponibile."""
    try:
        return float(pricing.get(key))
    except (TypeError, ValueError):
        return None

def _orouter_price_per_million(value):
    """Formatta un prezzo per token come stringa USD per 1M di token."""
    if value is None:
        return "N/D"
    if value < 0:
        return "Dinamico"
    return f"${value * 1_000_000:.2f}"

def _orouter_pricing_mode(price_in, price_out):
    """Classifica la modalita' di pricing: Gratis, Per token, Dinamico o N/D."""
    if price_in is None or price_out is None:
        return "N/D"
    if price_in < 0 or price_out < 0:
        return "Dinamico"
    if price_in == 0 and price_out == 0:
        return "Gratis"
    return "Per token"

def _orouter_params_from_text(text):
    """Estrae i miliardi di parametri da una stringa (es. 70b, 8x7b)."""
    moe = re.search(r"(\d+(?:\.\d+)?)\s*[x\u00d7]\s*(\d+(?:\.\d+)?)\s*b\b", text, re.IGNORECASE)
    if moe:
        try:
            return float(moe.group(1)) * float(moe.group(2))
        except (TypeError, ValueError):
            pass
    single = re.search(r"(\d+(?:\.\d+)?)\s*b\b", text, re.IGNORECASE)
    if single:
        try:
            return float(single.group(1))
        except (TypeError, ValueError):
            pass
    return None

def _orouter_params_billions(model):
    """Stima i parametri in miliardi da hugging_face_id/id/name, oppure 'N/D'."""
    for key in ("hugging_face_id", "id", "name"):
        text = model.get(key)
        if not text:
            continue
        value = _orouter_params_from_text(str(text))
        if value is not None:
            return f"{value:g}"
    return "N/D"

def _orouter_context_thousands(model):
    """Restituisce la context window in migliaia di token, oppure 'N/D'."""
    value = model.get("context_length")
    if value is None:
        top = model.get("top_provider") or {}
        value = top.get("context_length")
    try:
        value = int(value)
    except (TypeError, ValueError):
        return "N/D"
    if value <= 0:
        return "N/D"
    return f"{round(value / 1000):d}"

def _orouter_created_date(value):
    """Converte il timestamp Unix 'created' in data gg/mm/aaaa, oppure 'N/D'."""
    try:
        timestamp = int(value)
    except (TypeError, ValueError):
        return "N/D"
    if timestamp <= 0:
        return "N/D"
    return datetime.datetime.fromtimestamp(timestamp).strftime("%d/%m/%Y")

def _orouter_build_html(models, coding_ids):
    """Costruisce il documento HTML e restituisce (documento, righe) del report."""
    updated = datetime.datetime.now().strftime("%d/%m/%Y %H:%M")
    free_count = sum(
        1 for m in models
        if (_orouter_price_value(m.get("pricing") or {}, "prompt") == 0
            and _orouter_price_value(m.get("pricing") or {}, "completion") == 0)
    )

    rows = []
    for m in models:
        model_id = str(m.get("id", ""))
        name = str(m.get("name", model_id))
        arch = m.get("architecture") or {}
        in_mod = ", ".join(arch.get("input_modalities") or ["text"])
        out_mod = ", ".join(arch.get("output_modalities") or ["text"])
        modality = str(arch.get("modality") or "") or "N/D"
        top = m.get("top_provider") or {}
        moderated = top.get("is_moderated")
        pricing = m.get("pricing") or {}
        price_in = _orouter_price_value(pricing, "prompt")
        price_out = _orouter_price_value(pricing, "completion")
        is_free = price_in == 0 and price_out == 0
        is_coding = model_id in coding_ids
        rows.append({
            "model_id": model_id,
            "name": name,
            "in_mod": in_mod,
            "out_mod": out_mod,
            "architecture": modality,
            "moderated": moderated,
            "created": _orouter_created_date(m.get("created")),
            "pricing": _orouter_pricing_mode(price_in, price_out),
            "coding": is_coding,
            "free": is_free,
            "cost_in": _orouter_price_per_million(price_in),
            "cost_out": _orouter_price_per_million(price_out),
            "context": _orouter_context_thousands(m),
            "parb": _orouter_params_billions(m),
        })

    rows.sort(key=lambda r: (0 if r["free"] else 1, r["name"].lower(), r["model_id"].lower()))

    body_rows = []
    for r in rows:
        free_badge = '<span class="badge badge-free">Si</span>' if r["free"] else '<span class="badge badge-no">No</span>'
        coding_badge = '<span class="badge badge-coding">Si</span>' if r["coding"] else '<span class="badge badge-no">No</span>'
        if r["moderated"] is True:
            moderated_badge = '<span class="badge badge-coding">Si</span>'
        elif r["moderated"] is False:
            moderated_badge = '<span class="badge badge-no">No</span>'
        else:
            moderated_badge = '<span class="badge badge-no">N/D</span>'
        body_rows.append(
            "<tr>"
            f"<td class=\"modelid\"><code title=\"{_html.escape(r['model_id'])}\">{_html.escape(r['model_id'])}</code></td>"
            f"<td>{free_badge}</td>"
            f"<td>{_html.escape(r['in_mod'])}</td>"
            f"<td>{_html.escape(r['out_mod'])}</td>"
            f"<td class=\"arch\">{_html.escape(r['architecture'])}</td>"
            f"<td>{_html.escape(r['pricing'])}</td>"
            f"<td>{coding_badge}</td>"
            f"<td>{moderated_badge}</td>"
            f"<td>{_html.escape(r['name'])}</td>"
            f"<td class=\"num\">{_html.escape(r['cost_in'])}</td>"
            f"<td class=\"num\">{_html.escape(r['cost_out'])}</td>"
            f"<td class=\"num\">{_html.escape(r['context'])}</td>"
            f"<td class=\"num\">{_html.escape(r['parb'])}</td>"
            f"<td class=\"created\">{_html.escape(r['created'])}</td>"
            "</tr>"
        )

    return f"""<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Catalogo Modelli OpenRouter</title>
<style>
:root {{
  --bg: #f6f8fb;
  --panel: #ffffff;
  --ink: #1b2430;
  --muted: #5b6b7c;
  --line: #dbe3ec;
  --accent: #1f6feb;
  --free-bg: #d8f5e3;
  --free-ink: #116329;
  --code-bg: #eef2f7;
}}
* {{ box-sizing: border-box; }}
body {{
  margin: 0;
  padding: 32px 20px;
  background: var(--bg);
  color: var(--ink);
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
  line-height: 1.45;
}}
header {{ max-width: 1400px; margin: 0 auto 20px; }}
h1 {{ margin: 0 0 6px; font-size: 1.7rem; letter-spacing: -0.02em; }}
.meta {{ margin: 0 0 4px; color: var(--muted); font-size: 0.95rem; }}
.meta strong {{ color: var(--ink); }}
.made {{ margin: 0 0 8px; color: var(--muted); font-size: 0.85rem; }}
.made a {{ color: var(--accent); text-decoration: none; }}
.made a:hover {{ text-decoration: underline; }}
.note {{ margin: 8px 0 0; color: var(--muted); font-size: 0.86rem; }}
main {{ max-width: 1400px; margin: 0 auto; }}
.table-wrap {{
  background: var(--panel);
  border: 1px solid var(--line);
  border-radius: 12px;
  overflow: auto;
  box-shadow: 0 6px 22px rgba(20, 40, 70, 0.06);
}}
table {{ width: 100%; border-collapse: collapse; font-size: 0.89rem; }}
thead th {{
  position: sticky;
  top: 0;
  z-index: 1;
  background: #eef3f9;
  color: #28384a;
  text-align: left;
  padding: 10px 12px;
  border-bottom: 1px solid var(--line);
  white-space: nowrap;
}}
tbody td {{ padding: 9px 12px; border-bottom: 1px solid var(--line); vertical-align: top; }}
tbody tr:nth-child(even) {{ background: #fbfcfe; }}
tbody tr:hover {{ background: #eff6ff; }}
tbody tr:last-child td {{ border-bottom: 0; }}
code {{
  background: var(--code-bg);
  border-radius: 5px;
  padding: 1px 5px;
  font-family: ui-monospace, SFMono-Regular, Consolas, "Liberation Mono", monospace;
  font-size: 0.84rem;
  white-space: nowrap;
}}
.badge {{
  display: inline-block;
  padding: 2px 8px;
  border-radius: 999px;
  font-size: 0.78rem;
  font-weight: 600;
}}
.badge-free {{ background: var(--free-bg); color: var(--free-ink); }}
.badge-coding {{ background: #e4ecff; color: #1c4fd8; }}
.badge-no {{ background: #eef1f5; color: #6b7785; }}
td.num {{ text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }}
th.modelid, td.modelid {{ width: 130px; max-width: 130px; padding-left: 8px; padding-right: 8px; }}
td.modelid code {{ white-space: normal; overflow-wrap: anywhere; word-break: break-word; }}
td.arch {{ max-width: 200px; overflow-wrap: anywhere; word-break: break-word; }}
td.created {{ white-space: nowrap; }}
footer {{ max-width: 1400px; margin: 18px auto 0; color: var(--muted); font-size: 0.8rem; }}
@media (max-width: 720px) {{
  body {{ padding: 18px 10px; }}
  h1 {{ font-size: 1.35rem; }}
  table {{ font-size: 0.82rem; }}
}}
</style>
</head>
<body>
<header>
  <h1>Catalogo Modelli OpenRouter</h1>
  <p class="made">Made from <a href="https://github.com/ntgcorp/adminscripts" target="_blank" rel="noopener">ntgcorp\\adminscripts\\pyt</a></p>
  <p class="meta">Aggiornato il <strong>{updated}</strong> &middot; Totale modelli: <strong>{len(models)}</strong> &middot; Gratuiti: <strong>{free_count}</strong></p>
  <p class="note">Prezzi in USD per 1 milione di token (Input / Output). La colonna <strong>Pricing</strong> indica la modalita' tariffaria; <strong>Coding</strong> segnala i modelli della categoria Programming di OpenRouter; <strong>Architecture</strong> riporta la modalita' I/O compatta; <strong>Moderated</strong> il flag del provider; <strong>Created</strong> la data di inserimento in OpenRouter. <strong>Context</strong> = context window in migliaia di token; <strong>Parb</strong> = parametri in miliardi (dedotti da nome/id quando non forniti dall'API).</p>
</header>
<main>
<div class="table-wrap">
<table>
<thead>
<tr>
<th class="modelid">ModelId</th>
<th>Free</th>
<th>Input</th>
<th>Output</th>
<th>Architecture</th>
<th>Pricing</th>
<th>Coding</th>
<th>Moderated</th>
<th>Model Name</th>
<th>Costo Input (/1M)</th>
<th>Costo Output (/1M)</th>
<th>Context (k)</th>
<th>Parb (B)</th>
<th>Created</th>
</tr>
</thead>
<tbody>
{chr(10).join(body_rows)}
</tbody>
</table>
</div>
</main>
<footer>Report generato da pyt orouter models &middot; {updated}</footer>
</body>
</html>
""", rows

def _orouter_write_xlsx(rows, xlsx_file):
    """Scrive le righe del report in un file XLSX (solo tabella, senza intestazioni)."""
    workbook = openpyxl.Workbook()
    sheet = workbook.active
    sheet.title = "Modelli"
    sheet.append([
        "ModelId", "Free", "Input", "Output", "Architecture", "Pricing",
        "Coding", "Moderated", "Model Name", "Costo Input (/1M)",
        "Costo Output (/1M)", "Context (k)", "Parb (B)", "Created",
    ])
    for r in rows:
        if r["moderated"] is True:
            moderated = "Si"
        elif r["moderated"] is False:
            moderated = "No"
        else:
            moderated = "N/D"
        sheet.append([
            r["model_id"],
            "Si" if r["free"] else "No",
            r["in_mod"],
            r["out_mod"],
            r["architecture"],
            r["pricing"],
            "Si" if r["coding"] else "No",
            moderated,
            r["name"],
            r["cost_in"],
            r["cost_out"],
            r["context"],
            r["parb"],
            r["created"],
        ])
    workbook.save(xlsx_file)

def run_orouter(params, print_fn, timestamp_fn, lang):
    """Genera un report HTML e un file Excel del catalogo modelli OpenRouter (sottocomando models)."""
    if len(params) != 2:
        raise ValueError("Sintassi errata. Uso: orouter models <file.html>")

    subcommand = params[0].strip('"\'').lower()
    if subcommand != "models":
        raise ValueError(f"Sottocomando orouter non riconosciuto: {subcommand}. Uso: orouter models <file.html>.")

    out_file = params[1].strip('"\'')
    if not out_file:
        raise ValueError("Sintassi errata. Uso: orouter models <file.html>")

    if requests is None:
        raise ImportError("Libreria requests non installata. Installarla con: pip install requests")
    if openpyxl is None:
        raise ImportError("Libreria openpyxl non installata. Installarla con: pip install openpyxl")

    # Fase 1: elenco completo dei modelli (testo, immagini, audio, ecc.)
    print_fn(f"[{timestamp_fn()}] Fase 1: Lettura elenco modelli OpenRouter")
    try:
        response = requests.get(
            "https://openrouter.ai/api/v1/models?output_modalities=all",
            timeout=30
        )
        if response.status_code != 200:
            raise RuntimeError(f"Errore API OpenRouter: {response.status_code} - {response.text}")
        models = response.json().get("data", [])
    except requests.exceptions.Timeout:
        raise RuntimeError("Timeout durante la chiamata API OpenRouter")
    except requests.exceptions.RequestException as e:
        raise RuntimeError(f"Errore di connessione API OpenRouter: {e}")
    except (ValueError, AttributeError) as e:
        raise RuntimeError(f"Risposta API OpenRouter non valida: {e}")

    if not models:
        raise RuntimeError("Nessun modello ricevuto dall'API OpenRouter")

    # Fase 2: modelli della categoria programming (facoltativa)
    print_fn(f"[{timestamp_fn()}] Fase 2: Lettura modelli coding OpenRouter")
    coding_ids = set()
    try:
        coding_response = requests.get(
            "https://openrouter.ai/api/v1/models?category=programming",
            timeout=30
        )
        if coding_response.status_code == 200:
            coding_ids = {m.get("id") for m in coding_response.json().get("data", [])}
    except requests.exceptions.RequestException:
        # La colonna Coding e' informativa: un errore non blocca il report.
        coding_ids = set()

    # Fase 3: costruzione tabella HTML
    print_fn(f"[{timestamp_fn()}] Fase 3: Generazione tabella HTML")
    document, rows = _orouter_build_html(models, coding_ids)
    xlsx_file = os.path.splitext(out_file)[0] + ".xlsx"

    # Fase 4: scrittura file
    print_fn(f"[{timestamp_fn()}] Fase 4: Scrittura file HTML {out_file}")
    try:
        with open(out_file, "w", encoding="utf-8") as f:
            f.write(document)
    except Exception as e:
        raise RuntimeError(f"Errore durante la scrittura del file: {e}")

    # Fase 5: scrittura file Excel
    print_fn(f"[{timestamp_fn()}] Fase 5: Scrittura file Excel {xlsx_file}")
    try:
        _orouter_write_xlsx(rows, xlsx_file)
    except Exception as e:
        raise RuntimeError(f"Errore durante la scrittura del file Excel: {e}")

    print_fn(f"File HTML generato con successo: {out_file} ({len(models)} modelli)")
    print_fn(f"File Excel generato con successo: {xlsx_file} ({len(models)} modelli)")


def _ocode_fetch_catalog():
    """Scarica il catalogo completo da https://models.dev/api.json (solo libreria standard)."""
    sProc = '_ocode_fetch_catalog'
    url = "https://models.dev/api.json"
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))

def _ocode_price_value(pricing, key):
    """Restituisce il prezzo per token come float, oppure None se non disponibile."""
    sProc = '_ocode_price_value'
    try:
        return float(pricing.get(key))
    except (TypeError, ValueError):
        return None

def _ocode_price_per_million(value):
    """Formatta un prezzo per token come stringa USD per 1 milione di token."""
    sProc = '_ocode_price_per_million'
    if value is None:
        return "N/D"
    if value < 0:
        return "Dinamico"
    return f"${value * 1_000_000:.2f}"

def _ocode_pricing_mode(price_in, price_out):
    """Classifica la modalita' di pricing: Gratis, Per token, Dinamico o N/D."""
    sProc = '_ocode_pricing_mode'
    if price_in is None or price_out is None:
        return "N/D"
    if price_in < 0 or price_out < 0:
        return "Dinamico"
    if price_in == 0 and price_out == 0:
        return "Gratis"
    return "Per token"

def _ocode_context_thousands(value):
    """Restituisce la context window in migliaia di token, oppure 'N/D'."""
    sProc = '_ocode_context_thousands'
    try:
        ctx = int(value)
    except (TypeError, ValueError):
        return "N/D"
    if ctx <= 0:
        return "N/D"
    return f"{round(ctx / 1000):d}"

def _ocode_created_date(value):
    """Converte una data AAAA-MM-GG in gg/mm/aaaa, altrimenti 'N/D'."""
    sProc = '_ocode_created_date'
    if not value or not isinstance(value, str):
        return "N/D"
    if len(value) == 10 and "-" in value:
        parts = value.split("-")
        return f"{parts[2]}/{parts[1]}/{parts[0]}"
    return value

def _ocode_build_html(catalog):
    """Costruisce il documento HTML del catalogo models.dev e lo restituisce."""
    sProc = '_ocode_build_html'
    sResult = ''
    updated = datetime.datetime.now().strftime("%d/%m/%Y %H:%M")
    rows = []
    free_count = 0

    for prov_id, prov_data in sorted(catalog.items()):
        if not isinstance(prov_data, dict):
            continue
        prov_name = prov_data.get("name", prov_id)
        models = prov_data.get("models", {})
        if not isinstance(models, dict):
            continue

        for mod_id, m in sorted(models.items()):
            if not isinstance(m, dict):
                continue
            full_id = f"{prov_id}/{mod_id}"
            name = f"{prov_name}: {m.get('name', mod_id)}"

            cost = m.get("cost") or {}
            c_in = cost.get("input")
            c_out = cost.get("output")

            is_free = (c_in == 0 and c_out == 0) or ":free" in str(mod_id)
            if is_free:
                free_count += 1

            modalities = m.get("modalities") or {}
            in_list = modalities.get("input") or ["text"]
            out_list = modalities.get("output") or ["text"]
            arch = f"{'+'.join(in_list)}->{'+'.join(out_list)}"

            limit = m.get("limit") or {}
            ctx = limit.get("context")
            ctx_str = _ocode_context_thousands(ctx)

            tool_call = bool(m.get("tool_call"))
            reasoning = bool(m.get("reasoning"))
            created = _ocode_created_date(m.get("release_date") or m.get("last_updated"))

            cost_in_str = _ocode_price_per_million(c_in)
            cost_out_str = _ocode_price_per_million(c_out)
            pricing_str = _ocode_pricing_mode(c_in, c_out)

            rows.append({
                "is_free": is_free,
                "full_id": full_id,
                "in_str": ", ".join(in_list),
                "out_str": ", ".join(out_list),
                "arch": arch,
                "pricing": pricing_str,
                "tool_call": tool_call,
                "reasoning": reasoning,
                "name": name,
                "cost_in": cost_in_str,
                "cost_out": cost_out_str,
                "ctx": ctx_str,
                "created": created,
            })

    # Ordina mettendo i modelli gratuiti in cima, poi alfabeticamente per ModelId
    rows.sort(key=lambda r: (not r["is_free"], r["full_id"].lower()))

    tr_html = []
    for r in rows:
        badge_free = '<span class="badge badge-free">Si</span>' if r["is_free"] else '<span class="badge badge-no">No</span>'
        badge_tools = '<span class="badge badge-coding">Si</span>' if r["tool_call"] else '<span class="badge badge-no">No</span>'
        badge_reas = '<span class="badge badge-coding">Si</span>' if r["reasoning"] else '<span class="badge badge-no">No</span>'

        tr_html.append(
            f'<tr>'
            f'<td class="modelid"><code title="{_html.escape(r["full_id"])}">{_html.escape(r["full_id"])}</code></td>'
            f'<td>{badge_free}</td>'
            f'<td>{_html.escape(r["in_str"])}</td>'
            f'<td>{_html.escape(r["out_str"])}</td>'
            f'<td class="arch">{_html.escape(r["arch"])}</td>'
            f'<td>{_html.escape(r["pricing"])}</td>'
            f'<td>{badge_tools}</td>'
            f'<td>{badge_reas}</td>'
            f'<td>{_html.escape(r["name"])}</td>'
            f'<td class="num">{_html.escape(r["cost_in"])}</td>'
            f'<td class="num">{_html.escape(r["cost_out"])}</td>'
            f'<td class="num">{_html.escape(r["ctx"])}</td>'
            f'<td class="created">{_html.escape(r["created"])}</td>'
            f'</tr>'
        )

    sResult = f"""<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Catalogo Modelli OpenCode (Models.dev)</title>
<style>
:root {{
  --bg: #f6f8fb; --panel: #ffffff; --ink: #1b2430; --muted: #5b6b7c;
  --line: #dbe3ec; --accent: #1f6feb; --free-bg: #d8f5e3; --free-ink: #116329; --code-bg: #eef2f7;
}}
* {{ box-sizing: border-box; }}
body {{ margin: 0; padding: 32px 20px; background: var(--bg); color: var(--ink); font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; line-height: 1.45; }}
header {{ max-width: 1400px; margin: 0 auto 20px; }}
h1 {{ margin: 0 0 6px; font-size: 1.7rem; letter-spacing: -0.02em; }}
.meta {{ margin: 0 0 4px; color: var(--muted); font-size: 0.95rem; }}
.meta strong {{ color: var(--ink); }}
.note {{ margin: 8px 0 0; color: var(--muted); font-size: 0.86rem; }}
main {{ max-width: 1400px; margin: 0 auto; }}
.table-wrap {{ background: var(--panel); border: 1px solid var(--line); border-radius: 12px; overflow: auto; box-shadow: 0 6px 22px rgba(20, 40, 70, 0.06); }}
table {{ width: 100%; border-collapse: collapse; font-size: 0.89rem; }}
thead th {{ position: sticky; top: 0; z-index: 1; background: #eef3f9; color: #28384a; text-align: left; padding: 10px 12px; border-bottom: 1px solid var(--line); white-space: nowrap; }}
tbody td {{ padding: 9px 12px; border-bottom: 1px solid var(--line); vertical-align: top; }}
tbody tr:nth-child(even) {{ background: #fbfcfe; }}
tbody tr:hover {{ background: #eff6ff; }}
code {{ background: var(--code-bg); border-radius: 5px; padding: 1px 5px; font-family: ui-monospace, SFMono-Regular, Consolas, monospace; font-size: 0.84rem; }}
.badge {{ display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 0.78rem; font-weight: 600; }}
.badge-free {{ background: var(--free-bg); color: var(--free-ink); }}
.badge-coding {{ background: #e4ecff; color: #1c4fd8; }}
.badge-no {{ background: #eef1f5; color: #6b7785; }}
td.num {{ text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }}
th.modelid, td.modelid {{ width: 180px; max-width: 220px; }}
td.modelid code {{ white-space: normal; overflow-wrap: anywhere; word-break: break-word; }}
td.arch {{ max-width: 200px; overflow-wrap: anywhere; }}
td.created {{ white-space: nowrap; }}
</style>
</head>
<body>
<header>
  <h1>Catalogo Modelli OpenCode</h1>
  <p class="meta">Aggiornato il <strong>{updated}</strong> &middot; Totale modelli: <strong>{len(rows)}</strong> &middot; Gratuiti: <strong>{free_count}</strong></p>
  <p class="note">Fonte: <code>https://models.dev/api.json</code>. Prezzi in USD per 1M token. <strong>Tool Call</strong> indica il supporto alle chiamate funzione (essenziale per gli agenti OpenCode); <strong>Reasoning</strong> indica i modelli con thinking/reasoning nativo.</p>
</header>
<main>
<div class="table-wrap">
<table>
<thead>
<tr>
<th class="modelid">Provider / ModelId</th>
<th>Free</th>
<th>Input</th>
<th>Output</th>
<th>Architecture</th>
<th>Pricing</th>
<th>Tool Call</th>
<th>Reasoning</th>
<th>Model Name</th>
<th>Costo Input (/1M)</th>
<th>Costo Output (/1M)</th>
<th>Context (k)</th>
<th>Release</th>
</tr>
</thead>
<tbody>
{''.join(tr_html)}
</tbody>
</table>
</div>
</main>
</body>
</html>
"""
    return sResult, rows

def _ocode_write_xlsx(rows, xlsx_file):
    """Scrive le righe del report in un file XLSX (solo tabella, senza intestazioni)."""
    sProc = '_ocode_write_xlsx'
    workbook = openpyxl.Workbook()
    sheet = workbook.active
    sheet.title = "Modelli"
    sheet.append([
        "Provider / ModelId", "Free", "Input", "Output", "Architecture", "Pricing",
        "Tool Call", "Reasoning", "Model Name", "Costo Input (/1M)",
        "Costo Output (/1M)", "Context (k)", "Release",
    ])
    for r in rows:
        sheet.append([
            r["full_id"],
            "Si" if r["is_free"] else "No",
            r["in_str"],
            r["out_str"],
            r["arch"],
            r["pricing"],
            "Si" if r["tool_call"] else "No",
            "Si" if r["reasoning"] else "No",
            r["name"],
            r["cost_in"],
            r["cost_out"],
            r["ctx"],
            r["created"],
        ])
    workbook.save(xlsx_file)

def help_ocode(lang):
    """Help bilingue (IT/EN) della direttiva ocode."""
    sProc = 'help_ocode'
    if lang == "it":
        return (
            "ocode - Catalogo modelli OpenCode, sessioni/DB e server remoto\n"
            "\n"
            "Uso:\n"
            "  ocode models <file.html>           report HTML + XLSX del catalogo (models.dev)\n"
            "  ocode db.local                     ripristina OpenCode su disco locale\n"
            "  ocode db.gdrive | db.cloud         sincronizza le sessioni via symlink\n"
            "  ocode db.compact [gdrive|local]    compatta opencode.db con VACUUM (default: gdrive)\n"
            "  ocode server [--host H] [-p PORT] [-w PWD] [extra...]\n"
            "                                     avvia OpenCode come server (0.0.0.0:4096)\n"
            "  ocode client <target> [-p PORT] [-w PWD] [extra...]\n"
            "                                     connette il client al server (porta 4096)\n"
            "  ocode help                         mostra questo aiuto\n"
            "\n"
            "Parametri db.*:\n"
            "  -cf, --cloud-folder <cartella>     cartella cloud (default: " + OC_DEFAULT_CLOUD_STR + ")\n"
            "  --target cloud|local              solo per db.compact ('gdrive' = alias di 'cloud')\n"
            "\n"
            "Parametri server/client:\n"
            "  --host H                           ascolto (solo server, default 0.0.0.0)\n"
            "  -p, --port PORT                    porta (default 4096)\n"
            "  -w, --password PWD                 password (sovrascrive NTJOBS_OCODE_PWD)\n"
            "  <target>                           IP, hostname o URL del server (solo client)\n"
            "  [extra...]                         parametri extra inoltrati a opencode\n"
            "\n"
            "Variabili d'ambiente:\n"
            "  NTJOBS_OCODE_CMD                   comando opencode, obbligatorio per server/client\n"
            "  NTJOBS_OCODE_PWD                   password predefinita (opzionale)\n"
            "\n"
            "Note:\n"
            "  - Su Windows db.local e db.gdrive/db.cloud richiedono un terminale Amministratore.\n"
            "  - Tutto il codice e' integrato in pyt_harness.py: nessun programma esterno.\n"
            "  - db.compact chiude i processi OpenCode attivi e lavora su una copia temporanea.\n"
        )
    return (
        "ocode - OpenCode model catalog, session/DB management and remote server\n"
        "\n"
        "Usage:\n"
        "  ocode models <file.html>           HTML + XLSX report of the catalog (models.dev)\n"
        "  ocode db.local                     restore OpenCode on local disk\n"
        "  ocode db.gdrive | db.cloud         sync sessions to a cloud folder via symlink\n"
        "  ocode db.compact [gdrive|local]    compact opencode.db with VACUUM (default: gdrive)\n"
        "  ocode server [--host H] [-p PORT] [-w PWD] [extra...]\n"
        "                                     start OpenCode as server (0.0.0.0:4096)\n"
        "  ocode client <target> [-p PORT] [-w PWD] [extra...]\n"
        "                                     connect the client to the server (port 4096)\n"
        "  ocode help                         show this help\n"
        "\n"
        "db.* parameters:\n"
        "  -cf, --cloud-folder <folder>       cloud folder (default: " + OC_DEFAULT_CLOUD_STR + ")\n"
        "  --target cloud|local              db.compact only ('gdrive' is an alias of 'cloud')\n"
        "\n"
        "server/client parameters:\n"
        "  --host H                           bind address (server only, default 0.0.0.0)\n"
        "  -p, --port PORT                    port (default 4096)\n"
        "  -w, --password PWD                 password (overrides NTJOBS_OCODE_PWD)\n"
        "  <target>                           server IP, hostname or URL (client only)\n"
        "  [extra...]                         extra arguments forwarded to opencode\n"
        "\n"
        "Environment variables:\n"
        "  NTJOBS_OCODE_CMD                   opencode command, required for server/client\n"
        "  NTJOBS_OCODE_PWD                   default password (optional)\n"
        "\n"
        "Notes:\n"
        "  - On Windows db.local and db.gdrive/db.cloud require an Administrator terminal.\n"
        "  - All code is integrated in pyt_harness.py: no external program is executed.\n"
        "  - db.compact closes active OpenCode processes and works on a local temp copy.\n"
    )

def run_ocode(params, print_fn, timestamp_fn, lang):
    """Catalogo modelli OpenCode (models) e gestione sessioni/DB (db.*).

    Sottocomandi:
      ocode models <file.html>          report HTML + XLSX del catalogo models.dev
      ocode db.local                    ripristino dati su disco locale
      ocode db.gdrive | db.cloud        sync sessioni verso cartella cloud via symlink
      ocode db.compact [gdrive|local]   VACUUM + integrity check di opencode.db
      ocode help                        help bilingue IT/EN
    """
    sProc = 'run_ocode'
    if not params:
        print(help_ocode(lang))
        return

    subcommand = params[0].strip('"\'').lower()

    if subcommand in ("help", "h", "-h", "--help"):
        print(help_ocode(lang))
        return

    if subcommand in ("db.local", "db.gdrive", "db.cloud", "db.compact"):
        extra = [p.strip('"\'') for p in params[1:]]
        if subcommand == "db.local":
            _oc_main(["local"] + extra, print_fn, lang)
        elif subcommand in ("db.gdrive", "db.cloud"):
            _oc_main(["cloud"] + extra, print_fn, lang)
        else:
            target = "cloud"
            if extra and extra[0].lower() in ("gdrive", "cloud", "local"):
                target = "local" if extra[0].lower() == "local" else "cloud"
                extra = extra[1:]
            _oc_main(["compact", "--target", target] + extra, print_fn, lang)
        return

    if subcommand in ("server", "client"):
        rc = _oc_run_server_client(subcommand, params[1:], print_fn, lang)
        if rc != 0:
            raise RuntimeError(_ocs("err_rc", lang, rc=rc))
        return

    if subcommand != "models":
        raise ValueError(
            f"Sottocomando ocode non riconosciuto: {subcommand}. "
            "Uso: ocode models <file.html> | ocode db.local | ocode db.gdrive | "
            "db.cloud | ocode db.compact [gdrive|local] | ocode server | ocode client | ocode help."
        )

    if len(params) != 2:
        raise ValueError("Sintassi errata. Uso: ocode models <file.html>")

    out_file = params[1].strip('"\'')
    if not out_file:
        raise ValueError("Sintassi errata. Uso: ocode models <file.html>")

    # Phase 1: read catalog from models.dev
    print_fn(f"[{timestamp_fn()}] Phase 1: Reading catalog from models.dev")
    try:
        catalog = _ocode_fetch_catalog()
    except urllib.error.URLError as e:
        raise RuntimeError(f"Connection error to models.dev API: {e}")
    except json.JSONDecodeError as e:
        raise RuntimeError(f"Invalid response from models.dev API: {e}")
    except Exception as e:
        raise RuntimeError(f"Error reading models.dev catalog: {e}")

    if not catalog:
        raise RuntimeError("No models received from models.dev")

    # Phase 2: build HTML table
    print_fn(f"[{timestamp_fn()}] Phase 2: Generating HTML table")
    document, rows = _ocode_build_html(catalog)
    xlsx_file = os.path.splitext(out_file)[0] + ".xlsx"

    # Phase 3: write HTML file
    print_fn(f"[{timestamp_fn()}] Phase 3: Writing HTML file {out_file}")
    try:
        with open(out_file, "w", encoding="utf-8") as f:
            f.write(document)
    except Exception as e:
        raise RuntimeError(f"Error writing file: {e}")

    # Phase 4: write Excel file
    print_fn(f"[{timestamp_fn()}] Phase 4: Writing Excel file {xlsx_file}")
    try:
        _ocode_write_xlsx(rows, xlsx_file)
    except Exception as e:
        raise RuntimeError(f"Error writing Excel file: {e}")

    print_fn(f"HTML file generated successfully: {out_file}")
    print_fn(f"Excel file generated successfully: {xlsx_file}")


# ============================================================================
# INTEGRAZIONE DI opencode_cloud.py - SYNC SESSIONI E COMPATTAZIONE DB
# ============================================================================
# Il blocco seguente riproduce le funzionalita' di opencode_cloud.py
# (sincronizzazione Locale <-> Cloud via symlink e VACUUM di opencode.db),
# copiandone il codice il piu' fedelmente possibile. Adattamenti necessari
# all'integrazione nel plugin: output instradato a print_fn, sys.exit(1)
# sostituito da eccezioni gestite da pyt.py e lingua ereditata da PYT_LANG.

IS_WINDOWS = os.name == "nt"

OC_DEFAULT_CLOUD_STR = r"\\100.119.200.115\clouddrive\opencode_data"
OC_LOCAL_PARENT = Path.home() / ".local" / "share"
OC_LOCAL_DIR = OC_LOCAL_PARENT / "opencode"

OC_TEMP_DIR = Path(tempfile.gettempdir())
OC_BACKUP_VACUUM = OC_TEMP_DIR / "opencode_pre_vacuum.db"
OC_WORK_DB = OC_TEMP_DIR / "opencode_work.db"

OC_IGNORED_FILES = {
    "opencode_cloud.cmd",
    "opencode_cloud.py",
    "desktop.ini",
    "thumbs.db",
}
OC_PROCESS_NAMES = ("opencode.exe", "opencode-cli.exe") if IS_WINDOWS else ("opencode", "opencode-cli")


def _oc_detect_language() -> str:
    """Rileva IT/EN da ambiente, lingua UI Windows e locale (codice di opencode_cloud.py)."""
    for env_var in ("LC_ALL", "LC_MESSAGES", "LANG"):
        val = os.environ.get(env_var, "").strip().lower()
        if val:
            if val.startswith("it"):
                return "it"
            if val not in ("c", "posix"):
                return "en"

    if IS_WINDOWS:
        try:
            lang_id = ctypes.windll.kernel32.GetUserDefaultUILanguage()
            if (lang_id & 0x3FF) == 0x10:
                return "it"
        except Exception:
            pass

    try:
        loc = locale.getlocale()[0]
        if not loc:
            locale.setlocale(locale.LC_ALL, "")
            loc = locale.getlocale()[0]
        if loc and loc.lower().startswith(("it", "italian")):
            return "it"
    except Exception:
        pass

    return "en"


OC_LANG = _oc_detect_language()

OC_STRINGS = {
    "it": {
        "cli_desc": "Gestione migrazione sessioni OpenCode (Locale <-> Cloud SMB) e compattazione DB.",
        "cli_cmd_help": "Comando da eseguire",
        "cli_cf_help": "Cartella remota/cloud di destinazione (default: {default})",
        "cli_cloud_help": "Attiva o sposta la sincronizzazione sulla cartella cloud tramite symlink.\nSu Windows richiede terminale avviato come Amministratore.",
        "cli_local_help": "Disattiva sincronizzazione e ripristina i dati in locale.\nSu Windows richiede terminale avviato come Amministratore.",
        "cli_compact_help": "Compatta opencode.db tramite VACUUM su area temporanea locale con verifica integrita'.",
        "cli_target_help": "Database da compattare: 'cloud' (default) oppure 'local'.",
        "hdr_cmd": "OPENCODE_CLOUD - Comando: [{cmd}]",
        "info_os": "[INFO] Sistema        : {os_name}",
        "info_user": "[INFO] Utente         : {user}",
        "info_local": "[INFO] Cartella Locale: {path}",
        "info_cloud": "[INFO] Cartella Cloud : {path}",
        "info_unc_resolved": "[INFO] Mount Linux rilevato per {unc} -> {resolved}",
        "chk_admin": "[INFO] Verifica privilegi di Amministratore...",
        "err_admin": "  [ERRORE] Privilegi insufficienti per creare o rimuovere symlink su Windows.\n  Apri il Prompt dei Comandi (CMD) o PowerShell come Amministratore e riprova.",
        "ok_admin": "  [OK] Privilegi di Amministratore confermati.\n",
        "warn_root_linux": "[AVVISO] Stai eseguendo lo script come root (sudo): la cartella locale punta a {path}.\n         Su Linux non serve sudo per creare symlink nella propria home.\n",
        "chk_cloud": "[INFO] Verifica accesso alla condivisione Cloud ({path})...",
        "err_cloud_win": "  [ERRORE] Condivisione {path} non raggiungibile.\n  Verifica la connessione (es. Tailscale) e che la share sia accessibile in Esplora File.",
        "err_cloud_linux": "  [ERRORE] Su Linux il percorso UNC {unc} non risulta montato.\n  Il kernel Linux non puo' creare symlink diretti a percorsi \\\\host\\share non montati.\n  Monta prima la share (es. sudo mount -t cifs //100.119.200.115/{share} /mnt/{share} ...)\n  oppure aprila dal File Manager (smb://100.119.200.115/{share}) e riprova.",
        "ok_cloud": "  [OK] Percorso Cloud accessibile ({path}).\n",
        "chk_proc": "[INFO] Controllo e chiusura processi OpenCode attivi...",
        "act_kill": "  [AZIONE] Terminazione processo attivo: {proc}...",
        "ok_proc": "  [OK] Nessun processo OpenCode in esecuzione.\n",
        "cl_step1": "[STEP 1/2] Verifica stato attuale (Symlink e dati su Cloud)...",
        "cl_already": "  [OK] Il link simbolico verso Cloud e' GIA' attivo e punta alla destinazione richiesta:\n       {src} -> {dst}",
        "cl_switch_detected": "  [CAMBIO DESTINAZIONE] Symlink esistente puntato a una cartella diversa:\n       Attuale : {old}\n       Nuova   : {new}",
        "cl_switch_migrate": "  [AZIONE] Migrazione dati dalla vecchia destinazione alla nuova cartella Cloud...",
        "cl_switch_no_old_data": "  [INFO] Nessun dato nella vecchia destinazione (o non raggiungibile). Inizializzo nuova destinazione.",
        "cl_switch_client": "  [MODALITA' CLIENT] Dati condivisi gia' presenti nella nuova destinazione.\n  [INFO] Salto la migrazione per non sovrascrivere i dati esistenti.",
        "cl_switch_unlink": "  [AZIONE] Rimozione vecchio symlink (i dati precedenti restano intatti come backup)...",
        "cl_master": "  [MODALITA' MASTER] Nessun database/sessione rilevato su Cloud.",
        "cl_copying": "  [AZIONE] Copia sessioni locali verso Cloud in corso...",
        "cl_copied": "  [OK] Copiati {count} file su Cloud.",
        "cl_empty_local": "  [INFO] Cartella locale vuota o assente. Inizializzo collegamento vuoto.",
        "cl_client": "  [MODALITA' CLIENT] Dati condivisi gia' presenti su Cloud.\n  [INFO] Salto la copia per non sovrascrivere i dati esistenti su Cloud.",
        "cl_bak": "  [AZIONE] Sposto cartella locale in backup: {name}...",
        "err_ren": "  [ERRORE] Impossibile rinominare {path}: {exc}\n  Un file e' ancora bloccato da un processo. Chiudi eventuali terminali e riprova.",
        "ok_bak": "  [OK] Backup creato in: {path}",
        "cl_step2": "\n[STEP 2/2] Creazione collegamento simbolico verso Cloud...",
        "err_symlink": "  [ERRORE] Creazione symlink fallita: {exc}",
        "cl_done": "\n[COMPLETATO] OpenCode ora lavora su Cloud:\n  {src} -> {dst}",
        "loc_step1": "[STEP 1/2] Verifica stato locale e rimozione collegamento simbolico...",
        "loc_already": "  [OK] OpenCode e' GIA' in modalita' locale (nessun symlink presente).\n  [INFO] Nessuna sovrascrittura eseguita per proteggere i dati locali esistenti.",
        "loc_no_sym": "  [INFO] Nessun symlink presente e cartella locale vuota/assente. Procedo al ripristino.",
        "err_no_cloud_data": "  [ERRORE] Nessun dato valido trovato in {path}.\n  Symlink mantenuto per evitare di lasciare OpenCode senza sessioni.",
        "loc_rm_sym": "  [AZIONE] Rimozione symlink {path} (i dati su Cloud restano intatti)...",
        "err_rm_sym": "  [ERRORE] Impossibile rimuovere il symlink: {exc}",
        "ok_rm_sym": "  [OK] Symlink rimosso.",
        "loc_step2": "\n[STEP 2/2] Ripristino dati da Cloud a disco locale...",
        "warn_no_data": "  [AVVISO] Nessun dato valido trovato su {path}.",
        "loc_copied": "  [OK] Copiati {count} file in locale.",
        "loc_done": "\n[COMPLETATO] OpenCode ora lavora al 100% su disco locale:",
        "loc_db_info": "  Database locale: {path} ({mb:.2f} MB)",
        "cmp_step1": "[STEP 1/3] Verifica database target ({target})...",
        "err_no_db": "  [ERRORE] Database non trovato: {path}",
        "ok_db": "  [OK] Database trovato: {path}\n",
        "cmp_recover": "  [RECUPERO] Rilevato journal di precedente interruzione.\n  [AZIONE] Ripristino backup integro da {path}...",
        "ok_recover": "  [OK] Backup ripristinato.\n",
        "cmp_step2": "[STEP 2/3] Preparazione copia di lavoro su area temporanea locale ({tmp})...",
        "lbl_read_db": "Lettura DB -> area locale",
        "lbl_copy_file": "Copia {name}",
        "lbl_done_in": "100.0% completato in {sec:.1f}s!",
        "cmp_bak": "[{ts}]   Salvataggio backup di sicurezza in {path}...",
        "cmp_step3": "\n[STEP 3/3] Elaborazione SQLite su disco locale...",
        "cmp_wal": "[{ts}]   1/3 Consolidamento log WAL (PRAGMA wal_checkpoint)...",
        "cmp_sub_done": "[{ts}]       Completato in {sec:.1f}s.",
        "cmp_vac": "[{ts}]   2/3 Esecuzione VACUUM su disco locale...",
        "cmp_vac_prog": "[{ts}]       VACUUM in corso... ({sec:.0f}s trascorsi)",
        "cmp_vac_done": "[{ts}]       VACUUM completato in {sec:.1f}s!",
        "cmp_int": "[{ts}]   3/3 Verifica integrita' database (PRAGMA integrity_check)...",
        "cmp_int_ok": "[{ts}]       Integrita' confermata: OK ({sec:.1f}s).",
        "cmp_stat_before": "\n  [OK] Dimensione prima : {mb:.2f} MB",
        "cmp_stat_after": "  [OK] Dimensione dopo  : {mb:.2f} MB",
        "cmp_stat_saved": "  [OK] Spazio liberato  : {mb:.2f} MB\n",
        "lbl_write_db": "Scrittura DB compattato -> {target}",
        "cmp_retry": "\n[{ts}]   File temporaneamente bloccato, tentativo {attempt}/5 tra 2s...",
        "err_cmp": "\n  [ERRORE CRITICO] Compattazione fallita: {exc}\n  Il backup originale integro e' disponibile in: {path}",
        "cmp_done": "\n[COMPLETATO] Compattazione di {path} terminata con successo!",
        "err_missing_cmd": "Comando db.* mancante. Uso: ocode db.local | db.gdrive | db.cloud | db.compact [gdrive|local]",
        "err_unknown_cmd": "Comando db.* non riconosciuto: {cmd}.",
        "err_missing_cf": "Valore mancante per -cf/--cloud-folder.",
        "err_missing_target": "Valore mancante per --target.",
        "err_unknown_param": "Parametro non riconosciuto: {arg}.",
        "err_invalid_target": "Target non valido. Usare 'cloud' (o 'gdrive') oppure 'local'.",
    },
    "en": {
        "cli_desc": "Manage OpenCode session sync (Local <-> Cloud SMB) and SQLite DB compaction.",
        "cli_cmd_help": "Command to execute",
        "cli_cf_help": "Target remote/cloud folder (default: {default})",
        "cli_cloud_help": "Enable or switch sync on the cloud folder via symlink.\nRequires Administrator terminal on Windows.",
        "cli_local_help": "Disable sync and restore OpenCode data to local disk.\nRequires Administrator terminal on Windows.",
        "cli_compact_help": "Compact opencode.db via SQLite VACUUM on local temp storage with integrity check.",
        "cli_target_help": "Target database to compact: 'cloud' (default) or 'local'.",
        "hdr_cmd": "OPENCODE_CLOUD - Command: [{cmd}]",
        "info_os": "[INFO] OS Platform    : {os_name}",
        "info_user": "[INFO] User           : {user}",
        "info_local": "[INFO] Local Folder   : {path}",
        "info_cloud": "[INFO] Cloud Folder   : {path}",
        "info_unc_resolved": "[INFO] Linux mount detected for {unc} -> {resolved}",
        "chk_admin": "[INFO] Checking Administrator privileges...",
        "err_admin": "  [ERROR] Insufficient privileges to create or remove symlinks on Windows.\n  Open Command Prompt (CMD) or PowerShell as Administrator and try again.",
        "ok_admin": "  [OK] Administrator privileges confirmed.\n",
        "warn_root_linux": "[WARNING] Running as root (sudo): local folder points to {path}.\n          On Linux, sudo is not required to create symlinks in your home directory.\n",
        "chk_cloud": "[INFO] Checking Cloud share access ({path})...",
        "err_cloud_win": "  [ERROR] Network share {path} is unreachable.\n  Verify your network/Tailscale connection and ensure the share opens in File Explorer.",
        "err_cloud_linux": "  [ERROR] On Linux, UNC path {unc} is not mounted locally.\n  The Linux kernel cannot symlink directly to unmounted \\\\host\\share paths.\n  Mount the share first (e.g. sudo mount -t cifs //100.119.200.115/{share} /mnt/{share} ...)\n  or open smb://100.119.200.115/{share} in your File Manager and try again.",
        "ok_cloud": "  [OK] Cloud path accessible ({path}).\n",
        "chk_proc": "[INFO] Checking and closing active OpenCode processes...",
        "act_kill": "  [ACTION] Terminating active process: {proc}...",
        "ok_proc": "  [OK] No OpenCode processes running.\n",
        "cl_step1": "[STEP 1/2] Checking current state (Symlink and Cloud data)...",
        "cl_already": "  [OK] Symlink to Cloud is ALREADY active and points to the requested target:\n       {src} -> {dst}",
        "cl_switch_detected": "  [TARGET CHANGE] Existing symlink points to a different folder:\n       Current : {old}\n       New     : {new}",
        "cl_switch_migrate": "  [ACTION] Migrating data from previous target to new Cloud folder...",
        "cl_switch_no_old_data": "  [INFO] No data in previous target (or unreachable). Initializing new target.",
        "cl_switch_client": "  [CLIENT MODE] Shared data already exists in the new target.\n  [INFO] Skipping migration to avoid overwriting existing data.",
        "cl_switch_unlink": "  [ACTION] Removing old symlink (previous data remains intact as backup)...",
        "cl_master": "  [MASTER MODE] No existing database/sessions found on Cloud.",
        "cl_copying": "  [ACTION] Copying local sessions to Cloud...",
        "cl_copied": "  [OK] Copied {count} files to Cloud.",
        "cl_empty_local": "  [INFO] Local folder is empty or missing. Initializing empty link.",
        "cl_client": "  [CLIENT MODE] Shared data already exists on Cloud.\n  [INFO] Skipping upload to avoid overwriting existing Cloud data.",
        "cl_bak": "  [ACTION] Moving local folder to backup: {name}...",
        "err_ren": "  [ERROR] Cannot rename {path}: {exc}\n  A file is still locked by a process. Close any open terminals and retry.",
        "ok_bak": "  [OK] Backup created at: {path}",
        "cl_step2": "\n[STEP 2/2] Creating symbolic link to Cloud...",
        "err_symlink": "  [ERROR] Failed to create symlink: {exc}",
        "cl_done": "\n[COMPLETED] OpenCode is now synced with Cloud:\n  {src} -> {dst}",
        "loc_step1": "[STEP 1/2] Checking local state and removing symbolic link...",
        "loc_already": "  [OK] OpenCode is ALREADY in local mode (no symlink present).\n  [INFO] Skipped copy to protect existing local data.",
        "loc_no_sym": "  [INFO] No symlink found and local folder is empty/missing. Proceeding with restore.",
        "err_no_cloud_data": "  [ERROR] No valid OpenCode data found in {path}.\n  Symlink kept intact to prevent leaving OpenCode without sessions.",
        "loc_rm_sym": "  [ACTION] Removing symlink {path} (Cloud files remain intact)...",
        "err_rm_sym": "  [ERROR] Cannot remove symlink: {exc}",
        "ok_rm_sym": "  [OK] Symlink removed.",
        "loc_step2": "\n[STEP 2/2] Restoring data from Cloud to local disk...",
        "warn_no_data": "  [WARNING] No valid data found at {path}.",
        "loc_copied": "  [OK] Copied {count} files to local storage.",
        "loc_done": "\n[COMPLETED] OpenCode is now running 100% on local storage:",
        "loc_db_info": "  Local database: {path} ({mb:.2f} MB)",
        "cmp_step1": "[STEP 1/3] Checking target database ({target})...",
        "err_no_db": "  [ERROR] Database not found: {path}",
        "ok_db": "  [OK] Database found: {path}\n",
        "cmp_recover": "  [RECOVERY] Detected journal from an interrupted operation.\n  [ACTION] Restoring intact backup from {path}...",
        "ok_recover": "  [OK] Backup restored.\n",
        "cmp_step2": "[STEP 2/3] Preparing working copy in local temp directory ({tmp})...",
        "lbl_read_db": "Reading DB -> local temp",
        "lbl_copy_file": "Copying {name}",
        "lbl_done_in": "100.0% completed in {sec:.1f}s!",
        "cmp_bak": "[{ts}]   Saving safety backup to {path}...",
        "cmp_step3": "\n[STEP 3/3] Processing SQLite on local disk...",
        "cmp_wal": "[{ts}]   1/3 Checkpointing WAL log (PRAGMA wal_checkpoint)...",
        "cmp_sub_done": "[{ts}]       Completed in {sec:.1f}s.",
        "cmp_vac": "[{ts}]   2/3 Running VACUUM on local disk...",
        "cmp_vac_prog": "[{ts}]       VACUUM running... ({sec:.0f}s elapsed)",
        "cmp_vac_done": "[{ts}]       VACUUM completed in {sec:.1f}s!",
        "cmp_int": "[{ts}]   3/3 Verifying database integrity (PRAGMA integrity_check)...",
        "cmp_int_ok": "[{ts}]       Integrity confirmed: OK ({sec:.1f}s).",
        "cmp_stat_before": "\n  [OK] Size before  : {mb:.2f} MB",
        "cmp_stat_after": "  [OK] Size after   : {mb:.2f} MB",
        "cmp_stat_saved": "  [OK] Space freed  : {mb:.2f} MB\n",
        "lbl_write_db": "Writing compacted DB -> {target}",
        "cmp_retry": "\n[{ts}]   File temporarily locked, retrying ({attempt}/5) in 2s...",
        "err_cmp": "\n  [CRITICAL ERROR] Compaction failed: {exc}\n  Your intact original backup is available at: {path}",
        "cmp_done": "\n[COMPLETED] Compaction of {path} finished successfully!",
        "err_missing_cmd": "Missing db.* command. Usage: ocode db.local | db.gdrive | db.cloud | db.compact [gdrive|local]",
        "err_unknown_cmd": "Unrecognized db.* command: {cmd}.",
        "err_missing_cf": "Missing value for -cf/--cloud-folder.",
        "err_missing_target": "Missing value for --target.",
        "err_unknown_param": "Unrecognized parameter: {arg}.",
        "err_invalid_target": "Invalid target. Use 'cloud' (or 'gdrive') or 'local'.",
    },
}


_OC_PRINT_FN = print


def _oc_print(*args, **kwargs):
    """Instrada l'output del codice copiato alla callback di logging di pyt."""
    if kwargs.get("end") == "":
        # Righe di avanzamento: mantengono \\r sul console come nell'originale.
        progress_kwargs = {k: v for k, v in kwargs.items() if k in ("end", "flush")}
        print(*args, **progress_kwargs)
        return
    _OC_PRINT_FN(" ".join(str(arg) for arg in args))


def _oc_t(key: str, **kwargs) -> str:
    """Restituisce il messaggio localizzato (IT/EN) dal dizionario copiato."""
    return OC_STRINGS[OC_LANG][key].format(**kwargs)


def _oc_ts() -> str:
    """Restituisce l'orario HH:MM:SS usato dai messaggi di compattazione."""
    return time.strftime("%H:%M:%S")


def _oc_normalize_target_path(raw_target: str) -> Path:
    """Rimuove i prefissi estesi \\\\?\\ e \\\\?\\UNC\\ per confronti puliti."""
    s = raw_target
    if IS_WINDOWS:
        if s.startswith("\\\\?\\UNC\\"):
            s = "\\\\" + s[8:]
        elif s.startswith("\\\\?\\"):
            s = s[4:]
    return Path(os.path.normpath(s))


def _oc_paths_equal(p1: Path, p2: Path) -> bool:
    """Confronta due percorsi in modo case-insensitive su Windows."""
    s1 = os.path.normcase(os.path.normpath(str(p1)))
    s2 = os.path.normcase(os.path.normpath(str(p2)))
    return s1 == s2


def _oc_resolve_cloud_path(raw_path: str) -> Path:
    """Risolve un percorso UNC/SMB: diretto su Windows, mount CIFS/GVFS su Linux."""
    if IS_WINDOWS:
        return Path(raw_path)

    norm = raw_path.strip()
    if norm.lower().startswith("smb://"):
        norm = "//" + norm[6:]
    else:
        norm = norm.replace("\\", "/")

    if not norm.startswith("//"):
        return Path(raw_path).expanduser()

    parts = norm.lstrip("/").split("/", 2)
    if len(parts) < 2:
        raise RuntimeError(_oc_t("err_cloud_linux", unc=raw_path, share="clouddrive"))

    host, share = parts[0], parts[1]
    subpath = parts[2] if len(parts) > 2 else ""
    expected_dev = f"//{host}/{share}".lower()

    proc_mounts = Path("/proc/mounts")
    if proc_mounts.exists():
        try:
            for line in proc_mounts.read_text(encoding="utf-8", errors="ignore").splitlines():
                fields = line.split()
                if len(fields) >= 3:
                    dev = fields[0].replace("\\040", " ").rstrip("/").lower()
                    mnt = fields[1].replace("\\040", " ")
                    fstype = fields[2].lower()
                    if fstype in ("cifs", "smb3", "smbfs") and dev == expected_dev:
                        resolved = Path(mnt) / subpath if subpath else Path(mnt)
                        _oc_print(_oc_t("info_unc_resolved", unc=raw_path, resolved=resolved))
                        return resolved
        except OSError:
            pass

    user_name = os.environ.get("USER", "")
    uid = os.getuid()
    candidates = [
        Path(f"/mnt/{share}"),
        Path(f"/media/{share}"),
        Path(f"/media/{user_name}/{share}"),
        Path(f"/run/user/{uid}/gvfs/smb-share:server={host},share={share}"),
    ]
    for base in candidates:
        if base.exists() and (os.path.ismount(base) or any(base.iterdir())):
            resolved = base / subpath if subpath else base
            _oc_print(_oc_t("info_unc_resolved", unc=raw_path, resolved=resolved))
            return resolved

    raise RuntimeError(_oc_t("err_cloud_linux", unc=raw_path, share=share))


def _oc_check_symlink_permissions() -> None:
    """Verifica i privilegi per creare/rimuovere symlink (Windows admin, Linux non-root)."""
    if IS_WINDOWS:
        _oc_print(_oc_t("chk_admin"))
        try:
            is_admin = bool(ctypes.windll.shell32.IsUserAnAdmin())
        except Exception:
            is_admin = False
        if not is_admin:
            raise RuntimeError(_oc_t("err_admin"))
        _oc_print(_oc_t("ok_admin"))
    else:
        if os.geteuid() == 0:
            _oc_print(_oc_t("warn_root_linux", path=OC_LOCAL_DIR))


def _oc_check_cloud_accessible(cloud_dir: Path) -> None:
    """Verifica che la condivisione cloud sia raggiungibile."""
    if IS_WINDOWS:
        anchor = Path(cloud_dir.anchor) if cloud_dir.anchor else cloud_dir
        _oc_print(_oc_t("chk_cloud", path=anchor))
        if not anchor.exists():
            raise RuntimeError(_oc_t("err_cloud_win", path=anchor))
        _oc_print(_oc_t("ok_cloud", path=cloud_dir))
    else:
        _oc_print(_oc_t("chk_cloud", path=cloud_dir))
        parent_check = cloud_dir if cloud_dir.exists() else cloud_dir.parent
        if not parent_check.exists():
            raise RuntimeError(_oc_t("err_cloud_linux", unc=str(cloud_dir), share="clouddrive"))
        _oc_print(_oc_t("ok_cloud", path=cloud_dir))


def _oc_kill_opencode_processes() -> None:
    """Chiude i processi OpenCode attivi prima di spostare/compattare i dati."""
    _oc_print(_oc_t("chk_proc"))
    killed_any = False

    if IS_WINDOWS:
        for proc in OC_PROCESS_NAMES:
            res = subprocess.run(
                ["tasklist", "/FI", f"IMAGENAME eq {proc}"],
                capture_output=True,
                text=True,
            )
            if proc.lower() in res.stdout.lower():
                _oc_print(_oc_t("act_kill", proc=proc))
                subprocess.run(["taskkill", "/F", "/IM", proc], capture_output=True)
                killed_any = True
    else:
        my_pid = os.getpid()
        proc_root = Path("/proc")
        if proc_root.exists():
            for entry in proc_root.iterdir():
                if not entry.name.isdigit():
                    continue
                pid = int(entry.name)
                if pid == my_pid:
                    continue
                try:
                    comm = (entry / "comm").read_text(encoding="utf-8", errors="ignore").strip()
                    if comm in OC_PROCESS_NAMES:
                        _oc_print(_oc_t("act_kill", proc=f"{comm} (PID {pid})"))
                        os.kill(pid, signal.SIGTERM)
                        killed_any = True
                except OSError:
                    continue

    if killed_any:
        time.sleep(1.0)
    _oc_print(_oc_t("ok_proc"))


def _oc_is_reparse_point(path: Path) -> bool:
    """True se il percorso e' un symlink o un junction Windows."""
    if path.is_symlink():
        return True
    if IS_WINDOWS:
        isjunction = getattr(os.path, "isjunction", None)
        return bool(isjunction and isjunction(path))
    return False


def _oc_remove_dir_symlink(path: Path) -> None:
    """Rimuove un symlink a directory (rmdir su Windows, unlink su Linux)."""
    if IS_WINDOWS:
        os.rmdir(path)
    else:
        os.unlink(path)


def _oc_has_opencode_data(folder: Path) -> bool:
    """True se la cartella contiene dati OpenCode validi."""
    if not folder.exists():
        return False
    return (
        (folder / "opencode.db").exists()
        or (folder / "storage").is_dir()
        or (folder / "session").is_dir()
    )


def _oc_copy_file_with_progress(src: Path, dst: Path, label: str) -> None:
    """Copia un file a blocchi da 4 MB mostrando l'avanzamento."""
    total = src.stat().st_size
    copied = 0
    chunk_size = 4 * 1024 * 1024
    t0 = time.time()

    with src.open("rb") as fsrc, dst.open("wb") as fdst:
        while True:
            buf = fsrc.read(chunk_size)
            if not buf:
                break
            fdst.write(buf)
            copied += len(buf)
            pct = (copied / total * 100.0) if total > 0 else 100.0
            elapsed = max(time.time() - t0, 0.001)
            speed = (copied / (1024 * 1024)) / elapsed
            _oc_print(
                f"\r[{_oc_ts()}]   {label}: {pct:5.1f}% "
                f"({copied / (1024 * 1024):.1f}/{total / (1024 * 1024):.1f} MB) - {speed:.1f} MB/s   ",
                end="",
                flush=True,
            )
    try:
        shutil.copystat(src, dst)
    except OSError:
        pass
    done_msg = _oc_t("lbl_done_in", sec=time.time() - t0)
    _oc_print(f"\r[{_oc_ts()}]   {label}: {done_msg}                              ", flush=True)


def _oc_copy_tree_clean(src_dir: Path, dst_dir: Path) -> int:
    """Copia ricorsivamente una cartella, ignorando i file di opencode_cloud.py."""
    dst_dir.mkdir(parents=True, exist_ok=True)
    copied_files = 0
    large_threshold = 5 * 1024 * 1024

    for root, _, files in os.walk(src_dir):
        rel_path = Path(root).relative_to(src_dir)
        target_root = dst_dir / rel_path
        target_root.mkdir(parents=True, exist_ok=True)

        for fname in files:
            if fname.lower() in OC_IGNORED_FILES:
                continue
            s_file = Path(root) / fname
            d_file = target_root / fname
            if s_file.stat().st_size >= large_threshold:
                _oc_copy_file_with_progress(s_file, d_file, _oc_t("lbl_copy_file", name=fname))
            else:
                shutil.copy2(s_file, d_file)
            copied_files += 1

    return copied_files


def _oc_cmd_cloud(cloud_dir: Path) -> None:
    """Attiva o sposta la sincronizzazione delle sessioni verso la cartella cloud."""
    _oc_check_symlink_permissions()
    _oc_check_cloud_accessible(cloud_dir)
    _oc_kill_opencode_processes()

    _oc_print(_oc_t("cl_step1"))
    if _oc_is_reparse_point(OC_LOCAL_DIR):
        old_target = _oc_normalize_target_path(os.readlink(OC_LOCAL_DIR))
        if _oc_paths_equal(old_target, cloud_dir):
            _oc_print(_oc_t("cl_already", src=OC_LOCAL_DIR, dst=old_target))
            return

        _oc_print(_oc_t("cl_switch_detected", old=old_target, new=cloud_dir))
        if not _oc_has_opencode_data(cloud_dir):
            cloud_dir.mkdir(parents=True, exist_ok=True)
            if old_target.exists() and _oc_has_opencode_data(old_target):
                _oc_print(_oc_t("cl_switch_migrate"))
                count = _oc_copy_tree_clean(old_target, cloud_dir)
                _oc_print(_oc_t("cl_copied", count=count))
            else:
                _oc_print(_oc_t("cl_switch_no_old_data"))
        else:
            _oc_print(_oc_t("cl_switch_client"))

        _oc_print(_oc_t("cl_switch_unlink"))
        try:
            _oc_remove_dir_symlink(OC_LOCAL_DIR)
        except OSError as exc:
            raise RuntimeError(_oc_t("err_rm_sym", exc=exc)) from exc
        _oc_print(_oc_t("ok_rm_sym"))
    else:
        if not _oc_has_opencode_data(cloud_dir):
            _oc_print(_oc_t("cl_master"))
            cloud_dir.mkdir(parents=True, exist_ok=True)
            if OC_LOCAL_DIR.exists() and any(OC_LOCAL_DIR.iterdir()):
                _oc_print(_oc_t("cl_copying"))
                count = _oc_copy_tree_clean(OC_LOCAL_DIR, cloud_dir)
                _oc_print(_oc_t("cl_copied", count=count))
            else:
                _oc_print(_oc_t("cl_empty_local"))
        else:
            _oc_print(_oc_t("cl_client"))

        if OC_LOCAL_DIR.exists():
            stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
            backup_dir = OC_LOCAL_PARENT / f"opencode.bak_{stamp}"
            _oc_print(_oc_t("cl_bak", name=backup_dir.name))
            try:
                OC_LOCAL_DIR.rename(backup_dir)
            except OSError as exc:
                raise RuntimeError(_oc_t("err_ren", path=OC_LOCAL_DIR, exc=exc)) from exc
            _oc_print(_oc_t("ok_bak", path=backup_dir))

    _oc_print(_oc_t("cl_step2"))
    OC_LOCAL_PARENT.mkdir(parents=True, exist_ok=True)
    try:
        os.symlink(cloud_dir, OC_LOCAL_DIR, target_is_directory=True)
    except OSError as exc:
        raise RuntimeError(_oc_t("err_symlink", exc=exc)) from exc

    _oc_print(_oc_t("cl_done", src=OC_LOCAL_DIR, dst=_oc_normalize_target_path(os.readlink(OC_LOCAL_DIR))))


def _oc_cmd_local(cloud_dir: Path) -> None:
    """Disattiva la sincronizzazione e ripristina i dati sul disco locale."""
    _oc_check_symlink_permissions()
    _oc_check_cloud_accessible(cloud_dir)
    _oc_kill_opencode_processes()

    _oc_print(_oc_t("loc_step1"))
    if not _oc_is_reparse_point(OC_LOCAL_DIR):
        if OC_LOCAL_DIR.exists() and any(OC_LOCAL_DIR.iterdir()):
            _oc_print(_oc_t("loc_already"))
            return
        _oc_print(_oc_t("loc_no_sym"))
    else:
        if not _oc_has_opencode_data(cloud_dir):
            raise RuntimeError(_oc_t("err_no_cloud_data", path=cloud_dir))
        _oc_print(_oc_t("loc_rm_sym", path=OC_LOCAL_DIR))
        try:
            _oc_remove_dir_symlink(OC_LOCAL_DIR)
        except OSError as exc:
            raise RuntimeError(_oc_t("err_rm_sym", exc=exc)) from exc
        _oc_print(_oc_t("ok_rm_sym"))

    _oc_print(_oc_t("loc_step2"))
    if not _oc_has_opencode_data(cloud_dir):
        _oc_print(_oc_t("warn_no_data", path=cloud_dir))
        return

    count = _oc_copy_tree_clean(cloud_dir, OC_LOCAL_DIR)
    _oc_print(_oc_t("loc_copied", count=count))

    db_local = OC_LOCAL_DIR / "opencode.db"
    _oc_print(_oc_t("loc_done"))
    if db_local.exists():
        size_mb = db_local.stat().st_size / (1024 * 1024)
        _oc_print(_oc_t("loc_db_info", path=db_local, mb=size_mb))


def _oc_cmd_compact(target: str, cloud_dir: Path) -> None:
    """Compatta opencode.db su area temporanea locale, con backup e verifica integrita'."""
    if target == "cloud":
        _oc_check_cloud_accessible(cloud_dir)
        db_file = cloud_dir / "opencode.db"
    else:
        db_file = OC_LOCAL_DIR / "opencode.db"

    _oc_kill_opencode_processes()

    _oc_print(_oc_t("cmp_step1", target=target))
    if not db_file.exists():
        raise RuntimeError(_oc_t("err_no_db", path=db_file))
    _oc_print(_oc_t("ok_db", path=db_file))

    journal_file = Path(f"{db_file}-journal")
    if journal_file.exists() and OC_BACKUP_VACUUM.exists():
        _oc_print(_oc_t("cmp_recover", path=OC_BACKUP_VACUUM))
        shutil.copy2(OC_BACKUP_VACUUM, db_file)
        journal_file.unlink(missing_ok=True)
        _oc_print(_oc_t("ok_recover"))

    _oc_print(_oc_t("cmp_step2", tmp=OC_TEMP_DIR))
    for suffix in ("", "-wal", "-shm"):
        Path(f"{OC_WORK_DB}{suffix}").unlink(missing_ok=True)

    _oc_copy_file_with_progress(db_file, OC_WORK_DB, _oc_t("lbl_read_db"))
    for suffix in ("-wal", "-shm"):
        src_extra = Path(f"{db_file}{suffix}")
        if src_extra.exists():
            shutil.copy2(src_extra, Path(f"{OC_WORK_DB}{suffix}"))

    _oc_print(_oc_t("cmp_bak", ts=_oc_ts(), path=OC_BACKUP_VACUUM))
    shutil.copy2(OC_WORK_DB, OC_BACKUP_VACUUM)

    _oc_print(_oc_t("cmp_step3"))
    before = OC_WORK_DB.stat().st_size

    try:
        conn = sqlite3.connect(OC_WORK_DB)
        _oc_print(_oc_t("cmp_wal", ts=_oc_ts()), flush=True)
        t0 = time.time()
        conn.execute("PRAGMA wal_checkpoint(TRUNCATE);")
        _oc_print(_oc_t("cmp_sub_done", ts=_oc_ts(), sec=time.time() - t0), flush=True)

        _oc_print(_oc_t("cmp_vac", ts=_oc_ts()), flush=True)
        done = threading.Event()
        t0 = time.time()

        def heartbeat() -> None:
            while not done.wait(2.0):
                _oc_print(
                    f"\r{_oc_t('cmp_vac_prog', ts=_oc_ts(), sec=time.time() - t0)}",
                    end="",
                    flush=True,
                )

        th = threading.Thread(target=heartbeat, daemon=True)
        th.start()
        try:
            conn.execute("VACUUM;")
        finally:
            done.set()
            th.join()
        _oc_print(f"\r{_oc_t('cmp_vac_done', ts=_oc_ts(), sec=time.time() - t0)}                  ", flush=True)

        _oc_print(_oc_t("cmp_int", ts=_oc_ts()), flush=True)
        t0 = time.time()
        res = conn.execute("PRAGMA integrity_check;").fetchone()[0]
        conn.close()
        if res != "ok":
            raise RuntimeError(f"Integrity check failed: {res}")
        _oc_print(_oc_t("cmp_int_ok", ts=_oc_ts(), sec=time.time() - t0), flush=True)

        after = OC_WORK_DB.stat().st_size
        _oc_print(_oc_t("cmp_stat_before", mb=before / (1024 * 1024)))
        _oc_print(_oc_t("cmp_stat_after", mb=after / (1024 * 1024)))
        _oc_print(_oc_t("cmp_stat_saved", mb=(before - after) / (1024 * 1024)))

        for attempt in range(1, 6):
            try:
                _oc_copy_file_with_progress(OC_WORK_DB, db_file, _oc_t("lbl_write_db", target=target))
                break
            except PermissionError:
                if attempt == 5:
                    raise
                _oc_print(_oc_t("cmp_retry", ts=_oc_ts(), attempt=attempt), flush=True)
                time.sleep(2.0)

        for suffix in ("-wal", "-shm", "-journal"):
            Path(f"{db_file}{suffix}").unlink(missing_ok=True)

    except Exception as exc:
        raise RuntimeError(_oc_t("err_cmp", exc=exc, path=OC_BACKUP_VACUUM)) from exc
    finally:
        for suffix in ("", "-wal", "-shm"):
            Path(f"{OC_WORK_DB}{suffix}").unlink(missing_ok=True)

    _oc_print(_oc_t("cmp_done", path=db_file))


def _oc_parse_db_args(argv):
    """Analizza -cf/--cloud-folder e --target (equivalente dell'argparse originale)."""
    if not argv:
        raise RuntimeError(_oc_t("err_missing_cmd"))

    command = str(argv[0]).strip('"\'').lower()
    if command not in ("cloud", "local", "compact"):
        raise RuntimeError(_oc_t("err_unknown_cmd", cmd=command))

    cloud_folder = OC_DEFAULT_CLOUD_STR
    target = "cloud"
    index = 1
    while index < len(argv):
        arg = str(argv[index]).strip('"\'')
        if arg in ("-cf", "--cloud-folder"):
            if index + 1 >= len(argv):
                raise RuntimeError(_oc_t("err_missing_cf"))
            cloud_folder = str(argv[index + 1]).strip('"\'')
            index += 2
            continue
        if arg.startswith("--cloud-folder="):
            cloud_folder = arg.split("=", 1)[1].strip('"\'')
            index += 1
            continue
        if arg == "--target":
            if index + 1 >= len(argv):
                raise RuntimeError(_oc_t("err_missing_target"))
            target = str(argv[index + 1]).strip('"\'').lower()
            index += 2
            continue
        if arg.startswith("--target="):
            target = arg.split("=", 1)[1].strip('"\'').lower()
            index += 1
            continue
        raise RuntimeError(_oc_t("err_unknown_param", arg=arg))

    if target not in ("cloud", "local"):
        raise RuntimeError(_oc_t("err_invalid_target"))

    return command, target, cloud_folder


def _oc_main(argv, print_fn, lang):
    """Entry point adattato di opencode_cloud.main() per le sub-direttive db.*."""
    global OC_LANG, _OC_PRINT_FN
    OC_LANG = lang if lang in ("it", "en") else _oc_detect_language()
    _OC_PRINT_FN = print_fn

    command, target, cloud_folder = _oc_parse_db_args(argv)
    user_name = os.environ.get("USERNAME") or os.environ.get("USER") or "N/A"
    os_label = "Windows" if IS_WINDOWS else f"Linux ({os.uname().sysname})"

    _oc_print("=" * 72)
    _oc_print(f" {_oc_t('hdr_cmd', cmd=command.upper())}")
    _oc_print("=" * 72)
    _oc_print(_oc_t("info_os", os_name=os_label))
    _oc_print(_oc_t("info_user", user=user_name))
    _oc_print(_oc_t("info_local", path=OC_LOCAL_DIR))
    _oc_print(_oc_t("info_cloud", path=cloud_folder))

    cloud_dir = _oc_resolve_cloud_path(cloud_folder)
    _oc_print()

    if command == "cloud":
        _oc_cmd_cloud(cloud_dir)
    elif command == "local":
        _oc_cmd_local(cloud_dir)
    elif command == "compact":
        _oc_cmd_compact(target, cloud_dir)


# ============================================================================
# OCODE SERVER / CLIENT - codice integrato da ocodesrv.py (chat Gemini)
# ============================================================================
# Il wrapper ocodesrv.py della chat e' stato integrato qui: nessun programma
# esterno viene eseguito. Le differenze rispetto all'originale:
#   - output instradato a print_fn (log pyt);
#   - sys.exit(1) sostituito da RuntimeError gestite da pyt.py;
#   - messaggi bilingue IT/EN selezionati con `lang`.

OCS_STRINGS = {
    "it": {
        "srv_title": "=== OpenCode SERVER ===",
        "cli_title": "=== OpenCode CLIENT ===",
        "cmd": "Comando : {cmd}",
        "bind": "Bind    : {host}:{port}",
        "pwd_set": "Password: impostata (da CLI o NTJOBS_OCODE_PWD)",
        "pwd_none": "Password: non impostata (verra' generata casualmente da OpenCode)",
        "ips": "IP raggiungibili da client (LAN/Tailscale):",
        "ip": "  -> http://{ip}:{port}",
        "conn": "Connessione a: {url}",
        "sep": "----------------------------------------",
        "srv_done": "Server terminato.",
        "cli_done": "Client terminato.",
        "err_rc": "Processo OpenCode terminato con codice {rc}.",
        "err_cmd_missing": "Variabile d'ambiente NTJOBS_OCODE_CMD non impostata o vuota.",
        "err_cmd_invalid": "Comando non valido in NTJOBS_OCODE_CMD.",
        "err_exe_missing": "Eseguibile '{exe}' (da NTJOBS_OCODE_CMD) non trovato su disco o nel PATH.",
        "err_version_rc": "Il comando in NTJOBS_OCODE_CMD ha restituito codice {rc}. Dettaglio: {detail}",
        "err_version_empty": "L'eseguibile in NTJOBS_OCODE_CMD non ha prodotto output a '--version'.",
        "err_version_timeout": "Timeout durante la verifica di '{exe} --version'.",
        "err_version_os": "Errore di esecuzione su '{exe}': {exc}",
        "err_target_missing": "Target del client mancante. Uso: ocode client <target> [-p PORT] [-w PWD]",
        "err_bad_port": "Porta non valida: {value}",
    },
    "en": {
        "srv_title": "=== OpenCode SERVER ===",
        "cli_title": "=== OpenCode CLIENT ===",
        "cmd": "Command : {cmd}",
        "bind": "Bind    : {host}:{port}",
        "pwd_set": "Password: set (from CLI or NTJOBS_OCODE_PWD)",
        "pwd_none": "Password: not set (OpenCode will generate a random one)",
        "ips": "Client-reachable IPs (LAN/Tailscale):",
        "ip": "  -> http://{ip}:{port}",
        "conn": "Connecting to: {url}",
        "sep": "----------------------------------------",
        "srv_done": "Server stopped.",
        "cli_done": "Client stopped.",
        "err_rc": "OpenCode process exited with code {rc}.",
        "err_cmd_missing": "Environment variable NTJOBS_OCODE_CMD is not set or empty.",
        "err_cmd_invalid": "Invalid command in NTJOBS_OCODE_CMD.",
        "err_exe_missing": "Executable '{exe}' (from NTJOBS_OCODE_CMD) not found on disk or in PATH.",
        "err_version_rc": "Command in NTJOBS_OCODE_CMD returned code {rc}. Detail: {detail}",
        "err_version_empty": "Executable in NTJOBS_OCODE_CMD produced no output for '--version'.",
        "err_version_timeout": "Timeout while checking '{exe} --version'.",
        "err_version_os": "Execution error on '{exe}': {exc}",
        "err_target_missing": "Missing client target. Usage: ocode client <target> [-p PORT] [-w PWD]",
        "err_bad_port": "Invalid port: {value}",
    },
}


def _ocs(key, lang, **kwargs):
    """Restituisce un messaggio server/client localizzato (IT/EN)."""
    sProc = '_ocs'
    table = OCS_STRINGS[lang] if lang in OCS_STRINGS else OCS_STRINGS["en"]
    return table[key].format(**kwargs)


def _oc_parse_int(value, lang):
    """Converte una porta in intero, sollevando un errore localizzato."""
    sProc = '_oc_parse_int'
    try:
        return int(str(value).strip())
    except (TypeError, ValueError):
        raise RuntimeError(_ocs("err_bad_port", lang, value=value))


def _oc_resolve_opencode_cmd(print_fn, lang):
    """Legge NTJOBS_OCODE_CMD, verifica eseguibile e risposta a --version.

    Restituisce la lista di token pronta per subprocess (codice integrato da
    ocodesrv.py). Supporta percorsi con spazi e comandi con argomenti.
    """
    sProc = '_oc_resolve_opencode_cmd'
    raw_cmd = os.environ.get("NTJOBS_OCODE_CMD", "").strip()
    if not raw_cmd:
        raise RuntimeError(_ocs("err_cmd_missing", lang))

    if os.path.exists(raw_cmd):
        cmd_tokens = [raw_cmd]
    else:
        cmd_tokens = shlex.split(raw_cmd, posix=(os.name != "nt"))

    if not cmd_tokens:
        raise RuntimeError(_ocs("err_cmd_invalid", lang))

    executable = cmd_tokens[0].strip('"').strip("'")
    resolved_exe = executable if os.path.isfile(executable) else shutil.which(executable)
    if not resolved_exe:
        raise RuntimeError(_ocs("err_exe_missing", lang, exe=executable))
    cmd_tokens[0] = resolved_exe

    try:
        proc = subprocess.run(cmd_tokens + ["--version"], capture_output=True, text=True, timeout=10)
    except subprocess.TimeoutExpired:
        raise RuntimeError(_ocs("err_version_timeout", lang, exe=resolved_exe))
    except OSError as exc:
        raise RuntimeError(_ocs("err_version_os", lang, exe=resolved_exe, exc=exc))

    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout).strip()
        raise RuntimeError(_ocs("err_version_rc", lang, rc=proc.returncode, detail=detail))
    if not (proc.stdout or proc.stderr).strip():
        raise RuntimeError(_ocs("err_version_empty", lang))
    return cmd_tokens


def _oc_get_local_ips():
    """Restituisce gli IPv4 attivi, inclusa eventuale interfaccia Tailscale."""
    sProc = '_oc_get_local_ips'
    ips = set()
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("8.8.8.8", 80))
            ips.add(sock.getsockname()[0])
    except Exception:
        pass
    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            ip = info[4][0]
            if not ip.startswith("127."):
                ips.add(ip)
    except Exception:
        pass
    return sorted(ips)


def _oc_resolve_password(cli_pwd):
    """Priorita': 1) password CLI, 2) NTJOBS_OCODE_PWD, 3) None."""
    sProc = '_oc_resolve_password'
    if cli_pwd:
        return cli_pwd
    return os.environ.get("NTJOBS_OCODE_PWD") or None


def _oc_normalize_url(host, port):
    """Costruisce l'URL del server da IP, hostname o URL gia' formattato."""
    sProc = '_oc_normalize_url'
    target = host.strip().rstrip("/")
    if not target.startswith(("http://", "https://")):
        target = "http://" + target
    without_proto = target.split("://", 1)[1]
    if ":" not in without_proto:
        target = target + ":" + str(port)
    return target


def _oc_parse_server_client_args(mode, args, lang):
    """Analizza opzioni server/client; gli argomenti sconosciuti vanno a opencode."""
    sProc = '_oc_parse_server_client_args'
    host = "0.0.0.0"
    port = 4096
    password = None
    target = ""
    extra = []
    index = 0
    while index < len(args):
        arg = args[index]
        low = arg.lower()
        if low == "--host" and index + 1 < len(args):
            host = args[index + 1]
            index += 2
            continue
        if low.startswith("--host="):
            host = arg.split("=", 1)[1]
            index += 1
            continue
        if low in ("-p", "--port") and index + 1 < len(args):
            port = _oc_parse_int(args[index + 1], lang)
            index += 2
            continue
        if low.startswith("--port="):
            port = _oc_parse_int(arg.split("=", 1)[1], lang)
            index += 1
            continue
        if low in ("-w", "--password") and index + 1 < len(args):
            password = args[index + 1]
            index += 2
            continue
        if low.startswith("--password="):
            password = arg.split("=", 1)[1]
            index += 1
            continue
        if mode == "client" and not target and not arg.startswith("-"):
            target = arg
        else:
            extra.append(arg)
        index += 1

    if mode == "client" and not target:
        raise RuntimeError(_ocs("err_target_missing", lang))
    return host, port, password, target, extra


def _oc_run_server_client(mode, args, print_fn, lang):
    """Avvia il server o il client OpenCode (subprocess.call, nessun programma esterno)."""
    sProc = '_oc_run_server_client'
    host, port, cli_pwd, target, extra = _oc_parse_server_client_args(mode, args, lang)
    base_cmd = _oc_resolve_opencode_cmd(print_fn, lang)
    password = _oc_resolve_password(cli_pwd)

    env = os.environ.copy()
    if password:
        env["OPENCODE_PASSWORD"] = password

    print_fn(_ocs("srv_title" if mode == "server" else "cli_title", lang))
    print_fn(_ocs("cmd", lang, cmd=" ".join(base_cmd)))

    if mode == "server":
        print_fn(_ocs("bind", lang, host=host, port=port))
        print_fn(_ocs("pwd_set" if password else "pwd_none", lang))
        ips = _oc_get_local_ips()
        if ips:
            print_fn(_ocs("ips", lang))
            for ip in ips:
                print_fn(_ocs("ip", lang, ip=ip, port=port))
        cmd = base_cmd + ["serve", "--hostname", host, "--port", str(port)] + extra
    else:
        server_url = _oc_normalize_url(target, port)
        print_fn(_ocs("conn", lang, url=server_url))
        cmd = base_cmd + ["--server", server_url] + extra

    print_fn(_ocs("sep", lang))
    try:
        return subprocess.call(cmd, env=env)
    except KeyboardInterrupt:
        done_key = "srv_done" if mode == "server" else "cli_done"
        print_fn("\n" + _ocs(done_key, lang))
        return 0
