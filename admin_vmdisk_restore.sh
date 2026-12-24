#!/bin/bash
#
# admin_vmdisk_restore.sh
# Script per il ripristino di immagini disco compresse (.img.zst, .img.gz) o grezze (.img/.raw),
# sia a file singolo sia splittate con manifest _000.txt,
# su dischi fisici (/dev/sdX, /dev/nvme0n1) o file virtuali VMDK / QEMU (qcow2).
#
# Fasi eseguite:
#   1. Parsing opzioni, verifica parametri, rilevamento backup singolo vs splittato
#   2. Verifica integrità checksum SHA-256 tramite _000.txt (per backup splittati)
#   3. Preparazione destinazione (controllo mount disco fisico oppure collegamento NBD R/W del file virtuale)
#   4. Riepilogo e conferma di sicurezza interattiva (saltabile con -y)
#   5. Esecuzione pipeline di ripristino (cat chunks | pv | decompressore | dd)
#   6. Sincronizzazione, verifica partizioni / qemu-img info e scollegamento NBD
#
# Uso: sudo ./admin_vmdisk_restore.sh [opzioni] <file_backup_o_000.txt> <destinazione>
# Versione: 1.1
#

VERSION="1.1"
SCRIPT_NAME="$(basename "$0")"

# ------------------------------
# Colori ANSI per output console
# ------------------------------
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

NBD_DEV=""
NBD_CONNECTED=0
IS_VIRTUAL=0
IS_SPLIT=0
MANIFEST_FILE=""
CHUNK_FILES=()
FIRST_CHUNK_PATH=""
TOTAL_COMPRESSED_SIZE=0

FORMAT_ARG=""
QEMU_FORMAT=""
CREATE_SIZE=""
CUSTOM_LOG_DIR=""
AUTO_YES=0
SKIP_VERIFY=0

LOG_FILE=""
LOG_ACTIVE=0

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
    echo -e "Uso corretto: sudo $SCRIPT_NAME [opzioni] <file_backup_o_000.txt> <destinazione>"
    echo -e ""
    echo -e "Parametri:"
    echo -e "  <file_backup>      Immagine singola (.img.zst, .img.gz, .img, .raw)"
    echo -e "                     oppure manifest _000.txt (o primo chunk _001) di un backup splittato"
    echo -e "  <destinazione>     Device a blocchi (/dev/sdX) oppure file virtuale (.vmdk / .qcow2)"
    echo -e ""
    echo -e "Opzioni:"
    echo -e "  -format <tipo>     Forza formato virtuale: 'vmdk' oppure 'qemu' (qcow2)"
    echo -e "  -size <dim>        Crea un nuovo file virtuale se non esiste (es. 32G, 100G)"
    echo -e "  -logdir <dir>      Cartella per il file di log (default: cartella del backup)"
    echo -e "  -skip-verify       Salta il controllo checksum SHA-256 iniziale sui file splittati"
    echo -e "  -y, --yes          Salta la richiesta di conferma interattiva"
    echo -e "  -h, --help         Mostra questo messaggio"
    echo -e ""
    echo -e "Esempi:"
    echo -e "  # 1. Ripristino da backup splittato (passando _000.txt) su file VMDK"
    echo -e "  sudo $SCRIPT_NAME /mnt/backup/haos_20261214_000.txt /mnt/vm/haos.vmdk"
    echo -e ""
    echo -e "  # 2. Ripristino da backup singolo su file QEMU (qcow2)"
    echo -e "  sudo $SCRIPT_NAME -format qemu /mnt/backup/debian_20261214.img.zst /mnt/vm/debian.qcow2"
    echo -e ""
    echo -e "  # 3. Ripristino da backup splittato su disco fisico /dev/sdb"
    echo -e "  sudo $SCRIPT_NAME /mnt/backup/server_20261214_000.txt /dev/sdb"
    exit 1
}

# ------------------------------
# Funzione di smontaggio / pulizia NBD
# ------------------------------
disconnect_nbd() {
    if [ "$NBD_CONNECTED" -eq 1 ] && [ -n "$NBD_DEV" ]; then
        log_message "${YELLOW}Sincronizzazione e scollegamento di $NBD_DEV in corso...${NC}"
        sync
        if qemu-nbd --disconnect "$NBD_DEV" >/dev/null 2>&1; then
            log_message "${GREEN}✓ Device $NBD_DEV scollegato correttamente. File virtuale rilasciato.${NC}"
            NBD_CONNECTED=0
        else
            log_message "${RED}✗ Attenzione: errore durante lo scollegamento di $NBD_DEV.${NC}"
        fi
    fi
}

