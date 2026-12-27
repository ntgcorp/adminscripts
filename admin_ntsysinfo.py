#!/usr/bin/env python3
"""
ntsysinfo.py - Daily system metrics collector for Ubuntu Server.
Checks OS compatibility and optional dependencies, then outputs system info,
disk usage, memory status, daily CPU load, cron executions, and last 24h syslog
entries to a JSON file.
Supports optional JSON configuration file (-c / --config) and dynamic CLI overrides (-<param>).
"""

import json
import os
import platform
import re
import shutil
import socket
import subprocess
import sys
import syslog
from datetime import datetime, timedelta, timezone
from typing import Any

try:
    import psutil
    HAS_PSUTIL = True
except ImportError:
    HAS_PSUTIL = False

# Default substrings of noisy cron commands to exclude from the report
DEFAULT_IGNORED_CRON_COMMANDS = (
    "/etc/webmin/status/monitor.pl",
    "cd / && run-parts --report /etc/cron.hourly",
)

# Default substrings of noisy syslog lines to exclude from the general syslog dump
DEFAULT_IGNORED_SYSLOG_PATTERNS = (
    "CRON[",
    "systemd[1]: Started Session",
    "systemd[1]: Deactivated successfully",
)

TAG = "ntsysinfo"


def print_usage() -> None:
    script_name = os.path.basename(sys.argv[0])
    usage_text = f"""============================================================
Usage: python3 {script_name} [-c <config.json>] [-<param> <value> ...] [<output_file.json>]
Collects daily system metrics (OS, CPU, RAM, disks, cron, syslog) into JSON.
Options:
  -c, --config <file.json>      Optional JSON file with parameters
  -l, --log [true|false]        Write completion status to syslog
  -output_file <file.json>      Destination JSON report path
  -cron_window_hours <hours>    Hours lookback for cron logs (default: 24)
  -syslog_window_hours <hours>  Hours lookback for /var/log/syslog (default: 24)
  -syslog_max_entries <num>     Max syslog lines included in JSON (default: 500)
  -<any_scalar_key> <value>     Overrides matching scalar key in config JSON
  -h, --help                    Show this help message
Examples:
  python3 {script_name} -c /etc/ntsysinfo_config.json -syslog_max_entries 1000
  python3 {script_name} -l /var/log/sysinfo_report.json
============================================================"""
    print(usage_text)


