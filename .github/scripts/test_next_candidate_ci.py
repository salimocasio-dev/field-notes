#!/usr/bin/env python3
"""Static isolation tests for the coqui-next candidate CI (#1573).

Asserts `.github/workflows/coqui-next.yml` is read-only and isolated from secrets, Pages,
artifacts, the paid-audio workflows and the Flutter site, that those other workflows do not
trigger on coqui-next, that coqui.yml's gate ignores coqui-next, and that the guardrails
workflow re-runs on label changes.

Stdlib-only Python 3.12 (`unittest`). No network, no YAML parser (plain text/regex).
"""

from __future__ import annotations

import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[1]
WORKFLOWS = REPO_ROOT / ".github" / "workflows"
GATE_SCRIPT = SCRIPT_DIR / "coqui_ci_gate.sh"


def _read(name: str) -> str:
    return (WORKFLOWS / name).read_text(encoding="utf-8")


def _strip_comments(text: str) -> str:
    """Drop full-line and trailing ` # ...` YAML comments (header comments name forbidden words)."""
    out = []
    for line in text.splitlines():
        if line.lstrip().startswith("#"):
            continue
        out.append(re.sub(r"\s+#.*$", "", line))
    return "\n".join(out)


def _git(repo: Path, *args: str) -> str:
    res = subprocess.run(
        ["git", "-C", str(repo), *args], capture_output=True, text=True, check=False
    )
    if res.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {res.stderr.strip()}")
    return res.stdout.strip()


def _write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


FORBIDDEN_TOKENS = (
    "secrets.", "secrets[", "environment:", "workflow_run", "workflow_call", "repository_dispatch",
    "workflow_dispatch", "gh workflow", "/dispatches", "deploy-pages",
    "upload-pages-artifact", "configure-pages", "upload-artifact", "coqui/BUILD",
    "build_sitio", "index.html", "prueba/", "historia/", "voz", "town-audio", "git push",
)


def forbidden_token_problems(workflow_text: str) -> list[str]:
    text = _strip_comments(workflow_text)
    return [t for t in FORBIDDEN_TOKENS if t in text]


def install_step_problems(workflow_text: str) -> list[str]:
    """The only work step: gated, in coqui-next/, pnpm install with lifecycle scripts off."""
    text = _strip_comments(workflow_text)
    for block in re.split(r"\n      - ", text):
        if "pnpm install" not in block:
            continue
        problems = []
        if not re.search(r"^\s+if: steps\.gate\.outputs\.run == 'true'\s*$", block, re.M):
            problems.append("install step is not gated on steps.gate.outputs.run")
        if not re.search(r"^\s+working-directory: coqui-next\s*$", block, re.M):
            problems.append("install step does not run in coqui-next")
        if not re.search(r"^\s+pnpm install --frozen-lockfile --ignore-scripts\s*$", block, re.M):
            problems.append("install command is not 'pnpm install --frozen-lockfile --ignore-scripts'")
        return problems
    return ["install step missing"]


