@echo off
setlocal EnableDelayedExpansion
:: =============================================================================
:: admin_disk_image.cmd
:: Script per il backup di un'immagine disco intero (multi-partizione) compressa
:: su Windows tramite pyt.py (dd) + compressione GZIP e splitting opzionale in
:: Python stdlib (nessun eseguibile esterno richiesto).
::
:: Uso: admin_disk_image.cmd [-split <mb_split>] [-force-sysdrive] <disco_sorgente> <cartella_destinazione> <nome_file_base>
:: Versione: 1.5.7
:: Prerequisito: variabile d'ambiente PY_CMD valorizzata con l'interprete Python
:: Log: stessa cartella di output del backup (<base>_<timestamp>.log)
:: =============================================================================

set "VERSION=1.5.7"
set "SELF_PATH=%~f0"
set "SCRIPT_NAME=%~nx0"
set "SCRIPT_DIR=%~dp0"
if "!SCRIPT_DIR:~-1!"=="\" set "SCRIPT_DIR=!SCRIPT_DIR:~0,-1!"

:: ------------------------------
:: Colori ANSI per output console
:: ------------------------------
for /f %%a in ('echo prompt $E^| cmd') do set "ESC=%%a"
set "CYAN=%ESC%[36m"
set "GREEN=%ESC%[32m"
set "YELLOW=%ESC%[33m"
set "RED=%ESC%[31m"
set "NC=%ESC%[0m"

:: ------------------------------
:: Variabili globali
:: ------------------------------
set "LOG_FILE="
set "LOG_ACTIVE=0"
set "SPLIT_MB="
set "FORCE_SYSDRIVE=0"
set "SOURCE_DISK="
set "DEST_DIR="
set "DEST_PREFIX="
set "BASE_NAME="
set "TEMP_RAW="
set "PY_HELPER="
set "PY_EXEC="

echo %CYAN%%SCRIPT_NAME% v%VERSION%%NC%

if "%~1"=="" goto :usage

:: =============================================================================
:: FASE 1: Parsing opzioni e verifica parametri obbligatori
:: =============================================================================
echo %CYAN%=== FASE 1: Verifica parametri e opzioni ===%NC%

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="--help" goto :usage
if /i "%~1"=="/?" goto :usage

if /i "%~1"=="-split" goto :parse_split
if /i "%~1"=="--split" goto :parse_split

if /i "%~1"=="-force-sysdrive" (
    set "FORCE_SYSDRIVE=1"
    shift
    goto :parse_args
)
if /i "%~1"=="--force-sysdrive" (
    set "FORCE_SYSDRIVE=1"
    shift
    goto :parse_args
)

set "ARG_CHECK=%~1"
if "!ARG_CHECK:~0,1!"=="-" (
    echo %RED%[ERRORE] Opzione sconosciuta '%~1'.%NC%
    goto :usage
)

if not defined SOURCE_DISK (
    set "SOURCE_DISK=%~1"
    shift
    goto :parse_args
)
if not defined DEST_DIR (
    set "DEST_DIR=%~1"
    shift
    goto :parse_args
)
if not defined BASE_NAME (
    set "BASE_NAME=%~1"
    shift
    goto :parse_args
)

echo %RED%[ERRORE] Parametro extra non riconosciuto '%~1'.%NC%
goto :usage

:parse_split
if "%~2"=="" (
    echo %RED%[ERRORE] L'opzione '%~1' richiede un valore numerico in MB.%NC%
    goto :usage
)
set "SPLIT_VAL=%~2"
for /f "delims=0123456789" %%i in ("!SPLIT_VAL!") do (
    echo %RED%[ERRORE] Il valore di -split ^('!SPLIT_VAL!'^) deve essere un intero positivo maggiore di 0.%NC%
    exit /b 1
)
if !SPLIT_VAL! leq 0 (
    echo %RED%[ERRORE] Il valore di -split ^('!SPLIT_VAL!'^) deve essere maggiore di 0.%NC%
    exit /b 1
)
set "SPLIT_MB=!SPLIT_VAL!"
shift
shift
goto :parse_args

:args_done
if not defined SOURCE_DISK goto :usage
if not defined DEST_DIR goto :usage
if not defined BASE_NAME goto :usage

:: Rimuove eventuale slash finale su sorgente tipo C:\ -> C:
if "!SOURCE_DISK:~1,1!"==":" (
    if "!SOURCE_DISK:~2!"=="\" set "SOURCE_DISK=!SOURCE_DISK:~0,2!"
    if "!SOURCE_DISK:~2!"=="/" set "SOURCE_DISK=!SOURCE_DISK:~0,2!"
)

