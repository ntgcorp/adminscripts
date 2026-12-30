#requires -Version 5.1
<#
.SYNOPSIS
    Autorizza qemu-img.exe e powershell.exe nell'Accesso controllato alle
    cartelle di Microsoft Defender (Controlled Folder Access).

.DESCRIPTION
    Aggiunge all'elenco delle applicazioni consentite qemu-img.exe (nella
    cartella indicata) e powershell.exe corrente, cosi' qemu-img e
    admin_alienpc_restore.ps1 possono scrivere sul disco fisico senza essere
    bloccati dalla protezione dei settori del disco (boot record).

    Richiede PowerShell avviato come amministratore.
    L'autorizzazione ha effetto alla successiva apertura delle applicazioni:
    chiudere e riaprire PowerShell prima di usare qemu-img o il restore.

.ESEMPIO
    powershell -ExecutionPolicy Bypass -File .\admin_alienpc_allow_qemu.ps1 "C:\applic\qemu"
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$usage = @'
Uso: admin_alienpc_allow_qemu.ps1 <cartella_qemu>

Autorizza qemu-img.exe e powershell.exe nell'Accesso controllato alle cartelle
di Microsoft Defender (Controlled Folder Access).

Parametro:
  <cartella_qemu>  Cartella che contiene qemu-img.exe
                   (es. "C:\applic\qemu" oppure "C:\Program Files\qemu").

Richiede PowerShell avviato come amministratore.
Dopo l'esecuzione chiudere e riaprire PowerShell prima di usare qemu-img o
admin_alienpc_restore.ps1.
'@

try {
    if ($args.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$args[0]) -or ([string]$args[0]).StartsWith('-')) {
        Write-Host $usage
        exit 0
    }

    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Eseguire lo script come amministratore.'
    }

    $qemuFolder = ([string]$args[0]).Trim().Trim('"')
    $qemuFolderFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($qemuFolder)
    if (-not (Test-Path -LiteralPath $qemuFolderFull -PathType Container)) {
        throw ('Cartella non trovata: ' + $qemuFolderFull)
    }
    $qemuExe = Join-Path (Get-Item -LiteralPath $qemuFolderFull).FullName 'qemu-img.exe'
    if (-not (Test-Path -LiteralPath $qemuExe -PathType Leaf)) {
        throw ('qemu-img.exe non trovato in: ' + $qemuFolderFull)
    }
    $qemuExe = (Get-Item -LiteralPath $qemuExe).FullName

    $psExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psExe = (Get-Item -LiteralPath $psExe).FullName

    $prefs = Get-MpPreference
    $allowed = @($prefs.ControlledFolderAccessAllowedApplications)

    Write-Host ('Accesso controllato alle cartelle, modalita'': ' + $prefs.EnableControlledFolderAccess)
    foreach ($app in @($qemuExe, $psExe)) {
        $already = $false
        foreach ($entry in $allowed) {
            if (([string]$entry).Trim().Trim('"') -ieq $app) {
                $already = $true
                break
            }
        }
        if ($already) {
            Write-Host ('Gia'' consentita: ' + $app)
        } else {
            Add-MpPreference -ControlledFolderAccessAllowedApplications $app
            Write-Host ('Aggiunta: ' + $app)
        }
    }

    Write-Host 'Autorizzazione completata. Chiudere e riaprire PowerShell prima di usare qemu-img o admin_alienpc_restore.ps1.'
    exit 0
} catch {
    Write-Host ('ERRORE: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
