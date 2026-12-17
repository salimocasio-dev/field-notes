#!/usr/bin/env python3
"""Check a staged Pages site over real HTTP on an isolated loopback preview.

Stdlib-only Python 3.12. Serves the staged directory from `127.0.0.1` (port 0) under a URL
prefix such as `/field-notes/` (anything outside the prefix is a 404, like a project Pages
site), then fetches the pages and files a browser would, and reports every problem.

A root-absolute reference such as `/assets/x.js` resolves outside the prefix and so fails
here, which is the routing mistake this check exists to catch.

Used by `.github/workflows/coqui-pages-staging.yml`; it never touches live Pages and makes
no request beyond loopback.

    python3 .github/scripts/check_pages_preview.py --site <dir> \\
        [--manifest <app-dist>/.vite/manifest.json] [--prefix /field-notes/]
"""

from __future__ import annotations

import argparse
import json
import posixpath
import re
import sys
import threading
import urllib.error
import urllib.parse
import urllib.request
from functools import partial
from html.parser import HTMLParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DEFAULT_PREFIX = "/field-notes/"
NON_LOCAL_REF = re.compile(r"^(?:https?:|data:|//)", re.IGNORECASE)
META_REFRESH_URL = re.compile(r"url\s*=\s*['\"]?([^'\";]+)", re.IGNORECASE)
LOCATION_REPLACE = re.compile(r"location\.replace\(\s*(['\"])(.*?)\1\s*\)")


