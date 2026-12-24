#!/bin/bash
#
# admin_disk_restore.sh
# Script per il ripristino di immagini disco compresse (.img.zst, .img.gz) o raw (.img/.raw),
# sia a file singolo sia splittate con manifest _000.txt (generate da admin_disk_image.sh v1.5+).
#
# Uso: sudo ./admin_disk_restore.sh [-skip-verify] [-y] <file_sorgente_o_000.txt> <disco_destinazione>
# Versione: 2.2
#

VERSION="2.2"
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
LOG_DIR="/home/ntjobsos/Log"
LOG_FILE=""
LOG_ACTIVE=0

IS_SPLIT=0
MANIFEST_FILE=""
CHUNK_FILES=()
FIRST_CHUNK_PATH=""
TOTAL_COMPRESSED_SIZE=0

SKIP_VERIFY=0
AUTO_YES=0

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
    echo -e "Uso corretto: sudo $SCRIPT_NAME [-skip-verify] [-y] <file_sorgente_o_000.txt> <disco_destinazione>"
    echo -e ""
    echo -e "Parametri:"
    echo -e "  <file_sorgente>       Immagine singola (.img.zst, .img.gz, .img, .raw)"
    echo -e "                        oppure file manifest _000.txt (o chunk _001) di un backup splittato"
    echo -e "  <disco_destinazione>  Device a blocchi di destinazione (es. /dev/sdb, /dev/nvme0n1)"
    echo -e ""
    echo -e "Opzioni:"
    echo -e "  -skip-verify          Salta la verifica checksum SHA-256 iniziale sui backup splittati"
    echo -e "  -y, --yes             Salta le richieste di conferma interattive (incluso smontaggio forzato)"
    echo -e "  -h, --help            Mostra questo messaggio"
    echo -e ""
    echo -e "Esempi:"
    echo -e "  sudo $SCRIPT_NAME /mnt/backup/server_disk_20261214.img.zst /dev/sdb"
    echo -e "  sudo $SCRIPT_NAME /mnt/backup/server_disk_20261214_000.txt /dev/sdb"
    exit 1
}

echo -e "${CYAN}${SCRIPT_NAME} v${VERSION}${NC}"

# ------------------------------
# FASE 1: Parsing opzioni e analisi backup sorgente
# ------------------------------
echo -e "${CYAN}=== FASE 1: Verifica parametri e analisi backup ===${NC}"

POSITIONAL_ARGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -skip-verify|--skip-verify)
            SKIP_VERIFY=1
            shift
            ;;
        -y|--yes)
            AUTO_YES=1
            shift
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

