#!/usr/bin/env python3
"""Esecutore di job Google Tools da file JSON (direttiva: gtools filecomandi.json)."""

from __future__ import annotations

import argparse
import datetime
import glob
import json
import os
import sys
from pathlib import Path
from typing import Any

from google.auth.exceptions import RefreshError
from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build

SCOPES = ["https://www.googleapis.com/auth/gmail.modify", "https://www.googleapis.com/auth/drive.file"]
BATCH_MODIFY_LIMIT = 1000


def log(msg: str) -> None:
    print(f"[gtools] {msg}", flush=True)


def clamp_days(
    days_start_cfg: int | None,
    days_end_cfg: int | None,
    defaults: dict[str, Any] | None,
    job_id: str,
) -> tuple[int, int]:
    """Restringe e normalizza i giorni di finestra del job rispetto alle defaults globali.
    days.start default=30, days.end default=360."""
    d_cfg = defaults or {}
    # Valori di default se non specificati nel job
    start = int(days_start_cfg) if days_start_cfg is not None else int(d_cfg.get("days_start", 30))
    end = int(days_end_cfg) if days_end_cfg is not None else int(d_cfg.get("days_end", 360))

    # Limiti
    MAX_START = 365  # Massimo ragionevole per days.start
    MAX_END = 3650   # Massimo ragionevole per days.end (circa 10 anni)

    if start < 0:
        log(f"WARN job '{job_id}': days.start ({start}) < 0, imposto a 0.")
        start = 0

    if start > MAX_START:
        log(f"WARN job '{job_id}': days.start ({start}) > {MAX_START}, imposto a {MAX_START}.")
        start = MAX_START

    if end < start:
        log(f"WARN job '{job_id}': days.end ({end}) < days.start ({start}), allineo a {start}.")
        end = start

    if end > MAX_END:
        log(f"WARN job '{job_id}': days.end ({end}) > {MAX_END}, imposto a {MAX_END}.")
        end = MAX_END

    return start, end


def quote_term(val: str) -> str:
    """Escapa un termine per l'uso in una query Gmail, preservando i doppi apici."""
    escaped = val.replace('"', '\\"')
    return f'"{escaped}"'


def build_gmail_query(job: dict[str, Any], days_start: int, days_end: int) -> str:
    """Costruisce la query Gmail combinando filtri filters e finestre temporali."""
    flt = job.get("filters") or {}

    # Raccogli tutti i termini da patterns "contains" ed "exact"
    # Supported patterns (matchcases gestito separatamente, non nei filtri):
    #   from.contains.N, from.exact.N
    #   subject.contains.N, subject.exact.N
    #   body.contains.N, body.exact.N
    # Tutti combinati con OR tra i vari .1, .2, ecc.

    senders: list[str] = []
    subjects: list[str] = []
    bodies: list[str] = []

    # Helper per estrarre valori da pattern filtro (formato diretto o numerato)
    def extract_terms(pattern_key: str, array: dict[str, Any]) -> list[str]:
        """Estrae termini da pattern like from.contains.1, from.contains.2, etc.
        Supporta sia il formato array diretto (from.contains: ["val1", "val2"])
        che il formato numerato (from.contains.1, from.contains.2, ...)."""
        terms: list[str] = []

        # Prima controlla il formato array diretto: from.contains: ["valore1", "valore2"]
        direct_val = array.get(pattern_key)
        if direct_val is not None:
            if isinstance(direct_val, list):
                terms.extend([s.strip() for s in direct_val if isinstance(s, str) and s.strip()])
            elif isinstance(direct_val, str) and direct_val.strip():
                terms.append(direct_val.strip())

        # Se non troviamo valori diretti, usa il formato numerato: from.contains.1, from.contains.2, etc.
        if not terms:  # Solo se non c'è il formato diretto
            i = 1
            while True:
                key = f"{pattern_key}.{i}"
                val = array.get(key)
                if val is None:
                    break
                if isinstance(val, list):
                    terms.extend([s.strip() for s in val if isinstance(s, str) and s.strip()])
                elif isinstance(val, str) and val.strip():
                    terms.append(val.strip())
                i += 1
        return terms

    # Sender filters
    senders = extract_terms("from.contains", flt) + extract_terms("from.exact", flt)
    # Subject filters
    subjects = extract_terms("subject.contains", flt) + extract_terms("subject.exact", flt)
    # Body filters
    bodies = extract_terms("body.contains", flt) + extract_terms("body.exact", flt)

    # Costruisci le clausole OR per ogni tipo di filtro
    clauses: list[str] = []

    if senders:
        s_expr = " OR ".join(f"from:{quote_term(s)}" for s in senders)
        clauses.append(f"({s_expr})")

    if subjects:
        t_expr = " OR ".join(f"subject:{quote_term(t)}" for t in subjects)
        clauses.append(f"({t_expr})")

    if bodies:
        b_expr = " OR ".join(f"body:{quote_term(b)}" for b in bodies)
        clauses.append(f"({b_expr})")

    # Se non ci sono filtri, errore
    if not clauses:
        raise ValueError("Filtro vuoto: specificare almeno filters.from.contains, filters.from.exact, filters.subject.contains, filters.subject.exact, filters.body.contains o filters.body.exact.")

    # Unisci tutte le clausole con OR (poiché sono tipi diversi di filtro)
    filter_expr = clauses[0]
    for clause in clauses[1:]:
        filter_expr = f"({filter_expr} OR {clause})"

    # Finestra temporale
    today = datetime.datetime.now(datetime.timezone.utc).date()
    after_date = (today - datetime.timedelta(days=days_end)).strftime("%Y/%m/%d")
    before_date = (today - datetime.timedelta(days=days_start + 1)).strftime("%Y/%m/%d")

    date_parts = [f"after:{after_date}"]
    if days_start > 0:
        date_parts.append(f"before:{before_date}")

    filter_with_dates = f"{filter_expr} {' '.join(date_parts)}".strip()
    return filter_with_dates


