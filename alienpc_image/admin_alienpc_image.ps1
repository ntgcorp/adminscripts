#requires -Version 5.1
<#
.SYNOPSIS
    Crea un archivio 7z multivolume a compressione massima di una cartella,
    usando l'eseguibile ufficiale 7z.exe di https://www.7-zip.org/.

.DESCRIPTION
    Verifica preliminare:
      - 7z.exe ufficiale (con 7z.dll nella stessa cartella) presente e funzionante.

    L'archivio viene creato nella cartella di output (per default la cartella
    padre della sorgente) con nome <nome_cartella>_<yyyyMMdd_HHmmss>.7z;
    per effetto di -v i volumi si chiameranno <nome>.7z.001, <nome>.7z.002, ...
    Al termine l'archivio viene verificato con "7z.exe t".

.ESEMPIO
    powershell -ExecutionPolicy Bypass -File .\admin_alienpc_image.ps1 ^
        -path.7z "C:\Program Files\7-Zip" ^
        -folder "D:\alienpc" ^
        -gb 4

    Parametri facoltativi:
      -out <cartella>   cartella dove scrivere i volumi (default: padre di -folder)
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Read-CliArguments {
    param(
        [object[]]$Argv,
        [string[]]$SwitchNames
    )
    $values = @{}
    $flags = @{}
    $i = 0
    while ($i -lt $Argv.Count) {
        $token = [string]$Argv[$i]
        # PowerShell spezza "-path.7z" in due argomenti: "-path" e ".7z".
        if ($token -eq '-path' -and ($i + 1) -lt $Argv.Count) {
            $suffix = [string]$Argv[$i + 1]
            if ($suffix -match '^\.[A-Za-z0-9]+$') {
                $optionName = ('path' + $suffix.ToLowerInvariant())
                if (($i + 2) -ge $Argv.Count) {
                    throw "Valore mancante per l'opzione -$optionName"
                }
                $values[$optionName] = $Argv[$i + 2]
                $i += 3
                continue
            }
        }
        if ($token.StartsWith('-') -and $token.Length -gt 1) {
            $name = $token.TrimStart('-')
            $inlineValue = $null
            $colonPos = $name.IndexOf(':')
            if ($colonPos -gt 0) {
                $inlineValue = $name.Substring($colonPos + 1)
                $name = $name.Substring(0, $colonPos)
            }
            $key = $name.ToLowerInvariant().TrimEnd('.')
            if ($SwitchNames -contains $key) {
                $flags[$key] = $true
                $i++
                continue
            }
            if ($null -ne $inlineValue) {
                $values[$key] = $inlineValue
                $i++
                continue
            }
            if (($i + 1) -ge $Argv.Count) {
                throw "Valore mancante per l'opzione -$name"
            }
            $values[$key] = $Argv[$i + 1]
            $i += 2
            continue
        }
        throw "Argomento non riconosciuto: $token"
    }
    return @{ Values = $values; Flags = $flags }
}

function Get-RequiredOption {
    param(
        $Parsed,
        [string[]]$Names,
        [string]$Description
    )
    foreach ($name in $Names) {
        if ($Parsed.Values.ContainsKey($name)) {
            $text = [string]$Parsed.Values[$name]
            if ([string]::IsNullOrWhiteSpace($text)) {
                throw "Valore vuoto per $Description"
            }
            return $text.Trim()
        }
    }
    throw "Parametro obbligatorio mancante: $Description"
}

function Get-OptionalOption {
    param(
        $Parsed,
        [string[]]$Names
    )
    foreach ($name in $Names) {
        if ($Parsed.Values.ContainsKey($name)) {
            $text = [string]$Parsed.Values[$name]
            if (-not [string]::IsNullOrWhiteSpace($text)) {
                return $text.Trim()
            }
        }
    }
    return $null
}

