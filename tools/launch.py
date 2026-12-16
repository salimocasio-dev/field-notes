#!/usr/bin/env python3
"""Launch a wave: every ready story that can run at the same time, one T3 thread each.

  python3 tools/launch.py                  show the wave (nothing changes)
  python3 tools/launch.py --prompts        also print each story's prompt (to paste by hand)
  python3 tools/launch.py --go             claim each story and start its T3 thread

Options:
  --agent claude|codex|gemini|optimal
                           who works the wave. claude (default): Opus high plans and decides,
                           a Sonnet executor does the work. codex: GPT-6.3 Astra high plans
                           and decides, a GPT-6.2 Sol executor does the work. gemini: Neon
                           high plans and decides, a Hydrogen high executor does the work.
                           optimal: route each story to its optimal runner across all three
                           vendors (respect explicit agent:<runner> labels; else claude for
                           contracts/platform/github/app/docs/design/UI lanes and the
                           next-contracts/ui/platform/app/workspace/services/release/retirement
                           lanes, codex for engines/data/testing/wiring/tool/check/review lanes
                           and the next-* engine, guardrail, parity, pipeline and QA lanes, and
                           gemini for feature/content/scene lanes and the next-* town, asset
                           and feature lanes). In optimal mode a story whose lanes are all
                           next-ui, coqui_ui or design runs its planner on Fable 5.2 (Opus
                           stays the planner for --agent claude).
  --max N                  start at most N stories
  --only 355,366           only these stories (still one per lane)
  --skip 371,373           leave these out
  --codex-provider ID      override COQUI_CODEX_PROVIDER and T3 settings discovery

The wave is built with board.py's own lane rules: the oldest ready story in each free
lane, never two stories whose lanes conflict, never a lane another story holds.
With --go, T3 Code is checked first (nothing is claimed if it is not running). Then
each story is claimed (so no two threads fight over a lane) and a planner thread starts
in T3. The planner hands the work to its executor, which works in its own git worktree
on the story's branch, from the newest origin/main. The thread's link is posted on the
issue. If a provider is unavailable, its affected stories are reported and other
runners continue. Other start failures release the claim and stop the wave.

The prompts live in tools/prompts/ticket-<agent>.txt. Edit them there.
Needs the T3 Code app running. Set T3_BIN to use another t3 command.
"""
import json
import os
import re
import shutil
import subprocess
import sys
from functools import partial
from pathlib import Path

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

import board  # noqa: E402

PROMPTS_DIR = _TOOLS_DIR / "prompts"

# Which T3 provider and model runs each agent's planner thread.
RUNNERS = {
    "claude": {"provider": "claudeAgent", "model": "claude-opus-5-5", "options": ["effort=high"], "planner": "Opus"},
    "codex": {"provider": "codex", "model": "gpt-6.3-astra", "options": ["reasoningEffort=high"], "planner": "Astra"},
    "gemini": {"provider": "antigravity", "model": "gemini-4-neon", "options": ["thought_level=high"], "planner": "Neon"},
}

# Optimal mode only: UI and design stories plan on Fable (the board agent stays `claude`).
CLAUDE_UI_RUNNER = {
    "provider": "claudeAgent", "model": "claude-fable-5-2", "options": ["effort=high"], "planner": "Fable",
}
OPTIMAL_FABLE_LANES = {"next-ui", "coqui_ui", "design"}

# Three-vendor optimal routing (--agent optimal):
# - Claude (Opus + Sonnet): architecture, contracts, platform/security boundaries, CODEOWNERS/CI, app/docs owners (AGENTS.md), Noche UI.
# - Codex (GPT-6.3 Astra + Sol): deterministic engines, data/validators, testing, wiring, tooling.
# - Gemini (Neon + Hydrogen): default fallback for UI feature packages, content, and scenes.
OPTIMAL_CLAUDE_LANES = {
    "coqui_contracts", "coqui_platform", "github", "app", "docs", "design", "coqui_ui",
    "next-contracts", "next-ui", "next-platform", "next-app", "next-workspace",
    "next-caption-proxy", "next-call-relay", "next-release", "next-retirement",
}
OPTIMAL_CODEX_LANES = {
    "coqui_progress",
    "coqui_world",
    "coqui_content",
    "coqui_testing",
    "coqui_wiring",
    "tool",
    "feature_check",
    "feature_review",
    "next-progress",
    "next-content",
    "next-world",
    "next-wiring",
    "next-testing",
    "next-guardrails",
    "next-parity",
    "next-asset-pipeline",
    "next-visual-qa",
    "next-feature-review",
    "next-feature-check",
    "next-content-tools",
    "next-e2e",
}
OPTIMAL_GEMINI_LANES = {
    "next-town-stage",
    "next-town-scenes",
    "next-town-overlays",
    "next-feature-town",
    "next-feature-words",
    "next-feature-library",
    "next-feature-video",
    "next-feature-profile",
    "next-feature-speaking",
}