def load_config_file(config_path: str) -> dict[str, Any]:
    """Loads parameters from an optional JSON configuration file."""
    with open(config_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError("Configuration JSON root must be an object/dictionary.")
    return data


def coerce_cli_value(raw_val: str, reference: Any = None) -> Any:
    """Converts a CLI string argument to bool, int, float, or str."""
    lower = raw_val.lower()
    if isinstance(reference, bool) or lower in {"true", "false"}:
        if lower in {"true", "1", "yes", "on"}:
            return True
        if lower in {"false", "0", "no", "off"}:
            return False

    if isinstance(reference, int) and not isinstance(reference, bool):
        try:
            return int(raw_val)
        except ValueError:
            pass

    if isinstance(reference, float):
        try:
            return float(raw_val)
        except ValueError:
            pass

    if reference is None:
        try:
            return int(raw_val)
        except ValueError:
            try:
                return float(raw_val)
            except ValueError:
                pass

    return raw_val


def parse_cli_arguments(argv: list[str]) -> tuple[dict[str, Any], str | None, bool]:
    """
    Parses CLI arguments supporting:
      - -h / --help
      - -c / --config <file.json>
      - -l / --log (as flag or followed by true/false)
      - Any -<key> <value> / --<key> <value> scalar override
      - Optional positional <output_file.json>
    """
    cli_overrides: dict[str, Any] = {}
    config_file: str | None = None
    show_help = False

    i = 0
    while i < len(argv):
        token = argv[i]

        if token in {"-h", "--help"}:
            show_help = True
            i += 1
            continue

        if token in {"-c", "--config"}:
            if i + 1 >= len(argv):
                raise ValueError(f"Missing file path after {token}")
            config_file = argv[i + 1]
            i += 2
            continue

        if token.startswith("-"):
            key = token.lstrip("-")
            if not key:
                raise ValueError(f"Invalid option: {token}")

            # Support inline -key=value syntax
            if "=" in key:
                k_name, k_val = key.split("=", 1)
                if k_name == "l":
                    k_name = "log"
                cli_overrides[k_name] = coerce_cli_value(k_val)
                i += 1
                continue

            # Alias -l to -log
            if key == "l":
                key = "log"

            # Check if next token is a value or another flag / end of args
            if i + 1 < len(argv) and not argv[i + 1].startswith("-"):
                next_val = argv[i + 1]
                if key == "log" and next_val.lower() not in {"true", "false", "1", "0", "yes", "no"}:
                    cli_overrides["log"] = True
                    i += 1
                else:
                    cli_overrides[key] = next_val
                    i += 2
            else:
                cli_overrides[key] = True
                i += 1
            continue

        # Positional argument -> output_file
        if "output_file" in cli_overrides:
            raise ValueError(f"Unexpected extra positional argument: {token}")
        cli_overrides["output_file"] = token
        i += 1

    return cli_overrides, config_file, show_help


def sys_log(enabled: bool, severity: int, message: str) -> None:
    """Writes a message to syslog using the CRON facility when enabled."""
    if not enabled:
        return
    syslog.openlog(ident=TAG, logoption=syslog.LOG_PID, facility=syslog.LOG_CRON)
    syslog.syslog(severity, message)
    syslog.closelog()


def check_ubuntu_environment() -> bool:
    """Verifies that the host OS is Ubuntu by inspecting /etc/os-release."""
    if platform.system() != "Linux":
        return False

    os_release_path = "/etc/os-release"
    if not os.path.isfile(os_release_path):
        return False

    try:
        with open(os_release_path, "r", encoding="utf-8") as f:
            content = f.read().lower()
        return "id=ubuntu" in content or "id_like=ubuntu" in content
    except OSError:
        return False


def check_dependencies() -> list[str]:
    """Checks for recommended packages and prints warnings if missing."""
    missing_apt_packages = []

    if not HAS_PSUTIL:
        print(
            "Warning: Python library 'psutil' is not installed. "
            "Falling back to /proc parsing (instant CPU % will be null).",
            file=sys.stderr,
        )
        missing_apt_packages.append("python3-psutil")

    if shutil.which("sar") is None:
        print(
            "Warning: Command 'sar' (sysstat) is not installed. "
            "Daily average CPU usage will be null.",
            file=sys.stderr,
        )
        missing_apt_packages.append("sysstat")

    if missing_apt_packages:
        pkg_list = " ".join(missing_apt_packages)
        print(
            f"Tip: Install missing packages with: sudo apt update && sudo apt install -y {pkg_list}",
            file=sys.stderr,
        )

    return missing_apt_packages


def get_os_info() -> dict:
    distro_name = "Ubuntu"
    if hasattr(platform, "freedesktop_os_release"):
        try:
            os_rel = platform.freedesktop_os_release()
            distro_name = os_rel.get("PRETTY_NAME", distro_name)
        except OSError:
            pass

    return {
        "hostname": socket.gethostname(),
        "os": platform.system(),
        "distro": distro_name,
        "kernel_release": platform.release(),
        "architecture": platform.machine(),
    }


def get_disks_info() -> list:
    valid_fs = {"ext4", "ext3", "xfs", "btrfs", "zfs", "ntfs", "vfat", "exfat"}
    disks = []

    if HAS_PSUTIL:
        for part in psutil.disk_partitions(all=False):
            if part.fstype in valid_fs:
                try:
                    usage = psutil.disk_usage(part.mountpoint)
                    disks.append({
                        "device": part.device,
                        "mountpoint": part.mountpoint,
                        "fstype": part.fstype,
                        "total_gb": round(usage.total / (1024 ** 3), 2),
                        "used_gb": round(usage.used / (1024 ** 3), 2),
                        "free_gb": round(usage.free / (1024 ** 3), 2),
                        "used_percent": usage.percent,
                    })
                except PermissionError:
                    continue
    else:
        seen_devices = set()
        try:
            with open("/proc/mounts", "r", encoding="utf-8") as f:
                for line in f:
                    parts = line.split()
                    if len(parts) >= 3:
                        device, mountpoint, fstype = parts[0], parts[1], parts[2]
                        if fstype in valid_fs and device not in seen_devices:
                            seen_devices.add(device)
                            try:
                                usage = shutil.disk_usage(mountpoint)
                                used_pct = round((usage.used / usage.total) * 100, 1) if usage.total else 0.0
                                disks.append({
                                    "device": device,
                                    "mountpoint": mountpoint,
                                    "fstype": fstype,
                                    "total_gb": round(usage.total / (1024 ** 3), 2),
                                    "used_gb": round(usage.used / (1024 ** 3), 2),
                                    "free_gb": round(usage.free / (1024 ** 3), 2),
                                    "used_percent": used_pct,
                                })
                            except OSError:
                                continue
        except OSError:
            pass

    return disks


def get_memory_info() -> dict:
    if HAS_PSUTIL:
        mem = psutil.virtual_memory()
        return {
            "total_gb": round(mem.total / (1024 ** 3), 2),
            "available_gb": round(mem.available / (1024 ** 3), 2),
            "used_gb": round(mem.used / (1024 ** 3), 2),
            "used_percent": mem.percent,
        }

    meminfo = {}
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                key, val = line.split(":", 1)
                meminfo[key.strip()] = int(val.strip().split()[0]) * 1024
        total = meminfo.get("MemTotal", 0)
        avail = meminfo.get("MemAvailable", meminfo.get("MemFree", 0))
        used = max(0, total - avail)
        used_pct = round((used / total) * 100, 1) if total else 0.0
        return {
            "total_gb": round(total / (1024 ** 3), 2),
            "available_gb": round(avail / (1024 ** 3), 2),
            "used_gb": round(used / (1024 ** 3), 2),
            "used_percent": used_pct,
        }
    except OSError:
        return {}


def get_daily_cpu_sar() -> float | None:
    """Reads daily average CPU usage from sysstat (sar -u) if available."""
    if shutil.which("sar") is None:
        return None
    try:
        output = subprocess.check_output(
            ["sar", "-u"], stderr=subprocess.DEVNULL, text=True
        )
        for line in reversed(output.splitlines()):
            if line.startswith("Average:"):
                parts = line.split()
                idle_str = parts[-1].replace(",", ".")
                return round(100.0 - float(idle_str), 2)
    except (subprocess.SubprocessError, ValueError):
        return None
    return None


def get_cpu_info() -> dict:
    cores = os.cpu_count() or 1
    load_1m, load_5m, load_15m = os.getloadavg()
    instant_pct = psutil.cpu_percent(interval=1) if HAS_PSUTIL else None
    daily_sar_pct = get_daily_cpu_sar()

    return {
        "logical_cores": cores,
        "instant_usage_percent": instant_pct,
        "daily_avg_usage_percent": daily_sar_pct,
        "load_avg_1m": round(load_1m, 2),
        "load_avg_5m": round(load_5m, 2),
        "load_avg_15m": round(load_15m, 2),
        "load_15m_normalized_percent": round((load_15m / cores) * 100, 1),
    }


def parse_syslog_timestamp(ts_str: str, now: datetime) -> datetime | None:
    """Parses either ISO-8601 (Ubuntu 24.04+) or traditional BSD syslog timestamps."""
    try:
        dt = datetime.fromisoformat(ts_str)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=now.tzinfo)
        return dt.astimezone(now.tzinfo)
    except ValueError:
        pass

    try:
        dt = datetime.strptime(f"{now.year} {ts_str}", "%Y %b %d %H:%M:%S")
        dt = dt.replace(tzinfo=now.tzinfo)
        if dt > now + timedelta(days=1):
            dt = dt.replace(year=now.year - 1)
        return dt
    except ValueError:
        return None