class NextCandidateWorkflowTests(unittest.TestCase):
    def setUp(self) -> None:
        self.assertTrue((WORKFLOWS / "coqui-next.yml").is_file(), "coqui-next.yml missing")
        self.raw = _read("coqui-next.yml")
        self.text = _strip_comments(self.raw)

    def test_permissions_are_contents_read_only(self) -> None:
        m = re.search(r"^permissions:\n((?:[ \t]+\S.*\n)+)", self.text + "\n", re.M)
        self.assertIsNotNone(m, "top-level permissions block missing")
        entries = [ln.strip() for ln in m.group(1).splitlines() if ln.strip()]
        self.assertEqual(entries, ["contents: read"])
        self.assertEqual(len(re.findall(r"^\s*permissions:", self.text, re.M)), 1)
        for key in ("pages", "id-token", "deployments", "pull-requests", "actions: write", "contents: write"):
            self.assertNotIn(key, self.text)

    def test_no_forbidden_tokens(self) -> None:
        self.assertEqual(forbidden_token_problems(self.raw), [])

    def test_install_step_is_exact(self) -> None:
        self.assertEqual(install_step_problems(self.raw), [])

    def test_checkers_catch_mutated_workflows(self) -> None:
        raw = self.raw
        install = raw[raw.index("      - name: Install the workspace"):]
        cases = {
            "install step removed": (raw.replace(install, ""), install_step_problems),
            "--ignore-scripts removed": (raw.replace(" --ignore-scripts", ""), install_step_problems),
            "gate condition removed": (
                raw.replace("        if: steps.gate.outputs.run == 'true'\n", ""), install_step_problems),
            "secrets bracket syntax": (
                raw + "      - run: echo ${{ secrets['EXAMPLE'] }}\n", forbidden_token_problems),
            "root publication copy": (raw + "      - run: cp x ../index.html\n", forbidden_token_problems),
            "coqui/BUILD": (raw + "      - run: cat coqui/BUILD\n", forbidden_token_problems),
            "prueba path": (raw + "      - run: ls prueba/x\n", forbidden_token_problems),
        }
        for name, (mutated, checker) in cases.items():
            with self.subTest(mutation=name):
                self.assertNotEqual(mutated, raw)
                self.assertTrue(checker(mutated), f"checker accepted mutation: {name}")

    def test_checkout_is_credentialless_and_actions_are_sha_pinned(self) -> None:
        self.assertIn("persist-credentials: false", self.text)
        uses = re.findall(r"^\s*-?\s*uses:\s*(\S+)", self.text, re.M)
        self.assertTrue(uses)
        for ref in uses:
            with self.subTest(uses=ref):
                self.assertRegex(ref, r"^[\w./-]+@[0-9a-f]{40}$")


class GateBlockTests(unittest.TestCase):
    def _gate_block(self) -> str:
        text = _read("coqui-next.yml")
        m = re.search(r"id: gate\n(?:.*\n)*?        run: \|\n((?:          .*\n|\n)+)", text)
        self.assertIsNotNone(m)
        return "\n".join(ln[10:] for ln in m.group(1).splitlines())

    def _run(self, changed: str, manifest: str = "both") -> str:
        out_text, rc = self._run_full(changed, manifest)
        self.assertEqual(rc, 0)
        return out_text

    def _run_full(self, changed: str, manifest: str) -> tuple[str, int]:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            out = Path(tmp) / "out.txt"
            out.write_text("", encoding="utf-8")
            _git(repo, "init", "-q", "-b", "main")
            _git(repo, "config", "user.name", "Test Bot")
            _git(repo, "config", "user.email", "test@example.com")
            if manifest in ("both", "deleted"):
                _write(repo / "coqui-next" / "package.json", "{}\n")
            else:
                _write(repo / "README.md", "x\n")
            _git(repo, "add", "-A")
            _git(repo, "commit", "-q", "-m", "initial")
            _git(repo, "update-ref", "refs/remotes/origin/main", _git(repo, "rev-parse", "HEAD"))
            _git(repo, "checkout", "-q", "-b", "change")
            if manifest == "deleted":
                (repo / "coqui-next" / "package.json").unlink()
            if changed:
                _write(repo / changed, "x\n")
            _git(repo, "add", "-A")
            _git(repo, "commit", "-q", "-m", "change")
            env = os.environ.copy()
            env.update({"EVENT_NAME": "pull_request", "BASE_REF": "main", "GITHUB_OUTPUT": str(out)})
            proc = subprocess.run(
                ["bash", "-c", self._gate_block()], cwd=str(repo), env=env,
                capture_output=True, text=True, check=False,
            )
            return out.read_text(encoding="utf-8").strip(), proc.returncode

    def test_manifest_deleted_by_pr_fails(self) -> None:
        _out, rc = self._run_full("coqui-next/README.md", "deleted")
        self.assertNotEqual(rc, 0)

    def test_no_manifest_on_either_side_skips(self) -> None:
        out, rc = self._run_full("coqui-next/README.md", "none")
        self.assertEqual(rc, 0)
        self.assertEqual(out, "run=false")

    def test_non_ascii_path_in_coqui_next_runs(self) -> None:
        self.assertEqual(self._run("coqui-next/packages/core/ui/src/español.ts"), "run=true")

    def test_docs_only_change_skips(self) -> None:
        self.assertEqual(self._run("docs/x.md"), "run=false")


