#!/usr/bin/env python3
"""Unit tests for .github/scripts/claude_pr_review.py using Python stdlib only."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import claude_pr_review as cpr


class IsNoneItemTests(unittest.TestCase):
    def test_empty_and_bullet_only_are_none(self) -> None:
        cases = ["", "   ", "-", "*"]
        for raw in cases:
            with self.subTest(raw=raw):
                self.assertTrue(cpr._is_none_item(raw))

    def test_single_chunk_none_variants_are_none(self) -> None:
        cases = [
            "None",
            "none.",
            "**None**.",
            "**None.**",
            "`None`.",
            "(None).",
            "(None.)",
            "N/A",
            "No blockers",
            "No blockers found.",
            "No warnings",
            "No notes",
            "No warnings / notes",
            "No warnings or notes",
        ]
        for raw in cases:
            with self.subTest(raw=raw):
                self.assertTrue(cpr._is_none_item(raw))

    def test_per_chunk_none_variants_are_none(self) -> None:
        cases = [
            "None in this chunk",
            "None in this chunk.",
            "None in this chunk (1 of 3)",
            "None in this chunk (1 of 3).",
            "None in this chunk (2 of 4).",
            "None in this chunk (chunk 2 of 4).",
            "None in this chunk (part 1/3).",
            "No blockers in this chunk",
            "No blockers in this chunk (1 of 3).",
            "No blockers found in this chunk.",
            "None in chunk 1 of 3.",
            "None in chunk 2/4.",
            "None in chunk 1.",
            "None for this chunk.",
            "None (this chunk)",
            "None (in this chunk)",
            "None (1 of 3).",
            "**None in this chunk (1 of 3).**",
            "  - None in this chunk (1 of 3).",
        ]
        for raw in cases:
            with self.subTest(raw=raw):
                self.assertTrue(cpr._is_none_item(raw))

    def test_real_findings_and_exceptions_are_not_none(self) -> None:
        cases = [
            "None of the tests verify the fallback path.",
            "None of these files pass dart format.",
            "None — wait, foo.dart breaks...",
            "None — wait, foo.dart breaks the build.",
            "None - actually foo.dart breaks.",
            "None in this chunk — wait, foo.dart breaks.",
            "None in this chunk, except foo.dart breaks the build.",
            "None in this chunk; however, bar.dart leaks secrets.",
            "None in this chunk. Wait: foo.dart modifies historia/cuentos/.",
            "None (except foo.dart breaks).",
            "None (see below)",
            "(None) — wait, foo.dart breaks (1 of 3).",
            "None...",
            "no_blockers",
            "No blockers in this chunk, but foo.dart imports coqui_contracts/src/.",
        ]
        for raw in cases:
            with self.subTest(raw=raw):
                self.assertFalse(cpr._is_none_item(raw))


class ParseAndMergeReviewTests(unittest.TestCase):
    def test_single_chunk_none_inline_and_bulleted(self) -> None:
        inline_review = (
            "- **Verdict:** APPROVE\n"
            "- **Blockers:** None\n"
            "- **Warnings / Notes:** None\n"
        )
        verdict, blockers, warnings = cpr.parse_review(inline_review)
        self.assertEqual(verdict, "APPROVE")
        self.assertEqual(blockers, [])
        self.assertEqual(warnings, [])
        self.assertFalse(cpr.review_has_blockers(inline_review))

        bulleted_review = (
            "- **Verdict:** APPROVE\n"
            "- **Blockers:**\n"
            "  - None\n"
            "- **Warnings / Notes:**\n"
            "  - None\n"
        )
        verdict, blockers, warnings = cpr.parse_review(bulleted_review)
        self.assertEqual(verdict, "APPROVE")
        self.assertEqual(blockers, [])
        self.assertEqual(warnings, [])
        self.assertFalse(cpr.review_has_blockers(bulleted_review))

    def test_multi_chunk_all_clean_merges_to_approve(self) -> None:
        chunks = [
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:** None in this chunk (1 of 3).\n"
                "- **Warnings / Notes:** No warnings in this chunk\n"
            ),
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:**\n"
                "  - None in this chunk.\n"
                "- **Warnings / Notes:** No notes in this chunk\n"
            ),
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:** No blockers in this chunk (3 of 3).\n"
                "- **Warnings / Notes:** None\n"
            ),
        ]
        merged = cpr.merge_chunk_reviews(chunks)
        verdict, blockers, warnings = cpr.parse_review(merged)
        self.assertEqual(verdict, "APPROVE")
        self.assertEqual(blockers, [])
        self.assertEqual(warnings, [])
        self.assertIn("- **Blockers:** None", merged)
        self.assertFalse(cpr.review_has_blockers(merged))

    def test_mixed_chunks_changes_requested_and_mistaken_approve(self) -> None:
        clean_chunk = (
            "- **Verdict:** APPROVE\n"
            "- **Blockers:** None in this chunk (1 of 2).\n"
            "- **Warnings / Notes:** None\n"
        )
        blocker_text = "foo.dart edits coqui_contracts directly."

        for chunk2_verdict in ("CHANGES REQUESTED", "APPROVE"):
            with self.subTest(chunk2_verdict=chunk2_verdict):
                chunk2 = (
                    f"- **Verdict:** {chunk2_verdict}\n"
                    "- **Blockers:**\n"
                    f"  - {blocker_text}\n"
                    "- **Warnings / Notes:** None\n"
                )
                merged = cpr.merge_chunk_reviews([clean_chunk, chunk2])
                verdict, blockers, _ = cpr.parse_review(merged)
                self.assertEqual(verdict, "CHANGES REQUESTED")
                self.assertEqual(blockers, [blocker_text])
                self.assertTrue(cpr.review_has_blockers(merged))

    def test_same_chunk_none_followed_by_real_blocker_preserves_blocker(self) -> None:
        real_blocker = "bar.dart modifies historia/cuentos/."
        bulleted = (
            "- **Verdict:** APPROVE\n"
            "- **Blockers:**\n"
            "  - None in this chunk (1 of 3).\n"
            f"  - {real_blocker}\n"
            "- **Warnings / Notes:** None\n"
        )
        inline_then_bullet = (
            "- **Verdict:** APPROVE\n"
            "- **Blockers:** None in this chunk (1 of 3).\n"
            f"  - {real_blocker}\n"
            "- **Warnings / Notes:** None\n"
        )
        for review in (bulleted, inline_then_bullet):
            with self.subTest(review=review):
                _, blockers, _ = cpr.parse_review(review)
                self.assertEqual(blockers, [real_blocker])
                self.assertTrue(cpr.review_has_blockers(review))

    def test_blockers_starting_with_none_are_never_stripped(self) -> None:
        cases = [
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:** None of the tests verify the fallback path.\n"
                "- **Warnings / Notes:** None\n",
                "None of the tests verify the fallback path.",
            ),
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:**\n"
                "  - None of the tests verify the fallback path.\n"
                "- **Warnings / Notes:** None\n",
                "None of the tests verify the fallback path.",
            ),
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:**\n"
                "  - None — wait, foo.dart breaks the build.\n"
                "- **Warnings / Notes:** None\n",
                "None — wait, foo.dart breaks the build.",
            ),
        ]
        for review, expected in cases:
            with self.subTest(expected=expected):
                _, blockers, _ = cpr.parse_review(review)
                self.assertEqual(blockers, [expected])
                self.assertTrue(cpr.review_has_blockers(review))

    def test_per_chunk_warnings_ignored_while_real_warnings_preserved(self) -> None:
        chunks = [
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:** None in this chunk (1 of 3).\n"
                "- **Warnings / Notes:** No warnings in this chunk\n"
            ),
            (
                "- **Verdict:** APPROVE\n"
                "- **Blockers:** None in this chunk (2 of 3).\n"
                "- **Warnings / Notes:**\n"
                "  - No notes in this chunk\n"
                "  - Consider adding a unit test for empty input.\n"
            ),
        ]
        merged = cpr.merge_chunk_reviews(chunks)
        verdict, blockers, warnings = cpr.parse_review(merged)
        self.assertEqual(verdict, "APPROVE")
        self.assertEqual(blockers, [])
        self.assertEqual(warnings, ["Consider adding a unit test for empty input."])
        self.assertFalse(cpr.review_has_blockers(merged))


class ChunkHeaderAndPromptTests(unittest.TestCase):
    def test_format_chunk_header_single_chunk_is_empty(self) -> None:
        self.assertEqual(cpr.format_chunk_header(1, 1, ["a.py"]), "")

    def test_format_chunk_header_multi_chunk_includes_context_and_literal_none(self) -> None:
        header = cpr.format_chunk_header(2, 3, ["a.py", "b.py"])
        self.assertIn("Chunk 2 of 3", header)
        self.assertIn("a.py", header)
        self.assertIn("b.py", header)
        self.assertIn("- **Blockers:** None", header)

    def test_system_prompt_instructs_literal_none(self) -> None:
        self.assertIn('literally "None"', cpr.SYSTEM_PROMPT)


class DiffExcludesTests(unittest.TestCase):
    def test_vendored_elevenlabs_worklet_excluded_narrowly(self) -> None:
        import os
        import subprocess
        import tempfile
        from pathlib import Path

        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            env = {
                **os.environ,
                "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            }
            subprocess.run(["git", "init", "-q", "-b", "main"], cwd=repo, env=env, check=True)
            (repo / "README.md").write_text("base\n", encoding="utf-8")
            subprocess.run(["git", "add", "README.md"], cwd=repo, env=env, check=True)
            subprocess.run(["git", "commit", "-q", "-m", "base"], cwd=repo, env=env, check=True)
            base_sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=repo, text=True
            ).strip()

            files = {
                "coqui/packages/core/coqui_platform/assets/elevenlabs/libsamplerate.worklet.js": "/* huge */\n",
                "coqui/packages/core/coqui_platform/assets/elevenlabs/LICENSE": "MIT\n",
                "coqui/packages/core/coqui_platform/assets/elevenlabs/sub/nested.worklet.js": "/* nested */\n",
                "coqui/packages/core/coqui_platform/lib/src/web/el_conv.dart": "// dart\n",
            }
            for rel, content in files.items():
                p = repo / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(content, encoding="utf-8")
            subprocess.run(["git", "add", "."], cwd=repo, env=env, check=True)
            subprocess.run(["git", "commit", "-q", "-m", "head"], cwd=repo, env=env, check=True)
            head_sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=repo, text=True
            ).strip()

            old_cwd = os.getcwd()
            try:
                os.chdir(repo)
                chunks, _ = cpr.get_diff_chunks(base_sha, head_ref=head_sha)
            finally:
                os.chdir(old_cwd)

            reviewed = [path for chunk_files, _ in chunks for path in chunk_files]
            self.assertNotIn(
                "coqui/packages/core/coqui_platform/assets/elevenlabs/libsamplerate.worklet.js",
                reviewed,
            )
            self.assertIn(
                "coqui/packages/core/coqui_platform/assets/elevenlabs/LICENSE",
                reviewed,
            )
            self.assertIn(
                "coqui/packages/core/coqui_platform/assets/elevenlabs/sub/nested.worklet.js",
                reviewed,
            )
            self.assertIn(
                "coqui/packages/core/coqui_platform/lib/src/web/el_conv.dart",
                reviewed,
            )

    def test_generated_dictionary_tsv_excluded_narrowly(self) -> None:
        import os
        import subprocess
        import tempfile
        from pathlib import Path

        self.assertIn(":(exclude)coqui/app/assets/dictionary/*.tsv", cpr.DIFF_EXCLUDES)
        self.assertNotIn(":(exclude)coqui/app/assets/dictionary/*", cpr.DIFF_EXCLUDES)
        self.assertNotIn(":(exclude)coqui/app/assets/dictionary/", cpr.DIFF_EXCLUDES)

        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            env = {
                **os.environ,
                "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            }
            subprocess.run(["git", "init", "-q", "-b", "main"], cwd=repo, env=env, check=True)
            (repo / "README.md").write_text("base\n", encoding="utf-8")
            subprocess.run(["git", "add", "README.md"], cwd=repo, env=env, check=True)
            subprocess.run(["git", "commit", "-q", "-m", "base"], cwd=repo, env=env, check=True)
            base_sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=repo, text=True
            ).strip()

            tsv_marker = "zzgeneratedtsvmarker"
            dart_marker = "dictionaryLookupMarker"
            files = {
                "coqui/app/assets/dictionary/es-en.tsv": f"hola\thello\n{tsv_marker}\tx\n",
                "coqui/app/assets/dictionary/NOTICE.md": "notice\n",
                "coqui/app/assets/dictionary/README.txt": "readme\n",
                "coqui/packages/features/feature_words/lib/src/dictionary_lookup.dart": f"// {dart_marker}\n",
                "coqui/tool/make_dictionary.py": "# generator\n",
            }
            for rel, content in files.items():
                p = repo / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(content, encoding="utf-8")
            subprocess.run(["git", "add", "."], cwd=repo, env=env, check=True)
            subprocess.run(["git", "commit", "-q", "-m", "head"], cwd=repo, env=env, check=True)
            head_sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=repo, text=True
            ).strip()

            old_cwd = os.getcwd()
            try:
                os.chdir(repo)
                chunks, _ = cpr.get_diff_chunks(base_sha, head_ref=head_sha)
            finally:
                os.chdir(old_cwd)

            reviewed = [path for chunk_files, _ in chunks for path in chunk_files]
            text = "\n".join(chunk_text for _, chunk_text in chunks)
            self.assertNotIn("coqui/app/assets/dictionary/es-en.tsv", reviewed)
            for kept in (
                "coqui/app/assets/dictionary/NOTICE.md",
                "coqui/app/assets/dictionary/README.txt",
                "coqui/packages/features/feature_words/lib/src/dictionary_lookup.dart",
                "coqui/tool/make_dictionary.py",
            ):
                self.assertIn(kept, reviewed)
            self.assertIn(dart_marker, text)
            self.assertNotIn(tsv_marker, text)

    PRUEBA_EXCLUDED = [
        "prueba/main.dart.js",
        "prueba/assets/NOTICES",
        "prueba/canvaskit/canvaskit.js",
        "prueba/canvaskit/chromium/canvaskit.js",
    ]
    PRUEBA_REVIEWED = [
        "prueba/index.html",
        "prueba/flutter.js",
        "prueba/flutter_bootstrap.js",
        "prueba/coqui_meter.js",
        "prueba/manifest.json",
        "prueba/assets/FontManifest.json",
        "prueba/canvaskit/canvaskit.wasm",
        "main.dart.js",
        "coqui/app/web/main.dart.js",
        "historia/NOTICES",
    ]

    def _reviewed_paths(self, *, delete: bool) -> list:
        import os
        import subprocess
        import tempfile
        from pathlib import Path

        files = self.PRUEBA_EXCLUDED + self.PRUEBA_REVIEWED
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            env = {
                **os.environ,
                "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            }

            def git(*args: str) -> None:
                subprocess.run(["git", *args], cwd=repo, env=env, check=True)

            def write_all() -> None:
                for rel in files:
                    p = repo / rel
                    p.parent.mkdir(parents=True, exist_ok=True)
                    p.write_text("x\n", encoding="utf-8")

            git("init", "-q", "-b", "main")
            (repo / "README.md").write_text("base\n", encoding="utf-8")
            if delete:
                write_all()
            git("add", ".")
            git("commit", "-q", "-m", "base")
            base_sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=repo, text=True
            ).strip()
            if delete:
                for rel in files:
                    (repo / rel).unlink()
            else:
                write_all()
            git("add", "-A")
            git("commit", "-q", "-m", "head")
            head_sha = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=repo, text=True
            ).strip()

            old_cwd = os.getcwd()
            try:
                os.chdir(repo)
                chunks, _ = cpr.get_diff_chunks(base_sha, head_ref=head_sha)
            finally:
                os.chdir(old_cwd)
        return [path for chunk_files, _ in chunks for path in chunk_files]

    def _assert_prueba_split(self, reviewed: list) -> None:
        for rel in self.PRUEBA_EXCLUDED:
            self.assertNotIn(rel, reviewed)
        for rel in self.PRUEBA_REVIEWED:
            self.assertIn(rel, reviewed)

    def test_generated_prueba_build_artifacts_excluded_narrowly(self) -> None:
        self._assert_prueba_split(self._reviewed_paths(delete=False))

    def test_generated_prueba_build_artifacts_excluded_on_deletion(self) -> None:
        self._assert_prueba_split(self._reviewed_paths(delete=True))

    def test_prueba_excludes_listed_and_not_blanket(self) -> None:
        for entry in (
            ":(exclude)prueba/main.dart.js",
            ":(exclude)prueba/assets/NOTICES",
            ":(exclude)prueba/canvaskit/*.js",
        ):
            self.assertIn(entry, cpr.DIFF_EXCLUDES)
        for blanket in (
            ":(exclude)prueba/*",
            ":(exclude)prueba/**",
            ":(exclude)prueba/",
            ":(exclude)prueba",
        ):
            self.assertNotIn(blanket, cpr.DIFF_EXCLUDES)


class AuthorAndBuildBumpSkipTests(unittest.TestCase):
    def test_workflow_dispatch_never_skips(self) -> None:
        skip, cat, _ = cpr.should_skip_claude_review(
            event_name="workflow_dispatch",
            repo="salimocasio-dev/field-notes",
            pr_number="900",
            pr_title="Publish Build 27",
            pr_body="",
            head_ref="publish/build-27",
            pr_labels=["agent:claude"],
            changed_files=["coqui/BUILD"],
            gh_token="tok",
        )
        self.assertFalse(skip)
        self.assertEqual(cat, "run")

    def test_build_bump_only_skips_narrowly(self) -> None:
        skip, cat, _ = cpr.should_skip_claude_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="897",
            pr_title="Publish Build 26 (bump coqui/BUILD 25 -> 26)",
            pr_body="",
            head_ref="publish/build-26",
            pr_labels=[],
            changed_files=["coqui/BUILD"],
            gh_token="tok",
        )
        self.assertTrue(skip)
        self.assertEqual(cat, "build-bump")

        # Extra file on publish/build-* branch must NOT skip
        skip_extra, _, _ = cpr.should_skip_claude_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="898",
            pr_title="Publish Build 26",
            pr_body="",
            head_ref="publish/build-26",
            pr_labels=[],
            changed_files=["coqui/BUILD", "coqui/app/lib/main.dart"],
            gh_token="tok",
        )
        self.assertFalse(skip_extra)

        # Non-publish branch touching coqui/BUILD must NOT skip
        skip_other_branch, _, _ = cpr.should_skip_claude_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="899",
            pr_title="Edit build",
            pr_body="",
            head_ref="lane/app/899",
            pr_labels=[],
            changed_files=["coqui/BUILD"],
            gh_token="tok",
            issue_fetcher=lambda _n: {"number": 899, "labels": [{"name": "agent:gemini"}]},
            comments_fetcher=lambda _n: [],
        )
        self.assertFalse(skip_other_branch)

    def test_claude_authored_pr_skips_self_review(self) -> None:
        skip, cat, reason = cpr.should_skip_claude_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="901",
            pr_title="#888 coqui_ui: fix tab bar",
            pr_body="Closes #888",
            head_ref="lane/coqui_ui/888",
            pr_labels=[],
            changed_files=["coqui/packages/core/coqui_ui/lib/tab.dart"],
            gh_token="tok",
            issue_fetcher=lambda _n: {"number": 888, "labels": [{"name": "agent:any"}]},
            comments_fetcher=lambda _n: [
                {
                    "id": 1,
                    "created_at": "2026-12-04T10:00:00Z",
                    "user": {"login": "salimocasio-dev"},
                    "body": "IN REVIEW claude\nPR #901",
                }
            ],
        )
        self.assertTrue(skip)
        self.assertEqual(cat, "self-review")
        self.assertIn("issue #888", reason)

    def test_codex_authored_pr_skips_unless_contracts_or_disabled(self) -> None:
        kwargs = dict(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="902",
            pr_title="#858 coqui_testing: streak day",
            pr_body="Closes #858",
            head_ref="lane/coqui_testing/858",
            pr_labels=[],
            changed_files=["coqui/packages/core/coqui_testing/lib/fake.dart"],
            gh_token="tok",
            issue_fetcher=lambda _n: {"number": 858, "labels": [{"name": "agent:codex"}]},
            comments_fetcher=lambda _n: [],
        )
        skip_default, cat, _ = cpr.should_skip_claude_review(**kwargs)
        self.assertTrue(skip_default)
        self.assertEqual(cat, "codex-covered-by-gemini")

        skip_disabled, _, _ = cpr.should_skip_claude_review(skip_codex_prs=False, **kwargs)
        self.assertFalse(skip_disabled)

        skip_contracts, _, _ = cpr.should_skip_claude_review(
            **{
                **kwargs,
                "changed_files": ["coqui/packages/core/coqui_contracts/lib/voice.dart"],
            }
        )
        self.assertFalse(skip_contracts)

    def test_gemini_and_unattributed_prs_always_run(self) -> None:
        skip_gem, _, _ = cpr.should_skip_claude_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="903",
            pr_title="#884 feature_town: map",
            pr_body="Closes #884",
            head_ref="lane/feature_town/884",
            pr_labels=[],
            changed_files=["coqui/packages/features/feature_town/lib/map.dart"],
            gh_token="tok",
            issue_fetcher=lambda _n: {"number": 884, "labels": [{"name": "agent:gemini"}]},
            comments_fetcher=lambda _n: [],
        )
        self.assertFalse(skip_gem)

        skip_unlinked, _, _ = cpr.should_skip_claude_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="904",
            pr_title="Ad-hoc PR",
            pr_body="No linked issue",
            head_ref="ci/some-fix",
            pr_labels=[],
            changed_files=[".github/workflows/coqui.yml"],
            gh_token="tok",
        )
        self.assertFalse(skip_unlinked)


class DiffHashCacheTests(unittest.TestCase):
    def test_fingerprint_changes_on_diff_files_model_or_prompt(self) -> None:
        base = cpr.compute_review_fingerprint(
            model="claude-opus-5-5",
            system_prompt=cpr.SYSTEM_PROMPT,
            changed_files=["a.dart"],
            chunks=[(["a.dart"], "+hello\n")],
        )
        same = cpr.compute_review_fingerprint(
            model="claude-opus-5-5",
            system_prompt=cpr.SYSTEM_PROMPT,
            changed_files=["a.dart"],
            chunks=[(["a.dart"], "+hello\n")],
        )
        self.assertEqual(base, same)
        self.assertEqual(len(base), 64)

        self.assertNotEqual(
            base,
            cpr.compute_review_fingerprint(
                model="claude-sonnet-4-6",
                system_prompt=cpr.SYSTEM_PROMPT,
                changed_files=["a.dart"],
                chunks=[(["a.dart"], "+hello\n")],
            ),
        )
        self.assertNotEqual(
            base,
            cpr.compute_review_fingerprint(
                model="claude-opus-5-5",
                system_prompt=cpr.SYSTEM_PROMPT + " extra",
                changed_files=["a.dart"],
                chunks=[(["a.dart"], "+hello\n")],
            ),
        )
        self.assertNotEqual(
            base,
            cpr.compute_review_fingerprint(
                model="claude-opus-5-5",
                system_prompt=cpr.SYSTEM_PROMPT,
                changed_files=["a.dart", "img.png"],
                chunks=[(["a.dart"], "+hello\n")],
            ),
        )
        self.assertNotEqual(
            base,
            cpr.compute_review_fingerprint(
                model="claude-opus-5-5",
                system_prompt=cpr.SYSTEM_PROMPT,
                changed_files=["a.dart"],
                chunks=[(["a.dart"], "+hello world\n")],
            ),
        )

    def test_match_cached_passing_review_reuses_and_does_not_stack_banner(self) -> None:
        h = "a" * 64
        review_body = "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None"
        initial = cpr.format_comment_body(
            review_body,
            model_name="claude-opus-5-5",
            head_sha="1111111111111111111111111111111111111111",
            diff_sha256=h,
            origin_sha="1111111111111111111111111111111111111111",
            cached=False,
        )
        hit1 = cpr.match_cached_passing_review(initial, h)
        self.assertIsNotNone(hit1)
        body1, origin1, prev1 = hit1
        self.assertEqual(body1, review_body)
        self.assertEqual(origin1, "1111111111111111111111111111111111111111")
        self.assertEqual(prev1, "1111111111111111111111111111111111111111")

        # Simulate second merge-main hit on an already-cached comment
        cached_comment = cpr.format_comment_body(
            body1,
            model_name="claude-opus-5-5",
            head_sha="2222222222222222222222222222222222222222",
            diff_sha256=h,
            origin_sha=origin1,
            cached=True,
        )
        self.assertEqual(cached_comment.count("> _Cached:"), 1)
        hit2 = cpr.match_cached_passing_review(cached_comment, h)
        self.assertIsNotNone(hit2)
        body2, origin2, prev2 = hit2
        self.assertEqual(body2, review_body)
        self.assertEqual(origin2, "1111111111111111111111111111111111111111")
        self.assertEqual(prev2, "2222222222222222222222222222222222222222")

    def test_match_cached_rejects_blockers_mismatched_hash_and_legacy_comments(self) -> None:
        h = "b" * 64
        failing = cpr.format_comment_body(
            "- **Verdict:** CHANGES REQUESTED\n- **Blockers:**\n  - Bug\n- **Warnings / Notes:** None",
            model_name="claude-opus-5-5",
            head_sha="1111111111111111111111111111111111111111",
            diff_sha256=h,
            origin_sha="1111111111111111111111111111111111111111",
        )
        self.assertIsNone(cpr.match_cached_passing_review(failing, h))

        passing = cpr.format_comment_body(
            "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None",
            model_name="claude-opus-5-5",
            head_sha="1111111111111111111111111111111111111111",
            diff_sha256=h,
            origin_sha="1111111111111111111111111111111111111111",
        )
        self.assertIsNone(cpr.match_cached_passing_review(passing, "c" * 64))

        legacy = (
            f"{cpr.MARKER}\n### Claude API Independent Review (`claude-opus-5-5`)\n"
            "**Reviewed commit:** `1111111`\n\n"
            "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None"
        )
        self.assertIsNone(cpr.match_cached_passing_review(legacy, h))


class MainEndToEndCacheAndSkipTests(unittest.TestCase):
    def test_merge_main_hits_diff_cache_without_calling_claude_and_code_edit_invalidates(self) -> None:
        import os
        import subprocess
        import tempfile
        from unittest import mock

        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            env_git = {
                **os.environ,
                "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            }

            def git(*args: str) -> str:
                return subprocess.check_output(
                    ["git", *args], cwd=repo, env=env_git, text=True
                ).strip()

            git("init", "-q", "-b", "main")
            (repo / "README.md").write_text("init\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-q", "-m", "base")
            main1 = git("rev-parse", "HEAD")

            # Feature branch makes 1 code commit
            git("checkout", "-q", "-b", "lane/feature_town/500")
            (repo / "town.dart").write_text("void main() {}\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-q", "-m", "feat: town")
            pr_head1 = git("rev-parse", "HEAD")

            # Unrelated commit lands on main
            git("checkout", "-q", "main")
            (repo / "other.dart").write_text("// unrelated lane\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-q", "-m", "other lane")
            main2 = git("rev-parse", "HEAD")

            # Feature branch merges main cleanly (PR diff unchanged!)
            git("checkout", "-q", "lane/feature_town/500")
            git("merge", "-q", "--no-ff", "main", "-m", "Merge branch 'main'")
            pr_head2 = git("rev-parse", "HEAD")

            # Feature branch pushes an actual code change (PR diff changes!)
            (repo / "town.dart").write_text("void main() { print(1); }\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-q", "-m", "fix: print")
            pr_head3 = git("rev-parse", "HEAD")

            stored_comments: list[dict] = []
            claude_calls: list[str] = []

            def fake_gh(url: str, _token: str, method: str = "GET", body: dict | None = None):
                if url.endswith("/pulls/700"):
                    return {
                        "number": 700,
                        "title": "#500 feature_town: test",
                        "body": "Closes #500",
                        "labels": [],
                        "base": {"ref": "main", "sha": main2},
                        "head": {
                            "ref": "lane/feature_town/500",
                            "sha": pr_head2,
                            "repo": {"full_name": "salimocasio-dev/field-notes"},
                        },
                    }
                if "/issues/500/comments" in url:
                    return []
                if url.endswith("/issues/500"):
                    return {"number": 500, "labels": [{"name": "agent:gemini"}]}
                if "/issues/700/comments" in url and method == "GET":
                    return list(stored_comments)
                if "/issues/700/comments" in url and method == "POST":
                    c = {"id": 42, "user": {"login": cpr.BOT_LOGIN}, "body": body["body"]}
                    stored_comments.append(c)
                    return c
                if "/issues/comments/42" in url and method == "PATCH":
                    stored_comments[0]["body"] = body["body"]
                    return stored_comments[0]
                raise AssertionError(f"Unexpected gh_request: {method} {url}")

            def fake_claude(_api_key: str, _model: str, prompt: str) -> str:
                claude_calls.append(prompt)
                return "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None"

            def run_review(base_sha: str, head_sha: str, event_name: str = "pull_request") -> int:
                git("branch", "-f", "pr_head", head_sha)
                run_env = {
                    "ANTHROPIC_API_KEY": "sk-test",
                    "GITHUB_TOKEN": "gh-test",
                    "GITHUB_REPOSITORY": "salimocasio-dev/field-notes",
                    "GITHUB_EVENT_NAME": event_name,
                    "PR_NUMBER": "700",
                    "PR_BASE_REF": "main",
                    "PR_BASE_SHA": base_sha,
                    "PR_HEAD_SHA": head_sha,
                    "PR_HEAD_REF": "lane/feature_town/500",
                    "PR_TITLE": "#500 feature_town: test",
                    "PR_BODY": "Closes #500",
                    "PR_LABELS": "[]",
                    "CLAUDE_MODEL": "claude-opus-5-5",
                }
                old_cwd = os.getcwd()
                try:
                    os.chdir(repo)
                    with (
                        mock.patch.dict(os.environ, run_env, clear=True),
                        mock.patch.object(cpr, "gh_request", side_effect=fake_gh),
                        mock.patch.object(cpr, "call_claude", side_effect=fake_claude),
                    ):
                        return cpr.main()
                finally:
                    os.chdir(old_cwd)

            # Run 1: initial commit -> calls Claude once
            self.assertEqual(run_review(main1, pr_head1), 0)
            self.assertEqual(len(claude_calls), 1)
            self.assertIn(f"**Reviewed commit:** `{pr_head1}`", stored_comments[0]["body"])

            # Run 2: clean merge from main -> CACHE HIT, 0 new Claude calls, commit SHA updated!
            self.assertEqual(run_review(main2, pr_head2), 0)
            self.assertEqual(len(claude_calls), 1)
            self.assertIn(f"**Reviewed commit:** `{pr_head2}`", stored_comments[0]["body"])
            self.assertIn("> _Cached:", stored_comments[0]["body"])

            # Run 3: manual workflow_dispatch on same unchanged diff -> forces fresh Claude call!
            self.assertEqual(run_review(main2, pr_head2, event_name="workflow_dispatch"), 0)
            self.assertEqual(len(claude_calls), 2)
            self.assertNotIn("> _Cached:", stored_comments[0]["body"])

            # Run 4: real code change -> cache miss, calls Claude again!
            self.assertEqual(run_review(main2, pr_head3), 0)
            self.assertEqual(len(claude_calls), 3)
            self.assertIn(f"**Reviewed commit:** `{pr_head3}`", stored_comments[0]["body"])

    def test_main_skips_claude_authored_pr_without_calling_claude(self) -> None:
        import os
        import subprocess
        import tempfile
        from unittest import mock

        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            summary_file = repo / "summary.md"
            env_git = {
                **os.environ,
                "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            }

            def git(*args: str) -> str:
                return subprocess.check_output(
                    ["git", *args], cwd=repo, env=env_git, text=True
                ).strip()

            git("init", "-q", "-b", "main")
            (repo / "README.md").write_text("init\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-q", "-m", "base")
            base_sha = git("rev-parse", "HEAD")

            git("checkout", "-q", "-b", "lane/coqui_ui/888")
            (repo / "tab.dart").write_text("// claude edit\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-q", "-m", "feat: tab")
            head_sha = git("rev-parse", "HEAD")
            git("branch", "-f", "pr_head", head_sha)

            run_env = {
                "ANTHROPIC_API_KEY": "sk-test",
                "GITHUB_TOKEN": "gh-test",
                "GITHUB_REPOSITORY": "salimocasio-dev/field-notes",
                "GITHUB_EVENT_NAME": "pull_request",
                "GITHUB_STEP_SUMMARY": str(summary_file),
                "PR_NUMBER": "889",
                "PR_BASE_REF": "main",
                "PR_BASE_SHA": base_sha,
                "PR_HEAD_SHA": head_sha,
                "PR_HEAD_REF": "lane/coqui_ui/888",
                "PR_TITLE": "#888 coqui_ui: fix tab",
                "PR_BODY": "Closes #888",
                "PR_LABELS": '["agent:claude"]',
            }
            old_cwd = os.getcwd()
            try:
                os.chdir(repo)
                with (
                    mock.patch.dict(os.environ, run_env, clear=True),
                    mock.patch.object(
                        cpr, "call_claude", side_effect=AssertionError("should not bill Claude")
                    ),
                ):
                    rc = cpr.main()
            finally:
                os.chdir(old_cwd)

            self.assertEqual(rc, 0)
            self.assertIn("Not a review pass", summary_file.read_text(encoding="utf-8"))

    def test_workflow_keeps_opus_default_and_passes_filter_env(self) -> None:
        wf = (
            Path(__file__).resolve().parents[1] / "workflows" / "claude-pr-review.yml"
        ).read_text(encoding="utf-8")
        self.assertIn("vars.CLAUDE_MODEL || 'claude-opus-5-5'", wf)
        self.assertIn("workflow_dispatch:", wf)
        self.assertNotIn("pull_request_target:", wf)
        self.assertIn("!github.event.pull_request.draft", wf)
        self.assertIn("issues: read", wf)
        self.assertIn("GITHUB_EVENT_NAME:", wf)
        self.assertIn("PR_HEAD_REF:", wf)
        self.assertIn("PR_LABELS:", wf)
        self.assertIn("CLAUDE_SKIP_CODEX_PRS:", wf)


if __name__ == "__main__":
    unittest.main()