echo %GREEN%[OK] Parametri accettati:%NC%
echo   Sorgente    : %SOURCE_DISK%
echo   Destinazione: %DEST_DIR%
echo   Nome base   : %BASE_NAME%
if defined SPLIT_MB (
    echo   Splitting   : ATTIVO ^(%SPLIT_MB% MiB per file + manifest _000.txt^)
) else (
    echo   Splitting   : disabilitato ^(file unico compresso^)
)
goto :phase2

:usage
echo %RED%ERRORE:%NC% Parametri mancanti o errati.
echo Uso corretto: %SCRIPT_NAME% [-split ^<mb_split^>] [-force-sysdrive] ^<disco_sorgente^> ^<cartella_destinazione^> ^<nome_file_base^>
echo.
echo Parametri:
echo   ^<disco_sorgente^>        Disco fisico Windows ^(es. \\.\PhysicalDrive1, PhysicalDrive1^),
echo                          lettera unita ^(es. C, C:, E = intero disco fisico^) o file immagine
echo   ^<cartella_destinazione^> Cartella su disco esterno o share di rete ^(non %SystemDrive%^)
echo   ^<nome_file_base^>       Prefisso dei file generati
echo.
echo Opzioni:
echo   -split ^<MB^>            Divide l'immagine compressa in file da ^<MB^> MiB ^(_001, _002, ...^)
echo                          e genera il file manifest _000.txt con i checksum SHA-256.
echo   -force-sysdrive        Consente il salvataggio anche sul disco di sistema ^(%SystemDrive%^).
echo.
echo Prerequisito:
echo   Variabile d'ambiente PY_CMD impostata sull'eseguibile Python.
echo.
echo Esempi:
echo   %SCRIPT_NAME% \\.\PhysicalDrive1 E:\Backup server_disk
echo   %SCRIPT_NAME% -split 10000 -force-sysdrive C y:\ gomera
exit /b 1

:: =============================================================================
:: FASE 2: Sanificazione percorso destinazione
:: =============================================================================
:phase2
echo %CYAN%=== FASE 2: Sanificazione percorso destinazione ===%NC%

set "DEST_DIR_CLEAN=%DEST_DIR%"
:strip_trailing_slash
if "!DEST_DIR_CLEAN:~-1!"=="\" (
    set "DEST_DIR_CLEAN=!DEST_DIR_CLEAN:~0,-1!"
    goto :strip_trailing_slash
)
if "!DEST_DIR_CLEAN:~-1!"=="/" (
    set "DEST_DIR_CLEAN=!DEST_DIR_CLEAN:~0,-1!"
    goto :strip_trailing_slash
)

:: Se e una lettera di unita pura (es. y:), imposta DEST_DIR=y:\ e DEST_PREFIX=y:
if "!DEST_DIR_CLEAN:~1,1!"==":" (
    if "!DEST_DIR_CLEAN:~2!"=="" (
        set "DEST_PREFIX=!DEST_DIR_CLEAN!"
        set "DEST_DIR=!DEST_DIR_CLEAN!\"
        echo %GREEN%[OK] Radice unita destinazione: !DEST_DIR!%NC%
        goto :phase3
    )
)

set "DEST_PREFIX=!DEST_DIR_CLEAN!"
if not "!DEST_DIR!"=="!DEST_DIR_CLEAN!" (
    echo %YELLOW%[AVVISO] Percorso originale conteneva caratteri finali indesiderati.%NC%
    echo   Pulito: %GREEN%!DEST_DIR_CLEAN!%NC%
) else (
    echo %GREEN%[OK] Percorso destinazione gia pulito: !DEST_DIR_CLEAN!%NC%
)
set "DEST_DIR=!DEST_DIR_CLEAN!"

:: =============================================================================
:: FASE 3: Controllo prerequisiti (PY_CMD, Admin, pyt.py, destinazione)
:: =============================================================================
:phase3
echo %CYAN%=== FASE 3: Controllo prerequisiti ===%NC%

:: 3.1 Verifica obbligatoria variabile d'ambiente PY_CMD
if not defined PY_CMD (
    echo %RED%[ERRORE] Variabile d'ambiente PY_CMD non prevista o vuota.%NC%
    echo %YELLOW%  Impostare PY_CMD con il percorso dell'interprete Python prima di avviare lo script.%NC%
    exit /b 1
)

set "PYTHON_BIN=%PY_CMD:"=%"
if "!PYTHON_BIN!"=="" (
    echo %RED%[ERRORE] Variabile d'ambiente PY_CMD vuota.%NC%
    exit /b 1
)

