@echo off
setlocal EnableDelayedExpansion
:: =============================================================================
:: SCRIPT DI RIPRISTINO IMMAGINE DISCO AUTOMATICO PER WINDOWS / WINDOWS PE (CMD)
:: Compatibile con admin_disk_image.sh v1.5+ (zstd / gzip / raw, singolo e -split)
:: Versione: 2.0
:: =============================================================================
chcp 65001 >nul

:: Generazione dinamica del carattere ESC per colori ANSI su Windows 10/11 e WinPE
for /f %%a in ('echo prompt $E^| cmd') do set "ESC=%%a"
set "RED=%ESC%[31m"
set "GREEN=%ESC%[32m"
set "YELLOW=%ESC%[33m"
set "BLUE=%ESC%[34m"
set "CYAN=%ESC%[36m"
set "NC=%ESC%[0m"

set "SKIP_VERIFY=0"
set "AUTO_YES=0"
set "SOURCE_IMAGE="
set "TARGET_DRIVE="

echo %BLUE%=============================================================================%NC%
echo %CYAN%ℹ️  Avvio script %~nx0 v2.0%NC%
echo %BLUE%=============================================================================%NC%

:: =============================================================================
:: FASE 1: Parsing opzioni e controllo dei parametri obbligatori
:: =============================================================================
echo %CYAN%ℹ️  Fase 1: Controllo dei parametri e analisi tipo backup...%NC%

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="--help" goto :usage
if /i "%~1"=="/?" goto :usage
if /i "%~1"=="-skip-verify" (
    set "SKIP_VERIFY=1"
    shift
    goto :parse_args
)
if /i "%~1"=="/skip-verify" (
    set "SKIP_VERIFY=1"
    shift
    goto :parse_args
)
if /i "%~1"=="-y" (
    set "AUTO_YES=1"
    shift
    goto :parse_args
)
if /i "%~1"=="/y" (
    set "AUTO_YES=1"
    shift
    goto :parse_args
)

if not defined SOURCE_IMAGE (
    set "SOURCE_IMAGE=%~1"
    shift
    goto :parse_args
)
if not defined TARGET_DRIVE (
    set "TARGET_DRIVE=%~1"
    shift
    goto :parse_args
)

echo %RED%❌ ERRORE: Parametro extra non riconosciuto: %~1%NC%
goto :usage

:args_done
if not defined SOURCE_IMAGE goto :usage
if not defined TARGET_DRIVE goto :usage

:: Normalizza eventuale lettera di unità passata come "E:" in "\\.\E:"
if "!TARGET_DRIVE:~1,1!"==":" if "!TARGET_DRIVE:~2!"=="" (
    set "TARGET_DRIVE=\\.\!TARGET_DRIVE!"
)

if not exist "%SOURCE_IMAGE%" (
    echo %RED%❌ ERRORE: Il file sorgente non esiste: "%SOURCE_IMAGE%"%NC%
    exit /b 1
)

for %%F in ("%SOURCE_IMAGE%") do (
    set "BACKUP_DIR=%%~dpF"
    set "INPUT_NAME=%%~nxF"
    set "INPUT_BASE=%%~nF"
    set "INPUT_EXT=%%~xF"
)
:: Rimuove eventuale backslash finale da BACKUP_DIR
if "!BACKUP_DIR:~-1!"=="\" set "BACKUP_DIR=!BACKUP_DIR:~0,-1!"

:: Rilevamento modalità backup: SPLITTATO (_000.txt) vs FILE SINGOLO
set "IS_SPLIT=0"
set "MANIFEST_FILE="
set "FIRST_CHUNK="

