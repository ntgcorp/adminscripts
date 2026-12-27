# pyn_pyt — Toolkit Python Portabile (Windows/Linux)

Strumento unificato per l'automazione sistemistica, backup, sincronizzazione e gestione servizi Google.
Costituito da:

- **`pyn.cmd` / `pyn`** — Launcher Python e comando esteso (ambienti, pip, podman, node, chrome, git, bash, access, ecc.)
- **`pyt.py` / `pyt`** — Tool multi-direttiva con plugin esterni (`pyt_*.py`) per operazioni su file, dischi, sincronizzazione e servizi Google (Gmail, Drive)
- **`x.cmd` / `x`** — Script launcher per nome, cerca ed esegue gli script principali da qualsiasi percorso

Questo repository non richiede installazione Python system-wide: funziona con interpreti portabili configurati tramite le variabili `PY_TYPE` e `PY_ENV`.

## Componenti principali

| Componente | Descrizione |
|---|---|
| `pyn.cmd` / `pyn` | Launcher Python portabile e comando esteso (`py`, `pip`, `podman`, `pandoc`, `b`, `git`, `j`, `ps`, `ocode`, `a`, `node`, `npm`, `npx`, `chrome`, `log`) |
| `pyt.py` / `pyt` | Tool multi-direttiva (`help`, `7z_ts`, `doc2md`, `md2html`, `md2page`, `orouter`, `ocode`, `bkh`, `wsl_export`, `vhdx2vmdk`, `disk_check`, `sync`, `sync_script`, `robocopy`, `dd`, `reqdoc`, `podman`, `form`, `grep`, `report`, `git.push`, `git.pull`, `gtools`, `gconnet`, `gconnect`) |
| `x.cmd` / `x` | Launcher per nome: esegue script principali da qualsiasi cartella |
| `pyt_gtools.py` | Plugin per Google Tools: Gmail `mail.label`, Drive `drive.upload`, connessione `gconnect`/`gconnet` |

## Plugin `pyt_*.py` disponibili

| Plugin | Direttiva `pyt` | Scopo |
|---|---|---|
| `pyt_gtools.py` | `gtools`, `gconnet`, `gconnect` | Job dichiarativi su Gmail (etichettatura), Google Drive (upload file) e autenticazione OAuth2 |
| `pyt_harness.py` | `ocode`, `orouter` | Catalogo modelli OpenCode/OpenRouter, sincronizzazione sessioni/DB, server/client remoto |
| `pyt_bkh.py` | `bkh` | Gestione segnalibri Chrome (export, ordine, homepage, check, merge, delete) |
| `pyt_form.py` | `form` | Form interattivo (TUI/GUI/WEB) con risultati JSON e log |
| `pyt_report.py` | `report` | Rendering report da template JSON |
| `pyt_grep.py` | `grep` | Ricerca regex su file/cartelle con sostituzione e simulazione |

## Direttive `pyt` principali

| Direttiva | Scopo |
|---|---|
| `gtools <file.json>` | Esegue job dichiarativi su Gmail e Google Drive da file JSON |
| `gconnet [cred.json]` | Connessione OAuth2 standalone a Google (salva token per riutilizzo) |
| `gconnect [cred.json]` | Alias di `gconnet` |
| `mail.label` (cmd JSON) | Etichetta email Gmail filtrate per mittente/oggetto/corpo e finestra temporale |
| `drive.upload` (cmd JSON) | Carica file su Google Drive (wildcard, sottodirectory, upload riprendibile) |

## Documentazione dettagliata

Per l'uso completo di `pyn` / `pyt` / `x` e di tutte le direttive, consultare i manuali dedicati:

- **Italiano:** [`pyn_pyt_man_ita.md`](pyn_pyt_man_ita.md)
- **Inglese:** [`pyn_pyt_man_eng.md`](pyn_pyt_man_eng.md)
- **Specifica `pyt_gtools.py`:** [`prompt_pyt_gtools.md`](prompt_pyt_gtools.md)

## Esempio rapido

```cmd
:: Connessione a Google (salva token)
pyn.cmd gconnet credentials.json

:: Esegui job da file JSON (etichetta email e carica file su Drive)
pyt.py gtools gtools_commands.json
```

## Licenza

Vedi [`LICENSE`](LICENSE) per la licenza applicabile.

---

*Parte dell'ecosistema NTG Python Automation. Vedi il repository [`adminscripts`](https://github.com/ntgcorp/adminscripts) per gli strumenti di amministrazione di sistema generali.*
