#!/usr/bin/env python3
"""Launch a wave: every ready story that can run at the same time, one T3 thread each.

  python3 tools/launch.py                  show the wave (nothing changes)
  python3 tools/launch.py --prompts        also print each story's prompt (to paste by hand)
  python3 tools/launch.py --go             claim each story and start its T3 thread

Options:
  --agent claude|gemini    who works the wave. claude (default): Opus high plans and decides,
                           a Sonnet executor does the work. gemini: Neon high plans and decides,
                           a Hydrogen high executor does the work.
  --max N                  start at most N stories
  --only 355,366           only these stories (still one per lane)
  --skip 371,373           leave these out

The wave is built with board.py's own lane rules: the oldest ready story in each free
lane, never two stories whose lanes conflict, never a lane another story holds.
With --go, each story is claimed first (so no two threads fight over a lane), then a
planner thread starts in T3. The planner hands the work to its executor, which works
in its own git worktree on the story's branch, from the newest origin/main. The
thread's link is posted on the issue. If a thread fails to start, the claim is released.

The prompts live in tools/prompts/ticket-<agent>.txt. Edit them there.
Needs the T3 Code app running. Set T3_BIN to use another t3 command.
"""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

import board  # noqa: E402

PROMPTS_DIR = _TOOLS_DIR / "prompts"

# Which T3 provider and model runs each agent's planner thread.
RUNNERS = {
    "claude": {"provider": "claudeAgent", "model": "claude-opus-5-5", "options": ["effort=high"]},
    "gemini": {"provider": "antigravity", "model": "gemini-4-neon", "options": ["thought_level=high"]},
}

# Stories in these lanes never auto-merge (AGENTS.md): the wave still runs them, but says so.
NO_AUTO_MERGE_LANES = {"coqui_contracts", "github"}


def pick_wave(lane_map, agent, ready, held, limit=None, only=None, skip=()):
    """Return (wave, left_out).

    wave: [(issue, branch)] that can all be claimed together, oldest first.
    left_out: [(issue, reason)] ready stories that wait for a later wave.
    """
    held = list(held)
    wave, left_out = [], []
    for issue in sorted(ready, key=lambda i: i["number"]):
        n = issue["number"]
        if only and n not in only:
            continue
        if n in skip:
            continue
        if limit is not None and len(wave) >= limit:
            left_out.append((issue, f"over --max {limit}"))
            continue
        branch, err = board.evaluate_claim(lane_map, issue, agent, held)
        if err is not None:
            left_out.append((issue, err))
            continue
        wave.append((issue, branch))
        held.append(issue)  # its lanes are taken for the rest of this wave
    return wave, left_out


def render_prompt(agent, issue, branch):
    text = (PROMPTS_DIR / f"ticket-{agent}.txt").read_text()
    values = {
        "n": str(issue["number"]),
        "title": issue["title"],
        "branch": branch,
        "lanes": ", ".join(f"`{l}`" for l in board.lanes_of(issue)) or "`(none)`",
    }
    for key, value in values.items():
        text = text.replace("{" + key + "}", value)
    return text


def t3_bin():
    found = os.environ.get("T3_BIN") or shutil.which("t3")
    if found:
        return found
    fallback = Path.home() / ".local/bin/t3"
    return str(fallback) if fallback.exists() else "t3"


def project_dir():
    """The main checkout: the T3 project, even when this runs from a worktree."""
    out = subprocess.run(
        ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
        capture_output=True, text=True, cwd=_TOOLS_DIR,
    )
    if out.returncode != 0:
        sys.exit("Run this inside the field-notes git checkout.")
    return str(Path(out.stdout.strip()).parent)


def t3_start_command(agent, issue, branch, project):
    runner = RUNNERS[agent]
    cmd = [
        t3_bin(), "thread", "start", project, "-",
        "--title", f"#{issue['number']} {issue['title']}",
        "--provider", runner["provider"],
        "--model", runner["model"],
        "--json",
    ]
    for opt in runner["options"]:
        cmd += ["--option", opt]
    return cmd


