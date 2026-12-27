import argparse
import json
import locale
import os
import sys
from collections import deque
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple
from urllib.parse import urldefrag, urljoin, urlparse

import requests
from bs4 import BeautifulSoup

VERSION = "20261226"

TAG_ATTRS = {
    "a": "href",
    "link": "href",
    "script": "src",
    "img": "src",
    "source": "src",
    "video": "src",
    "audio": "src",
    "iframe": "src",
    "embed": "src",
    "object": "data",
}

MESSAGES: Dict[str, Dict[str, str]] = {
    "it": {
        "cli_desc": "Esegue job di verifica ricorsiva di link HTML da file JSON.",
        "arg_config": "Percorso al file JSON con le sezioni 'config' e 'jobs'",
        "arg_lang": "Forza la lingua ('it' o 'en'); se omesso usa la lingua di sistema",
        "arg_version": "Mostra la versione del programma ed esce",
        "cfg_not_found": "File JSON non trovato: {path}",
        "jobs_missing": "Sezione 'jobs' mancante o vuota.",
        "invalid_root": "Job '{name}': root non valido '{root}'.",
        "file_not_found": "File HTML non trovato",
        "local_file_missing": "File locale non trovato: {path}",
        "job_summary": "[{name}] pagine={pages} pagine_rotte={broken_pages} link_rotti={broken_links} -> MD: {md} | JSON: {json}",
        "md_title": "# Report Job: {name}",
        "md_version": "- **Versione:** `{version}`",
        "md_root": "- **Root:** `{root}`",
        "md_timeout": "- **Timeout:** {timeout}s",
        "md_maxfiles": "- **Max files:** {maxfiles} (raggiunto: `{reached}`)",
        "md_pages_checked": "- **Pagine verificate:** {count}",
        "md_broken_pages_cnt": "- **Pagine non trovate / errore:** {count}",
        "md_broken_links_cnt": "- **Link/risorse non trovati / errore:** {count}",
        "md_json_ref": "- **JSON per pagina:** `{path}`",
        "md_h_broken_pages": "## Pagine non trovate",
        "md_h_broken_links": "## Link e risorse non trovati",
        "md_none": "- Nessuna.",
        "md_none_links": "- Nessuno.",
        "md_page_item": "- `{page}` (parent: `{parent}`, stato: `{status}`, errore: {error})",
        "md_link_item": "- [{kind}] `{target}` in `{source}` (`<{tag}>`, stato: `{status}`, errore: {error})",
    },
    "en": {
        "cli_desc": "Runs recursive HTML link verification jobs from a JSON file.",
        "arg_config": "Path to the JSON file containing 'config' and 'jobs' sections",
        "arg_lang": "Force language ('it' or 'en'); defaults to system locale",
        "arg_version": "Show program version and exit",
        "cfg_not_found": "JSON file not found: {path}",
        "jobs_missing": "'jobs' section is missing or empty.",
        "invalid_root": "Job '{name}': invalid root '{root}'.",
        "file_not_found": "HTML file not found",
        "local_file_missing": "Local file not found: {path}",
        "job_summary": "[{name}] pages={pages} broken_pages={broken_pages} broken_links={broken_links} -> MD: {md} | JSON: {json}",
        "md_title": "# Job Report: {name}",
        "md_version": "- **Version:** `{version}`",
        "md_root": "- **Root:** `{root}`",
        "md_timeout": "- **Timeout:** {timeout}s",
        "md_maxfiles": "- **Max files:** {maxfiles} (reached: `{reached}`)",
        "md_pages_checked": "- **Pages checked:** {count}",
        "md_broken_pages_cnt": "- **Missing / error pages:** {count}",
        "md_broken_links_cnt": "- **Missing / error links or assets:** {count}",
        "md_json_ref": "- **Per-page JSON:** `{path}`",
        "md_h_broken_pages": "## Missing pages",
        "md_h_broken_links": "## Missing links and assets",
        "md_none": "- None.",
        "md_none_links": "- None.",
        "md_page_item": "- `{page}` (parent: `{parent}`, status: `{status}`, error: {error})",
        "md_link_item": "- [{kind}] `{target}` in `{source}` (`<{tag}>`, status: `{status}`, error: {error})",
    },
}


