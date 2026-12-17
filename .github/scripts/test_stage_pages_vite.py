#!/usr/bin/env python3
"""Tests for the Vite mode of stage_pages_site.py, check_pages_preview.py and the staging workflows (#1610).

Stdlib-only Python 3.12 (`unittest`). No network beyond loopback, no YAML parser (plain text/regex).
"""

from __future__ import annotations

import json
import re
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import check_pages_preview as preview  # noqa: E402
import stage_pages_site as stage  # noqa: E402

REPO_ROOT = SCRIPT_DIR.parents[1]
WORKFLOWS = REPO_ROOT / ".github" / "workflows"

ENTRY_JS = "assets/index-AbCdEf12.js"
ENTRY_CSS = "assets/index-GhIjKl34.css"
INDEX_HTML = (
    '<!doctype html><html><head>'
    f'<script type="module" crossorigin src="./{ENTRY_JS}"></script>'
    f'<link rel="stylesheet" crossorigin href="./{ENTRY_CSS}">'
    '</head><body><div id="root"></div></body></html>'
)
PRUEBA_HTML = (
    '<!doctype html><html><head><meta http-equiv="refresh" content="0; url=../app/">'
    '<script>location.replace("../app/");</script></head><body></body></html>'
)


def write(path: Path, content: str = "x") -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def good_manifest() -> dict:
    return {
        "index.html": {
            "file": ENTRY_JS,
            "isEntry": True,
            "css": [ENTRY_CSS],
            "assets": ["assets/font-QwErTy12.ttf"],
            "dynamicImports": ["../../packages/x/src/index.ts"],
        },
        "../../packages/x/src/index.ts": {
            "file": "assets/src-ZxCvBn56.js",
            "isDynamicEntry": True,
            "imports": ["index.html"],
        },
    }


def make_repo(root: Path) -> None:
    write(root / "index.html", "<html>root</html>")
    write(root / "prueba" / "index.html", PRUEBA_HTML)
    write(root / "historia" / "datos" / "curso.json", '{"ok": true}')
    write(root / "historia" / "audio" / "ready.json", "{}")
    write(root / "historia" / "tools" / "secret.py", "x")
    write(root / "historia" / "notas" / "n.md", "x")
    write(root / "content" / "town" / "es" / "manifest.json", "{}")
    write(root / "content" / "check" / "a.json", "{}")
    write(root / "content" / "games" / "g.json", "{}")
    write(root / "content" / "lines" / "l.json", "{}")


def make_vite_app(app: Path, manifest: dict | None = None, index_html: str = INDEX_HTML) -> None:
    manifest = good_manifest() if manifest is None else manifest
    write(app / "index.html", index_html)
    write(app / ".vite" / "manifest.json", json.dumps(manifest))
    for rel in (ENTRY_JS, ENTRY_CSS, "assets/font-QwErTy12.ttf", "assets/src-ZxCvBn56.js"):
        write(app / rel, f"content of {rel}")


def make_flutter_app(app: Path) -> None:
    write(app / "index.html", "<html>flutter</html>")
    write(app / "main.dart.js", "//")


