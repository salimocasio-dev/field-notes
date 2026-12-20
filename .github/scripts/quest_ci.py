#!/usr/bin/env python3
"""Quest Factory CI (#1770): path gate, `verify:quest` runner and Markdown/Mermaid report.

Stdlib-only Python 3.

  quest_ci.py plan --base <ref> [--event <name>] [--plan-out <file>]
  quest_ci.py run --plan <file> --out <dir> [--repo-root <path>]

`plan` decides whether the quest jobs run and which quests are verified. `run` verifies each
quest with `pnpm verify:quest <id>`, builds one Markdown report (job summary plus a sticky
pull request comment body) and writes the outputs. `run` always exits 0 unless the arguments
or the script itself are broken (exit 2); the failure decision is the `failed` output.

Test hooks (used only by test_quest_ci.py): env QUEST_CI_VERIFY_CMD / QUEST_CI_FLOWCHART_CMD
hold a JSON list that replaces the verifier / flowchart command. The quest id (verify) or the
absolute quest.json path (flowchart) is appended as the last argument.

`plan` discovers legacy packs and the canonical `family_house` pack; for canonical packs the
Mermaid diagram comes from the verifier's `artifacts.flowchart` file (#1988).
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import math
import os
import re
import subprocess
import sys
import uuid
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
QUESTS_DIR = "coqui-next/tools/content-verification/quests"
# Authored packs that live outside QUESTS_DIR, keyed by the exact selector the verifier accepts
# (#1862, #1988). They are discovered only when their directory exists.
CANONICAL_PACKS = {"family_house": "coqui-next/packages/core/content/quests/family_house"}
# Mirrors the verifier (content-verification dev/quest/pack.ts): lowercase kebab case, <= 80 chars.
QUEST_ID_RE = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")  # always use fullmatch
QUEST_ID_MAX = 80
ARTIFACT_FLOWCHART_MAX = 512 * 1024  # bytes
NO_ARTIFACT_FLOWCHART = "the verifier wrote no usable flowchart artifact"
INVALID_REASON = "directory name must be lowercase kebab case (<=80 chars) to be verified"
MARKER = "<!-- coqui-quest-flowchart -->"
COMMENT_LIMIT = 60_000
GATE_TOTAL = 7
STAGE_KEYS = ("input", "0", "1", "2", "3", "4", "5")
VERIFY_TIMEOUT_SECONDS = 20 * 60

# Paths whose change runs the quest jobs. Matching is fnmatch-style where `*` also crosses
# `/`, so `dir/**` and `dir/*` both mean "anything below dir".
QUEST_PATHS = (
    # Quest packs and the verifier itself.
    "coqui-next/tools/content-verification/**",
    # QF03 lint, input parsing and Mermaid export (and their tests).
    "coqui-next/tools/guardrails/quest-*",
    "coqui-next/tools/guardrails/test/quest-*",
    # QF10 WebGL2 visual QA.
    "coqui-next/e2e/town-visual-qa/**",
    # QF05 `compile:rooms` entry point.
    "coqui-next/tools/asset-pipeline/src/compile-rooms.ts",
    # QF05 room compiler and navmesh the spatial gate uses.
    "coqui-next/tools/asset-pipeline/src/room-*",
    "coqui-next/tools/asset-pipeline/test/room-*",
    # Stage and world wiring.
    "coqui-next/packages/core/wiring/**",
    # Town quest sheet and stage view.
    "coqui-next/packages/features/town/**",
    # App stage start.
    "coqui-next/apps/coqui/src/start/town-stage*",
    # Dictionary quest-lint.mjs reads by default for lemma ranks.
    "coqui/app/assets/dictionary/es-en.tsv",
    # World, content, contracts and testing packages the verifier compiles and plays.
    "coqui-next/packages/core/world/**",
    "coqui-next/packages/core/content/**",
    "coqui-next/packages/core/contracts/**",
    "coqui-next/packages/core/testing/**",
    # The Town stage renderer the visual gate drives.
    "coqui-next/packages/rendering/town-stage/**",
    # Scenes, overlays and models the visual gate loads.
    "coqui-next/assets/town-scenes/**",
    "coqui-next/assets/town-overlays/**",
    "coqui-next/assets/models/**",
    # Room and Town pack data the spatial gate reads.
    "content/town/**",
    # Workspace manifests and this CI itself.
    "coqui-next/package.json",
    "coqui-next/pnpm-lock.yaml",
    "coqui-next/pnpm-workspace.yaml",
    ".github/workflows/coqui.yml",
    ".github/scripts/quest_ci.py",
    ".github/scripts/test_quest_ci.py",
)


def matches_quest_paths(path: str) -> bool:
    return any(fnmatch.fnmatchcase(path, pattern) for pattern in QUEST_PATHS)


def valid_quest_id(name: str) -> bool:
    return len(name) <= QUEST_ID_MAX and QUEST_ID_RE.fullmatch(name) is not None


def pack_dir(quest_id: str) -> str:
    return CANONICAL_PACKS.get(quest_id, f"{QUESTS_DIR}/{quest_id}")


def known_quest_id(name: str) -> bool:
    return name in CANONICAL_PACKS or valid_quest_id(name)


def discover_packs(repo_root: Path) -> tuple[list[str], list[str]]:
    """Return (valid quest ids, invalid directory names) for legacy and canonical packs.

    Legacy: every directory directly in QUESTS_DIR. A valid name is verified whether or not it
    has quest.json (the verifier reports what is missing). Plain files are ignored.
    Canonical: each CANONICAL_PACKS id whose directory exists, even without QUESTS_DIR.
    """
    base = repo_root / QUESTS_DIR
    valid, invalid = [], []
    if base.is_dir():
        for child in base.iterdir():
            if not child.is_dir():
                continue
            (valid if valid_quest_id(child.name) else invalid).append(child.name)
    for quest_id, path in CANONICAL_PACKS.items():
        if (repo_root / path).is_dir():
            valid.append(quest_id)
    return sorted(set(valid)), sorted(invalid)


def discover_quests(repo_root: Path) -> list[str]:
    return discover_packs(repo_root)[0]


def changed_paths(repo_root: Path, base: str) -> list[str]:
    res = subprocess.run(
        ["git", "-C", str(repo_root), "-c", "core.quotepath=false", "diff", "--name-only", "--no-renames", "-z", f"{base}...HEAD"],
        capture_output=True, check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(f"git diff against {base} failed: {res.stderr.decode('utf-8', 'replace').strip()}")
    # NUL-delimited so quotes, backslashes and tabs in names are never git-quoted. Decoded like
    # Path.iterdir() names (os.fsdecode: UTF-8 with surrogateescape) so both sides compare equal.
    return [p.decode("utf-8", "surrogateescape") for p in res.stdout.split(b"\0") if p]


def clean(text: str) -> str:
    """Make a possibly surrogate-escaped name safe to print or write as UTF-8."""
    return text.encode("utf-8", "surrogateescape").decode("utf-8", "replace")


def write_output(name: str, value: str) -> None:
    target = os.environ.get("GITHUB_OUTPUT")
    if not target:
        return
    with open(target, "a", encoding="utf-8") as handle:
        handle.write(f"{name}={value}\n")


def write_multiline_output(name: str, value: str) -> None:
    target = os.environ.get("GITHUB_OUTPUT")
    if not target:
        return
    delimiter = uuid.uuid4().hex
    while delimiter in value:
        delimiter = uuid.uuid4().hex
    with open(target, "a", encoding="utf-8") as handle:
        handle.write(f"{name}<<{delimiter}\n{value}\n{delimiter}\n")


def plan(repo_root: Path, base: str, event: str) -> dict[str, object]:
    quests, invalid_dirs = discover_packs(repo_root)
    invalid = [{"dir": d, "reason": INVALID_REASON} for d in invalid_dirs]
    matched: list[str] = []
    if event == "pull_request":
        paths = changed_paths(repo_root, base)
        matched = [p for p in paths if matches_quest_paths(p)]
        run = bool(matched)
        changed = [
            q for q in quests
            if any(p.startswith(f"{pack_dir(q)}/") for p in paths)
        ]
        invalid_changed = any(
            p.startswith(f"{QUESTS_DIR}/{d}/") for p in paths for d in invalid_dirs
        )
        comment = run and (bool(changed) or invalid_changed)
    else:
        run = True
        changed = list(quests)
        comment = False
    return {"run": run, "quests": quests, "changed_quests": changed, "invalid": invalid, "comment": comment, "matched": matched}


# ---------------------------------------------------------------------------------------
# run


def _command(env_name: str, default: list[str]) -> list[str]:
    raw = os.environ.get(env_name)
    if raw:
        value = json.loads(raw)
        if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
            raise ValueError(f"{env_name} must be a JSON list of strings")
        return value
    return default


def tail(text: str, limit: int = 1200) -> str:
    text = (text or "").strip()
    return text if len(text) <= limit else "…" + text[-limit:]


def parse_last_json_object(stdout: str) -> dict | None:
    """Parse the last top-level JSON object printed on stdout, or None."""
    decoder = json.JSONDecoder()
    last = None
    index = 0
    while True:
        start = stdout.find("{", index)
        if start < 0:
            break
        try:
            value, end = decoder.raw_decode(stdout, start)
        except ValueError:
            index = start + 1
            continue
        if isinstance(value, dict):
            last = value
        index = end
    return last


def verify_quest(repo_root: Path, quest_id: str, out: Path) -> dict:
    cmd = _command(
        "QUEST_CI_VERIFY_CMD",
        ["pnpm", "--dir", "tools/content-verification", "--silent", "verify:quest"],
    ) + [quest_id]
    # Run from coqui-next/ so corepack picks the pnpm pinned in coqui-next/package.json; from the
    # repo root there is no packageManager field and corepack would resolve an unpinned pnpm.
    cwd = repo_root / "coqui-next"
    if not cwd.is_dir():
        cwd = repo_root
    try:
        res = subprocess.run(
            cmd, cwd=str(cwd), capture_output=True, text=True, check=False,
            timeout=VERIFY_TIMEOUT_SECONDS,
        )
        code, stdout, stderr = res.returncode, res.stdout, res.stderr
    except subprocess.TimeoutExpired as error:
        code = -1
        stdout = error.stdout.decode() if isinstance(error.stdout, bytes) else (error.stdout or "")
        stderr = (error.stderr.decode() if isinstance(error.stderr, bytes) else (error.stderr or "")) + "\nverifier timed out"
    except OSError as error:
        code, stdout, stderr = -1, "", f"could not start verifier: {error}"
    (out / f"{quest_id}.json").write_text(stdout, encoding="utf-8")
    (out / f"{quest_id}.log").write_text(stderr, encoding="utf-8")
    report = parse_last_json_object(stdout)
    result = {"id": quest_id, "exit": code, "report": report, "ok": False, "error": ""}
    if report is None:
        result["error"] = "verifier output was not JSON" + (f": {tail(stderr)}" if stderr.strip() else "")
    else:
        result["ok"] = code == 0 and report.get("ok") is True
        if not result["ok"] and code != 0 and report.get("ok") is True:
            result["error"] = f"verifier exited {code}"
    return result


def _strip_fences(text: str) -> str:
    lines = [line for line in text.splitlines() if "```" not in line]
    return "\n".join(lines).strip("\n") + "\n"


def artifact_flowchart(report: object) -> tuple[str | None, str]:
    """Read the Mermaid file the verifier names in report["artifacts"]["flowchart"], if usable."""
    artifacts = report.get("artifacts") if isinstance(report, dict) else None
    if not isinstance(artifacts, dict):
        return None, NO_ARTIFACT_FLOWCHART
    directory, path = artifacts.get("directory"), artifacts.get("flowchart")
    if not (isinstance(directory, str) and directory and isinstance(path, str) and path):
        return None, NO_ARTIFACT_FLOWCHART
    try:
        root = Path(directory).resolve()
        file = Path(path).resolve()
        if not file.is_relative_to(root) or file == root or not file.is_file():
            return None, NO_ARTIFACT_FLOWCHART
        if file.stat().st_size > ARTIFACT_FLOWCHART_MAX:
            return None, NO_ARTIFACT_FLOWCHART
        text = file.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None, NO_ARTIFACT_FLOWCHART
    if not text.startswith("flowchart "):
        return None, NO_ARTIFACT_FLOWCHART
    return _strip_fences(text), ""


def flowchart(repo_root: Path, quest_id: str, report: object = None) -> tuple[str | None, str]:
    if quest_id in CANONICAL_PACKS:
        return artifact_flowchart(report)
    source = (repo_root / pack_dir(quest_id) / "quest.json").resolve()
    cmd = _command(
        "QUEST_CI_FLOWCHART_CMD",
        ["node", "coqui-next/tools/guardrails/quest-flowchart.mjs", "--source"],
    ) + [str(source)]
    try:
        res = subprocess.run(cmd, cwd=str(repo_root), capture_output=True, text=True, check=False, timeout=120)
    except (OSError, subprocess.TimeoutExpired) as error:
        return None, str(error)
    if res.returncode != 0 or not res.stdout.startswith("flowchart "):
        return None, res.stderr
    return _strip_fences(res.stdout), ""


def code_span(text: str, limit: int | None = None) -> str:
    """Render untrusted text as a literal Markdown code span (safe inside a table cell)."""
    text = re.sub(r"\s+", " ", clean(str(text))).strip()
    if limit is not None and len(text) > limit:
        text = text[: limit - 1] + "…"
    if not text:
        return ""
    text = text.replace("|", "\\|")  # table parsing splits on pipes even inside code spans
    longest = max((len(run) for run in re.findall(r"`+", text)), default=0)
    fence = "`" * (longest + 1)
    if text.startswith("`") or text.endswith("`"):
        text = f" {text} "
    return f"{fence}{text}{fence}"


def _metrics(report: dict, stage: str) -> dict | None:
    stages = report.get("stages")
    if not isinstance(stages, dict):
        return None
    entry = stages.get(stage)
    if not isinstance(entry, dict):
        return None
    return entry


def summarize(result: dict) -> dict:
    report = result["report"] if isinstance(result["report"], dict) else {}
    stages = report.get("stages") if isinstance(report.get("stages"), dict) else {}
    passed = sum(1 for key in STAGE_KEYS if isinstance(stages.get(key), dict) and stages[key].get("ok") is True)
    pedagogy = "—"
    entry = _metrics(report, "2")
    metrics = entry.get("metrics") if entry else None
    ped = metrics.get("pedagogy") if isinstance(metrics, dict) else None
    if isinstance(ped, dict) and isinstance(ped.get("passRate"), (int, float)) and math.isfinite(ped["passRate"]):
        rate = f"{round(ped['passRate'] * 100)}%"
        if isinstance(ped.get("passed"), int) and isinstance(ped.get("lines"), int):
            pedagogy = f"{ped['passed']}/{ped['lines']} ({rate})"
        else:
            pedagogy = rate
    visual = "—"
    vis = _metrics(report, "5")
    if vis is not None:
        visual = "✅" if vis.get("ok") is True else "❌"
        vm = vis.get("metrics")
        if (isinstance(vm, dict) and isinstance(vm.get("steps"), int) and isinstance(vm.get("rays"), int)
                and not isinstance(vm.get("steps"), bool) and not isinstance(vm.get("rays"), bool)):
            visual += f" {vm['steps']} steps, {vm['rays']} rays"
    first = ""
    diagnostics = report.get("diagnostics")
    if isinstance(diagnostics, list) and diagnostics and isinstance(diagnostics[0], dict):
        d = diagnostics[0]
        where = str(d.get("file", ""))
        if d.get("line") is not None:
            where += f":{d['line']}"
        first = f"{d.get('stage', '?')} · {d.get('rule', '?')} · {where} — {d.get('message', '')}"
    elif result.get("error"):
        first = result["error"]
    elif not result["ok"]:
        first = f"verifier exited {result['exit']}"
    return {"gates": passed, "pedagogy": pedagogy, "visual": visual, "first": first}


def build_markdown(results: list[dict], diagrams: dict[str, tuple[str | None, str]],
                   changed: list[str], limit: int = COMMENT_LIMIT) -> tuple[str, str]:
    """Return (comment_body, summary). Both start with the marker."""

    def render(with_diagrams: list[str], omitted: bool) -> str:
        passed = sum(1 for r in results if r["ok"])
        lines = [
            MARKER,
            "### Quest Factory: verify:quest",
            "",
            f"Quests passed: {passed}/{len(results)} · Gates: SwiftShader WebGL2 (Playwright Chromium)",
            "",
            "| Quest | Result | Gates passed | Pedagogy pass rate | Visual (WebGL2) | First failure |",
            "| --- | --- | --- | --- | --- | --- |",
        ]
        for r in results:
            s = summarize(r)
            lines.append(
                f"| {code_span(r['id'])} | {'✅' if r['ok'] else '❌'} | {s['gates']}/{GATE_TOTAL} | "
                f"{s['pedagogy']} | {s['visual']} | {code_span(s['first'], 300)} |"
            )
        for quest_id in with_diagrams:
            diagram, error = diagrams.get(quest_id, (None, "no diagram"))
            lines += ["", f"#### {code_span(quest_id)} quest flow", ""]
            if diagram is None:
                lines += ["Mermaid export failed.", "", "```text", tail(error).replace("```", "'''") or "no output", "```"]
            else:
                lines += ["```mermaid", diagram.rstrip("\n"), "```"]
        if omitted:
            lines += ["", "Diagram omitted: comment size limit; see the job summary."]
        return "\n".join(lines) + "\n"

    ids = [q for q in changed if q in diagrams]
    summary = render(ids, False)
    body = summary
    omitted = False
    while len(body) > limit and ids:
        ids = ids[:-1]
        omitted = True
        body = render(ids, True)
    if len(body) > limit:
        body = body[: limit - 1]
    return body, summary


def invalid_result(entry: dict) -> dict:
    name = str(entry.get("dir", ""))
    return {
        "id": name, "exit": 1, "report": None, "ok": False, "invalid": True,
        "error": f"input · quest.id · quests/{name} — {entry.get('reason') or INVALID_REASON}",
    }


def run(repo_root: Path, plan_data: dict, out: Path) -> dict[str, object]:
    out.mkdir(parents=True, exist_ok=True)
    quests = list(plan_data.get("quests") or [])
    changed = list(plan_data.get("changed_quests") or [])
    invalid = list(plan_data.get("invalid") or [])
    for quest_id in quests + changed:
        if not isinstance(quest_id, str) or not known_quest_id(quest_id):
            raise ValueError(f"invalid quest id: {quest_id!r}")
    if not quests and not invalid:
        message = "### Quest Factory: verify:quest\n\nNo quest packs were found, so nothing could be verified.\n"
        (out / "comment.md").write_text(message, encoding="utf-8")
        append_summary(message)
        return {"failed": True, "body": "", "results": []}
    results = [verify_quest(repo_root, q, out) for q in quests]
    results += [invalid_result(e) for e in invalid if isinstance(e, dict)]
    reports = {r["id"]: r["report"] for r in results}
    diagrams = {q: flowchart(repo_root, q, reports.get(q)) for q in changed if q in quests}
    body, summary = build_markdown(results, diagrams, [q for q in changed if q in quests])
    (out / "comment.md").write_text(body, encoding="utf-8")
    append_summary(summary)
    return {"failed": not all(r["ok"] for r in results), "body": body, "results": results}


def append_summary(text: str) -> None:
    target = os.environ.get("GITHUB_STEP_SUMMARY")
    if target:
        with open(target, "a", encoding="utf-8") as handle:
            handle.write(text + "\n")


# ---------------------------------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p_plan = sub.add_parser("plan")
    p_plan.add_argument("--base", required=True)
    p_plan.add_argument("--event", default=None)
    p_plan.add_argument("--plan-out", default=None)
    p_plan.add_argument("--repo-root", default=str(REPO_ROOT))
    p_run = sub.add_parser("run")
    p_run.add_argument("--plan", required=True)
    p_run.add_argument("--out", required=True)
    p_run.add_argument("--repo-root", default=str(REPO_ROOT))
    try:
        args = parser.parse_args(argv)
    except SystemExit as error:
        return 2 if error.code not in (0, None) else 0
    root = Path(args.repo_root).resolve()
    try:
        if args.command == "plan":
            event = args.event or os.environ.get("EVENT_NAME") or "pull_request"
            result = plan(root, args.base, event)
            write_output("run", "true" if result["run"] else "false")
            write_output("quests", " ".join(result["quests"]))
            write_output("changed_quests", " ".join(result["changed_quests"]))
            write_output("comment", "true" if result["comment"] else "false")
            if args.plan_out:
                keys = ("quests", "changed_quests", "invalid", "comment", "run")
                Path(args.plan_out).write_text(
                    json.dumps({k: result[k] for k in keys}, indent=2) + "\n", encoding="utf-8")
            print(
                f"quest plan: event={event} run={str(result['run']).lower()} "
                f"quests=[{' '.join(result['quests'])}] changed=[{' '.join(result['changed_quests'])}] "
                f"invalid=[{' '.join(e['dir'] for e in result['invalid'])}] "
                f"comment={str(result['comment']).lower()}"
            )
            for path in result["matched"][:20]:
                print(f"  matched: {clean(path)}")
            return 0
        plan_data = json.loads(Path(args.plan).read_text(encoding="utf-8"))
        outcome = run(root, plan_data, Path(args.out))
        write_output("failed", "true" if outcome["failed"] else "false")
        if outcome["body"]:
            write_multiline_output("body", outcome["body"])
        if not outcome["results"]:
            print("quest run: no quest packs found", file=sys.stderr)
        for r in outcome["results"]:
            print(f"quest {r['id']}: {'pass' if r['ok'] else 'FAIL'}")
        return 0
    except Exception as error:  # noqa: BLE001 - surface as exit 2 per contract
        print(f"quest_ci.py: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