def detect_default_language() -> str:
    override = os.environ.get("LINK_CHECKER_LANG", "").strip().lower()
    if override.startswith("it"):
        return "it"
    if override.startswith("en"):
        return "en"

    candidates: List[str] = []
    try:
        loc, _ = locale.getlocale()
        if loc:
            candidates.append(loc)
    except Exception:
        pass

    for env_key in ("LC_ALL", "LC_MESSAGES", "LANG"):
        val = os.environ.get(env_key, "")
        if val:
            candidates.append(val)

    for cand in candidates:
        normalized = cand.replace("-", "_").lower()
        if normalized == "it" or normalized.startswith("it_"):
            return "it"

    return "en"


def tr(lang: str, key: str, **kwargs: Any) -> str:
    catalog = MESSAGES.get(lang, MESSAGES["en"])
    template = catalog.get(key, MESSAGES["en"][key])
    return template.format(**kwargs)


@dataclass
class LinkCheckResult:
    target: str
    tag: str
    kind: str  # "internal_page", "internal_asset", "external_first_level", "local_file"
    ok: bool
    status: Optional[int]
    error: str = ""


@dataclass
class PageReport:
    page: str
    depth: int
    parent: Optional[str]
    status: Optional[int]
    ok: bool
    error: str
    total_links: int
    broken_links_count: int
    links: List[Dict[str, Any]]


def normalize_url(base: str, raw_url: str) -> Optional[str]:
    if not raw_url:
        return None
    raw_url = raw_url.strip()
    if raw_url.startswith(("mailto:", "tel:", "javascript:", "data:", "blob:")):
        return None
    joined = urljoin(base, raw_url)
    clean, _ = urldefrag(joined)
    return clean


def is_same_host(url: str, root_host: str) -> bool:
    parsed = urlparse(url)
    return parsed.scheme in ("http", "https") and parsed.netloc.lower() == root_host.lower()


def looks_like_html_page(url: str, content_type: str = "") -> bool:
    if "text/html" in content_type.lower():
        return True
    path = urlparse(url).path.lower()
    return path == "" or path.endswith(("/", ".html", ".htm", ".php", ".asp", ".aspx"))


def check_local_file(base_file: Path, raw_url: str, lang: str) -> Tuple[bool, Optional[int], str]:
    parsed = urlparse(raw_url)
    if parsed.scheme in ("http", "https"):
        return False, None, "external_in_local_mode"
    rel_path = parsed.path
    if not rel_path:
        return True, 200, ""
    target_path = (base_file.parent / rel_path).resolve()
    if target_path.exists():
        return True, 200, ""
    return False, 404, tr(lang, "local_file_missing", path=target_path)


def check_http_url(
    session: requests.Session,
    url: str,
    timeout: float,
    allow_get_fallback: bool = True,
) -> Tuple[bool, Optional[int], str, str]:
    try:
        resp = session.head(url, timeout=timeout, allow_redirects=True)
        status = resp.status_code
        content_type = resp.headers.get("Content-Type", "")

        if allow_get_fallback and status in (403, 405, 501):
            resp.close()
            resp = session.get(url, timeout=timeout, allow_redirects=True, stream=True)
            status = resp.status_code
            content_type = resp.headers.get("Content-Type", "")

        resp.close()
        if 200 <= status < 400:
            return True, status, content_type, ""
        return False, status, content_type, f"HTTP {status}"
    except requests.RequestException as exc:
        if allow_get_fallback:
            try:
                resp = session.get(url, timeout=timeout, allow_redirects=True, stream=True)
                status = resp.status_code
                content_type = resp.headers.get("Content-Type", "")
                resp.close()
                if 200 <= status < 400:
                    return True, status, content_type, ""
                return False, status, content_type, f"HTTP {status}"
            except requests.RequestException as exc2:
                return False, None, "", str(exc2)
        return False, None, "", str(exc)


def extract_links(html: str, base_url: str) -> List[Tuple[str, str]]:
    soup = BeautifulSoup(html, "html.parser")
    found: List[Tuple[str, str]] = []

    for tag_name, attr in TAG_ATTRS.items():
        for el in soup.find_all(tag_name):
            val = el.get(attr)
            if isinstance(val, list):
                val = val[0] if val else ""
            norm = normalize_url(base_url, val or "")
            if norm:
                found.append((tag_name, norm))

    for el in soup.find_all(["img", "source"]):
        srcset = el.get("srcset")
        if srcset:
            for item in str(srcset).split(","):
                part = item.strip().split(" ")[0]
                norm = normalize_url(base_url, part)
                if norm:
                    found.append((f"{el.name}[srcset]", norm))

    return found