if exist "!PYTHON_BIN!" (
    set "PY_EXEC="!PYTHON_BIN!""
) else (
    %PY_CMD% --version >nul 2>&1
    if errorlevel 1 (
        echo %RED%[ERRORE] L'interprete Python indicato in PY_CMD non e valido o non e eseguibile: %PY_CMD%%NC%
        exit /b 1
    )
    set "PY_EXEC=%PY_CMD%"
)
echo %GREEN%[OK] Python rilevato (PY_CMD):%NC% %PY_CMD%

:: 3.2 Individuazione di pyt.py (nella cartella dello script, nel PATH o accanto a pyt.cmd)
set "PYT_PY="
if exist "%SCRIPT_DIR%\pyt.py" (
    set "PYT_PY=%SCRIPT_DIR%\pyt.py"
)
if not defined PYT_PY (
    for %%I in (pyt.py) do set "PYT_PY=%%~$PATH:I"
)
if not defined PYT_PY (
    where pyt.cmd >nul 2>nul
    if not errorlevel 1 (
        for /f "delims=" %%C in ('where pyt.cmd') do (
            if not defined PYT_PY if exist "%%~dpCpyt.py" set "PYT_PY=%%~dpCpyt.py"
        )
    )
)

if not defined PYT_PY (
    echo %RED%[ERRORE] 'pyt.py' non trovato ne in "%SCRIPT_DIR%" ne nel PATH.%NC%
    exit /b 1
)

:: Verifica che pyt.py contenga effettivamente la direttiva app_dd
findstr /c:"def app_dd(" "%PYT_PY%" >nul 2>nul
if errorlevel 1 (
    echo %RED%[ERRORE] '%PYT_PY%' non contiene la direttiva 'app_dd'. Aggiornare pyt.py.%NC%
    exit /b 1
)
echo %GREEN%[OK] Script pyt.py con direttiva dd rilevato:%NC% %PYT_PY%

:: 3.3 Verifica privilegi Amministratore se la sorgente e un disco fisico o lettera unita
set "IS_RAW_SRC=0"
if /i "!SOURCE_DISK:~0,17!"=="\\.\PhysicalDrive" set "IS_RAW_SRC=1"
if /i "!SOURCE_DISK:~0,13!"=="PhysicalDrive" set "IS_RAW_SRC=1"
if "!SOURCE_DISK:~1!"=="" if not exist "!SOURCE_DISK!" set "IS_RAW_SRC=1"
if "!SOURCE_DISK:~1,1!"==":" (
    if "!SOURCE_DISK:~2!"=="" set "IS_RAW_SRC=1"
)

if "!IS_RAW_SRC!"=="1" (
    net session >nul 2>&1
    if errorlevel 1 (
        echo %RED%[ERRORE CRITICO] La lettura di un disco fisico richiede un terminale Amministratore.%NC%
        echo %YELLOW%  Fai clic destro su Prompt dei comandi / PowerShell e scegli 'Esegui come amministratore'.%NC%
        exit /b 1
    )
    echo %GREEN%[OK] Privilegi di Amministratore confermati per accesso raw al disco.%NC%
)

:: 3.4 Verifica che la destinazione risieda su un disco/share montato e non su %SystemDrive%
set "DEST_DRIVE="
if "!DEST_DIR:~1,1!"==":" (
    set "DEST_DRIVE=!DEST_DIR:~0,2!"
    if not exist "!DEST_DRIVE!\" (
        echo %RED%[ERRORE CRITICO] L'unita di destinazione '!DEST_DRIVE!' non esiste o non e montata.%NC%
        exit /b 1
    )
    if "!FORCE_SYSDRIVE!"=="0" (
        if /i "!DEST_DRIVE!"=="%SystemDrive%" (
            echo %RED%[ERRORE CRITICO] '!DEST_DIR!' punta al disco di sistema ^(%SystemDrive%^) e NON a un disco esterno o share.%NC%
            echo %YELLOW%  Collegare il disco di backup oppure usare -force-sysdrive per forzare.%NC%
            exit /b 1
        )
    )
    echo %GREEN%[OK] Unita di destinazione montata: !DEST_DRIVE!%NC%
) else if "!DEST_DIR:~0,2!"=="\\" (
    echo %GREEN%[OK] Destinazione di rete UNC rilevata: %DEST_DIR%%NC%
) else (
    echo %RED%[ERRORE] Specificare un percorso assoluto per la destinazione ^(es. E:\Backup oppure \\server\share^).%NC%
    exit /b 1
)

