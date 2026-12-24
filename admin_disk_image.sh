#!/bin/bash
#
# admin_disk_image.sh
# Script per il backup di un'immagine disco intero (multi-partizione) compressa
# tramite pipeline dd | pv | zstd (con fallback su gzip) e splitting opzionale.
#
# Uso: admin_disk_image.sh [-split <mb_split>] <disco_sorgente> <cartella_destinazione> <nome_file_base>
#
# Versione: 1.5
# Log: stessa cartella di output del backup (<base>_<timestamp>.log)
#

VERSION="1.5"
SCRIPT_NAME="$(basename "$0")"

# ------------------------------
# Colori ANSI per output console
# ------------------------------
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# ------------------------------
# Variabili globali
# ------------------------------
LOG_FILE=""
LOG_ACTIVE=0
SPLIT_MB=""

# ------------------------------
# Funzione di logging
# ------------------------------
log_message() {
    local msg="$1"
    if [ "$LOG_ACTIVE" -eq 1 ] && [ -n "$LOG_FILE" ]; then
        echo "$(date '+%Y-%m-%d %H:%M:%S') $(echo -e "$msg" | sed -r 's/\x1B\[[0-9;]*[mK]//g')" >> "$LOG_FILE" 2>/dev/null
    fi
    echo -e "$msg"
}

# ------------------------------
# Funzione di uso / help
# ------------------------------
usage() {
    echo -e "${RED}ERRORE:${NC} Parametri mancanti o errati."
    echo -e "Uso corretto: $SCRIPT_NAME [-split <mb_split>] <disco_sorgente> <cartella_destinazione> <nome_file_base>"
    echo -e ""
    echo -e "Opzioni:"
    echo -e "  -split <MB>    Divide l'immagine compressa in file da <MB> MiB (_001, _002, ...)"
    echo -e "                 e genera il file manifest _000.txt con i checksum SHA-256."
    echo -e ""
    echo -e "Esempi:"
    echo -e "  $SCRIPT_NAME /dev/sda /mnt/backup server_disk"
    echo -e "  $SCRIPT_NAME -split 1000 /dev/sda /mnt/backup server_disk"
    exit 1
}

# ------------------------------
# Visualizza versione all'avvio
# ------------------------------
log_message "${CYAN}${SCRIPT_NAME} v${VERSION}${NC}"
if [ $# -eq 0 ]; then
    usage
fi

# ------------------------------
# FASE 1: Parsing opzioni e verifica parametri obbligatori
# ------------------------------
log_message "${CYAN}=== FASE 1: Verifica parametri e opzioni ===${NC}"

POSITIONAL_ARGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -split|--split)
            if [ -z "$2" ]; then
                echo -e "${RED}✗ Errore: l'opzione '$1' richiede un valore numerico in MB.${NC}"
                usage
            fi
            if ! [[ "$2" =~ ^[0-9]+$ ]] || [ "$2" -le 0 ]; then
                echo -e "${RED}✗ Errore: il valore di -split ('$2') deve essere un intero positivo maggiore di 0.${NC}"
                exit 1
            fi
            SPLIT_MB="$2"
            shift 2
            ;;
        -h|--help)
            usage
            ;;
        -*)
            echo -e "${RED}✗ Errore: opzione sconosciuta '$1'.${NC}"
            usage
            ;;
        *)
            POSITIONAL_ARGS+=("$1")
            shift
            ;;
    esac
done

set -- "${POSITIONAL_ARGS[@]}"