trap disconnect_nbd EXIT INT TERM

echo -e "${CYAN}${SCRIPT_NAME} v${VERSION}${NC}"

# ------------------------------
# FASE 1: Parsing opzioni, parametri e analisi backup
# ------------------------------
echo -e "${CYAN}=== FASE 1: Verifica parametri e analisi backup ===${NC}"

POSITIONAL_ARGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -format|--format)
            if [ -z "$2" ]; then
                echo -e "${RED}✗ Errore: l'opzione '$1' richiede un valore ('vmdk' o 'qemu').${NC}"
                usage
            fi
            FORMAT_ARG="${2,,}"
            case "$FORMAT_ARG" in
                vmdk)
                    QEMU_FORMAT="vmdk"
                    ;;
                qemu|qcow2)
                    QEMU_FORMAT="qcow2"
                    ;;
                *)
                    echo -e "${RED}✗ Errore: formato '$2' non supportato. Valori ammessi: 'vmdk' (default) o 'qemu'.${NC}"
                    exit 1
                    ;;
            esac
            shift 2
            ;;
        -size|--size)
            if [ -z "$2" ]; then
                echo -e "${RED}✗ Errore: l'opzione '$1' richiede una dimensione (es. 32G).${NC}"
                usage
            fi
            CREATE_SIZE="$2"
            shift 2
            ;;
        -logdir|--logdir)
            if [ -z "$2" ]; then
                echo -e "${RED}✗ Errore: l'opzione '$1' richiede un percorso cartella.${NC}"
                usage
            fi
            CUSTOM_LOG_DIR="${2%/}"
            shift 2
            ;;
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

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}✗ Errore: questo script richiede i privilegi di root (eseguire con sudo).${NC}"
    exit 1
fi

INPUT_BACKUP="$1"
DEST_TARGET="$2"

if [ ! -f "$INPUT_BACKUP" ] || [ ! -s "$INPUT_BACKUP" ]; then
    echo -e "${RED}✗ Errore: file di input non trovato o vuoto: '$INPUT_BACKUP'${NC}"
    exit 1
fi

BACKUP_DIR="$(cd "$(dirname "$INPUT_BACKUP")" && pwd)"
INPUT_NAME="$(basename "$INPUT_BACKUP")"

# 1.1 Rilevamento modalità backup: file singolo vs splittato (_000.txt)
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
        echo -e "${RED}✗ Errore: '$INPUT_NAME' sembra parte di un backup splittato, ma il manifest '$CANDIDATE_MANIFEST' non è stato trovato.${NC}"
        exit 1
    fi
fi

# Configurazione file di log
TIMESTAMP=$(date +%Y%m%d%H%M%S)
if [ "$IS_SPLIT" -eq 1 ]; then
    LOG_PREFIX="$(basename "$MANIFEST_FILE" _000.txt)"
else
    LOG_PREFIX="${INPUT_NAME%%.*}"
fi

LOG_DIR="${CUSTOM_LOG_DIR:-$BACKUP_DIR}"
if [ -d "$LOG_DIR" ] && [ -w "$LOG_DIR" ]; then
    LOG_FILE="${LOG_DIR}/${LOG_PREFIX}_restore_${TIMESTAMP}.log"
    if touch "$LOG_FILE" 2>/dev/null; then
        LOG_ACTIVE=1
    fi
fi

# 1.2 Analisi file e calcolo dimensione compressa totale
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

# 1.3 Rilevamento formato compressione tramite magic bytes del primo file
MAGIC_HEX=$(od -An -tx1 -N4 "$FIRST_CHUNK_PATH" 2>/dev/null | tr -d ' \n')
DECOMPRESS_CMD=""
COMP_TYPE=""

if [[ "$MAGIC_HEX" == 28b52ffd* ]] || [[ "$FIRST_CHUNK_PATH" == *.zst ]]; then
    if ! command -v zstd &>/dev/null; then
        log_message "${RED}✗ Errore: il backup è compresso con zstd ma 'zstd' non è installato.${NC}"
        exit 1
    fi
    DECOMPRESS_CMD="zstd -d -c"
    COMP_TYPE="zstd"
elif [[ "$MAGIC_HEX" == 1f8b* ]] || [[ "$FIRST_CHUNK_PATH" == *.gz ]]; then
    if ! command -v gzip &>/dev/null; then
        log_message "${RED}✗ Errore: il backup è compresso con gzip ma 'gzip' non è installato.${NC}"
        exit 1
    fi
    DECOMPRESS_CMD="gzip -d -c"
    COMP_TYPE="gzip"