:: Verifica / creazione cartella di destinazione
if not exist "%DEST_DIR%" (
    echo %YELLOW%[AVVISO] La cartella di destinazione non esiste, verra creata...%NC%
    mkdir "%DEST_DIR%" 2>nul
    if not exist "%DEST_DIR%" (
        echo %RED%[ERRORE] Impossibile creare la cartella '%DEST_DIR%'.%NC%
        exit /b 1
    )
    echo %GREEN%[OK] Cartella creata: %DEST_DIR%%NC%
) else (
    echo %GREEN%[OK] Cartella di destinazione esistente: %DEST_DIR%%NC%
)

:: 3.5 Estrazione helper Python dal payload in coda allo script e generazione timestamp
set "PY_HELPER=%TEMP%\admin_disk_image_%RANDOM%_%RANDOM%.py"
%PY_EXEC% -c "import sys; s=open(sys.argv[1], encoding='utf-8', errors='replace').read(); m='### === ' + 'PYTHON_HELPER_START ==='; open(sys.argv[2], 'w', encoding='utf-8').write(s.rsplit(m, 1)[1])" "%SELF_PATH%" "%PY_HELPER%"
if not exist "%PY_HELPER%" (
    echo %RED%[ERRORE] Impossibile estrarre lo script helper Python in '%TEMP%'.%NC%
    exit /b 1
)

set "TIMESTAMP="
for /f "delims=" %%T in ('"%PY_EXEC% "%PY_HELPER%" timestamp"') do set "TIMESTAMP=%%T"
if not defined TIMESTAMP (
    echo %RED%[ERRORE] Impossibile generare il timestamp tramite Python.%NC%
    goto :cleanup_fail
)

set "RUN_PREFIX=%BASE_NAME%_%TIMESTAMP%"
set "LOG_FILE=%DEST_PREFIX%\%RUN_PREFIX%.log"

type nul > "%LOG_FILE%" 2>nul
if exist "%LOG_FILE%" (
    set "LOG_ACTIVE=1"
    call :log "%GREEN%[OK] Logging su file: %LOG_FILE%%NC%"
    call :log "Sorgente    : %SOURCE_DISK%"
    call :log "Destinazione: %DEST_DIR%"
    call :log "Nome base   : %BASE_NAME%"
    if defined SPLIT_MB (
        call :log "Modalita    : Split ogni %SPLIT_MB% MiB + manifest _000.txt"
    ) else (
        call :log "Modalita    : File unico compresso (.img.gz)"
    )
) else (
    set "LOG_ACTIVE=0"
    set "LOG_FILE="
    echo %RED%[ERRORE] La cartella '%DEST_DIR%' non e scrivibile.%NC%
    goto :cleanup_fail
)

call :log "%GREEN%[OK] Motore imaging: pyt.py (dd) + Python stdlib (gzip, hashlib)%NC%"

:: =============================================================================
:: FASE 4: Preparazione ed esecuzione del backup
:: =============================================================================
call :log "%CYAN%=== FASE 4: Preparazione ed esecuzione backup ===%NC%"

:: 4.1 Rilevamento dimensione sorgente e spazio libero su destinazione
set "DISK_SIZE=0"
set "AVAIL_BYTES=0"
set "RESOLVED_SRC=%SOURCE_DISK%"
set "INFO_ERR="

for /f "tokens=1,2 delims==" %%A in ('"%PY_EXEC% "%PY_HELPER%" info "%SOURCE_DISK%" "%DEST_PREFIX%""') do (
    if "%%A"=="DISK_SIZE" set "DISK_SIZE=%%B"
    if "%%A"=="AVAIL_BYTES" set "AVAIL_BYTES=%%B"
    if "%%A"=="RESOLVED_SRC" set "RESOLVED_SRC=%%B"
    if "%%A"=="ERROR" set "INFO_ERR=%%B"
)

if defined INFO_ERR (
    call :log "%RED%[ERRORE] Analisi sorgente fallita: !INFO_ERR!%NC%"
    goto :cleanup_fail
)

if "!DISK_SIZE!"=="0" (
    call :log "%RED%[ERRORE] Impossibile determinare la dimensione del disco sorgente '%SOURCE_DISK%'.%NC%"
    goto :cleanup_fail
)

if not "!RESOLVED_SRC!"=="%SOURCE_DISK%" (
    call :log "%GREEN%[OK] Sorgente '%SOURCE_DISK%' risolta nel disco fisico: !RESOLVED_SRC!%NC%"
)
call :log "Dimensione disco sorgente: !DISK_SIZE! byte"
call :log "Spazio libero destinazione : !AVAIL_BYTES! byte"

