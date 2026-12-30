#requires -Version 5.1
<#
.SYNOPSIS
    Estrae un archivio 7z multivolume, converte il file VMDK in RAW con
    qemu-img.exe (QEMU per Windows) e scrive l'immagine RAW sul disco fisico
    indicato con -dest (numero di disco).

.DESCRIPTION
    Lingua: italiano se la lingua di visualizzazione del PC e' italiana,
    altrimenti inglese.

    Verifiche preliminari:
      - 7z.exe ufficiale (con 7z.dll nella stessa cartella) presente e funzionante;
      - qemu-img.exe di QEMU per Windows presente, funzionante e con supporto VMDK;
      - archivio verificato con "7z t" prima dell'estrazione solo se richiesto con -test7z;
      - -dest deve essere il numero di un disco fisico (es. 1, 2, 3), non quello
        del sistema operativo e non read-only/offline; i dischi disponibili sono
        mostrati con "diskpart list disk" e la scrittura richiede conferma y/n
        (i volumi vengono bloccati e smontati prima della scrittura);
      - -path.temp non deve trovarsi sullo stesso disco fisico di -dest;
      - la scrittura sul disco fisico avviene con "qemu-img convert -p -n -f raw
        -O raw"; prima dell'uso eseguire una volta sola sul PC, come
        amministratore: "ps_start admin_alienpc_allow_qemu.ps1 <cartella_qemu>".

.ESEMPIO
    powershell -ExecutionPolicy Bypass -File .\admin_alienpc_restore.ps1 ^
        -archive "D:\backup\alienpc_20261230_120000.7z.001" ^
        -path.7z "C:\Program Files\7-Zip" ^
        -path.temp "C:\work\temp" ^
        -vmdk "alienpc.vmdk" ^
        -path.qemu "C:\Program Files\qemu" ^
        -dest 1

    Parametri facoltativi:
      -force     consente di estrarre in una -path.temp non vuota
      -test7z    esegue il test dell'archivio (7z t) prima dell'estrazione
      -yes       salta la richiesta di conferma interattiva
      -keepraw   conserva il file RAW convertito al termine
      -pause     pausa ad ogni fase, mostrando la fase in corso
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Localizzazione: italiano se il PC ha lingua italiana, altrimenti inglese.
# ---------------------------------------------------------------------------
$script:Lang = 'en'
try {
    $uiCulture = [System.Globalization.CultureInfo]::CurrentUICulture
    if ($null -ne $uiCulture -and $uiCulture.TwoLetterISOLanguageName -ieq 'it') {
        $script:Lang = 'it'
    }
} catch {
    $script:Lang = 'en'
}
$script:PauseEnabled = $false

