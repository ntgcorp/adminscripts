#!/bin/bash

# Configurazione
REMOTE_NAME="gdrive"
MOUNT_POINT="/mnt/gdrive"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/rclone"
LOG_FILE="${TMPDIR:-/tmp}/rclone-${REMOTE_NAME}-mount.log"
MAX_WAIT=15

# Aiuto: opzioni dello script e alternativa interattiva a rclone config
usage() {
    cat <<EOF
Uso: $(basename "$0") [-h|--help]

Monta il remote rclone '$REMOTE_NAME' in $MOUNT_POINT usando una cache VFS
su disco locale, con attesa del mount pronto e diagnostica degli errori.

Opzioni:
  -h, --help   Mostra questo aiuto ed esce (non monta nulla).

Cosa fa lo script:
  1. avvisa se il remote usa ancora il client_id pubblico di rclone;
  2. abilita 'user_allow_other' in /etc/fuse.conf se manca (richiede sudo);
  3. smonta un eventuale mount FUSE bloccato su $MOUNT_POINT;
  4. avvia 'rclone mount' in background e attende che sia accessibile.

Alternativa interattiva per modificare il remote a mano:
  rclone config
      -> e    (Edit existing remote)
      -> seleziona il remote '$REMOTE_NAME'
      -> Invio sui valori da lasciare invariati
      -> incolla client_id e client_secret quando richiesto
      -> y    per salvare, poi q per uscire
  rclone config reconnect $REMOTE_NAME:   # rifa' il login OAuth nel browser
  rclone about $REMOTE_NAME:              # verifica quota e accesso

Riferimenti:
  https://rclone.org/drive/#making-your-own-client-id
  Log del mount: $LOG_FILE
EOF
}

# Gestione parametri: solo -h/--help e' previsto, nessun altro argomento
case "${1:-}" in
    -h|--help)
        usage
        exit 0
        ;;
    "")
        ;;
    *)
        echo "Opzione non riconosciuta: $1"
        echo ""
        usage
        exit 2
        ;;
esac

# Evita l'esecuzione diretta come root per non perdere la config utente (~/.config/rclone)
if [ "$EUID" -eq 0 ]; then
    echo "Errore: esegui questo script come utente normale (usera' sudo solo dove serve)."
    exit 1
fi

# --allow-other richiede 'user_allow_other' in /etc/fuse.conf per gli utenti non root.
# Senza questa opzione rclone esce con "Fatal error: mount not ready".
if ! grep -qE '^[[:space:]]*user_allow_other' /etc/fuse.conf 2>/dev/null; then
    echo "Abilitazione di 'user_allow_other' in /etc/fuse.conf (necessaria per --allow-other)..."
    if grep -qE '^[[:space:]]*#[[:space:]]*user_allow_other' /etc/fuse.conf 2>/dev/null; then
        sudo sed -i -E 's/^[[:space:]]*#[[:space:]]*user_allow_other[[:space:]]*$/user_allow_other/' /etc/fuse.conf || exit 1
    else
        echo 'user_allow_other' | sudo tee -a /etc/fuse.conf >/dev/null || exit 1
    fi
    if ! grep -qE '^[[:space:]]*user_allow_other' /etc/fuse.conf 2>/dev/null; then
        echo "Errore: impossibile abilitare 'user_allow_other' in /etc/fuse.conf."
        echo "Esegui manualmente: sudo sed -i 's/^#user_allow_other/user_allow_other/' /etc/fuse.conf"
        exit 1
    fi
    echo "OK: 'user_allow_other' abilitato."
    echo ""
fi

# Avviso se manca il Client ID OAuth personale (principale causa di lentezza API)
if ! rclone config show "$REMOTE_NAME" 2>/dev/null | grep -qE '^client_id[[:space:]]*=[[:space:]]*.+'; then
    echo "ATTENZIONE: '$REMOTE_NAME' usa il client_id pubblico di rclone (forte throttling Google)."
    echo "Per velocizzarlo come su Windows, imposta un client_id personale con: rclone config"
    echo "Dettagli e alternativa interattiva: $(basename "$0") -h"
    echo ""
fi

# Verifica o crea il punto di montaggio
if [ ! -d "$MOUNT_POINT" ]; then
    echo "Creazione cartella $MOUNT_POINT..."
    sudo mkdir -p "$MOUNT_POINT" || exit 1
    sudo chmod 755 "$MOUNT_POINT"