def matches_any_pattern(text: str, patterns: tuple[str, ...]) -> bool:
    """Returns True if text contains any excluded substring."""
    return any(pat in text for pat in patterns)


def get_recent_cron_jobs(
    warnings: list[str],
    window_hours: int = 24,
    ignored_commands: tuple[str, ...] = DEFAULT_IGNORED_CRON_COMMANDS,
) -> dict:
    """Extracts CRON CMD executions from the configured time window as compact strings."""
    now = datetime.now(timezone.utc).astimezone()
    cutoff = now - timedelta(hours=window_hours)
    executions = []
    source_used = None

    cron_pattern = re.compile(
        r"^(?P<ts>\S+|\w{3}\s+\d+\s+\d{2}:\d{2}:\d{2})\s+\S+\s+CRON\[\d+\]:\s+\((?P<user>[^)]+)\)\s+CMD\s+\((?P<cmd>.*)\)$"
    )

    log_files = [p for p in ("/var/log/syslog.1", "/var/log/syslog") if os.path.isfile(p)]
    readable_files = [p for p in log_files if os.access(p, os.R_OK)]

    if readable_files:
        source_used = "syslog"
        for path in readable_files:
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as f:
                    for line in f:
                        if "CRON[" not in line or " CMD (" not in line:
                            continue
                        match = cron_pattern.match(line.strip())
                        if not match:
                            continue
                        cmd_str = match.group("cmd").strip()
                        if matches_any_pattern(cmd_str, ignored_commands):
                            continue
                        dt = parse_syslog_timestamp(match.group("ts"), now)
                        if dt and cutoff <= dt <= now:
                            ts_fmt = dt.isoformat(timespec="seconds")
                            user = match.group("user")
                            executions.append(f"{ts_fmt} | {user} | {cmd_str}")
            except OSError:
                continue
    elif shutil.which("journalctl"):
        try:
            cmd = [
                "journalctl",
                "-u", "cron",
                "--since", f"{window_hours} hours ago",
                "--output", "short-iso",
                "--no-pager",
            ]
            output = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, text=True)
            source_used = "journalctl"
            for line in output.splitlines():
                if "CRON[" not in line or " CMD (" not in line:
                    continue
                match = cron_pattern.match(line.strip())
                if match:
                    cmd_str = match.group("cmd").strip()
                    if matches_any_pattern(cmd_str, ignored_commands):
                        continue
                    dt = parse_syslog_timestamp(match.group("ts"), now)
                    ts_fmt = dt.isoformat(timespec="seconds") if dt else match.group("ts")
                    user = match.group("user")
                    executions.append(f"{ts_fmt} | {user} | {cmd_str}")
        except subprocess.SubprocessError:
            source_used = "unavailable"
    else:
        source_used = "unavailable"

    if source_used == "unavailable" or (log_files and not readable_files and not executions):
        msg = "Permission denied reading /var/log/syslog or journalctl for cron logs (add user to 'adm' group)."
        print(f"Warning: {msg}", file=sys.stderr)
        warnings.append(msg)

    return {
        "source": source_used,
        "window_hours": window_hours,
        "total_executions": len(executions),
        "executions": executions,
    }