$script:Text = @{
    it = @{
        'usage' = @'
Uso: admin_alienpc_restore.ps1 -archive <file.7z.001> -path.7z <cartella_7zip> -path.temp <cartella_estrazione> -vmdk <nome_o_percorso.vmdk> -path.qemu <cartella_qemu> -dest <numero_disco>

Parametri:
  -archive <percorso>    Primo volume dell'archivio multivolume (es. backup.7z.001),
                         il .7z base oppure la cartella che contiene un solo *.7z.001.
  -path.7z <percorso>    Cartella che contiene 7z.exe e 7z.dll ufficiali di 7-Zip
                         (oppure percorso completo di 7z.exe).
  -path.temp <cartella>  Cartella in cui estrarre l'archivio e creare il RAW temporaneo.
                         Deve trovarsi su un disco fisico diverso da -dest.
  -vmdk <nome|percorso>  Nome del file VMDK da cercare dopo l'estrazione, oppure
                         percorso del file (assoluto o relativo a -path.temp).
  -path.qemu <percorso>  Cartella che contiene qemu-img.exe di QEMU per Windows
                         (oppure percorso completo di qemu-img.exe).
  -dest <numero>         Numero del disco fisico di destinazione (es. 1, 2, 3).
                         Non puo' essere il disco del sistema operativo.
                         I dischi disponibili sono mostrati con diskpart list disk.

Opzioni:
  -force                 Permette di usare una -path.temp non vuota (sovrascrive).
  -test7z                Esegue il test dell'archivio (7z t) prima dell'estrazione.
  -yes                   Salta la conferma interattiva.
  -keepraw               Conserva il file RAW convertito al termine.
  -pause                 Fa una pausa prima di ogni fase, mostrando la fase in corso.
  -help                  Mostra questa guida.

Setup richiesto (una volta sola sul PC, come amministratore):
  ps_start admin_alienpc_allow_qemu.ps1 <cartella_qemu>

Esempio:
  powershell -ExecutionPolicy Bypass -File .\admin_alienpc_restore.ps1 -archive "D:\backup\alienpc.7z.001" -path.7z "C:\Program Files\7-Zip" -path.temp "C:\work\temp" -vmdk "alienpc.vmdk" -path.qemu "C:\Program Files\qemu" -dest 1
'@
        'phase_label' = 'Fase'
        'pause_prompt' = 'Premere INVIO per continuare...'
        'pause_final' = 'Premere INVIO per uscire...'
        'startup_warning' = @'
ATTENZIONE: questo script esegue OPERAZIONI DISTRUTTIVE sul disco di destinazione.
Tutti i dati del disco fisico indicato con -dest saranno sovrascritti.
Verificare con attenzione le domande e le conferme proposte durante i passaggi.
'@
        'setup_warning' = @'
IMPORTANTE: prima di eseguire questo script, sul PC deve essere stato eseguito
UNA VOLTA SOLA come amministratore il setup di autorizzazione:
    ps_start admin_alienpc_allow_qemu.ps1 <cartella_qemu>
Solo dopo e' possibile usare ps_start admin_alienpc_restore.ps1 con i parametri.
'@
        'setup_prompt' = 'Confermare di aver eseguito il setup una volta sola sul PC da amministratore. Proseguire? (y/n)'
        'phase1' = 'Verifica privilegi di amministratore...'
        'phase2' = 'Verifica installazione 7-Zip ufficiale e QEMU...'
        'phase3' = 'Controllo archivio, cartella temporanea e disco di destinazione...'
        'phase4' = "Verifica integrita' archivio multivolume (7z t)..."
        'skip_7z_test' = '      Test 7z saltato (usare -test7z per eseguirlo prima di estrarre).'
        'phase5' = 'Estrazione archivio in: {0}'
        'phase6' = "Ricerca del file VMDK '{0}'..."
        'phase7' = 'Ispezione immagine VMDK con qemu-img...'
        'phase8' = 'Conversione VMDK -> RAW con qemu-img...'
        'phase9' = 'Scrittura immagine RAW sul disco fisico {0}...'

        'err_unrecognized_arg' = 'Argomento non riconosciuto: {0}'
        'err_missing_value' = "Valore mancante per l'opzione -{0}"
        'err_empty_value' = 'Valore vuoto per {0}'
        'err_missing_param' = 'Parametro obbligatorio mancante: {0}'
        'err_admin_required' = 'Eseguire lo script come amministratore (sono richiesti accesso raw ai dischi e blocco volumi).'
        'err_vmdk_path_missing' = 'File VMDK non trovato al percorso indicato: {0} (controllare il contenuto dell''archivio estratto).'
        'err_7zip_path_invalid' = 'Percorso di 7-Zip non valido.'
        'err_7zip_not_7z' = "Il file indicato non e' 7z.exe: {0}"
        'err_7zip_not_found_in' = '7z.exe non trovato in: {0}'
        'err_7zip_exe_missing' = '7z.exe non trovato: {0}'
        'err_7zip_dll_missing' = "7z.dll non trovato accanto a 7z.exe ({0}). Installare 7-Zip ufficiale da https://www.7-zip.org/."
        'err_7zip_invalid' = '7z.exe non valido o non funzionante: {0} (codice {1})'
        'err_qemu_path_invalid' = 'Percorso di QEMU non valido.'
        'err_qemu_not_qemuimg' = "Il file indicato non e' qemu-img.exe: {0}"
        'err_qemu_not_found_in' = 'qemu-img.exe non trovato in: {0}'
        'err_qemu_exe_missing' = 'qemu-img.exe non trovato: {0}'
        'err_qemu_invalid' = 'qemu-img.exe non valido o non funzionante: {0}'
        'err_qemu_old' = 'Versione di qemu-img troppo vecchia ({0}.{1}): richiesta QEMU >= 2.0.'
        'err_qemu_help' = 'Impossibile eseguire qemu-img.exe --help (codice {0}).'
        'err_qemu_no_vmdk' = 'Questo qemu-img.exe non supporta il formato VMDK.'
        'err_archive_folder_none' = 'Nessun primo volume *.7z.001 trovato nella cartella: {0}'
        'err_archive_folder_multi' = "Piu' archivi multivolume nella cartella {0} : specificare il file .7z.001."
        'err_archive_not_found' = 'Archivio non trovato: {0}'
        'err_archive_invalid' = "File non valido: specificare il primo volume .7z.001 (o il .7z base). Percorso: {0}"
        'err_dest_invalid' = "Valore -dest non valido ('{0}'). Usare un numero di disco fisico (es. 1, 2, 3)."
        'err_dest_not_found' = 'Disco fisico {0} non trovato.'
        'err_dest_disk_system' = 'Il disco fisico {0} contiene il sistema operativo di avvio: operazione rifiutata.'
        'err_dest_readonly' = "Il disco fisico {0} e' in sola lettura."
        'err_dest_offline' = "Il disco fisico {0} e' offline."
        'err_dest_disk_has_sys' = "Il disco fisico {0} contiene l'unita' di sistema {1}: operazione rifiutata."
        'err_temp_is_file' = "path.temp e' un file, non una cartella: {0}"
        'err_temp_not_empty' = "La cartella path.temp non e' vuota: {0} ({1} elementi: {2}). Usare -force per sovrascrivere."
        'err_temp_root' = "path.temp non puo' essere la radice di un'unita': {0}"
        'err_temp_same_disk' = 'La cartella path.temp si trova sullo stesso disco fisico della destinazione ({0}): scegliere una cartella su un altro disco.'
        'err_7z_test_failed' = 'Verifica 7z t fallita (codice {0}) su: {1}'
        'err_7z_extract_failed' = 'Estrazione 7z fallita (codice {0}).'
        'err_vmdk_not_found' = "File VMDK '{0}' non trovato in: {1}"
        'err_vmdk_multiple' = "Trovati piu' file VMDK con nome '{0}': {1}"
        'err_qemu_info_failed' = 'qemu-img info fallito (codice {0}) su: {1}'
        'err_qemu_info_parse' = "Impossibile interpretare l'output di qemu-img info: {0}"
        'err_vmdk_bad_format' = "Il file '{0}' non e' un VMDK valido (formato rilevato: '{1}')."
        'err_qemu_info_nosize' = 'qemu-img info non ha restituito virtual-size per: {0}'
        'err_bad_virtual_size' = 'Dimensione virtuale VMDK non valida: {0}'
        'err_image_too_big' = "L'immagine ({0:N2} GB) e' piu' grande del disco fisico di destinazione {1} ({2:N2} GB)."
        'err_no_space' = 'Spazio libero insufficiente in {0}: necessario {1:N2} GB, disponibile {2:N2} GB.'
        'warn_no_space_check' = '      ATTENZIONE: spazio libero su {0} non verificabile.'
        'warn_no_volumes' = "      ATTENZIONE: nessun volume montato rilevato sul disco fisico {0}; se il disco e' in uso o protetto da scrittura, la scrittura potrebbe essere negata."
        'err_raw_exists' = "File RAW temporaneo gia' esistente: {0}"
        'err_convert_failed' = 'qemu-img convert fallito (codice {0}).'
        'err_raw_not_created' = 'File RAW non creato: {0}'
        'err_raw_empty' = 'File RAW vuoto: {0}'
        'err_raw_too_big' = "Il file RAW ({0:N2} GB) e' piu' grande del disco fisico di destinazione {1} ({2:N2} GB)."
        'err_disk_system_after' = 'Il disco fisico {0} contiene il sistema operativo: scrittura interrotta.'
        'err_lock_volume' = "Impossibile bloccare/smontare il volume {0} (unita' occupata o bloccata): {1}"
        'err_open_physical' = 'Impossibile aprire il disco fisico {0} per la scrittura: {1}'
        'err_write_physical_failed' = "qemu-img convert fallito durante la scrittura sul disco fisico {0} (codice {1}). Se la scrittura e' stata negata, eseguire prima il setup come amministratore: ps_start admin_alienpc_allow_qemu.ps1 <cartella_qemu>"
        'err_write_physical_access' = "Scrittura negata sul disco fisico {0} all'offset {1}: accesso al percorso negato. Possibili cause: volume del disco montato o in uso, disco protetto da scrittura, disco in uso da un altro servizio. Verificare con 'diskpart list disk' e chiudere eventuali programmi che usano il disco."
        'err_write_physical_io' = 'Errore di scrittura sul disco fisico {0} all''offset {1}: {2}'
        'warn_remove_raw' = 'ATTENZIONE: impossibile rimuovere il RAW temporaneo {0}: {1}'

        'fmt_archive' = '      Archivio    : {0}'
        'fmt_dest' = '      Destinazione: disco fisico {0} ({1}, {2:N2} GB)'
        'fmt_vmdk' = '      VMDK        : {0}'
        'fmt_raw_created' = '      RAW creato  : {0} ({1:N2} GB)'
        'fmt_volumes' = '      Volumi da bloccare/smontare: {0}'
        'cmd_echo' = '      Eseguo: {0}'
        'fmt_progress' = '      Scrittura disco: {0}%'
        'summary_title' = 'RIEPILOGO OPERAZIONE DISTRUTTIVA:'
        'summary_archive' = '  Archivio         : {0}'
        'summary_vmdk' = '  VMDK             : {0}'
        'summary_raw_size' = '  Dimensione RAW   : {0:N2} GB'
        'summary_dest' = '  Destinazione     : disco fisico {0} ({1})'
        'disk_list_title' = '      Dischi disponibili (diskpart list disk):'
        'warn_diskpart_missing' = '      ATTENZIONE: diskpart.exe non trovato, elenco dischi non disponibile.'
        'warn_diskpart_failed' = '      ATTENZIONE: impossibile eseguire diskpart list disk: {0}'
        'confirm_prompt' = 'TUTTI I DATI DEL DISCO FISICO {0} SARANNO SOVRASCRITTI. Confermare la scrittura sul disco fisico {0}? (y/n)'
        'cancelled' = 'Operazione annullata.'
        'success' = 'Restore completato con successo sul disco fisico {0}.'
        'success_note1' = '1. I volumi del disco di destinazione sono stati smontati: riavviare il sistema prima di usarlo.'
        'success_note2' = '2. Verificare che il sistema avviato dal disco ripristinato parta correttamente.'
        'raw_kept' = 'File RAW conservato in: {0}'
        'error_prefix' = 'ERRORE: {0}'
        'raw_left' = "Il RAW temporaneo e' rimasto in: {0}"
    }
    en = @{
        'usage' = @'
Usage: admin_alienpc_restore.ps1 -archive <file.7z.001> -path.7z <7zip_folder> -path.temp <extract_folder> -vmdk <name_or_path.vmdk> -path.qemu <qemu_folder> -dest <disk_number>

Parameters:
  -archive <path>      First volume of the multivolume archive (e.g. backup.7z.001),
                       the base .7z file, or a folder containing a single *.7z.001.
  -path.7z <path>      Folder containing the official 7-Zip 7z.exe and 7z.dll
                       (or full path to 7z.exe).
  -path.temp <folder>  Folder where the archive is extracted and the temporary RAW
                       file is created. Must be on a different physical disk than -dest.
  -vmdk <name|path>    VMDK file name to search after extraction, or file path
                       (absolute or relative to -path.temp).
  -path.qemu <path>    Folder containing qemu-img.exe of QEMU for Windows
                       (or full path to qemu-img.exe).
  -dest <number>       Number of the destination physical disk (e.g. 1, 2, 3).
                       It cannot be the operating system disk.
                       Available disks are listed with diskpart list disk.

Options:
  -force               Allows using a non-empty -path.temp (overwrites).
  -test7z              Runs the archive test (7z t) before extraction.
  -yes                 Skips the interactive confirmation.
  -keepraw             Keeps the converted RAW file at the end.
  -pause               Pauses before every phase, showing the current phase.
  -help                Shows this help.

Required setup (once only on the PC, as Administrator):
  ps_start admin_alienpc_allow_qemu.ps1 <qemu_folder>

Example:
  powershell -ExecutionPolicy Bypass -File .\admin_alienpc_restore.ps1 -archive "D:\backup\alienpc.7z.001" -path.7z "C:\Program Files\7-Zip" -path.temp "C:\work\temp" -vmdk "alienpc.vmdk" -path.qemu "C:\Program Files\qemu" -dest 1
'@
        'phase_label' = 'Phase'
        'pause_prompt' = 'Press ENTER to continue...'
        'pause_final' = 'Press ENTER to exit...'
        'startup_warning' = @'
WARNING: this script performs DESTRUCTIVE OPERATIONS on the destination disk.
All data on the physical disk specified with -dest will be overwritten.
Carefully check the questions and confirmations asked during the steps.
'@
        'setup_warning' = @'
IMPORTANT: before running this script, the authorization setup must have been
run ONCE ONLY on this PC as Administrator:
    ps_start admin_alienpc_allow_qemu.ps1 <qemu_folder>
Only after that can ps_start admin_alienpc_restore.ps1 be used with its parameters.
'@
        'setup_prompt' = 'Confirm that the setup has been run once on this PC as Administrator. Continue? (y/n)'
        'phase1' = 'Checking administrator privileges...'
        'phase2' = 'Checking official 7-Zip and QEMU installation...'
        'phase3' = 'Checking archive, temporary folder and destination disk...'
        'phase4' = 'Verifying multivolume archive integrity (7z t)...'
        'skip_7z_test' = '      7z test skipped (use -test7z to run it before extracting).'
        'phase5' = 'Extracting archive to: {0}'
        'phase6' = "Searching for VMDK file '{0}'..."
        'phase7' = 'Inspecting VMDK image with qemu-img...'
        'phase8' = 'Converting VMDK -> RAW with qemu-img...'
        'phase9' = 'Writing RAW image to physical disk {0}...'

        'err_unrecognized_arg' = 'Unrecognized argument: {0}'
        'err_missing_value' = 'Missing value for option -{0}'
        'err_empty_value' = 'Empty value for {0}'
        'err_missing_param' = 'Missing required parameter: {0}'
        'err_admin_required' = 'Run this script as Administrator (raw disk access and volume locking are required).'
        'err_vmdk_path_missing' = 'VMDK file not found at the specified path: {0} (check the contents of the extracted archive).'
        'err_7zip_path_invalid' = 'Invalid 7-Zip path.'
        'err_7zip_not_7z' = 'The specified file is not 7z.exe: {0}'
        'err_7zip_not_found_in' = '7z.exe not found in: {0}'
        'err_7zip_exe_missing' = '7z.exe not found: {0}'
        'err_7zip_dll_missing' = '7z.dll not found next to 7z.exe ({0}). Install the official 7-Zip from https://www.7-zip.org/.'
        'err_7zip_invalid' = '7z.exe is not valid or not working: {0} (code {1})'
        'err_qemu_path_invalid' = 'Invalid QEMU path.'
        'err_qemu_not_qemuimg' = 'The specified file is not qemu-img.exe: {0}'
        'err_qemu_not_found_in' = 'qemu-img.exe not found in: {0}'
        'err_qemu_exe_missing' = 'qemu-img.exe not found: {0}'
        'err_qemu_invalid' = 'qemu-img.exe is not valid or not working: {0}'
        'err_qemu_old' = 'qemu-img version is too old ({0}.{1}): QEMU >= 2.0 is required.'
        'err_qemu_help' = 'Unable to run qemu-img.exe --help (code {0}).'
        'err_qemu_no_vmdk' = 'This qemu-img.exe does not support the VMDK format.'
        'err_archive_folder_none' = 'No first volume *.7z.001 found in folder: {0}'
        'err_archive_folder_multi' = 'Multiple multivolume archives found in folder {0} : specify the .7z.001 file.'
        'err_archive_not_found' = 'Archive not found: {0}'
        'err_archive_invalid' = 'Invalid file: specify the first volume .7z.001 (or the base .7z). Path: {0}'
        'err_dest_invalid' = "Invalid -dest value ('{0}'). Use a physical disk number (e.g. 1, 2, 3)."
        'err_dest_not_found' = 'Physical disk {0} not found.'
        'err_dest_disk_system' = 'Physical disk {0} contains the boot operating system: operation refused.'
        'err_dest_readonly' = 'Physical disk {0} is read-only.'
        'err_dest_offline' = 'Physical disk {0} is offline.'
        'err_dest_disk_has_sys' = 'Physical disk {0} contains the system drive {1}: operation refused.'
        'err_temp_is_file' = 'path.temp is a file, not a folder: {0}'
        'err_temp_not_empty' = 'path.temp folder is not empty: {0} ({1} item(s): {2}). Use -force to overwrite.'
        'err_temp_root' = 'path.temp cannot be the root of a drive: {0}'
        'err_temp_same_disk' = 'path.temp is on the same physical disk as the destination ({0}): choose a folder on another disk.'
        'err_7z_test_failed' = '7z t verification failed (code {0}) on: {1}'
        'err_7z_extract_failed' = '7z extraction failed (code {0}).'
        'err_vmdk_not_found' = "VMDK file '{0}' not found in: {1}"
        'err_vmdk_multiple' = "Multiple VMDK files named '{0}' found: {1}"
        'err_qemu_info_failed' = 'qemu-img info failed (code {0}) on: {1}'
        'err_qemu_info_parse' = 'Unable to parse qemu-img info output: {0}'
        'err_vmdk_bad_format' = "File '{0}' is not a valid VMDK (detected format: '{1}')."
        'err_qemu_info_nosize' = 'qemu-img info did not return virtual-size for: {0}'
        'err_bad_virtual_size' = 'Invalid VMDK virtual size: {0}'
        'err_image_too_big' = 'The image ({0:N2} GB) is larger than the destination physical disk {1} ({2:N2} GB).'
        'err_no_space' = 'Not enough free space on {0}: needed {1:N2} GB, available {2:N2} GB.'
        'warn_no_space_check' = '      WARNING: free space on {0} cannot be verified.'
        'warn_no_volumes' = '      WARNING: no mounted volumes found on physical disk {0}; if the disk is in use or write-protected, writing may be denied.'
        'err_raw_exists' = 'Temporary RAW file already exists: {0}'
        'err_convert_failed' = 'qemu-img convert failed (code {0}).'
        'err_raw_not_created' = 'RAW file not created: {0}'
        'err_raw_empty' = 'RAW file is empty: {0}'
        'err_raw_too_big' = 'The RAW file ({0:N2} GB) is larger than the destination physical disk {1} ({2:N2} GB).'
        'err_disk_system_after' = 'Physical disk {0} contains the operating system: write interrupted.'
        'err_lock_volume' = 'Unable to lock/dismount volume {0} (drive busy or locked): {1}'
        'err_open_physical' = 'Unable to open physical disk {0} for writing: {1}'
        'err_write_physical_failed' = "qemu-img convert failed while writing to physical disk {0} (code {1}). If writing was denied, run the setup first as Administrator: ps_start admin_alienpc_allow_qemu.ps1 <qemu_folder>"
        'err_write_physical_access' = "Write denied on physical disk {0} at offset {1}: access to the path is denied. Possible causes: a volume on the disk is mounted or in use, the disk is write-protected, or it is in use by another service. Check with 'diskpart list disk' and close any program using the disk."
        'err_write_physical_io' = 'Write error on physical disk {0} at offset {1}: {2}'
        'warn_remove_raw' = 'WARNING: unable to remove temporary RAW file {0}: {1}'

        'fmt_archive' = '      Archive     : {0}'
        'fmt_dest' = '      Destination : physical disk {0} ({1}, {2:N2} GB)'
        'fmt_vmdk' = '      VMDK        : {0}'
        'fmt_raw_created' = '      RAW created : {0} ({1:N2} GB)'
        'fmt_volumes' = '      Volumes to lock/dismount: {0}'
        'cmd_echo' = '      Running: {0}'
        'fmt_progress' = '      Writing disk: {0}%'
        'summary_title' = 'DESTRUCTIVE OPERATION SUMMARY:'
        'summary_archive' = '  Archive          : {0}'
        'summary_vmdk' = '  VMDK             : {0}'
        'summary_raw_size' = '  RAW size         : {0:N2} GB'
        'summary_dest' = '  Destination      : physical disk {0} ({1})'
        'disk_list_title' = '      Available disks (diskpart list disk):'
        'warn_diskpart_missing' = '      WARNING: diskpart.exe not found, disk list not available.'
        'warn_diskpart_failed' = '      WARNING: unable to run diskpart list disk: {0}'
        'confirm_prompt' = 'ALL DATA ON PHYSICAL DISK {0} WILL BE OVERWRITTEN. Confirm writing to physical disk {0}? (y/n)'
        'cancelled' = 'Operation cancelled.'
        'success' = 'Restore completed successfully on physical disk {0}.'
        'success_note1' = '1. Destination disk volumes have been dismounted: restart the system before using it.'
        'success_note2' = '2. Verify that the system restored on the disk boots correctly.'
        'raw_kept' = 'RAW file kept at: {0}'
        'error_prefix' = 'ERROR: {0}'
        'raw_left' = 'Temporary RAW file left at: {0}'
    }
}

