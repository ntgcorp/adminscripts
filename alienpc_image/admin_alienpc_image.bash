#!/usr/bin/env bash
# admin_alienpc_image.bash
# Linux version of admin_alienpc_image.ps1:
# creates a maximum-compression multivolume 7z archive of a folder using the
# official 7-Zip command line tool (7zz, or 7z/7za from p7zip).
#
# The script is self-contained (bash + coreutils + findutils + awk + 7-Zip).
# Every external command is printed before it is executed so it can be
# repeated manually.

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
    T[usage]=$'Uso: admin_alienpc_image.bash -path.7z <cartella_7zip> -folder <cartella_sorgente> -gb <dimensione_volume> [-out <cartella>]\n\nParametri:\n  -path.7z <percorso>   Cartella che contiene 7zz/7z/7za ufficiale di 7-Zip\n                        (oppure percorso completo dell\047eseguibile).\n  -folder <cartella>    Cartella sorgente da archiviare.\n  -gb <numero>          Dimensione di ogni volume in GB (es. 4 oppure 4.5).\n  -out <cartella>       Cartella di destinazione dei volumi (default: cartella\n                        padre di -folder).\n  -help                 Mostra questa guida.\n\nEsempio:\n  admin_alienpc_image.bash -path.7z "/usr/lib/p7zip" -folder "/data/alienpc" -gb 4'
    T[error_prefix]='ERRORE: %s'
    T[phase_label]='Fase'
    T[cmd_echo]='      Eseguo: %s'
    T[phase1]='Verifica installazione 7-Zip ufficiale...'
    T[phase2]='Controllo cartella sorgente e destinazione...'
    T[phase3]='Creazione archivio 7z multivolume (compressione massima, volumi da %s GB)...'
    T[phase4]='Verifica integrita'"'"' archivio (7z t)...'
    T[err_unrecognized_arg]='Argomento non riconosciuto: %s'
    T[err_missing_value]="Valore mancante per l'opzione -%s"
    T[err_empty_value]='Valore vuoto per %s'
    T[err_missing_param]='Parametro obbligatorio mancante: %s'
    T[err_7zip_path_invalid]='Percorso di 7-Zip non valido.'
    T[err_7zip_not_7z]="Il file indicato non e' un eseguibile 7-Zip (7zz/7z/7za): %s"
    T[err_7zip_not_found_in]='Eseguibile 7-Zip (7zz/7z/7za) non trovato in: %s'
    T[err_7zip_exe_missing]='Eseguibile 7-Zip non trovato o non eseguibile: %s'
    T[err_7zip_invalid]='7-Zip non valido o non funzionante: %s (codice %s)'
    T[err_folder_not_found]='Cartella sorgente non trovata: %s'
    T[err_folder_root]="Non e' possibile archiviare la radice del filesystem: %s"
    T[err_source_name]='Nome cartella sorgente non valido: %s'
    T[err_out_is_file]='La destinazione -out e'"'"' un file, non una cartella: %s'
    T[err_out_create]='Impossibile creare la cartella di output: %s'
    T[err_out_inside_source]="La cartella di output non puo' essere uguale o interna alla cartella sorgente: %s"
    T[err_gb_nonnumeric]='Valore non numerico per -gb: %s'
    T[err_gb_positive]='Il valore di -gb deve essere un numero positivo (GB).'
    T[err_gb_too_small]="Il valore di -gb e' troppo piccolo."
    T[err_archive_exists]="L'archivio esiste gia': %s"
    T[err_7z_create_failed]="7-Zip ha terminato con codice %s durante la creazione dell'archivio."
    T[err_first_volume_missing]='Primo volume non trovato dopo la creazione: %s'
    T[err_7z_test_failed]='Verifica 7z t fallita (codice %s) su: %s'
    T[fmt_7z_found]='      7-Zip trovato: %s'
    T[fmt_output]='      Output: %s.001'
    T[success_title]='Backup completato con successo.'
    T[summary_first]='  Primo volume : %s'
    T[summary_count]='  Volumi       : %s'
    T[summary_size]='  Dimensione   : %s GB'
