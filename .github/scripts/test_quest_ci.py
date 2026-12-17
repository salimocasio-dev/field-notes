#!/usr/bin/env python3
"""Tests for `.github/scripts/quest_ci.py` and the quest jobs in `.github/workflows/coqui.yml`.

Stdlib-only Python 3 (`unittest`). The verifier and the flowchart exporter are replaced with
tiny fake commands through the QUEST_CI_VERIFY_CMD / QUEST_CI_FLOWCHART_CMD test hooks.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[1]
sys.path.insert(0, str(SCRIPT_DIR))
import quest_ci  # noqa: E402

WORKFLOW = REPO_ROOT / ".github" / "workflows" / "coqui.yml"
QUESTS = "coqui-next/tools/content-verification/quests"


def _git(repo: Path, *args: str) -> str:
    res = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, check=False)
    if res.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {res.stderr.strip()}")
    return res.stdout.strip()


def _write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _good_report(quest_id: str = "q") -> dict:
    stages = {k: {"ok": True, "metrics": {}} for k in quest_ci.STAGE_KEYS}
    stages["2"]["metrics"] = {"pedagogy": {"lines": 8, "passed": 7, "passRate": 0.875}}
    stages["5"]["metrics"] = {"steps": 2, "rays": 18}
    return {"questId": quest_id, "ok": True, "stages": stages, "diagnostics": [], "artifacts": {}}


class PathMatchingTests(unittest.TestCase):
    def test_positive_families(self) -> None:
        for path in [
            "coqui-next/tools/content-verification/quests/a/quest.json",
            "coqui-next/tools/content-verification/dev/quest/verify.ts",
            "coqui-next/tools/guardrails/quest-flowchart.mjs",
            "coqui-next/tools/guardrails/quest-input.mjs",
            "coqui-next/tools/guardrails/test/quest-flowchart.test.mjs",
            "coqui-next/e2e/town-visual-qa/test/browser.ts",
            "coqui-next/packages/core/world/src/x.ts",
            "coqui-next/packages/core/content/src/x.ts",
            "coqui-next/packages/core/contracts/src/x.ts",
            "coqui-next/packages/core/testing/src/x.ts",
            "coqui-next/packages/rendering/town-stage/src/x.ts",
            "coqui-next/assets/town-scenes/kitchen/a.json",
            "coqui-next/assets/town-overlays/a.png",
            "coqui-next/assets/models/a.glb",
            "content/town/rooms/kitchen.json",
            "coqui-next/package.json",
            "coqui-next/pnpm-lock.yaml",
            "coqui-next/pnpm-workspace.yaml",
            ".github/workflows/coqui.yml",
            ".github/scripts/quest_ci.py",
            ".github/scripts/test_quest_ci.py",
        ]:
            self.assertTrue(quest_ci.matches_quest_paths(path), path)

    def test_negatives(self) -> None:
        for path in [
            "coqui/lib/x.dart",
            "docs/x.md",
            "coqui-next/packages/features/video/x.ts",
            "coqui-next/tools/guardrails/noche.mjs",
            "coqui-next/tools/guardrails/test/noche.test.mjs",
            ".github/workflows/coqui-next.yml",
            "coqui-next/pnpm-lock.yaml.bak",
        ]:
            self.assertFalse(quest_ci.matches_quest_paths(path), path)


class PlanTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)
        _git(self.root, "init", "-q", "-b", "main")
        _git(self.root, "config", "user.name", "Test Bot")
        _git(self.root, "config", "user.email", "test@example.com")
        _git(self.root, "config", "commit.gpgsign", "false")
        _write(self.root / "README.md", "x\n")
        for qid in ("alpha", "beta"):
            _write(self.root / QUESTS / qid / "quest.json", "{}\n")
        _write(self.root / QUESTS / "Bad_Name" / "quest.json", "{}\n")
        _write(self.root / QUESTS / "nomanifest" / "other.json", "{}\n")
        _git(self.root, "add", "-A")
        _git(self.root, "commit", "-q", "-m", "base")
        _git(self.root, "checkout", "-q", "-b", "feature")

    def _commit(self, message: str = "change") -> None:
        _git(self.root, "add", "-A")
        _git(self.root, "commit", "-q", "-m", message)

    def test_no_change(self) -> None:
        _write(self.root / "docs" / "n.md", "x\n")
        self._commit()
        result = quest_ci.plan(self.root, "main", "pull_request")
        self.assertFalse(result["run"])
        self.assertFalse(result["comment"])
        self.assertEqual(result["changed_quests"], [])

    def test_invalid_dirs_ignored(self) -> None:
        self.assertEqual(quest_ci.discover_quests(self.root), ["alpha", "beta"])

    def test_quest_change(self) -> None:
        _write(self.root / QUESTS / "beta" / "quest.json", '{"a":1}\n')
        self._commit()
        result = quest_ci.plan(self.root, "main", "pull_request")
        self.assertTrue(result["run"])
        self.assertTrue(result["comment"])
        self.assertEqual(result["changed_quests"], ["beta"])
        self.assertEqual(result["quests"], ["alpha", "beta"])

    def test_invalid_dir_change_does_not_comment(self) -> None:
        _write(self.root / QUESTS / "Bad_Name" / "quest.json", '{"a":1}\n')
        self._commit()
        result = quest_ci.plan(self.root, "main", "pull_request")
        self.assertTrue(result["run"])
        self.assertEqual(result["changed_quests"], [])
        self.assertFalse(result["comment"])

    def test_world_only_change(self) -> None:
        _write(self.root / "coqui-next/packages/core/world/src/a.ts", "x\n")
        self._commit()
        result = quest_ci.plan(self.root, "main", "pull_request")
        self.assertTrue(result["run"])
        self.assertFalse(result["comment"])
        self.assertEqual(result["changed_quests"], [])

    def test_deleted_quest_excluded(self) -> None:
        _git(self.root, "rm", "-q", "-r", f"{QUESTS}/alpha")
        self._commit()
        result = quest_ci.plan(self.root, "main", "pull_request")
        self.assertTrue(result["run"])
        self.assertEqual(result["quests"], ["beta"])
        self.assertEqual(result["changed_quests"], [])
        self.assertFalse(result["comment"])

    def test_non_pr_event_verifies_everything(self) -> None:
        for event in ("workflow_dispatch", "push"):
            result = quest_ci.plan(self.root, "main", event)
            self.assertTrue(result["run"])
            self.assertEqual(result["changed_quests"], ["alpha", "beta"])
            self.assertFalse(result["comment"])

    def test_cli_writes_github_output(self) -> None:
        _write(self.root / QUESTS / "alpha" / "quest.json", '{"a":1}\n')
        self._commit()
        out = self.root / "gh_output"
        env = {**os.environ, "GITHUB_OUTPUT": str(out)}
        env.pop("EVENT_NAME", None)
        res = subprocess.run(
            [sys.executable, str(SCRIPT_DIR / "quest_ci.py"), "plan", "--base", "main", "--repo-root", str(self.root)],
            capture_output=True, text=True, env=env, check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        lines = out.read_text(encoding="utf-8").splitlines()
        self.assertEqual(lines, ["run=true", "quests=alpha beta", "changed_quests=alpha", "comment=true"])
        self.assertIn("matched: " + QUESTS + "/alpha/quest.json", res.stdout)

    def test_cli_event_from_env(self) -> None:
        out = self.root / "gh_output"
        env = {**os.environ, "GITHUB_OUTPUT": str(out), "EVENT_NAME": "workflow_dispatch"}
        res = subprocess.run(
            [sys.executable, str(SCRIPT_DIR / "quest_ci.py"), "plan", "--base", "origin/nope", "--repo-root", str(self.root)],
            capture_output=True, text=True, env=env, check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("comment=false", out.read_text(encoding="utf-8"))


class MarkdownTests(unittest.TestCase):
    def _result(self, quest_id: str, report: dict | None, ok: bool, error: str = "") -> dict:
        return {"id": quest_id, "exit": 0 if ok else 1, "report": report, "ok": ok, "error": error}

    def test_full_pass(self) -> None:
        results = [self._result("q", _good_report(), True)]
        body, summary = quest_ci.build_markdown(results, {"q": ("flowchart TD\n  a --> b\n", "")}, ["q"])
        self.assertTrue(body.startswith(quest_ci.MARKER))
        self.assertIn("### Quest Factory: verify:quest", body)
        self.assertIn("Quests passed: 1/1 · Gates: SwiftShader WebGL2 (Playwright Chromium)", body)
        self.assertIn("| q | ✅ | 7/7 | 7/8 (88%) | ✅ 2 steps, 18 rays |  |", body)
        self.assertIn("#### q quest flow", body)
        self.assertIn("```mermaid\nflowchart TD\n  a --> b\n```", body)
        self.assertEqual(body, summary)

    def test_failing_stage_with_pipe_and_newlines(self) -> None:
        report = _good_report()
        report["ok"] = False
        report["stages"]["3"]["ok"] = False
        del report["stages"]["4"]
        del report["stages"]["5"]
        report["diagnostics"] = [{
            "stage": "3", "rule": "quest.bot.stall", "file": "a/quest.json", "line": 4,
            "message": "stalled | at step\nnext line " + "x" * 400, "path": [],
        }]
        body, _ = quest_ci.build_markdown([self._result("q", report, False)], {}, [])
        row = [line for line in body.splitlines() if line.startswith("| q |")][0]
        self.assertIn("❌", row)
        self.assertIn("4/7", row)
        self.assertIn("3 · quest.bot.stall · a/quest.json:4 — stalled \\| at step next line", row)
        self.assertNotIn("\n", row)
        first = row.split(" | ")[-1]
        self.assertLessEqual(len(first), 330)
        self.assertNotIn("```mermaid", body)

    def test_non_json_output(self) -> None:
        result = self._result("q", None, False, "verifier output was not JSON: boom")
        body, _ = quest_ci.build_markdown([result], {}, [])
        row = [line for line in body.splitlines() if line.startswith("| q |")][0]
        self.assertIn("0/7", row)
        self.assertIn("verifier output was not JSON: boom", row)

    def test_missing_pedagogy_metrics(self) -> None:
        report = _good_report()
        report["stages"]["2"]["metrics"] = {}
        del report["stages"]["5"]
        body, _ = quest_ci.build_markdown([self._result("q", report, True)], {}, [])
        row = [line for line in body.splitlines() if line.startswith("| q |")][0]
        self.assertIn("| — | — |", row)

    def test_mermaid_failure_and_fence_stripping(self) -> None:
        body, _ = quest_ci.build_markdown(
            [self._result("q", _good_report(), True), self._result("r", _good_report(), True)],
            {"q": (None, "bad input"), "r": ("flowchart TD\n  a --> b\n", "")}, ["q", "r"])
        self.assertIn("Mermaid export failed.", body)
        self.assertIn("bad input", body)

    def test_truncation(self) -> None:
        big = "flowchart TD\n" + "  a --> b\n" * 3000
        results = [self._result(q, _good_report(), True) for q in ("a", "b")]
        body, summary = quest_ci.build_markdown(results, {"a": (big, ""), "b": (big, "")}, ["a", "b"], limit=60_000)
        self.assertLessEqual(len(body), 60_000)
        self.assertIn("Diagram omitted: comment size limit; see the job summary.", body)
        self.assertGreater(len(summary), 60_000)
        self.assertIn("#### b quest flow", summary)

    def test_parse_last_json_object(self) -> None:
        self.assertEqual(quest_ci.parse_last_json_object('noise {"a": 1}\n{"b": {"c": 2}}\n'), {"b": {"c": 2}})
        self.assertIsNone(quest_ci.parse_last_json_object("no json"))


class RunTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)
        for qid in ("good", "bad", "junk"):
            _write(self.root / QUESTS / qid / "quest.json", "{}\n")
        self.fake = self.root / "fake_verify.py"
        report = json.dumps(_good_report("good"))
        _write(self.fake, f"""import json, sys
