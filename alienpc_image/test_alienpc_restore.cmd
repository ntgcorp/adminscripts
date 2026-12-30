@echo off
setlocal

:: ==============================================================================
:: Esempio di avvio di admin_alienpc_restore.ps1 tramite ps_start.cmd
::
:: ATTENZIONE: OPERAZIONE DISTRUTTIVA. Questi valori sono solo di esempio:
:: sostituire i percorsi con quelli reali prima di eseguire.
:: Eseguire il prompt dei comandi come Amministratore.
:: Prima dell'uso, una volta sola sul PC come amministratore, eseguire il setup:
::   ps_start admin_alienpc_allow_qemu.ps1 "C:\applic\qemu"
:: ==============================================================================

echo.
echo ============================================================
echo  TEST restore alienpc (7z multivolume -^> VMDK -^> RAW -^> disco)
echo ============================================================
echo.

:: Verifica rapida dei privilegi di amministratore
net session >nul 2>&1
if errorlevel 1 (
    echo ERRORE: aprire il prompt come Amministratore.
    exit /b 1
)

:: ------------------------------------------------------------------------------
:: Parametri di esempio (modificare prima dell'uso)
:: ------------------------------------------------------------------------------
set "ARCHIVE=D:\q4\ALIENQ4X64.7z.001"
set "PATH7Z=C:\applic\7Zip"
set "PATHTEMP=d:\temp"
:: -vmdk accetta il percorso assoluto del file, un percorso relativo a PATHTEMP
:: oppure solo il nome del file (cercato ricorsivamente in PATHTEMP).
set "VMDK=%PATHTEMP%\AlienQ4X64\AlienQ4X64.vmdk"
set "PATHQEMU=C:\applic\qemu"
set "DEST=2"

echo  Archivio  : %ARCHIVE%
echo  7-Zip     : %PATH7Z%
echo  Temp      : %PATHTEMP%
echo  VMDK      : %VMDK%
echo  QEMU      : %PATHQEMU%
echo  Destinazione: disco fisico %DEST%
echo.

:: ------------------------------------------------------------------------------
:: Avvio tramite ps_start.cmd.
:: Il primo argomento e' lo script .ps1: ps_start passa alla fine tutti gli altri.
:: "-pause" mostra e ferma l'esecuzione ad ogni fase.
:: -dest e' il numero del disco fisico (non la lettera di unita'), come mostrato
:: da "diskpart list disk". La conferma y/n prima della scrittura resta attiva:
:: per saltarla aggiungere "-yes" in coda alla chiamata qui sotto (solo dopo
:: aver verificato i percorsi).
:: ------------------------------------------------------------------------------
call "%~dp0ps_start.cmd" "%~dp0admin_alienpc_restore.ps1" ^
  -archive "%ARCHIVE%" ^
  -path.7z "%PATH7Z%" ^
  -path.temp "%PATHTEMP%" ^
  -vmdk "%VMDK%" ^
  -path.qemu "%PATHQEMU%" ^
  -dest %DEST% ^
  -pause

echo.
echo Codice di uscita: %errorlevel%
endlocal