:: Avviso preventivo sullo spazio libero (necessario anche per il file raw temporaneo)
set "LOW_SPACE=0"
for /f "delims=" %%W in ('"%PY_EXEC% "%PY_HELPER%" check_space "%AVAIL_BYTES%" "%DISK_SIZE%""') do set "LOW_SPACE=%%W"
if "!LOW_SPACE!"=="1" (
    call :log "%YELLOW%[AVVISO] Spazio libero su %DEST_DIR% (!AVAIL_BYTES! byte) inferiore alla dimensione grezza del disco (!DISK_SIZE! byte).%NC%
    call :log "%YELLOW%  Il passaggio intermedio raw richiede spazio libero >= dimensione del disco sorgente.%NC%"
)

:: 4.2 Step 1 - Estrazione immagine RAW tramite pyt.py (dd)
set "START_TIME=0"
for /f "delims=" %%S in ('"%PY_EXEC% "%PY_HELPER%" epoch"') do set "START_TIME=%%S"

set "TEMP_RAW=%DEST_PREFIX%\%RUN_PREFIX%_tmp.raw"
if exist "%TEMP_RAW%" del /f /q "%TEMP_RAW%" >nul 2>&1

call :log "%YELLOW}[Step 1/2] Avvio acquisizione raw tramite pyt dd: !RESOLVED_SRC! -> %TEMP_RAW% ...%NC%"
call :log "Premere Ctrl+C per interrompere."

%PY_EXEC% "%PYT_PY%" dd "if=!RESOLVED_SRC!" "of=%TEMP_RAW%" "bs=4M"
set "DD_CMD_EXIT=%errorlevel%"

:: Verifica integrita del file raw estratto (pyt.py cattura le eccezioni senza exit code != 0)
set "RAW_OK=0"
for /f "delims=" %%R in ('"%PY_EXEC% "%PY_HELPER%" check_raw "%TEMP_RAW%" "%DISK_SIZE%""') do set "RAW_OK=%%R"

if not "!DD_CMD_EXIT!"=="0" set "RAW_OK=0"

if "!RAW_OK!"=="0" (
    call :log "%RED%[ERRORE] Acquisizione raw con pyt dd non riuscita (file mancante o dimensione incompleta).%NC%
    call :log "%YELLOW%  Controllare il log di pyt.py per i dettagli dell'errore Win32/permessi.%NC%
    goto :cleanup_fail
)
call :log "%GREEN%[OK] Acquisizione raw completata (!DISK_SIZE! byte verificati).%NC%"

:: 4.3 Step 2 - Compressione GZIP (e splitting opzionale) in Python stdlib
set "SPLIT_ARG=0"
if defined SPLIT_MB set "SPLIT_ARG=%SPLIT_MB%"

if "%SPLIT_ARG%"=="0" (
    set "OUTPUT_FILE=%DEST_PREFIX%\%RUN_PREFIX%.img.gz"
    call :log "File di output: !OUTPUT_FILE!"
    call :log "%YELLOW}[Step 2/2] Avvio compressione GZIP (Python stdlib)...%NC%"
) else (
    set "MANIFEST_FILE=%DEST_PREFIX%\%RUN_PREFIX%_000.txt"
    call :log "Dimensione chunk : %SPLIT_MB% MiB"
    call :log "File manifest    : !MANIFEST_FILE!"
    call :log "%YELLOW}[Step 2/2] Avvio compressione GZIP + splitting da %SPLIT_MB% MiB (Python stdlib)...%NC%"
)

%PY_EXEC% "%PY_HELPER%" compress "%TEMP_RAW%" "%DEST_PREFIX%" "%RUN_PREFIX%" "%SPLIT_ARG%" "%DISK_SIZE%"
set "COMP_EXIT=%errorlevel%"

:: Rimozione immediata del file raw temporaneo
if exist "%TEMP_RAW%" (
    del /f /q "%TEMP_RAW%" >nul 2>&1
    set "TEMP_RAW="
)

if not "!COMP_EXIT!"=="0" (
    call :log "%RED%[ERRORE] Errore durante la compressione/splitting del backup (exit code: !COMP_EXIT!).%NC%
    goto :cleanup_fail
)

:: =============================================================================
:: FASE 5: Calcolo checksum SHA-256 e generazione manifest _000.txt (solo se -split)
:: =============================================================================
set "CHUNK_COUNT=0"
set "TOTAL_COMP_STR="

