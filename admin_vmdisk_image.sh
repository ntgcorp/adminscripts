#!/bin/bash
#
# admin_vmdisk_image.sh
# Wrapper per il backup compresso di immagini disco virtuali (VMDK / QEMU qcow2)
# tramite qemu-nbd + admin_disk_image.sh (con supporto splitting opzionale)
#
# Fasi eseguite:
#   1. Parsing opzioni (-format, -split), verifica parametri, privilegi root e prerequisiti
#   2. Caricamento modulo nbd e collegamento del disco virtuale in sola lettura su /dev/nbdX
#   3. Invocazione di admin_disk_image.sh sul device /dev/nbdX
#   4. Scollegamento pulito del device NBD (garantito anche in caso di errore o Ctrl+C)
#
# Uso: sudo ./admin_vmdisk_image.sh [-format vmdk|qemu] [-split <MB>] <file_immagine> <cartella_destinazione> [nome_file_base]
# Versione: 1.2
#

VERSION="1.2"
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
FORMAT_ARG="vmdk"
QEMU_FORMAT="vmdk"
SPLIT_MB=""

# ------------------------------
# Funzione di uso / help
# ------------------------------
usage() {
    echo -e "${RED}ERRORE:${NC} Parametri mancanti o errati."
    echo -e "Uso corretto: sudo $SCRIPT_NAME [-format vmdk|qemu] [-split <MB>] <file_immagine> <cartella_destinazione> [nome_file_base]"
    echo -e ""
    echo -e "Opzioni:"
    echo -e "  -format <tipo>   Formato disco virtuale: 'vmdk' (default) oppure 'qemu' (qcow2)"
    echo -e "  -split <MB>      Divide il backup compresso in file da <MB> MiB + manifest _000.txt"
    echo -e ""
    echo -e "Esempi:"
    echo -e "  sudo $SCRIPT_NAME /mnt/vm/haos.vmdk /mnt/backup"
    echo -e "  sudo $SCRIPT_NAME -split 1000 /mnt/vm/haos.vmdk /mnt/backup"
    echo -e "  sudo $SCRIPT_NAME -format qemu -split 2000 /mnt/vm/debian.qcow2 /mnt/backup srv_debian"
    exit 1
}

# ------------------------------
# Funzione di smontaggio / pulizia NBD
# ------------------------------
disconnect_nbd() {
    if [ "$NBD_CONNECTED" -eq 1 ] && [ -n "$NBD_DEV" ]; then
        echo -e "${CYAN}=== FASE 4: Scollegamento device NBD e pulizia ===${NC}"
        echo -e "${YELLOW}Scollegamento di $NBD_DEV in corso...${NC}"
        if qemu-nbd --disconnect "$NBD_DEV" >/dev/null 2>&1; then
            echo -e "${GREEN}✓ Device $NBD_DEV scollegato correttamente. File immagine rilasciato.${NC}"
            NBD_CONNECTED=0
        else
            echo -e "${RED}✗ Attenzione: errore durante lo scollegamento di $NBD_DEV.${NC}"
        fi
    fi
}

# Garantisce lo scollegamento di NBD anche se lo script viene interrotto (Ctrl+C o errori)
trap disconnect_nbd EXIT INT TERM

echo -e "${CYAN}${SCRIPT_NAME} v${VERSION}${NC}"

# ------------------------------
# FASE 1: Parsing opzioni, parametri e prerequisiti
# ------------------------------
echo -e "${CYAN}=== FASE 1: Verifica parametri e prerequisiti ===${NC}"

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

if [ $# -lt 2 ] || [ $# -gt 3 ]; then
    usage
fi

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}✗ Errore: questo script richiede i privilegi di root (eseguire con sudo).${NC}"
    exit 1
fi

IMAGE_FILE="$1"
DEST_DIR="$2"

if [ $# -eq 3 ] && [ -n "$3" ]; then
    BASE_NAME="$3"
else
    FILENAME="$(basename "$IMAGE_FILE")"
    BASE_NAME="${FILENAME%.*}"
fi

# 1.1 Verifica esistenza file immagine
if [ ! -f "$IMAGE_FILE" ]; then
    echo -e "${RED}✗ Errore: file immagine non trovato: '$IMAGE_FILE'${NC}"
    exit 1
fi
echo -e "${GREEN}✓ File sorgente        :${NC} $IMAGE_FILE"
echo -e "${GREEN}✓ Formato selezionato  :${NC} $FORMAT_ARG (driver qemu-nbd: $QEMU_FORMAT)"
echo -e "${GREEN}✓ Cartella destinazione:${NC} $DEST_DIR"
echo -e "${GREEN}✓ Nome base backup     :${NC} $BASE_NAME"
if [ -n "$SPLIT_MB" ]; then
    echo -e "${GREEN}✓ Splitting backup     :${NC} ATTIVO (${SPLIT_MB} MiB per file)"
else
    echo -e "${GREEN}✓ Splitting backup     :${NC} disabilitato (file unico)"
fi

# 1.2 Individuazione dello script admin_disk_image.sh
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -x "${SCRIPT_DIR}/admin_disk_image.sh" ]; then
    DISK_IMAGE_SCRIPT="${SCRIPT_DIR}/admin_disk_image.sh"