if [ $# -ne 3 ]; then
    usage
fi

SOURCE_DISK="$1"
DEST_DIR="$2"
BASE_NAME="$3"

echo -e "${GREEN}✓ Parametri accettati:${NC}"
echo "  Sorgente    : $SOURCE_DISK"
echo "  Destinazione: $DEST_DIR"
echo "  Nome base   : $BASE_NAME"
if [ -n "$SPLIT_MB" ]; then
    echo "  Splitting   : ATTIVO (${SPLIT_MB} MiB per file + manifest _000.txt)"
else
    echo "  Splitting   : disabilitato (file unico compresso)"
fi

# ------------------------------
# FASE 2: Sanificazione percorso destinazione
# ------------------------------
log_message "${CYAN}=== FASE 2: Sanificazione percorso destinazione ===${NC}"

DEST_DIR_CLEAN="$(echo "$DEST_DIR" | sed 's/[\/\\]$//')"

if [ "$DEST_DIR" != "$DEST_DIR_CLEAN" ]; then
    echo -e "${YELLOW}⚠ Percorso originale conteneva caratteri finali indesiderati.${NC}"
    echo -e "  Pulito: ${GREEN}$DEST_DIR_CLEAN${NC}"
else
    echo -e "${GREEN}✓ Percorso destinazione già pulito: $DEST_DIR_CLEAN${NC}"
fi

DEST_DIR="$DEST_DIR_CLEAN"

# ------------------------------
# FASE 3: Controllo prerequisiti
# ------------------------------
log_message "${CYAN}=== FASE 3: Controllo prerequisiti ===${NC}"

# 3.1 Verifica esistenza e integrità del device a blocchi sorgente
if [ ! -b "$SOURCE_DISK" ]; then
    echo -e "${RED}✗ Errore: '$SOURCE_DISK' non è un device a blocchi valido.${NC}"
    exit 1
else
    echo -e "${GREEN}✓ Device sorgente valido: $SOURCE_DISK${NC}"
fi

# 3.2 Verifica che la destinazione risieda su un disco/share montato (NON su root '/')
CHECK_PATH="$DEST_DIR"
while [ ! -d "$CHECK_PATH" ] && [ "$CHECK_PATH" != "/" ] && [ -n "$CHECK_PATH" ]; do
    CHECK_PATH="$(dirname "$CHECK_PATH")"
done

MOUNT_TARGET=$(df --output=target "$CHECK_PATH" 2>/dev/null | tail -n 1)

if [ -z "$MOUNT_TARGET" ] \vert{}\vert{} [ "$MOUNT_TARGET" = "/" ]; then
    echo -e "${RED}✗ Errore critico: '$DEST_DIR' punta al filesystem di sistema ('/') e NON a un disco esterno o share montato.${NC}"
    echo -e "${YELLOW}  Montare il volume di destinazione prima di rieseguire lo script.${NC}"
    exit 1
else
    echo -e "${GREEN}✓ Volume di destinazione montato su: $MOUNT_TARGET${NC}"
fi

# Verifica / creazione della cartella di destinazione
if [ ! -d "$DEST_DIR" ]; then
    echo -e "${YELLOW}⚠ La cartella di destinazione non esiste sul volume montato, verrà creata...${NC}"
    mkdir -p "$DEST_DIR" || {
        echo -e "${RED}✗ Impossibile creare la cartella '$DEST_DIR'.${NC}"
        exit 1
    }
    echo -e "${GREEN}✓ Cartella creata: $DEST_DIR${NC}"
else
    echo -e "${GREEN}✓ Cartella di destinazione esistente: $DEST_DIR${NC}"
fi

# Verifica che la cartella sia scrivibile
if [ ! -w "$DEST_DIR" ]; then
    echo -e "${RED}✗ Errore: la cartella '$DEST_DIR' non è scrivibile.${NC}"
    exit 1
fi

# 3.3 Configurazione logging nella stessa cartella di output del backup
TIMESTAMP=$(date +%Y%m%d%H%M%S)
LOG_FILE="${DEST_DIR}/${BASE_NAME}_${TIMESTAMP}.log"
if touch "$LOG_FILE" 2>/dev/null; then
    LOG_ACTIVE=1
    log_message "${GREEN}✓ Logging su file: $LOG_FILE${NC}"
    log_message "Sorgente    : $SOURCE_DISK"
    log_message "Destinazione: $DEST_DIR (mount:$MOUNT_TARGET)"
    log_message "Nome base   : $BASE_NAME"
    if [ -n "$SPLIT_MB" ]; then
        log_message "Modalità    : Split ogni ${SPLIT_MB} MiB"
    else
        log_message "Modalità    : File unico compresso"
    fi
else
    LOG_ACTIVE=0
    LOG_FILE=""
    echo -e "${YELLOW}⚠ Cartella di destinazione non scrivibile per il log, log solo su console${NC}"
fi

# 3.4 Verifica e installazione automatica di 'pv'
if ! command -v pv &>/dev/null; then
    log_message "${YELLOW}⚠ 'pv' non trovato, tentativo di installazione via apt...${NC}"
    sudo apt update &>/dev/null && sudo apt install -y pv &>/dev/null
    if ! command -v pv &>/dev/null; then
        log_message "${RED}✗ Installazione di 'pv' fallita. Impossibile procedere.${NC}"
        exit 1
    fi
    log_message "${GREEN}✓ 'pv' installato con successo.${NC}"
else
    log_message "${GREEN}✓ 'pv' già presente nel sistema.${NC}"
fi

# 3.5 Scelta compressore (zstd multi-thread preferito, fallback su gzip)
if command -v zstd &>/dev/null; then
    COMPRESS_CMD="zstd -T0 -3 -c"
    COMPRESS_EXT="img.zst"
    log_message "${GREEN}✓ Compressore selezionato: zstd (multi-thread)${NC}"
elif command -v gzip &>/dev/null; then
    COMPRESS_CMD="gzip -c"
    COMPRESS_EXT="img.gz"
    log_message "${YELLOW}⚠ zstd non trovato, uso gzip (single-thread)${NC}"
else
    log_message "${RED}✗ Nessun compressore (zstd o gzip) trovato. Installarne almeno uno.${NC}"
    exit 1
fi

# 3.6 Verifica strumenti per splitting e checksum (solo se -split è attivo)
if [ -n "$SPLIT_MB" ]; then
    if ! command -v split &>/dev/null; then
        log_message "${RED}✗ Errore: comando 'split' non trovato nel sistema. Impossibile procedere con -split.${NC}"
        exit 1
    fi
    if ! command -v sha256sum &>/dev/null; then
        log_message "${RED}✗ Errore: comando 'sha256sum' non trovato nel sistema. Impossibile generare _000.txt.${NC}"
        exit 1
    fi
    log_message "${GREEN}✓ Strumenti 'split' e 'sha256sum' disponibili.${NC}"
fi

# ------------------------------
# FASE 4: Preparazione ed esecuzione del backup
# ------------------------------
log_message "${CYAN}=== FASE 4: Preparazione ed esecuzione backup ===${NC}"

# 4.1 Ottimizzazione blocchi non usati (fstrim su eventuali partizioni montate del disco sorgente)
log_message "Verifica partizioni montate su $SOURCE_DISK per eventuale fstrim..."
MOUNTED_PARTS=$(lsblk -nr -o MOUNTPOINT "$SOURCE_DISK" 2>/dev/null \vert{} grep -v '^$' | grep -v '^[SWAP]$')

if [ -n "$MOUNTED_PARTS" ]; then
    while IFS= read -r MNT; do
        log_message "Esecuzione fstrim su '$MNT'..."
        if fstrim "$MNT" 2>/dev/null; then
            log_message "${GREEN}✓ TRIM completato su '$MNT' (blocchi liberi azzerati)${NC}"
        else
            log_message "${YELLOW}⚠ TRIM non supportato o filesystem read-only su '$MNT' (ignorato)${NC}"
        fi
    done <<< "$MOUNTED_PARTS"
else
    log_message "Nessuna partizione montata rilevata su $SOURCE_DISK (fstrim saltato)."
fi

# 4.2 Ottieni dimensione del disco in byte
DISK_SIZE=$(blockdev --getsize64 "$SOURCE_DISK" 2>/dev/null)
if [ -z "$DISK_SIZE" ] \vert{}\vert{} [ "$DISK_SIZE" -eq 0 ]; then
    log_message "${RED}✗ Impossibile determinare la dimensione del disco.${NC}"
    exit 1
fi
log_message "Dimensione disco sorgente: $DISK_SIZE byte"

# Avviso preventivo sullo spazio libero su destinazione
AVAIL_BYTES=$(df --output=avail -B1 "$DEST_DIR" 2>/dev/null | tail -n 1 | tr -d ' ')
if [ -n "$AVAIL_BYTES" ] && [ "$AVAIL_BYTES" -lt "$DISK_SIZE" ]; then
    log_message "${YELLOW}⚠ Attenzione: spazio libero su $MOUNT_TARGET ($AVAIL_BYTES byte) inferiore alla dimensione grezza del disco ($DISK_SIZE byte). Il backup riuscirà solo se la compressione sarà sufficiente.${NC}"
fi

# 4.3 Esecuzione pipeline di backup
START_TIME=$(date +%s)
RUN_PREFIX="${BASE_NAME}_${TIMESTAMP}"

if [ -z "$SPLIT_MB" ]; then
    # --- MODALITÀ FILE UNICO ---
    OUTPUT_FILE="${DEST_DIR}/${RUN_PREFIX}.${COMPRESS_EXT}"
    log_message "File di output: $OUTPUT_FILE"
    log_message "File di log   : $LOG_FILE"
    log_message "${YELLOW}Avvio pipeline: dd | pv | ${COMPRESS_CMD} ...${NC}"
    log_message "Premere Ctrl+C per interrompere."

    dd if="$SOURCE_DISK" bs=4M 2>/dev/null \vert{} pv -s "$DISK_SIZE" | $COMPRESS_CMD > "$OUTPUT_FILE"

    PIPESTATUS_ARRAY=("${PIPESTATUS[@]}")
    DD_EXIT=${PIPESTATUS_ARRAY[0]}
    PV_EXIT=${PIPESTATUS_ARRAY[1]}
    COMP_EXIT=${PIPESTATUS_ARRAY[2]}
    SPLIT_EXIT=0
else
    # --- MODALITÀ SPLIT ---
    # Calcolo dinamico lunghezza suffisso (evita errore 'output file suffixes exhausted' oltre 999 chunk)
    SPLIT_BYTES=$((SPLIT_MB * 1024 * 1024))
    MAX_EST_CHUNKS=$(( (DISK_SIZE + SPLIT_BYTES - 1) / SPLIT_BYTES ))
    if [ "$MAX_EST_CHUNKS" -gt 9999 ]; then
        SUFFIX_LEN=5
    elif [ "$MAX_EST_CHUNKS" -gt 999 ]; then
        SUFFIX_LEN=4
    else
        SUFFIX_LEN=3
    fi

    SPLIT_PREFIX="${DEST_DIR}/${RUN_PREFIX}_"
    MANIFEST_FILE="${DEST_DIR}/${RUN_PREFIX}_000.txt"
    FIRST_NUM=$(printf "\%0${SUFFIX_LEN}d" 1)

    log_message "Dimensione chunk : ${SPLIT_MB} MiB (stima max: ${MAX_EST_CHUNKS} file, suffisso a${SUFFIX_LEN} cifre)"
    log_message "Pattern output   : ${SPLIT_PREFIX}${FIRST_NUM}.${COMPRESS_EXT} ..."
    log_message "File manifest    : $MANIFEST_FILE"
    log_message "File di log      : $LOG_FILE"
    log_message "${YELLOW}Avvio pipeline: dd \vert{} pv \vert{}${COMPRESS_CMD} | split -b ${SPLIT_MB}M ...${NC}"
    log_message "Premere Ctrl+C per interrompere."

    dd if="$SOURCE_DISK" bs=4M 2>/dev/null | pv -s "$DISK_SIZE" \vert{} $COMPRESS_CMD | \
        split -b "${SPLIT_MB}M" --numeric-suffixes=1 -a "$SUFFIX_LEN" --additional-suffix=".${COMPRESS_EXT}" - "$SPLIT_PREFIX"

    PIPESTATUS_ARRAY=("${PIPESTATUS[@]}")
    DD_EXIT=${PIPESTATUS_ARRAY[0]}
    PV_EXIT=${PIPESTATUS_ARRAY[1]}
    COMP_EXIT=${PIPESTATUS_ARRAY[2]}
    SPLIT_EXIT=${PIPESTATUS_ARRAY[3]}
fi

# Verifica immediata esito pipeline
if [ $DD_EXIT -ne 0 ] \vert{}\vert{} [$PV_EXIT -ne 0 ] || [ $COMP_EXIT -ne 0 ] \vert{}\vert{} [$SPLIT_EXIT -ne 0 ]; then
    END_TIME=$(date +%s)
    DURATION=$((END_TIME - START_TIME))
    log_message "${CYAN}=== RISULTATO: Backup fallito ===${NC}"
    log_message "Durata parziale: ${DURATION} secondi"
    log_message "${RED}✗ Errore nella pipeline di backup.${NC}"
    log_message "Codici di uscita: dd=$DD_EXIT, pv=$PV_EXIT, compressore=$COMP_EXIT, split=$SPLIT_EXIT"
    log_message "${YELLOW}⚠ I file eventualmente creati in '$DEST_DIR' sono incompleti.${NC}"
    exit 1
fi

# ------------------------------
# FASE 5: Calcolo checksum SHA-256 e generazione manifest _000.txt (solo se -split)
# ------------------------------
MANIFEST_EXIT=0
CHUNK_COUNT=0

if [ -n "$SPLIT_MB" ]; then
    log_message "${CYAN}=== FASE 5: Calcolo checksum SHA-256 e generazione manifest (_000.txt) ===${NC}"
    log_message "Scansione e calcolo impronte SHA-256 dei chunk creati..."

    # Esegue sha256sum dentro DEST_DIR per registrare percorsi relativi portabili
    (
        cd "$DEST_DIR" || exit 1
        LC_ALL=C
        shopt -s nullglob
        CHUNKS=( "${RUN_PREFIX}_"[0-9]*".${COMPRESS_EXT}" )
        if [ ${#CHUNKS[@]} -eq 0 ]; then
            exit 2
        fi
        sha256sum "${CHUNKS[@]}" > "$(basename "$MANIFEST_FILE")"
    )
    MANIFEST_EXIT=$?

    if [ $MANIFEST_EXIT -eq 0 ] && [ -s "$MANIFEST_FILE" ]; then
        CHUNK_COUNT=$(wc -l < "$MANIFEST_FILE" | tr -d ' ')
        log_message "${GREEN}✓ File manifest generato: $MANIFEST_FILE ($CHUNK_COUNT file verificati)${NC}"
    else
        log_message "${RED}✗ Errore durante la generazione del file manifest '$MANIFEST_FILE' (exit code: $MANIFEST_EXIT).${NC}"
    fi
fi

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

# ------------------------------
# FASE 6: Elaborazione risultati finali
# ------------------------------
log_message "${CYAN}=== FASE 6: Risultati finali ===${NC}"
log_message "Durata totale: ${DURATION} secondi"

if [ $MANIFEST_EXIT -eq 0 ]; then
    log_message "${GREEN}✓ Backup completato con successo!${NC}"
    if [ -z "$SPLIT_MB" ]; then
        log_message "File creato: $OUTPUT_FILE"
        if [ -f "$OUTPUT_FILE" ]; then
            FILE_SIZE=$(du -h "$OUTPUT_FILE" | cut -f1)
            log_message "Dimensione file compresso: $FILE_SIZE"
        fi
    else
        TOTAL_COMP_SIZE=$(du -ch "${DEST_DIR}/${RUN_PREFIX}_"[0-9]*".${COMPRESS_EXT}" 2>/dev/null | tail -n 1 | cut -f1)
        log_message "Numero file splittati : $CHUNK_COUNT (da max${SPLIT_MB} MiB ciascuno)"
        log_message "Dimensione totale     : $TOTAL_COMP_SIZE"
        log_message "File checksum (_000)  : $MANIFEST_FILE"
    fi
    exit 0
else
    log_message "${RED}✗ Backup completato ma generazione checksum fallita.${NC}"
    exit 1
fi