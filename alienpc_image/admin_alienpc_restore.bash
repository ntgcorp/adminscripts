#!/usr/bin/env bash
# admin_alienpc_restore.bash
# Linux version of admin_alienpc_restore.ps1:
# extracts a multivolume 7z archive, converts the VMDK file to RAW with
# qemu-img and writes the RAW image to the block device passed with -dest.
#
# The script is self-contained (bash + coreutils + findutils + util-linux +
# awk + sed + 7-Zip + qemu-img). Every external command is printed before it
# is executed so it can be repeated manually.

set -u -o pipefail

SCRIPT_NAME="$(basename "$0")"

# ---------------------------------------------------------------------------
# Localization: Italian if the locale is Italian, otherwise English.
# ---------------------------------------------------------------------------
LOCALE_TEXT="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
case "$LOCALE_TEXT" in
    it|it_*|it-*|it.*) LANG_ID="it" ;;
    *)                 LANG_ID="en" ;;
esac

declare -A T

if [[ "$LANG_ID" == "it" ]]; then
    IFS= read -r -d '' T[usage] <<'EOF' || true
Uso: admin_alienpc_restore.bash -archive <file.7z.001> -path.7z <cartella_7zip> -path.temp <cartella_estrazione> -vmdk <nome_o_percorso.vmdk> -path.qemu <cartella_qemu> -dest <dispositivo_blocco>