function ConvertTo-PositiveGigaBytes {
    param(
        $RawValue,
        [string]$OptionName
    )
    $number = 0.0
    if ($RawValue -is [double] -or $RawValue -is [single] -or $RawValue -is [decimal] -or
        $RawValue -is [int] -or $RawValue -is [long] -or $RawValue -is [uint32] -or $RawValue -is [uint64]) {
        $number = [double]$RawValue
    } else {
        $text = ([string]$RawValue).Trim()
        $styles = [System.Globalization.NumberStyles]::Float
        $culture = [System.Globalization.CultureInfo]::InvariantCulture
        $ok = [double]::TryParse($text, $styles, $culture, [ref]$number)
        if (-not $ok) {
            $ok = [double]::TryParse($text.Replace(',', '.'), $styles, $culture, [ref]$number)
        }
        if (-not $ok) {
            throw "Valore non numerico per $OptionName : $text"
        }
    }
    if ([double]::IsNaN($number) -or [double]::IsInfinity($number) -or $number -le 0) {
        throw "Il valore di $OptionName deve essere un numero positivo (GB)."
    }
    return $number
}

function Get-FullPath {
    param([string]$InputPath)
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InputPath)
}

function Resolve-SevenZip {
    param([string]$PathInput)
    if ([string]::IsNullOrWhiteSpace($PathInput)) {
        throw "Percorso di 7-Zip non valido."
    }
    $full = Get-FullPath $PathInput
    $exePath = $null
    if (Test-Path -LiteralPath $full -PathType Container) {
        $exePath = Join-Path $full '7z.exe'
    } elseif (Test-Path -LiteralPath $full -PathType Leaf) {
        $item = Get-Item -LiteralPath $full
        if ($item.Name -ine '7z.exe') {
            throw "Il file indicato non e' 7z.exe: $($item.FullName)"
        }
        $exePath = $item.FullName
    } else {
        throw "7z.exe non trovato in: $full"
    }
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        throw "7z.exe non trovato: $exePath"
    }
    $exeDir = [System.IO.Path]::GetDirectoryName($exePath)
    $dllPath = Join-Path $exeDir '7z.dll'
    if (-not (Test-Path -LiteralPath $dllPath -PathType Leaf)) {
        throw "7z.dll non trovato accanto a 7z.exe ($exeDir). Installare 7-Zip ufficiale da https://www.7-zip.org/."
    }
    $infoText = (& $exePath i 2>&1 | Out-String)
    $code = $LASTEXITCODE
    if ($code -ne 0 -or $infoText -notmatch '7-Zip') {
        throw "7z.exe non valido o non funzionante: $exePath (codice $code)"
    }
    return $exePath
}

function Show-Usage {
    Write-Host @'
Uso: admin_alienpc_image.ps1 -path.7z <cartella_7zip> -folder <cartella_sorgente> -gb <dimensione_volume> [-out <cartella>]

Parametri:
  -path.7z <percorso>   Cartella che contiene 7z.exe e 7z.dll ufficiali di 7-Zip
                        (oppure percorso completo di 7z.exe).
  -folder <cartella>    Cartella sorgente da archiviare.
  -gb <numero>          Dimensione di ogni volume in GB (es. 4 oppure 4.5).
  -out <cartella>       Cartella di destinazione dei volumi (default: cartella
                        padre di -folder).
  -help                 Mostra questa guida.

Esempio:
  powershell -ExecutionPolicy Bypass -File .\admin_alienpc_image.ps1 -path.7z "C:\Program Files\7-Zip" -folder "D:\alienpc" -gb 4
'@
}