if not "%SPLIT_ARG%"=="0" (
    call :log "%CYAN%=== FASE 5: Calcolo checksum SHA-256 e generazione manifest (_000.txt) ===%NC%"
    call :log "Scansione e calcolo impronte SHA-256 dei chunk creati..."

    set "MAN_ERR="
    for /f "tokens=1,2 delims==" %%A in ('"%PY_EXEC% "%PY_HELPER%" manifest "%DEST_PREFIX%" "%RUN_PREFIX%""') do (
        if "%%A"=="CHUNK_COUNT" set "CHUNK_COUNT=%%B"
        if "%%A"=="TOTAL_SIZE_STR" set "TOTAL_COMP_STR=%%B"
        if "%%A"=="ERROR" set "MAN_ERR=%%B"
    )

    if defined MAN_ERR (
        call :log "%RED%[ERRORE] Errore durante la generazione del manifest: !MAN_ERR!%NC%"
        goto :cleanup_fail
    )
    if "!CHUNK_COUNT!"=="0" (
        call :log "%RED%[ERRORE] Nessun chunk trovato per generare '%MANIFEST_FILE%'.%NC%"
        goto :cleanup_fail
    )
    call :log "%GREEN%[OK] File manifest generato: %MANIFEST_FILE% (!CHUNK_COUNT! file verificati)%NC%"
)

:: =============================================================================
:: FASE 6: Elaborazione risultati finali
:: =============================================================================
set "END_TIME=0"
for /f "delims=" %%E in ('"%PY_EXEC% "%PY_HELPER%" epoch"') do set "END_TIME=%%E"
set /a DURATION=END_TIME - START_TIME

call :log "%CYAN%=== FASE 6: Risultati finali ===%NC%"
call :log "Durata totale: !DURATION! secondi"
call :log "%GREEN%[OK] Backup completato con successo!%NC%"

if "%SPLIT_ARG%"=="0" (
    set "SINGLE_SIZE_STR="
    for /f "delims=" %%H in ('"%PY_EXEC% "%PY_HELPER%" filesize "%OUTPUT_FILE%""') do set "SINGLE_SIZE_STR=%%H"
    call :log "File creato              : %OUTPUT_FILE%"
    call :log "Dimensione file compresso: !SINGLE_SIZE_STR!"
) else (
    call :log "Numero file splittati : !CHUNK_COUNT! (da max %SPLIT_MB% MiB ciascuno)"
    call :log "Dimensione totale     : !TOTAL_COMP_STR!"
    call :log "File checksum (_000)  : %MANIFEST_FILE%"
)
call :log "File di log           : %LOG_FILE%"

if exist "%PY_HELPER%" del /f /q "%PY_HELPER%" >nul 2>&1
exit /b 0

:cleanup_fail
if defined TEMP_RAW if exist "%TEMP_RAW%" del /f /q "%TEMP_RAW%" >nul 2>&1
if defined PY_HELPER if exist "%PY_HELPER%" del /f /q "%PY_HELPER%" >nul 2>&1
call :log "%RED%[ERRORE] Backup fallito.%NC%"
exit /b 1

:: =============================================================================
:: SUBROUTINE DI LOGGING
:: =============================================================================
:log
echo(%~1
if not "%LOG_ACTIVE%"=="1" goto :eof
set "LOG_LINE=%~1"
set "LOG_LINE=!LOG_LINE:%CYAN%=!"
set "LOG_LINE=!LOG_LINE:%GREEN%=!"
set "LOG_LINE=!LOG_LINE:%YELLOW%=!"
set "LOG_LINE=!LOG_LINE:%RED%=!"
set "LOG_LINE=!LOG_LINE:%NC%=!"
>> "%LOG_FILE%" echo [%DATE% %TIME:~0,8%] !LOG_LINE!
goto :eof

### === PYTHON_HELPER_START ===
import os, sys, re, time, datetime, gzip, glob, shutil, hashlib, ctypes
from ctypes import wintypes

IOCTL_STORAGE_GET_DEVICE_NUMBER = 0x2D1080
IOCTL_DISK_GET_LENGTH_INFO = 0x0007405C
FILE_SHARE_READ = 1
FILE_SHARE_WRITE = 2
OPEN_EXISTING = 3
GENERIC_READ = 0x80000000


def norm_dir(d):
    d = d.strip().rstrip('"')
    if len(d) == 2 and d[1] == ":":
        return d + "\\"
    return d


def get_device_length(path):
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateFileW.restype = wintypes.HANDLE
    k32.CreateFileW.argtypes = [
        wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
        wintypes.LPVOID, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE
    ]
    k32.DeviceIoControl.restype = wintypes.BOOL
    k32.DeviceIoControl.argtypes = [
        wintypes.HANDLE, wintypes.DWORD, wintypes.LPVOID, wintypes.DWORD,
        wintypes.LPVOID, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), wintypes.LPVOID
    ]
    k32.CloseHandle.argtypes = [wintypes.HANDLE]
    invalid = ctypes.c_void_p(-1).value
    for acc in (0, GENERIC_READ):
        h = k32.CreateFileW(path, acc, FILE_SHARE_READ | FILE_SHARE_WRITE, None, OPEN_EXISTING, 0, None)
        if not h or h == invalid:
            continue
        try:
            length = ctypes.c_longlong(0)
            ret = wintypes.DWORD(0)
            if k32.DeviceIoControl(
                h, IOCTL_DISK_GET_LENGTH_INFO, None, 0,
                ctypes.byref(length), ctypes.sizeof(length), ctypes.byref(ret), None
            ):
                return int(length.value)
        finally:
            k32.CloseHandle(h)
    return 0


