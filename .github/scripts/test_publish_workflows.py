#!/usr/bin/env python3
"""Unit and static validation tests for Coquí publish workflows and scripts.

Covers:
  - .github/scripts/sitio_publish_gate.py
  - .github/scripts/stage_pages_site.py
  - .github/scripts/voz_publish_pr.py
  - .github/scripts/town_audio_publish_pr.py
  - .github/workflows/coqui-sitio.yml
  - .github/workflows/voz.yml
  - .github/workflows/town-audio.yml

Stdlib-only Python 3.12 (`unittest`). Makes zero live network calls.
"""

from __future__ import annotations

import io
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[1]
sys.path.insert(0, str(SCRIPT_DIR))

import sitio_publish_gate as gate  # noqa: E402
import stage_pages_site as stage  # noqa: E402
import town_audio_publish_pr as town_pr  # noqa: E402
import voz_publish_pr as voz_pr  # noqa: E402


def _git(repo: Path, *args: str) -> str:
    res = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"git {' '.join(args)} failed (exit {res.returncode}): {res.stderr.strip()}"
        )
    return res.stdout.strip()


def _init_repo(path: Path) -> None:
    _git(path, "init", "-q", "-b", "main")
    _git(path, "config", "user.name", "Test Bot")
    _git(path, "config", "user.email", "test@example.com")