class _PrefixHandler(BaseHTTPRequestHandler):
    """Serve files under `site_dir` only for URLs that start with `prefix`."""

    def __init__(self, *args: object, site_dir: Path, prefix: str, **kwargs: object) -> None:
        self.site_dir = site_dir
        self.prefix = prefix
        super().__init__(*args, **kwargs)  # type: ignore[arg-type]

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002 - quiet
        return

    def _resolve(self) -> Path | None:
        path = urllib.parse.unquote(urllib.parse.urlsplit(self.path).path)
        if not path.startswith(self.prefix):
            return None
        rel = posixpath.normpath("/" + path[len(self.prefix):]).lstrip("/")
        target = (self.site_dir / rel).resolve()
        if target != self.site_dir and self.site_dir not in target.parents:
            return None
        if target.is_dir():
            if not path.endswith("/"):
                return None  # no directory redirects or listings
            target = target / "index.html"
        return target if target.is_file() else None

    def do_GET(self) -> None:  # noqa: N802 - http.server API
        target = self._resolve()
        if target is None:
            self.send_error(404)
            return
        body = target.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class _Refs(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.refs: list[str] = []
        self.meta_refresh: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        a = {k.lower(): (v or "") for k, v in attrs}
        if tag == "script" and a.get("src"):
            self.refs.append(a["src"])
        elif tag == "link" and a.get("href"):
            self.refs.append(a["href"])
        elif tag == "meta" and a.get("http-equiv", "").lower() == "refresh":
            self.meta_refresh.append(a.get("content", ""))


def _parse(html_text: str) -> _Refs:
    parser = _Refs()
    parser.feed(html_text)
    parser.close()
    return parser


def _get(base: str, url_path: str) -> tuple[int, bytes]:
    try:
        with urllib.request.urlopen(base + url_path, timeout=10) as resp:  # noqa: S310 - loopback
            return resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        exc.close()
        return exc.code, b""
    except (urllib.error.URLError, OSError) as exc:
        raise RuntimeError(f"GET {url_path} failed: {exc}") from exc


def check_preview(
    site_dir: Path,
    *,
    prefix: str = DEFAULT_PREFIX,
    manifest: Path | None = None,
) -> list[str]:
    """Serve `site_dir` on loopback under `prefix`, return a list of problems (empty = pass)."""
    problems, _count = _check(site_dir, prefix=prefix, manifest=manifest)
    return problems


def _check(site_dir: Path, *, prefix: str, manifest: Path | None) -> tuple[list[str], int]:
    site_dir = site_dir.resolve()
    if not prefix.startswith("/") or not prefix.endswith("/"):
        raise ValueError("prefix must start and end with '/'")
    problems: list[str] = []
    urls: set[str] = set()
    server = ThreadingHTTPServer(
        ("127.0.0.1", 0), partial(_PrefixHandler, site_dir=site_dir, prefix=prefix)
    )
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    base = f"http://127.0.0.1:{server.server_address[1]}"

    def expect(url_path: str, expected: bytes | None, label: str) -> bytes | None:
        urls.add(url_path)
        try:
            status, body = _get(base, url_path)
        except RuntimeError as exc:
            problems.append(f"{label}: {exc}")
            return None
        if status != 200:
            problems.append(f"{label}: GET {url_path} returned {status}")
            return None
        if expected is not None and body != expected:
            problems.append(f"{label}: GET {url_path} does not match the staged file")
        return body

    def staged(rel: str) -> bytes | None:
        path = site_dir / rel
        return path.read_bytes() if path.is_file() else None

    try:
        root_bytes = staged("index.html")
        if root_bytes is None:
            problems.append("staged site has no index.html")
        else:
            expect(prefix, root_bytes, "root page")

        app_bytes = staged("app/index.html")
        app_prefix = f"{prefix}app/"
        if app_bytes is None:
            problems.append("staged site has no app/index.html")
        else:
            body = expect(app_prefix, app_bytes, "app page")
            if body is not None:
                for ref in _parse(body.decode("utf-8", "replace")).refs:
                    if NON_LOCAL_REF.match(ref.strip()):
                        continue
                    target = urllib.parse.urljoin(app_prefix, ref.strip())
                    rel = urllib.parse.urlsplit(target).path
                    local = staged("app/" + rel[len(app_prefix):]) if rel.startswith(app_prefix) else None
                    expect(rel, local, f"app/index.html reference {ref!r}")

        if manifest is not None:
            try:
                data = json.loads(manifest.read_text(encoding="utf-8"))
            except (OSError, ValueError) as exc:
                problems.append(f"manifest {manifest} is unreadable: {exc}")
                data = {}
            named: set[str] = set()
            for entry in data.values() if isinstance(data, dict) else []:
                if not isinstance(entry, dict):
                    continue
                for key in ("file",):
                    if isinstance(entry.get(key), str):
                        named.add(entry[key])
                for key in ("css", "assets"):
                    named.update(x for x in entry.get(key) or [] if isinstance(x, str))
            for rel in sorted(named):
                expect(app_prefix + rel, staged("app/" + rel), f"manifest file {rel!r}")

        prueba_prefix = f"{prefix}prueba/"
        prueba = expect(prueba_prefix, None, "prueba page")
        if prueba is not None:
            parsed = _parse(prueba.decode("utf-8", "replace"))
            targets: list[tuple[str, str]] = []
            for content in parsed.meta_refresh:
                m = META_REFRESH_URL.search(content)
                targets.append(("meta refresh", m.group(1).strip() if m else ""))
            if not parsed.meta_refresh:
                problems.append("prueba page has no meta http-equiv=refresh")
            m = LOCATION_REPLACE.search(prueba.decode("utf-8", "replace"))
            if m is None:
                problems.append("prueba page has no location.replace(...)")
            else:
                targets.append(("location.replace", m.group(2)))
            for label, ref in targets:
                resolved = urllib.parse.urlsplit(
                    urllib.parse.urljoin(f"{base}{prueba_prefix}", ref)
                )
                if (
                    ref.strip().startswith("//")
                    or f"{resolved.scheme}://{resolved.netloc}" != base
                    or resolved.path != app_prefix
                ):
                    problems.append(
                        f"prueba {label} goes to {ref!r}, expected the same-origin {app_prefix!r}"
                    )

        curso = expect(f"{prefix}historia/datos/curso.json", None, "course data")
        if curso is not None:
            try:
                json.loads(curso)
            except ValueError as exc:
                problems.append(f"course data is not valid JSON: {exc}")
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)
    return problems, len(urls)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Check a staged Pages site on a loopback preview.")
    parser.add_argument("--site", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, default=None)
    parser.add_argument("--prefix", default=DEFAULT_PREFIX)
    args = parser.parse_args(argv)
    try:
        problems, count = _check(args.site, prefix=args.prefix, manifest=args.manifest)
    except (ValueError, OSError, RuntimeError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    for problem in problems:
        print(f"check_pages_preview: {problem}", file=sys.stderr)
    if problems:
        return 1
    print(f"check_pages_preview: OK ({count} URLs)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
