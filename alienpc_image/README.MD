# alienpc_image

Tools to create a maximum-compression multivolume 7z backup of a folder and to
restore a VMDK disk image from that backup onto a physical disk, on Windows
(PowerShell 5.1) and Linux (bash).

The package contains independent scripts (no shared modules):
`admin_alienpc_image.*` creates the archive, `admin_alienpc_restore.*`
extracts it, converts the VMDK image to RAW with `qemu-img` and writes the RAW
image directly to the destination disk.

> **WARNING:** the restore scripts perform destructive operations on the
> destination disk. Every byte on the selected disk is overwritten. Always
> verify the target disk before confirming.

Every external command (`7z`/`7zz`, `qemu-img`, `lsblk`/`diskpart`, `umount`,
`swapoff`) is printed before it is executed (`Eseguo:` in Italian,
`Running:` in English), so the operation can be reproduced manually.

## Files

### Windows

- **`admin_alienpc_image.ps1`**  
  Creates a multivolume 7z archive of a source folder using the official
  `7z.exe` (with `7z.dll` in the same folder) from https://www.7-zip.org/.  
  Archive name: `<folder>_<yyyyMMdd_HHmmss>.7z`; with volume splitting the
  files are `<name>.7z.001`, `<name>.7z.002`, ... Maximum compression
  (`-mx=9`, LZMA2 dictionary 256 MB, solid). At the end the archive is verified
  with `7z t`. Phases `[1/4]`..`[4/4]`.

- **`admin_alienpc_restore.ps1`**  
  Destructive restore for Windows. Requires an elevated PowerShell
  (Administrator). Phases `[1/9]`..`[9/9]`:
  1. administrator check;
  2. official 7-Zip (with `7z.dll`) and QEMU `qemu-img.exe` (>= 2.0, with VMDK
     support) check;
  3. archive, temporary folder and destination disk checks;
  4. optional archive integrity test (`7z t`, only with `-test7z`);
  5. archive extraction into `-path.temp`;
  6. VMDK file lookup (absolute path, path relative to `-path.temp`, or file
     name searched recursively);
  7. `qemu-img info --output=json` validation (format must be `vmdk`, virtual
     size and free space checks, image must fit the destination disk);
  8. VMDK -> RAW conversion (`qemu-img convert -p -f vmdk -O raw`);
  9. volume lock/dismount and raw write to `\\.\PhysicalDrive<N>` with
     `qemu-img convert -p -n -f raw -O raw`.  
  Before the write it lists disks with `diskpart list disk`, prints a summary
  and asks for `y/n` confirmation. `-dest` is a **physical disk number** (not
  a drive letter); system/boot/read-only/offline disks and disks hosting the
  system drive are refused, and `-path.temp` must be on a different disk.
  `-keepraw` preserves the converted RAW file; `-yes` skips the interactive
  confirmations; `-force` allows a non-empty `-path.temp`; `-pause` pauses
  before each phase.

- **`admin_alienpc_allow_qemu.ps1`**  
  One-time setup on Windows, run as Administrator, before using the restore
  script on that PC:
  ```
  ps_start admin_alienpc_allow_qemu.ps1 <qemu_folder>
  ```
  It adds `qemu-img.exe` (from the given folder) and the current
  `powershell.exe` to the Microsoft Defender **Controlled Folder Access**
  allowed applications list, so raw writes to the physical disk are not
  blocked by disk-sector protection. Without arguments it prints the help.
  Close and reopen PowerShell (or re-run `ps_start`) after the setup so the
  authorization takes effect. If you prefer, the same result can be obtained
  from Windows Security (Virus & threat protection -> Ransomware protection)
  or by allowing the two executables manually.

- **`ps_start.cmd`**  
  Batch wrapper around `powershell -ExecutionPolicy Bypass -File`. If the first
  argument is a `.ps1` file it runs that script with the remaining arguments
  (e.g. `ps_start admin_alienpc_restore.ps1 ...`), otherwise it runs the `.ps1`
  with the same base name in the same folder.

- **`test_alienpc_restore.cmd`**  
  Example launcher for `admin_alienpc_restore.ps1` via `ps_start.cmd`. Edit
  the example paths (`ARCHIVE`, `PATH7Z`, `PATHTEMP`, `VMDK`, `PATHQEMU`,
  `DEST`) before running it; it checks that the command prompt is elevated.

### Linux

- **`admin_alienpc_image.bash`**  
  Linux version of the archive creator. Uses an installed 7-Zip CLI binary
  (`7zz` official, or `7z`/`7za` from p7zip) and the same archive options and
  volume layout as the PowerShell version. Phases `[1/4]`..`[4/4]`, each
  external command printed before execution.

- **`admin_alienpc_restore.bash`**  
  Linux version of the restore tool. Must be run as root (`sudo`). Mirrors the
  nine phases of the PowerShell script with Linux tools:
  - `-dest` is a **block device** (`/dev/sdb`, `/dev/nvme0n1`,
    `/dev/disk/by-id/...`), not a disk number; it must be a whole disk
    (`disk` or `loop`), not a partition;
  - disks and partitions are listed with `lsblk`;
  - the disk hosting `/`, `/boot`, `/boot/efi`, `/usr` or `/var` is refused,
    as well as read-only disks and disks held by LVM/RAID/crypt devices
    (these must be deactivated first);
  - mounted filesystems and active swap on the target disk are unmounted /
    disabled before writing (`umount`, `swapoff`);
  - the write uses the same `qemu-img convert -p -n -f raw -O raw <raw>
    <device>` command; `-path.temp` must be on a different disk than `-dest`;
  - after a successful write run `partprobe <device>` or reboot before using
    the disk.

  Options are the same as the Windows script (`-force`, `-test7z`, `-yes`,
  `-keepraw`, `-pause`, `-help`). No Defender setup is needed on Linux.

