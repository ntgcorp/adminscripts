@echo off
setlocal

:: ==============================================================================
:: PROMPT DI GENERAZIONE DEL FILE:
:: "Crea uno script Batch (.cmd / .bat) per lanciare uno script PowerShell (.ps1).
::  Se il primo parametro passato è un file con estensione .ps1, esegui quel file
::  e passagli solo i parametri dal secondo in poi.
::  Se invece il primo parametro NON ha estensione .ps1 (oppure non viene passato
::  alcun parametro), esegui lo script .ps1 avente lo stesso nome e percorso di
::  questo file .cmd, passandogli tutti i parametri ricevuti."
:: ==============================================================================

:: Se non ci sono parametri, usa lo script predefinito con lo stesso nome del .cmd
if "%~1"=="" goto :DEFAULT_SCRIPT

:: Se l'estensione del primo parametro è .ps1, usa lo script specificato
if /i "%~x1"==".ps1" goto :CUSTOM_SCRIPT

:DEFAULT_SCRIPT
set "PS_SCRIPT=%~dpn0.ps1"
set "PS_ARGS=%*"
goto :RUN

:CUSTOM_SCRIPT
:: %~f1 calcola il percorso assoluto completo del file .ps1 nella cartella corrente
set "PS_SCRIPT=%~f1"

:: Scarta il primo parametro (.ps1) e raccoglie dal secondo in poi
shift
set "PS_ARGS="
:LOOP_ARGS
if "%~1"=="" goto :RUN
set "PS_ARGS=%PS_ARGS% "%~1""
shift
goto :LOOP_ARGS

:RUN
echo Esecuzione dello script PowerShell: %PS_SCRIPT%
echo.

:: Lancia PowerShell racchiudendo il percorso tra virgolette per gestire gli spazi
powershell -ExecutionPolicy Bypass -File "%PS_SCRIPT%" %PS_ARGS%