def get_recent_syslog_entries(
    warnings: list[str],
    window_hours: int = 24,
    max_entries: int = 500,
    ignored_patterns: tuple[str, ...] = DEFAULT_IGNORED_SYSLOG_PATTERNS,
) -> dict:
    """Extracts system log entries from /var/log/syslog (with journalctl fallback) for the last N hours."""
    now = datetime.now(timezone.utc).astimezone()
    cutoff = now - timedelta(hours=window_hours)
    entries: list[str] = []
    source_used = None

    # Matches ISO-8601 or BSD syslog prefix: <timestamp> <host> <rest_of_line>
    syslog_line_pattern = re.compile(
        r"^(?P<ts>\S+|\w{3}\s+\d+\s+\d{2}:\d{2}:\d{2})\s+\S+\s+(?P<rest>.*)$"
    )

    log_files = [p for p in ("/var/log/syslog.1", "/var/log/syslog") if os.path.isfile(p)]
    readable_files = [p for p in log_files if os.access(p, os.R_OK)]

    if readable_files:
        source_used = "/var/log/syslog"
        for path in readable_files:
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as f:
                    for raw_line in f:
                        line = raw_line.strip()
                        if not line:
                            continue
                        match = syslog_line_pattern.match(line)
                        if not match:
                            continue
                        rest = match.group("rest")
                        if matches_any_pattern(rest, ignored_patterns):
                            continue
                        dt = parse_syslog_timestamp(match.group("ts"), now)
                        if dt and cutoff <= dt <= now:
                            ts_fmt = dt.isoformat(timespec="seconds")
                            entries.append(f"{ts_fmt} | {rest}")
            except OSError:
                continue
    elif shutil.which("journalctl"):
        try:
            cmd = [
                "journalctl",
                "--since", f"{window_hours} hours ago",
                "--output", "short-iso",
                "--no-pager",
            ]
            output = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, text=True)
            source_used = "journalctl"
            for raw_line in output.splitlines():
                line = raw_line.strip()
                if not line or line.startswith("-- "):
                    continue
                match = syslog_line_pattern.match(line)
                if not match:
                    continue
                rest = match.group("rest")
                if matches_any_pattern(rest, ignored_patterns):
                    continue
                dt = parse_syslog_timestamp(match.group("ts"), now)
                ts_fmt = dt.isoformat(timespec="seconds") if dt else match.group("ts")
                entries.append(f"{ts_fmt} | {rest}")
        except subprocess.SubprocessError:
            source_used = "unavailable"
    else:
        source_used = "unavailable"

    if source_used == "unavailable" or (log_files and not readable_files and not entries):
        msg = "Permission denied reading /var/log/syslog or journalctl for system logs (add user to 'adm' group)."
        if msg not in warnings:
            print(f"Warning: {msg}", file=sys.stderr)
            warnings.append(msg)

    total_matched = len(entries)
    truncated = False
    if max_entries > 0 and total_matched > max_entries:
        entries = entries[-max_entries:]
        truncated = True

    return {
        "source": source_used,
        "window_hours": window_hours,
        "total_matched": total_matched,
        "returned_entries": len(entries),
        "truncated": truncated,
        "entries": entries,
    }


