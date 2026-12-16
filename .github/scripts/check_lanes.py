#!/usr/bin/env python3
"""Validate tools/lanes.json and enforce branch-to-lane path boundaries for PR guardrails.

Usage:
  python3 .github/scripts/check_lanes.py [--base <ref>] [--head-ref <branch>] [--lane-map <path>]
                                         [--event-path <file>] [--event-name <name>]

PR labels (e.g. `multi-package-ok`) are read ONLY from the trusted GitHub event payload
(`GITHUB_EVENT_PATH`, when `GITHUB_EVENT_NAME` is `pull_request` or `pull_request_target`).
There is no `--label` flag and labels are never taken from branch names or PR text. Any other
event gives no labels; a malformed payload fails closed.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

_SCRIPT_REPO_ROOT = Path(__file__).resolve().parents[2]
_TOOLS_DIR = str(_SCRIPT_REPO_ROOT / "tools")
if _TOOLS_DIR not in sys.path:
    sys.path.insert(0, _TOOLS_DIR)

import lanes as lane_lib  # noqa: E402


def _git(args: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=str(cwd) if cwd is not None else None,
        capture_output=True,
        text=True,
        check=False,
    )


def _resolve_repo_root() -> Path:
    res = _git(["rev-parse", "--show-toplevel"])
    if res.returncode == 0 and res.stdout.strip():
        return Path(res.stdout.strip())
    return Path.cwd()


def _resolve_base(base_arg: str | None, repo_root: Path) -> str:
    if base_arg:
        if _git(["rev-parse", "--verify", "--quiet", f"{base_arg}^{{commit}}"], cwd=repo_root).returncode == 0:
            return base_arg
        raise RuntimeError(f"--base ref '{base_arg}' does not resolve to a commit.")

    env_base = os.environ.get("BASE_REF", "").strip()
    if env_base:
        for candidate in (f"origin/{env_base}", env_base):
            if _git(["rev-parse", "--verify", "--quiet", f"{candidate}^{{commit}}"], cwd=repo_root).returncode == 0:
                return candidate
        raise RuntimeError(f"BASE_REF '{env_base}' does not resolve to origin/{env_base} or {env_base}.")

    for candidate in ("origin/main", "main"):
        if _git(["rev-parse", "--verify", "--quiet", f"{candidate}^{{commit}}"], cwd=repo_root).returncode == 0:
            return candidate
    raise RuntimeError("neither origin/main nor main resolves to a commit.")


def _resolve_head_ref(head_ref_arg: str | None, repo_root: Path) -> str:
    if head_ref_arg:
        return head_ref_arg
    env_head = os.environ.get("HEAD_REF", "").strip()
    if env_head:
        return env_head
    res = _git(["rev-parse", "--abbrev-ref", "HEAD"], cwd=repo_root)
    if res.returncode != 0:
        raise RuntimeError(f"git rev-parse --abbrev-ref HEAD failed: {res.stderr.strip()}")
    return res.stdout.strip()


def _changed_file_stats(base_ref: str, repo_root: Path) -> tuple[list[str], dict[str, lane_lib.ChangedFileStat]]:
    mb = _git(["merge-base", "HEAD", base_ref], cwd=repo_root)
    if mb.returncode != 0 or not mb.stdout.strip():
        raise RuntimeError(f"git merge-base HEAD {base_ref} failed: {mb.stderr.strip()}")
    merge_base = mb.stdout.strip()
    status_diff = _git(
        [
            "-c",
            "core.quotepath=false",
            "diff",
            "--name-status",
            "--no-renames",
            "-z",
            f"{merge_base}..HEAD",
        ],
        cwd=repo_root,
    )
    if status_diff.returncode != 0:
        raise RuntimeError(f"git diff --name-status failed: {status_diff.stderr.strip()}")

    numstat_diff = _git(
        [
            "-c",
            "core.quotepath=false",
            "diff",
            "--numstat",
            "--no-renames",
            "-z",
            f"{merge_base}..HEAD",
        ],
        cwd=repo_root,
    )
    if numstat_diff.returncode != 0:
        raise RuntimeError(f"git diff --numstat failed: {numstat_diff.stderr.strip()}")

    numstats: dict[str, tuple[int | None, int | None, bool]] = {}
    for entry in numstat_diff.stdout.split("\x00"):
        if not entry:
            continue
        parts = entry.split("\t", 2)
        if len(parts) != 3:
            continue
        added_raw, deleted_raw, path = parts
        if added_raw == "-" or deleted_raw == "-":
            numstats[path] = (None, None, True)
        else:
            numstats[path] = (int(added_raw), int(deleted_raw), False)

    files: list[str] = []
    stats: dict[str, lane_lib.ChangedFileStat] = {}
    tokens = status_diff.stdout.split("\x00")
    i = 0
    while i + 1 < len(tokens):
        status = tokens[i]
        path = tokens[i + 1]
        i += 2
        if not status or not path:
            continue
        files.append(path)
        added, deleted, is_binary = numstats.get(path, (None, None, False))
        stats[path] = lane_lib.ChangedFileStat(
            path=path,
            status=status,
            added_lines=added,
            deleted_lines=deleted,
            is_binary=is_binary,
        )
    return files, stats


def _pr_labels_from_event(event_path: str | None, event_name: str | None) -> tuple[str, ...]:
    """Return PR label names from the trusted event payload (fail closed on bad payloads)."""
    if event_name not in ("pull_request", "pull_request_target"):
        return ()
    if not event_path:
        return ()
    path = Path(event_path)
    if not path.is_file():
        return ()
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise RuntimeError(f"event payload '{event_path}' is not readable JSON: {exc}") from exc
    pr = payload.get("pull_request") if isinstance(payload, dict) else None
    raw = pr.get("labels") if isinstance(pr, dict) else None
    if not isinstance(raw, list):
        raise RuntimeError(f"event payload '{event_path}' has no pull_request.labels list.")
    names: list[str] = []
    for item in raw:
        if not isinstance(item, dict):
            raise RuntimeError(f"event payload '{event_path}' has a malformed label entry.")
        name = item.get("name")
        if isinstance(name, str) and name not in names:
            names.append(name)
    return tuple(names)


def _next_branch_violations(
    lane_map: lane_lib.LaneMap, resolution: lane_lib.BranchResolution
) -> list[tuple[str | None, str]]:
    """coqui-next lanes require exactly lane/<spec>/<story number>."""
    if not resolution.restricted or resolution.error is not None:
        return []
    if not any(lane_lib.lane_workspaces(lane_map, lid) == {"next"} for lid in resolution.lane_ids):
        return []
    prefix = lane_map.branch_rules.lane_prefix
    if len(resolution.lane_ids) > 1 and resolution.required_label is None:
        return [
            (
                None,
                f"branch '{resolution.branch}' combines coqui-next lane(s) with other lanes; "
                f"use one {prefix}<next-lane>/<n>, or the atomic dependency pair "
                f"{prefix}<next-pkg>+next-workspace/<n>",
            )
        ]
    rest = resolution.branch[len(prefix) :].split("/", 1)[-1] if resolution.branch.startswith(prefix) else ""
    if re.fullmatch(r"[0-9]+", rest):
        return []
    return [
        (
            None,
            f"branch '{resolution.branch}' for coqui-next lane(s) must match "
            f"'{prefix}<lane>/<story number>'",
        )
    ]


def _unrestricted_next_violations(
    lane_map: lane_lib.LaneMap,
    resolution: lane_lib.BranchResolution,
    changed: list[str],
    already: set[str],
) -> list[tuple[str | None, str]]:
    """Unrestricted branches may not touch any non-Flutter workspace (coqui-next/)."""
    if resolution.restricted:
        return []
    out: list[tuple[str | None, str]] = []
    for ws in lane_map.workspaces.values():
        if ws.name == "flutter":
            continue
        for path in changed:
            if (path.startswith(ws.root) or path == ws.root.rstrip("/")) and path not in already:
                out.append(
                    (
                        path,
                        f"branch '{resolution.branch}' modifies '{path}' under {ws.root}; "
                        f"use {lane_map.branch_rules.lane_prefix}<next-lane>/<n>.",
                    )
                )
    return out


def _emit_error(file_path: str | None, message: str) -> None:
    single_line = " | ".join(line.strip() for line in message.splitlines() if line.strip())
    if file_path:
        print(f"::error file={file_path}::{single_line}")
    else:
        print(f"::error::{single_line}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Validate tools/lanes.json and check branch lane boundaries.")
    parser.add_argument("--base", default=None, help="Git base ref (default: BASE_REF, origin/main, or main)")
    parser.add_argument("--head-ref", default=None, help="Head branch name (default: HEAD_REF or current branch)")
    parser.add_argument("--lane-map", default=None, help="Path to lanes.json (default: <repo>/tools/lanes.json)")
    parser.add_argument("--event-path", default=None, help="GitHub event payload (default: GITHUB_EVENT_PATH)")
    parser.add_argument("--event-name", default=None, help="GitHub event name (default: GITHUB_EVENT_NAME)")
    args = parser.parse_args(argv)

    repo_root = _resolve_repo_root()
    lane_map_path = Path(args.lane_map) if args.lane_map else repo_root / "tools" / "lanes.json"

    try:
        lane_map = lane_lib.load_lane_map(lane_map_path, validate=True)
    except lane_lib.LaneMapError as exc:
        _emit_error("tools/lanes.json", str(exc))
        return 1

    try:
        base_ref = _resolve_base(args.base, repo_root)
        head_ref = _resolve_head_ref(args.head_ref, repo_root)
        changed, file_stats = _changed_file_stats(base_ref, repo_root)
        labels = _pr_labels_from_event(
            args.event_path if args.event_path is not None else os.environ.get("GITHUB_EVENT_PATH"),
            args.event_name if args.event_name is not None else os.environ.get("GITHUB_EVENT_NAME"),
        )
    except RuntimeError as exc:
        _emit_error(None, str(exc))
        return 1

    resolution = lane_lib.resolve_branch(lane_map, head_ref)
    violations = lane_lib.check_changed_files(
        lane_map,
        resolution,
        changed,
        block_packages_on_unrestricted=True,
        file_stats=file_stats,
        labels=labels,
    )
    violations.extend(_next_branch_violations(lane_map, resolution))
    reported = {fp for fp, _ in violations if fp}
    violations.extend(_unrestricted_next_violations(lane_map, resolution, changed, reported))

    if violations:
        for file_path, message in violations:
            _emit_error(file_path, message)
        return 1

    print(
        f"Lane check passed: {head_ref} "
        f"({len(lane_map.lanes)} lanes validated, {len(changed)} changed files)."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
