#!/usr/bin/env python3
"""Unit and git integration tests for .github/scripts/check_noche_tokens.py."""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import check_noche_tokens as mod  # noqa: E402


class PathClassificationTests(unittest.TestCase):
    def test_coqui_ui_is_exempt(self) -> None:
        self.assertTrue(
            mod.is_coqui_ui_path(
                "coqui/packages/core/coqui_ui/lib/src/noche_tokens.dart"
            )
        )
        self.assertFalse(
            mod.is_token_checked_path(
                "coqui/packages/core/coqui_ui/lib/src/noche_tokens.dart"
            )
        )
        self.assertFalse(
            mod.is_token_checked_path(
                "coqui/packages/core/coqui_ui/test/noche_tokens_test.dart"
            )
        )
        self.assertFalse(
            mod.is_whole_file_color_font_path(
                "coqui/packages/core/coqui_ui/lib/src/noche_tokens.dart"
            )
        )

    def test_whole_file_paths_are_features_lib_and_app_lib_only(self) -> None:
        self.assertTrue(
            mod.is_whole_file_color_font_path(
                "coqui/packages/features/feature_map/lib/src/map_screen.dart"
            )
        )
        self.assertTrue(
            mod.is_whole_file_color_font_path(
                "coqui/packages/features/feature_speaking/lib/src/voice_test_screen.dart"
            )
        )
        self.assertTrue(
            mod.is_whole_file_color_font_path("coqui/app/lib/main.dart")
        )
        self.assertTrue(
            mod.is_whole_file_color_font_path("coqui/app/lib/src/shell.dart")
        )

        # Exempt from whole-file (core non-UI, test/, tool/, docs/)
        self.assertFalse(
            mod.is_whole_file_color_font_path(
                "coqui/packages/core/coqui_testing/lib/src/fake_pictures.dart"
            )
        )
        self.assertFalse(
            mod.is_whole_file_color_font_path(
                "coqui/packages/core/coqui_scenes/lib/src/pictures.dart"
            )
        )
        self.assertFalse(
            mod.is_whole_file_color_font_path(
                "coqui/packages/features/feature_review/test/repaso_fixes_test.dart"
            )
        )
        self.assertFalse(
            mod.is_whole_file_color_font_path(
                "coqui/packages/features/feature_words/tool/dev_services.dart"
            )
        )
        self.assertFalse(
            mod.is_whole_file_color_font_path("coqui/app/tool/repaso_shots_test.dart")
        )
        self.assertFalse(
            mod.is_whole_file_color_font_path("docs/proyecto/22-noche-epics.md")
        )

    def test_token_checked_paths_include_added_lines_scope(self) -> None:
        for path in (
            "coqui/packages/features/feature_map/lib/src/map_screen.dart",
            "coqui/packages/features/feature_review/test/repaso_fixes_test.dart",
            "coqui/packages/features/feature_words/tool/dev_services.dart",
            "coqui/packages/core/coqui_testing/lib/src/fake_pictures.dart",
            "coqui/packages/core/coqui_scenes/lib/src/pictures.dart",
            "coqui/app/lib/src/shell.dart",
            "coqui/app/tool/repaso_shots_test.dart",
        ):
            with self.subTest(path=path):
                self.assertTrue(mod.is_token_checked_path(path))

        for path in (
            "coqui/packages/core/coqui_ui/lib/src/noche_tokens.dart",
            "coqui/packages/core/coqui_ui/tool/gallery/noche_pieces.dart",
            "docs/proyecto/22-noche-epics.md",
            "coqui/tool/check_boundaries.dart",
            "coqui/packages/features/feature_map/README.md",
        ):
            with self.subTest(path=path):
                self.assertFalse(mod.is_token_checked_path(path))