def main() -> int:
    # Strip whitespace/CR artifacts and ignore empty arguments passed by shell wrappers
    clean_args = [arg.strip() for arg in sys.argv[1:] if arg.strip()]

    # If invoked with no arguments, print help and exit immediately
    if not clean_args:
        print_usage()
        return 0

    try:
        cli_overrides, config_file, show_help = parse_cli_arguments(clean_args)
    except ValueError as exc:
        print(f"Argument error: {exc}", file=sys.stderr)
        print_usage()
        return 1

    if show_help:
        print_usage()
        return 0

    # Load optional JSON config file if provided
    config: dict[str, Any] = {}
    if config_file:
        try:
            config = load_config_file(config_file)
        except (OSError, ValueError, json.JSONDecodeError) as exc:
            print(
                f"Error loading configuration file '{config_file}': {exc}",
                file=sys.stderr,
            )
            return 4

    # Merge CLI overrides onto config (CLI has priority; arrays cannot be overridden via CLI)
    for key, raw_val in cli_overrides.items():
        existing_val = config.get(key)
        if isinstance(existing_val, list):
            print(
                f"Error: Parameter '{key}' is an array and cannot be overridden via command line.",
                file=sys.stderr,
            )
            return 1
        if isinstance(raw_val, str):
            config[key] = coerce_cli_value(raw_val, existing_val)
        else:
            config[key] = raw_val

    output_path = config.get("output_file")
    log_enabled = bool(config.get("log", False))
    cron_window_hours = int(config.get("cron_window_hours", 24))
    syslog_window_hours = int(config.get("syslog_window_hours", 24))
    syslog_max_entries = int(config.get("syslog_max_entries", 500))

    ignored_cron = tuple(
        config.get("ignored_cron_commands", DEFAULT_IGNORED_CRON_COMMANDS)
    )
    ignored_syslog = tuple(
        config.get("ignored_syslog_patterns", DEFAULT_IGNORED_SYSLOG_PATTERNS)
    )

    if not output_path:
        print_usage()
        return 1

    if not check_ubuntu_environment():
        err_msg = "This script is designed exclusively for Ubuntu systems. Execution aborted."
        print(f"Error: {err_msg}", file=sys.stderr)
        sys_log(log_enabled, syslog.LOG_ERR, f"Finished ntsysinfo execution: ERROR - {err_msg}")
        return 3

    missing_packages = check_dependencies()
    warnings = [f"Missing package: {pkg}" for pkg in missing_packages]

    report = {
        "generated_at": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
        "warnings": warnings,
        "system": get_os_info(),
        "cpu": get_cpu_info(),
        "memory": get_memory_info(),
        "disks": get_disks_info(),
        "cron_jobs_last_24h": get_recent_cron_jobs(
            warnings,
            window_hours=cron_window_hours,
            ignored_commands=ignored_cron,
        ),
        "syslog_last_24h": get_recent_syslog_entries(
            warnings,
            window_hours=syslog_window_hours,
            max_entries=syslog_max_entries,
            ignored_patterns=ignored_syslog,
        ),
    }

    try:
        parent_dir = os.path.dirname(os.path.abspath(output_path))
        if parent_dir:
            os.makedirs(parent_dir, exist_ok=True)

        with open(output_path, "w", encoding="utf-8") as f:
            json.dump(report, f, indent=2)
            f.write("\n")

        print(f"Report successfully written to: {output_path}")
        sys_log(
            log_enabled,
            syslog.LOG_INFO,
            f"Finished ntsysinfo execution (completed). Report saved to {output_path}",
        )
        return 0
    except OSError as exc:
        print(f"Error writing output file '{output_path}': {exc}", file=sys.stderr)
        sys_log(
            log_enabled,
            syslog.LOG_ERR,
            f"Finished ntsysinfo execution: ERROR writing '{output_path}' ({exc})",
        )
        return 2


if __name__ == "__main__":
    sys.exit(main())