try {
    $parsed = Read-CliArguments -Argv $args -SwitchNames @('help', 'h', '?')
    if ($parsed.Flags.ContainsKey('help') -or $parsed.Flags.ContainsKey('h')) {
        Show-Usage
        exit 0
    }

    $sevenZipInput = Get-RequiredOption -Parsed $parsed -Names @('path.7z') -Description '-path.7z <cartella_7zip>'
    $folderInput = Get-RequiredOption -Parsed $parsed -Names @('folder', 'path.folder') -Description '-folder <cartella_sorgente>'
    if ($parsed.Values.ContainsKey('gb')) {
        $gbValue = $parsed.Values['gb']
    } else {
        throw "Parametro obbligatorio mancante: -gb <dimensione_volume_in_GB>"
    }
    $gbNumber = ConvertTo-PositiveGigaBytes -RawValue $gbValue -OptionName '-gb'
    $gbBytes = [uint64][Math]::Round($gbNumber * 1073741824.0)
    if ($gbBytes -lt 512) {
        throw "Il valore di -gb e' troppo piccolo."
    }
    $gbText = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.######}', $gbNumber)

    Write-Host "[1/4] Verifica installazione 7-Zip ufficiale..."
    $sevenZip = Resolve-SevenZip -PathInput $sevenZipInput
    Write-Host "      7z.exe trovato: $sevenZip"

    Write-Host "[2/4] Controllo cartella sorgente e destinazione..."
    $sourceFull = Get-FullPath $folderInput
    if (-not (Test-Path -LiteralPath $sourceFull -PathType Container)) {
        throw "Cartella sorgente non trovata: $sourceFull"
    }
    $sourceItem = Get-Item -LiteralPath $sourceFull
    $sourceFull = $sourceItem.FullName.TrimEnd('\')
    $sourceRoot = [System.IO.Path]::GetPathRoot($sourceItem.FullName).TrimEnd('\')
    if ($sourceFull -ieq $sourceRoot) {
        throw "Non e' possibile archiviare la radice di un'unita': $sourceFull"
    }
    $leaf = $sourceItem.Name
    if ([string]::IsNullOrWhiteSpace($leaf)) {
        throw "Nome cartella sorgente non valido: $sourceFull"
    }

    $outInput = Get-OptionalOption -Parsed $parsed -Names @('out', 'path.out')
    if ($null -eq $outInput) {
        $outFull = $sourceItem.Parent.FullName
    } else {
        $outFull = Get-FullPath $outInput
        if (Test-Path -LiteralPath $outFull -PathType Leaf) {
            throw "La destinazione -out e' un file, non una cartella: $outFull"
        }
        if (-not (Test-Path -LiteralPath $outFull -PathType Container)) {
            New-Item -ItemType Directory -Path $outFull -Force | Out-Null
        }
        $outFull = (Get-Item -LiteralPath $outFull).FullName
    }
    $outFull = $outFull.TrimEnd('\')
    if ($outFull -ieq $sourceFull -or $outFull.StartsWith($sourceFull + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "La cartella di output non puo' essere uguale o interna alla cartella sorgente: $outFull"
    }

    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $archivePath = Join-Path $outFull ("{0}_{1}.7z" -f $leaf, $timestamp)
    if ((Test-Path -LiteralPath $archivePath) -or (Test-Path -LiteralPath ($archivePath + '.001'))) {
        throw "L'archivio esiste gia': $archivePath"
    }

    Write-Host "[3/4] Creazione archivio 7z multivolume (compressione massima, volumi da $gbText GB)..."
    Write-Host "      Output: $archivePath.001"
    $sevenZipArgs = @(
        'a',
        '-t7z',
        '-mx=9',
        '-m0=lzma2:d=256m:fb=273',
        '-ms=on',
        '-mmt=on',
        ("-v" + $gbBytes + 'b'),
        '-bsp1',
        $archivePath,
        $leaf
    )
    Push-Location -LiteralPath $sourceItem.Parent.FullName
    try {
        & $sevenZip @sevenZipArgs
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($code -ne 0) {
        throw "7-Zip ha terminato con codice $code durante la creazione dell'archivio."
    }

    $firstVolume = $archivePath + '.001'
    if (-not (Test-Path -LiteralPath $firstVolume -PathType Leaf)) {
        throw "Primo volume non trovato dopo la creazione: $firstVolume"
    }

    Write-Host "[4/4] Verifica integrita' archivio (7z t)..."
    & $sevenZip t $firstVolume
    $testCode = $LASTEXITCODE
    if ($testCode -ne 0) {
        throw "Verifica 7z t fallita (codice $testCode) su: $firstVolume"
    }

    $archiveLeaf = [System.IO.Path]::GetFileName($archivePath)
    $volumes = @(Get-ChildItem -LiteralPath $outFull -File |
        Where-Object {
            $_.Name.StartsWith($archiveLeaf + '.', [System.StringComparison]::OrdinalIgnoreCase) -and
            $_.Name -match '\.7z\.\d{3}$'
        } |
        Sort-Object Name)
    $totalBytes = ($volumes | Measure-Object -Property Length -Sum).Sum

    Write-Host ""
    Write-Host "Backup completato con successo."
    Write-Host ("  Primo volume : {0}" -f $firstVolume)
    Write-Host ("  Volumi       : {0}" -f $volumes.Count)
    Write-Host ("  Dimensione   : {0:N2} GB" -f ($totalBytes / 1GB))
    exit 0
} catch {
    Write-Host ("ERRORE: " + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