def run_job(job: Dict[str, Any], global_config: Dict[str, Any], lang: str) -> Dict[str, Any]:
    name = str(job["name"])
    root = str(job["root"])
    markdown_path = Path(job["markdown"])
    json_path = Path(job["json"])
    timeout = float(job.get("timeout", 30))
    max_files = int(job.get("maxfiles", 9999))

    max_depth = int(global_config.get("max_depth", 50))
    verify_ssl = bool(global_config.get("verify_ssl", True))
    user_agent = str(global_config.get("user_agent", f"RecursiveLinkChecker/{VERSION}"))

    root_path = Path(root)
    is_local_html = root_path.exists() and root_path.is_file()

    visited_pages: Set[str] = set()
    checked_targets: Dict[str, Tuple[bool, Optional[int], str]] = {}
    external_first_level_checked: Set[str] = set()
    pages_report: List[PageReport] = []
    limit_reached = False

    queue: deque[Tuple[str, int, Optional[str]]] = deque()
    if is_local_html:
        root_key = root_path.resolve().as_uri()
        queue.append((root_key, 0, None))
        root_host = ""
    else:
        parsed_root = urlparse(root)
        if parsed_root.scheme not in ("http", "https"):
            raise ValueError(tr(lang, "invalid_root", name=name, root=root))
        root_url, _ = urldefrag(root)
        root_host = parsed_root.netloc
        queue.append((root_url, 0, None))

    session = requests.Session()
    session.headers.update({"User-Agent": user_agent})
    session.verify = verify_ssl

    while queue:
        if len(visited_pages) >= max_files:
            limit_reached = True
            break

        current, depth, parent = queue.popleft()
        if current in visited_pages:
            continue
        visited_pages.add(current)

        html_content: Optional[str] = None
        page_status: Optional[int] = None
        page_ok = True
        page_error = ""
        base_ref = current
        page_links: List[LinkCheckResult] = []

        if current.startswith("file://"):
            local_file = Path(urlparse(current).path)
            if not local_file.exists():
                page_ok = False
                page_status = 404
                page_error = tr(lang, "file_not_found")
            else:
                page_status = 200
                html_content = local_file.read_text(encoding="utf-8", errors="replace")
                base_ref = local_file.as_uri()
        else:
            try:
                resp = session.get(current, timeout=timeout, allow_redirects=True)
                page_status = resp.status_code
                ctype = resp.headers.get("Content-Type", "")
                if page_status >= 400:
                    page_ok = False
                    page_error = f"HTTP {page_status}"
                elif looks_like_html_page(current, ctype):
                    html_content = resp.text
                base_ref = resp.url
            except requests.RequestException as exc:
                page_ok = False
                page_error = str(exc)

        if html_content is not None:
            for tag, target in extract_links(html_content, base_ref):
                if is_local_html:
                    parsed = urlparse(target)
                    if parsed.scheme in ("http", "https"):
                        if target not in external_first_level_checked:
                            external_first_level_checked.add(target)
                            ok, status, _, err = check_http_url(session, target, timeout)
                            checked_targets[target] = (ok, status, err)
                        else:
                            ok, status, err = checked_targets[target]
                        page_links.append(
                            LinkCheckResult(target, tag, "external_first_level", ok, status, err)
                        )
                    else:
                        ok, status, err = check_local_file(root_path.resolve(), target, lang)
                        if err != "external_in_local_mode":
                            page_links.append(
                                LinkCheckResult(target, tag, "local_file", ok, status, err)
                            )
                else:
                    if is_same_host(target, root_host):
                        if target not in checked_targets:
                            ok, status, ctype, err = check_http_url(session, target, timeout)
                            checked_targets[target] = (ok, status, err)
                        else:
                            ok, status, err = checked_targets[target]
                            ctype = ""
                        kind = "internal_page" if tag == "a" else "internal_asset"
                        page_links.append(LinkCheckResult(target, tag, kind, ok, status, err))
                        if (
                            ok
                            and tag == "a"
                            and looks_like_html_page(target, ctype)
                            and depth < max_depth
                            and target not in visited_pages
                            and len(visited_pages) + len(queue) < max_files
                        ):
                            queue.append((target, depth + 1, current))
                    else:
                        parsed_t = urlparse(target)
                        if parsed_t.scheme in ("http", "https"):
                            if target not in checked_targets:
                                ok, status, _, err = check_http_url(session, target, timeout)
                                checked_targets[target] = (ok, status, err)
                                external_first_level_checked.add(target)
                            else:
                                ok, status, err = checked_targets[target]
                            page_links.append(
                                LinkCheckResult(target, tag, "external_first_level", ok, status, err)
                            )

        broken_count = sum(1 for l in page_links if not l.ok)
        pages_report.append(
            PageReport(
                page=current,
                depth=depth,
                parent=parent,
                status=page_status,
                ok=page_ok,
                error=page_error,
                total_links=len(page_links),
                broken_links_count=broken_count,
                links=[asdict(l) for l in page_links],
            )
        )

    session.close()

    json_path.parent.mkdir(parents=True, exist_ok=True)
    json_payload = {
        "version": VERSION,
        "language": lang,
        "job_name": name,
        "root": root,
        "timeout": timeout,
        "maxfiles": max_files,
        "maxfiles_reached": limit_reached,
        "pages_checked": len(pages_report),
        "pages": [asdict(p) for p in pages_report],
    }
    json_path.write_text(json.dumps(json_payload, indent=2, ensure_ascii=False), encoding="utf-8")

    markdown_path.parent.mkdir(parents=True, exist_ok=True)
    broken_pages = [p for p in pages_report if not p.ok]
    broken_links = [(p.page, l) for p in pages_report for l in p.links if not l["ok"]]

    md_lines = [
        tr(lang, "md_title", name=name),
        tr(lang, "md_version", version=VERSION),
        tr(lang, "md_root", root=root),
        tr(lang, "md_timeout", timeout=timeout),
        tr(lang, "md_maxfiles", maxfiles=max_files, reached=limit_reached),
        tr(lang, "md_pages_checked", count=len(pages_report)),
        tr(lang, "md_broken_pages_cnt", count=len(broken_pages)),
        tr(lang, "md_broken_links_cnt", count=len(broken_links)),
        tr(lang, "md_json_ref", path=json_path),
        "",
        tr(lang, "md_h_broken_pages"),
    ]
    if not broken_pages:
        md_lines.append(tr(lang, "md_none"))
    else:
        for p in broken_pages:
            md_lines.append(
                tr(
                    lang,
                    "md_page_item",
                    page=p.page,
                    parent=p.parent,
                    status=p.status,
                    error=p.error,
                )
            )

    md_lines.extend(["", tr(lang, "md_h_broken_links")])
    if not broken_links:
        md_lines.append(tr(lang, "md_none_links"))
    else:
        for src, l in broken_links:
            md_lines.append(
                tr(
                    lang,
                    "md_link_item",
                    kind=l["kind"],
                    target=l["target"],
                    source=src,
                    tag=l["tag"],
                    status=l["status"],
                    error=l["error"],
                )
            )

    markdown_path.write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    return {
        "name": name,
        "pages_checked": len(pages_report),
        "broken_pages": len(broken_pages),
        "broken_links": len(broken_links),
        "json": str(json_path),
        "markdown": str(markdown_path),
    }


