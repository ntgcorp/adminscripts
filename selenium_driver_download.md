```markdown
# Prompt di Generazione: `selenium_driver_download.ps1`

Crea uno script PowerShell denominato `selenium_driver_download.ps1` per automatizzare il download, l'estrazione e la verifica dell'ambiente SeleniumBasic e ChromeDriver in modalità portabile.

---

## Parametri di Ingresso

Lo script deve accettare due parametri obbligatori posizionali:

1. **`$TargetDir`** (`[string]`, posizione 0): Percorso della cartella di destinazione (es. `C:\seleniumbasic`).
2. **`$ChromeDriverVersion`** (`[string]`, posizione 1): Versione di ChromeDriver richiesta (es. `146` oppure una versione completa come `146.0.7100.0`).

---

## Requisiti Funzionali

### 1. Inizializzazione Ambiente
- Configurare la sicurezza delle connessioni HTTPS abilitando **TLS 1.2** (`[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12`).
- Verificare la presenza della cartella di destinazione `$TargetDir`. Se non esiste, crearla automaticamente.

### 2. Gestione Componenti SeleniumBasic
- Verificare la presenza del file `Selenium.dll` nella cartella `$TargetDir`.
- Se assente:
  1. Scaricare l'installer ufficiale di SeleniumBasic (v2.0.9.0) da GitHub (`https://github.com/florentbr/SeleniumBasic/releases/download/v2.0.9.0/SeleniumBasic-2.0.9.0.exe`) salvandolo nella cartella temporanea dell'utente (`$env:TEMP`).
  2. Eseguire l'estrazione/installazione trasparente direttamente nella cartella `$TargetDir` senza interazione utente utilizzando i flag: `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR="$TargetDir"`.
  3. Rimuovere l'installer temporaneo al termine dell'operazione.

### 3. Risoluzione Versione & Download ChromeDriver
- Se il parametro `$ChromeDriverVersion` contiene solo il numero della major release (es. `146`), interrogare l'endpoint di *Chrome for Testing* (`https://googlechromelabs.github.io/chrome-for-testing/LATEST_RELEASE_<VERSION>`) per recuperare la stringa di versione completa.
- Tentare il download dell'archivio ZIP di ChromeDriver dai seguenti URL con fallback:
  - `https://storage.googleapis.com/chrome-for-testing-public/$fullVersion/win32/chromedriver-win32.zip`
  - `https://storage.googleapis.com/chrome-for-testing-public/$fullVersion/win64/chromedriver-win64.zip`
  - `https://chromedriver.storage.googleapis.com/$fullVersion/chromedriver_win32.zip`
- Scompattare lo ZIP estratto nella cartella `%TEMP%` con `Expand-Archive`.
- Individuare `chromedriver.exe` e copiarlo in `$TargetDir\chromedriver.exe` (sovrascrivendolo se già presente).
- Pulire i file ZIP e le cartelle temporanee create durante il processo.

### 4. Verifica dei File Richiesti
- Al termine dello script, effettuare un controllo di presenza rigoroso sui seguenti **5 file** all'interno di `$TargetDir`:
  1. `chromedriver.exe`
  2. `Selenium.dll`
  3. `Selenium.pdb`
  4. `Selenium32.tlb`
  5. `Selenium64.tlb`
- Mostrare a schermo un report finale sull'esito della verifica.

---

## Formattazione e Regole di Sintassi

- Utilizzare `Write-Host` per l'output a console con codifica a colori per evidenziare lo stato delle operazioni:
  - `Cyan`: Intestazioni e fasi di avanzamento.
  - `Yellow`: Parametri, avvisi ed estrazioni in corso.
  - `Green`: Esiti positivi, completamento e file confermati.
  - `Red`: Errori di download o file mancanti.
- **Sintassi delle variabili nei messaggi**: Per evitare l'errore PowerShell `InvalidVariableReferenceWithDrive`, ogni volta che il nome della variabile `$TargetDir` è seguito dai due punti `:`, racchiuderlo obbligatoriamente tra parentesi graffe: `${TargetDir}:`.

---

## Esempio di Comando di Test

```cmd
call ps_start "selenium_driver_download.ps1" C:\seleniumbasic 146

```

```

```