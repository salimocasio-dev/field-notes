#!/usr/bin/env python3
"""CI guardrail enforcing Noche color, font family, and font size token rules.

Enforces two rules on Dart code outside `coqui/packages/core/coqui_ui/`:
  1. Whole-file check on `coqui/packages/features/*/lib/*.dart` (recursively)
     and `coqui/app/lib/*.dart` (recursively) at HEAD:
     - Fails on any raw `Color(0x...)` (`raw-color`) or `fontFamily:`
       (`raw-font-family`).
  2. Added-lines check against `<base>...HEAD` across all non-`coqui_ui` Dart
     files under `coqui/packages/` and `coqui/app/`:
     - Fails on any added `Color(0x...)` (`raw-color`), `fontFamily:`
       (`raw-font-family`), or `fontSize:` (`raw-font-size`).
     - If a file is renamed/copied from an exempt path into checked scope,
       all lines are checked.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import sys

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from check_noche_motion import (  # noqa: E402
    Violation,
    _git,
    mask_dart_source,
    parse_diff_entries,
    resolve_diff_base,
)

COQUI_UI_PREFIX = "coqui/packages/core/coqui_ui/"

WHOLE_FILE_COLOR_FONT_RE = re.compile(
    r"^coqui/(?:packages/features/[^/]+|app)/lib/.+\.dart$"
)

RAW_COLOR_RE = re.compile(r"\bColor\s*\(\s*0x", re.IGNORECASE)
RAW_FONT_FAMILY_RE = re.compile(r"\bfontFamily\s*:")
RAW_FONT_SIZE_RE = re.compile(r"\bfontSize\s*:")


def is_coqui_ui_path(rel_path: str) -> bool:
    return rel_path.startswith(COQUI_UI_PREFIX)


def is_token_checked_path(rel_path: str) -> bool:
    if not rel_path.endswith(".dart"):
        return False
    if is_coqui_ui_path(rel_path):
        return False
    return rel_path.startswith("coqui/packages/") or rel_path.startswith(
        "coqui/app/"
    )


def is_whole_file_color_font_path(rel_path: str) -> bool:
    return bool(WHOLE_FILE_COLOR_FONT_RE.match(rel_path))


def scan_dart_source(
    rel_path: str,
    source: str,
    target_lines: set[int] | None,
    *,
    check_font_size: bool = True,
) -> list[Violation]:
    """Scan lines of a single Dart file for Noche token violations.

    When `target_lines` is None, scans every line in the file.
    """
    if not is_token_checked_path(rel_path):
        return []

    raw_lines = source.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    code_lines, _ = mask_dart_source(source)

    lines_to_scan = (
        range(1, len(code_lines) + 1)
        if target_lines is None
        else sorted(target_lines)
    )

    violations: list[Violation] = []
    for line_no in lines_to_scan:
        if line_no < 1 or line_no > len(code_lines):
            continue
        code = code_lines[line_no - 1]
        raw = raw_lines[line_no - 1]

        if RAW_COLOR_RE.search(code):
            violations.append(
                Violation(
                    path=rel_path,
                    line=line_no,
                    rule="raw-color",
                    token="Color(0x",
                    message=(
                        f"Noche token guard: forbidden raw `Color(0x...)` in "
                        f"{rel_path}:{line_no}. Use NocheColors from coqui_ui."
                    ),
                    source_line=raw,
                )
            )
        if RAW_FONT_FAMILY_RE.search(code):
            violations.append(
                Violation(
                    path=rel_path,
                    line=line_no,
                    rule="raw-font-family",
                    token="fontFamily:",
                    message=(
                        f"Noche token guard: forbidden raw `fontFamily:` in "
                        f"{rel_path}:{line_no}. Use NocheType from coqui_ui."
                    ),
                    source_line=raw,
                )
            )
        if check_font_size and RAW_FONT_SIZE_RE.search(code):
            violations.append(
                Violation(
                    path=rel_path,
                    line=line_no,
                    rule="raw-font-size",
                    token="fontSize:",
                    message=(
                        f"Noche token guard: forbidden raw `fontSize:` in "
                        f"{rel_path}:{line_no}. Use NocheType from coqui_ui."
                    ),
                    source_line=raw,
                )
            )

    return violations


def _list_whole_file_paths(repo_root: Path) -> list[str]:
    ls = _git(repo_root, ["ls-tree", "-r", "-z", "--name-only", "HEAD"])
    if ls.returncode != 0:
        raise RuntimeError(
            f"git ls-tree HEAD failed: {ls.stderr.strip()}"
        )
    paths = [
        p
        for p in ls.stdout.split("\0")
        if p and is_whole_file_color_font_path(p)
    ]
    return sorted(paths)


def check_repo(
    repo: Path, base_arg: str | None = None
) -> tuple[list[Violation], int, int]:
    """Run the Noche token guard against HEAD and `<base>...HEAD` in `repo`.

    Returns `(violations, checked_files, checked_added_lines)`.
    """
    top = _git(repo, ["rev-parse", "--show-toplevel"])
    if top.returncode != 0:
        raise RuntimeError(
            f"not a git repository ({repo}): {top.stderr.strip()}"
        )
    repo_root = Path(top.stdout.strip())
    diff_base = resolve_diff_base(repo_root, base_arg)

    source_cache: dict[str, str] = {}

    def read_head_file(rel_path: str) -> str:
        cached = source_cache.get(rel_path)
        if cached is not None:
            return cached
        show = _git(repo_root, ["show", f"HEAD:{rel_path}"])
        if show.returncode != 0:
            raise RuntimeError(
                f"git show HEAD:{rel_path} failed: {show.stderr.strip()}"
            )
        source_cache[rel_path] = show.stdout
        return show.stdout

    violations_by_key: dict[tuple[str, int, str], Violation] = {}
    checked_file_set: set[str] = set()
    checked_added_lines = 0

    def record(found: list[Violation]) -> None:
        for v in found:
            violations_by_key.setdefault((v.path, v.line, v.rule), v)

    # Rule 1: whole-file check for raw Color(0x...) and fontFamily: on features/*/lib/ and app/lib/.
    for rel_path in _list_whole_file_paths(repo_root):
        checked_file_set.add(rel_path)
        src = read_head_file(rel_path)
        record(
            scan_dart_source(
                rel_path,
                src,
                None,
                check_font_size=False,
            )
        )

    # Rule 2: added-lines check on all non-coqui_ui Dart files under coqui/packages/ and coqui/app/.
    diff = _git(
        repo_root,
        [
            "-c",
            "core.quotepath=false",
            "diff",
            "--no-ext-diff",
            "-M",
            "-U0",
            "--diff-filter=AMCR",
            f"{diff_base}...HEAD",
            "--",
            "*.dart",
        ],
    )
    if diff.returncode != 0:
        raise RuntimeError(
            f"git diff {diff_base}...HEAD failed: {diff.stderr.strip()}"
        )

    entries = parse_diff_entries(diff.stdout)
    for entry in sorted(entries, key=lambda e: e.new_path):
        rel_path = entry.new_path
        if not is_token_checked_path(rel_path):
            continue

        moved_into_scope = (
            entry.old_path is not None
            and entry.old_path != rel_path
            and not is_token_checked_path(entry.old_path)
        )
        if not entry.added_lines and not moved_into_scope:
            continue

        src = read_head_file(rel_path)
        if moved_into_scope:
            line_count = len(
                src.replace("\r\n", "\n").replace("\r", "\n").split("\n")
            )
            target_lines = set(range(1, line_count + 1))
        else:
            target_lines = set(entry.added_lines)

        checked_file_set.add(rel_path)
        checked_added_lines += len(target_lines)
        record(
            scan_dart_source(
                rel_path,
                src,
                target_lines,
                check_font_size=True,
            )
        )

    violations = sorted(
        violations_by_key.values(),
        key=lambda v: (v.path, v.line, v.rule),
    )
    return violations, len(checked_file_set), checked_added_lines


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Check Noche color, fontFamily, and fontSize token rules."
    )
    parser.add_argument(
        "--base",
        default=None,
        help="Git base ref to diff against (default: BASE_REF, origin/main, or main).",
    )
    parser.add_argument(
        "--repo",
        default=".",
        help="Path inside the git repository to check (default: current directory).",
    )
    args = parser.parse_args(argv)

    try:
        violations, checked_files, checked_added_lines = check_repo(
            Path(args.repo), base_arg=args.base
        )
    except RuntimeError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 2

    if violations:
        for v in violations:
            print(f"::error file={v.path},line={v.line}::{v.message}")
            print(f"  {v.path}:{v.line}: {v.source_line.strip()}")
        print(
            f"Noche token guard failed: {len(violations)} violation(s) "
            f"across {checked_files} checked Dart file(s).",
            file=sys.stderr,
        )
        return 1

    print(
        f"Noche token guard passed ({checked_added_lines} added line(s) checked "
        f"across {checked_files} Dart file(s))."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