function Msg {
    param(
        [string]$Key,
        [object[]]$Arguments
    )
    $table = $script:Text[$script:Lang]
    if (-not $table.ContainsKey($Key)) {
        $table = $script:Text['en']
    }
    if (-not $table.ContainsKey($Key)) {
        return $Key
    }
    $text = $table[$Key]
    if ($null -eq $Arguments -or $Arguments.Count -eq 0) {
        return $text
    }
    return ($text -f $Arguments)
}

if (-not ('AlienPcRawDisk' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class AlienPcRawDisk
{
    private const uint GENERIC_READ = 0x80000000;
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 0x00000001;
    private const uint FILE_SHARE_WRITE = 0x00000002;
    private const uint OPEN_EXISTING = 3;
    private const uint FSCTL_LOCK_VOLUME = 0x00090018;
    private const uint FSCTL_DISMOUNT_VOLUME = 0x00090020;

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern SafeFileHandle CreateFileW(
        string lpFileName,
        uint dwDesiredAccess,
        uint dwShareMode,
        IntPtr lpSecurityAttributes,
        uint dwCreationDisposition,
        uint dwFlagsAndAttributes,
        IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DeviceIoControl(
        SafeFileHandle hDevice,
        uint dwIoControlCode,
        IntPtr lpInBuffer,
        uint nInBufferSize,
        IntPtr lpOutBuffer,
        uint nOutBufferSize,
        out uint lpBytesReturned,
        IntPtr lpOverlapped);

    public static SafeFileHandle LockAndDismountVolume(string volumePath, int maxAttempts, int delayMs, out string error)
    {
        error = null;
        for (int attempt = 1; attempt <= maxAttempts; attempt++)
        {
            SafeFileHandle handle = CreateFileW(
                volumePath,
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                IntPtr.Zero,
                OPEN_EXISTING,
                0,
                IntPtr.Zero);

            if (handle.IsInvalid)
            {
                int err = Marshal.GetLastWin32Error();
                error = "CreateFile su " + volumePath + " fallita (Win32 " + err + ")";
                handle.Dispose();
            }
            else
            {
                uint bytesReturned;
                bool locked = DeviceIoControl(handle, FSCTL_LOCK_VOLUME, IntPtr.Zero, 0, IntPtr.Zero, 0, out bytesReturned, IntPtr.Zero);
                if (locked)
                {
                    bool dismounted = DeviceIoControl(handle, FSCTL_DISMOUNT_VOLUME, IntPtr.Zero, 0, IntPtr.Zero, 0, out bytesReturned, IntPtr.Zero);
                    if (dismounted)
                    {
                        error = null;
                        return handle;
                    }
                    error = "Dismount di " + volumePath + " fallito (Win32 " + Marshal.GetLastWin32Error() + ")";
                }
                else
                {
                    error = "Lock di " + volumePath + " fallito (Win32 " + Marshal.GetLastWin32Error() + ")";
                }
                handle.Dispose();
            }
            if (attempt < maxAttempts)
            {
                System.Threading.Thread.Sleep(delayMs);
            }
        }
        return null;
    }
}
"@
}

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
        # PowerShell spezza "-path.7z" (e simili) in due argomenti: "-path" e ".7z".
        if ($token -eq '-path' -and ($i + 1) -lt $Argv.Count) {
            $suffix = [string]$Argv[$i + 1]
            if ($suffix -match '^\.[A-Za-z0-9]+$') {
                $optionName = ('path' + $suffix.ToLowerInvariant())
                if (($i + 2) -ge $Argv.Count) {
                    throw (Msg 'err_missing_value' $optionName)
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
                throw (Msg 'err_missing_value' $name)
            }
            $values[$key] = $Argv[$i + 1]
            $i += 2
            continue
        }
        throw (Msg 'err_unrecognized_arg' $token)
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
                throw (Msg 'err_empty_value' $Description)
            }
            return $text.Trim()
        }
    }
    throw (Msg 'err_missing_param' $Description)
}

