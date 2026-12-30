# NTG AdminScripts

**Practical system administration, backup and automation tools for Linux and Windows.**

`adminscripts` is the system administration toolkit of the [NTG Python Automation Ecosystem](https://github.com/ntgcorp).

It provides independent scripts and command-line utilities for disk imaging, partition recovery, system migration, network storage, Windows configuration and everyday administrative tasks. It also includes Python automation helpers for file processing, synchronization and repetitive operations.

Designed for system administrators, developers and advanced users, the repository is particularly useful in Linux live environments, workstation maintenance and technical automation workflows.

## Core Components

The primary tools in this repository are:

| Component | Purpose |
|---|---|
| `websrv/ntwebsrv.py` | **Secure automation agent (RPC/C2)** — FastAPI server with key/hash auth, rate limiting, command whitelist, multi-language clients |
| `acc2oth/acc2oth.py` | **Access database extractor** — Exports .accdb/.mdb objects to files with VBA→Python/Java transpiling via OpenRouter |
| `ntbash/ntbash.py` | **Portable Bash interpreter** — Pure Python stdlib Bash subset for locked-down Windows environments |

> **👉 pyn / pyt / x** — Per il toolkit Python di gestione ambienti e direttive di sistema (launcher `pyn.cmd`/`pyn`, tool multi-direttiva `pyt.py`/`pyt`, script launcher `x.cmd`/`x`), inclusa la gestione di servizi Google (Gmail `mail.label`, Drive `drive.upload`), consultare il documento dedicato nella sottocartella [`pyn_pyt/README.md`](https://github.com/ntgcorp/adminscripts/tree/main/pyn_pyt/README.md).

## Features at a glance

| Category | What you can do |
|---|---|
| 💾 Backup & recovery | Create compressed partition backups and full-disk images; restore them when needed. |
| 🖥️ AlienPC image restore | Extract multi-volume 7z PC images from www.ntgcorp.it/alienpc, convert VMDK to RAW with QEMU and write them to an external SSD with guided steps. |
| 🔄 System migration | Back up and restore selected system configuration, packages and home directories on supported Linux distributions. |
| 🌐 Network storage | Mount SMB, NFS and FTP shares, or connect to a configured Google Drive remote. |
| 🐧 Linux administration | Configure keyboard layout and display brightness; analyze folder sizes. |
| 🪟 Windows administration | Change display resolution and prepare SeleniumBasic/ChromeDriver components. |
| 🔐 Access automation | Extract Access database objects to version-controlled files with VBA→Python/Java transpiling. |
| 🌐 Web automation | Secure RPC/Command-and-Control agent with multi-language clients. |
| 🐚 Shell interpreter | Portable Bash subset interpreter in pure Python stdlib. |

## Contents

- [1. Backup and recovery](#1-backup-and-recovery)
  - [AlienPC multivolume image restore](#alienpc-multivolume-image-restore)
- [2. Linux system migration](#2-linux-system-migration)
- [3. Network and cloud storage](#3-network-and-cloud-storage)
- [4. Linux utilities](#4-linux-utilities)
- [5. Windows administration](#5-windows-administration)
- [6. Python automation tools](#6-python-automation-tools)
- [7. Sub-projects with detailed documentation](#7-sub-projects-with-detailed-documentation)
- [8. Configuration examples](#8-configuration-examples)
- [9. Live USB environment](#9-live-usb-environment)
- [Requirements and safety](#requirements-and-safety)
- [NTG ecosystem](#ntg-ecosystem)

---

## 1. Backup and recovery

### Partition backup and restore

Scripts: `admin_partclone_backup.sh` and `admin_partclone_restore.sh`

Create compressed partition images using Partclone and gzip. Partclone can skip unused filesystem blocks when the filesystem is supported, reducing backup size compared with a raw partition copy.

**Create a backup:**

```bash
sudo ./admin_partclone_backup.sh /dev/sda1 /mnt/usb_storage 6
```

Arguments:

- Source partition, for example `/dev/sda1`
- Destination directory
- Compression level from 1 to 9

**Restore a backup:**

```bash
sudo ./admin_partclone_restore.sh /mnt/usb_storage/backup.img.gz /dev/sda1
```

The restore script requires an explicit confirmation before proceeding.

### Full-disk imaging

Scripts: `admin_disk_image.sh` and `admin_disk_restore.sh`

Create and restore compressed images of entire disks, including partition tables, boot sectors and partition contents.

**Create an image:**

```bash
sudo ./admin_disk_image.sh /dev/sda /mnt/backup server_disk
```

**Restore an image:**

```bash
sudo ./admin_disk_restore.sh /mnt/backup/server_disk_20260802120000.img.gz /dev/sdb
```

The backup and restore workflows use `dd`, `pv` and gzip pipelines. The scripts include progress reporting and logging; the backup script can install `pv` automatically through APT in supported Debian/Ubuntu environments.

**Important:** Restoring an image overwrites the target disk. Verify the source, destination and backup integrity before proceeding.

### AlienPC multivolume image restore

Folder: `alienpc_image/` (see [`alienpc_image/README.MD`](alienpc_image/README.MD) for the complete manual)

Tools to unpack multi-volume 7z compressed PC images downloadable from [www.ntgcorp.it/alienpc](https://www.ntgcorp.it/alienpc), convert the VMDK disk image into RAW format with QEMU (`qemu-img`) and write the RAW image to an external SSD, with guided steps and confirmation before each destructive operation.

The scripts are available for both Windows (PowerShell 5.1) and Linux (bash):

- `admin_alienpc_image.ps1` / `admin_alienpc_image.bash` — create a maximum-compression multivolume 7z archive of a source folder (volumes `.7z.001`, `.7z.002`, ...), verified with `7z t`.
- `admin_alienpc_restore.ps1` / `admin_alienpc_restore.bash` — list and check the destination disk, extract the multivolume archive with 7-Zip, locate and validate the VMDK with `qemu-img info`, convert VMDK to RAW (`qemu-img convert -p -f vmdk -O raw`), then lock/dismount the target disk and write the RAW image directly to it (`qemu-img convert -p -n -f raw -O raw`). Phases are numbered `[1/9]`..`[9/9]` and every external command is printed before execution.
- `admin_alienpc_allow_qemu.ps1` — one-time Windows setup (Administrator) that allows `qemu-img.exe` and PowerShell in Microsoft Defender Controlled Folder Access so raw disk writes are not blocked.
- `ps_start.cmd` — CMD wrapper for launching the PowerShell scripts.
- `test_alienpc_restore.cmd` — example Windows launcher with editable paths.

**Create an archive (Windows):**

```powershell
powershell -ExecutionPolicy Bypass -File .\alienpc_image\admin_alienpc_image.ps1 `
    -path.7z "C:\Program Files\7-Zip" `
    -folder "D:\alienpc" `
    -gb 4 `
    -out "D:\backup"
```

**Restore to an external SSD (Windows, elevated prompt):**

```cmd
ps_start admin_alienpc_restore.ps1 ^
    -archive "D:\backup\alienpc_20261230_184711.7z.001" ^
    -path.7z "C:\Program Files\7-Zip" ^
    -path.temp "D:\temp" ^
    -vmdk "AlienQ4X64.vmdk" ^
    -path.qemu "C:\applic\qemu" ^
    -dest 2 ^
    -test7z
```

**Restore to an external SSD (Linux, root):**

```bash
sudo ./alienpc_image/admin_alienpc_restore.bash \
    -archive /mnt/backup/alienpc_20261230_184711.7z.001 \
    -path.7z /usr/lib/p7zip \
    -path.temp /mnt/work/temp \
    -vmdk "AlienQ4X64.vmdk" \
    -path.qemu /usr/bin \
    -dest /dev/sdb \
    -test7z
```

Notes:

- On Windows `-dest` is the physical disk number shown by `diskpart list disk`; on Linux it is the whole block device shown by `lsblk` (for example `/dev/sdb` or `/dev/nvme0n1`, not a partition).
- `-path.temp` must be on a different physical disk from `-dest` and have enough free space for the RAW image (virtual size + 64 MiB).
- Requires official 7-Zip (`7z.exe` + `7z.dll` on Windows, `7zz`/`7z`/`7za` on Linux), QEMU `qemu-img` >= 2.0 with VMDK support, and Administrator/root privileges.
- **Warning:** the restore overwrites every byte of the selected destination SSD. Verify the target disk before confirming. System/boot/read-only disks and disks hosting the running system are refused; mounted filesystems and swap are unmounted/disabled before writing.

### Folder size analysis

Script: `admin_folders_size.sh`

List first-level subfolder sizes in descending order, filtering results by a minimum size in megabytes.

```bash
./admin_folders_size.sh /home/user/data 100
```

A special mode for `/` scans a predefined set of system directories, excluding `/mnt`.

### NTFS preparation for compression

On Windows, the repository documents the use of Microsoft's SDelete to zero free space before imaging:

```cmd
sdelete64.exe -z C:
```

This can improve compression of subsequent disk images. Use it only when appropriate and after understanding its impact on the target volume.

---

## 2. Linux system migration

Script: `admin_migrate.sh`

Back up or restore selected components of Zorin OS, Ubuntu and Debian installations.

The workflow can include:

- APT package lists and package information
- Flatpak applications
- Snap packages
- Home directories
- Selected system configuration and desktop settings

**Create a backup:**

```bash
./admin_migrate.sh backup /mnt/backup/destination
```

**Restore a backup:**

```bash
./admin_migrate.sh restore /mnt/backup/source
```

The generated backup structure separates package information, home-directory data and system settings into dedicated directories. Timestamped logs record progress, warnings and errors.

Review the generated files and the script's restore behavior before migrating a production system. Restoring configuration across different installations can require manual adjustments.

---

## 3. Network and cloud storage

### NAS mounting

Script: `admin_nas_mount.sh`

Mount network shares under `/mnt/` with automatic mount-point creation.

**SMB:**

```bash
./admin_nas_mount.sh smb ntgdsnas temp
```

**NFS:**

```bash
./admin_nas_mount.sh nfs 192.168.1.100 backup
```

**FTP:**

```bash
./admin_nas_mount.sh ftp ftp.example.com data user pass
```

The script supports SMB, NFS and FTP using their respective system utilities. NFS paths follow the script's configured export-path convention, while FTP mounting requires `curlftpfs`.

Avoid passing real passwords in shell history or publicly shared command examples.

### Google Drive mounting

Scripts: `admin_gdrive_mount.sh` and `admin_gdrive_umount.sh`

Mount and unmount a Google Drive remote configured in `rclone` under the name `gdrive`.

```bash
./admin_gdrive_mount.sh
./admin_gdrive_umount.sh
```

The mount workflow uses a configured mount point at `/mnt/gdrive` and background operation. It requires a working `rclone` configuration and appropriate FUSE permissions.

---

## 4. Linux utilities

| Script | Purpose |
|---|---|
| `admin_keybit.sh` | Set the keyboard layout to Italian using `setxkbmap`. |
| `admin_light_max.sh` | Set display brightness to the configured maximum value. |

**Set the keyboard layout:**

```bash
sudo ./admin_keybit.sh
```

**Set maximum brightness:**

```bash
sudo ./admin_light_max.sh
```

Hardware support for brightness control depends on the available backlight interface. Check the script and device configuration if the command is not supported by your system.

---

## 5. Windows administration

### Display resolution

Scripts: `ntsetres.ps1` and `admin_setres_*.cmd`

Change the display resolution using the Windows API.

```powershell
.\ntsetres.ps1 1920x1080
```

The documented resolutions include:

`1024x768`, `1280x800`, `1366x768`, `1440x900`, `1600x900`, `1680x1050` and `1920x1080`.

Convenience wrappers are also provided:

- `admin_setres_1368x768.cmd`
- `admin_setres_1600x900.cmd`

Check the actual resolution selected by each wrapper before using it in an automated deployment.

### SeleniumBasic and ChromeDriver

Scripts: `selenium_driver_download.ps1`, `selenium_driver_download.cmd` and `ps_start.cmd`

Download and extract SeleniumBasic components and ChromeDriver to a configured directory, defaulting to `C:\seleniumbasic`.

```cmd
selenium_driver_download.cmd
```

Alternatively, run the PowerShell script directly:

```powershell
powershell -ExecutionPolicy Bypass -File selenium_driver_download.ps1 "C:\seleniumbasic" 146
```

The script verifies the presence of expected files after extraction. Confirm that the selected ChromeDriver version is compatible with the installed browser and that downloaded components come from trusted sources.

`ps_start.cmd` is a generic CMD wrapper for invoking PowerShell scripts with parameter forwarding.

---

## 7. Sub-projects with detailed documentation

The following subdirectories contain independent tools with their own detailed README files. Refer to each subfolder's README for complete documentation.

| Sub-project | Location | Description |
|---|---|---|
| **ntwebsrv** | `websrv/` | Secure FastAPI automation agent (RPC/Command-and-Control) with key/hash authentication, IP rate limiting, command whitelist, and multi-language clients (Python, Bash, PowerShell, Java, VBA). |
| **ntbash** | `ntbash/` | Portable Bash subset interpreter in pure Python stdlib for locked-down Windows environments (no JDK, compilers, or Unix tools). Supports variables, arithmetic, command substitution, glob, builtins, control flow, pipelines, redirections, background jobs. |
| **acc2oth** | `acc2oth/` | Microsoft Access (`.accdb`/`.mdb`) object extractor to single files for versioning. Exports Forms, Modules, Classes, Queries, Macros, Reports, Tables (CSV). Includes VBA→Python/Java transpiling via OpenRouter with CLI key override for secret handling. |
| **ntol2xls** | `ntol2xls/` | Export Ollama library models to XLS/Excel format. Includes Python script, shell/Windows wrappers, and sample data. |
| **ntjobs_partclone** | `ntjobs_partclone/` | Optimized Partclone backup/restore scripts for GParted Live environments. Smart partition backup skipping free space with dynamic compression. Requires explicit `SI` confirmation for restore. |
| **alienpc_image** | `alienpc_image/` | Unpack multi-volume 7z PC images from www.ntgcorp.it/alienpc, convert VMDK to RAW with QEMU `qemu-img` and write them to an external SSD with guided steps. Windows PowerShell and Linux bash scripts, including archive creation, restore, and Windows Defender setup helper. See [`alienpc_image/README.MD`](alienpc_image/README.MD). |

---

## 8. Configuration examples

The `examples/` directory contains sample configurations for selected workflows.

| File | Purpose |
|---|---|
| `pyt_robocopy_template.json` | Template for Robocopy actions, including wildcard-based operations. |
| `pyt_sync_ntgcorp.json` | Example FTP synchronization configuration for NTG website deployment. |
| `pyt_github.json` | Example configuration for synchronizing a local repository copy to GitHub. |
| `pyt_bkh_homepage.json` | Example `bkh homepage` configuration (4 columns, Google search box enabled). |

Review and adapt these files before execution. Example configurations may contain environment-specific paths, hostnames or settings that are not suitable for your system.

---

## 9. Live USB environment

The Linux utilities can be used in a live environment for system maintenance, disk backup and recovery.

A possible workflow is:

1. Download a suitable live Linux image from its official source.
2. Create a bootable USB using a compatible imaging tool.
3. Copy the required scripts and dependencies onto accessible storage.
4. Boot the target computer from the live environment.
5. Identify the source and destination devices.
6. Run the selected script with the necessary permissions.

For example, after navigating to the directory containing the scripts:

```bash
chmod +x *.sh
sudo ./admin_partclone_backup.sh /dev/sda1 /mnt/usb_storage 6
```

The location of the USB drive and the availability of utilities vary by live distribution. Check the mounted paths and installed packages before executing commands.

---

## All Scripts Reference Table

| Script | Category | Description |
|---|---|---|
| `admin_partclone_backup.sh` | Backup | Create compressed partition backup using Partclone |
| `admin_partclone_restore.sh` | Backup | Restore partition from Partclone backup (requires `SI` confirmation) |
| `admin_disk_image.sh` | Backup | Create full disk image with dd/pv/gzip pipeline |
| `admin_disk_restore.sh` | Backup | Restore full disk image (overwrites target disk) |
| `admin_folders_size.sh` | Analysis | List first-level subfolder sizes with size filter |
| `admin_migrate.sh` | Migration | Backup/restore Linux system config, packages, home dirs |
| `admin_keybit.sh` | Linux utils | Set keyboard layout to Italian |
| `admin_light_max.sh` | Linux utils | Set display brightness to maximum |
| `admin_nas_mount.sh` | Network | Mount SMB/NFS/FTP shares under /mnt |
| `admin_gdrive_mount.sh` | Cloud | Mount Google Drive via rclone (remote: gdrive) |
| `admin_gdrive_umount.sh` | Cloud | Unmount Google Drive |
| `ntsetres.ps1` | Windows | Change display resolution via Windows API |
| `admin_setres_1368x768.cmd` | Windows | Resolution wrapper for 1368x768 |
| `admin_setres_1600x900.cmd` | Windows | Resolution wrapper for 1600x900 |
| `selenium_driver_download.ps1` | Windows | Download SeleniumBasic + ChromeDriver (PowerShell) |
| `selenium_driver_download.cmd` | Windows | Download SeleniumBasic + ChromeDriver (CMD) |
| `ps_start.cmd` | Windows | Generic PowerShell script launcher |
| `pathbackup.py` | Python | INI-driven backup with 7z/tar/zip engines |
| `pathbackup_man.md` | Python | Manual for pathbackup.py |
| `test_pathbackup.ini` | Python | Sample config for pathbackup |
| `test_pathbackup.cmd` | Python | Test wrapper for pathbackup |
| `pyt_form.py` | Python | Form handling utilities |
| `pyt_report.py` | Python | Report generation utilities |
| `admin_wincmd.cmd` | Windows | Windows command wrapper |
| `opencode_start_pyn.cmd` | Tooling | Launch OpenCode with pyn |
| `ntwebsrv.py` | Web | FastAPI automation agent (RPC/C2) |
| `ntwebsrv.cmd` | Web | Windows launcher for ntwebsrv |
| `ntwebsrv_client.py` | Web | Python client for ntwebsrv |
| `ntwebsrv_client.sh` | Web | Bash client for ntwebsrv |
| `ntwebsrv_client.ps1` | Web | PowerShell client for ntwebsrv |
| `ntwebsrv_client.java` | Web | Java client for ntwebsrv |
| `ntwebsrv_client.bas` | Web | VBA/Access client for ntwebsrv |
| `aiSys.py` | Web | Internal logging/config module |
| `parametri.json` | Web | Configuration for ntwebsrv |
| `ntbash.py` | Shell | Portable Bash interpreter in Python stdlib |
| `ntbash.cmd` | Shell | Windows wrapper for ntbash |
| `test_ntbash_base.sh` | Shell | Smoke test for ntbash |
| `acc2oth.py` | Access | Extract Access DB objects to files |
| `acc2oth.cmd` | Access | Windows launcher for acc2oth |
| `test_codfiscale.ini` | Access | Sample config for acc2oth |
| `test_codfiscale.accdb` | Access | Sample Access database |
| `ntol2xls.py` | Data | Export Ollama models to XLS |
| `ntol2xls.sh` | Data | Linux wrapper for ntol2xls |
| `ntol2xls.cmd` | Data | Windows wrapper for ntol2xls |
| `ollama_models.xlsx` | Data | Sample Ollama models data |
| `ntjobs_partclone_backup.sh` | Backup | GParted Live partition backup (smart, skips free space) |
| `ntjobs_partclone_restore.sh` | Backup | GParted Live partition restore (requires `SI`) |
| `alienpc_image/admin_alienpc_image.ps1` | AlienPC | Create multivolume 7z archive of a PC image source folder (Windows) |
| `alienpc_image/admin_alienpc_image.bash` | AlienPC | Create multivolume 7z archive of a PC image source folder (Linux) |
| `alienpc_image/admin_alienpc_restore.ps1` | AlienPC | Extract multi-volume 7z image, convert VMDK to RAW with qemu-img and write to external SSD (Windows) |
| `alienpc_image/admin_alienpc_restore.bash` | AlienPC | Extract multi-volume 7z image, convert VMDK to RAW with qemu-img and write to external SSD (Linux) |
| `alienpc_image/admin_alienpc_allow_qemu.ps1` | AlienPC | Allow qemu-img.exe and PowerShell in Windows Defender Controlled Folder Access |
| `alienpc_image/ps_start.cmd` | AlienPC | CMD wrapper for PowerShell scripts in alienpc_image |
| `alienpc_image/test_alienpc_restore.cmd` | AlienPC | Example Windows launcher for alienpc restore with editable paths |
| `alienpc_image/README.MD` | AlienPC | Complete manual for the alienpc_image scripts |

---

## Requirements and safety

Requirements vary by script and operating system. Common dependencies include:

- Linux utilities such as `partclone`, `dd`, `pv`, `gzip`, `rsync` and `rclone`
- Filesystem and network-mount utilities, including FUSE and `curlftpfs` where applicable
- Python 3 and any dependencies required by the selected Python command
- Windows PowerShell, a compatible Python installation and any required external tools
- Microsoft Access (for `acc2oth.py` COM automation)
- `pywin32` and `requests` Python packages (for `acc2oth.py` LLM features)
- 7-Zip (`7z.exe` + `7z.dll` on Windows, `7zz`/`7z`/`7za` on Linux) and QEMU `qemu-img` >= 2.0 with VMDK support (for `alienpc_image/` archive creation and restore)

Before using any script:

- Read the source code and verify its parameters.
- Run administrative commands with elevated privileges only when required.
- Verify backup integrity and restore destinations.
- Test on non-production data or virtual machines whenever possible.
- Protect passwords, API keys and other credentials.
- Check the license and third-party requirements before redistributing components.

**Disk restore, migration and synchronization operations can overwrite or remove data. Always verify the selected source, destination and configuration before proceeding.**

## NTG ecosystem

`adminscripts` is the system administration component of the NTG ecosystem: a collection of independent, complementary tools for system automation, file operations and data processing.

Explore related projects:

- [ntJobsApp](https://github.com/ntgcorp/ntJobsApp) — job automation.
- [ntJobsOS](https://github.com/ntgcorp/ntJobsOS) — operating-system-related tools.
- [ntj_fact](https://github.com/ntgcorp/ntj_fact) — structured-data processing.

Visit [github.com/ntgcorp](https://github.com/ntgcorp) to discover the other public repositories.

## News / Novità (2026-11-19)

### Nuovi script / New scripts

| Script | Descrizione | Piattaforma |
|---|---|---|
| `ntcryptoseed.py` | Genera seed crittografico (BIP39/entropy) per wallet e chiavi. | Linux / Windows |
| `ntsysinfo` | Emette JSON con caratteristiche sistema (CPU, RAM, disco, rete, OS) ed estrae un giorno specifico dal log di sistema. | Linux / Windows |
| `admin_sys_update.sh` | Aggiornamento automatico Linux: `apt`, `snap`, `flatpak`, `fwupd`; log e opzioni dry-run. | Linux |

### Aggiornamenti / Updates

- `x`, `pyt`, `pyn` — ora nella sottocartella dedicata [`pyn_pyt`](./pyn_pyt/README.md) con documentazione propria.

## License

See [`LICENSE`](LICENSE) for the applicable license.