class ViteStageBase(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.repo = self.tmp / "repo"
        self.app = self.tmp / "dist"
        self.out = self.tmp / "out"
        make_repo(self.repo)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def stage(self, kind: str = "vite") -> tuple[str, int]:
        return stage.stage_site(
            repo_root=self.repo, app_dir=self.app, out_dir=self.out, clean=True, app_kind=kind
        )


class ViteStageTests(ViteStageBase):
    def test_stages_full_layout_without_vite_folder(self) -> None:
        make_vite_app(self.app)
        _digest, count = self.stage()
        for rel in (
            "index.html", "app/index.html", f"app/{ENTRY_JS}", f"app/{ENTRY_CSS}",
            "prueba/index.html", "historia/datos/curso.json", "historia/audio/ready.json",
            "content/town/es/manifest.json", "content/check/a.json",
            "content/games/g.json", "content/lines/l.json",
        ):
            self.assertTrue((self.out / rel).is_file(), rel)
        self.assertFalse((self.out / "historia" / "tools").exists())
        self.assertFalse((self.out / "historia" / "notas").exists())
        self.assertFalse((self.out / "app" / ".vite").exists())
        self.assertEqual(count, len([p for p in self.out.rglob("*") if p.is_file()]))

    def test_digest_is_deterministic(self) -> None:
        make_vite_app(self.app)
        first = self.stage()
        second = self.stage()
        self.assertEqual(first, second)

    def test_validate_returns_sorted_named_files(self) -> None:
        make_vite_app(self.app)
        self.assertEqual(
            stage.validate_vite_manifest(self.app),
            sorted([ENTRY_JS, ENTRY_CSS, "assets/font-QwErTy12.ttf", "assets/src-ZxCvBn56.js"]),
        )

    def assert_fails(self, text: str) -> None:
        with self.assertRaises(ValueError) as ctx:
            self.stage()
        self.assertIn(text, str(ctx.exception))

    def test_missing_manifest(self) -> None:
        make_vite_app(self.app)
        (self.app / ".vite" / "manifest.json").unlink()
        self.assert_fails("manifest")

    def test_invalid_json(self) -> None:
        make_vite_app(self.app)
        write(self.app / ".vite" / "manifest.json", "{not json")
        self.assert_fails("not valid JSON")

    def test_no_index_entry(self) -> None:
        manifest = good_manifest()
        manifest["other.html"] = manifest.pop("index.html")
        manifest["../../packages/x/src/index.ts"]["imports"] = []
        make_vite_app(self.app, manifest)
        self.assert_fails("no \"index.html\" entry")

    def test_entry_not_marked_entry(self) -> None:
        manifest = good_manifest()
        del manifest["index.html"]["isEntry"]
        make_vite_app(self.app, manifest)
        self.assert_fails("isEntry")

    def test_entry_file_missing(self) -> None:
        make_vite_app(self.app)
        (self.app / ENTRY_JS).unlink()
        self.assert_fails("not a regular file")

    def test_unhashed_chunk(self) -> None:
        manifest = good_manifest()
        manifest["index.html"]["file"] = "assets/index.js"
        make_vite_app(self.app, manifest)
        write(self.app / "assets" / "index.js", "x")
        self.assert_fails("not a content-hashed")

    def test_unhashed_css(self) -> None:
        manifest = good_manifest()
        manifest["index.html"]["css"] = ["assets/index.css"]
        make_vite_app(self.app, manifest)
        write(self.app / "assets" / "index.css", "x")
        self.assert_fails("not a content-hashed")

    def test_path_traversal(self) -> None:
        manifest = good_manifest()
        manifest["index.html"]["assets"] = ["../x.js"]
        make_vite_app(self.app, manifest)
        write(self.tmp / "x.js", "x")
        self.assert_fails("leaves the app folder")

    def test_absolute_path(self) -> None:
        manifest = good_manifest()
        manifest["index.html"]["assets"] = ["/assets/x.js"]
        make_vite_app(self.app, manifest)
        self.assert_fails("absolute path")

    def test_backslash_path(self) -> None:
        manifest = good_manifest()
        manifest["index.html"]["assets"] = ["assets\\x-AbCdEf12.js"]
        make_vite_app(self.app, manifest)
        self.assert_fails("backslash")

    def test_import_key_not_in_manifest(self) -> None:
        manifest = good_manifest()
        manifest["../../packages/x/src/index.ts"]["imports"] = ["missing.ts"]
        make_vite_app(self.app, manifest)
        self.assert_fails("not a manifest key")

    def test_entry_file_must_be_hashed_js(self) -> None:
        for bad in ("assets/index-AbCdEf12.txt", "assets/index.txt", "assets/index.js"):
            with self.subTest(file=bad):
                manifest = good_manifest()
                manifest["index.html"]["file"] = bad
                html = INDEX_HTML.replace(ENTRY_JS, bad)
                make_vite_app(self.app, manifest, html)
                write(self.app / bad, "x")
                self.assert_fails("not a content-hashed JS chunk")

    def test_entry_css_must_be_hashed_css(self) -> None:
        font = "assets/font-AbCdEf12.woff2"
        manifest = good_manifest()
        manifest["index.html"]["css"] = [font]
        html = INDEX_HTML.replace(ENTRY_CSS, font)
        make_vite_app(self.app, manifest, html)
        write(self.app / font, "x")
        self.assert_fails("not a content-hashed CSS file")

    def test_non_entry_chunk_file_must_be_hashed_js(self) -> None:
        manifest = good_manifest()
        manifest["src/lazy.ts"] = {"file": "assets/lazy-AbCdEf12.txt"}
        make_vite_app(self.app, manifest)
        write(self.app / "assets" / "lazy-AbCdEf12.txt", "x")
        self.assert_fails("not a content-hashed JS chunk")

    def test_unhashed_font_entry_refused(self) -> None:
        manifest = good_manifest()
        manifest["fonts/x.ttf"] = {"file": "assets/x.ttf"}
        make_vite_app(self.app, manifest)
        write(self.app / "assets" / "x.ttf", "x")
        self.assert_fails("not a content-hashed asset")

    def test_hashed_font_entry_passes(self) -> None:
        manifest = good_manifest()
        manifest["fonts/x.ttf"] = {"file": "assets/x-AbCdEf12.ttf"}
        make_vite_app(self.app, manifest)
        write(self.app / "assets" / "x-AbCdEf12.ttf", "x")
        self.stage()

    def test_css_only_entry_needs_hashed_css(self) -> None:
        manifest = good_manifest()
        manifest["theme.css"] = {"file": "assets/theme.css"}
        make_vite_app(self.app, manifest)
        write(self.app / "assets" / "theme.css", "x")
        self.assert_fails("not a content-hashed CSS file")

    def test_index_entry_script_differs_from_manifest(self) -> None:
        html = INDEX_HTML.replace(ENTRY_JS, "assets/src-ZxCvBn56.js")
        make_vite_app(self.app, index_html=html)
        self.assert_fails("not the manifest entry")

    def test_index_uses_root_absolute_assets(self) -> None:
        html = INDEX_HTML.replace(f"./{ENTRY_JS}", f"/{ENTRY_JS}").replace(
            f"./{ENTRY_CSS}", f"/{ENTRY_CSS}"
        )
        make_vite_app(self.app, index_html=html)
        self.assert_fails("absolute path")

    def test_entry_css_not_linked(self) -> None:
        html = re.sub(r"<link[^>]*>", "", INDEX_HTML)
        make_vite_app(self.app, index_html=html)
        self.assert_fails("does not link entry CSS")

    def test_external_references_are_ignored(self) -> None:
        html = INDEX_HTML.replace(
            "</head>", '<link rel="icon" href="data:,"><script src="https://example.com/a.js"></script></head>'
        )
        make_vite_app(self.app, index_html=html)
        self.stage()

    def test_app_with_main_dart_js_is_wrong_kind(self) -> None:
        make_vite_app(self.app)
        write(self.app / "main.dart.js", "//")
        self.assert_fails("Flutter build")

    def test_symlink_in_app_dir_refused(self) -> None:
        make_vite_app(self.app)
        (self.app / "link").symlink_to(self.repo / "index.html")
        self.assert_fails("symlink")


class FlutterModeTests(ViteStageBase):
    def test_default_app_kind_is_flutter(self) -> None:
        make_flutter_app(self.app)
        digest, _count = stage.stage_site(
            repo_root=self.repo, app_dir=self.app, out_dir=self.out, clean=True
        )
        self.assertEqual(len(digest), 64)
        self.assertTrue((self.out / "app" / "main.dart.js").is_file())

    def test_flutter_refuses_vite_manifest(self) -> None:
        make_flutter_app(self.app)
        write(self.app / ".vite" / "manifest.json", "{}")
        with self.assertRaises(ValueError) as ctx:
            self.stage("flutter")
        self.assertIn("Vite build", str(ctx.exception))

    def test_unknown_kind_refused(self) -> None:
        make_flutter_app(self.app)
        with self.assertRaises(ValueError):
            self.stage("other")

    def test_cli_default_is_flutter(self) -> None:
        make_flutter_app(self.app)
        args = stage.parse_args(["--app-dir", str(self.app), "--out", str(self.out)])
        self.assertEqual(args.app_kind, "flutter")


class PreviewTests(ViteStageBase):
    def staged(self) -> Path:
        make_vite_app(self.app)
        self.stage()
        return self.out

    def test_good_site_passes(self) -> None:
        site = self.staged()
        self.assertEqual(
            preview.check_preview(site, manifest=self.app / ".vite" / "manifest.json"), []
        )

    def test_missing_asset_reported(self) -> None:
        site = self.staged()
        (site / "app" / ENTRY_JS).unlink()
        problems = preview.check_preview(site, manifest=self.app / ".vite" / "manifest.json")
        self.assertTrue(any(ENTRY_JS in p and "404" in p for p in problems), problems)

    def test_missing_manifest_named_file_reported(self) -> None:
        site = self.staged()
        (site / "app" / "assets" / "src-ZxCvBn56.js").unlink()
        problems = preview.check_preview(site, manifest=self.app / ".vite" / "manifest.json")
        self.assertTrue(any("src-ZxCvBn56.js" in p for p in problems), problems)

    def test_prueba_redirecting_elsewhere_reported(self) -> None:
        site = self.staged()
        write(site / "prueba" / "index.html", PRUEBA_HTML.replace("../app/", "../other/"))
        problems = preview.check_preview(site)
        self.assertEqual(len([p for p in problems if "prueba" in p]), 2, problems)

    def test_prueba_redirect_to_other_origin_reported(self) -> None:
        site = self.staged()
        for target in ("https://example.invalid/field-notes/app/", "//example.invalid/field-notes/app/"):
            with self.subTest(target=target):
                write(site / "prueba" / "index.html", PRUEBA_HTML.replace("../app/", target))
                problems = [p for p in preview.check_preview(site) if "prueba" in p]
                self.assertEqual(len(problems), 2, problems)
                self.assertTrue(any("meta refresh" in p for p in problems))
                self.assertTrue(any("location.replace" in p for p in problems))

    def test_prueba_one_bad_form_reported_alone(self) -> None:
        site = self.staged()
        write(
            site / "prueba" / "index.html",
            PRUEBA_HTML.replace('location.replace("../app/")', 'location.replace("https://example.invalid/field-notes/app/")'),
        )
        problems = [p for p in preview.check_preview(site) if "prueba" in p]
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("location.replace", problems[0])

    def test_root_absolute_assets_reported(self) -> None:
        site = self.staged()
        write(
            site / "app" / "index.html",
            INDEX_HTML.replace(f"./{ENTRY_JS}", f"/{ENTRY_JS}"),
        )
        problems = preview.check_preview(site)
        self.assertTrue(any("404" in p for p in problems), problems)

    def test_bad_course_json_reported(self) -> None:
        site = self.staged()
        write(site / "historia" / "datos" / "curso.json", "{nope")
        self.assertTrue(any("JSON" in p for p in preview.check_preview(site)))

    def test_cli_exit_codes(self) -> None:
        site = self.staged()
        self.assertEqual(preview.main(["--site", str(site)]), 0)
        shutil.rmtree(site / "historia")
        self.assertEqual(preview.main(["--site", str(site)]), 1)


def _read(name: str) -> str:
    return (WORKFLOWS / name).read_text(encoding="utf-8")


def _strip_comments(text: str) -> str:
    out = []
    for line in text.splitlines():
        if line.lstrip().startswith("#"):
            continue
        out.append(re.sub(r"\s+#.*$", "", line))
    return "\n".join(out)


class StagingWorkflowContractTests(unittest.TestCase):
    def setUp(self) -> None:
        self.raw = _read("coqui-pages-staging.yml")
        self.text = _strip_comments(self.raw)

    def test_actions_are_sha_pinned(self) -> None:
        uses = re.findall(r"^\s*-?\s*uses:\s*(\S+)(.*)$", self.raw, re.M)
        self.assertTrue(uses)
        for ref, rest in uses:
            self.assertRegex(ref, r"@[0-9a-f]{40}$")
            self.assertRegex(rest, r"#\s*v\d")

    def test_read_only_permissions(self) -> None:
        m = re.search(r"^permissions:\n((?:  .*\n)+)", self.text + "\n", re.M)
        self.assertIsNotNone(m)
        self.assertEqual(m.group(1).strip(), "contents: read")
        self.assertEqual(len(re.findall(r"^\s*permissions:", self.text, re.M)), 1)

    def test_triggers_only_pull_request_and_dispatch(self) -> None:
        m = re.search(r"^on:\n((?:  .*\n|\n)+)", self.text + "\n", re.M)
        self.assertIsNotNone(m)
        triggers = set(re.findall(r"^  ([a-z_]+):", m.group(1), re.M))
        self.assertEqual(triggers, {"pull_request", "workflow_dispatch"})

    def test_forbidden_tokens_absent(self) -> None:
        for token in (
            "pages: write", "id-token", "deployments", "environment:", "secrets.",
            "deploy-pages", "upload-pages-artifact", "configure-pages", "coqui/BUILD",
            "build_sitio", "git push", "historia/cuentos",
        ):
            with self.subTest(token=token):
                self.assertNotIn(token, self.text)

    def test_required_commands_present(self) -> None:
        for needle in (
            "--manifest", "--app-kind vite", "check_pages_preview.py",
            "--frozen-lockfile --ignore-scripts", "persist-credentials: false",
            "coqui-pages-vite-staging", "retention-days: 7", "if-no-files-found: error",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, self.text)

    def test_no_inline_expressions_in_run_scripts(self) -> None:
        for block in re.findall(r"^\s+run:\s*\|\n((?:\s{10,}.*\n)+)", self.text + "\n", re.M):
            self.assertNotIn("${{", block)


class SitioWorkflowContractTests(unittest.TestCase):
    def setUp(self) -> None:
        self.raw = _read("coqui-sitio.yml")
        self.text = _strip_comments(self.raw)

    def test_stage_call_is_explicitly_flutter(self) -> None:
        self.assertIn("stage_pages_site.py --app-kind flutter", self.text)

    def test_rollback_archive_step(self) -> None:
        m = re.search(
            r"- name: Archive the Flutter Pages site for rollback\n((?:        .*\n)+)", self.text
        )
        self.assertIsNotNone(m)
        step = m.group(1)
        self.assertIn("if: steps.gate.outputs.should_deploy == 'true'", step)
        self.assertIn("retention-days: 90", step)
        self.assertIn("actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02", step)
        self.assertIn("coqui-pages-flutter-rollback-build-", step)
        self.assertLess(
            self.text.index("Archive the Flutter Pages site for rollback"),
            self.text.index("upload-pages-artifact"),
        )

    def test_summary_step_passes_values_through_env(self) -> None:
        m = re.search(r"- name: Write the rollback archive summary\n((?:        .*\n)+)", self.text)
        self.assertIsNotNone(m)
        run = m.group(1).split("run:", 1)[1]
        self.assertNotIn("${{", run)
        self.assertIn("GITHUB_STEP_SUMMARY", run)

    def test_still_isolated_from_next_workspace(self) -> None:
        self.assertNotIn("coqui-next", self.text)


if __name__ == "__main__":
    unittest.main()