else
    DECOMPRESS_CMD="cat"
    COMP_TYPE="non compresso (raw)"
fi

log_message "${GREEN}✓ Formato compressione :${NC} $COMP_TYPE"
if [ "$LOG_ACTIVE" -eq 1 ]; then
    log_message "${GREEN}✓ File di log          :${NC} $LOG_FILE"
fi

# 1.4 Verifica presenza di 'pv'
if ! command -v pv &>/dev/null; then
    log_message "${YELLOW}⚠ 'pv' non trovato, tentativo di installazione via apt...${NC}"
    apt update &>/dev/null && apt install -y pv &>/dev/null
    if ! command -v pv &>/dev/null; then
        log_message "${RED}✗ Installazione di 'pv' fallita. Impossibile procedere.${NC}"
        exit 1
    fi
    log_message "${GREEN}✓ 'pv' installato con successo.${NC}"
fi

# ------------------------------
# FASE 2: Verifica integrità checksum SHA-256 (solo se backup splittato)
# ------------------------------
if [ "$IS_SPLIT" -eq 1 ]; then
    log_message "${CYAN}=== FASE 2: Verifica integrità checksum SHA-256 ===${NC}"
    if [ "$SKIP_VERIFY" -eq 1 ]; then
        log_message "${YELLOW}⚠ Verifica checksum saltata su richiesta (-skip-verify).${NC}"
    else
        if ! command -v sha256sum &>/dev/null; then
            log_message "${RED}✗ Errore: comando 'sha256sum' non trovato. Impossibile verificare i file.${NC}"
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
            log_message "${RED}✗ ERRORE CRITICO: Verifica checksum fallita! Uno o più file sono corrotti.${NC}"
            log_message "${YELLOW}  Ripristino annullato prima di modificare la destinazione.${NC}"
            exit 1
        fi
        log_message "${GREEN}✓ Tutti i ${#CHUNK_FILES[@]} file hanno superato il controllo SHA-256.${NC}"
    fi
else
    log_message "${CYAN}=== FASE 2: Verifica integrità ===${NC}"
    log_message "Backup a file singolo (nessun manifest _000.txt da verificare, proseguo)."
fi

# ------------------------------
# FASE 3: Analisi e preparazione destinazione (Disco fisico vs File virtuale)
# ------------------------------
log_message "${CYAN}=== FASE 3: Preparazione destinazione ===${NC}"

TARGET_DEV=""

if [ -b "$DEST_TARGET" ]; then
    # --- CASO A: Device a blocchi fisico o NBD già collegato ---
    IS_VIRTUAL=0
    TARGET_DEV="$DEST_TARGET"
    log_message "${GREEN}✓ Destinazione rilevata: Device a blocchi ($TARGET_DEV)${NC}"

    MOUNTED_PARTS=$(lsblk -nr -o NAME,MOUNTPOINT "$TARGET_DEV" 2>/dev/null | awk '$2 != "" {print $1 " -> " $2}')
    if [ -n "$MOUNTED_PARTS" ]; then
        log_message "${RED}✗ ERRORE CRITICO: Il device '$TARGET_DEV' ha partizioni attualmente montate:${NC}"
        log_message "$MOUNTED_PARTS"
        log_message "${YELLOW}  Smontare tutte le partizioni prima di eseguire il ripristino.${NC}"
        exit 1
    fi
    log_message "${GREEN}✓ Nessuna partizione montata su $TARGET_DEV.${NC}"