elif command -v admin_disk_image.sh &>/dev/null; then
    DISK_IMAGE_SCRIPT="$(command -v admin_disk_image.sh)"
else
    echo -e "${RED}✗ Errore: 'admin_disk_image.sh' non trovato né in '$SCRIPT_DIR' né nel PATH.${NC}"
    exit 1
fi
echo -e "${GREEN}✓ Script di imaging    :${NC} $DISK_IMAGE_SCRIPT"

# 1.3 Verifica presenza di qemu-nbd
if ! command -v qemu-nbd &>/dev/null; then
    echo -e "${YELLOW}⚠ 'qemu-nbd' non trovato, tentativo di installazione di qemu-utils via apt...${NC}"
    apt update &>/dev/null && apt install -y qemu-utils &>/dev/null
    if ! command -v qemu-nbd &>/dev/null; then
        echo -e "${RED}✗ Installazione di 'qemu-utils' fallita. Installarlo manualmente per procedere.${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓ 'qemu-utils' installato con successo.${NC}"
else
    echo -e "${GREEN}✓ 'qemu-nbd' disponibile.${NC}"
fi

# ------------------------------
# FASE 2: Collegamento file immagine su device NBD
# ------------------------------
echo -e "${CYAN}=== FASE 2: Collegamento immagine ($QEMU_FORMAT) su device NBD ===${NC}"

if [ ! -e /dev/nbd0 ]; then
    echo "Caricamento modulo kernel 'nbd' (max_part=8)..."
    if ! modprobe nbd max_part=8; then
        echo -e "${RED}✗ Errore: impossibile caricare il modulo kernel 'nbd'.${NC}"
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
    echo -e "${RED}✗ Errore: nessun device /dev/nbdX libero disponibile (nbd0-nbd15 occupati).${NC}"
    exit 1
fi

echo "Collegamento di '$IMAGE_FILE' su $NBD_DEV (formato: $QEMU_FORMAT, read-only)..."
if ! qemu-nbd --connect="$NBD_DEV" --format="$QEMU_FORMAT" --read-only "$IMAGE_FILE"; then
    echo -e "${RED}✗ Errore: qemu-nbd non è riuscito a collegare il file immagine come '$QEMU_FORMAT'.${NC}"
    exit 1
fi

NBD_CONNECTED=1
udevadm settle 2>/dev/null || sleep 1

NBD_SIZE=$(blockdev --getsize64 "$NBD_DEV" 2>/dev/null)
if [ -z "$NBD_SIZE" ] || [ "$NBD_SIZE" -eq 0 ]; then
    echo -e "${RED}✗ Errore: $NBD_DEV collegato ma dimensione rilevata pari a 0 byte.${NC}"
    exit 1
fi

echo -e "${GREEN}✓ Disco virtuale montato su $NBD_DEV ($NBD_SIZE byte)${NC}"

# ------------------------------
# FASE 3: Esecuzione backup tramite admin_disk_image.sh
# ------------------------------
echo -e "${CYAN}=== FASE 3: Avvio backup tramite admin_disk_image.sh ===${NC}"

if [ -n "$SPLIT_MB" ]; then
    "$DISK_IMAGE_SCRIPT" -split "$SPLIT_MB" "$NBD_DEV" "$DEST_DIR" "$BASE_NAME"
else
    "$DISK_IMAGE_SCRIPT" "$NBD_DEV" "$DEST_DIR" "$BASE_NAME"
fi
BACKUP_EXIT=$?

if [ $BACKUP_EXIT -eq 0 ]; then
    echo -e "${GREEN}✓ Fase di imaging completata senza errori.${NC}"
else
    echo -e "${RED}✗ Fase di imaging terminata con errore (exit code: $BACKUP_EXIT).${NC}"
fi

# ------------------------------
# FASE 4: Scollegamento esplicito
# ------------------------------
disconnect_nbd

exit $BACKUP_EXIT