class SourceScanningTests(unittest.TestCase):
    FEATURE_FILE = "coqui/packages/features/feature_map/lib/src/map_screen.dart"
    APP_FILE = "coqui/app/lib/src/shell.dart"
    UI_FILE = "coqui/packages/core/coqui_ui/lib/src/noche_tokens.dart"

    def test_rejects_raw_color_font_family_and_font_size(self) -> None:
        src = "\n".join(
            [
                "final c1 = const Color(0xFF123456);",
                "final c2 = Color( 0xFF123456);",
                "final c3 = Color(0Xff000000);",
                "const s1 = TextStyle(fontFamily: 'Foo');",
                "const s2 = TextStyle(fontSize: 14);",
                "const s3 = TextStyle(fontSize: 14.5);",
                "final s4 = TextStyle(fontSize: sz);",
            ]
        )
        violations = mod.scan_dart_source(
            self.FEATURE_FILE, src, set(range(1, 8))
        )
        self.assertEqual(
            [(v.line, v.rule, v.token) for v in violations],
            [
                (1, "raw-color", "Color(0x"),
                (2, "raw-color", "Color(0x"),
                (3, "raw-color", "Color(0x"),
                (4, "raw-font-family", "fontFamily:"),
                (5, "raw-font-size", "fontSize:"),
                (6, "raw-font-size", "fontSize:"),
                (7, "raw-font-size", "fontSize:"),
            ],
        )

    def test_ignores_comments_and_string_literals(self) -> None:
        src = "\n".join(
            [
                "// fontSize: 14",
                "/// fontFamily: 'Inter'",
                "/* Color(0xFF000000) fontSize: 16 */",
                "const a = 'fontSize: 14';",
                "const b = \"fontFamily: 'Inter'\";",
                "const c = r'Color\\(0xFF000000';",
                "const d = '''",
                "Color(0xFF000000)",
                "fontSize: 14",
                "''';",
                "final interp = 'size ${TextStyle(fontSize: 14)}';",
            ]
        )
        violations = mod.scan_dart_source(
            self.FEATURE_FILE, src, set(range(1, 12))
        )
        self.assertEqual(
            [(v.line, v.rule) for v in violations],
            [(11, "raw-font-size")],
        )

    def test_ignores_property_accesses_and_declarations_without_colon(self) -> None:
        src = "\n".join(
            [
                "final x = style.fontSize;",
                "final double fontSize = 14;",
                "final fam = style.fontFamily;",
                "class Foo { Foo({required this.fontSize}); final double fontSize; }",
                "final k = NocheColors.ground;",
                "final t = NocheType.body;",
            ]
        )
        self.assertEqual(
            mod.scan_dart_source(self.FEATURE_FILE, src, set(range(1, 7))),
            [],
        )

    def test_allows_all_tokens_inside_coqui_ui(self) -> None:
        src = "\n".join(
            [
                "const c = Color(0xFF0C1926);",
                "const s = TextStyle(fontFamily: 'Atkinson', fontSize: 14);",
            ]
        )
        self.assertEqual(
            mod.scan_dart_source(self.UI_FILE, src, {1, 2}),
            [],
        )

    def test_check_font_size_false_skips_font_size_only(self) -> None:
        src = "\n".join(
            [
                "const a = TextStyle(fontSize: 14);",
                "const b = Color(0xFF123456);",
                "const c = TextStyle(fontFamily: 'Inter');",
            ]
        )
        violations = mod.scan_dart_source(
            self.APP_FILE, src, None, check_font_size=False
        )
        self.assertEqual(
            [(v.line, v.rule) for v in violations],
            [(2, "raw-color"), (3, "raw-font-family")],
        )