def main() -> None:
    try:
        locale.setlocale(locale.LC_ALL, "")
    except locale.Error:
        pass

    pre_parser = argparse.ArgumentParser(add_help=False)
    pre_parser.add_argument("--lang", choices=["it", "en"])
    pre_args, _ = pre_parser.parse_known_args()
    lang = pre_args.lang or detect_default_language()

    parser = argparse.ArgumentParser(description=tr(lang, "cli_desc"))
    parser.add_argument("config_json", help=tr(lang, "arg_config"))
    parser.add_argument("--lang", choices=["it", "en"], default=lang, help=tr(lang, "arg_lang"))
    parser.add_argument("--version", action="version", version=f"%(prog)s {VERSION}", help=tr(lang, "arg_version"))
    args = parser.parse_args()

    lang = args.lang
    cfg_file = Path(args.config_json)
    if not cfg_file.exists():
        print(tr(lang, "cfg_not_found", path=cfg_file), file=sys.stderr)
        sys.exit(1)

    data = json.loads(cfg_file.read_text(encoding="utf-8"))
    global_config = data.get("config", {})
    jobs = data.get("jobs", [])

    if not isinstance(jobs, list) or not jobs:
        print(tr(lang, "jobs_missing"), file=sys.stderr)
        sys.exit(1)

    for job in jobs:
        summary = run_job(job, global_config, lang)
        print(
            tr(
                lang,
                "job_summary",
                name=summary["name"],
                pages=summary["pages_checked"],
                broken_pages=summary["broken_pages"],
                broken_links=summary["broken_links"],
                md=summary["markdown"],
                json=summary["json"],
            )
        )


if __name__ == "__main__":
    main()