fi

# Ripristina eventuali mount FUSE corrotti ("Transport endpoint is not connected")
if mountpoint -q "$MOUNT_POINT"; then
    if ls "$MOUNT_POINT" >/dev/null 2>&1; then
        echo "$MOUNT_POINT e' gia' montato e funzionante."
        exit 0
    else
        echo "Rilevato mount bloccato su $MOUNT_POINT, smontaggio forzato..."
        if command -v fusermount3 >/dev/null 2>&1; then
            fusermount3 -uz "$MOUNT_POINT" 2>/dev/null || sudo umount -l "$MOUNT_POINT"
        else
            fusermount -uz "$MOUNT_POINT" 2>/dev/null || sudo umount -l "$MOUNT_POINT"
        fi
    fi
fi

mkdir -p "$CACHE_DIR"

echo "Montaggio ottimizzato di $REMOTE_NAME in $MOUNT_POINT..."

# Ottimizzazioni aggiunte:
# --cache-dir: posizione esplicita su SSD locale per la cache VFS
# --vfs-fast-fingerprint: evita ricalcolo MD5 su file gia' in cache (apertura istantanea)
# --vfs-read-chunk-size 32M / limit off: streaming rapido per letture parziali o file grandi
# --buffer-size 64M: pre-caricamento in RAM per letture sequenziali fluide
# --poll-interval 30s + --dir-cache-time 72h: cache alberi cartelle lunga ma sync quasi in tempo reale
# --drive-chunk-size 64M: upload file grandi fino a 4x piu' veloci (come Drive Desktop)
# --drive-pacer-min-sleep 10ms / burst 200: riduce la latenza tra chiamate API Google
rclone mount "$REMOTE_NAME": "$MOUNT_POINT" \
    --daemon \
    --allow-other \
    --cache-dir "$CACHE_DIR" \
    --vfs-cache-mode full \
    --vfs-cache-max-size 10G \
    --vfs-cache-max-age 72h \
    --vfs-cache-poll-interval 5m \
    --vfs-fast-fingerprint \
    --vfs-read-chunk-size 32M \
    --vfs-read-chunk-size-limit off \
    --vfs-read-ahead 64M \
    --buffer-size 64M \
    --attr-timeout 5m \
    --dir-cache-time 72h \
    --poll-interval 30s \
    --transfers 8 \
    --checkers 16 \
    --drive-chunk-size 64M \
    --drive-pacer-min-sleep 10ms \
    --drive-pacer-burst 200 \
    >"$LOG_FILE" 2>&1
RC=$?

if [ $RC -ne 0 ]; then
    echo "Errore durante l'avvio di rclone (exit $RC)."
    [ -s "$LOG_FILE" ] && cat "$LOG_FILE"
    if grep -qi 'mount not ready' "$LOG_FILE" 2>/dev/null; then
        echo ""
        echo "Nota: 'mount not ready' con --daemon nasconde l'errore reale."
        echo "Cause tipiche: 'user_allow_other' mancante in /etc/fuse.conf,"
        echo "oppure punto di montaggio gia' occupato. Per il dettaglio esegui in primo piano:"
        echo "  rclone mount $REMOTE_NAME: $MOUNT_POINT --allow-other --vfs-cache-mode writes --log-level DEBUG"
    fi
    exit 1
fi

# Attendi che il mount sia pronto e accessibile
READY=0
for _ in $(seq 1 "$MAX_WAIT"); do
    if mountpoint -q "$MOUNT_POINT" && ls "$MOUNT_POINT" >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 1
done

if [ "$READY" -ne 1 ]; then
    echo "Errore: $MOUNT_POINT non e' stato montato entro $MAX_WAIT secondi."
    if grep -qi 'user_allow_other' "$LOG_FILE"; then
        echo ""
        echo "Causa probabile: --allow-other richiede 'user_allow_other' in /etc/fuse.conf."
        echo "Soluzione: sudo sed -i 's/^#user_allow_other/user_allow_other/' /etc/fuse.conf"
        echo "Oppure rimuovi --allow-other dallo script se non ti serve."
    fi
    if [ -s "$LOG_FILE" ]; then
        echo ""
        echo "Output di rclone:"
        cat "$LOG_FILE"
    fi
    exit 1
fi

echo "$MOUNT_POINT montato correttamente (cache in $CACHE_DIR)."