else
    # --- CASO B: File disco virtuale (.vmdk o .qcow2) ---
    IS_VIRTUAL=1

    if [ -z "$QEMU_FORMAT" ]; then
        case "${DEST_TARGET,,}" in
            *.qcow2|*.qcow)
                QEMU_FORMAT="qcow2"
                FORMAT_ARG="qemu"
                ;;
            *.vmdk|*)
                QEMU_FORMAT="vmdk"
                FORMAT_ARG="vmdk"
                ;;
        esac
    fi

    log_message "${GREEN}✓ Destinazione rilevata: File virtuale ($DEST_TARGET)${NC}"
    log_message "${GREEN}✓ Formato virtuale     :${NC} $FORMAT_ARG (driver: $QEMU_FORMAT)"

    if ! command -v qemu-nbd &>/dev/null || ! command -v qemu-img &>/dev/null; then
        log_message "${YELLOW}⚠ 'qemu-utils' non trovato, tentativo di installazione via apt...${NC}"
        apt update &>/dev/null && apt install -y qemu-utils &>/dev/null
        if ! command -v qemu-nbd &>/dev/null; then
            log_message "${RED}✗ Installazione di 'qemu-utils' fallita.${NC}"
            exit 1
        fi
        log_message "${GREEN}✓ 'qemu-utils' installato con successo.${NC}"
    fi

    if [ ! -f "$DEST_TARGET" ]; then
        if [ -n "$CREATE_SIZE" ]; then
            DEST_PARENT="$(dirname "$DEST_TARGET")"
            if [ ! -d "$DEST_PARENT" ]; then
                mkdir -p "$DEST_PARENT" || {
                    log_message "${RED}✗ Impossibile creare la cartella '$DEST_PARENT'.${NC}"
                    exit 1
                }
            fi
            log_message "${YELLOW}Creazione nuovo file virtuale $QEMU_FORMAT da $CREATE_SIZE...${NC}"
            if ! qemu-img create -f "$QEMU_FORMAT" "$DEST_TARGET" "$CREATE_SIZE" >/dev/null; then
                log_message "${RED}✗ Errore durante la creazione di '$DEST_TARGET'.${NC}"
                exit 1
            fi
            log_message "${GREEN}✓ Nuovo file virtuale creato: $DEST_TARGET ($CREATE_SIZE)${NC}"
        else
            log_message "${RED}✗ Errore: il file virtuale '$DEST_TARGET' non esiste.${NC}"
            log_message "${YELLOW}  Specificare un file esistente oppure aggiungere '-size <dim>' (es. -size 32G) per crearlo.${NC}"
            exit 1
        fi
    fi

    if [ ! -e /dev/nbd0 ]; then
        log_message "Caricamento modulo kernel 'nbd' (max_part=8)..."
        if ! modprobe nbd max_part=8; then
            log_message "${RED}✗ Errore: impossibile caricare il modulo kernel 'nbd'.${NC}"
            exit 1
        fi
    fi

    for i in $(seq 0 15); do
        if [ -b "/dev/nbd${i}" ] && [ ! -f "/sys/block/nbd${i}/pid" ]; then
            NBD_DEV="/dev/nbd${i}"
            break
        fi
    done

    if [ -z "$NBD_DEV" ]; then
        log_message "${RED}✗ Errore: nessun device /dev/nbdX libero disponibile (nbd0-nbd15 occupati).${NC}"
        exit 1
    fi

    NBD_EXTRA_OPTS=()
    if qemu-nbd --help 2>&1 | grep -q -- '--detect-zeroes'; then
        NBD_EXTRA_OPTS+=(--detect-zeroes=unmap --discard=unmap)
    fi

    log_message "Collegamento di '$DEST_TARGET' su $NBD_DEV in modalità Lettura/Scrittura..."
    if ! qemu-nbd --connect="$NBD_DEV" --format="$QEMU_FORMAT" "${NBD_EXTRA_OPTS[@]}" "$DEST_TARGET"; then
        log_message "${RED}✗ Errore: qemu-nbd non è riuscito a collegare '$DEST_TARGET' (file bloccato o formato errato?).${NC}"
        exit 1
    fi

    NBD_CONNECTED=1
    udevadm settle 2>/dev/null || sleep 1
    TARGET_DEV="$NBD_DEV"
fi

TARGET_SIZE=$(blockdev --getsize64 "$TARGET_DEV" 2>/dev/null)
if [ -z "$TARGET_SIZE" ] || [ "$TARGET_SIZE" -eq 0 ]; then
    log_message "${RED}✗ Errore: impossibile determinare la capacità di '$TARGET_DEV' (0 byte).${NC}"
    exit 1
fi
TARGET_SIZE_GB=$(awk "BEGIN {printf \"%.2f\", $TARGET_SIZE / (1024^3)}")
log_message "${GREEN}✓ Capacità destinazione :${NC} $TARGET_SIZE byte (~${TARGET_SIZE_GB} GB)"

# ------------------------------
# FASE 4: Riepilogo e conferma di sicurezza
# ------------------------------
echo -e "${CYAN}=== FASE 4: Riepilogo e conferma ===${NC}"
if [ "$IS_SPLIT" -eq 1 ]; then
    echo -e "  Sorgente backup : ${GREEN}$MANIFEST_FILE${NC} (${#CHUNK_FILES[@]} chunk, $TOTAL_COMPRESSED_H, $COMP_TYPE)"
else
    echo -e "  Sorgente backup : ${GREEN}$FIRST_CHUNK_PATH${NC} ($TOTAL_COMPRESSED_H, $COMP_TYPE)"