def _write_file(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _commit_all(repo: Path, message: str) -> str:
    _git(repo, "add", "-A")
    _git(repo, "commit", "-q", "-m", message)
    return _git(repo, "rev-parse", "HEAD")


class SitioPublishGateTests(unittest.TestCase):
    def _make_base_repo(self, root: Path) -> str:
        _init_repo(root)
        _write_file(root / "coqui" / ".flutter-version", "3.50.0\n")
        _write_file(root / "coqui" / "BUILD", "17\n")
        _write_file(root / "index.html", "<html>root</html>\n")
        _write_file(root / "prueba" / "index.html", "<html>redirect</html>\n")
        _write_file(root / "historia" / "datos" / "curso.json", "{}\n")
        _write_file(root / "historia" / "audio" / "ready.json", "{}\n")
        _write_file(root / "historia" / "tools" / "voz.py", "# tool\n")
        _write_file(root / "historia" / "notas" / "note.md", "# note\n")
        _write_file(root / "docs" / "readme.md", "# doc\n")
        return _commit_all(root, "initial")

    def test_publish_trigger_and_site_content_predicates(self) -> None:
        trigger_true = [
            "coqui/BUILD",
            "./coqui/BUILD",
            "index.html",
            "prueba/index.html",
            "historia/app.html",
            "historia/audio/ready.json",
            "historia/datos/curso.json",
            "historia/tools_extra.js",
            "historia/notas_extra.md",
            "content/town/es/manifest.json",
            "content/town/es/audio/hola.mp3",
            "content/check/es/a1.json",
            "content/games/cual.json",
            "content/lines/es/x.json",
            "./content/games/cual.json",
        ]
        trigger_false = [
            "content/town/README.md",
            "content/town/es/README.md",
            "content/town/es/test_es_pack.py",
            "content/town/es/verify_with_loader.dart",
            "content/games/make_games.py",
            "content/check/es/__pycache__/x.pyc",
            "content/lines/.DS_Store",
            "content/word_assets/es/a.json",
            "content/story_thumbs/a.json",
            "content/townhall/x.json",
            "content/checks/x.json",
            "content/games",
            "content/town",
            "content/other/x.json",
            "historia/tools/voz.py",
            "historia/notas/danny.md",
            "coqui/app/lib/main.dart",
            "coqui/ref/pp/a.png",
            "coqui/requests/r1.md",
            "prueba/main.dart.js",
            "app/index.html",
            "docs/readme.md",
            "AGENTS.md",
        ]
        for path in trigger_true:
            with self.subTest(predicate="trigger", path=path):
                self.assertTrue(gate.is_publish_trigger_path(path))
                self.assertTrue(gate.is_site_content_path(path))
        for path in trigger_false:
            with self.subTest(predicate="trigger", path=path):
                self.assertFalse(gate.is_publish_trigger_path(path))

        site_only_true = [
            "coqui/app/lib/main.dart",
            "coqui/packages/core/coqui_ui/lib/a.dart",
            "coqui/ref_helper.dart",
            "coqui/requests_helper.dart",
        ]
        site_false = [
            "coqui/ref/pp/a.png",
            "coqui/requests/r1.md",
            "historia/tools/voz.py",
            "historia/notas/danny.md",
            "docs/readme.md",
            "AGENTS.md",
        ]
        for path in site_only_true:
            with self.subTest(predicate="site_content", path=path):
                self.assertTrue(gate.is_site_content_path(path))
        for path in site_false:
            with self.subTest(predicate="site_content", path=path):
                self.assertFalse(gate.is_site_content_path(path))

    def test_invalid_build_or_flutter_version_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._make_base_repo(root)

            _write_file(root / "coqui" / "BUILD", "17beta\n")
            with self.assertRaises(ValueError):
                gate.read_flutter_and_build(root)

            _write_file(root / "coqui" / "BUILD", "17\n")
            _write_file(root / "coqui" / ".flutter-version", "   \n")
            with self.assertRaises(ValueError):
                gate.read_flutter_and_build(root)

    def test_non_main_or_pr_builds_artifact_only(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sha = self._make_base_repo(root)
            out_file = root / "gh_output.txt"

            decision, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/lane/coqui_ui/99",
                sha=sha,
                before_sha="",
                repository="salimocasio-dev/field-notes",
                token="tok",
                skip_api=True,
            )
            self.assertEqual(rc, 0)
            self.assertEqual(decision.flutter, "3.50.0")
            self.assertEqual(decision.build, "17")
            self.assertTrue(decision.should_build)
            self.assertFalse(decision.should_deploy)

            gate.write_github_output(str(out_file), decision)
            written = out_file.read_text(encoding="utf-8")
            self.assertIn("should_build=true\n", written)
            self.assertIn("should_deploy=false\n", written)

            pr_decision, pr_rc = gate.evaluate_gate(
                repo_root=root,
                event="pull_request",
                ref="refs/heads/main",
                sha=sha,
                before_sha="",
                repository="salimocasio-dev/field-notes",
                token="tok",
                skip_api=True,
            )
            self.assertEqual(pr_rc, 0)
            self.assertTrue(pr_decision.should_build)
            self.assertFalse(pr_decision.should_deploy)

    def test_push_noop_and_trigger_cases(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sha0 = self._make_base_repo(root)

            # 1. Non-trigger path only -> no-op
            _write_file(root / "historia" / "notas" / "note.md", "# updated\n")
            _write_file(root / "docs" / "readme.md", "# updated\n")
            sha1 = _commit_all(root, "docs and notas only")
            dec1, rc1 = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha1,
                before_sha=sha0,
                repository="salimocasio-dev/field-notes",
                token="",
                skip_api=True,
            )
            self.assertEqual(rc1, 0)
            self.assertFalse(dec1.should_build)
            self.assertFalse(dec1.should_deploy)

            # 2. Only coqui/BUILD touched with same trimmed value -> no-op
            _write_file(root / "coqui" / "BUILD", "17  \n\n")
            sha2 = _commit_all(root, "whitespace in BUILD")
            dec2, rc2 = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha2,
                before_sha=sha1,
                repository="salimocasio-dev/field-notes",
                token="",
                skip_api=True,
            )
            self.assertEqual(rc2, 0)
            self.assertFalse(dec2.should_build)
            self.assertFalse(dec2.should_deploy)

            # 3. coqui/BUILD bumped -> build and deploy (isolating push trigger logic)
            _write_file(root / "coqui" / "BUILD", "18\n")
            sha3 = _commit_all(root, "bump BUILD to 18")
            dec3, rc3 = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha3,
                before_sha=sha2,
                repository="salimocasio-dev/field-notes",
                token="",
                skip_api=True,
                require_green_main=False,
            )
            self.assertEqual(rc3, 0)
            self.assertEqual(dec3.build, "18")
            self.assertTrue(dec3.should_build)
            self.assertTrue(dec3.should_deploy)

            # 4. Runtime historia file changed -> build and deploy (isolating push trigger logic)
            _write_file(root / "historia" / "audio" / "ready.json", '{"v":2}\n')
            sha4 = _commit_all(root, "audio ready update")
            dec4, rc4 = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha4,
                before_sha=sha3,
                repository="salimocasio-dev/field-notes",
                token="",
                skip_api=True,
                require_green_main=False,
            )
            self.assertEqual(rc4, 0)
            self.assertTrue(dec4.should_build)
            self.assertTrue(dec4.should_deploy)

    def test_deployments_api_filters_legacy_github_pages_and_handles_noop(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sha0 = self._make_base_repo(root)

            def green_runs(head_sha: str, event: str = "push") -> dict[str, Any]:
                return {
                    "workflow_runs": [
                        {
                            "head_branch": "main",
                            "event": event,
                            "status": "completed",
                            "conclusion": "success",
                            "head_sha": head_sha,
                        }
                    ]
                }

            # Legacy github-pages app deployment on same SHA MUST NOT suppress first Actions deploy.
            def api_legacy_only(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    return [
                        {
                            "sha": sha0,
                            "statuses_url": "https://api.github.com/repos/o/r/deployments/1/statuses",
                            "performed_via_github_app": {"slug": "github-pages"},
                        }
                    ]
                if "/actions/workflows/coqui.yml/runs" in url:
                    return green_runs(sha0)
                raise AssertionError(f"unexpected URL: {url}")

            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha0,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_legacy_only,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_build)
            self.assertTrue(dec.should_deploy)

            # Successful github-actions deployment on same SHA suppresses deploy.
            current_green_sha = sha0

            def api_actions_success(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    return [
                        {
                            "sha": sha0,
                            "statuses_url": "https://api.github.com/repos/o/r/deployments/2/statuses",
                            "performed_via_github_app": {"slug": "github-pages"},
                        },
                        {
                            "sha": sha0,
                            "statuses_url": "https://api.github.com/repos/o/r/deployments/3/statuses",
                            "performed_via_github_app": {"slug": "github-actions"},
                        },
                    ]
                if url.startswith("https://api.github.com/repos/o/r/deployments/3/statuses"):
                    self.assertIn("per_page=1", url)
                    return [{"state": "success"}]
                if "/actions/workflows/coqui.yml/runs" in url:
                    return green_runs(current_green_sha)
                raise AssertionError(f"unexpected URL: {url}")

            dec_same, rc_same = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha0,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_actions_success,
            )
            self.assertEqual(rc_same, 0)
            self.assertFalse(dec_same.should_build)
            self.assertFalse(dec_same.should_deploy)

            # Force overrides already-deployed SHA (when main CI is green).
            dec_force, rc_force = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha0,
                before_sha="",
                repository="o/r",
                token="tok",
                force=True,
                api_get=api_actions_success,
            )
            self.assertEqual(rc_force, 0)
            self.assertTrue(dec_force.should_build)
            self.assertTrue(dec_force.should_deploy)

            # Failed newest github-actions deployment does NOT suppress retry.
            def api_actions_failed(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    return [
                        {
                            "sha": sha0,
                            "statuses_url": "https://api.github.com/repos/o/r/deployments/4/statuses",
                            "performed_via_github_app": {"slug": "github-actions"},
                        }
                    ]
                if "/actions/workflows/coqui.yml/runs" in url:
                    return green_runs(sha0)
                return [{"state": "failure"}]

            dec_fail, rc_fail = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha0,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_actions_failed,
            )
            self.assertEqual(rc_fail, 0)
            self.assertTrue(dec_fail.should_build)
            self.assertTrue(dec_fail.should_deploy)

            # workflow_dispatch with only non-site changes since deployed_sha -> no-op.
            _write_file(root / "coqui" / "requests" / "req1.md", "req\n")
            sha1 = _commit_all(root, "requests only")
            dec_dispatch_noop, rc_dispatch_noop = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha1,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_actions_success,
            )
            self.assertEqual(rc_dispatch_noop, 0)
            self.assertFalse(dec_dispatch_noop.should_build)
            self.assertFalse(dec_dispatch_noop.should_deploy)

            # workflow_dispatch with coqui/ app change since deployed_sha -> build & deploy (when green on sha2).
            _write_file(root / "coqui" / "app" / "lib" / "main.dart", "void main() {}\n")
            sha2 = _commit_all(root, "app dart change")
            current_green_sha = sha2
            dec_dispatch_go, rc_dispatch_go = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha2,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_actions_success,
            )
            self.assertEqual(rc_dispatch_go, 0)
            self.assertTrue(dec_dispatch_go.should_build)
            self.assertTrue(dec_dispatch_go.should_deploy)

    def test_deployments_api_error_warns_and_continues(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sha = self._make_base_repo(root)
            stderr_buf = io.StringIO()

            def api_deployments_boom(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    raise urllib.error.URLError("temporary network error")
                if "/actions/workflows/coqui.yml/runs" in url:
                    return {
                        "workflow_runs": [
                            {
                                "head_branch": "main",
                                "event": "push",
                                "status": "completed",
                                "conclusion": "success",
                                "head_sha": sha,
                            }
                        ]
                    }
                raise AssertionError(f"unexpected URL: {url}")

            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_deployments_boom,
                stderr=stderr_buf,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_build)
            self.assertTrue(dec.should_deploy)
            self.assertIn("warning", stderr_buf.getvalue().lower())

    def test_is_coqui_main_ci_path_predicate(self) -> None:
        for p in (
            "coqui",
            "coqui/BUILD",
            "coqui/app/lib/main.dart",
            ".github/workflows/coqui.yml",
            ".github/scripts/coqui_ci_gate.sh",
            "./coqui/pubspec.yaml",
        ):
            with self.subTest(expected=True, path=p):
                self.assertTrue(gate.is_coqui_main_ci_path(p))

        for p in (
            "historia/audio/ready.json",
            "index.html",
            "prueba/index.html",
            "docs/readme.md",
            ".github/workflows/coqui-sitio.yml",
            "coqui_other/foo.dart",
        ):
            with self.subTest(expected=False, path=p):
                self.assertFalse(gate.is_coqui_main_ci_path(p))

    def test_parse_args_require_green_main_default_and_overrides(self) -> None:
        old_req = os.environ.pop("REQUIRE_GREEN_MAIN", None)
        old_to = os.environ.pop("WAIT_MAIN_CI_TIMEOUT_SECONDS", None)
        old_poll = os.environ.pop("WAIT_MAIN_CI_POLL_SECONDS", None)
        try:
            defaults = gate.parse_args([])
            self.assertTrue(defaults.require_green_main)
            self.assertIsNone(defaults.wait_ci_timeout)
            self.assertEqual(defaults.wait_ci_interval, gate.DEFAULT_WAIT_POLL_SECONDS)

            self.assertFalse(gate.parse_args(["--no-require-green-main"]).require_green_main)
            self.assertTrue(gate.parse_args(["--require-green-main"]).require_green_main)
            self.assertEqual(gate.parse_args(["--wait-ci-timeout", "90"]).wait_ci_timeout, 90.0)
            self.assertEqual(gate.parse_args(["--wait-ci-interval", "5"]).wait_ci_interval, 5.0)

            for falsy in ("0", "false", "FALSE", "no", "off"):
                os.environ["REQUIRE_GREEN_MAIN"] = falsy
                self.assertFalse(gate.parse_args([]).require_green_main)
                self.assertTrue(gate.parse_args(["--require-green-main"]).require_green_main)

            os.environ["REQUIRE_GREEN_MAIN"] = "1"
            os.environ["WAIT_MAIN_CI_TIMEOUT_SECONDS"] = "600"
            os.environ["WAIT_MAIN_CI_POLL_SECONDS"] = "15"
            parsed = gate.parse_args([])
            self.assertTrue(parsed.require_green_main)
            self.assertEqual(parsed.wait_ci_timeout, 600.0)
            self.assertEqual(parsed.wait_ci_interval, 15.0)
            self.assertFalse(gate.parse_args(["--no-require-green-main"]).require_green_main)
        finally:
            for k, old in (
                ("REQUIRE_GREEN_MAIN", old_req),
                ("WAIT_MAIN_CI_TIMEOUT_SECONDS", old_to),
                ("WAIT_MAIN_CI_POLL_SECONDS", old_poll),
            ):
                if old is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = old

    def test_green_main_ci_gate_passes_and_refuses_correctly(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sha0 = self._make_base_repo(root)

            # Explicit disable returns True without API calls
            ok_off, msg_off = gate.check_main_ci_green(
                "o/r", sha0, "tok", require_green_main=False
            )
            self.assertTrue(ok_off)
            self.assertIn("disabled", msg_off)

            # Passes on green push or workflow_dispatch on exact sha (default require_green_main=True)
            for ev in ("push", "workflow_dispatch"):
                with self.subTest(pass_event=ev):
                    def api_green(url: str, _token: str, event_name: str = ev) -> Any:
                        self.assertIn(
                            "/repos/o/r/actions/workflows/coqui.yml/runs?branch=main&per_page=20",
                            url,
                        )
                        return {
                            "workflow_runs": [
                                {
                                    "head_branch": "main",
                                    "event": event_name,
                                    "status": "completed",
                                    "conclusion": "success",
                                    "head_sha": sha0,
                                }
                            ]
                        }

                    dec_ok, rc_ok = gate.evaluate_gate(
                        repo_root=root,
                        event="workflow_dispatch",
                        ref="refs/heads/main",
                        sha=sha0,
                        before_sha="",
                        repository="o/r",
                        token="tok",
                        skip_api=True,
                        api_get=api_green,
                    )
                    self.assertEqual(rc_ok, 0)
                    self.assertTrue(dec_ok.should_build)
                    self.assertTrue(dec_ok.should_deploy)

            # Passes when latest green run is an ancestor and only non-coqui files changed since
            _write_file(root / "historia" / "audio" / "ready.json", '{"v": 2}\n')
            _write_file(root / "index.html", "<html>updated</html>\n")
            sha_non_coqui = _commit_all(root, "historia audio and index.html")

            def api_green_on_sha0(_url: str, _token: str) -> Any:
                return {
                    "workflow_runs": [
                        {
                            "head_branch": "main",
                            "event": "push",
                            "status": "completed",
                            "conclusion": "success",
                            "head_sha": sha0,
                        }
                    ]
                }

            dec_anc, rc_anc = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha_non_coqui,
                before_sha=sha0,
                repository="o/r",
                token="tok",
                skip_api=True,
                api_get=api_green_on_sha0,
            )
            self.assertEqual(rc_anc, 0)
            self.assertTrue(dec_anc.should_build)
            self.assertTrue(dec_anc.should_deploy)

            # Refuses immediately when wait_timeout_seconds=0 and coqui/BUILD changed since last green ancestor run
            _write_file(root / "coqui" / "BUILD", "18\n")
            sha_build = _commit_all(root, "bump coqui/BUILD")
            stderr_build = io.StringIO()
            dec_build, rc_build = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha_build,
                before_sha=sha_non_coqui,
                repository="o/r",
                token="tok",
                skip_api=True,
                wait_timeout_seconds=0.0,
                api_get=api_green_on_sha0,
                stderr=stderr_build,
            )
            self.assertEqual(rc_build, 1)
            self.assertFalse(dec_build.should_build)
            self.assertFalse(dec_build.should_deploy)
            self.assertIn("coqui/BUILD", dec_build.reason)

            # Refuses when coqui/app/... changed since last green ancestor run
            _write_file(root / "coqui" / "app" / "lib" / "main.dart", "void main() {}\n")
            sha_app = _commit_all(root, "change coqui/app")
            stderr_app = io.StringIO()
            dec_app, rc_app = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha_app,
                before_sha="",
                repository="o/r",
                token="tok",
                skip_api=True,
                api_get=api_green_on_sha0,
                stderr=stderr_app,
            )
            self.assertEqual(rc_app, 1)
            self.assertFalse(dec_app.should_build)
            self.assertFalse(dec_app.should_deploy)
            self.assertIn("coqui/app/lib/main.dart", dec_app.reason)

            # Refuses on red, pending (in_progress, queued), cancelled, empty, PR-only, missing token, API error
            refusal_cases: list[tuple[str, Any, str]] = [
                (
                    "failure",
                    lambda _u, _t: {
                        "workflow_runs": [
                            {
                                "head_branch": "main",
                                "event": "push",
                                "status": "completed",
                                "conclusion": "failure",
                                "head_sha": sha_app,
                            }
                        ]
                    },
                    "not green",
                ),
                (
                    "in_progress",
                    lambda _u, _t: {
                        "workflow_runs": [
                            {
                                "head_branch": "main",
                                "event": "push",
                                "status": "in_progress",
                                "conclusion": None,
                                "head_sha": sha_app,
                            }
                        ]
                    },
                    "pending",
                ),
                (
                    "queued",
                    lambda _u, _t: {
                        "workflow_runs": [
                            {
                                "head_branch": "main",
                                "event": "workflow_dispatch",
                                "status": "queued",
                                "conclusion": None,
                                "head_sha": sha_app,
                            }
                        ]
                    },
                    "pending",
                ),
                (
                    "cancelled",
                    lambda _u, _t: {
                        "workflow_runs": [
                            {
                                "head_branch": "main",
                                "event": "push",
                                "status": "completed",
                                "conclusion": "cancelled",
                                "head_sha": sha_app,
                            }
                        ]
                    },
                    "not green",
                ),
                (
                    "empty_runs",
                    lambda _u, _t: {"workflow_runs": []},
                    "no full 'coqui' workflow runs",
                ),
                (
                    "pr_only_runs",
                    lambda _u, _t: {
                        "workflow_runs": [
                            {
                                "head_branch": "main",
                                "event": "pull_request",
                                "status": "completed",
                                "conclusion": "success",
                                "head_sha": sha_app,
                            }
                        ]
                    },
                    "no full 'coqui' workflow runs",
                ),
                (
                    "api_error",
                    lambda _u, _t: (_ for _ in ()).throw(urllib.error.URLError("offline")),
                    "failed to query",
                ),
                (
                    "malformed_payload",
                    lambda _u, _t: {"unexpected": True},
                    "unexpected workflow runs payload",
                ),
            ]

            for label, fake_api, expected_substr in refusal_cases:
                with self.subTest(refusal=label):
                    err_buf = io.StringIO()
                    dec_bad, rc_bad = gate.evaluate_gate(
                        repo_root=root,
                        event="workflow_dispatch",
                        ref="refs/heads/main",
                        sha=sha_app,
                        before_sha="",
                        repository="o/r",
                        token="tok",
                        force=True,  # force=True MUST NOT bypass green-main check!
                        skip_api=True,
                        api_get=fake_api,
                        stderr=err_buf,
                    )
                    self.assertEqual(rc_bad, 1)
                    self.assertFalse(dec_bad.should_build)
                    self.assertFalse(dec_bad.should_deploy)
                    self.assertIn(expected_substr, dec_bad.reason)
                    self.assertIn("ERROR:", err_buf.getvalue())

            # Refuses when token is missing (even with force=True)
            err_tok = io.StringIO()
            dec_tok, rc_tok = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha_app,
                before_sha="",
                repository="o/r",
                token="",
                force=True,
                skip_api=True,
                stderr=err_tok,
            )
            self.assertEqual(rc_tok, 1)
            self.assertFalse(dec_tok.should_build)
            self.assertFalse(dec_tok.should_deploy)
            self.assertIn("GITHUB_TOKEN", dec_tok.reason)

    def test_green_main_bounded_wait_and_polling(self) -> None:
        def make_run(
            head_sha: str,
            *,
            status: str = "completed",
            conclusion: str | None = "success",
            event: str = "push",
        ) -> dict[str, Any]:
            return {
                "head_branch": "main",
                "event": event,
                "status": status,
                "conclusion": conclusion,
                "head_sha": head_sha,
            }

        def make_clock() -> tuple[list[float], Any, Any]:
            now = [0.0]
            sleeps: list[float] = []

            def fake_monotonic() -> float:
                return now[0]

            def fake_sleep(dt: float) -> None:
                sleeps.append(dt)
                now[0] += dt

            return sleeps, fake_sleep, fake_monotonic

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sha0 = self._make_base_repo(root)
            _write_file(root / "coqui" / "BUILD", "18\n")
            sha1 = _commit_all(root, "bump BUILD to 18")
            _write_file(root / "coqui" / "BUILD", "19\n")
            sha2 = _commit_all(root, "bump BUILD to 19")

            # 1. Push waiting: pending -> pending -> success => PASS with exact sleeps
            sleeps, fake_sleep, fake_monotonic = make_clock()
            responses = iter(
                [
                    {"workflow_runs": [make_run(sha1, status="queued", conclusion=None)]},
                    {"workflow_runs": [make_run(sha1, status="in_progress", conclusion=None)]},
                    {"workflow_runs": [make_run(sha1, status="completed", conclusion="success")]},
                ]
            )
            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha1,
                before_sha=sha0,
                repository="o/r",
                token="tok",
                skip_api=True,
                poll_interval_seconds=30.0,
                api_get=lambda _u, _t: next(responses),
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_build)
            self.assertTrue(dec.should_deploy)
            self.assertEqual(sleeps, [30.0, 30.0])
            self.assertIn("waiting for full 'coqui' CI on main", err_buf.getvalue())

            # 2. Push registration race: ancestor green (coqui/BUILD changed) -> pending -> success => PASS
            sleeps, fake_sleep, fake_monotonic = make_clock()
            race_responses = iter(
                [
                    {"workflow_runs": [make_run(sha0, status="completed", conclusion="success")]},
                    {"workflow_runs": [make_run(sha1, status="in_progress", conclusion=None)]},
                    {"workflow_runs": [make_run(sha1, status="completed", conclusion="success")]},
                ]
            )
            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha1,
                before_sha=sha0,
                repository="o/r",
                token="tok",
                skip_api=True,
                poll_interval_seconds=25.0,
                registration_grace_seconds=120.0,
                api_get=lambda _u, _t: next(race_responses),
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_build)
            self.assertTrue(dec.should_deploy)
            self.assertEqual(sleeps, [25.0, 25.0])
            self.assertIn("awaiting_registration", err_buf.getvalue())

            # 3. Push registration race timeout beyond registration_grace_seconds => REFUSE (exit 1)
            sleeps, fake_sleep, fake_monotonic = make_clock()
            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha1,
                before_sha=sha0,
                repository="o/r",
                token="tok",
                skip_api=True,
                poll_interval_seconds=50.0,
                registration_grace_seconds=120.0,
                api_get=lambda _u, _t: {
                    "workflow_runs": [make_run(sha0, status="completed", conclusion="success")]
                },
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 1)
            self.assertFalse(dec.should_build)
            self.assertFalse(dec.should_deploy)
            self.assertEqual(sleeps, [50.0, 50.0, 20.0])
            self.assertIn("timed out", err_buf.getvalue())
            self.assertIn("coqui/BUILD", dec.reason)

            # 4. Push pending -> failure => REFUSE IMMEDIATELY (no further polling after failure)
            sleeps, fake_sleep, fake_monotonic = make_clock()
            poll_count = [0]
            fail_seq = [
                {"workflow_runs": [make_run(sha1, status="in_progress", conclusion=None)]},
                {"workflow_runs": [make_run(sha1, status="completed", conclusion="failure")]},
                {"workflow_runs": [make_run(sha1, status="completed", conclusion="success")]},
            ]

            def api_fail_seq(_u: str, _t: str) -> Any:
                idx = poll_count[0]
                poll_count[0] += 1
                return fail_seq[idx]

            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha1,
                before_sha=sha0,
                repository="o/r",
                token="tok",
                skip_api=True,
                poll_interval_seconds=30.0,
                api_get=api_fail_seq,
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 1)
            self.assertFalse(dec.should_build)
            self.assertFalse(dec.should_deploy)
            self.assertEqual(poll_count[0], 2)
            self.assertEqual(sleeps, [30.0])
            self.assertIn("not green", dec.reason)

            # 5. Push pending until wait_timeout_seconds expires => REFUSE (exit 1, "timed out" in stderr)
            sleeps, fake_sleep, fake_monotonic = make_clock()
            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="push",
                ref="refs/heads/main",
                sha=sha1,
                before_sha=sha0,
                repository="o/r",
                token="tok",
                skip_api=True,
                wait_timeout_seconds=75.0,
                poll_interval_seconds=30.0,
                api_get=lambda _u, _t: {
                    "workflow_runs": [make_run(sha1, status="in_progress", conclusion=None)]
                },
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 1)
            self.assertFalse(dec.should_build)
            self.assertFalse(dec.should_deploy)
            self.assertEqual(sleeps, [30.0, 30.0, 15.0])
            self.assertIn("timed out", err_buf.getvalue())

            # 6. workflow_dispatch on pending main fails fast (0 sleeps, exit 1) by default
            sleeps, fake_sleep, fake_monotonic = make_clock()
            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha1,
                before_sha="",
                repository="o/r",
                token="tok",
                skip_api=True,
                api_get=lambda _u, _t: {
                    "workflow_runs": [make_run(sha1, status="in_progress", conclusion=None)]
                },
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 1)
            self.assertFalse(dec.should_build)
            self.assertFalse(dec.should_deploy)
            self.assertEqual(sleeps, [])
            self.assertIn("pending", dec.reason)

            # 7. A newer commit (sha2) pending on main no longer blocks earlier green sha1
            sleeps, fake_sleep, fake_monotonic = make_clock()
            err_buf = io.StringIO()
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha1,
                before_sha="",
                repository="o/r",
                token="tok",
                skip_api=True,
                api_get=lambda _u, _t: {
                    "workflow_runs": [
                        make_run(sha2, status="in_progress", conclusion=None),
                        make_run(sha1, status="completed", conclusion="success"),
                    ]
                },
                sleep_fn=fake_sleep,
                monotonic_fn=fake_monotonic,
                stderr=err_buf,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_build)
            self.assertTrue(dec.should_deploy)
            self.assertEqual(sleeps, [])

    def _ci_fixture(self, root: Path) -> dict[str, str]:
        sha0 = self._make_base_repo(root)
        _write_file(root / "coqui" / "BUILD", "18\n")
        sha1 = _commit_all(root, "bump BUILD to 18")
        _write_file(root / "coqui" / "BUILD", "19\n")
        sha2 = _commit_all(root, "bump BUILD to 19")
        _write_file(root / "index.html", "<html>no CI change</html>\n")
        sha3 = _commit_all(root, "index.html only")
        return {"sha0": sha0, "sha1": sha1, "sha2": sha2, "sha3": sha3}

    @staticmethod
    def _run(
        head_sha: str,
        status: str = "completed",
        conclusion: str | None = "success",
    ) -> dict[str, Any]:
        return {
            "head_branch": "main",
            "event": "push",
            "status": status,
            "conclusion": conclusion,
            "head_sha": head_sha,
        }

    def _dispatch(
        self,
        root: Path,
        sha: str,
        api_get: Any,
        *,
        wait: float = 0.0,
        poll: float = 30.0,
        sleeps: list[float] | None = None,
    ) -> tuple[Any, int]:
        now = [0.0]
        sl = sleeps if sleeps is not None else []

        def fake_sleep(dt: float) -> None:
            sl.append(dt)
            now[0] += dt

        return gate.evaluate_gate(
            repo_root=root,
            event="workflow_dispatch",
            ref="refs/heads/main",
            sha=sha,
            before_sha="",
            repository="o/r",
            token="tok",
            skip_api=True,
            wait_timeout_seconds=wait,
            poll_interval_seconds=poll,
            api_get=api_get,
            sleep_fn=fake_sleep,
            monotonic_fn=lambda: now[0],
            stderr=io.StringIO(),
        )

    def test_green_main_gates_on_the_commits_own_run(self) -> None:
        run = self._run
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sh = self._ci_fixture(root)
            sha1, sha2, sha3 = sh["sha1"], sh["sha2"], sh["sha3"]

            # Newer sha2 red, sha1 green: sha1 passes.
            dec, rc = self._dispatch(
                root,
                sha1,
                lambda _u, _t: {
                    "workflow_runs": [
                        run(sha2, conclusion="failure"),
                        run(sha1),
                    ]
                },
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_deploy)

            # sha1 red, newer sha2 green: sha1 refuses.
            dec, rc = self._dispatch(
                root,
                sha1,
                lambda _u, _t: {
                    "workflow_runs": [
                        run(sha2),
                        run(sha1, conclusion="failure"),
                    ]
                },
            )
            self.assertEqual(rc, 1)
            self.assertFalse(dec.should_deploy)
            self.assertIn("not green", dec.reason)

            # Newest run for the same sha decides (a re-run that is green after a red one).
            dec, rc = self._dispatch(
                root,
                sha1,
                lambda _u, _t: {
                    "workflow_runs": [run(sha1), run(sha1, conclusion="failure")]
                },
            )
            self.assertEqual(rc, 0)

            # No CI changes (sha3 touched index.html): nearest ancestor run (sha2) pending, waits, passes.
            seq = iter(
                [
                    {"workflow_runs": [run(sha2, "queued", None), run(sha1)]},
                    {"workflow_runs": [run(sha2, "in_progress", None), run(sha1)]},
                    {"workflow_runs": [run(sha2), run(sha1)]},
                ]
            )
            sleeps: list[float] = []
            dec, rc = self._dispatch(
                root,
                sha3,
                lambda _u, _t: next(seq),
                wait=300.0,
                poll=30.0,
                sleeps=sleeps,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_deploy)
            self.assertEqual(sleeps, [30.0, 30.0])

            # Same, but the ancestor run is red: refuses, "not green".
            dec, rc = self._dispatch(
                root,
                sha3,
                lambda _u, _t: {"workflow_runs": [run(sha2, conclusion="failure")]},
            )
            self.assertEqual(rc, 1)
            self.assertIn("not green", dec.reason)

            # Red ancestor (sha1) plus CI paths changed (sha2 bumped coqui/BUILD): the commit's own run
            # is about to appear, so wait, then pass when its own green run shows up.
            seq2 = iter(
                [
                    {"workflow_runs": [run(sha1, conclusion="failure")]},
                    {"workflow_runs": [run(sha1, conclusion="failure")]},
                    {"workflow_runs": [run(sha2), run(sha1, conclusion="failure")]},
                ]
            )
            out, msg = gate._evaluate_main_ci_once(
                "o/r",
                sha2,
                "tok",
                repo_root=root,
                api_get=lambda _u, _t: {
                    "workflow_runs": [run(sha1, conclusion="failure")]
                },
            )
            self.assertEqual(out, "awaiting_registration")
            self.assertIn("Coquí CI paths changed since", msg)
            sleeps = []
            dec, rc = self._dispatch(
                root,
                sha2,
                lambda _u, _t: next(seq2),
                wait=300.0,
                poll=30.0,
                sleeps=sleeps,
            )
            self.assertEqual(rc, 0)
            self.assertEqual(sleeps, [30.0, 30.0])

            # No covering run at all (only an unknown commit): refuses.
            out, msg = gate._evaluate_main_ci_once(
                "o/r",
                sha3,
                "tok",
                repo_root=root,
                api_get=lambda _u, _t: {"workflow_runs": [run("f" * 40)]},
            )
            self.assertEqual(out, "fail")
            self.assertIn("does not cover", msg)

            # A run only on a newer commit does not cover an older one.
            out, msg = gate._evaluate_main_ci_once(
                "o/r",
                sha1,
                "tok",
                repo_root=root,
                api_get=lambda _u, _t: {"workflow_runs": [run(sha3)]},
            )
            self.assertEqual(out, "fail")
            self.assertIn("does not cover", msg)

            # Without repo_root a commit with no run of its own refuses.
            out, _ = gate._evaluate_main_ci_once(
                "o/r", sha3, "tok", api_get=lambda _u, _t: {"workflow_runs": [run(sha2)]}
            )
            self.assertEqual(out, "fail")

    def test_rollback_guard_uses_last_successful_deployment(self) -> None:
        run = self._run
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sh = self._ci_fixture(root)
            sha1, sha2, sha3 = sh["sha1"], sh["sha2"], sh["sha3"]

            def deployment(n: int, sha: str, app: str = "github-actions") -> dict[str, Any]:
                return {
                    "sha": sha,
                    "statuses_url": f"https://api.github.com/repos/o/r/deployments/{n}/statuses",
                    "performed_via_github_app": {"slug": app},
                }

            # Newest deployment (10, on sha3) failed; the one before it (9, on sha2) succeeded.
            states = {"10": "failure", "9": "success"}

            def api(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    self.assertIn("per_page=30", url)
                    return [deployment(10, sha3), deployment(9, sha2)]
                m = re.search(r"/deployments/(\d+)/statuses", url)
                if m:
                    self.assertIn("per_page=1", url)
                    return [{"state": states[m.group(1)]}]
                if "/actions/workflows/coqui.yml/runs" in url:
                    return {"workflow_runs": [run(sha3), run(sha2), run(sha1)]}
                raise AssertionError(f"unexpected URL: {url}")

            self.assertEqual(gate.find_latest_actions_pages_deployment_sha("o/r", "tok", api_get=api), sha2)

            # (a) Re-running older sha1 must not overwrite the live sha2.
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha1,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api,
                stderr=io.StringIO(),
            )
            self.assertEqual(rc, 0)
            self.assertFalse(dec.should_build)
            self.assertFalse(dec.should_deploy)
            self.assertIn("is older than deployed commit", dec.reason)

            # (b) Retrying the failed newer sha3 (own CI green) builds and deploys.
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha3,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api,
                stderr=io.StringIO(),
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_build)
            self.assertTrue(dec.should_deploy)

            # (c) Only failed (or non-success, or malformed) deployments -> None.
            def api_failed(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    return [
                        deployment(10, sha3),
                        deployment(9, sha2),
                        deployment(8, sha1),
                        {"sha": sha1, "performed_via_github_app": {"slug": "github-actions"}},
                        deployment(7, sha1, app="github-pages"),
                    ]
                m = re.search(r"/deployments/(\d+)/statuses", url)
                state = {"10": "failure", "9": "error", "8": "in_progress"}.get(m.group(1), "success")
                return [] if m.group(1) == "8" else [{"state": state}]

            self.assertIsNone(gate.find_latest_actions_pages_deployment_sha("o/r", "tok", api_get=api_failed))

    def test_anti_rollback_refuses_older_than_deployed_commit(self) -> None:
        run = self._run
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sh = self._ci_fixture(root)
            sha1, sha2 = sh["sha1"], sh["sha2"]

            def api(url: str, _token: str) -> Any:
                if "/deployments?" in url:
                    return [
                        {
                            "sha": sha2,
                            "statuses_url": "https://api.github.com/repos/o/r/deployments/9/statuses",
                            "performed_via_github_app": {"slug": "github-actions"},
                        }
                    ]
                if "/deployments/9/statuses" in url:
                    return [{"state": "success"}]
                if "/actions/workflows/coqui.yml/runs" in url:
                    return {"workflow_runs": [run(sha2), run(sha1)]}
                raise AssertionError(f"unexpected URL: {url}")

            for event in ("push", "workflow_dispatch"):
                with self.subTest(event=event):
                    dec, rc = gate.evaluate_gate(
                        repo_root=root,
                        event=event,
                        ref="refs/heads/main",
                        sha=sha1,
                        before_sha=sh["sha0"],
                        repository="o/r",
                        token="tok",
                        api_get=api,
                        stderr=io.StringIO(),
                    )
                    self.assertEqual(rc, 0)
                    self.assertFalse(dec.should_build)
                    self.assertFalse(dec.should_deploy)
                    self.assertIn("is older than deployed commit", dec.reason)
                    self.assertIn(sha1[:12], dec.reason)
                    self.assertIn(sha2[:12], dec.reason)

            # A newer commit than the deployed one still goes on to the CI check.
            def api_deployed_sha1(url: str, token: str) -> Any:
                if "/deployments?" in url:
                    return [
                        {
                            "sha": sha1,
                            "statuses_url": "https://api.github.com/repos/o/r/deployments/9/statuses",
                            "performed_via_github_app": {"slug": "github-actions"},
                        }
                    ]
                return api(url, token)

            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha2,
                before_sha="",
                repository="o/r",
                token="tok",
                api_get=api_deployed_sha1,
                stderr=io.StringIO(),
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_deploy)

            # With force the rollback check is skipped and the CI check decides.
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha1,
                before_sha="",
                repository="o/r",
                token="tok",
                force=True,
                api_get=lambda _u, _t: {"workflow_runs": [run(sha1, conclusion="failure")]},
                stderr=io.StringIO(),
            )
            self.assertEqual(rc, 1)
            self.assertIn("not green", dec.reason)
            dec, rc = gate.evaluate_gate(
                repo_root=root,
                event="workflow_dispatch",
                ref="refs/heads/main",
                sha=sha1,
                before_sha="",
                repository="o/r",
                token="tok",
                force=True,
                api_get=lambda _u, _t: {"workflow_runs": [run(sha1)]},
                stderr=io.StringIO(),
            )
            self.assertEqual(rc, 0)
            self.assertTrue(dec.should_deploy)