function Get-FullPath {
    param([string]$InputPath)
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InputPath)
}

function Format-CommandLine {
    param(
        [string]$FilePath,
        [string[]]$Arguments
    )
    $parts = New-Object System.Collections.Generic.List[string]
    if ($FilePath.IndexOfAny([char[]]@(' ', "`t")) -ge 0) {
        $parts.Add('"' + $FilePath + '"')
    } else {
        $parts.Add($FilePath)
    }
    if ($null -ne $Arguments) {
        foreach ($arg in $Arguments) {
            $argText = [string]$arg
            if ($argText.Length -eq 0) {
                $parts.Add('""')
            } elseif ($argText.IndexOfAny([char[]]@(' ', "`t", '"')) -ge 0) {
                $parts.Add('"' + ($argText -replace '"', '\"') + '"')
            } else {
                $parts.Add($argText)
            }
        }
    }
    return ($parts -join ' ')
}

function Write-ExternalCommand {
    param(
        [string]$FilePath,
        [string[]]$Arguments
    )
    $cmdLine = Format-CommandLine -FilePath $FilePath -Arguments $Arguments
    Write-Host (Msg 'cmd_echo' $cmdLine)
}

function Test-IsAdministrator {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Phase {
    param(
        [int]$Number,
        [int]$Total,
        [string]$TitleKey,
        [object[]]$TitleArgs
    )
    $title = Msg $TitleKey $TitleArgs
    Write-Host ("[{0} {1}/{2}] {3}" -f (Msg 'phase_label'), $Number, $Total, $title)
    if ($script:PauseEnabled) {
        [void](Read-Host (Msg 'pause_prompt'))
    }
}

function Invoke-FinalPause {
    if ($script:PauseEnabled) {
        [void](Read-Host (Msg 'pause_final'))
    }
}

function Resolve-SevenZip {
    param([string]$PathInput)
    if ([string]::IsNullOrWhiteSpace($PathInput)) {
        throw (Msg 'err_7zip_path_invalid')
    }
    $full = Get-FullPath $PathInput
    $exePath = $null
    if (Test-Path -LiteralPath $full -PathType Container) {
        $exePath = Join-Path $full '7z.exe'
    } elseif (Test-Path -LiteralPath $full -PathType Leaf) {
        $item = Get-Item -LiteralPath $full
        if ($item.Name -ine '7z.exe') {
            throw (Msg 'err_7zip_not_7z' $item.FullName)
        }
        $exePath = $item.FullName
    } else {
        throw (Msg 'err_7zip_not_found_in' $full)
    }
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        throw (Msg 'err_7zip_exe_missing' $exePath)
    }
    $exeDir = [System.IO.Path]::GetDirectoryName($exePath)
    $dllPath = Join-Path $exeDir '7z.dll'
    if (-not (Test-Path -LiteralPath $dllPath -PathType Leaf)) {
        throw (Msg 'err_7zip_dll_missing' $exeDir)
    }
    Write-ExternalCommand -FilePath $exePath -Arguments @('i')
    $infoText = (& $exePath i 2>&1 | Out-String)
    $code = $LASTEXITCODE
    if ($code -ne 0 -or $infoText -notmatch '7-Zip') {
        throw (Msg 'err_7zip_invalid' @($exePath, $code))
    }
    return $exePath
}