qid = sys.argv[1]
if qid == "good":
    print("noise"); print({report!r})
elif qid == "bad":
    r = json.loads({report!r}); r["ok"] = False; r["stages"]["3"]["ok"] = False
    r["diagnostics"] = [{{"stage": "3", "rule": "quest.bot.stall", "file": "f", "path": [], "message": "a|b"}}]
    print(json.dumps(r, indent=2)); sys.exit(1)
else:
    sys.stderr.write("kaboom"); print("not json")
""")
        self.flow = self.root / "fake_flow.py"
        _write(self.flow, "import sys\nprint('flowchart TD')\nprint('  a[\"```\"]')\nprint('  a --> b')\n")
        self.env_backup = {k: os.environ.get(k) for k in ("QUEST_CI_VERIFY_CMD", "QUEST_CI_FLOWCHART_CMD", "GITHUB_OUTPUT", "GITHUB_STEP_SUMMARY")}
        os.environ["QUEST_CI_VERIFY_CMD"] = json.dumps([sys.executable, str(self.fake)])
        os.environ["QUEST_CI_FLOWCHART_CMD"] = json.dumps([sys.executable, str(self.flow)])
        os.environ.pop("GITHUB_OUTPUT", None)
        os.environ.pop("GITHUB_STEP_SUMMARY", None)
        self.addCleanup(self._restore)

    def _restore(self) -> None:
        for k, v in self.env_backup.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def test_run_mixed(self) -> None:
        out = self.root / "out"
        outcome = quest_ci.run(self.root, ["good", "bad", "junk"], ["good", "junk"], out)
        self.assertTrue(outcome["failed"])
        self.assertTrue((out / "good.json").is_file())
        self.assertEqual((out / "junk.log").read_text(), "kaboom")
        body = (out / "comment.md").read_text()
        self.assertEqual(body, outcome["body"])
        self.assertIn("Quests passed: 1/3", body)
        self.assertIn("verifier output was not JSON: kaboom", body)
        self.assertIn("```mermaid\nflowchart TD\n  a --> b\n```", body)
        self.assertEqual(body.count("```mermaid"), 2)
        self.assertNotIn('a["```"]', body)

    def test_run_all_pass_not_failed(self) -> None:
        outcome = quest_ci.run(self.root, ["good"], [], self.root / "out")
        self.assertFalse(outcome["failed"])

    def test_exit_nonzero_with_ok_true_fails(self) -> None:
        _write(self.fake, "import json,sys\nprint(json.dumps({'ok': True, 'stages': {}, 'diagnostics': []}))\nsys.exit(3)\n")
        outcome = quest_ci.run(self.root, ["good"], [], self.root / "out")
        self.assertTrue(outcome["failed"])

    def test_empty_quests_fails(self) -> None:
        out = self.root / "out"
        outcome = quest_ci.run(self.root, [], [], out)
        self.assertTrue(outcome["failed"])
        self.assertIn("No quest packs were found", (out / "comment.md").read_text())

    def test_invalid_id_rejected(self) -> None:
        with self.assertRaises(ValueError):
            quest_ci.run(self.root, ["../etc"], [], self.root / "out")

    def test_cli_outputs_multiline_body_and_summary(self) -> None:
        gh_out = self.root / "gh_output"
        summary = self.root / "summary.md"
        env = {**os.environ, "GITHUB_OUTPUT": str(gh_out), "GITHUB_STEP_SUMMARY": str(summary)}
        res = subprocess.run(
            [sys.executable, str(SCRIPT_DIR / "quest_ci.py"), "run", "--quests", "good bad", "--changed", "good",
             "--out", str(self.root / "out"), "--repo-root", str(self.root)],
            capture_output=True, text=True, env=env, check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        text = gh_out.read_text(encoding="utf-8")
        m = re.search(r"^body<<([0-9a-f]{32})\n(.*)\n\1\n", text, re.S | re.M)
        self.assertIsNotNone(m, text)
        delimiter, body = m.group(1), m.group(2)
        self.assertNotIn(delimiter, body)
        self.assertTrue(body.startswith(quest_ci.MARKER))
        self.assertIn("failed=true", text)
        self.assertIn("Quest Factory", summary.read_text())
        self.assertIn("```mermaid", summary.read_text())

    def test_cli_empty_quests(self) -> None:
        gh_out = self.root / "gh_output"
        env = {**os.environ, "GITHUB_OUTPUT": str(gh_out)}
        res = subprocess.run(
            [sys.executable, str(SCRIPT_DIR / "quest_ci.py"), "run", "--quests", "", "--changed", "",
             "--out", str(self.root / "out"), "--repo-root", str(self.root)],
            capture_output=True, text=True, env=env, check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("failed=true", gh_out.read_text(encoding="utf-8"))
        self.assertIn("no quest packs found", res.stderr)

    def test_bad_arguments_exit_2(self) -> None:
        res = subprocess.run([sys.executable, str(SCRIPT_DIR / "quest_ci.py"), "run"], capture_output=True, text=True, check=False)
        self.assertEqual(res.returncode, 2)


class WorkflowStructureTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.text = WORKFLOW.read_text(encoding="utf-8")
        cls.comment_job = cls._job("quest-comment")
        cls.quest_job = cls._job("quest")

    @classmethod
    def _job(cls, name: str) -> str:
        m = re.search(rf"^  {re.escape(name)}:\n(.*?)(?=^  [A-Za-z0-9_-]+:\n|\Z)", cls.text, re.M | re.S)
        assert m, f"job {name} not found"
        return m.group(0)

    def test_single_top_level_permissions(self) -> None:
        self.assertEqual(len(re.findall(r"^permissions:\n  contents: read\n", self.text, re.M)), 1)
        self.assertEqual(len(re.findall(r"^permissions:", self.text, re.M)), 1)

    def test_pull_requests_write_only_in_comment_job(self) -> None:
        self.assertEqual(self.text.count("pull-requests: write"), 1)
        self.assertIn("pull-requests: write", self.comment_job)
        self.assertNotIn("contents:", self.comment_job)

    def test_comment_job_runs_no_pr_code(self) -> None:
        self.assertNotIn("actions/checkout", self.comment_job)
        self.assertNotIn("pnpm", self.comment_job)
        self.assertNotIn("node ", self.comment_job)
        self.assertNotIn("setup-node", self.comment_job)

    def test_flutter_timeout_still_first(self) -> None:
        m = re.search(r"timeout-minutes:\s*(\d+)", self.text)
        self.assertEqual(m.group(1), "90")

    def test_forbidden_mentions(self) -> None:
        for needle in ("claude-pr-review", "gemini-pr-review", "voz.yml", "town-audio", "historia/cuentos", "secrets."):
            self.assertNotIn(needle, self.text)

    def test_quest_job_contents(self) -> None:
        for needle in (
            "quest_ci.py run",
            "playwright install --with-deps chromium",
            "--frozen-lockfile",
            "persist-credentials: false",
            "timeout-minutes: 30",
        ):
            self.assertIn(needle, self.quest_job)
        self.assertNotIn("upload-artifact", self.quest_job)

    def test_quest_job_skips_push(self) -> None:
        self.assertIn("github.event_name == 'pull_request' || github.event_name == 'workflow_dispatch'", self.quest_job)

    def test_existing_job_untouched_and_first(self) -> None:
        self.assertLess(self.text.index("\n  coqui:\n"), self.text.index("\n  quest:\n"))
        self.assertIn("bash coqui/tool/test_all.sh", self.text)


if __name__ == "__main__":
    unittest.main()