class StagePagesSiteTests(unittest.TestCase):
    def _populate_fixture(self, root: Path, app_dir: Path) -> None:
        _write_file(root / "index.html", "<!doctype html>root")
        _write_file(root / "historia" / "app.html", "<html>historia</html>")
        _write_file(root / "historia" / "datos" / "curso.json", '{"lecciones":[]}')
        _write_file(root / "historia" / "audio" / "ready.json", '{"hechos":{}}')
        _write_file(root / "historia" / "audio" / ".DS_Store", "junk")
        _write_file(root / "historia" / "escenas" / "__pycache__" / "x.pyc", "pyc")
        _write_file(root / "historia" / "tools" / "voz.py", "# excluded")
        _write_file(root / "historia" / "notas" / "secret.md", "# excluded")
        _write_file(root / "prueba" / "index.html", "<meta http-equiv='refresh'>")
        _write_file(root / "prueba" / "main.dart.js", "stale-16mb-binary")

        _write_file(app_dir / "index.html", "<html>app</html>")
        _write_file(app_dir / "main.dart.js", "console.log('build 17');")
        _write_file(app_dir / "canvaskit" / "canvaskit.js", "// ck")

    def test_stage_filters_verifies_and_hashes_deterministically(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            gh_out = base / "gh_output.txt"
            self._populate_fixture(repo, app_dir)

            sha1, count1 = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False
            )
            self.assertGreaterEqual(count1, 7)
            self.assertEqual(len(sha1), 64)

            # Included files
            self.assertTrue((out_dir / "index.html").is_file())
            self.assertTrue((out_dir / "app" / "index.html").is_file())
            self.assertTrue((out_dir / "app" / "main.dart.js").is_file())
            self.assertTrue((out_dir / "historia" / "datos" / "curso.json").is_file())
            self.assertTrue((out_dir / "historia" / "audio" / "ready.json").is_file())
            self.assertTrue((out_dir / "prueba" / "index.html").is_file())

            # Excluded files/dirs
            self.assertFalse((out_dir / "historia" / "tools").exists())
            self.assertFalse((out_dir / "historia" / "notas").exists())
            self.assertFalse((out_dir / "historia" / "audio" / ".DS_Store").exists())
            self.assertFalse((out_dir / "historia" / "escenas" / "__pycache__").exists())
            self.assertFalse((out_dir / "prueba" / "main.dart.js").exists())

            # Refuses to overwrite non-empty out without --clean
            with self.assertRaises(ValueError):
                stage.stage_site(
                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False
                )

            # Succeeds with --clean and produces identical deterministic digest
            sha2, count2 = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
            )
            self.assertEqual(sha1, sha2)
            self.assertEqual(count1, count2)

            stage.write_github_output(str(gh_out), sha2, count2)
            out_text = gh_out.read_text(encoding="utf-8")
            self.assertIn(f"site_sha256={sha2}\n", out_text)
            self.assertIn(f"file_count={count2}\n", out_text)

            # Modifying a staged source file changes the digest
            _write_file(app_dir / "main.dart.js", "console.log('build 18');")
            sha3, _ = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
            )
            self.assertNotEqual(sha1, sha3)

    def test_stage_missing_required_file_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            self._populate_fixture(repo, app_dir)
            (repo / "historia" / "audio" / "ready.json").unlink()

            with self.assertRaises(ValueError) as ctx:
                stage.stage_site(
                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                )
            self.assertIn("historia/audio/ready.json", str(ctx.exception))

    def test_stage_rejects_out_nested_inside_app_or_historia(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            self._populate_fixture(repo, app_dir)

            for bad_out in (
                app_dir / "nested_out",
                repo / "historia" / "nested_out",
                repo,
                app_dir,
                repo / "historia",
            ):
                with self.subTest(bad_out=str(bad_out)):
                    with self.assertRaises(ValueError) as ctx:
                        stage.stage_site(
                            repo_root=repo,
                            app_dir=app_dir,
                            out_dir=bad_out,
                            clean=True,
                        )
                    self.assertIn("overlaps", str(ctx.exception))

    def test_stage_refuses_symlinks_in_app_or_runtime_historia_but_ignores_excluded(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            outside = base / "outside.txt"
            _write_file(outside, "sensitive")
            self._populate_fixture(repo, app_dir)

            # Symlinks inside excluded historia/tools/ and historia/notas/ are ignored.
            (repo / "historia" / "tools" / "link.txt").symlink_to(outside)
            (repo / "historia" / "notas" / "link.txt").symlink_to(outside)
            sha, count = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
            )
            self.assertEqual(len(sha), 64)
            self.assertGreaterEqual(count, 7)

            # Symlink inside app_dir is refused.
            app_link = app_dir / "leak.txt"
            app_link.symlink_to(outside)
            with self.assertRaises(ValueError) as ctx_app:
                stage.stage_site(
                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                )
            self.assertIn("symlink", str(ctx_app.exception).lower())
            app_link.unlink()

            # Symlink inside runtime historia/ is refused.
            his_link = repo / "historia" / "audio" / "leak.mp3"
            his_link.symlink_to(outside)
            with self.assertRaises(ValueError) as ctx_his:
                stage.stage_site(
                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                )
            self.assertIn("symlink", str(ctx_his.exception).lower())
            his_link.unlink()

            # Symlinked directory inside runtime historia/ is also refused.
            outside_dir = base / "outside_dir"
            outside_dir.mkdir()
            his_dir_link = repo / "historia" / "linked_dir"
            his_dir_link.symlink_to(outside_dir)
            with self.assertRaises(ValueError) as ctx_dir:
                stage.stage_site(
                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                )
            self.assertIn("symlink", str(ctx_dir.exception).lower())

    def test_stage_stages_content_town_and_excludes_non_runtime_helpers(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            self._populate_fixture(repo, app_dir)

            town = repo / "content" / "town"
            for lang in ("es", "fr", "ar"):
                _write_file(town / lang / "manifest.json", f'{{"lang":"{lang}"}}\n')
                _write_file(town / lang / "rooms" / "home_living.json", "{}\n")
                _write_file(town / lang / f"test_{lang}_pack.py", "# test\n")
                _write_file(town / lang / "verify_with_loader.dart", "// dev tool\n")
            _write_file(town / "es" / "audio" / "hola.mp3", "mp3")
            _write_file(town / "README.md", "# town\n")
            _write_file(town / "es" / "README.md", "# es\n")
            _write_file(town / "es" / "__pycache__" / "x.pyc", "pyc")
            _write_file(town / ".DS_Store", "junk")

            sha, count = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False
            )
            self.assertEqual(len(sha), 64)
            self.assertGreaterEqual(count, 14)

            for lang in ("es", "fr", "ar"):
                self.assertTrue((out_dir / "content" / "town" / lang / "manifest.json").is_file())
                self.assertTrue((out_dir / "content" / "town" / lang / "rooms" / "home_living.json").is_file())
                self.assertFalse((out_dir / "content" / "town" / lang / f"test_{lang}_pack.py").exists())
                self.assertFalse((out_dir / "content" / "town" / lang / "verify_with_loader.dart").exists())
            self.assertTrue((out_dir / "content" / "town" / "es" / "audio" / "hola.mp3").is_file())
            self.assertFalse((out_dir / "content" / "town" / "README.md").exists())
            self.assertFalse((out_dir / "content" / "town" / "es" / "README.md").exists())
            self.assertFalse((out_dir / "content" / "town" / "es" / "__pycache__").exists())
            self.assertFalse((out_dir / "content" / "town" / ".DS_Store").exists())

            for bad_out in (
                repo / "content",
                town,
                town / "nested_out",
            ):
                with self.subTest(bad_out=str(bad_out)):
                    with self.assertRaises(ValueError) as ctx_overlap:
                        stage.stage_site(
                            repo_root=repo, app_dir=app_dir, out_dir=bad_out, clean=True
                        )
                    self.assertIn("overlaps", str(ctx_overlap.exception))

            # Missing required content/town/es/manifest.json fails when content/town/ exists.
            (town / "es" / "manifest.json").unlink()
            with self.assertRaises(ValueError) as ctx_missing:
                stage.stage_site(
                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                )
            self.assertIn("content/town/es/manifest.json", str(ctx_missing.exception))

    def test_stage_refuses_symlinks_in_content_or_content_town(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            outside = base / "outside.txt"
            _write_file(outside, "sensitive")
            outside_dir = base / "outside_dir"
            outside_dir.mkdir()
            self._populate_fixture(repo, app_dir)

            town = repo / "content" / "town"
            _write_file(town / "es" / "manifest.json", "{}\n")

            # Symlinked JSON file inside content/town/ is refused.
            json_link = town / "es" / "leak.json"
            json_link.symlink_to(outside)
            with self.assertRaises(ValueError) as ctx_file:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("symlink", str(ctx_file.exception).lower())
            json_link.unlink()

            # Symlinked helper file inside content/town/ is also refused.
            py_link = town / "es" / "leak.py"
            py_link.symlink_to(outside)
            with self.assertRaises(ValueError) as ctx_py:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("symlink", str(ctx_py.exception).lower())
            py_link.unlink()

            # Symlinked subdirectory inside content/town/ is refused.
            dir_link = town / "linked_dir"
            dir_link.symlink_to(outside_dir)
            with self.assertRaises(ValueError) as ctx_subdir:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("symlink", str(ctx_subdir.exception).lower())
            dir_link.unlink()

            # Symlinked content/town directory is refused.
            shutil.rmtree(town)
            town.symlink_to(outside_dir)
            with self.assertRaises(ValueError) as ctx_town:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("symlink", str(ctx_town.exception).lower())
            town.unlink()

            # Symlinked content directory is refused.
            (repo / "content").rmdir()
            (repo / "content").symlink_to(outside_dir)
            with self.assertRaises(ValueError) as ctx_content:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("symlink", str(ctx_content.exception).lower())

    def test_stage_real_repo_content_town(self) -> None:
        real_town = REPO_ROOT / "content" / "town"
        self.assertTrue(real_town.is_dir(), f"expected {real_town} in repo")

        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            self._populate_fixture(repo, app_dir)
            (repo / "content").mkdir(parents=True, exist_ok=True)
            shutil.copytree(real_town, repo / "content" / "town", symlinks=True)

            sha, count = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False
            )
            self.assertEqual(len(sha), 64)
            self.assertGreater(count, 10)

            staged_town = out_dir / "content" / "town"
            for lang in ("es", "fr", "ar"):
                self.assertTrue((staged_town / lang / "manifest.json").is_file())
            self.assertTrue((staged_town / "es" / "rooms" / "home_living.json").is_file())

            self.assertFalse((staged_town / "es" / "test_es_pack.py").exists())
            self.assertFalse((staged_town / "es" / "verify_with_loader.dart").exists())
            self.assertEqual(list(staged_town.rglob("*.py")), [])
            self.assertEqual(list(staged_town.rglob("*.dart")), [])
            self.assertEqual(list(staged_town.rglob("README.md")), [])


    def _trees_fixture(self, base: Path) -> tuple[Path, Path, Path]:
        repo = base / "repo"
        app_dir = base / "built_app"
        out_dir = base / "pages_out"
        self._populate_fixture(repo, app_dir)
        for tree in stage.RUNTIME_CONTENT_TREES:
            root = repo / "content" / tree
            _write_file(root / "es" / "a.json", "{}\n")
            _write_file(root / "es" / "deep" / "b.json", "{}\n")
            _write_file(root / "es" / "make_it.py", "# helper\n")
            _write_file(root / "es" / "tool.dart", "// helper\n")
            _write_file(root / "README.md", "# readme\n")
            _write_file(root / "es" / "__pycache__" / "x.pyc", "pyc")
            _write_file(root / ".DS_Store", "junk")
        _write_file(repo / "content" / "town" / "es" / "manifest.json", "{}\n")
        _write_file(repo / "content" / "word_assets" / "es" / "w.json", "{}\n")
        _write_file(repo / "content" / "story_thumbs" / "t.json", "{}\n")
        return repo, app_dir, out_dir

    def test_stage_stages_all_four_content_trees_without_helpers(self) -> None:
        self.assertEqual(stage.RUNTIME_CONTENT_TREES, ("town", "check", "games", "lines"))
        with tempfile.TemporaryDirectory() as tmp:
            repo, app_dir, out_dir = self._trees_fixture(Path(tmp))
            sha, _count = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False
            )
            self.assertEqual(len(sha), 64)
            for tree in stage.RUNTIME_CONTENT_TREES:
                with self.subTest(tree=tree):
                    staged = out_dir / "content" / tree
                    self.assertTrue((staged / "es" / "a.json").is_file())
                    self.assertTrue((staged / "es" / "deep" / "b.json").is_file())
                    self.assertEqual(list(staged.rglob("*.py")), [])
                    self.assertEqual(list(staged.rglob("*.dart")), [])
                    self.assertEqual(list(staged.rglob("README.md")), [])
                    self.assertFalse((staged / "es" / "__pycache__").exists())
                    self.assertFalse((staged / ".DS_Store").exists())
            self.assertFalse((out_dir / "content" / "word_assets").exists())
            self.assertFalse((out_dir / "content" / "story_thumbs").exists())

    def test_stage_missing_content_tree_is_fine(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo, app_dir, out_dir = self._trees_fixture(Path(tmp))
            shutil.rmtree(repo / "content" / "lines")
            stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False)
            self.assertFalse((out_dir / "content" / "lines").exists())
            self.assertTrue((out_dir / "content" / "games" / "es" / "a.json").is_file())

    def test_stage_content_tree_overlap_refused_for_each_tree(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo, app_dir, _out = self._trees_fixture(Path(tmp))
            for tree in stage.RUNTIME_CONTENT_TREES:
                for bad_out in (
                    repo / "content",
                    repo / "content" / tree,
                    repo / "content" / tree / "nested_out",
                ):
                    with self.subTest(tree=tree, bad_out=str(bad_out)):
                        with self.assertRaises(ValueError) as ctx:
                            stage.stage_site(
                                repo_root=repo, app_dir=app_dir, out_dir=bad_out, clean=True
                            )
                        self.assertIn("overlaps", str(ctx.exception))

    def test_stage_content_tree_symlinks_refused_for_each_tree(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            outside = base / "outside.txt"
            _write_file(outside, "sensitive")
            outside_dir = base / "outside_dir"
            outside_dir.mkdir()
            for tree in stage.RUNTIME_CONTENT_TREES:
                with tempfile.TemporaryDirectory() as tmp2:
                    repo, app_dir, out_dir = self._trees_fixture(Path(tmp2))
                    tree_dir = repo / "content" / tree
                    for name in ("leak.json", "leak.py", "README.md"):
                        with self.subTest(tree=tree, link=name):
                            link = tree_dir / "es" / name
                            link.symlink_to(outside)
                            with self.assertRaises(ValueError) as ctx:
                                stage.stage_site(
                                    repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                                )
                            self.assertIn("symlink", str(ctx.exception).lower())
                            link.unlink()
                    with self.subTest(tree=tree, link="dir"):
                        link = tree_dir / "linked_dir"
                        link.symlink_to(outside_dir)
                        with self.assertRaises(ValueError) as ctx:
                            stage.stage_site(
                                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                            )
                        self.assertIn("symlink", str(ctx.exception).lower())
                        link.unlink()
                    with self.subTest(tree=tree, link="tree"):
                        shutil.rmtree(tree_dir)
                        tree_dir.symlink_to(outside_dir)
                        with self.assertRaises(ValueError) as ctx:
                            stage.stage_site(
                                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                            )
                        self.assertIn("symlink", str(ctx.exception).lower())
                    with self.subTest(tree=tree, link="expected directory"):
                        tree_dir.unlink()
                        _write_file(tree_dir, "not a directory")
                        with self.assertRaises(ValueError) as ctx:
                            stage.stage_site(
                                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                            )
                        self.assertIn("expected directory", str(ctx.exception))

    def test_stage_content_tree_without_json_refused(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo, app_dir, out_dir = self._trees_fixture(Path(tmp))
            for tree in ("check", "games", "lines"):
                with self.subTest(tree=tree):
                    tree_dir = repo / "content" / tree
                    shutil.rmtree(tree_dir)
                    _write_file(tree_dir / "es" / "only.mp3", "mp3")
                    _write_file(tree_dir / "es" / "helper.py", "# helper\n")
                    with self.assertRaises(ValueError) as ctx:
                        stage.stage_site(
                            repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True
                        )
                    self.assertIn(f"content/{tree}", str(ctx.exception))
                    shutil.rmtree(tree_dir)
                    _write_file(tree_dir / "es" / "a.json", "{}\n")
            # town: json present but no manifest names the manifest.
            town = repo / "content" / "town"
            shutil.rmtree(town)
            _write_file(town / "es" / "x.json", "{}\n")
            with self.assertRaises(ValueError) as ctx:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("content/town/es/manifest.json", str(ctx.exception))
            # town: no json at all is refused naming content/town.
            shutil.rmtree(town)
            _write_file(town / "es" / "only.mp3", "mp3")
            with self.assertRaises(ValueError) as ctx:
                stage.stage_site(repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=True)
            self.assertIn("content/town", str(ctx.exception))

    def test_stage_real_repo_content_trees(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            repo = base / "repo"
            app_dir = base / "built_app"
            out_dir = base / "pages_out"
            self._populate_fixture(repo, app_dir)
            for tree in stage.RUNTIME_CONTENT_TREES:
                real = REPO_ROOT / "content" / tree
                self.assertTrue(real.is_dir(), f"expected {real} in repo")
                shutil.copytree(real, repo / "content" / tree, symlinks=True)

            sha, count = stage.stage_site(
                repo_root=repo, app_dir=app_dir, out_dir=out_dir, clean=False
            )
            self.assertEqual(len(sha), 64)
            self.assertGreater(count, 10)
            for tree in stage.RUNTIME_CONTENT_TREES:
                with self.subTest(tree=tree):
                    staged = out_dir / "content" / tree
                    self.assertTrue(staged.is_dir())
                    self.assertTrue(list(staged.rglob("*.json")))
                    self.assertEqual(list(staged.rglob("*.py")), [])
                    self.assertEqual(list(staged.rglob("*.dart")), [])
                    self.assertEqual(list(staged.rglob("README.md")), [])
            self.assertTrue((out_dir / "content" / "town" / "es" / "manifest.json").is_file())
            self.assertFalse((out_dir / "content" / "word_assets").exists())
            self.assertFalse((out_dir / "content" / "story_thumbs").exists())


class VozPublishPrTests(unittest.TestCase):
    def _setup_clone_with_origin(self, base: Path) -> tuple[Path, Path]:
        origin = base / "origin.git"
        origin.mkdir()
        _git(origin, "init", "-q", "--bare", "-b", "main")

        work = base / "work"
        work.mkdir()
        _init_repo(work)
        _write_file(work / "historia" / "audio" / "ready.json", '{"v":1}\n')
        _write_file(work / "historia" / "cuentos" / "s1.json", '{"clips":{}}\n')
        _commit_all(work, "initial")
        _git(work, "remote", "add", "origin", str(origin))
        _git(work, "push", "-q", "-u", "origin", "main")
        return origin, work

    def _install_fake_gh(self, bin_dir: Path, script_body: str) -> Path:
        bin_dir.mkdir(parents=True, exist_ok=True)
        gh_path = bin_dir / "gh"
        gh_path.write_text("#!/usr/bin/env bash\n" + script_body, encoding="utf-8")
        gh_path.chmod(gh_path.stat().st_mode | stat.S_IXUSR)
        return gh_path

    def _run_voz_script(
        self,
        work: Path,
        args: list[str],
        *,
        extra_env: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            [sys.executable, str(SCRIPT_DIR / "voz_publish_pr.py"), "--repo-root", str(work), *args],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

    def test_nothing_new_exits_cleanly_without_branch_or_push(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            origin, work = self._setup_clone_with_origin(Path(tmp))
            before_main = _git(origin, "rev-parse", "refs/heads/main")

            res = self._run_voz_script(work, ["--branch", "audio/voz-100"])
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("nothing new", res.stdout)
            self.assertEqual(_git(work, "rev-parse", "--abbrev-ref", "HEAD"), "main")
            self.assertEqual(_git(origin, "rev-parse", "refs/heads/main"), before_main)
            self.assertEqual(_git(origin, "branch", "--list"), "* main")

    def test_pushes_audio_branch_and_opens_pr_without_touching_main(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._setup_clone_with_origin(base)
            before_main = _git(origin, "rev-parse", "refs/heads/main")
            args_log = base / "gh_args.txt"
            summary = base / "summary.md"
            fake_bin = base / "bin"
            self._install_fake_gh(
                fake_bin,
                f'printf "%s\\n" "$@" > "{args_log}"\n'
                'echo "https://github.com/salimocasio-dev/field-notes/pull/999"\n',
            )

            _write_file(work / "historia" / "audio" / "ready.json", '{"v":2}\n')
            _write_file(work / "historia" / "muestras" / "clip_ñ.mp3", "mp3data")

            res = self._run_voz_script(
                work,
                [
                    "--modo",
                    "cuento",
                    "--branch",
                    "audio/voz-4242",
                    "--repository",
                    "salimocasio-dev/field-notes",
                    "--step-summary",
                    str(summary),
                ],
                extra_env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("https://github.com/salimocasio-dev/field-notes/pull/999", res.stdout)

            # Origin main MUST be untouched; new branch MUST exist on origin.
            self.assertEqual(_git(origin, "rev-parse", "refs/heads/main"), before_main)
            pushed_sha = _git(origin, "rev-parse", "refs/heads/audio/voz-4242")
            self.assertNotEqual(pushed_sha, before_main)
            commit_msg = _git(origin, "log", "-1", "--pretty=%s", "refs/heads/audio/voz-4242")
            self.assertEqual(commit_msg, "Audio: cuento")

            gh_args = args_log.read_text(encoding="utf-8")
            self.assertIn("pr\ncreate\n", gh_args)
            self.assertIn("--base\nmain\n", gh_args)
            self.assertIn("--head\naudio/voz-4242\n", gh_args)
            self.assertIn("--title\nAudio: cuento\n", gh_args)
            self.assertIn("pull/999", summary.read_text(encoding="utf-8"))

    def test_refuses_disallowed_staged_path_before_commit(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            origin, work = self._setup_clone_with_origin(Path(tmp))
            _write_file(work / "historia" / "cuentos" / "s1.json", '{"clips":{"a":1}}\n')
            _git(work, "add", "historia/cuentos/s1.json")

            res = self._run_voz_script(work, ["--branch", "audio/voz-bad"])
            self.assertEqual(res.returncode, 1)
            self.assertIn("disallowed staged paths", res.stderr)
            self.assertIn("historia/cuentos/s1.json", res.stderr)
            self.assertEqual(_git(origin, "branch", "--list"), "* main")

    def test_actions_pr_permission_error_exits_zero_with_compare_url(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._setup_clone_with_origin(base)
            summary = base / "summary.md"
            fake_bin = base / "bin"
            self._install_fake_gh(
                fake_bin,
                'echo "pull request create failed: GraphQL: GitHub Actions is not permitted to create or approve pull requests. (createPullRequest)" >&2\n'
                "exit 1\n",
            )

            _write_file(work / "historia" / "audio" / "clip1.mp3", "audio")
            res = self._run_voz_script(
                work,
                [
                    "--modo",
                    "muestras",
                    "--branch",
                    "audio/voz-5555",
                    "--repository",
                    "salimocasio-dev/field-notes",
                    "--step-summary",
                    str(summary),
                ],
                extra_env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            expected_url = (
                "https://github.com/salimocasio-dev/field-notes/compare/main...audio/voz-5555?expand=1"
            )
            self.assertIn("::notice::", res.stdout)
            self.assertIn(expected_url, res.stdout)
            self.assertIn(expected_url, summary.read_text(encoding="utf-8"))
            # Branch was safely pushed!
            self.assertTrue(_git(origin, "rev-parse", "refs/heads/audio/voz-5555"))

    def test_unexpected_gh_error_exits_nonzero(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            _, work = self._setup_clone_with_origin(base)
            fake_bin = base / "bin"
            self._install_fake_gh(
                fake_bin,
                'echo "HTTP 502 Bad Gateway" >&2\nexit 1\n',
            )
            _write_file(work / "historia" / "audio" / "clip2.mp3", "audio")
            res = self._run_voz_script(
                work,
                ["--branch", "audio/voz-6666"],
                extra_env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("HTTP 502", res.stderr)

    def test_dry_run_and_main_branch_guard(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            origin, work = self._setup_clone_with_origin(Path(tmp))
            _write_file(work / "historia" / "audio" / "clip3.mp3", "audio")

            # Refuses pushing to main
            res_main = self._run_voz_script(work, ["--branch", "main"])
            self.assertEqual(res_main.returncode, 1)
            self.assertIn("protected/base branch", res_main.stderr)

            # Dry run does not commit or push
            res_dry = self._run_voz_script(work, ["--branch", "audio/voz-dry", "--dry-run"])
            self.assertEqual(res_dry.returncode, 0, res_dry.stderr)
            self.assertIn("dry-run:", res_dry.stdout)
            self.assertEqual(_git(work, "rev-parse", "--abbrev-ref", "HEAD"), "main")
            self.assertEqual(_git(origin, "branch", "--list"), "* main")

    def test_default_branch_name_includes_run_attempt_when_set(self) -> None:
        self.assertEqual(
            voz_pr.default_branch_name("12345", "1"),
            "audio/voz-12345-a1",
        )
        self.assertEqual(
            voz_pr.default_branch_name("12345", "2"),
            "audio/voz-12345-a2",
        )
        self.assertEqual(
            voz_pr.default_branch_name("12345", ""),
            "audio/voz-12345",
        )
        self.assertRegex(
            voz_pr.default_branch_name("", ""),
            r"^audio/voz-\d{8}T\d{6}Z$",
        )

        # End-to-end CLI check using GITHUB_RUN_ID + GITHUB_RUN_ATTEMPT env vars
        with tempfile.TemporaryDirectory() as tmp:
            _, work = self._setup_clone_with_origin(Path(tmp))
            _write_file(work / "historia" / "audio" / "clip4.mp3", "audio")
            res = self._run_voz_script(
                work,
                ["--dry-run"],
                extra_env={"GITHUB_RUN_ID": "98765", "GITHUB_RUN_ATTEMPT": "2"},
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("audio/voz-98765-a2", res.stdout)


class WorkflowStaticValidationTests(unittest.TestCase):
    USES_RE = re.compile(r"^\s*-?\s*uses:\s*([^\s#]+)", re.M)
    PINNED_SHA_RE = re.compile(r"^[^@]+@[0-9a-f]{40}$")

    def _assert_all_actions_pinned(self, workflow_text: str, name: str) -> None:
        uses = self.USES_RE.findall(workflow_text)
        self.assertTrue(uses, f"{name} should reference at least one action")
        for ref in uses:
            with self.subTest(workflow=name, uses=ref):
                self.assertRegex(ref, self.PINNED_SHA_RE)

    def test_coqui_sitio_workflow_contract(self) -> None:
        wf_path = REPO_ROOT / ".github" / "workflows" / "coqui-sitio.yml"
        text = wf_path.read_text(encoding="utf-8")
        self._assert_all_actions_pinned(text, "coqui-sitio.yml")

        # Never pushes to main or requests contents: write
        self.assertNotIn("git push", text)
        self.assertNotRegex(
            text,
            re.compile(r"^\s*contents:\s*write\b", re.M),
            msg="coqui-sitio must not request contents: write",
        )

        # Required least-privilege permissions + Pages deployment
        for perm in (
            r"^\s*contents:\s*read\b",
            r"^\s*actions:\s*read\b",
            r"^\s*checks:\s*read\b",
            r"^\s*deployments:\s*read\b",
            r"^\s*pages:\s*write\b",
            r"^\s*id-token:\s*write\b",
        ):
            self.assertRegex(text, re.compile(perm, re.M))

        self.assertRegex(text, re.compile(r"^\s*name:\s*github-pages\b", re.M))
        self.assertIn("python3 .github/scripts/sitio_publish_gate.py", text)
        self.assertIn("python3 .github/scripts/stage_pages_site.py", text)
        self.assertIn("actions/configure-pages@", text)
        self.assertIn("actions/upload-pages-artifact@", text)
        self.assertIn("actions/deploy-pages@", text)

    def _workflow(self, name: str) -> str:
        return (REPO_ROOT / ".github" / "workflows" / name).read_text(encoding="utf-8")

    def test_main_ci_runs_never_cancel_each_other(self) -> None:
        text = self._workflow("coqui.yml")
        self.assertIn(
            "group: ${{ github.workflow }}-${{ github.ref == 'refs/heads/main' && github.run_id || github.ref }}",
            text,
        )
        self.assertIn("cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}", text)
        self.assertNotIn("cancel-in-progress: true", text)

    def test_publish_wait_outlasts_ci_and_fits_the_sitio_job(self) -> None:
        ci = re.search(r"^\s+timeout-minutes:\s*(\d+)", self._workflow("coqui.yml"), re.M)
        self.assertIsNotNone(ci)
        ci_seconds = int(ci.group(1)) * 60
        self.assertGreater(gate.DEFAULT_PUSH_WAIT_TIMEOUT_SECONDS, ci_seconds)

        sitio = re.search(
            r"^  sitio:\n.*?^\s+timeout-minutes:\s*(\d+)",
            self._workflow("coqui-sitio.yml"),
            re.M | re.S,
        )
        self.assertIsNotNone(sitio)
        self.assertGreaterEqual(
            int(sitio.group(1)) * 60,
            gate.DEFAULT_PUSH_WAIT_TIMEOUT_SECONDS + 15 * 60,
        )

    def test_sitio_push_paths_cover_runtime_content_trees(self) -> None:
        text = self._workflow("coqui-sitio.yml")
        push = re.search(r"^  push:\n(.*?)^  workflow_dispatch:", text, re.M | re.S)
        self.assertIsNotNone(push)
        paths = re.findall(r'^\s+-\s+"([^"]+)"\s*$', push.group(1), re.M)
        for tree in stage.RUNTIME_CONTENT_TREES:
            self.assertIn(f"content/{tree}/**", paths)
        negations = ["!content/**/*.py", "!content/**/*.dart", "!content/**/README.md"]
        for neg in negations:
            self.assertIn(neg, paths)
            self.assertGreater(
                paths.index(neg),
                max(paths.index(f"content/{t}/**") for t in stage.RUNTIME_CONTENT_TREES),
            )
        for lookalike in ("content/word_assets/**", "content/story_thumbs/**", "content/**"):
            self.assertNotIn(lookalike, paths)

    def test_phone_builds_read_the_build_number(self) -> None:
        for name in ("coqui-android.yml", "coqui-ios.yml"):
            with self.subTest(workflow=name):
                text = self._workflow(name)
                self.assertIn("name: Read the build number", text)
                self.assertIn("id: build", text)
                self.assertIn("coqui/BUILD", text)
                self.assertIn("^[0-9]+$", text)
                self.assertIn("::error::", text)
                self.assertIn('echo "number=$n" >> "$GITHUB_OUTPUT"', text)
                self.assertIn("COQUI_BUILD: ${{ steps.build.outputs.number }}", text)
                self.assertIn('--dart-define=COQUI_BUILD="$COQUI_BUILD"', text)
                self.assertIn('--dart-define=COQUI_APP_BASE="$COQUI_APP_BASE"', text)

    def test_voz_workflow_contract_and_dry_voz_compatibility(self) -> None:
        wf_path = REPO_ROOT / ".github" / "workflows" / "voz.yml"
        text = wf_path.read_text(encoding="utf-8")
        self._assert_all_actions_pinned(text, "voz.yml")

        # No inline git push in workflow YAML; delegates to voz_publish_pr.py
        self.assertNotIn("git push", text)
        self.assertIn("python3 .github/scripts/voz_publish_pr.py", text)
        self.assertIn("GITHUB_RUN_ATTEMPT: ${{ github.run_attempt }}", text)

        # Required permissions, concurrency, and paid-audio environment
        self.assertRegex(text, re.compile(r"^\s*contents:\s*write\b", re.M))
        self.assertRegex(text, re.compile(r"^\s*pull-requests:\s*write\b", re.M))
        self.assertRegex(text, re.compile(r"^\s*concurrency:\s*voz\b", re.M))
        self.assertRegex(text, re.compile(r"^\s*environment:\s*paid-audio\b", re.M))

        # Exact env lines parsed by coqui/tool/dry_voz.py
        for key in ("MODO", "V_NARR", "V_ABUELA", "V_TU", "RATE"):
            with self.subTest(dry_voz_key=key):
                matched = re.search(
                    r"^\s*" + key + r":\s*\$\{\{\s*inputs\.\w+(?:\s*\|\|\s*'[^']*')?\s*\}\}",
                    text,
                    re.M,
                )
                self.assertIsNotNone(matched, f"dry_voz.py expects {key} in voz.yml")


class TownAudioPublishPrTests(unittest.TestCase):
    BRANCH = town_pr.BRANCH
    JOURNAL_REF = town_pr.JOURNAL_REF
    MANIFEST = town_pr.MANIFEST
    AUDIO = town_pr.AUDIO_DIR
    JOURNAL = town_pr.JOURNAL_DIR
    MANIFEST_TEXT = (
        '{\n  "costEstimate": {\n    "waves": {\n      "wave1_a1": {\n'
        '        "amountSpentUsd": %s\n      }\n    }\n  }\n}\n'
    )

    def _manifest(self, spent: str) -> str:
        return self.MANIFEST_TEXT % spent

    def _setup(self, base: Path) -> tuple[Path, Path, Path]:
        """Bare origin, a working clone with main pushed, and a fake gh bin dir."""
        origin = base / "origin.git"
        origin.mkdir()
        _git(origin, "init", "-q", "--bare", "-b", "main")
        work = base / "work"
        work.mkdir()
        _init_repo(work)
        _write_file(work / self.MANIFEST, self._manifest("0.0"))
        _write_file(work / "README.md", "one\n")
        _commit_all(work, "initial")
        _git(work, "remote", "add", "origin", str(origin))
        _git(work, "push", "-q", "-u", "origin", "main")
        bin_dir = base / "bin"
        self._fake_gh(base, "gh list empty")
        return origin, work, bin_dir

    def _fake_gh(self, base: Path, mode: str) -> None:
        bin_dir = base / "bin"
        bin_dir.mkdir(exist_ok=True)
        log = base / "gh_log.txt"
        body = f'printf "%s\\n" "$*" >> "{log}"\nprintf "%s\\n" "$@" >> "{log}.argv"\n'
        if mode == "open":
            body += (
                'if [ "$1 $2" = "pr list" ]; then\n'
                '  echo \'[{"url":"https://github.com/o/r/pull/7"}]\'; exit 0\nfi\n'
            )
        else:
            body += 'if [ "$1 $2" = "pr list" ]; then echo "[]"; exit 0; fi\n'
        if mode == "forbidden":
            body += (
                'echo "GraphQL: GitHub Actions is not permitted to create or approve '
                'pull requests. (createPullRequest)" >&2\nexit 1\n'
            )
        else:
            body += 'echo "https://github.com/o/r/pull/9"\n'
        gh = bin_dir / "gh"
        gh.write_text("#!/usr/bin/env bash\n" + body, encoding="utf-8")
        gh.chmod(gh.stat().st_mode | stat.S_IXUSR)

    def _clone(self, origin: Path, base: Path, name: str) -> Path:
        dest = base / name
        _git(base, "clone", "-q", str(origin), str(dest))
        _git(dest, "config", "user.name", "Test Bot")
        _git(dest, "config", "user.email", "test@example.com")
        return dest

    def _town(
        self,
        base: Path,
        work: Path,
        cmd: str,
        *,
        summary: Path | None = None,
    ) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        env["PATH"] = f"{base / 'bin'}:{env['PATH']}"
        args = [sys.executable, str(SCRIPT_DIR / "town_audio_publish_pr.py"), cmd,
                "--repo-root", str(work), "--repository", "o/r"]
        if summary is not None:
            args += ["--step-summary", str(summary)]
        return subprocess.run(args, capture_output=True, text=True, env=env, check=False)

    def _record(self, work: Path, clips: list[str], spent: str, journal: str = "j1") -> None:
        for clip in clips:
            _write_file(work / self.AUDIO / f"{clip}.mp3", f"mp3 {clip}")
        _write_file(work / self.MANIFEST, self._manifest(spent))
        _write_file(work / self.JOURNAL / "es.json", f'{{"v":"{journal}"}}\n')

    def _ref(self, repo: Path, ref: str) -> str:
        res = subprocess.run(["git", "-C", str(repo), "rev-parse", "-q", "--verify", ref],
                             capture_output=True, text=True, check=False)
        return res.stdout.strip()

    def _first_run(self, base: Path) -> tuple[Path, Path]:
        origin, work, _ = self._setup(base)
        self.assertEqual(self._town(base, work, "prepare").returncode, 0)
        self._record(work, ["a", "b", "c"], "0.05")
        res = self._town(base, work, "publish", summary=base / "summary.md")
        self.assertEqual(res.returncode, 0, res.stderr)
        return origin, work

    def test_first_publish_pushes_branch_and_journal_and_opens_pr(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work, _ = self._setup(base)
            main_before = self._ref(origin, "refs/heads/main")
            self.assertEqual(self._town(base, work, "prepare").returncode, 0)
            self._record(work, ["a", "b", "c"], "0.05")
            res = self._town(base, work, "publish", summary=base / "summary.md")
            self.assertEqual(res.returncode, 0, res.stderr)

            self.assertEqual(self._ref(origin, "refs/heads/main"), main_before)
            self.assertEqual(_git(work, "rev-parse", "--abbrev-ref", "HEAD"), self.BRANCH)
            self.assertEqual(_git(origin, "log", "-1", "--pretty=%s", self.BRANCH),
                             "Audio: Town Wave 1 A1")
            tree = _git(origin, "ls-tree", "-r", "--name-only", self.BRANCH).splitlines()
            self.assertIn(f"{self.AUDIO}/a.mp3", tree)
            self.assertFalse([p for p in tree if ".town-audio" in p], tree)
            self.assertEqual(_git(origin, "rev-list", "--count", f"main..{self.BRANCH}"), "1")

            journal = _git(origin, "ls-tree", "-r", "--name-only", self.JOURNAL_REF)
            self.assertEqual(journal, f"{self.JOURNAL}/es.json")
            self.assertEqual(_git(origin, "rev-list", "--count", self.JOURNAL_REF), "1")
            self.assertEqual(_git(origin, "log", "-1", "--pretty=%P", self.JOURNAL_REF), "")

            argv = (base / "gh_log.txt.argv").read_text(encoding="utf-8")
            self.assertIn("pr\ncreate\n", argv)
            self.assertIn("--title\nAudio: Town Wave 1 A1 (es-PR)\n", argv)
            self.assertIn("Part of #785", argv)
            self.assertIn("**mp3 files in this PR:** 3", argv)
            self.assertIn("$0.0500 of the $0.29 cap", argv)
            self.assertNotRegex(argv, r"(?i)\b(closes|fixes|resolves)\b")
            self.assertIn("pull/9", (base / "summary.md").read_text(encoding="utf-8"))

    def test_rerun_from_fresh_clone_resumes_on_newest_main_without_second_pr(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._first_run(base)
            first_tip = self._ref(origin, f"refs/heads/{self.BRANCH}")
            first_journal = self._ref(origin, self.JOURNAL_REF)
            # main moves on while the audio PR is unmerged.
            _git(work, "checkout", "-q", "main")
            _write_file(work / "README.md", "two\n")
            new_main = _commit_all(work, "main moved")
            _git(work, "push", "-q", "origin", "main")

            fresh = self._clone(origin, base, "fresh")
            self.assertEqual(self._town(base, fresh, "prepare").returncode, 0)
            self.assertTrue((fresh / self.AUDIO / "a.mp3").exists())
            self.assertTrue((fresh / self.JOURNAL / "es.json").exists())
            self.assertIn("0.05", (fresh / self.MANIFEST).read_text(encoding="utf-8"))

            self._record(fresh, ["d", "e"], "0.08", journal="j2")
            self._fake_gh(base, "open")
            summary = base / "summary2.md"
            res = self._town(base, fresh, "publish", summary=summary)
            self.assertEqual(res.returncode, 0, res.stderr)

            tip = self._ref(origin, f"refs/heads/{self.BRANCH}")
            self.assertNotEqual(tip, first_tip)
            self.assertEqual(self._ref(origin, f"{tip}^"), new_main)
            self.assertEqual(_git(origin, "rev-list", "--count", f"main..{self.BRANCH}"), "1")
            files = _git(origin, "ls-tree", "-r", "--name-only", self.BRANCH)
            for clip in "abcde":
                self.assertIn(f"{self.AUDIO}/{clip}.mp3", files)
            self.assertNotEqual(self._ref(origin, self.JOURNAL_REF), first_journal)
            self.assertEqual((base / "gh_log.txt.argv").read_text(encoding="utf-8").count("pr\ncreate\n"), 1)
            self.assertIn("Close and reopen", summary.read_text(encoding="utf-8"))
            self.assertEqual(_git(origin, "log", "-1", "--pretty=%s", "main"), "main moved")

    def test_branch_left_behind_after_squash_merge_adds_only_new_clips(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._first_run(base)
            _git(work, "checkout", "-q", "main")
            _git(work, "merge", "-q", "--squash", f"origin/{self.BRANCH}")
            _git(work, "commit", "-q", "-m", "squash merge of the audio PR")
            _git(work, "push", "-q", "origin", "main")

            fresh = self._clone(origin, base, "fresh")
            res = self._town(base, fresh, "prepare")
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(_git(fresh, "status", "--porcelain", "--untracked-files=no"), "")
            self._record(fresh, ["z"], "0.06", journal="j2")
            res = self._town(base, fresh, "publish")
            self.assertEqual(res.returncode, 0, res.stderr)
            changed = _git(origin, "diff", "--name-only", "main", self.BRANCH).splitlines()
            self.assertEqual(sorted(changed), sorted([self.MANIFEST, f"{self.AUDIO}/z.mp3"]))

    def test_prepare_refuses_branch_with_paths_outside_the_audio_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work, _ = self._setup(base)
            _git(work, "checkout", "-q", "-b", self.BRANCH)
            _write_file(work / "historia" / "cuentos" / "x.json", "{}\n")
            _write_file(work / self.AUDIO / "ok.mp3", "mp3")
            _commit_all(work, "sneaky")
            _git(work, "push", "-q", "origin", self.BRANCH)
            fresh = self._clone(origin, base, "fresh")
            res = self._town(base, fresh, "prepare")
            self.assertEqual(res.returncode, 1)
            self.assertIn("historia/cuentos/x.json", res.stderr)
            self.assertNotIn("ok.mp3", res.stderr)

    def test_prepare_refuses_branch_that_renames_a_forbidden_file_into_audio(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work, _ = self._setup(base)
            _write_file(work / "historia" / "cuentos" / "x.json", '{"story":"x"}\n' * 20)
            _commit_all(work, "main has a story")
            _git(work, "push", "-q", "origin", "main")
            _git(work, "checkout", "-q", "-b", self.BRANCH)
            (work / self.AUDIO).mkdir(parents=True)
            _git(work, "mv", "historia/cuentos/x.json", f"{self.AUDIO}/x.mp3")
            _commit_all(work, "rename a story into audio")
            _git(work, "push", "-q", "origin", self.BRANCH)
            fresh = self._clone(origin, base, "fresh")
            res = self._town(base, fresh, "prepare")
            self.assertEqual(res.returncode, 1)
            self.assertIn("historia/cuentos/x.json", res.stderr)

    def test_publish_refuses_stray_staged_path_and_pushes_nothing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work, _ = self._setup(base)
            self.assertEqual(self._town(base, work, "prepare").returncode, 0)
            self._record(work, ["a"], "0.01")
            _write_file(work / "historia" / "cuentos" / "x.json", "{}\n")
            _git(work, "add", "historia/cuentos/x.json")
            res = self._town(base, work, "publish")
            self.assertEqual(res.returncode, 1)
            self.assertIn("historia/cuentos/x.json", res.stderr)
            self.assertEqual(_git(origin, "for-each-ref", "--format=%(refname)"), "refs/heads/main")

    def test_prepare_fails_when_main_changed_the_same_manifest_lines(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._first_run(base)
            _git(work, "checkout", "-q", "main")
            _write_file(work / self.MANIFEST, self._manifest("0.2"))
            _commit_all(work, "main edits the manifest too")
            _git(work, "push", "-q", "origin", "main")
            fresh = self._clone(origin, base, "fresh")
            res = self._town(base, fresh, "prepare")
            self.assertEqual(res.returncode, 1)
            self.assertIn("same manifest lines", res.stderr)

    def test_journal_only_publish_pushes_journal_without_branch_or_pr(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work, _ = self._setup(base)
            self.assertEqual(self._town(base, work, "prepare").returncode, 0)
            _write_file(work / self.JOURNAL / "es.json", '{"batch":"submitted"}\n')
            res = self._town(base, work, "publish")
            self.assertEqual(res.returncode, 0, res.stderr)
            refs = _git(origin, "for-each-ref", "--format=%(refname)").splitlines()
            self.assertEqual(sorted(refs), sorted(["refs/heads/main", self.JOURNAL_REF]))
            self.assertFalse((base / "gh_log.txt").exists())
            self.assertEqual(_git(work, "rev-parse", "--abbrev-ref", "HEAD"), "main")

    def test_nothing_new_pushes_nothing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._first_run(base)
            fresh = self._clone(origin, base, "fresh")
            self.assertEqual(self._town(base, fresh, "prepare").returncode, 0)
            before = _git(origin, "for-each-ref", "--format=%(refname) %(objectname)")
            res = self._town(base, fresh, "publish")
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("nothing new", res.stdout)
            self.assertEqual(_git(origin, "for-each-ref", "--format=%(refname) %(objectname)"), before)

    def test_lease_fails_when_origin_branch_moved_after_prepare(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work = self._first_run(base)
            fresh = self._clone(origin, base, "fresh")
            self.assertEqual(self._town(base, fresh, "prepare").returncode, 0)
            # Someone adds a commit to the audio branch while the recorder runs.
            _git(work, "checkout", "-q", self.BRANCH)
            _write_file(work / self.AUDIO / "other.mp3", "mp3")
            _commit_all(work, "someone else")
            _git(work, "push", "-q", "origin", self.BRANCH)
            moved = self._ref(origin, f"refs/heads/{self.BRANCH}")
            journal = self._ref(origin, self.JOURNAL_REF)

            self._record(fresh, ["d"], "0.07", journal="j9")
            res = self._town(base, fresh, "publish")
            self.assertEqual(res.returncode, 1)
            self.assertEqual(self._ref(origin, f"refs/heads/{self.BRANCH}"), moved)
            self.assertEqual(self._ref(origin, self.JOURNAL_REF), journal)

    def test_prepare_fails_when_ls_remote_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            _, work, _ = self._setup(base)
            _git(work, "remote", "set-url", "origin", str(base / "does-not-exist.git"))
            res = self._town(base, work, "prepare")
            self.assertEqual(res.returncode, 1)
            self.assertIn("could not list origin refs", res.stderr)

    def test_actions_forbidden_exits_zero_with_compare_url(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            origin, work, _ = self._setup(base)
            self._fake_gh(base, "forbidden")
            self.assertEqual(self._town(base, work, "prepare").returncode, 0)
            self._record(work, ["a"], "0.01")
            summary = base / "summary.md"
            res = self._town(base, work, "publish", summary=summary)
            self.assertEqual(res.returncode, 0, res.stderr)
            url = f"https://github.com/o/r/compare/main...{self.BRANCH}?expand=1"
            self.assertIn(url, res.stdout)
            self.assertIn(url, summary.read_text(encoding="utf-8"))
            self.assertTrue(self._ref(origin, f"refs/heads/{self.BRANCH}"))


class TownAudioWorkflowTests(unittest.TestCase):
    WF = REPO_ROOT / ".github" / "workflows" / "town-audio.yml"
    FIXED_ARGV = ["coqui/tool/town_audio/record_town_audio.py", "--pack", "es"]

    def _text(self) -> str:
        return self.WF.read_text(encoding="utf-8")

    def _code(self) -> str:
        return "\n".join(
            line for line in self._text().splitlines() if not line.lstrip().startswith("#")
        )

    def test_workflow_contract(self) -> None:
        text, code = self._text(), self._code()
        self.assertEqual(re.findall(r"^name:\s*(.+)$", code, re.M), ["Town audio"])
        on_block = re.search(r"^on:\n((?:[ ]+.*\n|\n)+)", code, re.M)
        self.assertIsNotNone(on_block)
        self.assertEqual(re.findall(r"^  (\w+):", on_block.group(1), re.M), ["workflow_dispatch"])

        uses = WorkflowStaticValidationTests.USES_RE.findall(text)
        self.assertGreaterEqual(len(uses), 2)
        for ref in uses:
            with self.subTest(uses=ref):
                self.assertRegex(ref, WorkflowStaticValidationTests.PINNED_SHA_RE)

        self.assertNotIn("git push", code)
        for word in ("azure", "eleven", "historia"):
            self.assertNotIn(word, code.lower())
        # The key lives in the `town-audio` environment (main only, no reviewers): real runs use it,
        # dry runs use none. Never `paid-audio`, which asks Salim to approve every run.
        self.assertEqual(
            re.findall(r"^\s*environment:\s*(.+)$", code, re.M),
            ["${{ !inputs.dry_run && 'town-audio' || '' }}"],
        )
        self.assertNotIn("paid-audio", code)

        key_lines = [ln for ln in code.splitlines() if "secrets.GEMINI_API_KEY" in ln]
        self.assertEqual(len(re.findall(r"secrets\.GEMINI_API_KEY", code)), 2)
        self.assertEqual(len(key_lines), 2)
        for ln in key_lines:
            self.assertEqual(
                ln.strip(), "GEMINI_API_KEY: ${{ !inputs.dry_run && secrets.GEMINI_API_KEY || '' }}")
        self.assertIn("GEMINI_API_KEY: ${{ !inputs.dry_run && secrets.GEMINI_API_KEY || '' }}", code)

        self.assertIn("if: inputs.dry_run || github.ref == 'refs/heads/main'", code)
        self.assertIn("if: always() && !inputs.dry_run && steps.record.outcome != 'skipped'", code)
        self.assertRegex(code, r"dry_run:\n(?:\s+\w+:.*\n)*?\s+default: true")
        self.assertRegex(code, r"(?m)^concurrency:\n  group: town-audio\n  cancel-in-progress: false")
        self.assertRegex(code, r"(?m)^\s+contents: write\n\s+pull-requests: write")
        self.assertIn("python3 .github/scripts/town_audio_publish_pr.py prepare", code)
        self.assertIn("python3 .github/scripts/town_audio_publish_pr.py publish", code)
        self.assertNotIn("${{", self._recorder_script())
        self.assertNotIn("${{", self._designer_script())

    def test_branch_is_the_content_lane(self) -> None:
        sys.path.insert(0, str(REPO_ROOT / "tools"))
        try:
            import lanes
        finally:
            sys.path.pop(0)
        res = lanes.resolve_branch(lanes.load_lane_map(), town_pr.BRANCH)
        self.assertIsNone(res.error)
        self.assertEqual(res.lane_ids, ("content",))
        self.assertTrue(res.restricted)

    def _step_script(self, name: str) -> str:
        m = re.search(
            rf"- name: {re.escape(name)}\n(?:.*\n)*?        run: \|\n((?:          .*\n)+)",
            self._text(),
        )
        self.assertIsNotNone(m, f"{name} step run script not found")
        return "".join(line[10:] + "\n" for line in m.group(1).splitlines())

    def _recorder_script(self) -> str:
        return self._step_script("Record the clips")

    def _designer_script(self) -> str:
        return self._step_script("Design the voice and record audition takes")

    def _step_block(self, name: str) -> str:
        lines = self._text().splitlines()
        start = lines.index(f"      - name: {name}")
        out = [lines[start]]
        for line in lines[start + 1:]:
            if line.startswith("      - ") or line.startswith("      # "):
                break
            out.append(line)
        return "\n".join(out) + "\n"

    def _inputs_block(self) -> str:
        m = re.search(r"^    inputs:\n((?:      .*\n|\n)+)", self._text(), re.M)
        self.assertIsNotNone(m, "inputs block not found")
        return m.group(1)

    def _run(self, script: str, **env: str) -> subprocess.CompletedProcess:
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = Path(tmp) / "bin"
            bin_dir.mkdir()
            fake = bin_dir / "python3"
            fake.write_text('#!/usr/bin/env bash\nprintf "%s\\n" "$@"\n', encoding="utf-8")
            fake.chmod(fake.stat().st_mode | stat.S_IXUSR)
            path = Path(tmp) / "step.sh"
            path.write_text(script, encoding="utf-8")
            full_env = {"PATH": f"{bin_dir}:{os.environ['PATH']}", **env}
            return subprocess.run(["bash", "-e", str(path)], capture_output=True, text=True,
                                  env=full_env, check=False)

    def _argv(self, **env: str) -> list[str]:
        res = self._run(self._recorder_script(), **env)
        self.assertEqual(res.returncode, 0, res.stderr)
        return res.stdout.splitlines()

    def _design_argv(self, **env: str) -> list[str]:
        res = self._run(self._designer_script(), **env)
        self.assertEqual(res.returncode, 0, res.stderr)
        return res.stdout.splitlines()

    def test_recorder_step_arguments(self) -> None:
        defaults = {"DRY_RUN": "true", "WAVE": "wave1_a1", "SPEAKERS": "", "LIMIT": "500",
                    "BATCH": "true", "VOICE_OVERRIDE": ""}
        expected_default = [*self.FIXED_ARGV, "--wave", "wave1_a1", "--limit=500", "--batch",
                            "--dry-run"]
        self.assertEqual(self._argv(**defaults), expected_default)
        no_override = {k: v for k, v in defaults.items() if k != "VOICE_OVERRIDE"}
        self.assertEqual(self._argv(**no_override), expected_default)
        self.assertEqual(
            self._argv(**{**defaults, "VOICE_OVERRIDE": "abuela=voice_abc123"}),
            [*self.FIXED_ARGV, "--wave", "wave1_a1", "--limit=500",
             "--voice-override=abuela=voice_abc123", "--batch", "--dry-run"],
        )
        self.assertEqual(
            self._argv(**{**defaults, "SPEAKERS": "mama,abuela", "LIMIT": "20", "WAVE": "all"}),
            [*self.FIXED_ARGV, "--wave", "all", "--speakers=mama,abuela", "--limit=20",
             "--batch", "--dry-run"],
        )
        self.assertEqual(
            self._argv(**{**defaults, "DRY_RUN": "false", "BATCH": "false", "LIMIT": ""}),
            [*self.FIXED_ARGV, "--wave", "wave1_a1"],
        )

    def test_dispatch_inputs(self) -> None:
        block = self._inputs_block()
        names = re.findall(r"^      (\w+):\n", block, re.M)
        for old in ("dry_run", "wave", "speakers", "limit", "batch"):
            self.assertIn(old, names)
        self.assertLessEqual(len(names), 10)
        for name, default in (("design_speaker", '""'), ("design_takes", '"3"'),
                              ("design_approved_usd", '""'), ("voice_override", '""')):
            with self.subTest(input=name):
                m = re.search(rf"^      {name}:\n((?:        .*\n)+)", block, re.M)
                self.assertIsNotNone(m)
                self.assertIn("        type: string\n", m.group(1))
                self.assertIn(f"        default: {default}\n", m.group(1))

    def test_design_mode_skips_recording_steps(self) -> None:
        skip = "if: inputs.design_speaker == ''"
        self.assertIn(skip, self._step_block("Restore the unmerged audio and the recorder journal"))
        self.assertIn(skip, self._step_block("Record the clips"))
        self.assertIn("if: always() && !inputs.dry_run && steps.record.outcome != 'skipped'",
                      self._step_block("Save the audio into a PR branch"))
        design = self._step_block("Design the voice and record audition takes")
        self.assertIn("if: inputs.design_speaker != ''", design)
        self.assertIn("id: design", design)

    def test_designer_step_arguments(self) -> None:
        base = ["coqui/tool/town_audio/design_town_voice.py", "--speaker", "abuela", "--takes", "3",
                "--out-dir", "town-voice-auditions"]
        env = {"DRY_RUN": "true", "DESIGN_SPEAKER": "abuela", "DESIGN_TAKES": "3"}
        self.assertEqual(self._design_argv(**env), [*base, "--dry-run"])
        self.assertEqual(self._design_argv(**{**env, "DESIGN_APPROVED_USD": ""}),
                         [*base, "--dry-run"])
        self.assertEqual(self._design_argv(**{**env, "DESIGN_APPROVED_USD": "1"}),
                         [*base, "--approved-usd", "1", "--dry-run"])
        self.assertEqual(
            self._design_argv(**{**env, "DRY_RUN": "false", "DESIGN_APPROVED_USD": "0.50"}),
            [*base, "--approved-usd", "0.50"])
        self.assertEqual(self._design_argv(**{**env, "DESIGN_TAKES": "5"}),
                         [*base[:4], "5", *base[5:], "--dry-run"])
        for speaker in ("Abuela", "abuela;rm -rf /", ""):
            with self.subTest(speaker=speaker):
                res = self._run(self._designer_script(), **{**env, "DESIGN_SPEAKER": speaker})
                self.assertNotEqual(res.returncode, 0)
                self.assertEqual(res.stdout, "")
        for takes in ("0", "6", "3x", ""):
            with self.subTest(takes=takes):
                res = self._run(self._designer_script(), **{**env, "DESIGN_TAKES": takes})
                self.assertNotEqual(res.returncode, 0)
                self.assertEqual(res.stdout, "")

    def test_live_design_needs_approved_usd(self) -> None:
        env = {"DRY_RUN": "false", "DESIGN_SPEAKER": "abuela", "DESIGN_TAKES": "3"}
        for extra in ({}, {"DESIGN_APPROVED_USD": ""}):
            with self.subTest(extra=extra):
                res = self._run(self._designer_script(), **{**env, **extra})
                self.assertNotEqual(res.returncode, 0)
                self.assertEqual(res.stdout, "")
                self.assertIn("design_approved_usd", res.stderr)
        for dry in ("true", "false"):
            for bad in ("abc", "-1", "1e3", "$1", "0.5.0", " 1", ".5"):
                with self.subTest(dry_run=dry, value=bad):
                    res = self._run(self._designer_script(),
                                    **{**env, "DRY_RUN": dry, "DESIGN_APPROVED_USD": bad})
                    self.assertNotEqual(res.returncode, 0)
                    self.assertEqual(res.stdout, "")

    def test_audition_upload_only_on_real_runs(self) -> None:
        block = self._step_block("Upload the audition takes")
        for line in (
            "if: always() && !inputs.dry_run && inputs.design_speaker != '' && steps.design.outcome != 'skipped'",
            "uses: actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02 # v4.6.2",
            "name: town-voice-auditions-${{ inputs.design_speaker }}",
            "path: town-voice-auditions/",
            "retention-days: 14",
            "if-no-files-found: error",
        ):
            with self.subTest(line=line):
                self.assertIn(line + "\n", block)
        self.assertEqual(self._text().count("upload-artifact"), 1)


if __name__ == "__main__":
    unittest.main()
