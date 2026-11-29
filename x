#!/bin/bash
# x - Esegue uno script cercandolo per nome nelle cartelle note (Linux version)
# Uso: x scriptname [parametri...]
# VERSIONE 20261129 - Cerca in ${HOME}/Scripts (prima) e ${HOME}/.local/bin (ultima)
# ============================================================================

set -e

# --- Array scriptsnames: nomi file riconosciuti (case-insensitive) ---
#     Con estensione (es. pyn) o senza (es. pyt): senza estensione,
#     se il nome esatto non esiste, si prova fallback .sh/.py/.bin
declare -a SCRIPTNAMES=(
    "pyn"
    "pyt"
)

# --- Array folders: cartelle dove cercare, in ordine di priorita' (vince la prima) ---
declare -a FOLDERS=(
    "${HOME}/Scripts"
    "${HOME}/.local/bin"
)

# Comando speciale 's': esegue il comando successivo SOLO da ${HOME}/Scripts ---
if [[ "$1" == "s" ]]; then
    if [[ -z "$2" ]]; then
        echo "[ERRORE] 's' richiede un comando come secondo parametro."
        exit 1
    fi
    SCRIPTNAME="$2"
    shift 2
    PARAMS=("$@")
    
    FOUND_SCRIPT="${HOME}/Scripts/${SCRIPTNAME}"
    if [[ ! -f "$FOUND_SCRIPT" ]]; then
        for ext in sh py bin; do
            if [[ ! -f "$FOUND_SCRIPT" ]] && [[ -f "${HOME}/Scripts/${SCRIPTNAME}.${ext}" ]]; then
                FOUND_SCRIPT="${HOME}/Scripts/${SCRIPTNAME}.${ext}"
            fi
        done
    fi
    if [[ ! -f "$FOUND_SCRIPT" ]]; then
        echo "[ERRORE] script \"${SCRIPTNAME}\" non trovato in ${HOME}/Scripts"
        exit 1
    fi
    exec "$FOUND_SCRIPT" "${PARAMS[@]}"
fi

if [[ -z "$1" ]]; then
    show_help
    exit 1
fi

SCRIPTNAME="$1"
shift
PARAMS=("$@")

# --- 1. scriptname deve stare in tabella scriptsnames ---
FOUND_IN_TABLE=0
for name in "${SCRIPTNAMES[@]}"; do
    if [[ "${name,,}" == "${SCRIPTNAME,,}" ]]; then
        FOUND_IN_TABLE=1
        break
    fi
done

if [[ $FOUND_IN_TABLE -eq 0 ]]; then
    echo "[ERRORE] scriptname \"${SCRIPTNAME}\" non presente in tabella scriptsnames."
    echo
    echo "Script riconosciuti:"
    for name in "${SCRIPTNAMES[@]}"; do
        echo "  - ${name}"
    done
    exit 1
fi

# --- 2. cerca nelle cartelle (vince la prima che contiene lo script) ---
FOUND_SCRIPT=""
for folder in "${FOLDERS[@]}"; do
    if [[ -f "${folder}/${SCRIPTNAME}" ]]; then
        FOUND_SCRIPT="${folder}/${SCRIPTNAME}"
        break
    fi
done

# --- 2b. nome senza estensione e non trovato esatto: fallback .sh/.py/.bin ---
if [[ -z "$FOUND_SCRIPT" ]]; then
    # Se ha già un'estensione, non fare fallback
    if [[ "$SCRIPTNAME" == *.* ]]; then
        show_not_found
        exit 1
    fi
    for ext in sh py bin; do
        for folder in "${FOLDERS[@]}"; do
            if [[ -f "${folder}/${SCRIPTNAME}.${ext}" ]]; then
                FOUND_SCRIPT="${folder}/${SCRIPTNAME}.${ext}"
                break 2
            fi
        done
    fi
fi

if [[ -z "$FOUND_SCRIPT" ]]; then
    show_not_found
    exit 1
fi

# --- Esegui ---
# Se e' un eseguibile binario va lanciato diretto
if [[ "$FOUND_SCRIPT" == *.bin ]] || file "$FOUND_SCRIPT" | grep -q "executable"; then
    echo "CLI: \"$FOUND_SCRIPT\" ${PARAMS[*]}"
    exec "$FOUND_SCRIPT" "${PARAMS[@]}"
else
    echo "CLI: \"$FOUND_SCRIPT\" ${PARAMS[*]}"
    exec "$FOUND_SCRIPT" "${PARAMS[@]}"
fi

# ============================================================================
# Funzioni helper
# ============================================================================
show_help() {
    echo "Uso: x scriptname [parametri...]"
    echo "Esegue scriptname cercandolo nelle cartelle note, solo se in tabella scriptsnames."
    echo
    echo "Comando speciale: x s comando [parametri...]"
    echo "  Esegue 'comando' cercandolo SOLO in \${HOME}/Scripts (con fallback .sh/.py/.bin)"
    echo "  e passa i parametri successivi. Non usa la tabella scriptsnames ne' le cartelle FOLDERS."
    echo
    echo "Cartelle (per uso senza 's'):"
    for folder in "${FOLDERS[@]}"; do
        echo "  - ${folder}"
    done
    echo
    echo "Script riconosciuti (tabella scriptsnames):"
    for name in "${SCRIPTNAMES[@]}"; do
        echo "  - ${name}"
    done
}

show_not_found() {
    echo "[ERRORE] script \"${SCRIPTNAME}\" non trovato in nessuna cartella."
    echo
    echo "Cartelle cercate:"
    for folder in "${FOLDERS[@]}"; do
        echo "  - ${folder}"
    done
}