Parametri:
  -archive <percorso>    Primo volume dell'archivio multivolume (es. backup.7z.001),
                         il .7z base oppure la cartella che contiene un solo *.7z.001.
  -path.7z <percorso>    Cartella che contiene 7zz/7z/7za ufficiale di 7-Zip
                         (oppure percorso completo dell'eseguibile).
  -path.temp <cartella>  Cartella in cui estrarre l'archivio e creare il RAW temporaneo.
                         Deve trovarsi su un disco fisico diverso da -dest.
  -vmdk <nome|percorso>  Nome del file VMDK da cercare dopo l'estrazione, oppure
                         percorso del file (assoluto o relativo a -path.temp).
  -path.qemu <percorso>  Cartella che contiene qemu-img
                         (oppure percorso completo di qemu-img).
  -dest <dispositivo>    Dispositivo a blocchi di destinazione (es. /dev/sdb,
                         /dev/nvme0n1, /dev/disk/by-id/...).
                         Non puo' essere il disco del sistema operativo.
                         I dischi disponibili sono mostrati con lsblk.

Opzioni:
  -force                 Permette di usare una -path.temp non vuota (sovrascrive).
  -test7z                Esegue il test dell'archivio (7z t) prima dell'estrazione.
  -yes                   Salta la conferma interattiva.
  -keepraw               Conserva il file RAW convertito al termine.
  -pause                 Fa una pausa prima di ogni fase, mostrando la fase in corso.
  -help                  Mostra questa guida.

Esempio:
  sudo admin_alienpc_restore.bash -archive "/backup/alienpc.7z.001" -path.7z "/usr/lib/p7zip" -path.temp "/mnt/work/temp" -vmdk "alienpc.vmdk" -path.qemu "/usr/bin" -dest /dev/sdb
EOF
    T[error_prefix]='ERRORE: %s'
    T[phase_label]='Fase'
    T[pause_prompt]='Premere INVIO per continuare...'
    T[pause_final]='Premere INVIO per uscire...'
    IFS= read -r -d '' T[startup_warning] <<'EOF' || true
ATTENZIONE: questo script esegue OPERAZIONI DISTRUTTIVE sul disco di destinazione.
Tutti i dati del dispositivo indicato con -dest saranno sovrascritti.
Verificare con attenzione le domande e le conferme proposte durante i passaggi.
EOF
    T[phase1]='Verifica privilegi di amministratore (root)...'
    T[phase2]='Verifica installazione 7-Zip ufficiale e QEMU...'
    T[phase3]='Controllo archivio, cartella temporanea e disco di destinazione...'
    T[phase4]="Verifica integrita' archivio multivolume (7z t)..."
    T[skip_7z_test]='      Test 7z saltato (usare -test7z per eseguirlo prima di estrarre).'
    T[phase5]='Estrazione archivio in: %s'
    T[phase6]="Ricerca del file VMDK '%s'..."
    T[phase7]='Ispezione immagine VMDK con qemu-img...'
    T[phase8]='Conversione VMDK -> RAW con qemu-img...'
    T[phase9]='Scrittura immagine RAW sul dispositivo %s...'
    T[cmd_echo]='      Eseguo: %s'

    T[err_unrecognized_arg]='Argomento non riconosciuto: %s'
    T[err_missing_value]="Valore mancante per l'opzione -%s"
    T[err_empty_value]='Valore vuoto per %s'
    T[err_missing_param]='Parametro obbligatorio mancante: %s'
    T[err_admin_required]="Eseguire lo script come amministratore (root, es. con sudo): sono richiesti accesso raw ai dischi e smontaggio dei volumi."
    T[err_7zip_path_invalid]='Percorso di 7-Zip non valido.'
    T[err_7zip_not_7z]="Il file indicato non e' un eseguibile 7-Zip (7zz/7z/7za): %s"
    T[err_7zip_not_found_in]='Eseguibile 7-Zip (7zz/7z/7za) non trovato in: %s'
    T[err_7zip_exe_missing]='Eseguibile 7-Zip non trovato o non eseguibile: %s'
    T[err_7zip_invalid]='7-Zip non valido o non funzionante: %s (codice %s)'
    T[err_qemu_path_invalid]='Percorso di QEMU non valido.'
    T[err_qemu_not_qemuimg]="Il file indicato non e' qemu-img: %s"
    T[err_qemu_not_found_in]='qemu-img non trovato in: %s'
    T[err_qemu_exe_missing]='qemu-img non trovato o non eseguibile: %s'
    T[err_qemu_invalid]='qemu-img non valido o non funzionante: %s'
    T[err_qemu_old]='Versione di qemu-img troppo vecchia (%s.%s): richiesta QEMU >= 2.0.'
    T[err_qemu_help]='Impossibile eseguire qemu-img --help (codice %s).'
    T[err_qemu_no_vmdk]='Questo qemu-img non supporta il formato VMDK.'
    T[err_archive_folder_none]='Nessun primo volume *.7z.001 trovato nella cartella: %s'
    T[err_archive_folder_multi]="Piu' archivi multivolume nella cartella %s : specificare il file .7z.001."
    T[err_archive_not_found]='Archivio non trovato: %s'
    T[err_archive_invalid]="File non valido: specificare il primo volume .7z.001 (o il .7z base). Percorso: %s"
    T[err_dest_invalid]="Valore -dest non valido ('%s'). Usare un dispositivo a blocchi (es. /dev/sdb)."
    T[err_dest_not_found]='Dispositivo a blocchi non trovato: %s'
    T[err_dest_not_block]="Il percorso non e' un dispositivo a blocchi: %s"
    T[err_dest_not_disk]="'%s' non e' un disco intero (tipo rilevato: %s): indicare il disco, non una partizione."
    T[err_dest_disk_system]='Il disco %s contiene il sistema operativo in uso (%s): operazione rifiutata.'
    T[err_dest_readonly]="Il disco %s e' in sola lettura."
    T[err_temp_is_file]="path.temp e' un file, non una cartella: %s"
    T[err_temp_not_empty]="La cartella path.temp non e' vuota: %s (%s elementi: %s). Usare -force per sovrascrivere."
    T[err_temp_create]='Impossibile creare la cartella path.temp: %s'
    T[err_temp_root]="path.temp non puo' essere la radice del filesystem: %s"
    T[err_temp_same_disk]='La cartella path.temp si trova sullo stesso disco fisico della destinazione (%s): scegliere una cartella su un altro disco.'
    T[err_7z_test_failed]='Verifica 7z t fallita (codice %s) su: %s'
    T[err_7z_extract_failed]='Estrazione 7z fallita (codice %s).'
    T[err_vmdk_path_missing]="File VMDK non trovato al percorso indicato: %s (controllare il contenuto dell'archivio estratto)."
    T[err_vmdk_not_found]="File VMDK '%s' non trovato in: %s"
    T[err_vmdk_multiple]="Trovati piu' file VMDK con nome '%s': %s"
    T[err_qemu_info_failed]='qemu-img info fallito (codice %s) su: %s'
    T[err_qemu_info_parse]="Impossibile interpretare l'output di qemu-img info: %s"
    T[err_vmdk_bad_format]="Il file '%s' non e' un VMDK valido (formato rilevato: '%s')."
    T[err_qemu_info_nosize]='qemu-img info non ha restituito virtual-size per: %s'
    T[err_bad_virtual_size]='Dimensione virtuale VMDK non valida: %s'
    T[err_image_too_big]="L'immagine (%s GB) e' piu' grande del disco di destinazione %s (%s GB)."
    T[err_no_space]='Spazio libero insufficiente in %s: necessario %s GB, disponibile %s GB.'
    T[warn_no_space_check]='      ATTENZIONE: spazio libero su %s non verificabile.'
    T[warn_no_volumes]="      ATTENZIONE: nessun volume montato o swap attivo rilevato sul disco %s; se il disco e' in uso, la scrittura potrebbe essere negata."
    T[warn_lsblk_missing]="      ATTENZIONE: lsblk non trovato, elenco dischi non disponibile."
    T[warn_lsblk_failed]='      ATTENZIONE: impossibile eseguire lsblk: %s'
    T[err_raw_exists]="File RAW temporaneo gia' esistente: %s"
    T[err_convert_failed]='qemu-img convert fallito (codice %s).'
    T[err_raw_not_created]='File RAW non creato: %s'
    T[err_raw_empty]='File RAW vuoto: %s'
    T[err_raw_too_big]="Il file RAW (%s GB) e' piu' grande del disco di destinazione %s (%s GB)."
    T[err_disk_system_after]='Il disco %s contiene il sistema operativo: scrittura interrotta.'
    T[err_device_in_use]="Il dispositivo %s e' in uso da un altro dispositivo logico (%s): disattivare LVM/RAID/crypt prima di scrivere."
    T[err_unmount_volume]="Impossibile smontare il volume %s (unita' occupata o bloccata): %s"
    T[err_swapoff_volume]="Impossibile disattivare lo swap %s: %s"
    T[err_write_physical_failed]='qemu-img convert fallito durante la scrittura sul disco %s (codice %s).'
    T[warn_remove_raw]='ATTENZIONE: impossibile rimuovere il RAW temporaneo %s: %s'
    T[fmt_archive]='      Archivio    : %s'
    T[fmt_dest]='      Destinazione: %s (%s, %s GB)'
    T[fmt_7z]='      7-Zip       : %s'
    T[fmt_qemu]='      qemu-img    : %s'
    T[fmt_vmdk]='      VMDK        : %s'
    T[fmt_raw_created]='      RAW creato  : %s (%s GB)'
    T[fmt_volumes]='      Volumi da smontare: %s'
    T[summary_title]='RIEPILOGO OPERAZIONE DISTRUTTIVA:'
    T[summary_archive]='  Archivio         : %s'
    T[summary_vmdk]='  VMDK             : %s'
    T[summary_raw_size]='  Dimensione RAW   : %s GB'
    T[summary_dest]='  Destinazione     : %s (%s)'
    T[disk_list_title]='      Dischi e partizioni disponibili (lsblk):'
    T[confirm_prompt]='TUTTI I DATI DEL DISCO %s SARANNO SOVRASCRITTI. Confermare la scrittura su %s? (y/n)'
    T[cancelled]='Operazione annullata.'
    T[success]='Restore completato con successo sul disco %s.'
    T[success_note1]="1. I volumi del disco di destinazione sono stati smontati: eseguire 'partprobe %s' o riavviare il sistema prima di usarlo."
    T[success_note2]='2. Verificare che il sistema avviato dal disco ripristinato parta correttamente.'
    T[raw_kept]='File RAW conservato in: %s'
    T[raw_left]="Il RAW temporaneo e' rimasto in: %s"
else
    IFS= read -r -d '' T[usage] <<'EOF' || true
Usage: admin_alienpc_restore.bash -archive <file.7z.001> -path.7z <7zip_folder> -path.temp <extract_folder> -vmdk <name_or_path.vmdk> -path.qemu <qemu_folder> -dest <block_device>

Parameters:
  -archive <path>      First volume of the multivolume archive (e.g. backup.7z.001),
                       the base .7z file, or a folder containing a single *.7z.001.
  -path.7z <path>      Folder containing the official 7-Zip 7zz/7z/7za binary
                       (or full path to the binary).
  -path.temp <folder>  Folder where the archive is extracted and the temporary RAW
                       file is created. Must be on a different physical disk than -dest.
  -vmdk <name|path>    VMDK file name to search after extraction, or file path
                       (absolute or relative to -path.temp).
  -path.qemu <path>    Folder containing qemu-img
                       (or full path to qemu-img).
  -dest <device>       Destination block device (e.g. /dev/sdb, /dev/nvme0n1,
                       /dev/disk/by-id/...).
                       It cannot be the operating system disk.
                       Available disks are listed with lsblk.

Options:
  -force               Allows using a non-empty -path.temp (overwrites).
  -test7z              Runs the archive test (7z t) before extraction.
  -yes                 Skips the interactive confirmation.
  -keepraw             Keeps the converted RAW file at the end.
  -pause               Pauses before every phase, showing the current phase.
  -help                Shows this help.

Example:
  sudo admin_alienpc_restore.bash -archive "/backup/alienpc.7z.001" -path.7z "/usr/lib/p7zip" -path.temp "/mnt/work/temp" -vmdk "alienpc.vmdk" -path.qemu "/usr/bin" -dest /dev/sdb
EOF
    T[error_prefix]='ERROR: %s'
    T[phase_label]='Phase'
    T[pause_prompt]='Press ENTER to continue...'
    T[pause_final]='Press ENTER to exit...'
    IFS= read -r -d '' T[startup_warning] <<'EOF' || true
WARNING: this script performs DESTRUCTIVE OPERATIONS on the destination disk.
All data on the device specified with -dest will be overwritten.
Carefully check the questions and confirmations asked during the steps.
EOF
    T[phase1]='Checking administrator (root) privileges...'
    T[phase2]='Checking official 7-Zip and QEMU installation...'
    T[phase3]='Checking archive, temporary folder and destination disk...'
    T[phase4]='Verifying multivolume archive integrity (7z t)...'
    T[skip_7z_test]='      7z test skipped (use -test7z to run it before extracting).'
    T[phase5]='Extracting archive to: %s'
    T[phase6]="Searching for VMDK file '%s'..."
    T[phase7]='Inspecting VMDK image with qemu-img...'
    T[phase8]='Converting VMDK -> RAW with qemu-img...'
    T[phase9]='Writing RAW image to device %s...'
    T[cmd_echo]='      Running: %s'

    T[err_unrecognized_arg]='Unrecognized argument: %s'
    T[err_missing_value]='Missing value for option -%s'
    T[err_empty_value]='Empty value for %s'
    T[err_missing_param]='Missing required parameter: %s'
    T[err_admin_required]='Run this script as root (e.g. with sudo): raw disk access and volume dismount are required.'
    T[err_7zip_path_invalid]='Invalid 7-Zip path.'
    T[err_7zip_not_7z]='The specified file is not a 7-Zip executable (7zz/7z/7za): %s'
    T[err_7zip_not_found_in]='7-Zip executable (7zz/7z/7za) not found in: %s'
    T[err_7zip_exe_missing]='7-Zip executable not found or not executable: %s'
    T[err_7zip_invalid]='7-Zip is not valid or not working: %s (code %s)'
    T[err_qemu_path_invalid]='Invalid QEMU path.'
    T[err_qemu_not_qemuimg]='The specified file is not qemu-img: %s'
    T[err_qemu_not_found_in]='qemu-img not found in: %s'
    T[err_qemu_exe_missing]='qemu-img not found or not executable: %s'
    T[err_qemu_invalid]='qemu-img is not valid or not working: %s'
    T[err_qemu_old]='qemu-img version is too old (%s.%s): QEMU >= 2.0 is required.'
    T[err_qemu_help]='Unable to run qemu-img --help (code %s).'
    T[err_qemu_no_vmdk]='This qemu-img does not support the VMDK format.'
    T[err_archive_folder_none]='No first volume *.7z.001 found in folder: %s'
    T[err_archive_folder_multi]='Multiple multivolume archives found in folder %s : specify the .7z.001 file.'
    T[err_archive_not_found]='Archive not found: %s'
    T[err_archive_invalid]='Invalid file: specify the first volume .7z.001 (or the base .7z). Path: %s'
    T[err_dest_invalid]="Invalid -dest value ('%s'). Use a block device (e.g. /dev/sdb)."
    T[err_dest_not_found]='Block device not found: %s'
    T[err_dest_not_block]='The path is not a block device: %s'
    T[err_dest_not_disk]="'%s' is not a whole disk (detected type: %s): specify the disk, not a partition."
    T[err_dest_disk_system]='Disk %s contains the running operating system (%s): operation refused.'
    T[err_dest_readonly]='Disk %s is read-only.'
    T[err_temp_is_file]='path.temp is a file, not a folder: %s'
    T[err_temp_not_empty]='path.temp folder is not empty: %s (%s item(s): %s). Use -force to overwrite.'
    T[err_temp_create]='Unable to create path.temp folder: %s'
    T[err_temp_root]='path.temp cannot be the filesystem root: %s'
    T[err_temp_same_disk]='path.temp is on the same physical disk as the destination (%s): choose a folder on another disk.'
    T[err_7z_test_failed]='7z t verification failed (code %s) on: %s'
    T[err_7z_extract_failed]='7z extraction failed (code %s).'
    T[err_vmdk_path_missing]='VMDK file not found at the specified path: %s (check the contents of the extracted archive).'
    T[err_vmdk_not_found]="VMDK file '%s' not found in: %s"
    T[err_vmdk_multiple]="Multiple VMDK files named '%s' found: %s"
    T[err_qemu_info_failed]='qemu-img info failed (code %s) on: %s'
    T[err_qemu_info_parse]='Unable to parse qemu-img info output: %s'
    T[err_vmdk_bad_format]="File '%s' is not a valid VMDK (detected format: '%s')."
    T[err_qemu_info_nosize]='qemu-img info did not return virtual-size for: %s'
    T[err_bad_virtual_size]='Invalid VMDK virtual size: %s'
    T[err_image_too_big]='The image (%s GB) is larger than the destination disk %s (%s GB).'
    T[err_no_space]='Not enough free space on %s: needed %s GB, available %s GB.'
    T[warn_no_space_check]='      WARNING: free space on %s cannot be verified.'
    T[warn_no_volumes]='      WARNING: no mounted volumes or active swap found on disk %s; if the disk is in use, writing may be denied.'
    T[warn_lsblk_missing]='      WARNING: lsblk not found, disk list not available.'
    T[warn_lsblk_failed]='      WARNING: unable to run lsblk: %s'
    T[err_raw_exists]='Temporary RAW file already exists: %s'
    T[err_convert_failed]='qemu-img convert failed (code %s).'
    T[err_raw_not_created]='RAW file not created: %s'
    T[err_raw_empty]='RAW file is empty: %s'
    T[err_raw_too_big]='The RAW file (%s GB) is larger than the destination disk %s (%s GB).'
    T[err_disk_system_after]='Disk %s contains the operating system: write interrupted.'
    T[err_device_in_use]='Device %s is in use by another logical device (%s): deactivate LVM/RAID/crypt before writing.'
    T[err_unmount_volume]='Unable to unmount volume %s (drive busy or locked): %s'
    T[err_swapoff_volume]='Unable to disable swap %s: %s'
    T[err_write_physical_failed]='qemu-img convert failed while writing to disk %s (code %s).'
    T[warn_remove_raw]='WARNING: unable to remove temporary RAW file %s: %s'
    T[fmt_archive]='      Archive     : %s'
    T[fmt_dest]='      Destination : %s (%s, %s GB)'
    T[fmt_7z]='      7-Zip       : %s'
    T[fmt_qemu]='      qemu-img    : %s'
    T[fmt_vmdk]='      VMDK        : %s'
    T[fmt_raw_created]='      RAW created : %s (%s GB)'
    T[fmt_volumes]='      Volumes to unmount: %s'
    T[summary_title]='DESTRUCTIVE OPERATION SUMMARY:'
    T[summary_archive]='  Archive          : %s'
    T[summary_vmdk]='  VMDK             : %s'
    T[summary_raw_size]='  RAW size         : %s GB'
    T[summary_dest]='  Destination      : %s (%s)'
    T[disk_list_title]='      Disks and partitions available (lsblk):'
    T[confirm_prompt]='ALL DATA ON DISK %s WILL BE OVERWRITTEN. Confirm writing to %s? (y/n)'
    T[cancelled]='Operation cancelled.'
    T[success]='Restore completed successfully on disk %s.'
    T[success_note1]="1. Destination disk volumes have been unmounted: run 'partprobe %s' or reboot the system before using it."
    T[success_note2]='2. Verify that the system restored on the disk boots correctly.'
    T[raw_kept]='RAW file kept at: %s'
    T[raw_left]='Temporary RAW file left at: %s'
fi

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
msg() {
    local key="$1"
    shift
    local fmt="${T[$key]:-$key}"
    # shellcheck disable=SC2059
    printf "$fmt" "$@"
}

PAUSE_ENABLED=0
RAW_PATH=""
RAW_CONVERTED=0
WRITE_DONE=0
KEEP_RAW=0

die() {
    local message="$1"
    printf '%s\n' "$(msg error_prefix "$message")" >&2
    if (( RAW_CONVERTED == 1 )) && (( KEEP_RAW == 0 )) && [[ -n "$RAW_PATH" && -f "$RAW_PATH" ]]; then
        printf '%s\n' "$(msg raw_left "$RAW_PATH")" >&2
    fi
    final_pause
    exit 1
}

warn() {
    printf '%s\n' "$1" >&2
}

trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

safe_read_line() {
    local prompt="$1"
    local __varname="$2"
    local __value=""
    printf '%s ' "$prompt"
    IFS= read -r __value || true
    printf -v "$__varname" '%s' "$__value"
    if [[ ! -t 0 ]]; then
        printf '\n'
    fi
}

ask_confirm() {
    local prompt="$1"
    local answer=""
    safe_read_line "$prompt" answer
    answer="$(trim "$answer")"
    answer="${answer,,}"
    [[ "$answer" =~ ^(y|yes)$ ]]
}

final_pause() {
    if (( PAUSE_ENABLED == 1 )); then
        local dummy=""
        safe_read_line "$(msg pause_final)" dummy
    fi
}

format_cmd() {
    local out="" arg esc first=1
    for arg in "$@"; do
        if (( first )); then
            first=0
        else
            out+=" "
        fi
        if [[ -z "$arg" ]]; then
            out+="''"
        elif [[ "$arg" == *[[:space:]]* || "$arg" == *\"* || "$arg" == *\'* || "$arg" == *\\* ]]; then
            esc="$(printf '%s' "$arg" | sed 's/"/\\"/g')"
            out+="\"$esc\""
        else
            out+="$arg"
        fi
    done
    printf '%s' "$out"
}

print_cmd() {
    printf '%s\n' "$(msg cmd_echo "$(format_cmd "$@")")"
}

format_gb2() {
    awk -v b="$1" 'BEGIN { printf "%.2f", b / 1073741824 }'
}

invoke_phase() {
    local num="$1"
    local total="$2"
    local key="$3"
    shift 3
    printf '[%s %s/%s] %s\n' "${T[phase_label]}" "$num" "$total" "$(msg "$key" "$@")"
    if (( PAUSE_ENABLED == 1 )); then
        local dummy=""
        safe_read_line "$(msg pause_prompt)" dummy
    fi
}

# ---------------------------------------------------------------------------
# CLI parsing: accepts -name value, --name value, -name=value, -name:value.
# ---------------------------------------------------------------------------
declare -A OPT=()
declare -A FLAGS=()

parse_args() {
    local token name val
    while (( $# > 0 )); do
        token="$1"
        shift
        if [[ "$token" != -* || "$token" == "-" ]]; then
            die "$(msg err_unrecognized_arg "$token")"
        fi
        name="${token#-}"
        name="${name#-}"
        val=""
        if [[ "$name" == *=* ]]; then
            val="${name#*=}"
            name="${name%%=*}"
        elif [[ "$name" == *:* ]]; then
            val="${name#*:}"
            name="${name%%:*}"
        fi
        name="${name,,}"
        name="${name%.}"
        case "$name" in
            help|h|\?|force|test7z|yes|keepraw|pause)
                FLAGS["$name"]=1
                ;;
            *)
                if [[ -z "$val" ]]; then
                    if (( $# == 0 )); then
                        die "$(msg err_missing_value "$name")"
                    fi
                    val="$1"
                    shift
                fi
                OPT["$name"]="$val"
                ;;
        esac
    done
}

REPLY=""

get_required() {
    local desc="$1"
    shift
    local name v
    for name in "$@"; do
        if [[ -n "${OPT[$name]+x}" ]]; then
            v="$(trim "${OPT[$name]}")"
            if [[ -z "$v" ]]; then
                die "$(msg err_empty_value "$desc")"
            fi
            REPLY="$v"
            return 0
        fi
    done
    die "$(msg err_missing_param "$desc")"
}

# ---------------------------------------------------------------------------
# Low level system queries
# ---------------------------------------------------------------------------
disk_type_of() {
    lsblk -dn -o TYPE "$1" 2>/dev/null | head -n1 | tr -d '[:space:]'
}

disk_size_bytes() {
    local size=""
    size="$(blockdev --getsize64 "$1" 2>/dev/null || true)"
    if [[ ! "$size" =~ ^[0-9]+$ ]]; then
        size="$(lsblk -dnb -o SIZE "$1" 2>/dev/null | head -n1 | tr -d '[:space:]')"
    fi
    printf '%s' "$size"
}

disk_model() {
    local model=""
    model="$(lsblk -dn -o MODEL "$1" 2>/dev/null | head -n1 || true)"
    model="$(trim "$model")"
    if [[ -z "$model" ]]; then
        model="n/a"
    fi
    printf '%s' "$model"
}

disk_knames() {
    lsblk -nr -o KNAME "$1" 2>/dev/null | tr -d '[:space:]'
}

disk_has_system_mount() {
    local dev="$1"
    local col="MOUNTPOINTS"
    local target src src_real kname
    for target in / /boot /boot/efi /usr /var; do
        [[ -e "$target" ]] || continue
        src="$(findmnt -n -o SOURCE -T "$target" 2>/dev/null | head -n1 || true)"
        src="${src%%\[*}"
        [[ "$src" == /dev/* ]] || continue
        src_real="$(readlink -f -- "$src" 2>/dev/null || true)"
        kname="$(basename "$src_real")"
        if printf '%s\n' "$(disk_knames "$dev")" | grep -qxF -- "$kname"; then
            return 0
        fi
    done
    if ! lsblk -nr -o MOUNTPOINTS "$dev" >/dev/null 2>&1; then
        col="MOUNTPOINT"
    fi
    local mp line
    while IFS= read -r mp; do
        mp="$(trim "$mp")"
        case "$mp" in
            /|/boot|/boot/efi|/usr|/var) return 0 ;;
        esac
        for line in $mp; do
            case "$line" in
                /|/boot|/boot/efi|/usr|/var) return 0 ;;
            esac
        done
    done < <(lsblk -nr -o "$col" "$dev" 2>/dev/null)
    return 1
}

abs_path() {
    realpath -m -- "$1" 2>/dev/null || printf '%s' "$1"
}

# ---------------------------------------------------------------------------
# External tool resolution
# ---------------------------------------------------------------------------
RESOLVED_7Z=""

resolve_sevenzip() {
    local input="$1"
    local candidate exe="" full out code
    if [[ -z "$(trim "$input")" ]]; then
        die "$(msg err_7zip_path_invalid)"
    fi
    if [[ -d "$input" ]]; then
        full="$(cd -- "$input" 2>/dev/null && pwd -P)" || die "$(msg err_7zip_not_found_in "$input")"
        for candidate in 7zz 7z 7za; do
            if [[ -f "$full/$candidate" && -x "$full/$candidate" ]]; then
                exe="$full/$candidate"
                break
            fi
        done
        if [[ -z "$exe" ]]; then
            die "$(msg err_7zip_not_found_in "$full")"
        fi
    elif [[ -f "$input" ]]; then
        full="$(realpath -e -- "$input" 2>/dev/null || printf '%s' "$input")"
        case "$(basename "$full")" in
            7zz|7z|7za) exe="$full" ;;
            *) die "$(msg err_7zip_not_7z "$full")" ;;
        esac
    else
        if [[ "$input" != */* ]]; then
            exe="$(command -v -- "$input" 2>/dev/null || true)"
        fi
        if [[ -z "$exe" ]]; then
            die "$(msg err_7zip_not_found_in "$input")"
        fi
    fi
    if [[ ! -x "$exe" ]]; then
        die "$(msg err_7zip_exe_missing "$exe")"
    fi
    print_cmd "$exe" i
    out="$("$exe" i 2>&1)"
    code=$?
    if (( code != 0 )) || [[ "$out" != *7-Zip* ]]; then
        die "$(msg err_7zip_invalid "$exe" "$code")"
    fi
    RESOLVED_7Z="$exe"
}

RESOLVED_QEMU=""

resolve_qemu() {
    local input="$1"
    local exe="" full out code major minor
    if [[ -z "$(trim "$input")" ]]; then
        die "$(msg err_qemu_path_invalid)"
    fi
    if [[ -d "$input" ]]; then
        full="$(cd -- "$input" 2>/dev/null && pwd -P)" || die "$(msg err_qemu_not_found_in "$input")"
        if [[ -f "$full/qemu-img" && -x "$full/qemu-img" ]]; then
            exe="$full/qemu-img"
        fi
        if [[ -z "$exe" ]]; then
            die "$(msg err_qemu_not_found_in "$full")"
        fi
    elif [[ -f "$input" ]]; then
        full="$(realpath -e -- "$input" 2>/dev/null || printf '%s' "$input")"
        if [[ "$(basename "$full")" != "qemu-img" ]]; then
            die "$(msg err_qemu_not_qemuimg "$full")"
        fi
        exe="$full"
    else
        if [[ "$input" != */* ]]; then
            exe="$(command -v -- "$input" 2>/dev/null || true)"
        fi
        if [[ -z "$exe" ]]; then
            die "$(msg err_qemu_not_found_in "$input")"
        fi
    fi
    if [[ ! -x "$exe" ]]; then
        die "$(msg err_qemu_exe_missing "$exe")"
    fi
    print_cmd "$exe" --version
    out="$("$exe" --version 2>&1)"
    code=$?
    if (( code != 0 )) || [[ ! "$out" =~ qemu-img[[:space:]]+version[[:space:]]+([0-9]+)\.([0-9]+) ]]; then
        die "$(msg err_qemu_invalid "$exe")"
    fi
    major="${BASH_REMATCH[1]}"
    minor="${BASH_REMATCH[2]}"
    if (( 10#$major < 2 )); then
        die "$(msg err_qemu_old "$major" "$minor")"
    fi
    print_cmd "$exe" --help
    out="$("$exe" --help 2>&1)"
    code=$?
    if (( code != 0 )); then
        die "$(msg err_qemu_help "$code")"
    fi
    if [[ "$out" == *"Supported formats:"* ]] && ! grep -qi 'vmdk' <<< "$out"; then
        die "$(msg err_qemu_no_vmdk)"
    fi
    RESOLVED_QEMU="$exe"
}

ARCHIVE_VOLUME=""

resolve_archive() {
    local input="$1"
    local full base candidates=() candidate lower
    full="$(abs_path "$input")"
    if [[ -d "$full" ]]; then
        mapfile -t candidates < <(find "$full" -maxdepth 1 -type f -iname '*.7z.001' 2>/dev/null | sort)
        if (( ${#candidates[@]} == 0 )); then
            die "$(msg err_archive_folder_none "$full")"
        fi
        if (( ${#candidates[@]} > 1 )); then
            die "$(msg err_archive_folder_multi "$full")"
        fi
        ARCHIVE_VOLUME="${candidates[0]}"
        return 0
    fi
    if [[ ! -f "$full" ]]; then
        if [[ -f "${full}.001" ]]; then
            ARCHIVE_VOLUME="${full}.001"
            return 0
        fi
        die "$(msg err_archive_not_found "$full")"
    fi
    base="$(basename "$full")"
    lower="${base,,}"
    if [[ "$lower" == *.7z.001 ]]; then
        ARCHIVE_VOLUME="$full"
        return 0
    fi
    if [[ -f "${full}.001" ]]; then
        ARCHIVE_VOLUME="${full}.001"
        return 0
    fi
    if [[ "$lower" == *.7z ]]; then
        ARCHIVE_VOLUME="$full"
        return 0
    fi
    die "$(msg err_archive_invalid "$full")"
}

DEST_DEV=""
DEST_NAME=""
DEST_SIZE=""
DEST_MODEL=""

resolve_destination() {
    local input="$1"
    local trimmed real dtype ro size
    trimmed="$(trim "$input")"
    if [[ -z "$trimmed" || "$trimmed" != /* ]]; then
        die "$(msg err_dest_invalid "$input")"
    fi
    if [[ ! -e "$trimmed" ]]; then
        die "$(msg err_dest_not_found "$trimmed")"
    fi
    if [[ ! -b "$trimmed" ]]; then
        die "$(msg err_dest_not_block "$trimmed")"
    fi
    real="$(realpath -e -- "$trimmed" 2>/dev/null || printf '%s' "$trimmed")"
    DEST_DEV="$real"
    DEST_NAME="$(basename "$real")"
    dtype="$(disk_type_of "$real")"
    case "$dtype" in
        disk|loop) ;;
        *) die "$(msg err_dest_not_disk "$real" "${dtype:-unknown}")" ;;
    esac
    ro="$(blockdev --getro "$real" 2>/dev/null || printf '0')"
    if [[ "$ro" == "1" ]]; then
        die "$(msg err_dest_readonly "$real")"
    fi
    if disk_has_system_mount "$real"; then
        die "$(msg err_dest_disk_system "$real" "/")"
    fi
    size="$(disk_size_bytes "$real")"
    if [[ ! "$size" =~ ^[0-9]+$ ]] || (( size <= 0 )); then
        die "$(msg err_dest_invalid "$input")"
    fi
    DEST_SIZE="$size"
    DEST_MODEL="$(disk_model "$real")"
}

VMDK_PATH=""

resolve_vmdk() {
    local input="$1"
    local temp="$2"
    local candidate lower f b joined=""
    local -a found=()
    if [[ "$input" == /* ]]; then
        if [[ ! -f "$input" ]]; then
            die "$(msg err_vmdk_path_missing "$input")"
        fi
        VMDK_PATH="$(realpath -e -- "$input" 2>/dev/null || printf '%s' "$input")"
        return 0
    fi
    candidate="$temp/$input"
    if [[ -f "$candidate" ]]; then
        VMDK_PATH="$(realpath -e -- "$candidate" 2>/dev/null || printf '%s' "$candidate")"
        return 0
    fi
    if [[ "$input" == */* ]]; then
        die "$(msg err_vmdk_path_missing "$candidate")"
    fi
    lower="${input,,}"
    while IFS= read -r -d '' f; do
        b="${f##*/}"
        if [[ "${b,,}" == "$lower" ]]; then
            found+=("$f")
        fi
    done < <(find "$temp" -type f -print0 2>/dev/null)
    if (( ${#found[@]} == 0 )); then
        die "$(msg err_vmdk_not_found "$input" "$temp")"
    fi
    if (( ${#found[@]} > 1 )); then
        for f in "${found[@]}"; do
            if [[ -n "$joined" ]]; then
                joined="$joined; "
            fi
            joined="$joined$f"
        done
        die "$(msg err_vmdk_multiple "$input" "$joined")"
    fi
    VMDK_PATH="${found[0]}"
}

show_disk_list() {
    local out="" code=0
    local -a args=()
    if ! command -v lsblk >/dev/null 2>&1; then
        warn "$(msg warn_lsblk_missing)"
        return 0
    fi
    args=(-o NAME,SIZE,TYPE,MODEL,TRAN,MOUNTPOINTS)
    print_cmd lsblk "${args[@]}"
    out="$(lsblk "${args[@]}" 2>&1)"
    code=$?
    if (( code != 0 )); then
        args=(-o NAME,SIZE,TYPE,MODEL,TRAN,MOUNTPOINT)
        print_cmd lsblk "${args[@]}"
        out="$(lsblk "${args[@]}" 2>&1)"
        code=$?
    fi
    if (( code != 0 )); then
        warn "$(msg warn_lsblk_failed "$out")"
        return 0
    fi
    printf '%s\n' "${T[disk_list_title]}"
    local line
    while IFS= read -r line; do
        line="${line%"${line##*[![:space:]]}"}"
        if [[ -n "$line" ]]; then
            printf '      %s\n' "$line"
        fi
    done <<< "$out"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
parse_args "$@"

if [[ -n "${FLAGS[help]+x}" || -n "${FLAGS[h]+x}" || -n "${FLAGS[?]+x}" ]]; then
    printf '%s\n' "${T[usage]}"
    exit 0
fi

printf '\n%s\n\n' "${T[startup_warning]}"

if [[ -n "${FLAGS[force]+x}" ]]; then force_mode=1; else force_mode=0; fi
if [[ -n "${FLAGS[test7z]+x}" ]]; then test_7z=1; else test_7z=0; fi
if [[ -n "${FLAGS[yes]+x}" ]]; then skip_confirm=1; else skip_confirm=0; fi
if [[ -n "${FLAGS[keepraw]+x}" ]]; then KEEP_RAW=1; else KEEP_RAW=0; fi
if [[ -n "${FLAGS[pause]+x}" ]]; then PAUSE_ENABLED=1; else PAUSE_ENABLED=0; fi

get_required "-archive <file.7z.001>" "archive" "path.archive"
archive_input="$REPLY"
get_required "-path.7z <cartella_7zip>" "path.7z"
seven_zip_input="$REPLY"
get_required "-path.temp <cartella_estrazione>" "path.temp"
temp_input="$REPLY"
get_required "-vmdk <nome_o_percorso.vmdk>" "vmdk"
vmdk_input="$REPLY"
get_required "-path.qemu <cartella_qemu>" "path.qemu"
qemu_input="$REPLY"
get_required "-dest <dispositivo_blocco>" "dest"
dest_input="$REPLY"

invoke_phase 1 9 "phase1"
if (( EUID != 0 )); then
    die "$(msg err_admin_required)"
fi

invoke_phase 2 9 "phase2"
resolve_sevenzip "$seven_zip_input"
seven_zip="$RESOLVED_7Z"
printf '%s\n' "$(msg fmt_7z "$seven_zip")"
resolve_qemu "$qemu_input"
qemu_img="$RESOLVED_QEMU"
printf '%s\n' "$(msg fmt_qemu "$qemu_img")"

invoke_phase 3 9 "phase3"
resolve_archive "$archive_input"
first_volume="$ARCHIVE_VOLUME"
printf '%s\n' "$(msg fmt_archive "$first_volume")"
resolve_destination "$dest_input"
printf '%s\n' "$(msg fmt_dest "$DEST_DEV" "$DEST_MODEL" "$(format_gb2 "$DEST_SIZE")")"

temp_full="$(abs_path "$temp_input")"
if [[ -f "$temp_full" && ! -d "$temp_full" ]]; then
    die "$(msg err_temp_is_file "$temp_full")"
fi
if [[ -d "$temp_full" ]]; then
    mapfile -d '' -t existing_items < <(find "$temp_full" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
    if (( ${#existing_items[@]} > 0 && force_mode == 0 )); then
        names=""
        shown=0
        for item in "${existing_items[@]}"; do
            if (( shown >= 10 )); then
                names="$names, ..."
                break
            fi
            if [[ -n "$names" ]]; then
                names="$names, "
            fi
            names="$names$(basename "$item")"
            shown=$((shown + 1))
        done
        die "$(msg err_temp_not_empty "$temp_full" "${#existing_items[@]}" "$names")"
    fi
else
    if ! mkdir -p -- "$temp_full"; then
        die "$(msg err_temp_create "$temp_full")"
    fi
fi
temp_full="$(cd -- "$temp_full" 2>/dev/null && pwd -P)" || die "$(msg err_temp_create "$temp_input")"
temp_full="${temp_full%/}"
if [[ -z "$temp_full" || "$temp_full" == "/" ]]; then
    die "$(msg err_temp_root "$temp_full")"
fi
temp_src="$(findmnt -n -o SOURCE -T "$temp_full" 2>/dev/null | head -n1 || true)"
temp_src="${temp_src%%\[*}"
if [[ "$temp_src" == /dev/* ]]; then
    temp_src_real="$(readlink -f -- "$temp_src" 2>/dev/null || true)"
    temp_kname="$(basename "$temp_src_real")"
    if printf '%s\n' "$(disk_knames "$DEST_DEV")" | grep -qxF -- "$temp_kname"; then
        die "$(msg err_temp_same_disk "$DEST_DEV")"
    fi
fi

invoke_phase 4 9 "phase4"
if (( test_7z == 1 )); then
    print_cmd "$seven_zip" t "$first_volume"
    "$seven_zip" t "$first_volume"
    test_code=$?
    if (( test_code != 0 )); then
        die "$(msg err_7z_test_failed "$test_code" "$first_volume")"
    fi
else
    printf '%s\n' "${T[skip_7z_test]}"
fi

invoke_phase 5 9 "phase5" "$temp_full"
print_cmd "$seven_zip" x "$first_volume" "-o$temp_full" -aoa -y -bsp1
"$seven_zip" x "$first_volume" "-o$temp_full" -aoa -y -bsp1
extract_code=$?
if (( extract_code != 0 )); then
    die "$(msg err_7z_extract_failed "$extract_code")"
fi

invoke_phase 6 9 "phase6" "$vmdk_input"
resolve_vmdk "$vmdk_input" "$temp_full"
vmdk_path="$VMDK_PATH"
printf '%s\n' "$(msg fmt_vmdk "$vmdk_path")"

invoke_phase 7 9 "phase7"
print_cmd "$qemu_img" info --output=json "$vmdk_path"
info_out="$("$qemu_img" info --output=json "$vmdk_path" 2>&1)"
info_code=$?
if (( info_code != 0 )); then
    die "$(msg err_qemu_info_failed "$info_code" "$vmdk_path")"
fi
format_val="$(printf '%s\n' "$info_out" | sed -n 's/.*"format"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
if [[ -z "$format_val" ]]; then
    die "$(msg err_qemu_info_parse "missing format field")"
fi
if [[ "${format_val,,}" != "vmdk" ]]; then
    die "$(msg err_vmdk_bad_format "$vmdk_path" "$format_val")"
fi
size_val="$(printf '%s\n' "$info_out" | sed -n 's/.*"virtual-size"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n1)"
if [[ -z "$size_val" ]]; then
    die "$(msg err_qemu_info_nosize "$vmdk_path")"
fi
if [[ ! "$size_val" =~ ^[0-9]+$ ]]; then
    die "$(msg err_bad_virtual_size "$size_val")"
fi
size_val=$((10#$size_val))
if (( size_val <= 0 )); then
    die "$(msg err_bad_virtual_size "$size_val")"
fi
if (( size_val > DEST_SIZE )); then
    die "$(msg err_image_too_big "$(format_gb2 "$size_val")" "$DEST_DEV" "$(format_gb2 "$DEST_SIZE")")"
fi
avail_kb="$(df -Pk -- "$temp_full" 2>/dev/null | awk 'NR==2 {print $4}')"
if [[ "$avail_kb" =~ ^[0-9]+$ ]]; then
    avail_bytes=$((avail_kb * 1024))
    needed_bytes=$((size_val + 67108864))
    if (( avail_bytes < needed_bytes )); then
        die "$(msg err_no_space "$temp_full" "$(format_gb2 "$needed_bytes")" "$(format_gb2 "$avail_bytes")")"
    fi
else
    warn "$(msg warn_no_space_check "$temp_full")"
fi

printf '\n'
show_disk_list
printf '\n%s\n' "${T[summary_title]}"
printf '%s\n' "$(msg summary_archive "$first_volume")"
printf '%s\n' "$(msg summary_vmdk "$vmdk_path")"
printf '%s\n' "$(msg summary_raw_size "$(format_gb2 "$size_val")")"
printf '%s\n' "$(msg summary_dest "$DEST_DEV" "$DEST_MODEL")"
if (( skip_confirm == 0 )); then
    if ! ask_confirm "$(msg confirm_prompt "$DEST_DEV" "$DEST_DEV")"; then
        printf '%s\n' "${T[cancelled]}"
        final_pause
        exit 0
    fi
fi

invoke_phase 8 9 "phase8"
timestamp="$(date +%Y%m%d_%H%M%S)"
raw_base="$(basename "$vmdk_path")"
raw_base="${raw_base%.*}"
RAW_PATH="$temp_full/${raw_base}_${timestamp}.raw"
if [[ -e "$RAW_PATH" ]]; then
    die "$(msg err_raw_exists "$RAW_PATH")"
fi
print_cmd "$qemu_img" convert -p -f vmdk -O raw "$vmdk_path" "$RAW_PATH"
"$qemu_img" convert -p -f vmdk -O raw "$vmdk_path" "$RAW_PATH"
convert_code=$?
if (( convert_code != 0 )); then
    die "$(msg err_convert_failed "$convert_code")"
fi
if [[ ! -f "$RAW_PATH" ]]; then
    die "$(msg err_raw_not_created "$RAW_PATH")"
fi
raw_info_size="$(stat -c %s -- "$RAW_PATH" 2>/dev/null || printf '0')"
if [[ ! "$raw_info_size" =~ ^[0-9]+$ ]] || (( raw_info_size <= 0 )); then
    die "$(msg err_raw_empty "$RAW_PATH")"
fi
if (( raw_info_size > DEST_SIZE )); then
    die "$(msg err_raw_too_big "$(format_gb2 "$raw_info_size")" "$DEST_DEV" "$(format_gb2 "$DEST_SIZE")")"
fi
RAW_CONVERTED=1
printf '%s\n' "$(msg fmt_raw_created "$RAW_PATH" "$(format_gb2 "$raw_info_size")")"

invoke_phase 9 9 "phase9" "$DEST_DEV"
if disk_has_system_mount "$DEST_DEV"; then
    die "$(msg err_disk_system_after "$DEST_DEV")"
fi

# Refuse disks held by LVM/RAID/crypt devices: they must be deactivated first.
holder=""
kname_list="$(disk_knames "$DEST_DEV")"
while IFS= read -r name; do
    name="$(trim "$name")"
    [[ -n "$name" ]] || continue
    hdir="/sys/class/block/$name/holders"
    if [[ -d "$hdir" ]]; then
        for holder_path in "$hdir"/*; do
            if [[ -e "$holder_path" ]]; then
                holder="$(basename "$holder_path")"
                break 2
            fi
        done
    fi
done <<< "$kname_list"
if [[ -n "$holder" ]]; then
    die "$(msg err_device_in_use "$DEST_DEV" "$holder")"
fi

mount_targets=()
swap_devices=()
while read -r src mnt _rest; do
    dec_src="${src//\\040/ }"
    dec_mnt="${mnt//\\040/ }"
    [[ "$dec_src" == /dev/* ]] || continue
    src_real="$(readlink -f -- "$dec_src" 2>/dev/null || true)"
    src_kname="$(basename "$src_real")"
    if printf '%s\n' "$kname_list" | grep -qxF -- "$src_kname"; then
        mount_targets+=("$dec_mnt")
    fi
done < /proc/mounts
if command -v swapon >/dev/null 2>&1; then
    while IFS= read -r swap_src; do
        swap_src="$(trim "$swap_src")"
        [[ "$swap_src" == /dev/* ]] || continue
        swap_real="$(readlink -f -- "$swap_src" 2>/dev/null || true)"
        swap_kname="$(basename "$swap_real")"
        if printf '%s\n' "$kname_list" | grep -qxF -- "$swap_kname"; then
            swap_devices+=("$swap_src")
        fi
    done < <(swapon --show=NAME --noheadings 2>/dev/null || true)
fi

all_volumes=("${mount_targets[@]}" "${swap_devices[@]}")
if (( ${#all_volumes[@]} == 0 )); then
    warn "$(msg warn_no_volumes "$DEST_DEV")"
else
    volumes_text=""
    for vol in "${all_volumes[@]}"; do
        if [[ -n "$volumes_text" ]]; then
            volumes_text="$volumes_text, "
        fi
        volumes_text="$volumes_text$vol"
    done
    printf '%s\n' "$(msg fmt_volumes "$volumes_text")"
fi

for target in "${mount_targets[@]}"; do
    unmounted=0
    last_err=""
    for attempt in 1 2 3; do
        print_cmd umount "$target"
        last_err="$(umount -- "$target" 2>&1)"
        if (( $? == 0 )); then
            unmounted=1
            break
        fi
        sleep 0.5
    done
    if (( unmounted == 0 )); then
        die "$(msg err_unmount_volume "$target" "$last_err")"
    fi
done
for swap_dev in "${swap_devices[@]}"; do
    print_cmd swapoff "$swap_dev"
    swap_err="$(swapoff -- "$swap_dev" 2>&1)"
    if (( $? != 0 )); then
        die "$(msg err_swapoff_volume "$swap_dev" "$swap_err")"
    fi
done

print_cmd "$qemu_img" convert -p -n -f raw -O raw "$RAW_PATH" "$DEST_DEV"
"$qemu_img" convert -p -n -f raw -O raw "$RAW_PATH" "$DEST_DEV"
write_code=$?
if (( write_code != 0 )); then
    die "$(msg err_write_physical_failed "$DEST_DEV" "$write_code")"
fi
WRITE_DONE=1

if (( KEEP_RAW == 0 )); then
    rm_err="$(rm -f -- "$RAW_PATH" 2>&1)"
    if (( $? != 0 )); then
        warn "$(msg warn_remove_raw "$RAW_PATH" "$rm_err")"
    fi
fi

printf '\n%s\n' "$(msg success "$DEST_DEV")"
printf '%s\n' "$(msg success_note1 "$DEST_DEV")"
printf '%s\n' "${T[success_note2]}"
if (( KEEP_RAW == 1 )); then
    printf '%s\n' "$(msg raw_kept "$RAW_PATH")"
fi
final_pause
exit 0