class OtherWorkflowsIsolationTests(unittest.TestCase):
    def test_paid_and_publish_workflows_do_not_trigger_on_next(self) -> None:
        for name in ("voz.yml", "town-audio.yml", "coqui-sitio.yml"):
            text = _strip_comments(_read(name))
            for trig in ("workflow_run", "workflow_call", "pull_request_target", "pull_request", "repository_dispatch"):
                with self.subTest(workflow=name, trigger=trig):
                    self.assertIsNone(re.search(rf"^\s*{trig}\s*:", text, re.M))
            with self.subTest(workflow=name, check="paths"):
                self.assertNotIn("coqui-next", text)

    def test_voz_push_paths_unchanged(self) -> None:
        text = _strip_comments(_read("voz.yml"))
        m = re.search(r"^  push:\n(?:    .*\n)*?    paths:\s*(.*)$", text, re.M)
        self.assertIsNotNone(m)
        self.assertEqual(m.group(1).strip(), '["historia/cuentos/**"]')

    def test_guardrails_rerun_on_label_changes_without_skipping(self) -> None:
        text = _strip_comments(_read("coqui-guardrails.yml"))
        m = re.search(r"^  pull_request:\n(?:    .*\n)+", text, re.M)
        self.assertIsNotNone(m)
        types = re.search(r"types:\s*\[(.*?)\]", m.group(0))
        self.assertIsNotNone(types)
        names = {t.strip() for t in types.group(1).split(",")}
        self.assertTrue({"labeled", "unlabeled", "opened", "synchronize", "reopened"} <= names)
        # No condition may skip a run on label events (a skipped run would mask a failed check).
        for cond in re.findall(r"^\s*(?:-\s*)?if:\s*(.*)$", text, re.M):
            with self.subTest(condition=cond):
                self.assertNotRegex(cond, r"github\.event|label|action")


class CoquiCiGateIgnoresNextTests(unittest.TestCase):
    def _gate_run(self, changed_path: str) -> str | None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            repo.mkdir()
            rtemp = base / "rt"
            rtemp.mkdir()
            _git(repo, "init", "-q", "-b", "main")
            _git(repo, "config", "user.name", "Test Bot")
            _git(repo, "config", "user.email", "test@example.com")
            _write(repo / "README.md", "# test\n")
            _git(repo, "add", "-A")
            _git(repo, "commit", "-q", "-m", "initial")
            _git(repo, "checkout", "-q", "-b", "change")
            _write(repo / changed_path, "x\n")
            _git(repo, "add", "-A")
            _git(repo, "commit", "-q", "-m", "change")
            gh_out = rtemp / "out.txt"
            gh_out.write_text("", encoding="utf-8")
            env = os.environ.copy()
            for k in ("EVENT_NAME", "BASE_REF", "BASE_SHA", "COQUI_FULL_SUITE", "COQUI_CHANGED_PATHS_FILE"):
                env.pop(k, None)
            env["GITHUB_OUTPUT"] = str(gh_out)
            env["GITHUB_ENV"] = str(rtemp / "env.txt")
            env["RUNNER_TEMP"] = str(rtemp)
            proc = subprocess.run(
                ["bash", str(GATE_SCRIPT), "--event", "pull_request", "--base", "main"],
                cwd=str(repo), env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            for line in gh_out.read_text(encoding="utf-8").splitlines():
                if line.startswith("run="):
                    return line.split("=", 1)[1]
            return None

    def test_coqui_next_change_does_not_run_flutter_ci(self) -> None:
        self.assertEqual(self._gate_run("coqui-next/package.json"), "false")

    def test_flutter_change_still_runs_flutter_ci(self) -> None:
        self.assertEqual(self._gate_run("coqui/foo.dart"), "true")


if __name__ == "__main__":
    unittest.main(verbosity=2)