def resolve_source(src):
    s = src.strip().rstrip('"')
    if re.fullmatch(r"[A-Za-z](?::[\\/]?)?", s) and not os.path.isfile(s):
        letter = s[0].upper()
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        k32.CreateFileW.restype = wintypes.HANDLE
        k32.CreateFileW.argtypes = [
            wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
            wintypes.LPVOID, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE
        ]
        k32.DeviceIoControl.restype = wintypes.BOOL
        k32.DeviceIoControl.argtypes = [
            wintypes.HANDLE, wintypes.DWORD, wintypes.LPVOID, wintypes.DWORD,
            wintypes.LPVOID, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), wintypes.LPVOID
        ]
        k32.CloseHandle.argtypes = [wintypes.HANDLE]

        class SDN(ctypes.Structure):
            _fields_ = [
                ("DeviceType", wintypes.DWORD),
                ("DeviceNumber", wintypes.DWORD),
                ("PartitionNumber", wintypes.DWORD),
            ]

        h = k32.CreateFileW(f"\\\\.\\{letter}:", 0, FILE_SHARE_READ | FILE_SHARE_WRITE, None, OPEN_EXISTING, 0, None)
        invalid = ctypes.c_void_p(-1).value
        if not h or h == invalid:
            err = ctypes.get_last_error()
            raise RuntimeError(f"Impossibile aprire il volume {letter}: (Win32={err})")
        try:
            info = SDN()
            ret = wintypes.DWORD(0)
            if not k32.DeviceIoControl(
                h, IOCTL_STORAGE_GET_DEVICE_NUMBER, None, 0,
                ctypes.byref(info), ctypes.sizeof(info), ctypes.byref(ret), None
            ):
                err = ctypes.get_last_error()
                raise RuntimeError(f"Impossibile risolvere il disco fisico per {letter}: (Win32={err})")
            return f"\\\\.\\PhysicalDrive{info.DeviceNumber}"
        finally:
            k32.CloseHandle(h)

    if re.fullmatch(r"PhysicalDrive\d+", s, re.IGNORECASE):
        num = re.search(r"\d+", s).group(0)
        return f"\\\\.\\PhysicalDrive{num}"
    return s


def cmd_info(src, dest_dir):
    try:
        dest_dir = norm_dir(dest_dir)
        res = resolve_source(src)
        if res.lower().startswith("\\\\.\\physicaldrive"):
            sz = get_device_length(res)
        elif os.path.isfile(res):
            sz = os.path.getsize(res)
        else:
            print(f"ERROR=Sorgente non trovata o non valida: {res}")
            return
        avail = shutil.disk_usage(dest_dir).free
        print(f"RESOLVED_SRC={res}")
        print(f"DISK_SIZE={sz}")
        print(f"AVAIL_BYTES={avail}")
    except Exception as e:
        print(f"ERROR={e}")


class SplitFileWriter:
    def __init__(self, dest_dir, prefix, ext, max_bytes, suffix_len):
        self.dest_dir = dest_dir
        self.prefix = prefix
        self.ext = ext
        self.max_bytes = max_bytes
        self.suffix_len = suffix_len
        self.index = 1
        self.current_file = None
        self.bytes_in_current = 0

    def _open_next(self):
        if self.current_file:
            self.current_file.close()
        fname = f"{self.prefix}_{self.index:0{self.suffix_len}d}.{self.ext}"
        self.current_file = open(os.path.join(self.dest_dir, fname), "wb")
        self.bytes_in_current = 0
        self.index += 1

    def write(self, data):
        if not data:
            return 0
        view = memoryview(data)
        total = len(view)
        offset = 0
        while offset < total:
            if self.current_file is None or self.bytes_in_current >= self.max_bytes:
                self._open_next()
            space = self.max_bytes - self.bytes_in_current
            chunk = view[offset:offset + space]
            self.current_file.write(chunk)
            written = len(chunk)
            self.bytes_in_current += written
            offset += written
        return total

    def flush(self):
        if self.current_file:
            self.current_file.flush()

    def close(self):
        if self.current_file:
            self.current_file.close()
            self.current_file = None


