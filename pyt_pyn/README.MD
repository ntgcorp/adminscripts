# pyn_pyt — Toolkit Python Portabile (Windows/Linux)

Strumento unificato per l'automazione sistemistica, backup, sincronizzazione, gestione servizi Google e produzione di asset multimediali (QR code e video da Markdown).
Costituito da:

- **`pyn.cmd` / `pyn`** — Launcher Python e comando esteso (ambienti, pip, podman, node, chrome, git, bash, access, ecc.)
- **`pyt.py` / `pyt.cmd` / `pyt`** — Tool multi-direttiva con plugin esterni (`pyt_*.py`) per operazioni su file, dischi, sincronizzazione, servizi Google e media
- **`x.cmd` / `x`** — Script launcher per nome, cerca ed esegue gli script principali da qualsiasi percorso
- **`pyt_help.html`** — Tabella HTML in inglese di tutte le direttive `pyt.py` con descrizione e parametri di esecuzione

Questo repository non richiede installazione Python system-wide: funziona con interpreti portabili configurati tramite le variabili `PY_TYPE` e `PY_ENV` (su Linux `pyt` usa direttamente `python3 pyt.py`).

## Componenti principali

| Componente | Descrizione |
|---|---|
| `pyn.cmd` / `pyn` | Launcher Python portabile e comando esteso (`py`, `pip`, `podman`, `pandoc`, `b`, `git`, `j`, `ps`, `ocode`, `a`, `node`, `npm`, `npx`, `chrome`, `log`) |
| `pyt.py` / `pyt.cmd` / `pyt` | Tool multi-direttiva (`help`, `7z_ts`, `doc2md`, `md2html`, `md2page`, `orouter`, `ocode`, `bkh`, `wsl_export`, `vhdx2vmdk`, `disk_check`, `sync`, `sync_script`, `robocopy`, `dd`, `reqdoc`, `podman`, `form`, `grep`, `report`, `git.push`, `git.pull`, `gtools`, `gconnet`, `gconnect`, `qrcode`, `mdtovideo`) |
| `x.cmd` / `x` | Launcher per nome: esegue script principali da qualsiasi cartella |
| `pyt_help.html` | Tabella di riferimento HTML (solo inglese) di tutte le direttive `pyt.py` |

## Moduli `pyt_*.py` disponibili

| Modulo | Direttiva `pyt` | Scopo |
|---|---|---|
| `pyt_media.py` | `qrcode`, `mdtovideo` | Generazione QR code (PNG/SVG con logo) e conversione Markdown → video (MP4/MKV/WEBM) da file JSON con job multipli; help bilingue IT/EN |
| `pyt_gtools.py` | `gtools`, `gconnet`, `gconnect` | Job dichiarativi su Gmail (etichettatura), Google Drive (upload file) e autenticazione OAuth2 |
| `pyt_harness.py` | `ocode`, `orouter` | Catalogo modelli OpenCode/OpenRouter, sincronizzazione sessioni/DB, server/client remoto |
| `pyt_bkh.py` | `bkh` | Gestione segnalibri Chrome (export, ordine, homepage, check, merge, delete) |
| `pyt_form.py` | `form` | Form interattivo (TUI/GUI/WEB) con risultati JSON e log |
| `pyt_report.py` | `report` | Rendering report da template JSON |
| `pyt_test.py` | — | Suite di test `unittest` per gli helper e le direttive di `pyt.py` |

Le direttive `grep`, `sync`, `dd`, `robocopy` e le altre operazioni di base sono implementate direttamente in `pyt.py` (senza plugin separati).

## Direttive `pyt` principali

| Direttiva | Scopo |
|---|---|
| `qrcode <file.json>` | Genera uno o più QR code da job JSON: `name`, `url`, `image` (`png` default / `svg`), `logo` (.png opzionale) |
| `mdtovideo <file.json>` | Converte Markdown in video (mp4, mkv, webm) da job JSON: `name`, `markdown`/`markdwon`, `outformat` + opzioni slide/FFmpeg |
| `gtools <file.json>` | Esegue job dichiarativi su Gmail e Google Drive da file JSON |
| `gconnet [cred.json]` | Connessione OAuth2 standalone a Google (salva token per riutilizzo) |
| `gconnect [cred.json]` | Alias di `gconnet` |
| `help [direttiva]` | Help generale o dettagliato (IT/EN) di una direttiva |

