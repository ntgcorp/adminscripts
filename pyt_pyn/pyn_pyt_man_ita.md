# Manuale d'uso pyn_pyt - Toolkit Python Windows/Linux

**Versione:** 20270101  
**Autore:** NTGCORP  
**Repository:** `G:\Il mio Drive\Progetti\pyt_pyn`

---

## Indice

1. [Panoramica](#panoramica)
2. [pyn.cmd (Windows)](#pyncmd-windows)
3. [pyt.cmd (Windows)](#pytcmd-windows)
4. [pyt.py - Direttive Python](#pytpy---direttive-python)
5. [x.cmd (Windows)](#xcmd-windows)
6. [x (Linux)](#x-linux)
7. [pyn (Linux)](#pyn-linux)
8. [pyt (Linux)](#pyt-linux)
9. [Installazione Linux](#installazione-linux)
10. [Variabili d'ambiente](#variabili-dambiente)
11. [Esempi pratici](#esempi-pratici)
12. [pyt form — Form interattivo TUI/GUI/WEB](#pyt-form-form-interattivo)
13. [pyt media — qrcode & mdtovideo](#pyt-media--qrcode--mdtovideo)

---

## Panoramica

Il toolkit **pyn_pyt** fornisce un sistema unificato per:
- **Gestione ambienti Python portabili** (Windows: `pyn.cmd`, Linux: `pyn`)
- **Esecuzione direttive di sistema** via `pyt.py` (Windows: `pyt.cmd`, Linux: `pyt`)
- **Launcher script per nome** (`x.cmd` / `x`) con ricerca in cartelle configurate

Tutti gli strumenti sono **standalone**, non richiedono installazione Python system-wide, e funzionano con interpreti portabili.

---

## pyn.cmd (Windows)

### Sintassi
```cmd
pyn.cmd [script.py | dominio comando [parametri...]]
```

### Domini principali

| Dominio | Descrizione |
|---------|-------------|
| `py` | Comandi estesi Python (env, version, mod, path, REPL, upgrade) |
| `pip` | Gestione pacchetti (check, pc, dna, pu, i, u, ulist, uexec, re, ri) |
| `podman` | Container management (machine, crun, cstop, image, list, export, stop, reset, opt, shell) |
| `pandoc` | Conversioni documenti (doc2md, pdf2md, md2html) |
| `b` | Esecuzione script Bash via Git-Bash |
| `git` | Git da percorsi noti (V:\tools\Git\bin, C:\Program Files\Git\bin) |
| `j` | Java (.java, .class, .jar) con compilazione automatica |
| `ps` | PowerShell (ps_start.ps1 o script .ps1 custom) |
| `ocode` | Avvio OpenCode (start/startdesk) |
| `a` | Microsoft Access |
| `node`/`npm`/`npx` | Node.js portable |
| `chrome` | Chrome con remote debugging |

### Comando `py path` (v20261126+)
```cmd
pyn.cmd py path          # Mostra PY_PATH, PY_TYPE, PY_ENV, PY_CMD risolti
pyn.cmd py path export   # Idem + persistenza cross-session con SETX
```

**Output:**
```
PY_PATH=V:\Tools\PYTHONX64
PY_TYPE=X64
PY_ENV=myenv
PY_CMD=V:\Tools\PYTHONX64\myenv\Scripts\python.exe
```

### Comando `py env`
```cmd
pyn.cmd py env myenv          # Attiva/crea ambiente virtuale
pyn.cmd py envzero [args]     # Esegue con python base (no venv)
pyn.cmd py envmake nome       # Crea nuovo ambiente a livello PYTHON%PY_TYPE%
pyn.cmd py version            # Versione Python
pyn.cmd py mod modulo [args]  # python -m modulo
pyn.cmd py REPL               # REPL_python.py da PATH_SCRIPTS
pyn.cmd py upgrade            # pip upgrade + list outdated
pyn.cmd py upgradeall         # Upgrade per X32, X64, W64
```

### Comando `pip`
```cmd
pyn.cmd pip check      # Verifica dipendenze
pyn.cmd pip pc         # Cache purge
pyn.cmd pip dna        # Rimuove installazione dna rotta
pyn.cmd pip pu         # Upgrade solo pip
pyn.cmd pip i pkg      # Install (solo wheels)
pyn.cmd pip u pkg      # Upgrade dry-run
pyn.cmd pip ulist      # Genera pipupgrade.txt
pyn.cmd pip uexec      # Esegue upgrade da pipupgrade.txt
pyn.cmd pip re         # Crea requirements.txt
pyn.cmd pip ri         # Installa da requirements.txt
```

### Comando `podman`
```cmd
pyn.cmd podman machine start|stop
pyn.cmd podman crun nome_container nome_immagine [args]
pyn.cmd podman cstop nome_container
pyn.cmd podman stop                 # Ferma tutti
pyn.cmd podman reset                # Rimuove tutti (anche fermi)
pyn.cmd podman image set nome
pyn.cmd podman list machines|images|containers|all
pyn.cmd podman export immagine file.tar
pyn.cmd podman import file.tar
pyn.cmd podman shell container cmd  # exec -it
pyn.cmd podman opt                  # Ottimizza VHDX (Windows Admin)
```

### Variabili chiave Windows
| Variabile | Default | Descrizione |
|-----------|---------|-------------|
| `PY_TYPE` | `X64` | Tipo Python: X32, X64, W64 |
| `PY_ENV` | `myenv` | Nome ambiente virtuale |
| `PATH_SCRIPTS` | `G:\Il mio Drive\Scripts` | Cartella script condivisi |
| `POD_PATH` | `c:\podman` | Dati Podman |
| `POD_APP` | `ntjobsos` | Immagine Podman default |

### Ricerca Python (ordine priorità)
1. `K:\Tools\Python%PY_TYPE%` (se `K:\MACH0_PROD.TXT` esiste)
2. `D:\APPLIC\Python%PY_TYPE%`
3. `C:\APPLIC\Python%PY_TYPE%`
4. `%~dp0..\TOOLS\Python%PY_TYPE%` (locale allo script)
5. Varianti con suffisso versione (`_*`, `*`)

---

## pyt.cmd (Windows)

### Sintassi
```cmd
pyt.cmd [direttiva] [parametri...]
pyt.cmd @file_direttive.txt
```

### Direttive disponibili

| Direttiva | Parametri | Descrizione |
|-----------|-----------|-------------|
| `help`, `h` | `[direttiva]` | Mostra help generale o help dettagliato di una direttiva |
| `doc2md` | `<file.docx>` | DOCX → Markdown (richiede `pypandoc`) |
| `md2html` | `<in.md> <out.html>` | Markdown → HTML (richiede `markdown`) |
| `md2page` | `<in.md> <out.html>` | Markdown → HTML page via OpenRouter API (`OPENROUTER_API`) |
| `orouter` | `models <file.html>` | Catalogo modelli OpenRouter → HTML + XLSX |
| `ocode` | `models <file.html>` | Catalogo modelli OpenCode (models.dev) → HTML + XLSX |
| `wsl_export` | `<container> <out.tar>` | Esporta container WSL (solo Windows) |
| `vhdx2vmdk` | `<in.vhdx> <out.vmdk> --qemu <qemu-img.exe>` | VHDX → VMDK via qemu-img (solo Windows; `--qemu` obbligatorio) |
| `7z_ts` | `<pathsource> [7z.exe]` | Comprime cartella in .7z con timestamp |
| `disk_check` | `<disk> <report> <warn_pct>` | Check spazio disco, genera report, flag warning |
| `sync` | `<config.json>` | Sync cartelle (file, filesync, ftp, ssh) |
| `sync_script` | `[src] [dest] [out.cmd]` | Genera script robocopy mirror (solo Windows) |
| `robocopy` | `<config.json>` | Copia file per JSON (Windows/Linux, usa shutil) |
| `git.push`/`git.pull` | `<config.json>` | GitHub push/pull con token |
| `report` | `<template> <json> <out_base>` | Render template per record JSON (lib `pyt_report`) |
| `form` | `<fileform.json>` | Form interattivo TUI/GUI/WEB (lib `pyt_form`) |
| `grep` | `[-i] [-v] [-r] [-p path] <pattern> [files]` | Regex search su file |
| `reqdoc` | `<requirements.txt>` | Documenta librerie in .md |
| `podman` | `<config.json>` | Gestisce container Podman da JSON |
| `rightlist` | `<src> <check> <list.txt>` | Lista file in check ma non in src |
| `delfiles` | `<list.txt>` | Elimina file/dir da lista (output rightlist) |
| `dd` | `if=... of=... [opzioni]` | Copia a basso livello stile dd (raw disk solo Windows; accetta anche lettere di unità) |
| `qrcode` | `<file.json>` | Genera QR code (PNG/SVG, logo opzionale) da job JSON (`pyt_media`) |
| `mdtovideo` | `<file.json>` | Converte Markdown in video (mp4/mkv/webm) da job JSON (`pyt_media`) |
| `gtools` | `<filecomandi.json> [--apply]` | Esegue job Gmail/Drive da JSON (dry-run di default) |
| `gconnet`, `gconnect` | `[cred.json]` | Solo connessione OAuth2 Google; salva token per `gtools` |
| `@ file` | — | Esegue direttive da file (una per riga, `;` commento) |

### Logging
Tutte le direttive (eccetto `help`) loggano `PYT.START:` / `PYT.END:` su console e `pyt.log` nella cartella dello script.

### Esempio `sync` config
```json
{
  "type": "file",
  "source": "C:\\source",
  "dest": "D:\\dest",
  "mode": "mirror",
  "log": "sync.log"
}
```

### Esempio `robocopy` config (con variabili `${CD}`, `${A}`, `${S:NAME}`)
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
Variabili supportate:
- `${CD}` → cartella corrente
- `${A}` → nome azione corrente
- `${S:NOME_SETTING}` → valore setting (case-insensitive)

---

## x.cmd (Windows)

### Sintassi
```cmd
x.cmd scriptname [parametri...]
x.cmd s comando [parametri...]   (cerca SOLO in G:\Il mio Drive\Scripts)
```

### Script riconosciuti (tabella `SCRIPTNAMES`)
| Nome | Estensioni fallback |
|------|---------------------|
| `pyn.cmd` | — |
| `pyt.cmd` | — |
| `pyt` | `.cmd`, `.bat`, `.exe` |
| `pyn` | `.cmd`, `.bat`, `.exe` |

### Cartelle di ricerca (array `FOLDERS`, priorità ordine)
1. `g:\Il mio Drive\Scripts`
2. `K:\Scripts`
3. `V:\Scripts`
4. `K:\Tools`

### Comando speciale `s`
```cmd
x.cmd s myscript arg1 arg2
```
Cerca **solo** in `G:\Il mio Drive\Scripts` con fallback `.cmd`, `.bat`, `.exe`. Non usa tabella `SCRIPTNAMES` né array `FOLDERS`.

### Esempi
```cmd
x.cmd pyn.cmd py path
x.cmd pyt sync config.json
x.cmd pyt.cmd robocopy config.json
x.cmd s deploy.bak arg1
```

---

## x (Linux)

### Sintassi
```bash
./x scriptname [parametri...]
./x s comando [parametri...]   (cerca SOLO in ${HOME}/Scripts)
```

### Script riconosciuti
| Nome | Estensioni fallback |
|------|---------------------|
| `pyn` | `.sh`, `.py`, `.bin` |
| `pyt` | `.sh`, `.py`, `.bin` |

### Cartelle di ricerca (priorità)
1. `${HOME}/Scripts`
2. `${HOME}/.local/bin`

### Comando speciale `s`
```bash
./x s myscript arg1 arg2
```
Cerca **solo** in `${HOME}/Scripts` con fallback `.sh`, `.py`, `.bin`.

### Esempi
```bash
./x pyn py path
./x pyt sync config.json
./x s deploy.sh arg1
```

---

## pyn (Linux)

### Sintassi
```bash
./pyn [script.py | dominio comando [parametri...]]
```

### Differenze chiave vs Windows
- **PY_TYPE ignorato** — solo `PY_ENV`
- Se `PY_ENV` non impostato: `python script.py`
- Se `PY_ENV` impostato: `${HOME}/${PY_ENV}/bin/python script.py`
- `PATH_SCRIPTS` default: `${HOME}/Scripts`
- Nessun supporto per: `wsl_export`, `vhdx2vmdk`, `sync_script`, `a` (Access), `node`/`npm`/`npx`, `j` (Java), `ps` (PowerShell), `ocode startdesk`, `chrome auto` (usa auto-detect Linux)

### Comando `py path`
```bash
./pyn py path          # Mostra PY_PATH, PY_ENV, PY_CMD
./pyn py path export   # Idem + aggiunge a ~/.bashrc
```

### Comando `podman opt`
Su Linux esegue `fstrim -av` (no Optimize-VHD).

---

## pyt (Linux)

### Sintassi
```bash
./pyt [direttiva] [parametri...]
./pyt @file_direttive.txt
```

Launcher minimale: esegue direttamente `python3 pyt.py <parametri...>` (nessuna delega a `./pyn`, nessuna risoluzione di ambienti; usare `./pyn` per la gestione dei venv). Stesse direttive di `pyt.cmd` eccetto quelle Windows-only. Per la tabella in inglese di tutti i comandi vedi `pyt_help.html`.

---

## Installazione Linux

### File da deployare
```
pyt          (launcher pyt.py)
pyn          (launcher Python management)
x            (launcher per nome script)
pyn_pyt_exec.sh    (script installazione)
```

### Installazione automatica
```bash
# Rende eseguibili + aggiunge ${HOME}/Scripts al PATH
bash pyn_pyt_exec.sh --install

# Verifica stato
bash pyn_pyt_exec.sh --check

# Disinstalla (rimuove bit eseguibile)
bash pyn_pyt_exec.sh --uninstall
```

### Installazione manuale
```bash
chmod +x pyt pyn x
# Aggiungi al PATH (in ~/.bashrc o ~/.profile)
export PATH="${HOME}/Scripts:${PATH}"
```

### Struttura cartelle consigliata
```
${HOME}/Scripts/
├── pyt
├── pyn
├── x
├── pyn_pyt_exec.sh
├── REPL_python.py          (per pyn py REPL)
├── pyt.py                  (core direttive)
└── config/                 (file .json per sync, robocopy, ecc.)
```

---

## Variabili d'ambiente

### Windows (`pyn.cmd`)
| Variabile | Default | Descrizione |
|-----------|---------|-------------|
| `PY_TYPE` | `X64` | X32, X64, W64 |
| `PY_ENV` | `myenv` | Nome venv |
| `PY_PATH` | (auto) | Path base Python risolto |
| `PY_CMD` | (auto) | Interprete finale (venv o base) |
| `PATH_SCRIPTS` | `G:\Il mio Drive\Scripts` | Script condivisi |
| `POD_PATH` | `c:\podman` | Dati Podman |
| `POD_APP` | `ntjobsos` | Immagine Podman |
| `POD_IMAGE` | (da `podman image set`) | Immagine per crun |
| `NODEJS_PATH` | (auto) | Path Node.js portable |
| `JAVANTG_PATH` | (da `java_start.cmd`) | Path Java |
| `PYN_LANG` | `IT` | Lingua help: IT/EN |

### Linux (`pyn` / `pyt`)
| Variabile | Default | Descrizione |
|-----------|---------|-------------|
| `PY_ENV` | (nessuno) | Nome venv in `${HOME}/${PY_ENV}` |
| `PY_PATH` | (auto) | Path assoluto interprete risolto |
| `PY_CMD` | `python` o `${HOME}/${PY_ENV}/bin/python` | Comando python |
| `PATH_SCRIPTS` | `${HOME}/Scripts` | Script condivisi |
| `POD_PATH` | (sistema) | Dati Podman |
| `POD_APP` | `ntjobsos` | Immagine Podman |

---

## Esempi pratici

### 1. Setup ambiente Python + install requirements (Windows)
```cmd
pyn.cmd py env myproject
pyn.cmd pip ri
```

### 2. Sync cartelle con config JSON (Windows/Linux)
```cmd
pyt.cmd sync sync_config.json
# o
./pyt sync sync_config.json
```

### 3. Genera script robocopy per backup (Windows)
```cmd
pyt.cmd sync_script "\\server\share" "E:" "backup.cmd"
```

### 4. Copia file con variabili (robocopy directive)
```cmd
pyt.cmd robocopy robocopy_config.json
```

### 5. Avvia container Podman (Windows/Linux)
```cmd
pyn.cmd podman crun myapp myimage:latest -p 8080:80
# o
./pyn podman crun myapp myimage:latest -p 8080:80
```

### 6. Esegui script per nome (x / x.cmd)
```cmd
x.cmd pyn.cmd py path
x.cmd pyt.cmd sync config.json
./x pyn py path
./x pyt sync config.json
```

### 7. Documenta requirements.txt
```cmd
pyt.cmd reqdoc requirements.txt
# Crea requirements.md con nome, versione, scopo, dipendenze, homepage
```

### 8. Check spazio disco
```cmd
pyt.cmd disk_check C: disk_report.txt 85
# Crea disk_warning.flg se > 85%
```

### 9. Comprimi cartella con timestamp
```cmd
pyt.cmd 7z_ts "C:\Projects\myapp"
# Crea myapp_20261129.7z
```

### 10. Grep su file
```cmd
pyt.cmd grep -r -i "TODO" src/
pyt.cmd grep -p "C:\Projects" "function.*async" *.py *.js
```

### 11. Conversione documenti
```cmd
pyt.cmd doc2md manual.docx
pyt.cmd md2html readme.md readme.html
pyt.cmd md2page readme.md page.html   # Richiede OPENROUTER_API
```

### 12. Report catalogo modelli AI
```cmd
pyt.cmd orouter models models.html
# Crea models.html + models.xlsx
pyt.cmd ocode models ocode_models.html
```

### 13. Form interattivo TUI/GUI/WEB
```cmd
pyt.cmd form fileform.json
```
Vedi sezione **[pyt form — Form interattivo TUI/GUI/WEB](#pyt-form-form-interattivo)** per la documentazione completa dello schema JSON.

---

## pyt form — Form interattivo TUI/GUI/WEB

Il comando `pyt form` esegue un form interattivo descritto da un file JSON, utilizzando la libreria esterna `pyt_form`.

### Sintassi

```cmd
pyt.cmd form fileform.json
```

Il file JSON descrive un form interattivo. Struttura: dizionario piatto, chiave = `id` univoco **alfanumerico** → oggetto con `type`.

### Sezione `config` (obbligatoria, non è un oggetto)

```json
"config": { "mode": "TUI", "return.file": "risultati.json" }
```

| Parametro | Obbligo | Valori |
|---|---|---|
| `mode` | obbligatorio | `TUI` (console) \| `GUI` (finestra tkinter) \| `WEB` (`WEBFORM` accettato come alias, pagina + browser) |
| `return.file` | opzionale | path del file risultati; se relativo, cartella del JSON; se assente, `<basename>_results.json` |
| `cmdline`, `wait` | opzionali | comando di default per i BUTTON `EXEC` senza `command` |

### Oggetti

#### WINDOW (almeno uno; il primo è la finestra principale)

```json
"win": { "type": "WINDOW", "title": "Titolo", "width": 60, "height": 16 }
```

`title` REPLo in alto, `width`/`height` dimensioni (caratteri in TUI, ×8/×16 pixel in GUI).

#### THEME (opzionale; se assente vale il default)

```json
"th": { "type": "THEME", "fg": "white", "bg": "blue", "frame": true }
```

`fg`/`bg`: `black red green yellow blue magenta cyan white default`.
`frame`: `true` = bordi ASCII. Default automatico: `{fg: default, bg: default, frame: true}`.

#### LAYOUT (almeno uno)

```json
"lay": { "type": "LAYOUT", "title": "Dati", "x": 1, "y": 1, "width": 50, "height": 10 }
```

Area contenitore. `x`,`y` posizione in WINDOW (0 dal bordo), `width`,`height` dimensioni. TEXT, LABEL, LIST e BUTTON **devono** indicare `layout` esistente.

#### TEXT (REPLo modificabile, salvato in results)

```json
"txt1": { "type": "TEXT", "layout": "lay", "value": "Nome:" }
```

Si modifica digitando `txt1=Nuovo REPLo`. Il valore finale finisce in results.

#### LABEL (etichetta fissa: mostrata, mai salvata)

```json
"lbl1": { "type": "LABEL", "layout": "lay", "caption": "Inserire i dati:",
          "size": 30, "position": "LEFT" }
```

`caption` = REPLo; `size` = larghezza in caratteri (>0); `position` = `LEFT` | `RIGHT` | `CENTER` (allineamento nella sua area).

#### LIST (scelta da elenco, salvata in results)

```json
"lst1": { "type": "LIST", "layout": "lay",
          "options": ["piccolo", "medio", "grande"], "value": "" }
```

`options` = array non vuoto di stringhe; `value` = scelta attuale (`""` o una delle options). Si imposta con `lst1=medio` (solo valori in lista, altrimenti errore). In GUI è un menu a tendina, in WEB un `<select>`.

#### BUTTON (almeno uno con `EXIT`)

```json
"btn1": { "type": "BUTTON", "layout": "lay", "value": "Esegui",
          "command": "cmd1", "action": "EXEC" },
"btn2": { "type": "BUTTON", "layout": "lay", "value": "Esci", "action": "EXIT" }
```

`value` = etichetta (nel TUI i bottoni sono numerati `(1)`, `(2)`... in ordine di definizione). `command` = id del COMMAND (se manca si usa `config.cmdline`, che allora diventa obbligatorio). `action`: `EXEC` (default, esegue) oppure `EXIT` (chiude il form; ne serve almeno uno).

#### COMMAND

```json
"cmd1": { "type": "COMMAND", "cmdline": "python backup.py --full", "wait": true }
```

`cmdline` = comando (stringa non vuota, eseguito come lista, mai shell). `wait: true` = attendi la fine (log exit code); `false` = avvia e continua (il form può chiudersi mentre gira).

## Interazione (TUI)

```
scelta> 1            → preme il bottone 1
scelta> txt1=Mario   → modifica il REPLo
scelta> lst1=medio   → sceglie dalla lista
scelta> 2            → preme Esci → scrive results e chiude
```

## File generati (stessa cartella del JSON)

- `<basename>.log` — una riga `[YYYYMMDD:HHMMSS] EVENTO ...` per:
  `FORM_START`, `TEXT_CHANGED`, `BUTTON_PRESSED`, `COMMAND_EXEC`,
  `COMMAND_EXIT_CODE` / `COMMAND_STARTED`, `INPUT_NON_VALIDO`, `FORM_END`
  (più `THEME_DEFAULT` se manca il THEME).
- `<basename>_results.json` (o `config.return.file`) — valori finali:
  TEXT e LIST con il loro valore, BUTTON con l'ultima etichetta premuta
  (`null` se mai premuto). LABEL/THEME/WINDOW/LAYOUT/COMMAND esclusi.

## Esempi pronti

- `Examples/pyt_form_sample1.json` (`mode: TUI`)
- `Examples/pyt_form_sample2.json` (`mode: GUI`)
- `Examples/pyt_form_sample3.json` (`mode: WEBFORM`, alias di WEB)

Tutti validi e completi: WINDOW+THEME+LAYOUT+LABEL+TEXT+LIST+2 BUTTON+COMMAND.
Prova non interattiva: `echo 2 | pyt.cmd form Examples\pyt_form_sample1.json` (preme subito Esci).

---


## Note importanti

1. **Windows-only:** `wsl_export`, `vhdx2vmdk`, `sync_script`, `a` (Access), `chrome auto`, `node`/`npm`/`npx`, `j` (Java), `ps` (PowerShell), `ocode startdesk`
2. **Linux-only:** `podman opt` → `fstrim`
3. **Cross-platform:** `sync`, `robocopy`, `grep`, `reqdoc`, `podman`, `rightlist`, `delfiles`, `dd` (raw disk solo Windows), `doc2md`, `md2html`, `md2page`, `orouter`, `ocode`, `disk_check`, `7z_ts`, `git.push`, `git.pull`, `report`, `form`
4. **Logging:** `pyt.log` nella cartella script; `sync` crea log per-job
5. **Path JSON:** Usa forward slash `//server/share` (auto-normalizzato a `\\server\share` su Windows)
6. **Virgolette:** Tutte le direttive `pyt.py` strippano `"` `'` dai parametri

---

## File di configurazione esempio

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

### `robocopy_config.json` (con variabili)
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

Il modulo `pyt_media.py` implementa due direttive, entrambe governate **esclusivamente da un file JSON obbligatorio** contenente un array `jobs` (un output per ogni job). Tutti i parametri di esecuzione (`out_dir`, `force`, `manifest`, `ffmpeg`, `keep_frames`, ...) si dichiarano nella sezione `config` del JSON; gli flag CLI restano solo override opzionali. Funziona su **Windows e Linux**.

Specifiche dettagliate: `prompt_pyt_media.md`. Help bilingue: `pyt help qrcode`, `pyt help mdtovideo`, `pyt qrcode help`, `pyt mdtovideo help`, `python pyt_media.py help`.

### `qrcode <file.json>`

Genera uno o più QR code in PNG (lossless, default) o SVG (vettoriale), con eventuale logo `.png` centrale: correzione errori `H` automatica con logo, badge bianco con padding e angoli arrotondati, quiet zone `border >= 4`.

Campi di ogni job: `name` (obbligatorio), `url` (obbligatorio, http/https), `image` (`png` | `svg`), `logo` (percorso `.png`), più `output`, `enabled` ed eventuali override dei parametri di `config`.

Campi di `config`: `out_dir`, `force`, `manifest` (CSV, default `qrcode_manifest.csv`), `suffix_hash`, `image`, `error_correction` (L/M/Q/H), `box_size`, `border`, `fill_color`, `back_color`, `logo_ratio` (0.05–0.25), `padding_ratio`. I percorsi relativi sono risolti rispetto alla cartella del file JSON.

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
    { "name": "promo", "url": "https://esempio.it/promo", "logo": "logo.png" },
    { "name": "menu", "image": "svg", "url": "https://esempio.it/menu" }
  ]
}
```

Su Linux usare percorsi con slash, es. `"out_dir": "/home/user/QR"`. Dipendenza: `pip install "qrcode[pil]"`.

### `mdtovideo <file.json>`

Trasforma il Markdown in slide PNG con Pillow e le codifica con FFmpeg nei formati **MP4**, **MKV** o **WEBM**, con eventuale traccia audio e manifest CSV.

Parametri obbligatori di ogni job:
1. `name` — nome del job e base del file video
2. `markdown` — percorso di un file `.md` (relativo al JSON o assoluto) **oppure** testo Markdown inline (alias `markdwon` accettato)
3. `outformat` — `mp4`, `mkv` oppure `webm`

Parametri opzionali in `config` (sovrascrivibili per job): `out_dir`, `ffmpeg`, `keep_frames`, `force`, `manifest` (default `mdtovideo_manifest.csv`), `suffix_hash`, `outformat`, `width` (1280), `height` (720), `fps` (24), `slide_duration` (5.0), `split` (`heading` | `page` | `single`), `lines_per_slide` (12), `font`, `font_bold`, `font_mono`, `font_size` (36), `margin` (80), `bg_color`, `fg_color`, `accent_color`, `title`, `audio`, `crf` (23; 32 per webm), `output`, `enabled`.

Markdown supportato: intestazioni `#`/`##`/`###`, elenchi puntati/numerati, blocchi di codice, citazioni, righe di separazione, `**grassetto**`, `*corsivo*`, `` `codice` ``, `[testo](url)`.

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
    { "name": "presentazione", "markdown": "docs/presentazione.md", "outformat": "mp4" },
    { "name": "note", "markdown": "# Note\n- Primo punto", "outformat": "webm" }
  ]
}
```

Su Linux impostare `"out_dir": "/home/user/Video"` e `"ffmpeg": "ffmpeg"` (risolto dal `PATH`) oppure un percorso assoluto come `"/usr/bin/ffmpeg"`; omettendo `ffmpeg` viene rilevato automaticamente nel `PATH`. I font TTF vengono rilevati automaticamente (DejaVu su Linux, Segoe UI/Consolas su Windows). Dipendenze: `pip install pillow` + FFmpeg (`winget install Gyan.FFmpeg` su Windows, `sudo apt install ffmpeg` su Linux).

---

*Fine manuale — Versione 20270101*