function Resolve-QemuImg {
    param([string]$PathInput)
    if ([string]::IsNullOrWhiteSpace($PathInput)) {
        throw (Msg 'err_qemu_path_invalid')
    }
    $full = Get-FullPath $PathInput
    $exePath = $null
    if (Test-Path -LiteralPath $full -PathType Container) {
        $exePath = Join-Path $full 'qemu-img.exe'
    } elseif (Test-Path -LiteralPath $full -PathType Leaf) {
        $item = Get-Item -LiteralPath $full
        if ($item.Name -ine 'qemu-img.exe') {
            throw (Msg 'err_qemu_not_qemuimg' $item.FullName)
        }
        $exePath = $item.FullName
    } else {
        throw (Msg 'err_qemu_not_found_in' $full)
    }
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        throw (Msg 'err_qemu_exe_missing' $exePath)
    }
    Write-ExternalCommand -FilePath $exePath -Arguments @('--version')
    $versionText = (& $exePath --version 2>&1 | Out-String)
    $code = $LASTEXITCODE
    if ($code -ne 0 -or $versionText -notmatch 'qemu-img version\s+(\d+)\.(\d+)') {
        throw (Msg 'err_qemu_invalid' $exePath)
    }
    $major = [int]$Matches[1]
    $minor = [int]$Matches[2]
    if ($major -lt 2) {
        throw (Msg 'err_qemu_old' @($major, $minor))
    }
    Write-ExternalCommand -FilePath $exePath -Arguments @('--help')
    $helpText = (& $exePath --help 2>&1 | Out-String)
    $helpCode = $LASTEXITCODE
    if ($helpCode -ne 0) {
        throw (Msg 'err_qemu_help' $helpCode)
    }
    if ($helpText -match 'Supported formats:' -and $helpText -notmatch '(?i)\bvmdk\b') {
        throw (Msg 'err_qemu_no_vmdk')
    }
    return $exePath
}

function Resolve-ArchiveFirstVolume {
    param([string]$PathInput)
    $full = Get-FullPath $PathInput
    if (Test-Path -LiteralPath $full -PathType Container) {
        $candidates = @(Get-ChildItem -LiteralPath $full -File | Where-Object { $_.Name -match '\.7z\.001$' })
        if ($candidates.Count -eq 0) {
            throw (Msg 'err_archive_folder_none' $full)
        }
        if ($candidates.Count -gt 1) {
            throw (Msg 'err_archive_folder_multi' $full)
        }
        return $candidates[0].FullName
    }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        $with001 = $full + '.001'
        if (Test-Path -LiteralPath $with001 -PathType Leaf) {
            return (Get-Item -LiteralPath $with001).FullName
        }
        throw (Msg 'err_archive_not_found' $full)
    }
    $item = Get-Item -LiteralPath $full
    if ($item.Name -match '\.7z\.001$') {
        return $item.FullName
    }
    $candidate001 = $item.FullName + '.001'
    if (Test-Path -LiteralPath $candidate001 -PathType Leaf) {
        return (Get-Item -LiteralPath $candidate001).FullName
    }
    if ($item.Extension -ieq '.7z') {
        return $item.FullName
    }
    throw (Msg 'err_archive_invalid' $item.FullName)
}

