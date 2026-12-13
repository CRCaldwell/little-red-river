"""Weekly link check for everything the app sends people to (shops, guides, lodges, docks, AGFC and other sources).

Reads every http(s) URL in data/guides, data/local, data/regulations, data/research, data/rivermaps,
data/maps and data/trout_waters.json, fetches each one and sorts the results:

  dead     - DNS failure, connection/TLS failure, 404/410, or 5xx on every try
  parked   - the page loads but looks like a parked or for-sale domain, or redirects to another domain
  blocked  - 401/403/429/999 (Facebook, Instagram and some hosts refuse scripts); needs a human or Claude look
  ok       - everything else

It never edits data. It writes a Markdown report (for the GitHub issue) and exits 0; the workflow decides what
to do with the report. A dead or parked business is a candidate for removal under the project's rule that
every listed business must be verified open, but removal is a reviewed change, never automatic.

Usage: python tools/check_links.py [report.md]
"""
from __future__ import annotations

import json
import re
import ssl
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ["data/guides", "data/local", "data/regulations", "data/research", "data/rivermaps", "data/maps",
           "data/trout_waters.json", "data/flies/shops.json"]
SKIP_FILES = {"directory.json"}  # build input for data/guides/<river>.json; its URLs are checked there
UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) "
      "Version/17.0 Safari/605.1.15 ArkansasTailwatersLinkCheck/1.0")
URL_RE = re.compile(r"https?://[^\s\"'<>)\]]+")
PARKED = re.compile(r"(this domain (is|may be) for sale|buy this domain|domain is parked|parked free|"
                    r"godaddy\.com/forsale|sedoparking|hugedomains|dan\.com|afternic|"
                    r"account (has been )?suspended|website (is )?(coming soon|expired))", re.I)
BLOCKED = {401, 403, 429, 999}


def collect() -> dict[str, list[str]]:
    """{url: [where it appears]} where = 'file: entry name' when the URL sits in an object with a name."""
    found: dict[str, list[str]] = {}

    def walk(node, where: str, name: str | None):
        if isinstance(node, dict):
            n = node.get("name") or node.get("title") or name
            for v in node.values():
                walk(v, where, n)
        elif isinstance(node, list):
            for v in node:
                walk(v, where, name)
        elif isinstance(node, str):
            for u in URL_RE.findall(node):
                u = u.rstrip(".,;")
                if "{q}" in u:  # a shop's search template; its home page is checked instead
                    continue
                found.setdefault(u, [])
                label = f"{where}: {name}" if name else where
                if label not in found[u]:
                    found[u].append(label)

    for s in SOURCES:
        p = ROOT / s
        files = [p] if p.is_file() else sorted(p.glob("**/*.json")) if p.is_dir() else []
        for f in files:
            if f.name in SKIP_FILES:
                continue
            try:
                walk(json.loads(f.read_text()), str(f.relative_to(ROOT)), None)
            except Exception as e:
                print(f"warn: {f}: {e}", file=sys.stderr)
    return found


def check(url: str, tries: int = 3) -> tuple[str, str]:
    last = ""
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "text/html,*/*"})
            with urllib.request.urlopen(req, timeout=25, context=ssl.create_default_context()) as r:
                final = r.geturl()
                body = r.read(200_000).decode("utf-8", "replace")
            a, b = urlsplit(url).hostname or "", urlsplit(final).hostname or ""
            strip = lambda h: h.removeprefix("www.")  # noqa: E731
            if PARKED.search(body):
                return "parked", f"page looks parked or for sale ({final})"
            if strip(a) != strip(b) and not strip(b).endswith(strip(a)):
                return "parked", f"redirects to another site: {final}"
            return "ok", ""
        except urllib.error.HTTPError as e:
            if e.code in BLOCKED:
                return "blocked", f"HTTP {e.code}"
            last = f"HTTP {e.code}"
            if e.code in (404, 410):
                return "dead", last
        except Exception as e:  # DNS, TLS, timeout, reset
            last = f"{type(e).__name__}: {getattr(e, 'reason', e)}"
        time.sleep(3 * (i + 1))
    return "dead", last


def report(results: dict[str, tuple[str, str]], where: dict[str, list[str]]) -> str:
    groups = {k: sorted(u for u, (s, _) in results.items() if s == k) for k in ("dead", "parked", "blocked", "ok")}
    lines = [f"Checked {len(results)} links: {len(groups['dead'])} dead, {len(groups['parked'])} parked or moved, "
             f"{len(groups['blocked'])} refused the script, {len(groups['ok'])} ok.", ""]
    titles = {"dead": "Dead (business may be closed: verify, then remove or fix)",
              "parked": "Parked, for sale, or moved to another site (verify)",
              "blocked": "Refused the script (Facebook, Instagram, some hosts): check by hand or in the monthly Claude review"}
    for k in ("dead", "parked", "blocked"):
        if not groups[k]:
            continue
        lines += [f"### {titles[k]}", ""]
        for u in groups[k]:
            lines.append(f"- {u} ({results[u][1]})  \n  in {'; '.join(where[u][:3])}")
        lines.append("")
    lines.append("Nothing was changed. Under the project rule, anything listed that can't be confirmed open is removed by a reviewed change.")
    return "\n".join(lines)


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    where = collect()
    with ThreadPoolExecutor(max_workers=8) as ex:
        results = dict(zip(where, ex.map(check, where)))
    text = report(results, where)
    print(text)
    if out:
        out.write_text(text)
        problems = sum(1 for s, _ in results.values() if s in ("dead", "parked"))
        (out.with_suffix(".count")).write_text(str(problems))


if __name__ == "__main__":
    main()