else
    T[usage]=$'Usage: admin_alienpc_image.bash -path.7z <7zip_folder> -folder <source_folder> -gb <volume_size> [-out <folder>]\n\nParameters:\n  -path.7z <path>      Folder containing the official 7-Zip 7zz/7z/7za binary\n                       (or full path to the binary).\n  -folder <folder>     Source folder to archive.\n  -gb <number>         Size of each volume in GB (e.g. 4 or 4.5).\n  -out <folder>        Destination folder for the volumes (default: parent\n                       folder of -folder).\n  -help                Shows this help.\n\nExample:\n  admin_alienpc_image.bash -path.7z "/usr/lib/p7zip" -folder "/data/alienpc" -gb 4'
    T[error_prefix]='ERROR: %s'
    T[phase_label]='Phase'
    T[cmd_echo]='      Running: %s'
    T[phase1]='Checking official 7-Zip installation...'
    T[phase2]='Checking source folder and destination...'
    T[phase3]='Creating multivolume 7z archive (maximum compression, %s GB volumes)...'
    T[phase4]='Verifying archive integrity (7z t)...'
    T[err_unrecognized_arg]='Unrecognized argument: %s'
    T[err_missing_value]='Missing value for option -%s'
    T[err_empty_value]='Empty value for %s'
    T[err_missing_param]='Missing required parameter: %s'
    T[err_7zip_path_invalid]='Invalid 7-Zip path.'
    T[err_7zip_not_7z]='The specified file is not a 7-Zip executable (7zz/7z/7za): %s'
    T[err_7zip_not_found_in]='7-Zip executable (7zz/7z/7za) not found in: %s'
    T[err_7zip_exe_missing]='7-Zip executable not found or not executable: %s'
    T[err_7zip_invalid]='7-Zip is not valid or not working: %s (code %s)'
    T[err_folder_not_found]='Source folder not found: %s'
    T[err_folder_root]='Cannot archive the filesystem root: %s'
    T[err_source_name]='Invalid source folder name: %s'
    T[err_out_is_file]='Destination -out is a file, not a folder: %s'
    T[err_out_create]='Unable to create output folder: %s'
    T[err_out_inside_source]='Output folder cannot be equal to or inside the source folder: %s'
    T[err_gb_nonnumeric]='Non-numeric value for -gb: %s'
    T[err_gb_positive]='The value of -gb must be a positive number (GB).'
    T[err_gb_too_small]='The value of -gb is too small.'
    T[err_archive_exists]='Archive already exists: %s'
    T[err_7z_create_failed]='7-Zip exited with code %s while creating the archive.'
    T[err_first_volume_missing]='First volume not found after creation: %s'
    T[err_7z_test_failed]='7z t verification failed (code %s) on: %s'
    T[fmt_7z_found]='      7-Zip found: %s'
    T[fmt_output]='      Output: %s.001'
    T[success_title]='Backup completed successfully.'
    T[summary_first]='  First volume : %s'
    T[summary_count]='  Volumes      : %s'
    T[summary_size]='  Size         : %s GB'
fi

msg() {
    local key="$1"
    shift
    local fmt="${T[$key]:-$key}"
    # shellcheck disable=SC2059
    printf "$fmt" "$@"
}

die() {
    printf '%s\n' "$(msg error_prefix "$1")" >&2
    exit 1
}

trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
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

trim_ws_with_comma() {
    local s="$1"
    s="$(trim "$s")"
    s="${s//,/\.}"
    printf '%s' "$s"
}

gb_bytes_from_number() {
    awk -v g="$1" 'BEGIN { printf "%.0f", g * 1073741824 }'
}

format_gb2() {
    awk -v b="$1" 'BEGIN { printf "%.2f", b / 1073741824 }'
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
            help|h|\?)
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