if /i "!INPUT_NAME:~-8!"=="_000.txt" (
    set "IS_SPLIT=1"
    set "MANIFEST_FILE=%BACKUP_DIR%\%INPUT_NAME%"
) else (
    :: Controlla se l'utente ha passato un chunk (es. nome_001.img.zst) con _000.txt nella stessa cartella
    set "TEST_STEM=!INPUT_NAME!"
    if /i "!TEST_STEM:~-8!"==".img.zst" set "TEST_STEM=!TEST_STEM:~0,-8!"
    if /i "!TEST_STEM:~-7!"==".img.gz"  set "TEST_STEM=!TEST_STEM:~0,-7!"
    if /i "!TEST_STEM:~-4!"==".zst"     set "TEST_STEM=!TEST_STEM:~0,-4!"
    if /i "!TEST_STEM:~-3!"==".gz"      set "TEST_STEM=!TEST_STEM:~0,-3!"
    if /i "!TEST_STEM:~-4!"==".img"     set "TEST_STEM=!TEST_STEM:~0,-4!"
    if /i "!TEST_STEM:~-4!"==".raw"     set "TEST_STEM=!TEST_STEM:~0,-4!"

    if "!TEST_STEM:~-4,1!"=="_" (
        set "CANDIDATE_MANIFEST=%BACKUP_DIR%\!TEST_STEM:~0,-4!_000.txt"
        if exist "!CANDIDATE_MANIFEST!" (
            set "IS_SPLIT=1"
            set "MANIFEST_FILE=!CANDIDATE_MANIFEST!"
            echo %YELLOW%⚠️  Rilevato chunk di un backup splittato: uso manifest "!MANIFEST_FILE!"%NC%
        )
    )
)

set "CHUNK_COUNT=0"
if "!IS_SPLIT!"=="1" (
    for /f "usebackq tokens=1*" %%A in ("!MANIFEST_FILE!") do (
        set "C_NAME=%%B"
        if "!C_NAME:~0,1!"=="*" set "C_NAME=!C_NAME:~1!"
        if not defined FIRST_CHUNK set "FIRST_CHUNK=%BACKUP_DIR%\!C_NAME!"
        set /a CHUNK_COUNT+=1
    )
    if !CHUNK_COUNT! equ 0 (
        echo %RED%❌ ERRORE: Il manifest "!MANIFEST_FILE!" è vuoto o non valido.%NC%
        exit /b 1
    )
) else (
    set "FIRST_CHUNK=%BACKUP_DIR%\%INPUT_NAME%"
)

:: Determina tipo di compressione dall'estensione del primo file
set "COMP_TYPE=raw"
if /i "!FIRST_CHUNK:~-4!"==".zst" set "COMP_TYPE=zstd"
if /i "!FIRST_CHUNK:~-3!"==".gz"  set "COMP_TYPE=gzip"

echo %GREEN%✅ Parametri accettati:%NC%
if "!IS_SPLIT!"=="1" (
    echo   -^> Modalità Backup     : SPLITTATO (!CHUNK_COUNT! chunk da !MANIFEST_FILE!)
) else (
    echo   -^> Modalità Backup     : FILE SINGOLO (!FIRST_CHUNK!)
)
echo   -^> Formato Compressione: !COMP_TYPE!
echo   -^> Disco Destinazione  : !TARGET_DRIVE!
goto :phase2

:usage
echo %RED%❌ ERRORE: Parametri mancanti o non corretti.%NC%
echo %YELLOW%Uso: %~nx0 [-skip-verify] [-y] ^<file_immagine_o_000.txt^> ^<disco_destinazione^>%NC%
echo.
echo %YELLOW%Esempi:%NC%
echo   %~nx0 E:\Backups\server_20261214.img.zst \\.\PhysicalDrive0
echo   %~nx0 E:\Backups\server_20261214_000.txt \\.\PhysicalDrive0
exit /b 1

:: =============================================================================
:: FASE 2: Verifica dei prerequisiti di sistema
:: =============================================================================
:phase2
echo %CYAN%ℹ️  Fase 2: Verifica dei prerequisiti di sistema...%NC%

set "LOGDIR=C:\Log"
if not exist "%LOGDIR%" mkdir "%LOGDIR%" 2>nul
set "LOGFILE=%LOGDIR%\restore_image.log"

:: 2.1 Rilevamento dd.exe
where dd.exe >nul 2>nul
if errorlevel 1 (
    if not exist "%~dp0dd.exe" (
        echo %RED%❌ ERRORE: dd.exe non trovato nel PATH né in "%~dp0".%NC%
        exit /b 1
    )
    set "DD_BIN=%~dp0dd.exe"
) else (
    set "DD_BIN=dd.exe"
)