fi

if [ "$IS_VIRTUAL" -eq 1 ]; then
    echo -e "  Destinazione    : ${YELLOW}$DEST_TARGET${NC} (formato: $QEMU_FORMAT su $TARGET_DEV)"
else
    echo -e "  Destinazione    : ${YELLOW}$TARGET_DEV${NC} (disco fisico)"
fi
echo -e "  Capacità target : ${TARGET_SIZE_GB} GB ($TARGET_SIZE byte)"
echo -e "${RED}⚠ ATTENZIONE: Tutti i dati presenti sulla destinazione verranno SOVRASCRITTI irreversibilmente!${NC}"

if [ "$AUTO_YES" -eq 0 ]; then
    read -r -p "Digitare 'CONFERMA' per avviare il ripristino: " USER_CONFIRM
    if [ "$USER_CONFIRM" != "CONFERMA" ]; then
        log_message "${YELLOW}Operazione annullata dall'utente.${NC}"
        exit 0
    fi
else
    log_message "${YELLOW}Conferma automatica attiva (-y). Procedo senza prompt.${NC}"
fi

# ------------------------------
# FASE 5: Esecuzione ripristino
# ------------------------------
log_message "${CYAN}=== FASE 5: Esecuzione ripristino ===${NC}"

START_TIME=$(date +%s)
log_message "Premere Ctrl+C per interrompere."

if [ "$IS_SPLIT" -eq 1 ]; then
    log_message "${YELLOW}Avvio pipeline: cat (${#CHUNK_FILES[@]} chunk) | pv | ${DECOMPRESS_CMD} | dd of=${TARGET_DEV} ...${NC}"
    (cd "$BACKUP_DIR" && cat "${CHUNK_FILES[@]}") | pv -s "$TOTAL_COMPRESSED_SIZE" | $DECOMPRESS_CMD | dd of="$TARGET_DEV" bs=4M iflag=fullblock status=none

    PIPESTATUS_ARRAY=("${PIPESTATUS[@]}")
    CAT_EXIT=${PIPESTATUS_ARRAY[0]}
    PV_EXIT=${PIPESTATUS_ARRAY[1]}
    DECOMP_EXIT=${PIPESTATUS_ARRAY[2]}
    DD_EXIT=${PIPESTATUS_ARRAY[3]}
else
    log_message "${YELLOW}Avvio pipeline: pv | ${DECOMPRESS_CMD} | dd of=${TARGET_DEV} ...${NC}"
    pv -s "$TOTAL_COMPRESSED_SIZE" "$FIRST_CHUNK_PATH" | $DECOMPRESS_CMD | dd of="$TARGET_DEV" bs=4M iflag=fullblock status=none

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
# FASE 6: Finalizzazione, verifica e pulizia
# ------------------------------
log_message "${CYAN}=== FASE 6: Risultati finali e pulizia ===${NC}"
log_message "Durata totale: ${DURATION} secondi"

if [ $CAT_EXIT -eq 0 ] && [ $PV_EXIT -eq 0 ] && [ $DECOMP_EXIT -eq 0 ] && [ $DD_EXIT -eq 0 ]; then
    log_message "${GREEN}✓ Ripristino completato con successo!${NC}"

    if [ "$IS_VIRTUAL" -eq 1 ]; then
        disconnect_nbd
        log_message "${CYAN}Verifica info file virtuale ripristinato:${NC}"
        qemu-img info "$DEST_TARGET" | while IFS= read -r line; do
            log_message "  $line"
        done
    else
        log_message "Aggiornamento tabella partizioni sul kernel..."
        partprobe "$TARGET_DEV" 2>/dev/null || blockdev --rereadpt "$TARGET_DEV" 2>/dev/null
        udevadm settle 2>/dev/null || sleep 1
        lsblk "$TARGET_DEV" | while IFS= read -r line; do
            log_message "  $line"
        done
    fi
    exit 0
else
    log_message "${RED}✗ Ripristino fallito.${NC}"
    log_message "Codici di uscita: cat=$CAT_EXIT, pv=$PV_EXIT, decompressore=$DECOMP_EXIT, dd=$DD_EXIT"
    if [ "$IS_VIRTUAL" -eq 1 ] && [ $DD_EXIT -ne 0 ]; then
        log_message "${YELLOW}⚠ Suggerimento: verifica che la dimensione virtuale di '$DEST_TARGET' sia >= alla dimensione del disco originale.${NC}"
    fi
    exit 1
fi