function Get-SystemDriveLetter {
    $sysDrive = $env:SystemDrive
    if ([string]::IsNullOrWhiteSpace($sysDrive)) {
        $sysDrive = $env:SystemRoot
    }
    return $sysDrive.Substring(0, 1).ToUpperInvariant()
}

function Resolve-DestinationDisk {
    param([string]$DestInput)
    $text = $DestInput.Trim()
    $diskNumber = 0
    if ($text -notmatch '^\d+$' -or -not [int]::TryParse($text, [ref]$diskNumber)) {
        throw (Msg 'err_dest_invalid' $DestInput)
    }
    $disk = $null
    try {
        $disk = Get-Disk -Number $diskNumber -ErrorAction Stop
    } catch {
        throw (Msg 'err_dest_not_found' $diskNumber)
    }
    if ($null -eq $disk) {
        throw (Msg 'err_dest_not_found' $diskNumber)
    }
    if ($disk.IsSystem -or $disk.IsBoot) {
        throw (Msg 'err_dest_disk_system' $diskNumber)
    }
    if ($disk.IsReadOnly) {
        throw (Msg 'err_dest_readonly' $diskNumber)
    }
    if ($disk.IsOffline) {
        throw (Msg 'err_dest_offline' $diskNumber)
    }
    $sysLetter = Get-SystemDriveLetter
    $partitions = @(Get-Partition -DiskNumber $diskNumber -ErrorAction Stop)
    foreach ($part in $partitions) {
        $driveLetter = ''
        if ($null -ne $part.DriveLetter) {
            $driveLetter = ([string]$part.DriveLetter).Trim()
        }
        if ($driveLetter -match '^[A-Za-z]$' -and $driveLetter.ToUpperInvariant() -eq $sysLetter) {
            throw (Msg 'err_dest_disk_has_sys' @($diskNumber, $sysLetter))
        }
    }
    return [pscustomobject]@{
        DiskNumber = $diskNumber
        Disk       = $disk
        Partitions = $partitions
    }
}

function Show-DiskList {
    $diskpartExe = Join-Path $env:SystemRoot 'System32\diskpart.exe'
    if (-not (Test-Path -LiteralPath $diskpartExe -PathType Leaf)) {
        Write-Host (Msg 'warn_diskpart_missing') -ForegroundColor Yellow
        return
    }
    Write-Host (Msg 'cmd_echo' ('echo list disk | "' + $diskpartExe + '"'))
    $stdout = ''
    $stderr = ''
    $exitCode = -1
    $proc = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $diskpartExe
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        $proc.StandardInput.WriteLine('list disk')
        $proc.StandardInput.WriteLine('exit')
        $proc.StandardInput.Close()
        $stdout = $proc.StandardOutput.ReadToEnd()
        $stderr = $proc.StandardError.ReadToEnd()
        if (-not $proc.WaitForExit(30000)) {
            try { $proc.Kill() } catch { }
            $stderr = 'timeout'
        } else {
            $exitCode = $proc.ExitCode
        }
    } catch {
        Write-Host (Msg 'warn_diskpart_failed' $_.Exception.Message) -ForegroundColor Yellow
        if ($null -ne $proc) {
            try { $proc.Dispose() } catch { }
        }
        return
    }
    try { $proc.Dispose() } catch { }
    if ($exitCode -ne 0 -or [string]::IsNullOrWhiteSpace($stdout)) {
        $detail = $stderr.Trim()
        if ([string]::IsNullOrWhiteSpace($detail)) {
            $detail = ('exit code {0}' -f $exitCode)
        }
        Write-Host (Msg 'warn_diskpart_failed' $detail) -ForegroundColor Yellow
        return
    }
    Write-Host (Msg 'disk_list_title')
    foreach ($line in ($stdout -split "`r?`n")) {
        if (-not [string]::IsNullOrWhiteSpace($line)) {
            Write-Host ('      ' + $line.TrimEnd())
        }
    }
}

function Get-DiskNumberForPath {
    param([string]$FullPath)
    $root = [System.IO.Path]::GetPathRoot($FullPath)
    if ($root -match '^([A-Za-z]):\\?$') {
        $letter = $Matches[1]
        try {
            $partition = Get-Partition -DriveLetter $letter -ErrorAction Stop | Select-Object -First 1
            if ($null -ne $partition) {
                return [int]$partition.DiskNumber
            }
        } catch {
            return $null
        }
    }
    return $null
}