def get_creds_only(token_path: Path, credentials_path: Path | None) -> Credentials:
    """Restituisce le credenziali OAuth2 valide (senza costruire un servizio)."""
    creds: Credentials | None = None
    if token_path.exists():
        creds = Credentials.from_authorized_user_file(str(token_path), SCOPES)

    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            if not credentials_path or not credentials_path.exists():
                raise FileNotFoundError(
                    f"Token assente/non valido ({token_path}) e credentials OAuth mancanti ({credentials_path})."
                )
            flow = InstalledAppFlow.from_client_secrets_file(str(credentials_path), SCOPES)
            creds = flow.run_local_server(port=0)
        token_path.parent.mkdir(parents=True, exist_ok=True)
        token_path.write_text(creds.to_json(), encoding="utf-8")

    return creds


def get_gmail_service(credentials_path: Path, token_path: Path) -> Any:
    """Costruisce e restituisce il servizio Gmail API con autenticazione OAuth.
    
    Fase di lettura e validazione del token:
    - Controlla esistenza token
    - Se token valido, lo usa
    - Se token scaduto con refresh_token, tenta refresh
    - Altrimenti avvia flow OAuth2 con browser
    - Salva token per future esecuzioni
    
    Raises:
        FileNotFoundError: se credentials_path non esiste
        RuntimeError: se fallisce l'autenticazione
    """
    creds: Credentials | None = None
    token_error_details: list[str] = []

    # --- Fase 1: Controllo token esistente ---
    if token_path.exists():
        log(f"Fase 1: Lettura file token esistente: {token_path}")
        try:
            creds = Credentials.from_authorized_user_file(str(token_path), SCOPES)
            if creds is not None:
                log(f"  Token caricato: valid={creds.valid}")
        except Exception as exc:
            log(f"  WARN: Errore lettura token: {exc}")
            creds = None

    # --- Fase 2: Verifica validità token ---
    if creds is not None:
        if creds.valid:
            log("Fase 2: Token valido, nessuna azione necessaria.")
            return build("gmail", "v1", credentials=creds)
        elif creds.expired and creds.refresh_token:
            log("Fase 2: Token scaduto, tentativo di refresh...")
            try:
                creds.refresh(Request())
                log("  Refresh completato con successo.")
                # Salva il token rinnovato
                token_path.parent.mkdir(parents=True, exist_ok=True)
                token_path.write_text(creds.to_json(), encoding="utf-8")
                log(f"  Token rinnovato salvato in: {token_path}")
                return build("gmail", "v1", credentials=creds)
            except RefreshError as exc:
                log(f"  WARN: Refresh fallito: {exc}")
                creds = None
            except Exception as exc:
                log(f"  WARN: Errore durante refresh: {exc}")
                creds = None
        else:
            log("Fase 2: Token presente ma non valido e senza refresh_token.")
            creds = None

    # --- Fase 3: Nuovo flusso OAuth2 ---
    if not credentials_path.exists():
        raise FileNotFoundError(
            f"File credentials OAuth non trovato: {credentials_path}. "
            "Impossibile procedere senza credenziali di accesso."
        )

    log("Fase 3: Avvio nuovo flusso OAuth2...")
    log(f"  Utilizzo credentials da: {credentials_path}")

    if not credentials_path.exists():
        raise FileNotFoundError(f"File credentials OAuth non trovato: {credentials_path}")

    flow = InstalledAppFlow.from_client_secrets_file(str(credentials_path), SCOPES)
    log("  Avvio server locale per autorizzazione browser...")
    creds = flow.run_local_server(port=0)
    log("  Flusso OAuth2 completato.")

    # Salva il nuovo token per future esecuzioni
    log(f"Fase 4: Salvataggio nuovo token in: {token_path}")
    token_path.parent.mkdir(parents=True, exist_ok=True)
    token_path.write_text(creds.to_json(), encoding="utf-8")
    log(f"  Token salvato con successo.")

    return build("gmail", "v1", credentials=creds)


