#!/usr/bin/env python3
"""Keep recorded Town audio between throwaway Actions runs, and open its PR.

Stdlib-only Python 3.12 script invoked by `.github/workflows/town-audio.yml`.

Recording costs real money (hard $0.29 cap, counted in the manifest and in the
recorder's journal). Actions runners are thrown away, so two things must survive:

- the clips and manifest: they live on the audio PR branch until it merges;
- the journal (`content/town/.town-audio/`: unfinished batches, held budget):
  it lives on its own git ref, never in the audio branch.

`prepare` restores both before the recorder runs (read-only towards origin).
`publish` pushes whatever is new, both refs in ONE atomic push, then opens the PR.
It never commits or pushes to main.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from voz_publish_pr import (  # noqa: E402
    ACTIONS_PR_FORBIDDEN_MSG,
    _append_step_summary,
    _compare_url,
    _run,
    _run_git,
)

BRANCH = "lane/content/town-audio-wave1-a1"
JOURNAL_REF = "refs/coqui/town-audio-journal"
BASE = "main"
JOURNAL_DIR = "content/town/.town-audio"
MANIFEST = "content/town/es/audio_manifest.json"
AUDIO_DIR = "content/town/es/audio/es-PR"
AUDIO_RE = re.compile(r"content/town/es/audio/es-PR/[A-Za-z0-9_-]+\.mp3")
CAP_USD = 0.29
TITLE = "Audio: Town Wave 1 A1"
PR_TITLE = "Audio: Town Wave 1 A1 (es-PR)"
LOCAL_BRANCH_REF = "refs/town-audio/branch"
LOCAL_JOURNAL_REF = "refs/town-audio/journal"
STATE_FILE = "town-audio-remote.json"  # inside .git, never in the worktree
EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"


class Fail(Exception):
    pass


def is_allowed_path(path: str) -> bool:
    return path == MANIFEST or AUDIO_RE.fullmatch(path) is not None


def _git(repo: Path, *args: str, env: dict[str, str] | None = None) -> str:
    if env is None:
        res = _run_git(repo, *args)
    else:
        res = subprocess.run(
            ["git", "-C", str(repo), *args],
            capture_output=True,
            text=True,
            check=False,
            env={**os.environ, **env},
        )
    if res.returncode != 0:
        raise Fail(f"git {' '.join(args)} failed: {res.stderr.strip() or res.stdout.strip()}")
    return res.stdout.strip()


def _names(repo: Path, *args: str) -> list[str]:
    out = _git(repo, "diff", "--name-only", "--no-renames", "-z", *args)
    return [p for p in out.split("\0") if p]


def _set_identity(repo: Path) -> None:
    _git(repo, "config", "user.name", "coqui-voz")
    _git(repo, "config", "user.email", "coqui-voz@users.noreply.github.com")


def _state_path(repo: Path) -> Path:
    return Path(_git(repo, "rev-parse", "--absolute-git-dir")) / STATE_FILE


def _remote_refs(repo: Path) -> dict[str, str]:
    """Return {ref: sha} for the two refs. A missing ref is absent; a failure raises."""
    res = _run_git(repo, "ls-remote", "origin", f"refs/heads/{BRANCH}", JOURNAL_REF)
    if res.returncode != 0:
        raise Fail(
            "could not list origin refs, so the saved audio state is unknown "
            f"and nothing may be recorded: {res.stderr.strip()}"
        )
    found: dict[str, str] = {}
    for line in res.stdout.splitlines():
        sha, _, ref = line.partition("\t")
        found[ref.strip()] = sha.strip()
    return found


def prepare(repo: Path) -> int:
    _set_identity(repo)
    remote = _remote_refs(repo)
    seen = {"branch": "", "journal": ""}

    if f"refs/heads/{BRANCH}" in remote:
        _git(repo, "fetch", "-q", "origin", f"+refs/heads/{BRANCH}:{LOCAL_BRANCH_REF}")
        sha = _git(repo, "rev-parse", LOCAL_BRANCH_REF)
        seen["branch"] = sha
        bad = [p for p in _names(repo, f"HEAD...{sha}") if not is_allowed_path(p)]
        if bad:
            raise Fail(f"{BRANCH} changes paths outside the audio files: {', '.join(bad)}")
        # Squash onto the checked-out main: the PR stays one clean commit on newest main.
        res = _run_git(repo, "merge", "--squash", sha)
        if res.returncode != 0:
            raise Fail(
                f"main changed the same manifest lines as the open audio branch {BRANCH}. "
                "Merge or fix the open audio PR first, then run again. "
                f"({res.stdout.strip()} {res.stderr.strip()})"
            )
        print(f"restored clips and manifest from {BRANCH} ({sha[:10]})")

    if JOURNAL_REF in remote:
        _git(repo, "fetch", "-q", "origin", f"+{JOURNAL_REF}:{LOCAL_JOURNAL_REF}")
        sha = _git(repo, "rev-parse", LOCAL_JOURNAL_REF)
        seen["journal"] = sha
        _git(repo, "restore", f"--source={sha}", "--worktree", "--", JOURNAL_DIR)
        print(f"restored the recorder journal from {JOURNAL_REF} ({sha[:10]})")

    _state_path(repo).write_text(json.dumps(seen), encoding="utf-8")
    if not any(seen.values()):
        print("no saved audio state on origin: first run")
    return 0


def _journal_commit(repo: Path, seen_journal: str) -> str:
    """A parentless commit holding only the journal dir, or '' if there is nothing new."""
    if not (repo / JOURNAL_DIR).is_dir():
        return ""
    with tempfile.TemporaryDirectory() as tmp:
        env = {"GIT_INDEX_FILE": str(Path(tmp) / "index")}
        _git(repo, "add", "-f", "--", JOURNAL_DIR, env=env)
        tree = _git(repo, "write-tree", env=env)
    if tree == EMPTY_TREE:
        return ""
    if seen_journal and tree == _git(repo, "rev-parse", f"{seen_journal}^{{tree}}"):
        return ""
    return _git(repo, "commit-tree", tree, "-m", "Town audio journal")


def _stage_audio(repo: Path) -> None:
    specs = [MANIFEST] if (repo / MANIFEST).exists() else []
    if any((repo / AUDIO_DIR).glob("*.mp3")):
        specs.append(f":(glob){AUDIO_DIR}/*.mp3")
    if specs:
        _git(repo, "add", "-A", "--", *specs)


def _audio_unchanged_from_tip(repo: Path, tip: str) -> bool:
    if not tip:
        return False
    tree = _git(repo, "write-tree")
    res = _run_git(
        repo, "diff", "--quiet", tip, tree, "--", MANIFEST, f":(glob){AUDIO_DIR}/*.mp3"
    )
    return res.returncode == 0


def _spent(repo: Path) -> float:
    try:
        data = json.loads((repo / MANIFEST).read_text(encoding="utf-8"))
        return float(data["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"])
    except (OSError, KeyError, ValueError, TypeError):
        return 0.0


def _open_pr(repo: Path, base_sha: str, repository: str, summary: str) -> int:
    count = len([p for p in _names(repo, base_sha, BRANCH) if p.endswith(".mp3")])
    spent = _spent(repo)
    listing = _run(
        ["gh", "pr", "list", "--head", BRANCH, "--base", BASE, "--state", "open",
         "--json", "url"],
        cwd=repo,
    )
    if listing.returncode != 0:
        print(f"ERROR: gh pr list failed: {listing.stderr.strip()}", file=sys.stderr)
        return listing.returncode or 1
    try:
        open_prs = json.loads(listing.stdout or "[]")
    except ValueError:
        print(f"ERROR: gh pr list gave unreadable output: {listing.stdout!r}", file=sys.stderr)
        return 1
    if open_prs:
        url = open_prs[0]["url"]
        print(f"audio branch updated; PR already open: {url}")
        _append_step_summary(
            summary,
            f"### Town audio branch updated\n\n- **PR:** {url}\n\n"
            "Pushes made with the Actions token do not start checks. "
            "Close and reopen the PR to run them.\n",
        )
        return 0

    body = (
        "Recorded Town audio, Wave 1 A1 (es-PR).\n\n"
        f"- **mp3 files in this PR:** {count}\n"
        f"- **Spent so far:** ${spent:.4f} of the ${CAP_USD:.2f} cap\n"
        "- Only `content/town/es/` audio changes: the manifest and `audio/es-PR/*.mp3`.\n\n"
        "Part of #785\n"
    )
    res = _run(
        ["gh", "pr", "create", "--base", BASE, "--head", BRANCH, "--title", PR_TITLE,
         "--body", body],
        cwd=repo,
    )
    if res.returncode == 0:
        url = res.stdout.strip().splitlines()[-1].strip() if res.stdout.strip() else ""
        print(url or f"PR created for {BRANCH}")
        _append_step_summary(
            summary,
            f"### Town audio PR created\n\n- **PR:** {url or '(created)'}\n"
            f"- **mp3 files:** {count}\n- **Spent:** ${spent:.4f} of ${CAP_USD:.2f}\n",
        )
        return 0
    out = "\n".join(p for p in (res.stderr.strip(), res.stdout.strip()) if p)
    if ACTIONS_PR_FORBIDDEN_MSG in out:
        url = _compare_url(repository, BASE, BRANCH)
        print(
            f"::notice::Audio safely pushed to branch '{BRANCH}' ({count} mp3), but GitHub "
            f"Actions is not permitted to create pull requests. Open PR here: {url}"
        )
        _append_step_summary(
            summary,
            "### Town audio pushed to branch (manual PR step)\n\n"
            f"{count} mp3 file(s) are safe on **`{BRANCH}`**. Open the PR in one click:\n\n"
            f"- **Open PR:** {url}\n",
        )
        return 0
    print(f"ERROR: gh pr create failed (exit {res.returncode}): {out}", file=sys.stderr)
    return res.returncode or 1


def publish(repo: Path, repository: str, summary: str) -> int:
    state_file = _state_path(repo)
    if not state_file.exists():
        raise Fail("no prepare state found; run `prepare` first")
    seen = json.loads(state_file.read_text(encoding="utf-8"))
    _set_identity(repo)

    _stage_audio(repo)
    bad = [p for p in _names(repo, "--cached", "HEAD") if not is_allowed_path(p)]
    if bad:
        raise Fail(f"refusing to commit disallowed staged paths: {', '.join(bad)}")

    journal_sha = _journal_commit(repo, seen["journal"])
    base_sha = _git(repo, "rev-parse", "HEAD")
    staged = bool(_names(repo, "--cached", "HEAD"))
    audio_new = staged and not _audio_unchanged_from_tip(repo, seen["branch"])
    if audio_new:
        _git(repo, "checkout", "-q", "-B", BRANCH)
        _git(repo, "commit", "-q", "-m", TITLE)

    refspecs: list[str] = []
    leases: list[str] = []
    if audio_new:
        refspecs.append(f"refs/heads/{BRANCH}:refs/heads/{BRANCH}")
        leases.append(f"--force-with-lease=refs/heads/{BRANCH}:{seen['branch']}")
    if journal_sha:
        refspecs.append(f"{journal_sha}:{JOURNAL_REF}")
        leases.append(f"--force-with-lease={JOURNAL_REF}:{seen['journal']}")
    if not refspecs:
        print("nothing new")
        return 0

    # One atomic push: the audio branch and the journal can never disagree.
    _git(repo, "push", "--atomic", *leases, "origin", *refspecs)
    print(f"pushed: {', '.join(refspecs)}")
    if not audio_new:
        return 0
    return _open_pr(repo, base_sha, repository, summary)


def main(argv: list[str] | None = None) -> int:
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("prepare", "publish"))
    parser.add_argument("--repo-root", type=Path, default=root)
    parser.add_argument("--repository", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--step-summary", default=os.environ.get("GITHUB_STEP_SUMMARY", ""))
    args = parser.parse_args(argv)
    repo = args.repo_root.resolve()
    try:
        if args.command == "prepare":
            return prepare(repo)
        return publish(repo, args.repository, args.step_summary)
    except Fail as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