:: 2.2 Rilevamento decompressore necessario (zstd.exe o gzip.exe)
set "DECOMP_BIN="
if "!COMP_TYPE!"=="zstd" (
    where zstd.exe >nul 2>nul
    if errorlevel 1 (
        if not exist "%~dp0zstd.exe" (
            echo %RED%❌ ERRORE: Backup compresso con Zstandard, ma zstd.exe non trovato nel PATH né in "%~dp0".%NC%
            exit /b 1
        )
        set "DECOMP_BIN=%~dp0zstd.exe"
    ) else (
        set "DECOMP_BIN=zstd.exe"
    )
    echo %GREEN%✅ Strumenti dd.exe e zstd.exe pronti.%NC%
) else if "!COMP_TYPE!"=="gzip" (
    where gzip.exe >nul 2>nul
    if errorlevel 1 (
        if not exist "%~dp0gzip.exe" (
            echo %RED%❌ ERRORE: Backup compresso con Gzip, ma gzip.exe non trovato nel PATH né in "%~dp0".%NC%
            exit /b 1
        )
        set "DECOMP_BIN=%~dp0gzip.exe"
    ) else (
        set "DECOMP_BIN=gzip.exe"
    )
    echo %GREEN%✅ Strumenti dd.exe e gzip.exe pronti.%NC%
) else (
    echo %GREEN%✅ Strumento dd.exe pronto (immagine raw non compressa).%NC%
)

:: =============================================================================
:: FASE 3: Verifica integrità checksum SHA-256 (solo se backup splittato)
:: =============================================================================
echo %CYAN%ℹ️  Fase 3: Verifica integrità backup...%NC%

if "!IS_SPLIT!"=="0" (
    echo   Backup a file singolo: nessun manifest _000.txt da verificare.
    goto :phase4
)

if "!SKIP_VERIFY!"=="1" (
    echo %YELLOW%⚠️  Verifica checksum SHA-256 saltata su richiesta (-skip-verify).%NC%
    goto :phase4
)

:: Verifica disponibilità sha256sum.exe o certutil.exe (nativo Windows/WinPE)
set "HASHER_MODE="
where sha256sum.exe >nul 2>nul
if not errorlevel 1 (
    set "HASHER_MODE=sha256sum"
    set "SHA_BIN=sha256sum.exe"
) else if exist "%~dp0sha256sum.exe" (
    set "HASHER_MODE=sha256sum"
    set "SHA_BIN=%~dp0sha256sum.exe"
) else (
    where certutil.exe >nul 2>nul
    if not errorlevel 1 (
        set "HASHER_MODE=certutil"
    ) else (
        echo %YELLOW%⚠️  Né sha256sum.exe né certutil.exe disponibili in questo ambiente WinPE: verifica saltata.%NC%
        goto :phase4
    )
)

echo   Controllo impronte SHA-256 (!HASHER_MODE!) su !CHUNK_COUNT! file...
set "VERIFY_FAILED=0"

for /f "usebackq tokens=1*" %%A in ("!MANIFEST_FILE!") do (
    set "EXP_HASH=%%A"
    set "CHK_FILE=%%B"
    if "!CHK_FILE:~0,1!"=="*" set "CHK_FILE=!CHK_FILE:~1!"
    set "CHK_PATH=%BACKUP_DIR%\!CHK_FILE!"

    if not exist "!CHK_PATH!" (
        echo %RED%  ❌ MANCANTE: !CHK_FILE!%NC%
        set "VERIFY_FAILED=1"
    ) else (
        set "ACT_HASH="
        if "!HASHER_MODE!"=="sha256sum" (
            for /f "tokens=1" %%H in ('"!SHA_BIN!" "!CHK_PATH!"') do set "ACT_HASH=%%H"
        ) else (
            for /f "skip=1 delims=" %%H in ('certutil.exe -hashfile "!CHK_PATH!" SHA256') do (
                if not defined ACT_HASH set "ACT_HASH=%%H"
            )
            set "ACT_HASH=!ACT_HASH: =!"
        )

        if /i "!ACT_HASH!"=="!EXP_HASH!" (
            echo %GREEN%  ✅ OK: !CHK_FILE!%NC%
        ) else (
            echo %RED%  ❌ CORROTTO: !CHK_FILE! (atteso: !EXP_HASH!, rilevato: !ACT_HASH!)%NC%
            set "VERIFY_FAILED=1"
        )
    )
)

if "!VERIFY_FAILED!"=="1" (
    echo %RED%❌ ERRORE CRITICO: Verifica checksum fallita! Ripristino annullato prima di toccare %TARGET_DRIVE%.%NC%
    exit /b 1
)
echo %GREEN%✅ Tutti i !CHUNK_COUNT! file hanno superato la verifica SHA-256.%NC%