def cmd_compress(raw_path, dest_dir, prefix, split_mb_str, total_bytes_str):
    dest_dir = norm_dir(dest_dir)
    split_mb = int(split_mb_str)
    total_bytes = int(total_bytes_str)
    buf_size = 4 * 1024 * 1024
    raw_sink = None
    if split_mb > 0:
        split_bytes = split_mb * 1024 * 1024
        est_chunks = (total_bytes + split_bytes - 1) // split_bytes if total_bytes > 0 else 1
        suffix_len = 5 if est_chunks > 9999 else (4 if est_chunks > 999 else 3)
        raw_sink = SplitFileWriter(dest_dir, prefix, "img.gz", split_bytes, suffix_len)
    else:
        raw_sink = open(os.path.join(dest_dir, f"{prefix}.img.gz"), "wb")
    start = time.perf_counter()
    last_print = 0.0
    processed = 0
    try:
        with open(raw_path, "rb") as fin, gzip.GzipFile(fileobj=raw_sink, mode="wb", compresslevel=3, mtime=0) as gz:
            while True:
                block = fin.read(buf_size)
                if not block:
                    break
                gz.write(block)
                processed += len(block)
                now = time.perf_counter()
                if now - last_print >= 0.5:
                    elapsed = max(now - start, 0.001)
                    speed = (processed / (1024 * 1024)) / elapsed
                    pct = (processed * 100.0 / total_bytes) if total_bytes > 0 else 100.0
                    eta = int((total_bytes - processed) / (processed / elapsed)) if processed > 0 and total_bytes >= processed else 0
                    mb_done = processed / (1024 ** 2)
                    mb_tot = total_bytes / (1024 ** 2)
                    sys.stdout.write(f"\r  Progresso compressione: {pct:5.1f}% | {mb_done:.1f}/{mb_tot:.1f} MB | {speed:.2f} MB/s | ETA {eta}s   ")
                    sys.stdout.flush()
                    last_print = now
    finally:
        if raw_sink:
            raw_sink.close()
    elapsed = max(time.perf_counter() - start, 0.001)
    speed = (processed / (1024 * 1024)) / elapsed
    mb_done = processed / (1024 ** 2)
    mb_tot = total_bytes / (1024 ** 2)
    sys.stdout.write(f"\r  Progresso compressione: 100.0% | {mb_done:.1f}/{mb_tot:.1f} MB | {speed:.2f} MB/s | ETA 0s   \n")
    sys.stdout.flush()


def cmd_manifest(dest_dir, prefix):
    try:
        dest_dir = norm_dir(dest_dir)
        pattern = os.path.join(dest_dir, f"{prefix}_[0-9]*.img.gz")
        files = sorted(glob.glob(pattern))
        if not files:
            print("ERROR=Nessun chunk trovato")
            return
        manifest_path = os.path.join(dest_dir, f"{prefix}_000.txt")
        total_size = 0
        with open(manifest_path, "w", encoding="utf-8", newline="\n") as mf:
            for fpath in files:
                h = hashlib.sha256()
                with open(fpath, "rb") as f:
                    while True:
                        b = f.read(4 * 1024 * 1024)
                        if not b:
                            break
                        h.update(b)
                total_size += os.path.getsize(fpath)
                digest = h.hexdigest()
                bname = os.path.basename(fpath)
                mf.write(f"{digest}  {bname}\n")
        n_files = len(files)
        mb_tot = total_size / (1024 ** 2)
        print(f"CHUNK_COUNT={n_files}")
        print(f"TOTAL_SIZE_STR={mb_tot:.2f} MB ({total_size} byte)")
    except Exception as e:
        print(f"ERROR={e}")


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "timestamp":
        now = datetime.datetime.now()
        print(now.strftime("%Y%m%d%H%M%S"))
    elif mode == "epoch":
        print(int(time.time()))
    elif mode == "check_space":
        print(1 if int(sys.argv[2]) < int(sys.argv[3]) else 0)
    elif mode == "check_raw":
        p = sys.argv[2]
        exp = int(sys.argv[3])
        ok = os.path.isfile(p) and os.path.getsize(p) == exp
        print(1 if ok else 0)
    elif mode == "filesize":
        s = os.path.getsize(sys.argv[2])
        mb = s / (1024 ** 2)
        print(f"{mb:.2f} MB ({s} byte)")
    elif mode == "info":
        cmd_info(sys.argv[2], sys.argv[3])
    elif mode == "compress":
        cmd_compress(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6])
    elif mode == "manifest":
        cmd_manifest(sys.argv[2], sys.argv[3])