def start_thread(agent, issue, branch, project):
    """Start the T3 thread. Returns (link_or_id, None) or (None, error)."""
    cmd = t3_start_command(agent, issue, branch, project)
    prompt = render_prompt(agent, issue, branch)
    try:
        out = subprocess.run(cmd, input=prompt, capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return None, str(exc)
    if out.returncode != 0:
        return None, (out.stderr.strip() or out.stdout.strip() or f"exit {out.returncode}")[-600:]
    try:
        data = json.loads(out.stdout)
        if isinstance(data, list):
            data = data[0]
        return data.get("link") or data.get("threadId") or out.stdout.strip(), None
    except (ValueError, AttributeError, IndexError):
        return out.stdout.strip() or "(started)", None


def merge_note(issue):
    if set(board.lane_ids_of(issue)) & NO_AUTO_MERGE_LANES:
        return "  (no auto-merge: waits for your OK)"
    return ""


def parse_numbers(text):
    return {int(x) for x in text.replace(" ", "").split(",") if x}


def parse_args(argv):
    args = {"agent": "claude", "go": False, "prompts": False, "max": None, "only": None, "skip": set()}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help", "help"):
            print(__doc__)
            sys.exit(0)
        elif a == "--go":
            args["go"] = True
        elif a == "--prompts":
            args["prompts"] = True
        elif a in ("--agent", "--max", "--only", "--skip") and i + 1 < len(argv):
            value = argv[i + 1]
            i += 1
            if a == "--agent":
                if value not in RUNNERS:
                    sys.exit(f"--agent must be one of {', '.join(RUNNERS)}")
                args["agent"] = value
            elif a == "--max":
                args["max"] = int(value)
            elif a == "--only":
                args["only"] = parse_numbers(value)
            else:
                args["skip"] = parse_numbers(value)
        else:
            sys.exit(f"unknown argument {a}\n{__doc__}")
        i += 1
    return args


def main(argv):
    args = parse_args(argv)
    agent = args["agent"]
    lane_map = board.load_lanes()
    held = board.held_issues_from_github()
    ready = board.open_issues("type:story,status:ready")
    wave, left_out = pick_wave(lane_map, agent, ready, held, args["max"], args["only"], args["skip"])

    print(f"WAVE for {agent}: {len(wave)} stories can run at the same time")
    for issue, branch in wave:
        print(f"  #{issue['number']:<4} {'+'.join(board.lanes_of(issue)):<26} {issue['title']}{merge_note(issue)}")
    if left_out:
        print(f"\nNEXT WAVE ({len(left_out)} waiting)")
        for issue, why in left_out:
            print(f"  #{issue['number']:<4} {issue['title']}\n         {why}")

    if args["prompts"]:
        for issue, branch in wave:
            print(f"\n{'=' * 72}\n#{issue['number']}  ->  new {agent} thread\n{'=' * 72}")
            print(render_prompt(agent, issue, branch))

    if not wave:
        return
    if not args["go"]:
        print("\nNothing changed. Run again with --go to claim these and start their T3 threads.")
        return

    project = project_dir()
    subprocess.run(["git", "fetch", "-q", "origin", "main"], cwd=project)
    print(f"\nStarting {len(wave)} threads in T3 ({RUNNERS[agent]['model']})...")
    started = 0
    for issue, branch in wave:
        n = issue["number"]
        try:
            board.cmd_claim(n, agent)
        except SystemExit as exc:
            print(f"  #{n}: not claimed, skipped. {exc}")
            continue
        link, err = start_thread(agent, issue, branch, project)
        if err is not None:
            board.cmd_release(n, agent, f"launch.py could not start the T3 thread: {err}")
            print(f"  #{n}: T3 thread failed, claim released. {err}")
            continue
        board.say(n, f"LAUNCHED {agent}\nT3 thread: {link}\nBranch: `{branch}`")
        print(f"  #{n}: started  {link}")
        started += 1
    print(f"\n{started} of {len(wave)} started. Watch them in T3 Code.")


if __name__ == "__main__":
    main(sys.argv[1:])