Both restore scripts (and the image script) print messages in Italian when the
system locale is Italian, otherwise in English.

## Requirements

### Windows

- Windows PowerShell 5.1 (the scripts use `#requires -Version 5.1`).
- Administrator privileges for restore and for `admin_alienpc_allow_qemu.ps1`.
- Official 7-Zip installation: folder with `7z.exe` and `7z.dll`.
- QEMU for Windows: folder with `qemu-img.exe` (version >= 2.0, VMDK support).
- The restore script uses the Windows storage cmdlets (`Get-Disk`,
  `Get-Partition`, `Get-Volume`, `Update-Disk`) and `diskpart.exe`.

### Linux

- `bash` 4+, coreutils, findutils, util-linux (`lsblk`, `findmnt`, `blockdev`,
  `swapon`/`swapoff`, `umount`), `awk`, `sed`.
- 7-Zip CLI: `7zz` (official 7-Zip for Linux) or `7z`/`7za` (p7zip).
- `qemu-img` (QEMU >= 2.0, with VMDK support).
- `root` privileges (`sudo`) for the restore script.

## Usage

### 1. Create the backup archive

Windows (from PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File .\admin_alienpc_image.ps1 `
    -path.7z "C:\Program Files\7-Zip" `
    -folder "D:\alienpc" `
    -gb 4 `
    -out "D:\backup"
```

Linux:

```bash
./admin_alienpc_image.bash \
    -path.7z /usr/lib/p7zip \
    -folder /data/alienpc \
    -gb 4 \
    -out /mnt/backup
```

Options:
- `-path.7z <folder|binary>`: folder containing `7z.exe`+`7z.dll` (Windows) or
  `7zz`/`7z`/`7za` (Linux), or full path to the executable.
- `-folder <folder>`: source folder to archive.
- `-gb <number>`: volume size in GB (decimals allowed, e.g. `4.5`).
- `-out <folder>`: output folder (default: parent folder of `-folder`). It
  cannot be the source folder or inside it.
- `-help`: shows usage.

The output is `<out>\<folder>_<yyyyMMdd_HHmmss>.7z.001` (plus `.002`, ... when
the archive is split into multiple volumes). The archive is verified with
`7z t` at the end.

### 2. Windows: one-time authorization setup

Run once per PC, as Administrator:

```
ps_start admin_alienpc_allow_qemu.ps1 "C:\applic\qemu"
```

Then close and reopen PowerShell / command prompt before restoring.

### 3. Restore the image

Windows (from an elevated Command Prompt; `ps_start.cmd` passes all arguments
to the script):

```
ps_start admin_alienpc_restore.ps1 ^
    -archive "D:\backup\alienpc_20261230_184711.7z.001" ^
    -path.7z "C:\Program Files\7-Zip" ^
    -path.temp "D:\temp" ^
    -vmdk "AlienQ4X64.vmdk" ^
    -path.qemu "C:\applic\qemu" ^
    -dest 2 ^
    -test7z
```

Linux (as root):

```bash
sudo ./admin_alienpc_restore.bash \
    -archive /mnt/backup/alienpc_20261230_184711.7z.001 \
    -path.7z /usr/lib/p7zip \
    -path.temp /mnt/work/temp \
    -vmdk "AlienQ4X64.vmdk" \
    -path.qemu /usr/bin \
    -dest /dev/sdb \
    -test7z
```

Restore parameters:
- `-archive <path>`: first volume `.7z.001`, the base `.7z` (the `.001`
  suffix is added automatically if present), or a folder containing a single
  `*.7z.001`.
- `-path.7z <folder|binary>`: 7-Zip location.
- `-path.temp <folder>`: extraction folder and temporary RAW location; must be
  on a physical disk different from the destination, with enough free space
  for the RAW image (virtual size + 64 MiB). If it is not empty, `-force` is
  required.
- `-vmdk <name|path>`: absolute path to the VMDK, path relative to
  `-path.temp`, or file name searched recursively under `-path.temp`
  (case-insensitive).
- `-path.qemu <folder|binary>`: `qemu-img` location.
- `-dest <number>` (Windows) / `<block device>` (Linux): destination disk.
  Windows uses the physical disk number shown by `diskpart list disk`; Linux
  uses the device path shown by `lsblk`.

Restore options:
- `-force`: allow a non-empty `-path.temp` (existing files are overwritten).
- `-test7z`: run `7z t` on the archive before extracting (skipped otherwise).
- `-yes`: skip the interactive confirmations (setup acknowledgment on Windows
  and destructive write confirmation).
- `-keepraw`: keep the converted `.raw` file after a successful write (it is
  deleted by default).
- `-pause`: pause before every phase, showing the current phase.
- `-help`: show usage.

During the restore the script prints the running command before each external
step (for example
`qemu-img convert -p -n -f raw -O raw "D:\temp\AlienQ4X64_20261230_184711.raw" \\.\PhysicalDrive2`
on Windows, or the same command with `/dev/sdb` on Linux), so the write can be
repeated manually if needed. On Windows the raw write is preceded by locking
and dismounting the destination volumes; on Linux mounted filesystems and swap
on the destination disk are unmounted/disabled. After a successful restore,
restart Windows or run `partprobe`/reboot on Linux before using the restored
disk.