if [ $# -ne 2 ]; then
    usage
fi

SOURCE_INPUT="$1"
DEST_DISK="$2"

# 1.1 Verifica esistenza e leggibilità del file di input
if [ ! -f "$SOURCE_INPUT" ] || [ ! -s "$SOURCE_INPUT" ]; then
    echo -e "${RED}✗ Errore: il file '$SOURCE_INPUT' non esiste o è vuoto.${NC}"
    exit 1
fi
if [ ! -r "$SOURCE_INPUT" ]; then
    echo -e "${RED}✗ Errore: il file '$SOURCE_INPUT' non è leggibile.${NC}"
    exit 1
fi

BACKUP_DIR="$(cd "$(dirname "$SOURCE_INPUT")" && pwd)"
INPUT_NAME="$(basename "$SOURCE_INPUT")"

# 1.2 Rilevamento modalità backup: file singolo vs splittato (_000.txt)
if [[ "$INPUT_NAME" == *_000.txt ]]; then
    IS_SPLIT=1
    MANIFEST_FILE="${BACKUP_DIR}/${INPUT_NAME}"
elif [[ "$INPUT_NAME" =~ ^(.+)_[0-9]{3,}\.(img\.zst|img\.gz|zst|gz|img|raw)$ ]]; then
    CANDIDATE_MANIFEST="${BACKUP_DIR}/${BASH_REMATCH[1]}_000.txt"
    if [ -f "$CANDIDATE_MANIFEST" ]; then
        IS_SPLIT=1
        MANIFEST_FILE="$CANDIDATE_MANIFEST"
        echo -e "${YELLOW}⚠ Rilevato chunk di un backup splittato: uso automaticamente il manifest '$MANIFEST_FILE'.${NC}"
    else
        echo -e "${YELLOW}⚠ Nota: il nome '$INPUT_NAME' termina con un suffisso numerico, ma il manifest '$CANDIDATE_MANIFEST' non è presente. Procedo come FILE SINGOLO.${NC}"
    fi
fi

# 1.3 Configurazione file di log in /home/ntjobsos/Log
if [ ! -d "$LOG_DIR" ]; then
    mkdir -p "$LOG_DIR" 2>/dev/null
fi

TIMESTAMP=$(date +%Y%m%d%H%M%S)
if [ "$IS_SPLIT" -eq 1 ]; then
    LOG_PREFIX="$(basename "$MANIFEST_FILE" _000.txt)"
else
    LOG_PREFIX="${INPUT_NAME%%.*}"
fi

if [ -d "$LOG_DIR" ] && [ -w "$LOG_DIR" ]; then
    LOG_FILE="${LOG_DIR}/${LOG_PREFIX}_restore_${TIMESTAMP}.log"
    if touch "$LOG_FILE" 2>/dev/null; then
        LOG_ACTIVE=1
    fi
fi

# 1.4 Analisi chunk o file singolo e calcolo byte totali
if [ "$IS_SPLIT" -eq 1 ]; then
    log_message "${GREEN}✓ Modalità backup      :${NC} SPLITTATO (manifest: $MANIFEST_FILE)"

    while IFS= read -r line || [ -n "$line" ]; do
        [ -z "$line" ] && continue
        # Estrae il nome file dopo i 64 caratteri SHA-256 e i 2 caratteri separatori ("  " o " *")
        fname="${line:66}"
        if [ -z "$fname" ]; then
            log_message "${RED}✗ Errore: riga malformata nel manifest '$MANIFEST_FILE'.${NC}"
            exit 1
        fi
        CHUNK_PATH="${BACKUP_DIR}/${fname}"
        if [ ! -f "$CHUNK_PATH" ] || [ ! -s "$CHUNK_PATH" ]; then
            log_message "${RED}✗ Errore: chunk mancante o vuoto elencato nel manifest: '$CHUNK_PATH'${NC}"
            exit 1
        fi
        CHUNK_BYTES=$(stat -c%s "$CHUNK_PATH" 2>/dev/null)
        TOTAL_COMPRESSED_SIZE=$((TOTAL_COMPRESSED_SIZE + CHUNK_BYTES))
        CHUNK_FILES+=("$fname")
    done < "$MANIFEST_FILE"

    if [ ${#CHUNK_FILES[@]} -eq 0 ]; then
        log_message "${RED}✗ Errore: nessun file elencato nel manifest '$MANIFEST_FILE'.${NC}"
        exit 1
    fi

    FIRST_CHUNK_PATH="${BACKUP_DIR}/${CHUNK_FILES[0]}"
    TOTAL_COMPRESSED_H=$(numfmt --to=iec-i --suffix=B "$TOTAL_COMPRESSED_SIZE" 2>/dev/null || echo "${TOTAL_COMPRESSED_SIZE} byte")
    log_message "${GREEN}✓ Chunk rilevati       :${NC} ${#CHUNK_FILES[@]} file (totale compresso: $TOTAL_COMPRESSED_H)"
else
    FIRST_CHUNK_PATH="${BACKUP_DIR}/${INPUT_NAME}"
    TOTAL_COMPRESSED_SIZE=$(stat -c%s "$FIRST_CHUNK_PATH" 2>/dev/null)
    TOTAL_COMPRESSED_H=$(du -h "$FIRST_CHUNK_PATH" | cut -f1)
    log_message "${GREEN}✓ Modalità backup      :${NC} FILE SINGOLO ($FIRST_CHUNK_PATH, $TOTAL_COMPRESSED_H)"
fi

log_message "${GREEN}✓ Disco destinazione   :${NC} $DEST_DISK"
if [ "$LOG_ACTIVE" -eq 1 ]; then
    log_message "${GREEN}✓ File di log          :${NC} $LOG_FILE"
fi

# ------------------------------
# FASE 2: Verifica integrità checksum SHA-256 (per backup splittati)
# ------------------------------
log_message "${CYAN}=== FASE 2: Verifica integrità backup ===${NC}"

if [ "$IS_SPLIT" -eq 1 ]; then
    if [ "$SKIP_VERIFY" -eq 1 ]; then
        log_message "${YELLOW}⚠ Verifica checksum SHA-256 saltata su richiesta (-skip-verify).${NC}"
    else
        if ! command -v sha256sum &>/dev/null; then
            log_message "${RED}✗ Errore: comando 'sha256sum' non trovato nel sistema.${NC}"
            exit 1
        fi
        log_message "Controllo impronte SHA-256 da '$(basename "$MANIFEST_FILE")' in corso..."
        VERIFY_OUTPUT=$( (cd "$BACKUP_DIR" && sha256sum -c "$(basename "$MANIFEST_FILE")") 2>&1 )
        VERIFY_EXIT=$?

        while IFS= read -r vline; do
            if [[ "$vline" == *": OK" ]]; then
                log_message "  ${GREEN}✓${NC} $vline"
            else
                log_message "  ${RED}✗${NC} $vline"
            fi
        done <<< "$VERIFY_OUTPUT"

        if [ $VERIFY_EXIT -ne 0 ]; then
            log_message "${RED}✗ ERRORE CRITICO: Verifica checksum fallita! Uno o più chunk sono corrotti.${NC}"
            log_message "${YELLOW}  Ripristino annullato prima di toccare '$DEST_DISK'.${NC}"
            exit 1
        fi
        log_message "${GREEN}✓ Tutti i ${#CHUNK_FILES[@]} chunk hanno superato il controllo SHA-256.${NC}"
    fi
else
    log_message "Backup a file singolo (nessun manifest _000.txt da verificare, proseguo)."
fi

# ------------------------------
# FASE 3: Controllo prerequisiti e disco destinazione
# ------------------------------
log_message "${CYAN}=== FASE 3: Controllo prerequisiti e destinazione ===${NC}"

# 3.1 Rilevamento automatico formato compressione dai magic bytes del primo file
MAGIC_HEX=$(od -An -tx1 -N4 "$FIRST_CHUNK_PATH" 2>/dev/null | tr -d ' \n')
DECOMPRESS_CMD=""
COMP_TYPE=""

if [[ "$MAGIC_HEX" == 28b52ffd* ]] || [[ "$FIRST_CHUNK_PATH" == *.zst ]]; then
    if ! command -v zstd &>/dev/null; then
        log_message "${RED}✗ Errore: l'immagine è compressa con zstd ma 'zstd' non è installato.${NC}"
        exit 1
    fi
    DECOMPRESS_CMD="zstd -d -c"
    COMP_TYPE="zstd"
elif [[ "$MAGIC_HEX" == 1f8b* ]] || [[ "$FIRST_CHUNK_PATH" == *.gz ]]; then
    if ! command -v gzip &>/dev/null; then
        log_message "${RED}✗ Errore: l'immagine è compressa con gzip ma 'gzip' non è installato.${NC}"
        exit 1
    fi
    DECOMPRESS_CMD="gzip -d -c"
    COMP_TYPE="gzip"
else
    DECOMPRESS_CMD="cat"
    COMP_TYPE="non compresso (raw)"
fi
log_message "${GREEN}✓ Formato compressione :${NC} $COMP_TYPE ($DECOMPRESS_CMD)"

# 3.2 Verifica esistenza e stato mount del device destinazione (con smontaggio forzato su conferma)
if [ ! -b "$DEST_DISK" ]; then
    log_message "${RED}✗ Errore: '$DEST_DISK' non è un device a blocchi valido.${NC}"
    exit 1
fi

MOUNTED_PARTS=$(lsblk -nr -o NAME,MOUNTPOINT "$DEST_DISK" 2>/dev/null | awk '$2 != "" {print $1 " -> " $2}')
if [ -n "$MOUNTED_PARTS" ]; then
    log_message "${YELLOW}⚠ Attenzione: il device '$DEST_DISK' ha una o più partizioni attualmente montate/bloccate:${NC}"
    log_message "$MOUNTED_PARTS"

    UNMOUNT_CONFIRM="N"
    if [ "$AUTO_YES" -eq 1 ]; then
        UNMOUNT_CONFIRM="s"
        log_message "${YELLOW}Conferma automatica attiva (-y): procedo allo smontaggio forzato...${NC}"
    else
        read -r -p "Vuoi forzare lo smontaggio di queste partizioni per continuare? [s/N]: " UNMOUNT_CONFIRM
    fi

    if [[ "$UNMOUNT_CONFIRM" =~ ^[sSyY]$ ]]; then
        log_message "${YELLOW}Smontaggio forzato delle partizioni di '$DEST_DISK' in corso...${NC}"
        # Estrae i device montati (es. /dev/sdb1) in ordine inverso per gestire eventuali mount nidificati
        mapfile -t MOUNTED_DEVS < <(lsblk -nr -o PATH,MOUNTPOINT "$DEST_DISK" 2>/dev/null | awk '$2 != "" {print $1}' | tac)
        for mdev in "${MOUNTED_DEVS[@]}"; do
            if command -v fuser &>/dev/null; then
                fuser -km "$mdev" >/dev/null 2>&1
            fi
            if umount -f "$mdev" 2>/dev/null || umount -fl "$mdev" 2>/dev/null; then
                log_message "  ${GREEN}✓${NC} Smontato forzatamente: $mdev"
            else
                log_message "  ${RED}✗${NC} Impossibile smontare: $mdev"
            fi
        done

        # Verifica finale che non ci siano più partizioni montate
        STILL_MOUNTED=$(lsblk -nr -o NAME,MOUNTPOINT "$DEST_DISK" 2>/dev/null | awk '$2 != "" {print $1 " -> " $2}')
        if [ -n "$STILL_MOUNTED" ]; then
            log_message "${RED}✗ Errore: alcune partizioni risultano ancora montate/bloccate dopo il tentativo forzato:${NC}"
            log_message "$STILL_MOUNTED"
            exit 1
        fi
        log_message "${GREEN}✓ Tutte le partizioni di '$DEST_DISK' sono state smontate.${NC}"
    else
        log_message "${YELLOW}Smontaggio annullato dall'utente. Impossibile procedere con il ripristino.${NC}"
        exit 1
    fi
fi

DEST_SIZE=$(blockdev --getsize64 "$DEST_DISK" 2>/dev/null)
DEST_SIZE_GB=$(awk "BEGIN {printf \"%.2f\", ${DEST_SIZE:-0} / (1024^3)}")
log_message "${GREEN}✓ Device destinazione valido e smontato:${NC} $DEST_DISK (~${DEST_SIZE_GB} GB)"

# 3.3 Verifica e installazione automatica di 'pv'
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

# ------------------------------
# FASE 4: Conferma ed esecuzione del ripristino
# ------------------------------
log_message "${CYAN}=== FASE 4: Esecuzione ripristino ===${NC}"

if [ -z "$TOTAL_COMPRESSED_SIZE" ] || [ "$TOTAL_COMPRESSED_SIZE" -eq 0 ]; then
    PV_OPTS=""
else
    PV_OPTS="-s $TOTAL_COMPRESSED_SIZE"
fi

echo -e "${RED}ATTENZIONE: Questa operazione sovrascriverà completamente il disco '$DEST_DISK' (~${DEST_SIZE_GB} GB)!${NC}"

if [ "$AUTO_YES" -eq 0 ]; then
    read -r -p "Digitare 'CONFERMA' per avviare il ripristino: " USER_CONFIRM
    if [ "$USER_CONFIRM" != "CONFERMA" ]; then
        log_message "${YELLOW}Operazione annullata dall'utente.${NC}"
        exit 0
    fi
else
    log_message "${YELLOW}Conferma automatica attiva (-y). Procedo senza prompt.${NC}"
fi

START_TIME=$(date +%s)
log_message "Premere Ctrl+C per interrompere."

if [ "$IS_SPLIT" -eq 1 ]; then
    log_message "${YELLOW}Avvio pipeline: cat (${#CHUNK_FILES[@]} chunk) | pv | ${DECOMPRESS_CMD} | dd of=$DEST_DISK bs=4M ...${NC}"
    (cd "$BACKUP_DIR" && cat "${CHUNK_FILES[@]}") | pv $PV_OPTS | $DECOMPRESS_CMD | dd of="$DEST_DISK" bs=4M iflag=fullblock status=none

    PIPESTATUS_ARRAY=("${PIPESTATUS[@]}")
    CAT_EXIT=${PIPESTATUS_ARRAY[0]}
    PV_EXIT=${PIPESTATUS_ARRAY[1]}
    DECOMP_EXIT=${PIPESTATUS_ARRAY[2]}
    DD_EXIT=${PIPESTATUS_ARRAY[3]}
else
    log_message "${YELLOW}Avvio pipeline: pv | ${DECOMPRESS_CMD} | dd of=$DEST_DISK bs=4M ...${NC}"
    pv $PV_OPTS "$FIRST_CHUNK_PATH" | $DECOMPRESS_CMD | dd of="$DEST_DISK" bs=4M iflag=fullblock status=none

    PIPESTATUS_ARRAY=("${PIPESTATUS[@]}")
    CAT_EXIT=0
    PV_EXIT=${PIPESTATUS_ARRAY[0]}
    DECOMP_EXIT=${PIPESTATUS_ARRAY[1]}
    DD_EXIT=${PIPESTATUS_ARRAY[2]}
fi

sync

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

# ------------------------------
# FASE 5: Risultati finali e rilettura partizioni
# ------------------------------
log_message "${CYAN}=== FASE 5: Risultati finali ===${NC}"
log_message "Durata totale: ${DURATION} secondi"

if [ $CAT_EXIT -eq 0 ] && [ $PV_EXIT -eq 0 ] && [ $DECOMP_EXIT -eq 0 ] && [ $DD_EXIT -eq 0 ]; then
    log_message "${GREEN}✓ Ripristino completato con successo!${NC}"
    log_message "Il disco $DEST_DISK è stato sovrascritto con l'immagine."
    log_message "Aggiornamento tabella partizioni sul kernel..."
    partprobe "$DEST_DISK" 2>/dev/null || blockdev --rereadpt "$DEST_DISK" 2>/dev/null
    udevadm settle 2>/dev/null || sleep 1
    lsblk "$DEST_DISK" | while IFS= read -r line; do
        log_message "  $line"
    done
    exit 0
else
    log_message "${RED}✗ Ripristino fallito.${NC}"
    log_message "Codici di uscita: cat=$CAT_EXIT, pv=$PV_EXIT, decompressore=$DECOMP_EXIT, dd=$DD_EXIT"
    exit 1
fi
