#!/bin/bash

# Configurazione
REMOTE_NAME="gdrive"
# Solitamente i mount condivisi in Linux si mettono in /media o /mnt
MOUNT_POINT="/mnt/gdrive"
LOG_FILE="${TMPDIR:-/tmp}/rclone-${REMOTE_NAME}-mount.log"
MAX_WAIT=15

# Verifica se il punto di montaggio esiste
if [ ! -d "$MOUNT_POINT" ]; then
    echo "Creazione cartella $MOUNT_POINT..."
    sudo mkdir -p "$MOUNT_POINT" || exit 1
    # Diamo permessi globali sulla cartella di mount
    sudo chmod 755 "$MOUNT_POINT"
fi

# Se e' gia' montato, non fare nulla
if mountpoint -q "$MOUNT_POINT"; then
    echo "$MOUNT_POINT e' gia' montato."
    exit 0
fi

# Montaggio
# --allow-other: permette agli altri utenti di accedere al mount
# --vfs-cache-mode full: cache locale anche in lettura (vedi sotto)
echo "Montaggio di $REMOTE_NAME in $MOUNT_POINT..."

# --daemon fa tornare rclone subito: il successo va verificato con mountpoint,
# non con il codice di uscita. Catturiamo stderr per mostrare l'errore vero.
# Opzioni per le prestazioni:
# --vfs-cache-mode full: cache su disco anche in lettura (con "writes" ogni
#   lettura andava in rete). --vfs-cache-max-size limita l'occupazione del disco.
# --attr-timeout: il default di 1s provoca uno stat remoto ad ogni accesso.
# --dir-cache-time + --poll-interval: meno listing API, modifiche entro 10 min.
# --vfs-read-ahead: letture sequenziali piu' fluide (con cache full).
# --transfers: piu' parallelismo quando si caricano piu' file.
rclone mount "$REMOTE_NAME": "$MOUNT_POINT" \
    --daemon \
    --allow-other \
    --vfs-cache-mode full \
    --vfs-cache-max-size 10G \
    --vfs-cache-max-age 24h \
    --vfs-cache-poll-interval 5m \
    --vfs-read-ahead 64M \
    --attr-timeout 5m \
    --dir-cache-time 24h \
    --poll-interval 10m \
    --transfers 8 \
    >"$LOG_FILE" 2>&1
RC=$?

if [ $RC -ne 0 ]; then
    echo "Errore durante l'avvio di rclone (exit $RC)."
    [ -s "$LOG_FILE" ] && cat "$LOG_FILE"
    exit 1
fi

# Attendi che il mount sia pronto (rclone puo' impiegare qualche secondo)
READY=0
for _ in $(seq 1 "$MAX_WAIT"); do
    if mountpoint -q "$MOUNT_POINT"; then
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

# Nota: il vecchio "rclone backend user" e' stato rimosso: in questa versione
# il comando non esiste e impiegava ~16s prima di fallire, rallentando lo script.
echo "$MOUNT_POINT montato correttamente."
