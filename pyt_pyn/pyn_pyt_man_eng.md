# pyn_pyt Toolkit - User Manual

**Version:** 20270101  
**Author:** NTGCORP  
**Repository:** `G:\Il mio Drive\Progetti\pyt_pyn`

---

## Table of Contents

1. [Overview](#overview)
2. [pyn.cmd (Windows)](#pyncmd-windows)
3. [pyt.cmd (Windows)](#pytcmd-windows)
4. [pyt.py - Python Directives](#pytpy---python-directives)
5. [x.cmd (Windows)](#xcmd-windows)
6. [x (Linux)](#x-linux)
7. [pyn (Linux)](#pyn-linux)
8. [pyt (Linux)](#pyt-linux)
9. [Linux Installation](#linux-installation)
10. [Environment Variables](#environment-variables)
11. [Practical Examples](#practical-examples)
12. [pyt form — Interactive Form TUI/GUI/WEB](#pyt-form-interactive-form-tui-gui-web)
13. [pyt media — qrcode & mdtovideo](#pyt-media--qrcode--mdtovideo)

---

## Overview

The **pyn_pyt** toolkit provides a unified system for:
- **Portable Python environment management** (Windows: `pyn.cmd`, Linux: `pyn`)
- **System directive execution** via `pyt.py` (Windows: `pyt.cmd`, Linux: `pyt`)
- **Script launcher by name** (`x.cmd` / `x`) with configurable folder search

All tools are **standalone**, require no system-wide Python installation, and work with portable interpreters.

---

## pyn.cmd (Windows)

### Syntax
```cmd
pyn.cmd [script.py | domain command [params...]]
```

### Main Domains

| Domain | Description |
|--------|-------------|
| `py` | Extended Python commands (env, version, mod, path, REPL, upgrade) |
| `pip` | Package management (check, pc, dna, pu, i, u, ulist, uexec, re, ri) |
| `podman` | Container management (machine, crun, cstop, image, list, export, stop, reset, opt, shell) |
| `pandoc` | Document conversions (doc2md, pdf2md, md2html) |
| `b` | Bash script execution via Git-Bash |
| `git` | Git from known paths (V:\tools\Git\bin, C:\Program Files\Git\bin) |
| `j` | Java (.java, .class, .jar) with auto-compilation |
| `ps` | PowerShell (ps_start.ps1 or custom .ps1) |
| `ocode` | OpenCode launcher (start/startdesk) |
| `a` | Microsoft Access |
| `node`/`npm`/`npx` | Portable Node.js |
| `chrome` | Chrome with remote debugging |

### Command `py path` (v20261126+)
```cmd
pyn.cmd py path          # Shows resolved PY_PATH, PY_TYPE, PY_ENV, PY_CMD
pyn.cmd py path export   # Same + cross-session persistence via SETX
```

**Output:**
```
PY_PATH=V:\Tools\PYTHONX64
PY_TYPE=X64
PY_ENV=myenv
PY_CMD=V:\Tools\PYTHONX64\myenv\Scripts\python.exe
```

### Command `py env`
```cmd
pyn.cmd py env myenv          # Activate/create virtual environment
pyn.cmd py envzero [args]     # Run with base python (no venv)
pyn.cmd py envmake name       # Create new env at PYTHON%PY_TYPE% level
pyn.cmd py version            # Python version
pyn.cmd py mod module [args]  # python -m module
pyn.cmd py REPL               # REPL_python.py from PATH_SCRIPTS
pyn.cmd py upgrade            # pip upgrade + list outdated
pyn.cmd py upgradeall         # Upgrade for X32, X64, W64
```

### Command `pip`
```cmd
pyn.cmd pip check      # Verify dependencies
pyn.cmd pip pc         # Cache purge
pyn.cmd pip dna        # Remove broken dna install
pyn.cmd pip pu         # Upgrade pip only
pyn.cmd pip i pkg      # Install (wheels only)
pyn.cmd pip u pkg      # Upgrade dry-run
pyn.cmd pip ulist      # Generate pipupgrade.txt
pyn.cmd pip uexec      # Execute upgrade from pipupgrade.txt
pyn.cmd pip re         # Create requirements.txt
pyn.cmd pip ri         # Install from requirements.txt
```

### Command `podman`
```cmd
pyn.cmd podman machine start|stop
pyn.cmd podman crun container_name image_name [args]
pyn.cmd podman cstop container_name
pyn.cmd podman stop                 # Stop all
pyn.cmd podman reset                # Remove all (even stopped)
pyn.cmd podman image set name
pyn.cmd podman list machines|images|containers|all
pyn.cmd podman export image file.tar
pyn.cmd podman import file.tar
pyn.cmd podman shell container cmd  # exec -it
pyn.cmd podman opt                  # Optimize VHDX (Windows Admin)
```

### Key Windows Variables
| Variable | Default | Description |
|----------|---------|-------------|
| `PY_TYPE` | `X64` | Python type: X32, X64, W64 |
| `PY_ENV` | `myenv` | Virtual environment name |
| `PATH_SCRIPTS` | `G:\Il mio Drive\Scripts` | Shared scripts folder |
| `POD_PATH` | `c:\podman` | Podman data |
| `POD_APP` | `ntjobsos` | Default Podman image |

### Python Search Order (priority)
1. `K:\Tools\Python%PY_TYPE%` (if `K:\MACH0_PROD.TXT` exists)
2. `D:\APPLIC\Python%PY_TYPE%`
3. `C:\APPLIC\Python%PY_TYPE%`
4. `%~dp0..\TOOLS\Python%PY_TYPE%` (local to script)
5. Version-suffixed variants (`_*`, `*`)

---

## pyt.cmd (Windows)

### Syntax
```cmd
pyt.cmd [directive] [params...]
pyt.cmd @directives_file.txt
```

### Available Directives

| Directive | Parameters | Description |
|-----------|------------|-------------|
| `help`, `h` | `[directive]` | Show general help or detailed help for a directive |
| `doc2md` | `<file.docx>` | DOCX → Markdown (requires `pypandoc`) |
| `md2html` | `<in.md> <out.html>` | Markdown → HTML (requires `markdown`) |
| `md2page` | `<in.md> <out.html>` | Markdown → HTML page via OpenRouter API (`OPENROUTER_API`) |
| `orouter` | `models <file.html>` | OpenRouter models catalog → HTML + XLSX |
| `ocode` | `models <file.html>` | OpenCode models catalog (models.dev) → HTML + XLSX |
| `wsl_export` | `<container> <out.tar>` | Export WSL container (Windows only) |
| `vhdx2vmdk` | `<in.vhdx> <out.vmdk> --qemu <qemu-img.exe>` | VHDX → VMDK via qemu-img (Windows only; `--qemu` mandatory) |
| `7z_ts` | `<pathsource> [7z.exe]` | Compress folder to .7z with timestamp |
| `disk_check` | `<disk> <report> <warn_pct>` | Disk space check, report, warning flag |
| `sync` | `<config.json>` | Folder sync (file, filesync, ftp, ssh) |
| `sync_script` | `[src] [dest] [out.cmd]` | Generate robocopy mirror script (Windows only) |
| `robocopy` | `<config.json>` | Copy files per JSON (Windows/Linux, uses shutil) |
| `git.push`/`git.pull` | `<config.json>` | GitHub push/pull with token |
| `report` | `<template> <json> <out_base>` | Render template per JSON record (`pyt_report` lib) |
| `form` | `<fileform.json>` | Interactive form TUI/GUI/WEB (`pyt_form` lib) |
| `grep` | `[-i] [-v] [-r] [-p path] <pattern> [files]` | Regex search on files |
| `reqdoc` | `<requirements.txt>` | Document libraries to .md |
| `podman` | `<config.json>` | Manage Podman containers from JSON |
| `rightlist` | `<src> <check> <list.txt>` | List files in check but not in src |
| `delfiles` | `<list.txt>` | Delete files/dirs from list (rightlist output) |
| `dd` | `if=... of=... [options]` | Low-level dd-style copy (raw disk Windows only; also accepts drive letters) |
| `qrcode` | `<file.json>` | Generate QR codes (PNG/SVG, optional logo) from declarative JSON jobs (`pyt_media`) |
| `mdtovideo` | `<file.json>` | Convert Markdown to video (mp4/mkv/webm) from declarative JSON jobs (`pyt_media`) |
| `gtools` | `<filecomandi.json> [--apply]` | Run Gmail/Drive declarative jobs (dry-run by default) |
| `gconnet`, `gconnect` | `[cred.json]` | Google OAuth2 connection only; saves token for `gtools` |
| `@ file` | — | Execute directives from file (one per line, `;` comment) |

### Logging
All directives (except `help`) log `PYT.START:` / `PYT.END:` to console and `pyt.log` in script directory.

### `sync` Config Example
```json
{
  "type": "file",
  "source": "C:\\source",
  "dest": "D:\\dest",
  "mode": "mirror",
  "log": "sync.log"
}
```

### `robocopy` Config (with `${CD}`, `${A}`, `${S:NAME}` variables)
```json
{
  "settings": {
    "log": "robocopy.log",
    "err.exit": true,
    "name": "ntj_fact",
    "github": "G:\\Il mio Drive\\Github"
  },
  "actions": {
    "copy_root": {
      "path_source": "${CD}\\${S:NAME}",
      "path_dest": "${S:GITHUB}\\${S:NAME}",
      "mode": "overwrite",
      "files": ["${S:NAME}*.py", "*.md"]
    }
  }
}
```
Supported variables:
- `${CD}` → current directory
- `${A}` → current action name
- `${S:SETTING_NAME}` → setting value (case-insensitive)

---

## x.cmd (Windows)

### Syntax
```cmd
x.cmd scriptname [params...]
x.cmd s command [params...]   (searches ONLY in G:\Il mio Drive\Scripts)
```

### Recognized Scripts (`SCRIPTNAMES` table)
| Name | Fallback extensions |
|------|---------------------|
| `pyn.cmd` | — |
| `pyt.cmd` | — |
| `pyt` | `.cmd`, `.bat`, `.exe` |
| `pyn` | `.cmd`, `.bat`, `.exe` |

### Search Folders (`FOLDERS` array, priority order)
1. `g:\Il mio Drive\Scripts`
2. `K:\Scripts`
3. `V:\Scripts`
4. `K:\Tools`

### Special `s` Command
```cmd
x.cmd s myscript arg1 arg2
```
Searches **only** in `G:\Il mio Drive\Scripts` with fallback `.cmd`, `.bat`, `.exe`. Ignores `SCRIPTNAMES` table and `FOLDERS` array.

### Examples
```cmd
x.cmd pyn.cmd py path
x.cmd pyt sync config.json
x.cmd pyt.cmd robocopy config.json
x.cmd s deploy.bak arg1
```

---

## x (Linux)

### Syntax
```bash
./x scriptname [params...]
./x s command [params...]   (searches ONLY in ${HOME}/Scripts)
```

### Recognized Scripts
| Name | Fallback extensions |
|------|---------------------|
| `pyn` | `.sh`, `.py`, `.bin` |
| `pyt` | `.sh`, `.py`, `.bin` |

### Search Folders (priority)
1. `${HOME}/Scripts`
2. `${HOME}/.local/bin`

### Special `s` Command
```bash
./x s myscript arg1 arg2
```
Searches **only** in `${HOME}/Scripts` with fallback `.sh`, `.py`, `.bin`.

### Examples
```bash
./x pyn py path
./x pyt sync config.json
./x s deploy.sh arg1
```

---

## pyn (Linux)

### Syntax
```bash
./pyn [script.py | domain command [params...]]
```

### Key Differences vs Windows
- **PY_TYPE ignored** — only `PY_ENV`
- If `PY_ENV` not set: `python script.py`
- If `PY_ENV` set: `${HOME}/${PY_ENV}/bin/python script.py`
- `PATH_SCRIPTS` default: `${HOME}/Scripts`
- No support for: `wsl_export`, `vhdx2vmdk`, `sync_script`, `a` (Access), `node`/`npm`/`npx`, `j` (Java), `ps` (PowerShell), `ocode startdesk`, `chrome auto` (uses Linux auto-detect)

### Command `py path`
```bash
./pyn py path          # Shows PY_PATH, PY_ENV, PY_CMD
./pyn py path export   # Same + appends to ~/.bashrc
```

### Command `podman opt`
On Linux runs `fstrim -av` (no Optimize-VHD).

---

## pyt (Linux)

### Syntax
```bash
./pyt [directive] [params...]
./pyt @directives_file.txt
```

Minimal launcher: executes `python3 pyt.py <arguments...>` directly (no `pyn` delegation, no environment resolution; use `./pyn` if you need venv management). Same directives as `pyt.cmd` except Windows-only ones. See `pyt_help.html` for an English command table.

---

## Linux Installation

### Files to Deploy
```
pyt          (pyt.py launcher)
pyn          (Python management launcher)
x            (name-based script launcher)
pyn_pyt_exec.sh    (installation script)
```

### Automatic Installation
```bash
# Makes executable + adds ${HOME}/Scripts to PATH
bash pyn_pyt_exec.sh --install

# Verify status
bash pyn_pyt_exec.sh --check

# Uninstall (removes execute bits)
bash pyn_pyt_exec.sh --uninstall
```

### Manual Installation
```bash
chmod +x pyt pyn x
# Add to PATH (in ~/.bashrc or ~/.profile)
export PATH="${HOME}/Scripts:${PATH}"
```

### Recommended Folder Structure
```
${HOME}/Scripts/
├── pyt
├── pyn
├── x
├── pyn_pyt_exec.sh
├── REPL_python.py          (for pyn py REPL)
├── pyt.py                  (core directives)
└── config/                 (.json files for sync, robocopy, etc.)
```

---

## Environment Variables

### Windows (`pyn.cmd`)
| Variable | Default | Description |
|----------|---------|-------------|
| `PY_TYPE` | `X64` | X32, X64, W64 |
| `PY_ENV` | `myenv` | Venv name |
| `PY_PATH` | (auto) | Resolved Python base path |
| `PY_CMD` | (auto) | Final interpreter (venv or base) |
| `PATH_SCRIPTS` | `G:\Il mio Drive\Scripts` | Shared scripts |
| `POD_PATH` | `c:\podman` | Podman data |
| `POD_APP` | `ntjobsos` | Default Podman image |
| `POD_IMAGE` | (via `podman image set`) | Image for crun |
| `NODEJS_PATH` | (auto) | Portable Node.js path |
| `JAVANTG_PATH` | (via `java_start.cmd`) | Java path |
| `PYN_LANG` | `IT` | Help language: IT/EN |

### Linux (`pyn` / `pyt`)
| Variable | Default | Description |
|----------|---------|-------------|
| `PY_ENV` | (none) | Venv name in `${HOME}/${PY_ENV}` |
| `PY_PATH` | (auto) | Resolved absolute interpreter path |
| `PY_CMD` | `python` or `${HOME}/${PY_ENV}/bin/python` | Python command |
| `PATH_SCRIPTS` | `${HOME}/Scripts` | Shared scripts |
| `POD_PATH` | (system) | Podman data |
| `POD_APP` | `ntjobsos` | Podman image |

---

## Practical Examples

### 1. Python Environment Setup + Requirements (Windows)
```cmd
pyn.cmd py env myproject
pyn.cmd pip ri
```

### 2. Folder Sync with JSON Config (Windows/Linux)
```cmd
pyt.cmd sync sync_config.json
# or
./pyt sync sync_config.json
```

### 3. Generate Robocopy Backup Script (Windows)
```cmd
pyt.cmd sync_script "\\server\share" "E:" "backup.cmd"
```

### 4. File Copy with Variables (robocopy directive)
```cmd
pyt.cmd robocopy robocopy_config.json
```

### 5. Launch Podman Container (Windows/Linux)
```cmd
pyn.cmd podman crun myapp myimage:latest -p 8080:80
# or
./pyn podman crun myapp myimage:latest -p 8080:80
```

### 6. Run Script by Name (x / x.cmd)
```cmd
x.cmd pyn.cmd py path
x.cmd pyt.cmd sync config.json
./x pyn py path
./x pyt sync config.json
```

### 7. Document requirements.txt
```cmd
pyt.cmd reqdoc requirements.txt
# Creates requirements.md with name, version, purpose, deps, homepage
```

### 8. Disk Space Check
```cmd
pyt.cmd disk_check C: disk_report.txt 85
# Creates disk_warning.flg if > 85%
```

### 9. Compress Folder with Timestamp
```cmd
pyt.cmd 7z_ts "C:\Projects\myapp"
# Creates myapp_20261129.7z
```

### 10. Grep on Files
```cmd
pyt.cmd grep -r -i "TODO" src/
pyt.cmd grep -p "C:\Projects" "function.*async" *.py *.js
```

### 11. Document Conversions
```cmd
pyt.cmd doc2md manual.docx
pyt.cmd md2html readme.md readme.html
pyt.cmd md2page readme.md page.html   # Requires OPENROUTER_API
```

### 12. AI Model Catalog Reports
```cmd
pyt.cmd orouter models models.html
# Creates models.html + models.xlsx
pyt.cmd ocode models ocode_models.html
```

### 13. Interactive Form TUI/GUI/WEB
```cmd
pyt.cmd form fileform.json
```
See section **[pyt form — Interactive Form TUI/GUI/WEB](#pyt-form-interactive-form-tui-gui-web)** for full JSON schema documentation.

---

## pyt form — Interactive Form TUI/GUI/WEB

The `pyt form` command runs an interactive form described by a JSON file, using the external `pyt_form` library.

### Syntax

```cmd
pyt.cmd form fileform.json
```

The JSON file describes an interactive form. Structure: flat dictionary, key = unique **alphanumeric** `id` → object with `type`.

### Section `config` (mandatory, not an object)

```json
"config": { "mode": "TUI", "return.file": "results.json" }
```

| Parameter | Required | Values |
|---|---|---|
| `mode` | mandatory | `TUI` (console) \| `GUI` (tkinter window) \| `WEB` (`WEBFORM` accepted as alias, page + browser) |
| `return.file` | optional | path of results file; if relative, same folder as JSON; if missing, `<basename>_results.json` |
| `cmdline`, `wait` | optional | default command for BUTTON `EXEC` without `command` |

### Objects

#### WINDOW (at least one; first one is the main window)

```json
"win": { "type": "WINDOW", "title": "Title", "width": 60, "height": 16 }
```

`title` text at top, `width`/`height` dimensions (characters in TUI, ×8/×16 pixels in GUI).

#### THEME (optional; defaults if missing)

```json
"th": { "type": "THEME", "fg": "white", "bg": "blue", "frame": true }
```

`fg`/`bg`: `black red green yellow blue magenta cyan white default`.
`frame`: `true` = ASCII borders. Default automatic: `{fg: default, bg: default, frame: true}`.

#### LAYOUT (at least one)

```json
"lay": { "type": "LAYOUT", "title": "Data", "x": 1, "y": 1, "width": 50, "height": 10 }
```

Container area. `x`,`y` position in WINDOW (0 from edge), `width`,`height` dimensions. TEXT, LABEL, LIST and BUTTON **must** specify an existing `layout`.

#### TEXT (modifiable text, saved in results)

```json
"txt1": { "type": "TEXT", "layout": "lay", "value": "Name:" }
```

Modified by typing `txt1=New text`. Final value ends up in results.

#### LABEL (fixed label: shown, never saved)

```json
"lbl1": { "type": "LABEL", "layout": "lay", "caption": "Enter data:",
          "size": 30, "position": "LEFT" }
```

`caption` = text; `size` = width in characters (>0); `position` =
`LEFT` | `RIGHT` | `CENTER` (alignment within its area).

#### LIST (choice from list, saved in results)

```json
"lst1": { "type": "LIST", "layout": "lay",
          "options": ["small", "medium", "large"], "value": "" }
```

`options` = non-empty array of strings; `value` = current choice (`""` or one
of options). Set with `lst1=medium` (only values from list, otherwise error).
In GUI it is a dropdown menu, in WEB a `<select>`.

#### BUTTON (at least one with `EXIT`)

```json
"btn1": { "type": "BUTTON", "layout": "lay", "value": "Execute",
          "command": "cmd1", "action": "EXEC" },
"btn2": { "type": "BUTTON", "layout": "lay", "value": "Exit", "action": "EXIT" }
```

`value` = label (in TUI buttons are numbered `(1)`, `(2)`... in definition order). `command` = COMMAND id (if missing uses `config.cmdline`, which then becomes mandatory). `action`: `EXEC` (default, executes) or `EXIT` (closes form; at least one required).

#### COMMAND

```json
"cmd1": { "type": "COMMAND", "cmdline": "python backup.py --full", "wait": true }
```

`cmdline` = command (non-empty string, executed as list, never shell). `wait: true` = wait for completion (log exit code); `false` = start and continue (form can close while it runs).

## Interaction (TUI)

```
choice> 1            → press button 1
choice> txt1=Mario   → modify text
choice> lst1=medium  → choose from list
choice> 2            → press Exit → writes results and closes
```

## Generated Files (same folder as JSON)

- `<basename>.log` — one line `[YYYYMMDD:HHMMSS] EVENT ...` for:
  `FORM_START`, `TEXT_CHANGED`, `BUTTON_PRESSED`, `COMMAND_EXEC`,
  `COMMAND_EXIT_CODE` / `COMMAND_STARTED`, `INPUT_NON_VALIDO`, `FORM_END`
  (plus `THEME_DEFAULT` if THEME missing).
- `<basename>_results.json` (or `config.return.file`) — final values:
  TEXT and LIST with their value, BUTTON with last pressed label
  (`null` if never pressed). LABEL/THEME/WINDOW/LAYOUT/COMMAND excluded.

## Ready Examples

- `Examples/pyt_form_sample1.json` (`mode: TUI`)
- `Examples/pyt_form_sample2.json` (`mode: GUI`)
- `Examples/pyt_form_sample3.json` (`mode: WEBFORM`, alias of WEB)

All valid and complete: WINDOW+THEME+LAYOUT+LABEL+TEXT+LIST+2 BUTTON+COMMAND.
Non-interactive test: `echo 2 | pyt.cmd form Examples\pyt_form_sample1.json` (presses Exit immediately).

---


## Important Notes

1. **Windows-only:** `wsl_export`, `vhdx2vmdk`, `sync_script`, `a` (Access), `chrome auto`, `node`/`npm`/`npx`, `j` (Java), `ps` (PowerShell), `ocode startdesk`
2. **Linux-only:** `podman opt` → `fstrim`
3. **Cross-platform:** `sync`, `robocopy`, `grep`, `reqdoc`, `podman`, `rightlist`, `delfiles`, `dd` (raw disk Windows only), `doc2md`, `md2html`, `md2page`, `orouter`, `ocode`, `disk_check`, `7z_ts`, `git.push`, `git.pull`, `report`, `form`
4. **Logging:** `pyt.log` in script folder; `sync` creates per-job logs
5. **JSON Paths:** Use forward slash `//server/share` (auto-normalized to `\\server\share` on Windows)
6. **Quotes:** All `pyt.py` directives strip `"` `'` from params

---

## Configuration File Examples

### `sync_config.json`
```json
{
  "type": "file",
  "source": "C:\\source",
  "dest": "D:\\backup",
  "mode": "mirror",
  "log": "sync.log"
}
```

### `robocopy_config.json` (with variables)
```json
{
  "settings": {
    "log": "robocopy.log",
    "err.exit": true,
    "name": "myapp",
    "github": "G:\\GitHub"
  },
  "actions": {
    "deploy": {
      "path_source": "${CD}\\${S:NAME}",
      "path_dest": "${S:GITHUB}\\${S:NAME}",
      "mode": "overwrite",
      "files": ["${S:NAME}*.py", "*.md", "*.json"]
    }
  }
}
```

### `git_push_config.json`
```json
{
  "repo": "https://github.com/user/repo.git",
  "token": "ghp_xxx",
  "branch": "main",
  "commit_message": "Auto commit",
  "log": "git_push.log"
}
```

---

## pyt media — qrcode & mdtovideo

The `pyt_media.py` module implements two directives, both driven **entirely by a mandatory JSON file** containing a `jobs` array (one output per job). All execution parameters (`out_dir`, `force`, `manifest`, `ffmpeg`, `keep_frames`, ...) belong to the JSON `config` section; CLI flags are optional overrides only. Works on **Windows and Linux**.

Detailed specification: `prompt_pyt_media.md`. Bilingual help: `pyt help qrcode`, `pyt help mdtovideo`, `pyt qrcode help`, `pyt mdtovideo help`, `python pyt_media.py help`.

### `qrcode <file.json>`

Generates one or more QR codes as PNG (lossless, default) or SVG (vector), with an optional centered `.png` logo (`ERROR_CORRECT_H` is applied automatically when a logo is present; white padded rounded badge; quiet zone `border >= 4`).

Job fields: `name` (required), `url` (required, http/https), `image` (`png` | `svg`), `logo` (`.png` path), plus optional `output`, `enabled` and per-job overrides.

Config fields: `out_dir`, `force`, `manifest` (CSV, default `qrcode_manifest.csv`), `suffix_hash`, `image`, `error_correction` (L/M/Q/H), `box_size`, `border`, `fill_color`, `back_color`, `logo_ratio` (0.05–0.25), `padding_ratio`. Relative paths resolve against the JSON file directory.

```cmd
pyt qrcode qrcode_jobs.json
```

```json
{
  "config": {
    "out_dir": "G:\\Stampe\\QR",
    "force": true,
    "image": "png",
    "border": 4,
    "logo_ratio": 0.18,
    "manifest": "qrcode_manifest.csv"
  },
  "jobs": [
    { "name": "promo", "url": "https://example.com/promo", "logo": "logo.png" },
    { "name": "menu", "image": "svg", "url": "https://example.com/menu" }
  ]
}
```

On Linux use forward-slash paths, e.g. `"out_dir": "/home/user/QR"`. Dependency: `pip install "qrcode[pil]"`.

### `mdtovideo <file.json>`

Renders Markdown into slide PNGs with Pillow and encodes them with FFmpeg into **MP4**, **MKV** or **WEBM**, with optional audio track and CSV manifest.

Required job fields:
1. `name` — job name and output video base name
2. `markdown` — `.md` file path (relative to JSON or absolute) **or** inline Markdown text (alias `markdwon` accepted)
3. `outformat` — `mp4`, `mkv` or `webm`

Optional config/job parameters: `out_dir`, `ffmpeg`, `keep_frames`, `force`, `manifest` (default `mdtovideo_manifest.csv`), `suffix_hash`, `outformat`, `width` (1280), `height` (720), `fps` (24), `slide_duration` (5.0), `split` (`heading` | `page` | `single`), `lines_per_slide` (12), `font`, `font_bold`, `font_mono`, `font_size` (36), `margin` (80), `bg_color`, `fg_color`, `accent_color`, `title`, `audio`, `crf` (23, 32 for webm), `output`, `enabled`.

Supported Markdown: `#`/`##`/`###` headings, bullets/numbered lists, fenced code blocks, quotes, horizontal rules, `**bold**`, `*italic*`, `` `code` `` and `[text](url)`.

```cmd
pyt mdtovideo mdtovideo_jobs.json
```

```json
{
  "config": {
    "out_dir": "G:\\Video",
    "ffmpeg": "X:\\_Applic\\FFmpeg\\ffmpeg.exe",
    "keep_frames": true,
    "force": true,
    "width": 1280,
    "height": 720,
    "fps": 24
  },
  "jobs": [
    { "name": "presentation", "markdown": "docs/presentation.md", "outformat": "mp4" },
    { "name": "notes", "markdown": "# Notes\n- First item", "outformat": "webm" }
  ]
}
```

On Linux, set `"out_dir": "/home/user/Videos"` and `"ffmpeg": "ffmpeg"` (resolved via `PATH`) or an absolute path such as `"/usr/bin/ffmpeg"`; omitting `ffmpeg` also auto-detects it in `PATH`. Fonts auto-detect DejaVu on Linux and Segoe UI/Consolas on Windows. Dependencies: `pip install pillow` + FFmpeg (`winget install Gyan.FFmpeg` on Windows, `sudo apt install ffmpeg` on Linux).

---

*End of Manual — Version 20270101*