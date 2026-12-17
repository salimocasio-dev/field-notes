#!/usr/bin/env python3
"""Stage the Coquí static site directory for GitHub Pages artifact upload.

Stdlib-only Python 3.12 script invoked by `.github/workflows/coqui-sitio.yml` (live,
`--app-kind flutter`, the default) and by the isolated staging workflow
`.github/workflows/coqui-pages-staging.yml` (`--app-kind vite`, never deployed).
Combines the repo root landing page, the freshly built web app, the
runtime `historia/` tree (excluding `historia/tools/` and `historia/notas/`),
the runtime content trees `content/town/`, `content/check/`, `content/games/` and
`content/lines/` (RUNTIME_CONTENT_TREES; each one that exists is staged into
`content/<tree>/`, excluding `*.py`, `*.dart`, `README.md` and cache/junk at any
depth), and the lightweight `prueba/index.html` redirect into one clean directory.
`content/word_assets/` and `content/story_thumbs/` are drawing recipes, not
runtime, and are never staged. A tree that exists must stage at least one `.json`
file; `content/town/es/manifest.json` is also required when town exists.

Two app kinds share the same layout (`/app/`, `/prueba/`, `historia/`, `content/`):

- `flutter` (default): the app dir must hold `index.html` and `main.dart.js` and must
  not hold a `.vite/manifest.json` (that is the other kind).
- `vite`: the app dir is the `@coqui/app` build made with `--manifest`. It must hold
  `index.html` and `.vite/manifest.json`, never `main.dart.js`. The manifest is validated
  (`validate_vite_manifest`: an `index.html` entry, only relative in-folder paths, content-hashed
  JS/CSS chunks, every named file present) and `index.html` must load the manifest entry and
  its CSS by relative addresses, so routing keeps working under `/<repo>/app/`. The `.vite/`
  folder is never copied into the staged site.

The helper rule (`is_content_helper_name`) and RUNTIME_CONTENT_TREES are the single
source of truth: `sitio_publish_gate.py` imports them for its publish-trigger paths.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import posixpath
import re
import shutil
import sys
from html.parser import HTMLParser
from pathlib import Path

REQUIRED_STAGED_FILES = (
    "index.html",
    "app/index.html",
    "app/main.dart.js",
    "historia/datos/curso.json",
    "historia/audio/ready.json",
)

REQUIRED_STAGED_FILES_VITE = (
    "index.html",
    "app/index.html",
    "historia/datos/curso.json",
    "historia/audio/ready.json",
)

APP_KINDS = ("flutter", "vite")
VITE_MANIFEST = ".vite/manifest.json"
VITE_HASHED_JS = re.compile(r"-[A-Za-z0-9_-]{8,}\.(?:js|mjs)$")
VITE_HASHED_CSS = re.compile(r"-[A-Za-z0-9_-]{8,}\.css$")
VITE_HASHED_ANY = re.compile(r"-[A-Za-z0-9_-]{8,}\.[A-Za-z0-9]+$")
VITE_CODE_KEY = re.compile(r"\.(?:html|js|mjs|cjs|jsx|ts|mts|cts|tsx)$", re.IGNORECASE)
NON_LOCAL_REF = re.compile(r"^(?:https?:|data:|//)", re.IGNORECASE)

HISTORIA_TOP_EXCLUDES = frozenset({"tools", "notas"})
ANY_DEPTH_EXCLUDES = frozenset({"__pycache__", ".DS_Store"})
RUNTIME_CONTENT_TREES = ("town", "check", "games", "lines")
CONTENT_HELPER_FILENAMES = frozenset({"README.md"})
CONTENT_HELPER_SUFFIXES = (".py", ".dart")


def is_content_helper_name(name: str) -> bool:
    """Return True if a file name is a non-runtime helper (README, script, source)."""
    return name in CONTENT_HELPER_FILENAMES or name.endswith(CONTENT_HELPER_SUFFIXES)


def _is_content_excluded(directory: Path, name: str) -> bool:
    if name in ANY_DEPTH_EXCLUDES:
        return True
    if is_content_helper_name(name):
        return (directory / name).is_file()
    return False


def _sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(65536)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def compute_site_digest(out_dir: Path) -> tuple[str, int]:
    """Compute a deterministic SHA-256 over all files in `out_dir`."""
    files = sorted(
        (p for p in out_dir.rglob("*") if p.is_file()),
        key=lambda p: p.relative_to(out_dir).as_posix(),
    )
    outer = hashlib.sha256()
    for path in files:
        rel = path.relative_to(out_dir).as_posix()
        file_digest = _sha256_file(path)
        outer.update(rel.encode("utf-8"))
        outer.update(b"\0")
        outer.update(file_digest.encode("ascii"))
        outer.update(b"\n")
    return outer.hexdigest(), len(files)


def _is_same_or_parent(candidate: Path, target: Path) -> bool:
    try:
        target.relative_to(candidate)
        return True
    except ValueError:
        return False


def _reject_symlinks(
    root: Path,
    *,
    top_level_excludes: frozenset[str] = frozenset(),
    any_depth_excludes: frozenset[str] = frozenset(),
) -> None:
    """Fail if `root` or any non-excluded entry inside it is a symlink."""
    if root.is_symlink():
        raise ValueError(f"refusing to stage symlink: {root}")
    root_resolved = root.resolve()
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        current = Path(dirpath)
        is_top = current.resolve() == root_resolved
        excluded = set(any_depth_excludes)
        if is_top:
            excluded.update(top_level_excludes)

        kept_dirs: list[str] = []
        for name in dirnames:
            if name in excluded:
                continue
            entry = current / name
            if entry.is_symlink():
                raise ValueError(f"refusing to stage symlink: {entry}")
            kept_dirs.append(name)
        dirnames[:] = kept_dirs

        for name in filenames:
            if name in excluded:
                continue
            entry = current / name
            if entry.is_symlink():
                raise ValueError(f"refusing to stage symlink: {entry}")


def _safe_relative(ref: str, what: str) -> str:
    """Return the normalized relative POSIX path of `ref`, or raise ValueError."""
    if not isinstance(ref, str) or ref == "":
        raise ValueError(f"{what}: empty or non-string path {ref!r}")
    if "\\" in ref or "\0" in ref:
        raise ValueError(f"{what}: backslash or NUL in path {ref!r}")
    if ref.startswith("/"):
        raise ValueError(f"{what}: absolute path {ref!r} (must be relative)")
    clean = posixpath.normpath(ref)
    if clean == "." or ".." in ref.split("/"):
        raise ValueError(f"{what}: path {ref!r} leaves the app folder")
    return clean


def _as_list(value: object, what: str) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list):
        raise ValueError(f"{what}: expected a list")
    return value


def _load_vite_manifest(app_dir: Path) -> dict[str, dict]:
    path = app_dir / VITE_MANIFEST
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise ValueError(f"vite manifest {path} is not valid JSON: {exc}") from exc
    if not isinstance(manifest, dict) or not all(isinstance(v, dict) for v in manifest.values()):
        raise ValueError("vite manifest must be a JSON object of entry objects")
    entry = manifest.get("index.html")
    if not isinstance(entry, dict) or entry.get("isEntry") is not True:
        raise ValueError('vite manifest has no "index.html" entry with isEntry: true')
    return manifest


def validate_vite_manifest(app_dir: Path) -> list[str]:
    """Validate `<app_dir>/.vite/manifest.json`; return the sorted files it names (relative)."""
    manifest = _load_vite_manifest(app_dir)
    app_root = app_dir.resolve()
    named: set[str] = set()

    def _check_file(ref: object, where: str, pattern: re.Pattern[str] | None, what: str) -> None:
        rel = _safe_relative(ref, where)  # type: ignore[arg-type]
        if pattern is not None and not pattern.search(rel):
            raise ValueError(f"{where}: {rel} is not a content-hashed {what}")
        target = app_dir / rel
        if not target.is_file() or target.is_symlink() or app_root not in target.resolve().parents:
            raise ValueError(f"{where}: {rel} is not a regular file inside the app folder")
        named.add(rel)

    for key, entry in manifest.items():
        bare_key = key.split("?", 1)[0]
        is_code = (
            VITE_CODE_KEY.search(bare_key) is not None
            or any(entry.get(f) is True for f in ("isEntry", "isDynamicEntry", "isWorkerEntry"))
            or any(entry.get(f) for f in ("imports", "dynamicImports", "css"))
        )
        where = f"manifest[{key}].file"
        if is_code:
            _check_file(entry.get("file"), where, VITE_HASHED_JS, "JS chunk (.js/.mjs)")
        elif bare_key.lower().endswith(".css"):
            _check_file(entry.get("file"), where, VITE_HASHED_CSS, "CSS file")
        else:
            _check_file(entry.get("file"), where, VITE_HASHED_ANY, "asset")
        for css in _as_list(entry.get("css"), f"manifest[{key}].css"):
            _check_file(css, f"manifest[{key}].css", VITE_HASHED_CSS, "CSS file")
        for asset in _as_list(entry.get("assets"), f"manifest[{key}].assets"):
            _check_file(asset, f"manifest[{key}].assets", None, "asset")
        # imports/dynamicImports name other manifest KEYS (source paths such as
        # "../../packages/x/src/index.ts"), not files; the files they lead to are checked above.
        for field in ("imports", "dynamicImports"):
            for ref in _as_list(entry.get(field), f"manifest[{key}].{field}"):
                if ref not in manifest:
                    raise ValueError(f"manifest[{key}].{field}: {ref!r} is not a manifest key")
    return sorted(named)


class _RefCollector(HTMLParser):
    """Collect `<script src>` and `<link href>` references of an HTML page."""

    def __init__(self) -> None:
        super().__init__()
        self.scripts: list[tuple[str, bool]] = []  # (src, is_module)
        self.links: list[tuple[str, str]] = []  # (href, rel)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        a = {k.lower(): (v or "") for k, v in attrs}
        if tag == "script" and "src" in a:
            self.scripts.append((a["src"], a.get("type", "").lower() == "module"))
        elif tag == "link" and "href" in a:
            self.links.append((a["href"], a.get("rel", "").lower()))


def _local_ref(ref: str, what: str) -> str | None:
    """Normalized app-relative path of a local reference, None if it is external."""
    ref = ref.strip()
    if NON_LOCAL_REF.match(ref) or ref.startswith("#"):
        return None
    return _safe_relative(re.split(r"[?#]", ref, maxsplit=1)[0], what)


def validate_vite_index(app_dir: Path) -> None:
    """Check `<app_dir>/index.html` loads the manifest entry and its CSS by relative addresses."""
    manifest = _load_vite_manifest(app_dir)
    entry = manifest["index.html"]
    entry_file = _safe_relative(entry.get("file"), "manifest[index.html].file")
    entry_css = {_safe_relative(c, "manifest[index.html].css") for c in _as_list(entry.get("css"), "css")}
    parser = _RefCollector()
    parser.feed((app_dir / "index.html").read_text(encoding="utf-8"))
    parser.close()

    for src, is_module in parser.scripts:
        rel = _local_ref(src, f"app/index.html <script src={src!r}>")
        if rel is None:
            continue
        if not (app_dir / rel).is_file():
            raise ValueError(f"app/index.html <script src={src!r}> does not exist in the app folder")
        if is_module and rel != entry_file:
            raise ValueError(
                f"app/index.html module script {src!r} is not the manifest entry {entry_file!r}"
            )
    if not any(m and _local_ref(s, "script") == entry_file for s, m in parser.scripts):
        raise ValueError(f"app/index.html does not load the manifest entry {entry_file!r}")

    linked: set[str] = set()
    for href, rel_attr in parser.links:
        rel = _local_ref(href, f"app/index.html <link href={href!r}>")
        if rel is None:
            continue
        if not (app_dir / rel).is_file():
            raise ValueError(f"app/index.html <link href={href!r}> does not exist in the app folder")
        if "stylesheet" in rel_attr:
            linked.add(rel)
    missing_css = sorted(entry_css - linked)
    if missing_css:
        raise ValueError(f"app/index.html does not link entry CSS: {', '.join(missing_css)}")


def stage_site(
    *,
    repo_root: Path,
    app_dir: Path,
    out_dir: Path,
    clean: bool = False,
    app_kind: str = "flutter",
) -> tuple[str, int]:
    """Validate inputs, stage the Pages site into `out_dir`, and return `(sha256, file_count)`."""
    if app_kind not in APP_KINDS:
        raise ValueError(f"unknown app kind {app_kind!r}; expected one of {', '.join(APP_KINDS)}")
    repo_root_raw = repo_root
    app_dir_raw = app_dir
    repo_root = repo_root.resolve()
    app_dir = app_dir.resolve()
    out_dir = out_dir.resolve()

    root_index = repo_root / "index.html"
    historia_dir = repo_root / "historia"
    historia_resolved = historia_dir.resolve()
    content_dir = repo_root / "content"
    content_trees = {name: content_dir / name for name in RUNTIME_CONTENT_TREES}
    content_resolved = {name: path.resolve() for name, path in content_trees.items()}
    app_index = app_dir / "index.html"
    app_main_js = app_dir / "main.dart.js"

    if (
        _is_same_or_parent(out_dir, repo_root)
        or _is_same_or_parent(out_dir, app_dir)
        or _is_same_or_parent(app_dir, out_dir)
        or _is_same_or_parent(out_dir, historia_resolved)
        or _is_same_or_parent(historia_resolved, out_dir)
        or any(
            _is_same_or_parent(out_dir, resolved) or _is_same_or_parent(resolved, out_dir)
            for resolved in content_resolved.values()
        )
    ):
        raise ValueError(
            f"refusing to use --out {out_dir}: overlaps with --repo-root, --app-dir, "
            "historia/, or a runtime content tree (content/town, check, games, lines)"
        )

    if repo_root_raw.is_symlink():
        raise ValueError(f"refusing to stage symlink repo root: {repo_root_raw}")
    if app_dir_raw.is_symlink():
        raise ValueError(f"refusing to stage symlink app dir: {app_dir_raw}")
    if root_index.is_symlink():
        raise ValueError(f"refusing to stage symlink: {root_index}")
    if not root_index.is_file():
        raise ValueError(f"missing required repo file: {root_index}")
    if historia_dir.is_symlink():
        raise ValueError(f"refusing to stage symlink: {historia_dir}")
    if not historia_dir.is_dir():
        raise ValueError(f"missing required historia directory: {historia_dir}")
    if content_dir.is_symlink():
        raise ValueError(f"refusing to stage symlink: {content_dir}")
    for name, tree_dir in content_trees.items():
        if tree_dir.is_symlink():
            raise ValueError(f"refusing to stage symlink: {tree_dir}")
        if tree_dir.exists() and not tree_dir.is_dir():
            raise ValueError(f"expected directory for content/{name}: {tree_dir}")
    if not app_index.is_file():
        raise ValueError(f"missing required built app file: {app_index}")
    vite_manifest = app_dir / VITE_MANIFEST
    if app_kind == "flutter":
        if not app_main_js.is_file():
            raise ValueError(f"missing required built app file: {app_main_js}")
        if vite_manifest.exists():
            raise ValueError(
                f"app dir {app_dir} holds {VITE_MANIFEST}: that is a Vite build, pass --app-kind vite"
            )
    else:
        if app_main_js.exists():
            raise ValueError(
                f"app dir {app_dir} holds main.dart.js: that is a Flutter build, use --app-kind flutter"
            )
        if not vite_manifest.is_file():
            raise ValueError(f"missing required built app file: {vite_manifest}")

    _reject_symlinks(app_dir)
    _reject_symlinks(
        historia_dir,
        top_level_excludes=HISTORIA_TOP_EXCLUDES,
        any_depth_excludes=ANY_DEPTH_EXCLUDES,
    )
    if app_kind == "vite":
        validate_vite_manifest(app_dir)
        validate_vite_index(app_dir)
    present_trees = [name for name, tree_dir in content_trees.items() if tree_dir.is_dir()]
    for name in present_trees:
        _reject_symlinks(
            content_trees[name],
            any_depth_excludes=ANY_DEPTH_EXCLUDES,
        )

    prueba_dir = repo_root / "prueba"
    prueba_index = prueba_dir / "index.html"
    if prueba_dir.is_symlink():
        raise ValueError(f"refusing to stage symlink: {prueba_dir}")
    if prueba_index.is_symlink():
        raise ValueError(f"refusing to stage symlink: {prueba_index}")

    if out_dir.exists():
        if out_dir.is_file() or out_dir.is_symlink():
            if not clean:
                raise ValueError(
                    f"output path {out_dir} exists; pass --clean to replace it"
                )
            out_dir.unlink()
        elif out_dir.is_dir():
            if any(out_dir.iterdir()):
                if not clean:
                    raise ValueError(
                        f"output directory {out_dir} is not empty; pass --clean to replace it"
                    )
                shutil.rmtree(out_dir)

    out_dir.mkdir(parents=True, exist_ok=True)

    # 1. Root landing page
    shutil.copy2(root_index, out_dir / "index.html")

    # 2. Built web app (a Vite build's `.vite/` manifest folder is never staged)
    def _ignore_app(directory: str, names: list[str]) -> set[str]:
        if app_kind == "vite" and Path(directory).resolve() == app_dir:
            return {name for name in names if name == ".vite"}
        return set()

    shutil.copytree(app_dir, out_dir / "app", ignore=_ignore_app)

    # 3. Runtime historia/ tree (excluding top-level tools/ and notas/, plus cache/junk)
    def _ignore_historia(directory: str, names: list[str]) -> set[str]:
        ignored = {name for name in names if name in ANY_DEPTH_EXCLUDES}
        if Path(directory).resolve() == historia_resolved:
            ignored.update(name for name in names if name in HISTORIA_TOP_EXCLUDES)
        return ignored

    shutil.copytree(historia_dir, out_dir / "historia", ignore=_ignore_historia)

    # 4. Runtime content/<tree>/ trees (excluding cache/junk and non-runtime helpers)
    def _ignore_content(directory: str, names: list[str]) -> set[str]:
        dir_path = Path(directory)
        return {name for name in names if _is_content_excluded(dir_path, name)}

    for name in present_trees:
        tree_out = out_dir / "content" / name
        tree_out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(content_trees[name], tree_out, ignore=_ignore_content)

    # 5. Lightweight /prueba/ -> ../app/ redirect only (no stale prueba binaries)
    if prueba_index.is_file():
        prueba_out = out_dir / "prueba"
        prueba_out.mkdir(parents=True, exist_ok=True)
        shutil.copy2(prueba_index, prueba_out / "index.html")

    # 6. Verify required runtime files are present in staged output
    if app_kind == "vite":
        entry_file = _safe_relative(
            _load_vite_manifest(app_dir)["index.html"].get("file"), "manifest[index.html].file"
        )
        required_files = list(REQUIRED_STAGED_FILES_VITE) + [f"app/{entry_file}"]
    else:
        required_files = list(REQUIRED_STAGED_FILES)
    if "town" in present_trees:
        required_files.append("content/town/es/manifest.json")
    missing = [
        rel for rel in required_files if not (out_dir / rel).is_file()
    ]
    if missing:
        raise ValueError(
            "staged Pages site is missing required runtime files: "
            + ", ".join(missing)
        )
    for name in present_trees:
        if not any((out_dir / "content" / name).rglob("*.json")):
            raise ValueError(
                f"staged Pages site has no .json file under content/{name}"
            )

    return compute_site_digest(out_dir)


def write_github_output(output_path: str, site_sha256: str, file_count: int) -> None:
    if not output_path:
        return
    with open(output_path, "a", encoding="utf-8") as fh:
        fh.write(f"site_sha256={site_sha256}\n")
        fh.write(f"file_count={file_count}\n")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(
        description="Stage the Coquí static site directory for GitHub Pages."
    )
    parser.add_argument("--repo-root", type=Path, default=default_root)
    parser.add_argument("--app-dir", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument(
        "--app-kind",
        choices=APP_KINDS,
        default="flutter",
        help="flutter (default, the live site) or vite (the @coqui/app hashed-manifest build).",
    )
    parser.add_argument(
        "--clean",
        action="store_true",
        default=False,
        help="Remove existing --out directory before staging.",
    )
    parser.add_argument(
        "--github-output", default=os.environ.get("GITHUB_OUTPUT", "")
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        site_sha256, file_count = stage_site(
            repo_root=args.repo_root,
            app_dir=args.app_dir,
            out_dir=args.out,
            clean=args.clean,
            app_kind=args.app_kind,
        )
    except (ValueError, OSError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    write_github_output(args.github_output, site_sha256, file_count)
    print(
        f"stage_pages_site: staged {file_count} files in {args.out} "
        f"(sha256={site_sha256})"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
