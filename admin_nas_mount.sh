#!/bin/bash

# Verifica dei parametri
if [ "$#" -ne 2 ]; then
    echo "Uso: $0 <IP_NAS> <PERCORSO_REMOTO_NFS>"
    echo "Esempio: $0 192.168.79.94 /volume1/ntrobot"
    exit 1
fi

IP_NAS="$1"
REMOTE_PATH="$2"

# Estrae il nome finale del volume dal percorso (es. /volume1/ntrobot -> ntrobot)
VOLUME_NAME=$(basename "$REMOTE_PATH")
LOCAL_DIR="/mnt/syn_${VOLUME_NAME}"

echo "--- Montaggio $VOLUME_NAME ($IP_NAS:$REMOTE_PATH) ---"

# Controllo esistenza cartella locale: se non esiste, la crea
if [ ! -d "$LOCAL_DIR" ]; then
    mkdir -p "$LOCAL_DIR"
    if [ $? -eq 0 ]; then
        echo "INFO: Cartella locale $LOCAL_DIR non esistente, creata correttamente."
    else
        echo "ERRORE: Impossibile creare la cartella $LOCAL_DIR (permessi insufficienti?). Abortisco."
        exit 1
    fi
fi

# Controllo se è già montato per evitare errori ridondanti
if mountpoint -q "$LOCAL_DIR"; then
    echo "INFO: $LOCAL_DIR è già montato."
    exit 0
fi

# Tentativo di montaggio NFS
mount -t nfs "${IP_NAS}:${REMOTE_PATH}" "$LOCAL_DIR"
if [ $? -eq 0 ]; then
    echo "OK: $LOCAL_DIR montato correttamente."
else
    echo "ERRORE: Impossibile montare $LOCAL_DIR. Verifica connettività e permessi NFS per $REMOTE_PATH"
    exit 1
fi