def resolve_label_id(service: Any, label_name: str, create_if_missing: bool, apply: bool) -> str | None:
    """Trova l'ID di una label Gmail, opzionalmente creandola se non esiste."""
    resp = service.users().labels().list(userId="me").execute()
    for lbl in resp.get("labels", []):
        if lbl.get("name", "").lower() == label_name.lower():
            return lbl["id"]

    if not create_if_missing:
        raise ValueError(f"Label Gmail non trovata: '{label_name}'.")

    if not apply:
        log(f"DRY-RUN: label '{label_name}' non trovata, verrebbe creata con --apply.")
        return None

    created = service.users().labels().create(
        userId="me",
        body={"name": label_name, "labelListVisibility": "labelShow", "messageListVisibility": "show"},
    ).execute()
    log(f"Creata label '{label_name}' (id={created['id']}).")
    return created["id"]


def list_matching_message_ids(service: Any, query: str) -> list[str]:
    """Raccoglie tutti gli ID messaggio che corrispondono a una query Gmail (paginazione)."""
    ids: list[str] = []
    page_token: str | None = None
    while True:
        resp = service.users().messages().list(
            userId="me",
            q=query,
            pageToken=page_token,
            maxResults=500,
        ).execute()
        ids.extend(m["id"] for m in resp.get("messages", []))
        page_token = resp.get("nextPageToken")
        if not page_token:
            break
    return ids


def run_mail_label(service: Any, job: dict[str, Any], config: dict[str, Any], job_label: str, apply: bool) -> int:
    """Esegue un job mail.label: filtra le email e le etichetta."""
    target_label = str(job.get("label") or "").strip()
    if not target_label:
        raise ValueError(f"Job '{job_label}': parametro 'label' mancante.")

    # Lettura giorni da config (separati, non nested)
    # Config ha: days_start default 30, days_end default 360
    # Il job può sovrascriverli direttamente
    days_start = int(job.get("days_start", config.get("days_start", 30)))
    days_end = int(job.get("days_end", config.get("days_end", 360)))

    # matchcases: global config default False, job può sovrascrivere
    # Togliamo matchcases dai filters, è un parametro a sé stante
    machtcases = bool(job.get("matchcases", config.get("matchcases", False)))

    # Build query
    query = build_gmail_query(job, days_start, days_end)

    log(f"Job '{job_label}' (mail.label) -> label='{target_label}', days=[{days_start}..{days_end}], query={query}, matchcases={machtcases}")

    msg_ids = list_matching_message_ids(service, query)
    count = len(msg_ids)

    if count == 0:
        log(f"Job '{job_label}': 0 email corrispondenti.")
        return 0

    if not apply:
        log(f"DRY-RUN job '{job_label}': {count} email verrebbero etichettate con '{target_label}'.")
        return count

    label_id = resolve_label_id(service, target_label, create_if_missing=False, apply=apply)
    if not label_id:
        raise RuntimeError(f"Impossibile risolvere labelId per '{target_label}'.")

    for i in range(0, count, BATCH_MODIFY_LIMIT):
        chunk = msg_ids[i : i + BATCH_MODIFY_LIMIT]
        service.users().messages().batchModify(
            userId="me",
            body={"ids": chunk, "addLabelIds": [label_id]},
        ).execute()

    log(f"Job '{job_label}': etichettate {count} email con '{target_label}'.")
    return count