class GitIntegrationTests(unittest.TestCase):
    def _run_git(self, repo: Path, *args: str) -> str:
        res = subprocess.run(
            ["git", "-C", str(repo), *args],
            capture_output=True,
            text=True,
            check=False,
        )
        if res.returncode != 0:
            raise AssertionError(
                f"git {' '.join(args)} failed ({res.returncode}): {res.stderr}"
            )
        return res.stdout

    def _init_repo(self, tmp: Path) -> Path:
        self._run_git(tmp, "init", "-q", "-b", "main")
        self._run_git(tmp, "config", "user.name", "Test")
        self._run_git(tmp, "config", "user.email", "test@example.com")
        self._write_file(
            tmp,
            "coqui/packages/features/feature_map/lib/src/map_screen.dart",
            "const existing = TextStyle(fontSize: 14);\nconst ok = NocheType.body;\n",
        )
        self._write_file(
            tmp,
            "coqui/packages/core/coqui_testing/lib/src/fake_pictures.dart",
            "const c = Color(0xFF9E9E9E);\n",
        )
        self._write_file(
            tmp,
            "coqui/packages/core/coqui_ui/lib/src/a.dart",
            "const s = TextStyle(fontSize: 14);\n",
        )
        self._write_file(
            tmp,
            "coqui/app/lib/src/shell.dart",
            "void shell() {}\n",
        )
        self._run_git(tmp, "add", ".")
        self._run_git(tmp, "commit", "-q", "-m", "base")
        return tmp

    def _write_file(self, repo: Path, rel: str, content: str) -> None:
        p = repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content, encoding="utf-8")

    def _commit(self, repo: Path, msg: str) -> None:
        self._run_git(repo, "add", "-A")
        self._run_git(repo, "commit", "-q", "-m", msg)

    def test_added_font_size_in_feature_and_app_fails_with_annotation(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            self._run_git(repo, "checkout", "-q", "-b", "branch-fontsize", "main")
            self._write_file(
                repo,
                "coqui/packages/features/feature_map/lib/src/foo.dart",
                "const t = TextStyle(fontSize: 14);\n",
            )
            self._write_file(
                repo,
                "coqui/app/lib/src/shell.dart",
                "void shell() {\n  const s = TextStyle(fontSize: 14);\n}\n",
            )
            self._commit(repo, "add fontSize in feature and app")

            stdout_buf, stderr_buf = io.StringIO(), io.StringIO()
            with (
                contextlib.redirect_stdout(stdout_buf),
                contextlib.redirect_stderr(stderr_buf),
            ):
                rc = mod.main(["--repo", str(repo), "--base", "main"])
            self.assertEqual(rc, 1)
            out = stdout_buf.getvalue()
            self.assertIn(
                "::error file=coqui/packages/features/feature_map/lib/src/foo.dart,line=1::",
                out,
            )
            self.assertIn(
                "::error file=coqui/app/lib/src/shell.dart,line=2::",
                out,
            )
            self.assertIn("Noche token guard failed", stderr_buf.getvalue())

    def test_modifying_unrelated_line_with_preexisting_font_size_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            self._run_git(repo, "checkout", "-q", "-b", "branch-unrelated", "main")
            self._write_file(
                repo,
                "coqui/packages/features/feature_map/lib/src/map_screen.dart",
                "const existing = TextStyle(fontSize: 14);\n"
                "const ok = NocheType.body;\n"
                "const extra = NocheType.label;\n",
            )
            self._commit(repo, "unrelated edit")
            violations, _, _ = mod.check_repo(repo, base_arg="main")
            self.assertEqual(violations, [])

    def test_preexisting_raw_color_or_font_family_in_feature_or_app_fails_whole_file(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            # Seed pre-existing raw Color and fontFamily on main
            self._write_file(
                repo,
                "coqui/packages/features/feature_speaking/lib/src/voice_test_screen.dart",
                "const c = Color(0xFF123456);\n",
            )
            self._write_file(
                repo,
                "coqui/app/lib/src/shell.dart",
                "const t = TextStyle(fontFamily: 'Inter');\n",
            )
            self._commit(repo, "seed preexisting raw color and fontFamily")

            # Branch touches an unrelated docs file; whole-file check still catches them
            self._run_git(repo, "checkout", "-q", "-b", "branch-docs", "main")
            self._write_file(repo, "docs/note.md", "hi\n")
            self._commit(repo, "docs edit")

            violations, _, _ = mod.check_repo(repo, base_arg="main")
            self.assertEqual(
                [(v.path, v.line, v.rule) for v in violations],
                [
                    ("coqui/app/lib/src/shell.dart", 1, "raw-font-family"),
                    (
                        "coqui/packages/features/feature_speaking/lib/src/voice_test_screen.dart",
                        1,
                        "raw-color",
                    ),
                ],
            )

    def test_core_non_ui_untouched_passes_and_added_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            # Untouched fake_pictures.dart with Color(0xFF9E9E9E) passes
            self._run_git(repo, "checkout", "-q", "-b", "branch-ok", "main")
            self._write_file(repo, "docs/note.md", "hi\n")
            self._commit(repo, "untouched fake_pictures")
            violations, _, _ = mod.check_repo(repo, base_arg="main")
            self.assertEqual(violations, [])

            # Adding Color(0x...) in fake_pictures.dart fails
            self._run_git(repo, "checkout", "-q", "-b", "branch-bad", "main")
            self._write_file(
                repo,
                "coqui/packages/core/coqui_testing/lib/src/fake_pictures.dart",
                "const c = Color(0xFF9E9E9E);\nconst d = Color(0xFF111111);\n",
            )
            self._commit(repo, "add raw color in coqui_testing")
            violations, _, _ = mod.check_repo(repo, base_arg="main")
            self.assertEqual(
                [(v.path, v.line, v.rule) for v in violations],
                [
                    (
                        "coqui/packages/core/coqui_testing/lib/src/fake_pictures.dart",
                        2,
                        "raw-color",
                    )
                ],
            )

    def test_rename_from_coqui_ui_into_feature_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            self._run_git(repo, "checkout", "-q", "-b", "branch-rename", "main")
            (repo / "coqui/packages/features/feature_map/lib/src").mkdir(
                parents=True, exist_ok=True
            )
            self._run_git(
                repo,
                "mv",
                "coqui/packages/core/coqui_ui/lib/src/a.dart",
                "coqui/packages/features/feature_map/lib/src/a.dart",
            )
            self._commit(repo, "move file from coqui_ui to feature_map")
            violations, _, _ = mod.check_repo(repo, base_arg="main")
            self.assertEqual(
                [(v.path, v.line, v.rule) for v in violations],
                [
                    (
                        "coqui/packages/features/feature_map/lib/src/a.dart",
                        1,
                        "raw-font-size",
                    )
                ],
            )

    def test_adding_tokens_in_coqui_ui_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            self._run_git(repo, "checkout", "-q", "-b", "branch-ui", "main")
            self._write_file(
                repo,
                "coqui/packages/core/coqui_ui/lib/src/noche_tokens.dart",
                "const c = Color(0xFF123456);\n"
                "const t = TextStyle(fontFamily: 'Inter', fontSize: 14);\n",
            )
            self._commit(repo, "add tokens in coqui_ui")
            stdout_buf = io.StringIO()
            with contextlib.redirect_stdout(stdout_buf):
                rc = mod.main(["--repo", str(repo), "--base", "main"])
            self.assertEqual(rc, 0)
            self.assertIn("Noche token guard passed", stdout_buf.getvalue())

    def test_deduplication_in_features_lib(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            repo = self._init_repo(Path(tmpdir))
            self._run_git(repo, "checkout", "-q", "-b", "branch-dedup", "main")
            self._write_file(
                repo,
                "coqui/packages/features/feature_map/lib/src/new_color.dart",
                "const c = Color(0xFF123456);\n",
            )
            self._commit(repo, "add raw color in feature lib")
            violations, _, _ = mod.check_repo(repo, base_arg="main")
            self.assertEqual(
                [(v.path, v.line, v.rule) for v in violations],
                [
                    (
                        "coqui/packages/features/feature_map/lib/src/new_color.dart",
                        1,
                        "raw-color",
                    )
                ],
            )


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromModule(
        sys.modules[__name__]
    )
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    sys.exit(0 if result.wasSuccessful() else 1)