get_optional() {
    local name v
    REPLY=""
    for name in "$@"; do
        if [[ -n "${OPT[$name]+x}" ]]; then
            v="$(trim "${OPT[$name]}")"
            if [[ -n "$v" ]]; then
                REPLY="$v"
                return 0
            fi
        fi
    done
    return 0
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

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
parse_args "$@"

if [[ -n "${FLAGS[help]+x}" || -n "${FLAGS[h]+x}" || -n "${FLAGS[?]+x}" ]]; then
    printf '%s\n' "${T[usage]}"
    exit 0
fi

get_required "-path.7z <cartella_7zip>" "path.7z"
seven_zip_input="$REPLY"
get_required "-folder <cartella_sorgente>" "folder" "path.folder"
folder_input="$REPLY"
get_required "-gb <dimensione_volume_in_GB>" "gb"
gb_input="$REPLY"

gb_number="$(trim_ws_with_comma "$gb_input")"
if [[ ! "$gb_number" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    die "$(msg err_gb_nonnumeric "$gb_input")"
fi
if awk -v g="$gb_number" 'BEGIN { exit !(g + 0 <= 0) }'; then
    die "$(msg err_gb_positive)"
fi
gb_bytes="$(gb_bytes_from_number "$gb_number")"
if [[ ! "$gb_bytes" =~ ^[0-9]+$ ]]; then
    die "$(msg err_gb_nonnumeric "$gb_input")"
fi
if (( gb_bytes < 512 )); then
    die "$(msg err_gb_too_small)"
fi
gb_text="$(awk -v g="$gb_number" 'BEGIN { printf "%.6g", g }')"

invoke_phase() {
    local num="$1"
    local total="$2"
    local key="$3"
    shift 3
    printf '[%s %s/%s] %s\n' "${T[phase_label]}" "$num" "$total" "$(msg "$key" "$@")"
}

invoke_phase 1 4 "phase1"
resolve_sevenzip "$seven_zip_input"
seven_zip="$RESOLVED_7Z"
printf '%s\n' "$(msg fmt_7z_found "$seven_zip")"

invoke_phase 2 4 "phase2"
if [[ ! -d "$folder_input" ]]; then
    die "$(msg err_folder_not_found "$folder_input")"
fi
source_full="$(cd -- "$folder_input" 2>/dev/null && pwd -P)" || die "$(msg err_folder_not_found "$folder_input")"
source_full="${source_full%/}"
if [[ -z "$source_full" || "$source_full" == "/" ]]; then
    die "$(msg err_folder_root "$source_full")"
fi
leaf="$(basename "$source_full")"
if [[ -z "$(trim "$leaf")" || "$leaf" == "/" ]]; then
    die "$(msg err_source_name "$source_full")"
fi

get_optional "out" "path.out"
out_input="$REPLY"
if [[ -z "$out_input" ]]; then
    out_full="$(dirname "$source_full")"
else
    if [[ -f "$out_input" && ! -d "$out_input" ]]; then
        die "$(msg err_out_is_file "$out_input")"
    fi
    if [[ ! -d "$out_input" ]]; then
        if ! mkdir -p -- "$out_input"; then
            die "$(msg err_out_create "$out_input")"
        fi
    fi
    out_full="$(cd -- "$out_input" 2>/dev/null && pwd -P)" || die "$(msg err_out_create "$out_input")"
fi
out_full="${out_full%/}"
if [[ "$out_full" == "$source_full" || "$out_full" == "$source_full"/* ]]; then
    die "$(msg err_out_inside_source "$out_full")"
fi

timestamp="$(date +%Y%m%d_%H%M%S)"
archive_path="$out_full/${leaf}_${timestamp}.7z"
if [[ -e "$archive_path" || -e "${archive_path}.001" ]]; then
    die "$(msg err_archive_exists "$archive_path")"
fi

invoke_phase 3 4 "phase3" "$gb_text"
printf '%s\n' "$(msg fmt_output "$archive_path")"
seven_zip_args=(
    a
    -t7z
    -mx=9
    -m0=lzma2:d=256m:fb=273
    -ms=on
    -mmt=on
    "-v${gb_bytes}b"
    -bsp1
    "$archive_path"
    "$leaf"
)
pushd "$(dirname "$source_full")" >/dev/null || die "$(msg err_folder_not_found "$(dirname "$source_full")")"
print_cmd "$seven_zip" "${seven_zip_args[@]}"
"$seven_zip" "${seven_zip_args[@]}"
exit_code=$?
popd >/dev/null || true
if (( exit_code != 0 )); then
    die "$(msg err_7z_create_failed "$exit_code")"
fi

first_volume="${archive_path}.001"
if [[ ! -f "$first_volume" ]]; then
    die "$(msg err_first_volume_missing "$first_volume")"
fi

invoke_phase 4 4 "phase4"
print_cmd "$seven_zip" t "$first_volume"
"$seven_zip" t "$first_volume"
test_code=$?
if (( test_code != 0 )); then
    die "$(msg err_7z_test_failed "$test_code" "$first_volume")"
fi

shopt -s nullglob
volume_files=("$out_full/${leaf}_${timestamp}.7z."[0-9][0-9][0-9])
shopt -u nullglob
total_bytes=0
for volume_file in "${volume_files[@]}"; do
    size="$(stat -c %s -- "$volume_file" 2>/dev/null || printf '0')"
    total_bytes=$((total_bytes + size))
done

printf '\n%s\n' "${T[success_title]}"
printf '%s\n' "$(msg summary_first "$first_volume")"
printf '%s\n' "$(msg summary_count "${#volume_files[@]}")"
printf '%s\n' "$(msg summary_size "$(format_gb2 "$total_bytes")")"
exit 0