VALID_AGENT_MODES = (*RUNNERS, "optimal")


class LaunchError(Exception):
    """A step of the launch failed. The message says which and why."""


class ProviderUnavailable(LaunchError):
    """Provider selection failed before a thread could be created."""


class ProviderRejected(ProviderUnavailable):
    """T3 reported that the selected instance is disabled for this project."""

    def __init__(self, agent, project_id):
        hint = CODEX_PROVIDER_OVERRIDE if agent == "codex" else "Enable that runner in T3 Code project settings."
        super().__init__(f"T3 Code rejected the {agent} provider for this project. {hint}")
        self.project_id = project_id


CODEX_PROVIDER_OVERRIDE = "Set --codex-provider or COQUI_CODEX_PROVIDER to an enabled Codex instance ID."


def resolve_codex_provider(*, project_id=None, excluded=None):
    """Select an automatic Codex instance from the T3 settings on disk."""

    builtin = RUNNERS["codex"]["provider"]
    t3_home = os.environ.get("T3CODE_HOME") or "~/.t3"
    settings_path = Path(t3_home).expanduser() / "userdata" / "settings.json"
    try:
        settings = json.loads(settings_path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        settings = {}
    except (OSError, ValueError):
        raise ProviderUnavailable(f"Could not read T3 Code settings. {CODEX_PROVIDER_OVERRIDE}") from None

    instances = settings.get("providerInstances", {}) if isinstance(settings, dict) else None
    projects = settings.get("projectSettingsOverrides", {}) if isinstance(settings, dict) else None
    if not isinstance(instances, dict) or not isinstance(projects, dict):
        raise ProviderUnavailable(f"Invalid T3 Code provider settings. {CODEX_PROVIDER_OVERRIDE}")

    # The launch starts by path. Let T3 identify the project and apply its
    # policy before choosing any named instance from project overrides.
    if project_id is None and any(
        isinstance(project, dict) and project.get("providerInstances")
        for project in projects.values()
    ):
        return builtin

    project = projects.get(project_id, {})
    overrides = project.get("providerInstances", {}) if isinstance(project, dict) else {}
    if not isinstance(overrides, dict):
        raise ProviderUnavailable(f"Invalid T3 Code provider settings. {CODEX_PROVIDER_OVERRIDE}")

    def enabled_codex(instance_id, instance):
        if instance_id == excluded or not isinstance(instance, dict) or instance.get("driver") != "codex":
            return False
        override = overrides.get(instance_id)
        if isinstance(override, dict) and isinstance(override.get("enabled"), bool):
            return override["enabled"]
        config = instance.get("config")
        config_enabled = config.get("enabled") if isinstance(config, dict) else None
        # Either global flag can disable the instance. Codex defaults to enabled.
        return instance.get("enabled") is not False and config_enabled is not False

    if enabled_codex(builtin, instances.get(builtin, {"driver": "codex"})):
        return builtin

    enabled = [instance_id for instance_id, instance in instances.items() if enabled_codex(instance_id, instance)]
    if len(enabled) == 1:
        return enabled[0]
    if not enabled:
        raise ProviderUnavailable(f"No Codex provider instance is enabled in T3 Code. {CODEX_PROVIDER_OVERRIDE}")

    default = settings.get("defaultModelSelection")
    if isinstance(default, dict) and default.get("instanceId") in enabled:
        return default["instanceId"]
    raise ProviderUnavailable(f"Multiple Codex provider instances are enabled in T3 Code. {CODEX_PROVIDER_OVERRIDE}")


def choose_agent(issue, mode):
    """Return the runner name for `issue` given `--agent` `mode`."""
    if mode != "optimal":
        return mode
    who = board.pick(issue, "agent:")
    if who:
        explicit = who[len("agent:"):] if who.startswith("agent:") else who
        if explicit in RUNNERS:
            return explicit
    lanes = set(board.lane_ids_of(issue))
    if lanes & OPTIMAL_CLAUDE_LANES:
        return "claude"
    if lanes & OPTIMAL_CODEX_LANES:
        return "codex"
    return "gemini"


def choose_runner(issue, mode):
    """Return `(agent, runner)`: the board agent and the T3 runner for its planner thread."""
    agent = choose_agent(issue, mode)
    lanes = set(board.lane_ids_of(issue))
    if mode == "optimal" and agent == "claude" and lanes and lanes <= OPTIMAL_FABLE_LANES:
        return agent, CLAUDE_UI_RUNNER
    return agent, RUNNERS[agent]


def pick_wave(lane_map, agent, ready, held, limit=None, only=None, skip=()):
    """Return (wave, left_out).

    wave: [(issue, branch)] that can all be claimed together, oldest first.
    left_out: [(issue, reason)] ready stories that wait for a later wave.
    only=None means every story; an empty set means none.
    """
    held = list(held)
    wave, left_out = [], []
    for issue in sorted(ready, key=lambda i: i["number"]):
        n = issue["number"]
        if only is not None and n not in only:
            continue
        if n in skip:
            continue
        if limit is not None and len(wave) >= limit:
            left_out.append((issue, f"over --max {limit}"))
            continue
        story_agent = choose_agent(issue, agent)
        branch, err = board.evaluate_claim(lane_map, issue, story_agent, held)
        if err is not None:
            left_out.append((issue, err))
            continue
        wave.append((issue, branch))
        held.append(issue)  # its lanes are taken for the rest of this wave
    return wave, left_out


def render_prompt(agent, issue, branch, planner=None, lane_map=None):
    text = (PROMPTS_DIR / f"ticket-{agent}.txt").read_text()
    values = {
        "planner": planner or RUNNERS[agent]["planner"],
        "n": str(issue["number"]),
        "title": issue["title"],
        "branch": branch,
        "lanes": ", ".join(f"`{l}`" for l in board.lanes_of(issue)) or "`(none)`",
    }
    for key, value in values.items():
        text = text.replace("{" + key + "}", value)
    lane_map = lane_map or board.load_lanes()
    held = sorted(set(board.lane_ids_of(issue)) & board.lane_lib.no_auto_merge_lanes(lane_map))
    if held:
        text = text.rstrip("\n") + (
            f"\n\nNO AUTO-MERGE: lane(s) {', '.join(held)} are marked no_auto_merge in tools/lanes.json. "
            "Never run `gh pr merge` for this story. Once CI and the cross-company review pass on HEAD, "
            "stop at Status WAITING ON MERGE so Salim merges.\n"
        )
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


def t3_start_command(agent, issue, project, *, provider=None, runner=None):
    runner = runner or RUNNERS[agent]
    cmd = [
        t3_bin(), "thread", "start", project, "-",
        "--title", f"#{issue['number']} {issue['title']}",
        "--provider", provider or runner["provider"],
        "--model", runner["model"],
        "--json",
    ]
    for opt in runner["options"]:
        cmd += ["--option", opt]
    return cmd


def t3_reachable(project):
    """(True, None) if the T3 Code server answers, else (False, why)."""
    try:
        out = subprocess.run(
            [t3_bin(), "thread", "list", "--json"],
            capture_output=True, text=True, timeout=30, cwd=project,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)
    if out.returncode != 0:
        return False, (out.stderr.strip() or out.stdout.strip() or f"exit {out.returncode}")[-400:]
    return True, None


def thread_link(stdout):
    """The thread's link (or id) from `t3 thread start --json` output, or None."""
    try:
        data = json.loads(stdout)
    except ValueError:
        return None
    if isinstance(data, list):
        data = data[0] if data else None
    if not isinstance(data, dict):
        return None
    return data.get("link") or data.get("threadId")


def start_thread(agent, issue, prompt, project, *, codex_provider=None, runner=None):
    """Start the T3 thread. Returns its link; raises LaunchError if it did not start."""
    if agent != "codex":
        return _start_with_provider(agent, issue, prompt, project, (runner or RUNNERS[agent])["provider"], runner)

    explicit = codex_provider or os.environ.get("COQUI_CODEX_PROVIDER", "").strip()
    provider = explicit or resolve_codex_provider()
    try:
        return _start_with_provider(agent, issue, prompt, project, provider, runner)
    except ProviderRejected as exc:
        if explicit:
            raise
        project_id = exc.project_id

    # The rejected attempt created no thread. Retry once in the same T3 project.
    provider = resolve_codex_provider(project_id=project_id, excluded=provider)
    return _start_with_provider(agent, issue, prompt, project_id, provider, runner)


def _start_with_provider(agent, issue, prompt, project, provider, runner=None):
    cmd = t3_start_command(agent, issue, project, provider=provider, runner=runner)
    try:
        out = subprocess.run(cmd, input=prompt, capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise LaunchError(str(exc)) from exc
    if out.returncode != 0:
        stderr, stdout = out.stderr.strip(), out.stdout.strip()
        # Only T3's standalone pre-creation rejection is safe to retry.
        diagnostic = "\n".join(filter(None, (stderr, stdout)))
        disabled = re.fullmatch(
            rf'(?:Error: )?Provider instance "{re.escape(provider)}" is disabled for project ([\w-]+)\.',
            diagnostic,
        )
        if out.returncode == 1 and disabled:
            raise ProviderRejected(agent, disabled[1])
        detail = stderr or stdout or f"exit {out.returncode}"
        raise LaunchError(detail[-600:])
    link = thread_link(out.stdout)
    if link is None:
        raise LaunchError(f"t3 gave no thread id: {out.stdout.strip()[:300] or '(empty)'}")
    return link


def _board_step(fn, *args):
    """Run a board.py step. Its sys.exit on a gh failure becomes a LaunchError."""
    try:
        fn(*args)
    except SystemExit as exc:
        raise LaunchError(str(exc) or "board.py stopped") from exc


def run_wave(agent, wave, project, start=start_thread):
    """Claim and start each story. Provider failures skip only the affected runner.

    Returns a list of (number, outcome, detail), outcome one of:
    started, not-claimed, failed (claim released), failed-claim-held, link-not-posted, not-tried.
    """
    results = []
    unavailable = {}
    for idx, (issue, branch) in enumerate(wave):
        n = issue["number"]
        story_agent, runner = choose_runner(issue, agent)
        if story_agent in unavailable:
            results.append((n, "failed", f"{unavailable[story_agent]} (not claimed)"))
            continue
        try:
            prompt = render_prompt(story_agent, issue, branch, runner["planner"])
        except OSError as exc:
            results.append((n, "failed", f"prompt file unreadable, not claimed: {exc}"))
            results += [(i["number"], "not-tried", "wave stopped") for i, _ in wave[idx + 1:]]
            return results
        try:
            _board_step(board.cmd_claim, n, story_agent)
        except LaunchError as exc:
            results.append((n, "not-claimed", str(exc)))
            continue
        try:
            link = start(story_agent, issue, prompt, project, runner=runner)
        except LaunchError as exc:
            # CLI diagnostics and settings can identify personal accounts or local paths.
            why = "launch.py could not start the T3 thread. See the local launch output for details."
            try:
                _board_step(board.cmd_release, n, story_agent, why)
                results.append((n, "failed", f"{exc} (claim released)"))
            except LaunchError as rel:
                results.append((n, "failed-claim-held", f"{exc}; release failed too: {rel}"))
            if isinstance(exc, ProviderUnavailable):
                unavailable[story_agent] = str(exc)
                continue
            results += [(i["number"], "not-tried", "wave stopped") for i, _ in wave[idx + 1:]]
            return results
        try:
            _board_step(board.say, n, f"LAUNCHED {story_agent}\nT3 thread: {link}\nBranch: `{branch}`")
            results.append((n, "started", link))
        except LaunchError as exc:
            results.append((n, "link-not-posted", f"{link} (comment failed: {exc})"))
    return results


def merge_note(issue, lane_map):
    if set(board.lane_ids_of(issue)) & board.lane_lib.no_auto_merge_lanes(lane_map):
        return "  (no auto-merge: waits for your OK)"
    return ""


def parse_numbers(flag, text):
    try:
        numbers = {int(x) for x in text.replace(" ", "").split(",") if x}
    except ValueError:
        sys.exit(f"{flag} takes story numbers like 355,366, not {text!r}")
    if not numbers:
        sys.exit(f"{flag} needs at least one story number, like {flag} 355")
    return numbers


def parse_args(argv):
    args = {"agent": "claude", "go": False, "prompts": False, "max": None, "only": None,
            "skip": set(), "codex_provider": None}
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
        elif a in ("--agent", "--max", "--only", "--skip", "--codex-provider"):
            if i + 1 >= len(argv):
                sys.exit(f"{a} needs a value\n{__doc__}")
            value = argv[i + 1]
            i += 1
            if a == "--agent":
                if value not in VALID_AGENT_MODES:
                    sys.exit(f"--agent must be one of {', '.join(VALID_AGENT_MODES)}")
                args["agent"] = value
            elif a == "--max":
                if not value.isdigit() or int(value) < 1:
                    sys.exit(f"--max takes a number of stories like 3, not {value!r}")
                args["max"] = int(value)
            elif a == "--only":
                args["only"] = parse_numbers(a, value)
            elif a == "--codex-provider":
                if not value.strip() or value.startswith("--"):
                    sys.exit("--codex-provider needs a Codex provider instance ID")
                args["codex_provider"] = value.strip()
            else:
                args["skip"] = parse_numbers(a, value)
        else:
            sys.exit(f"unknown argument {a}\n{__doc__}")
        i += 1
    return args


LABELS = {
    "started": "started",
    "not-claimed": "skipped, claim failed (check the issue's labels)",
    "failed": "FAILED",
    "failed-claim-held": "FAILED, STILL CLAIMED (release it by hand)",
    "link-not-posted": "started, link not posted on the issue",
    "not-tried": "not tried",
}


def runner_tag(issue, mode):
    """Display tag for `main()` when routing with `--agent optimal`."""
    if mode != "optimal":
        return ""
    story_agent, runner = choose_runner(issue, mode)
    return f" [{story_agent}/{runner['model']}]"


def starting_models_summary(mode, wave):
    """Summarize model(s) for the `--go` status line."""
    if mode != "optimal":
        return RUNNERS[mode]["model"]
    counts = {}
    for issue, _ in wave:
        model = choose_runner(issue, mode)[1]["model"]
        counts[model] = counts.get(model, 0) + 1
    return ", ".join(f"{n}x {model}" for model, n in counts.items())


def main(argv):
    args = parse_args(argv)
    agent = args["agent"]
    lane_map = board.load_lanes()
    held = board.held_issues_from_github()
    ready = board.open_issues("type:story,status:ready")
    wave, left_out = pick_wave(lane_map, agent, ready, held, args["max"], args["only"], args["skip"])

    print(f"WAVE for {agent}: {len(wave)} stories can run at the same time")
    for issue, branch in wave:
        print(f"  #{issue['number']:<4} {'+'.join(board.lanes_of(issue)):<26} {issue['title']}{runner_tag(issue, agent)}{merge_note(issue, lane_map)}")
    if left_out:
        print(f"\nNEXT WAVE ({len(left_out)} waiting)")
        for issue, why in left_out:
            print(f"  #{issue['number']:<4} {issue['title']}\n         {why}")

    if args["prompts"]:
        for issue, branch in wave:
            story_agent, runner = choose_runner(issue, agent)
            tag = runner_tag(issue, agent)
            print(f"\n{'=' * 72}\n#{issue['number']}  ->  new {story_agent} thread{tag}\n{'=' * 72}")
            print(render_prompt(story_agent, issue, branch, runner["planner"], lane_map))

    if not wave:
        return
    if not args["go"]:
        print("\nNothing changed. Run again with --go to claim these and start their T3 threads.")
        return

    project = project_dir()
    ok, why = t3_reachable(project)
    if not ok:
        sys.exit(f"\nT3 Code is not answering, so nothing was claimed. Open T3 Code and run again.\n{why}")
    subprocess.run(["git", "fetch", "-q", "origin", "main"], cwd=project)
    print(f"\nStarting {len(wave)} threads in T3 ({starting_models_summary(agent, wave)})...")
    results = run_wave(agent, wave, project, start=partial(start_thread, codex_provider=args["codex_provider"]))
    for n, outcome, detail in results:
        print(f"  #{n}: {LABELS[outcome]}  {detail}")
    started = sum(1 for _, o, _ in results if o in ("started", "link-not-posted"))
    print(f"\n{started} of {len(wave)} started. Watch them in T3 Code.")
    if any(o in ("failed", "failed-claim-held") for _, o, _ in results):
        sys.exit(1)


if __name__ == "__main__":
    main(sys.argv[1:])