def load_commands_file(path: Path) -> dict[str, Any]:
    """Carica e valida il file JSON dei comandi."""
    log(f"Lettura file comandi JSON: {path}")
    if not path.exists():
        raise FileNotFoundError(f"File comandi non trovato: {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("jobs"), list):
        raise ValueError("Formato JSON non valido: atteso oggetto radice con array 'jobs'.")
    log(f"File caricato correttamente: {len(data['jobs'])} job trovati.")
    return data


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Esegue job Google Tools da file JSON.")
    parser.add_argument("filecomandi", type=Path, help="Percorso del file JSON con i job")
    parser.add_argument("--token", type=Path, default=Path("token_gmail.json"), help="File token OAuth2")
    parser.add_argument("--credentials", type=Path, default=Path("credentials.json"), help="File client secret OAuth2")
    parser.add_argument("--apply", action="store_true", help="Applica le modifiche (senza flag: dry-run)")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    mode_str = "APPLY" if args.apply else "DRY-RUN"
    log(f"Avvio esecuzione in modalità {mode_str}.")

    try:
        payload = load_commands_file(args.filecomandi)
    except Exception as exc:
        log(f"ERRORE in fase di lettura JSON: {exc}")
        return 1

    jobs: list[dict[str, Any]] = payload["jobs"]
    config: dict[str, Any] = payload.get("config") or {}

    # Verifica se c'è almeno un job gconnect/gconnet: in tal caso salta la connessione
    # globale obbligatoria e lascia che quel job la gestisca.
    has_gconnect_job = any(str(j.get("cmd") or "").strip() in ("gconnect", "gconnet") for j in jobs)

    service = None
    if not has_gconnect_job:
        # --- FASE DI CONNESSIONE GOOGLE (obbligatoria se non c'è job gconnect) ---
        credentials_path = Path(config.get("credentials", args.credentials))
        token_path = Path(args.token)

        log("=" * 50)
        log("INIZIO FASE DI CONNESSIONE GOOGLE")
        log("=" * 50)

        try:
            service = get_gmail_service(credentials_path, token_path)
            log("FASE DI CONNESSIONE: SUCCESSO - Servizio Gmail pronto.")
            log("=" * 50)
        except FileNotFoundError as fnf:
            log("=" * 50)
            log("FASE DI CONNESSIONE: FALLIMENTO CRITICO")
            log(f"  {fnf}")
            log("=" * 50)
            log("Impossibile procedere con i job: mancano le credenziali OAuth.")
            log("Eseguire 'python pyt_gtools.py gconnet credentials.json' per configurare le credenziali,")
            log("oppure includi un job con cmd='gconnect' nel file JSON.")
            return 1
        except Exception as exc:
            log("=" * 50)
            log("FASE DI CONNESSIONE: ERRORE IMPREVISTO")
            log(f"  {type(exc).__name__}: {exc}")
            log("=" * 50)
            log("Impossibile stabilire la connessione Gmail.")
            return 1

    # --- ESECUZIONE JOBS ---
    jobs: list[dict[str, Any]] = payload["jobs"]
    total_managed = 0
    total_uploaded = 0
    total_connected = 0

    for idx, job in enumerate(jobs, start=1):
        job_id = str(job.get("id") or f"job_{idx}")
        cmd = str(job.get("cmd") or "").strip()

        if job.get("enabled") is False:
            log(f"Job '{job_id}' disabilitato, salto.")
            continue

        log(f"--- Esecuzione job [{idx}/{len(jobs)}] id='{job_id}' cmd='{cmd}' ---")
        try:
            if cmd == "mail.label":
                if service is None:
                    # Se non c'è servizio globale (perché c'era un job gconnect prima),
                    # non possiamo eseguire mail.label senza connessione
                    raise RuntimeError("Servizio Gmail non disponibile. Esegui prima un job gconnect.")
                managed = run_mail_label(service, job, config, job_id, args.apply)
                total_managed += managed
            elif cmd == "drive.upload":
                managed = drive_upload_exec(job, config)
                total_uploaded += managed
            elif cmd in ("gconnect", "gconnet"):
                managed = connect_exec(job, config)
                if managed > 0:
                    # Ricostruisci il servizio globale per i job successivi (mail.label, drive.upload)
                    cred_path_job = Path(str(job.get("credentials", config.get("credentials", "credentials.json"))))
                    tok_path_job = Path(str(job.get("token", config.get("token", "token_gmail.json"))))
                    service = get_gmail_service(cred_path_job, tok_path_job)
                total_connected += managed
            else:
                log(f"WARN job '{job_id}': sottocomando '{cmd}' non supportato.")
        except Exception as exc:
            log(f"ERRORE job '{job_id}': {exc}")

    log(f"Completato. Email gestite: {total_managed}, File caricati su Drive: {total_uploaded}, Connessioni: {total_connected} ({mode_str}).")
    return 0


def connect_exec(params: dict[str, Any], config: dict[str, Any] | None) -> int:
    """Esegue la connessione OAuth2 come job all'interno del file JSON.

    Parametri supportati nel job:
      credentials  - percorso file client secret OAuth2 (default dal config o "credentials.json")
      token        - percorso file token OAuth2 (default "token_gmail.json")
    """
    cfg = config or {}
    credentials_path = Path(str(params.get("credentials", cfg.get("credentials", "credentials.json"))))
    token_path = Path(str(params.get("token", cfg.get("token", "token_gmail.json"))))

    log("=" * 50)
    log("INIZIO FASE DI CONNESSIONE GOOGLE (job gconnect)")
    log("=" * 50)

    try:
        creds = get_creds_only(token_path, credentials_path)
        gmail_service = build("gmail", "v1", credentials=creds)
        profile = gmail_service.users().getProfile(userId="me").execute()
        log(
            f"Connesso a {profile.get('emailAddress')} "
            f"(messagesTotal={profile.get('messagesTotal')}, threadsTotal={profile.get('threadsTotal')})"
        )
        log("=" * 50)
        log("FASE DI CONNESSIONE: SUCCESSO - Token salvato e pronto per l'uso.")
        log("=" * 50)
        return 1
    except FileNotFoundError as fnf:
        log(f"ERRORE: {fnf}")
        return 0
    except Exception as exc:
        log(f"ERRORE connessione: {exc}")
        return 0


def connect_only_main(argv: list[str] | None = None) -> int:
    """Esegue solo la fase di autenticazione Google (senza eseguire job).

    Uso: python pyt_gtools.py gconnet [--token TOKEN_PATH] [--credentials CRED_PATH]
    Salva il token OAuth per riutilizzo successivo da gtools.
    """
    parser = argparse.ArgumentParser(description="Esegue solo la connessione OAuth2 a Google.")
    parser.add_argument("--token", type=Path, default=Path("token_gmail.json"), help="File token OAuth2")
    parser.add_argument("--credentials", type=Path, default=Path("credentials.json"), help="Client secret OAuth2")
    args = parser.parse_args(argv)

    mode_str = "CONNECT"
    log(f"Avvio connessione Google in modalità {mode_str}.")

    log("=" * 50)
    log("INIZIO FASE DI CONNESSIONE GOOGLE")
    log("=" * 50)

    try:
        creds = get_creds_only(args.token, args.credentials)
        # Verifica profilo Gmail per confermare che il token funzioni
        gmail_service = build("gmail", "v1", credentials=creds)
        profile = gmail_service.users().getProfile(userId="me").execute()
        log(
            f"Connesso a {profile.get('emailAddress')} "
            f"(messagesTotal={profile.get('messagesTotal')}, threadsTotal={profile.get('threadsTotal')})"
        )
        log("=" * 50)
        log("FASE DI CONNESSIONE: SUCCESSO - Token salvato e pronto per l'uso da gtools.")
        log("=" * 50)
        return 0
    except FileNotFoundError as fnf:
        log("=" * 50)
        log("FASE DI CONNESSIONE: FALLIMENTO CRITICO")
        log(f"  {fnf}")
        log("=" * 50)
        log("Impossibile procedere: mancano le credenziali OAuth.")
        return 1
    except Exception as exc:
        log("=" * 50)
        log("FASE DI CONNESSIONE: ERRORE IMPREVISTO")
        log(f"  {type(exc).__name__}: {exc}")
        log("=" * 50)
        return 1


def get_drive_service(token_path: Path, credentials_path: Path | None) -> Any:
    """Costruisce e restituisce il servizio Google Drive API v3."""
    creds: Credentials | None = None
    if token_path.exists():
        creds = Credentials.from_authorized_user_file(str(token_path), SCOPES)

    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            if not credentials_path or not credentials_path.exists():
                raise FileNotFoundError(
                    f"Token assente/non valido ({token_path}) e credentials OAuth mancanti ({credentials_path})."
                )
            flow = InstalledAppFlow.from_client_secrets_file(str(credentials_path), SCOPES)
            creds = flow.run_local_server(port=0)
        token_path.parent.mkdir(parents=True, exist_ok=True)
        token_path.write_text(creds.to_json(), encoding="utf-8")

    return build("drive", "v3", credentials=creds)


def upload_file_to_drive(service: Any, local_path: str, drive_name: str | None, folder_id: str | None, resumable: bool) -> str:
    """Carica un singolo file su Google Drive. Restituisce l'ID del file caricato."""
    from googleapiclient.http import MediaFileUpload

    file_metadata: dict[str, Any] = {}
    if drive_name:
        file_metadata["name"] = drive_name
    if folder_id:
        file_metadata["parents"] = [folder_id]

    media = MediaFileUpload(local_path, resumable=resumable)
    file = (
        service.files()
        .create(body=file_metadata, media_body=media, fields="id")
        .execute()
    )
    return str(file.get("id", ""))


def expand_file_path(path_pattern: str, subdirs: bool) -> list[str]:
    """Espande un path contenente wildcard oppure una directory in lista di file."""
    if "*" in path_pattern or "?" in path_pattern:
        return glob.glob(path_pattern, recursive=subdirs)

    if os.path.isdir(path_pattern):
        if subdirs:
            result: list[str] = []
            for root, _dirs, files in os.walk(path_pattern):
                for f in files:
                    result.append(os.path.join(root, f))
            return result
        else:
            return [
                os.path.join(path_pattern, f)
                for f in os.listdir(path_pattern)
                if os.path.isfile(os.path.join(path_pattern, f))
            ]

    if os.path.isfile(path_pattern):
        return [path_pattern]

    return []


def is_drive_folder_id(value: str) -> bool:
    """Euristica: se la stringa sembra un ID di cartella Drive (33+ caratteri alfanumerici) la tratta come ID."""
    return bool(value) and len(value) >= 25 and value.isalnum()


def drive_upload_exec(params: dict[str, Any], config: dict[str, Any] | None) -> int:
    """Esegue l'upload di file su Google Drive da un dizionario di parametri.

    Parametri supportati in params:
      file.path   - percorso file (ammette wildcard)
      file.dest   - nome su Drive o ID cartella
      subdirs     - true/false (include sottodirectory)
      resumable   - true/false (upload riprendibile)
      token       - percorso file token OAuth2
      credentials - percorso file client secret OAuth2

    config (opzionale) fornisce i valori di default per token e credentials.
    """
    cfg = config or {}

    file_path = str(params.get("file.path", ""))
    file_dest = params.get("file.dest", None)
    subdirs = bool(params.get("subdirs", False))
    resumable = bool(params.get("resumable", True))
    token_path = Path(str(params.get("token", cfg.get("token", "token_gmail.json"))))
    credentials_path = Path(str(params.get("credentials", cfg.get("credentials", "credentials.json"))))

    if not file_path:
        log("[gtools] ERRORE: file.path non specificato.")
        return 1

    log("=" * 50)
    log("INIZIO FASE DI CONNESSIONE GOOGLE (Drive)")
    log("=" * 50)

    try:
        service = get_drive_service(token_path, credentials_path)
        log("FASE DI CONNESSIONE: SUCCESSO - Servizio Google Drive pronto.")
    except FileNotFoundError as fnf:
        log(f"ERRORE: {fnf}")
        return 1
    except Exception as exc:
        log(f"ERRORE connessione: {exc}")
        return 1

    log("=" * 50)
    log("INIZIO UPLOAD FILE SU GOOGLE DRIVE")
    log("=" * 50)

    try:
        files_to_upload = expand_file_path(file_path, subdirs)
    except Exception as exc:
        log(f"ERRORE espansione path: {exc}")
        return 1

    if not files_to_upload:
        log(f"Nessun file trovato per il pattern: {file_path}")
        return 0

    total_uploaded = 0
    for local_file in files_to_upload:
        if not os.path.isfile(local_file):
            continue

        drive_name = file_dest or os.path.basename(local_file)
        folder_id = None
        if file_dest and is_drive_folder_id(file_dest):
            folder_id = file_dest
            drive_name = os.path.basename(local_file)

        try:
            file_id = upload_file_to_drive(service, local_file, drive_name, folder_id, resumable)
            log(f"Caricato: {local_file} -> Drive ID: {file_id}")
            total_uploaded += 1
        except Exception as exc:
            log(f"ERRORE upload {local_file}: {exc}")

    log("=" * 50)
    log(f"UPLOAD COMPLETATO: {total_uploaded} file caricati su Google Drive.")
    log("=" * 50)
    return 0


def drive_upload_main(argv: list[str] | None = None) -> int:
    """Esegue l'upload di file su Google Drive.

    Uso: python pyt_gtools.py drive.upload file.path=PERCORSO [file.dest=NOME] [subdirs=true/false] [resumable=true/false]
    Oppure: python pyt_gtools.py drive.upload <file.json> (JSON con chiavi file.path, file.dest, subdirs, resumable)
    """
    import sys as _sys

    _sys.argv = ["pyt_gtools.py", "drive.upload"] + (argv or [])

    # Parsing manuale chiave=valore o primo parametro = file JSON
    args_raw = _sys.argv[1:]
    if not args_raw:
        print("[gtools] ERRORE: specificare file.path=... o un file JSON.")
        return 1

    first = args_raw[0]
    if os.path.isfile(first) and first.lower().endswith(".json"):
        # Modalità file JSON
        try:
            data = json.loads(Path(first).read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"[gtools] ERRORE lettura JSON: {exc}")
            return 1
        params = {
            "file.path": data.get("file.path", ""),
            "file.dest": data.get("file.dest", None),
            "subdirs": bool(data.get("subdirs", False)),
            "resumable": bool(data.get("resumable", True)),
            "token": str(data.get("token", "token_gmail.json")),
            "credentials": str(data.get("credentials", "credentials.json")),
        }
    else:
        # Modalità chiave=valore
        params = {
            "file.path": "",
            "file.dest": None,
            "subdirs": False,
            "resumable": True,
            "token": "token_gmail.json",
            "credentials": "credentials.json",
        }

        for arg in args_raw:
            if "=" not in arg:
                continue
            k, v = arg.split("=", 1)
            k = k.strip()
            v = v.strip()
            if k == "file.path":
                params["file.path"] = v
            elif k == "file.dest":
                params["file.dest"] = v
            elif k == "subdirs":
                params["subdirs"] = v.lower() in ("true", "1", "yes", "sì")
            elif k == "resumable":
                params["resumable"] = v.lower() in ("true", "1", "yes", "sì")
            elif k == "token":
                params["token"] = v
            elif k == "credentials":
                params["credentials"] = v

    return drive_upload_exec(params, {})


if __name__ == "__main__":
    sys.exit(main())