### Comando `qrcode` (`pyt_media.py`)

```cmd
pyt help qrcode
pyt qrcode qrcode_jobs.json
```

Esempio `qrcode_jobs.json` (tutti i parametri, incluso `out_dir` e `force`, nel JSON):

```json
{
  "config": { "out_dir": "G:\\Stampe\\QR", "force": true, "image": "png", "border": 4, "logo_ratio": 0.18 },
  "jobs": [
    { "name": "promo", "url": "https://esempio.it/promo", "logo": "logo.png" },
    { "name": "menu", "image": "svg", "url": "https://esempio.it/menu" }
  ]
}
```

Dipendenza: `pip install "qrcode[pil]"`. Specifica: [`prompt_pyt_media.md`](prompt_pyt_media.md).

### Comando `mdtovideo` (`pyt_media.py`)

```cmd
pyt help mdtovideo
pyt mdtovideo mdtovideo_jobs.json
```

Ogni job richiede `name`, `markdown` (file `.md` o testo inline; alias `markdwon`) e `outformat` (`mp4`, `mkv`, `webm`). Tutti i parametri di esecuzione stanno in `config` (con override per job): `out_dir`, `ffmpeg`, `keep_frames`, `force`, `manifest`, `width`, `height`, `fps`, `slide_duration`, `split` (`heading`/`page`/`single`), `font*`, `bg_color`/`fg_color`/`accent_color`, `title`, `audio`, `crf`, `enabled`, `output`. Flag CLI disponibili solo come override opzionali. Funziona su Windows e Linux.

Esempio `mdtovideo_jobs.json`:

```json
{
  "config": {
    "out_dir": "G:\\Video",
    "ffmpeg": "X:\\_Applic\\FFmpeg\\ffmpeg.exe",
    "keep_frames": true,
    "force": true,
    "width": 1280, "height": 720, "fps": 24
  },
  "jobs": [
    { "name": "presentazione", "markdown": "docs/presentazione.md", "outformat": "mp4" },
    { "name": "note", "markdown": "# Note\n- Punto 1", "outformat": "webm" }
  ]
}
```

Su Linux: `"out_dir": "/home/user/Videos"` e `"ffmpeg": "ffmpeg"` (risolto dal `PATH`) o un percorso assoluto. Dipendenze: `pip install pillow` + FFmpeg (`winget install Gyan.FFmpeg` / `sudo apt install ffmpeg`). Specifica: [`prompt_pyt_media.md`](prompt_pyt_media.md).

Entrambi i comandi sono invocabili anche standalone: `python pyt_media.py help`, `python pyt_media.py qrcode <file.json>`, `python pyt_media.py mdtovideo <file.json>`.

## Documentazione dettagliata

Per l'uso completo di `pyn` / `pyt` / `x` e di tutte le direttive, consultare i manuali dedicati:

- **Italiano:** [`pyn_pyt_man_ita.md`](pyn_pyt_man_ita.md)
- **Inglese:** [`pyn_pyt_man_eng.md`](pyn_pyt_man_eng.md)
- **Tabella comandi `pyt.py` (EN):** [`pyt_help.html`](pyt_help.html)
- **Specifica `pyt_media.py` (`qrcode`, `mdtovideo`):** [`prompt_pyt_media.md`](prompt_pyt_media.md)
- **Specifica `pyt_gtools.py`:** [`prompt_pyt_gtools.md`](prompt_pyt_gtools.md)

## Esempio rapido

```cmd
:: Connessione a Google (salva token)
pyn.cmd gconnet credentials.json

:: Esegui job da file JSON (etichetta email e carica file su Drive)
pyt.py gtools gtools_commands.json

:: Genera QR code e video da file JSON
pyt.py qrcode qrcode_jobs.json
pyt.py mdtovideo mdtovideo_jobs.json
```

## Licenza

Vedi [`LICENSE`](LICENSE) per la licenza applicabile.

---

*Parte dell'ecosistema NTG Python Automation. Vedi il repository [`adminscripts`](https://github.com/ntgcorp/adminscripts) per gli strumenti di amministrazione di sistema generali.*