function Get-VolumePathsForDisk {
    param($Dest)
    $paths = New-Object System.Collections.Generic.List[string]
    $partitions = @($Dest.Partitions)
    if ($partitions.Count -eq 0 -and $null -ne $Dest.DiskNumber) {
        $partitions = @(Get-Partition -DiskNumber ([int]$Dest.DiskNumber) -ErrorAction SilentlyContinue)
    }
    foreach ($part in $partitions) {
        $chosen = $null
        $accessProp = $part.PSObject.Properties['AccessPaths']
        if ($null -ne $accessProp -and $null -ne $accessProp.Value) {
            foreach ($accessPath in $accessProp.Value) {
                $accessText = [string]$accessPath
                if ($accessText -match '^\\\\\?\\Volume\{[^}]+\}\\?$') {
                    if (-not $accessText.EndsWith('\')) {
                        $accessText = $accessText + '\'
                    }
                    $chosen = $accessText
                    break
                }
            }
        }
        if ($null -eq $chosen -and $null -ne $part.DriveLetter) {
            $driveLetter = ([string]$part.DriveLetter).Trim()
            if ($driveLetter -match '^[A-Za-z]$') {
                $chosen = '\\.\' + $driveLetter + ':'
            }
        }
        if ($null -ne $chosen -and -not $paths.Contains($chosen)) {
            $paths.Add($chosen)
        }
    }
    return $paths
}

function Resolve-VmdkFile {
    param(
        [string]$VmdkInput,
        [string]$TempFull
    )
    # Percorso assoluto (o con radice): verifica direttamente che il file esista.
    if ([System.IO.Path]::IsPathRooted($VmdkInput)) {
        $absolutePath = [System.IO.Path]::GetFullPath($VmdkInput)
        if (-not (Test-Path -LiteralPath $absolutePath -PathType Leaf)) {
            throw (Msg 'err_vmdk_path_missing' $absolutePath)
        }
        return (Get-Item -LiteralPath $absolutePath).FullName
    }
    # Percorso relativo a -path.temp (es. AlienQ4X64\AlienQ4X64.vmdk).
    $tempBase = $TempFull.TrimEnd('\') + '\'
    $relativePath = Join-Path $TempFull $VmdkInput
    if (Test-Path -LiteralPath $relativePath -PathType Leaf) {
        return (Get-Item -LiteralPath $relativePath).FullName
    }
    if ($VmdkInput.IndexOfAny([char[]]@('\', '/')) -ge 0) {
        throw (Msg 'err_vmdk_path_missing' ($tempBase + $VmdkInput))
    }
    # Solo nome file: ricerca ricorsiva nella cartella di estrazione.
    $matchesVmdk = @(Get-ChildItem -LiteralPath $TempFull -Recurse -File -Force | Where-Object { $_.Name -ieq $VmdkInput })
    if ($matchesVmdk.Count -eq 0) {
        throw (Msg 'err_vmdk_not_found' @($VmdkInput, $TempFull))
    }
    if ($matchesVmdk.Count -gt 1) {
        $foundList = ($matchesVmdk | ForEach-Object { $_.FullName }) -join '; '
        throw (Msg 'err_vmdk_multiple' @($VmdkInput, $foundList))
    }
    return $matchesVmdk[0].FullName
}

$rawPath = $null
$rawConverted = $false
$keepRaw = $false
try {
    $parsed = Read-CliArguments -Argv $args -SwitchNames @('help', 'h', '?', 'force', 'test7z', 'yes', 'keepraw', 'pause')
    if ($parsed.Flags.ContainsKey('help') -or $parsed.Flags.ContainsKey('h')) {
        Write-Host (Msg 'usage')
        exit 0
    }
    Write-Host ""
    Write-Host (Msg 'startup_warning') -ForegroundColor Yellow
    Write-Host ""
    Write-Host (Msg 'setup_warning') -ForegroundColor Yellow
    Write-Host ""
    $force = $parsed.Flags.ContainsKey('force')
    $test7z = $parsed.Flags.ContainsKey('test7z')
    $skipConfirm = $parsed.Flags.ContainsKey('yes')
    $keepRaw = $parsed.Flags.ContainsKey('keepraw')
    $script:PauseEnabled = $parsed.Flags.ContainsKey('pause')
    if (-not $skipConfirm) {
        $setupAnswer = Read-Host (Msg 'setup_prompt')
        if ($setupAnswer.Trim() -notmatch '^(y|yes)$') {
            Write-Host (Msg 'cancelled')
            Invoke-FinalPause
            exit 0
        }
    }

    $archiveInput = Get-RequiredOption -Parsed $parsed -Names @('archive', 'path.archive') -Description '-archive <file.7z.001>'
    $sevenZipInput = Get-RequiredOption -Parsed $parsed -Names @('path.7z') -Description '-path.7z <cartella_7zip>'
    $tempInput = Get-RequiredOption -Parsed $parsed -Names @('path.temp') -Description '-path.temp <cartella_estrazione>'
    $vmdkInput = Get-RequiredOption -Parsed $parsed -Names @('vmdk') -Description '-vmdk <nome_o_percorso.vmdk>'
    $qemuInput = Get-RequiredOption -Parsed $parsed -Names @('path.qemu') -Description '-path.qemu <cartella_qemu>'
    $destInput = Get-RequiredOption -Parsed $parsed -Names @('dest') -Description '-dest <numero_disco>'

    Invoke-Phase -Number 1 -Total 9 -TitleKey 'phase1'
    if (-not (Test-IsAdministrator)) {
        throw (Msg 'err_admin_required')
    }

    Invoke-Phase -Number 2 -Total 9 -TitleKey 'phase2'
    $sevenZip = Resolve-SevenZip -PathInput $sevenZipInput
    Write-Host ("      7z.exe      : {0}" -f $sevenZip)
    $qemuImg = Resolve-QemuImg -PathInput $qemuInput
    Write-Host ("      qemu-img    : {0}" -f $qemuImg)

    Invoke-Phase -Number 3 -Total 9 -TitleKey 'phase3'
    $firstVolume = Resolve-ArchiveFirstVolume -PathInput $archiveInput
    Write-Host (Msg 'fmt_archive' $firstVolume)
    $dest = Resolve-DestinationDisk -DestInput $destInput
    Write-Host (Msg 'fmt_dest' @($dest.DiskNumber, $dest.Disk.FriendlyName, ($dest.Disk.Size / 1GB)))

    $tempFull = Get-FullPath $tempInput
    if (Test-Path -LiteralPath $tempFull -PathType Leaf) {
        throw (Msg 'err_temp_is_file' $tempFull)
    }
    if (Test-Path -LiteralPath $tempFull -PathType Container) {
        $existingItems = @(Get-ChildItem -LiteralPath $tempFull -Force)
        if ($existingItems.Count -gt 0 -and -not $force) {
            $itemNames = @($existingItems | Select-Object -First 10 | ForEach-Object { $_.Name })
            $namesText = $itemNames -join ', '
            if ($existingItems.Count -gt $itemNames.Count) {
                $namesText = $namesText + ', ...'
            }
            throw (Msg 'err_temp_not_empty' @($tempFull, $existingItems.Count, $namesText))
        }
    } else {
        New-Item -ItemType Directory -Path $tempFull -Force | Out-Null
    }
    $tempFull = (Get-Item -LiteralPath $tempFull).FullName.TrimEnd('\')
    $tempRoot = [System.IO.Path]::GetPathRoot($tempFull).TrimEnd('\')
    if ($tempFull -ieq $tempRoot) {
        throw (Msg 'err_temp_root' $tempFull)
    }
    $tempDiskNumber = Get-DiskNumberForPath -FullPath $tempFull
    if ($null -ne $tempDiskNumber -and [int]$tempDiskNumber -eq $dest.DiskNumber) {
        throw (Msg 'err_temp_same_disk' $dest.DiskNumber)
    }

    Invoke-Phase -Number 4 -Total 9 -TitleKey 'phase4'
    if ($test7z) {
        Write-ExternalCommand -FilePath $sevenZip -Arguments @('t', $firstVolume)
        & $sevenZip t $firstVolume
        $testCode = $LASTEXITCODE
        if ($testCode -ne 0) {
            throw (Msg 'err_7z_test_failed' @($testCode, $firstVolume))
        }
    } else {
        Write-Host (Msg 'skip_7z_test')
    }

    Invoke-Phase -Number 5 -Total 9 -TitleKey 'phase5' -TitleArgs @($tempFull)
    $extractArgs = @('x', $firstVolume, ("-o" + $tempFull), '-aoa', '-y', '-bsp1')
    Write-ExternalCommand -FilePath $sevenZip -Arguments $extractArgs
    & $sevenZip @extractArgs
    $extractCode = $LASTEXITCODE
    if ($extractCode -ne 0) {
        throw (Msg 'err_7z_extract_failed' $extractCode)
    }

    Invoke-Phase -Number 6 -Total 9 -TitleKey 'phase6' -TitleArgs @($vmdkInput)
    $vmdkPath = Resolve-VmdkFile -VmdkInput $vmdkInput -TempFull $tempFull
    Write-Host (Msg 'fmt_vmdk' $vmdkPath)

    Invoke-Phase -Number 7 -Total 9 -TitleKey 'phase7'
    Write-ExternalCommand -FilePath $qemuImg -Arguments @('info', '--output=json', $vmdkPath)
    $infoLines = & $qemuImg info --output=json $vmdkPath 2>&1
    $infoCode = $LASTEXITCODE
    if ($infoCode -ne 0) {
        throw (Msg 'err_qemu_info_failed' @($infoCode, $vmdkPath))
    }
    $infoText = ($infoLines | Out-String)
    try {
        $info = $infoText | ConvertFrom-Json
    } catch {
        throw (Msg 'err_qemu_info_parse' $_.Exception.Message)
    }
    $formatProp = $info.PSObject.Properties['format']
    $formatValue = ''
    if ($null -ne $formatProp) {
        $formatValue = [string]$formatProp.Value
    }
    if ($formatValue -ine 'vmdk') {
        throw (Msg 'err_vmdk_bad_format' @($vmdkPath, $formatValue))
    }
    $sizeProp = $info.PSObject.Properties['virtual-size']
    if ($null -eq $sizeProp) {
        throw (Msg 'err_qemu_info_nosize' $vmdkPath)
    }
    $virtualSize = [uint64]$sizeProp.Value
    if ($virtualSize -le 0) {
        throw (Msg 'err_bad_virtual_size' $virtualSize)
    }
    if ($virtualSize -gt [uint64]$dest.Disk.Size) {
        throw (Msg 'err_image_too_big' @(($virtualSize / 1GB), $dest.DiskNumber, ($dest.Disk.Size / 1GB)))
    }
    $rawRoot = [System.IO.Path]::GetPathRoot($tempFull)
    try {
        $driveInfo = [System.IO.DriveInfo]::new($rawRoot)
        $freeBytes = [uint64]$driveInfo.AvailableFreeSpace
        $neededBytes = $virtualSize + 67108864
        if ($freeBytes -lt $neededBytes) {
            throw (Msg 'err_no_space' @($rawRoot, ($neededBytes / 1GB), ($freeBytes / 1GB)))
        }
    } catch [System.IO.IOException] {
        Write-Host (Msg 'warn_no_space_check' $rawRoot) -ForegroundColor Yellow
    } catch [System.ArgumentException] {
        Write-Host (Msg 'warn_no_space_check' $rawRoot) -ForegroundColor Yellow
    }

    Write-Host ""
    Show-DiskList
    Write-Host ""
    Write-Host (Msg 'summary_title')
    Write-Host (Msg 'summary_archive' $firstVolume)
    Write-Host (Msg 'summary_vmdk' $vmdkPath)
    Write-Host (Msg 'summary_raw_size' ($virtualSize / 1GB))
    Write-Host (Msg 'summary_dest' @($dest.DiskNumber, $dest.Disk.FriendlyName))
    if (-not $skipConfirm) {
        $answer = Read-Host (Msg 'confirm_prompt' $dest.DiskNumber)
        if ($answer.Trim() -notmatch '^(y|yes)$') {
            Write-Host (Msg 'cancelled')
            Invoke-FinalPause
            exit 0
        }
    }

    Invoke-Phase -Number 8 -Total 9 -TitleKey 'phase8'
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $rawBase = [System.IO.Path]::GetFileNameWithoutExtension($vmdkPath)
    $rawPath = Join-Path $tempFull ("{0}_{1}.raw" -f $rawBase, $timestamp)
    if (Test-Path -LiteralPath $rawPath) {
        throw (Msg 'err_raw_exists' $rawPath)
    }
    Write-ExternalCommand -FilePath $qemuImg -Arguments @('convert', '-p', '-f', 'vmdk', '-O', 'raw', $vmdkPath, $rawPath)
    & $qemuImg convert -p -f vmdk -O raw $vmdkPath $rawPath
    $convertCode = $LASTEXITCODE
    if ($convertCode -ne 0) {
        throw (Msg 'err_convert_failed' $convertCode)
    }
    if (-not (Test-Path -LiteralPath $rawPath -PathType Leaf)) {
        throw (Msg 'err_raw_not_created' $rawPath)
    }
    $rawInfo = Get-Item -LiteralPath $rawPath
    if ($rawInfo.Length -le 0) {
        throw (Msg 'err_raw_empty' $rawPath)
    }
    if ([uint64]$rawInfo.Length -gt [uint64]$dest.Disk.Size) {
        throw (Msg 'err_raw_too_big' @(($rawInfo.Length / 1GB), $dest.DiskNumber, ($dest.Disk.Size / 1GB)))
    }
    $rawConverted = $true
    Write-Host (Msg 'fmt_raw_created' @($rawPath, ($rawInfo.Length / 1GB)))

    Invoke-Phase -Number 9 -Total 9 -TitleKey 'phase9' -TitleArgs @($dest.DiskNumber)
    $diskNow = Get-Disk -Number $dest.DiskNumber -ErrorAction Stop
    if ($diskNow.IsSystem -or $diskNow.IsBoot) {
        throw (Msg 'err_disk_system_after' $dest.DiskNumber)
    }
    $volumePaths = @(Get-VolumePathsForDisk -Dest $dest)
    Write-Host (Msg 'fmt_volumes' ($volumePaths -join ', '))
    if ($volumePaths.Count -eq 0) {
        Write-Host (Msg 'warn_no_volumes' $dest.DiskNumber) -ForegroundColor Yellow
    }

    # Evita che la directory corrente tenga occupato un volume di destinazione.
    Set-Location -LiteralPath $env:SystemRoot

    $lockedHandles = @()
    $writeDone = $false
    try {
        foreach ($volumePath in $volumePaths) {
            $lockError = $null
            $handle = [AlienPcRawDisk]::LockAndDismountVolume($volumePath, 6, 500, [ref]$lockError)
            if ($null -eq $handle) {
                throw (Msg 'err_lock_volume' @($volumePath, $lockError))
            }
            $lockedHandles += $handle
        }

        $targetDevice = '\\.\PhysicalDrive' + $dest.DiskNumber
        $writeArgs = @('convert', '-p', '-n', '-f', 'raw', '-O', 'raw', $rawPath, $targetDevice)
        Write-ExternalCommand -FilePath $qemuImg -Arguments $writeArgs
        & $qemuImg @writeArgs
        $writeCode = $LASTEXITCODE
        if ($writeCode -ne 0) {
            throw (Msg 'err_write_physical_failed' @($dest.DiskNumber, $writeCode))
        }
        $writeDone = $true
    } finally {
        foreach ($handle in $lockedHandles) {
            try {
                $handle.Dispose()
            } catch {
            }
        }
        if ($writeDone -and -not $keepRaw -and $null -ne $rawPath) {
            try {
                Remove-Item -LiteralPath $rawPath -Force -ErrorAction Stop
            } catch {
                Write-Host (Msg 'warn_remove_raw' @($rawPath, $_.Exception.Message)) -ForegroundColor Yellow
            }
        }
    }

    try {
        Update-Disk -Number $dest.DiskNumber -ErrorAction SilentlyContinue | Out-Null
    } catch {
    }

    Write-Host ""
    Write-Host (Msg 'success' $dest.DiskNumber)
    Write-Host (Msg 'success_note1')
    Write-Host (Msg 'success_note2')
    if ($keepRaw) {
        Write-Host (Msg 'raw_kept' $rawPath)
    }
    Invoke-FinalPause
    exit 0
} catch {
    Write-Host (Msg 'error_prefix' $_.Exception.Message) -ForegroundColor Red
    if ($rawConverted -and -not $keepRaw -and -not [string]::IsNullOrWhiteSpace($rawPath) -and (Test-Path -LiteralPath $rawPath)) {
        Write-Host (Msg 'raw_left' $rawPath) -ForegroundColor Yellow
    }
    Invoke-FinalPause
    exit 1
}