:: =============================================================================
:: FASE 4: Richiesta conferma distruttiva
:: =============================================================================
:phase4
echo %CYAN%ℹ️  Fase 4: Richiesta conferma distruttiva...%NC%
echo %RED%⚠️⚠️⚠️  ATTENZIONE! IL RIPRISTINO SOVRASCRIVERÀ TOTALMENTE LA DESTINAZIONE: %TARGET_DRIVE% ⚠️⚠️⚠️%NC%
echo %YELLOW%Tutti i dati attualmente presenti su %TARGET_DRIVE% andranno permanentemente PERSI.%NC%
echo.

if "!AUTO_YES!"=="0" (
    set /p "CONFIRM=Sei assolutamente sicuro di voler procedere? (Scrivi 'SI' in maiuscolo per confermare): "
    if not "!CONFIRM!"=="SI" (
        echo %YELLOW%⚠️  Operazione annullata dall'utente.%NC%
        exit /b 0
    )
    echo %GREEN%✅ Conferma ricevuta. Inizio procedure di ripristino.%NC%
) else (
    echo %YELLOW%⚠️  Conferma automatica attiva (-y). Procedo senza prompt.%NC%
)

:: =============================================================================
:: FASE 5: Esecuzione del ripristino d'immagine
:: =============================================================================
echo %CYAN%ℹ️  Fase 5: Esecuzione del ripristino d'immagine...%NC%
echo --- Inizio Ripristino Automatico Windows: %date% %time% --- >> "%LOGFILE%"
if "!IS_SPLIT!"=="1" (
    echo Sorgente Manifest: !MANIFEST_FILE! (!CHUNK_COUNT! chunk, !COMP_TYPE!) >> "%LOGFILE%"
) else (
    echo Sorgente Immagine: !FIRST_CHUNK! (!COMP_TYPE!) >> "%LOGFILE%"
)
echo Destinazione Blocco: %TARGET_DRIVE% >> "%LOGFILE%"

echo %YELLOW%⚠️  OPERAZIONE IN CORSO: Decompressione e scrittura sul disco...%NC%
echo %YELLOW%Attendere il completamento senza chiudere la finestra e senza scollegare i dispositivi...%NC%

if "!IS_SPLIT!"=="1" (
    if "!COMP_TYPE!"=="raw" (
        (for /f "usebackq tokens=1*" %%A in ("!MANIFEST_FILE!") do @type "%BACKUP_DIR%\%%B") | "%DD_BIN%" of=%TARGET_DRIVE% bs=64k --progress 2>> "%LOGFILE%"
    ) else (
        (for /f "usebackq tokens=1*" %%A in ("!MANIFEST_FILE!") do @type "%BACKUP_DIR%\%%B") | "!DECOMP_BIN!" -dc 2>> "%LOGFILE%" | "%DD_BIN%" of=%TARGET_DRIVE% bs=64k --progress 2>> "%LOGFILE%"
    )
) else (
    if "!COMP_TYPE!"=="raw" (
        "%DD_BIN%" if="!FIRST_CHUNK!" of=%TARGET_DRIVE% bs=64k --progress 2>> "%LOGFILE%"
    ) else (
        "!DECOMP_BIN!" -dc "!FIRST_CHUNK!" 2>> "%LOGFILE%" | "%DD_BIN%" of=%TARGET_DRIVE% bs=64k --progress 2>> "%LOGFILE%"
    )
)

set "EXIT_CODE=%errorlevel%"

:: =============================================================================
:: FASE 6: Elaborazione dei risultati
:: =============================================================================
echo %CYAN%ℹ️  Fase 6: Elaborazione dei risultati...%NC%
echo %BLUE%=============================================================================%NC%
if %EXIT_CODE% equ 0 (
    echo %GREEN%✅ OPERAZIONE COMPLETATA: Il ripristino dell'immagine è terminato CORRETTAMENTE.%NC%
    echo %GREEN%✅ Il disco %TARGET_DRIVE% è stato ripristinato.%NC%
    echo --- Fine Ripristino CORRETTO: %date% %time% --- >> "%LOGFILE%"
    echo %BLUE%=============================================================================%NC%
    exit /b 0
) else (
    echo %RED%❌ OPERAZIONE FALLITA: Il processo ha riscontrato un errore (Codice: %EXIT_CODE%).%NC%
    echo %RED%Controlla il file di log per maggiori dettagli: %LOGFILE%%NC%
    echo --- Fine Ripristino FALLITO: %date% %time% --- >> "%LOGFILE%"
    echo %BLUE%=============================================================================%NC%
    exit /b 1
)