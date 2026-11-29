#!/usr/bin/env python3
"""Unit tests for .github/scripts/gemini_pr_review.py using Python stdlib only."""
from __future__ import annotations

import io
import json
import sys
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gemini_pr_review as gpr


class ExtractLinkedIssueNumbersTests(unittest.TestCase):
    def test_extracts_closing_keywords_title_and_branch_deduplicated(self) -> None:
        issues = gpr.extract_linked_issue_numbers(
            pr_title="#42 Add Gemini API reviewer",
            pr_body="Closes #42\nFixes: #77\nSee also #999 for background.",
            head_ref="lane/feature_words/42",
        )
        self.assertEqual(issues, [42, 77])

    def test_ignores_other_repo_closing_reference_and_matches_same_repo(self) -> None:
        issues = gpr.extract_linked_issue_numbers(
            pr_title="Misc fix",
            pr_body=(
                "Closes other-org/other-repo#12\n"
                "Resolves salimocasio-dev/field-notes#88"
            ),
            head_ref="ci/gemini-pr-review",
            repo="salimocasio-dev/field-notes",
        )
        self.assertEqual(issues, [88])

    def test_extracts_story_and_contracts_branch_numbers(self) -> None:
        self.assertEqual(
            gpr.extract_linked_issue_numbers("No hash", "No body", head_ref="story/171"),
            [171],
        )
        self.assertEqual(
            gpr.extract_linked_issue_numbers("No hash", "No body", head_ref="contracts/310"),
            [310],
        )
        self.assertEqual(
            gpr.extract_linked_issue_numbers("No hash", "No body", head_ref="ci/gemini-pr-review"),
            [],
        )


class DetectAgentTests(unittest.TestCase):
    def test_detect_agent_from_labels_ignores_any_and_conflicts(self) -> None:
        self.assertEqual(gpr.detect_agent_from_labels(["type:story", "agent:gemini"]), "gemini")
        self.assertEqual(gpr.detect_agent_from_labels(["agent:claude", "status:ready"]), "claude")
        self.assertIsNone(gpr.detect_agent_from_labels(["agent:any"]))
        self.assertIsNone(gpr.detect_agent_from_labels(["agent:gemini", "agent:claude"]))
        self.assertIsNone(gpr.detect_agent_from_labels([]))

    def test_trusted_claim_and_in_review_override_agent_any(self) -> None:
        comments = [
            {
                "id": 1,
                "created_at": "2026-11-28T10:00:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "CLAIM gemini\nBranch: `lane/feature_words/12`",
            }
        ]
        agent, reason = gpr.detect_issue_agent(
            labels=["agent:any", "status:claimed"],
            comments=comments,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertEqual(agent, "gemini")
        self.assertEqual(reason, "CLAIM gemini")

    def test_untrusted_external_commenter_cannot_spoof_claim_gemini(self) -> None:
        comments = [
            {
                "id": 1,
                "created_at": "2026-11-28T10:00:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "CLAIM claude\nBranch: `lane/feature_words/12`",
            },
            {
                "id": 2,
                "created_at": "2026-11-28T10:05:00Z",
                "user": {"login": "random-external-user"},
                "body": "CLAIM gemini\nBranch: `lane/feature_words/12`",
            },
        ]
        agent, reason = gpr.detect_issue_agent(
            labels=["agent:any"],
            comments=comments,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertEqual(agent, "claude")
        self.assertEqual(reason, "CLAIM claude")

    def test_release_clears_prior_claim_and_falls_back_to_label(self) -> None:
        comments = [
            {
                "id": 1,
                "created_at": "2026-11-28T10:00:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "CLAIM gemini\nBranch: `lane/feature_words/12`",
            },
            {
                "id": 2,
                "created_at": "2026-11-28T10:30:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "RELEASE gemini\nStopping for now",
            },
        ]
        agent, _ = gpr.detect_issue_agent(
            labels=["agent:any"],
            comments=comments,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertIsNone(agent)

        agent_with_label, reason = gpr.detect_issue_agent(
            labels=["agent:claude"],
            comments=comments,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertEqual(agent_with_label, "claude")
        self.assertEqual(reason, "label agent:claude")

    def test_reclaim_by_different_agent_uses_newest_claim(self) -> None:
        comments = [
            {
                "id": 1,
                "created_at": "2026-11-28T10:00:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "CLAIM gemini\nBranch: `lane/feature_words/12`",
            },
            {
                "id": 2,
                "created_at": "2026-11-28T10:30:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "RELEASE gemini\nHandoff",
            },
            {
                "id": 3,
                "created_at": "2026-11-28T11:00:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "CLAIM claude\nBranch: `lane/feature_words/12`",
            },
        ]
        agent, reason = gpr.detect_issue_agent(
            labels=["agent:any"],
            comments=comments,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertEqual(agent, "claude")
        self.assertEqual(reason, "CLAIM claude")

    def test_in_review_for_matching_pr_and_needs_salim_clearing(self) -> None:
        comments = [
            {
                "id": 1,
                "created_at": "2026-11-28T10:00:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "IN REVIEW claude\nPR #50. Reviewer: another company.",
            },
            {
                "id": 2,
                "created_at": "2026-11-28T10:15:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "IN REVIEW gemini\nPR #500. Reviewer: another company.",
            },
        ]
        # Exact PR #50 match must NOT collide with PR #500
        agent, reason = gpr.detect_issue_agent(
            labels=["agent:any"],
            comments=comments,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertEqual(agent, "claude")
        self.assertIn("PR #50", reason)

        # NEEDS SALIM from a different agent does NOT clear claude's PR #50 match
        comments_other_clear = [
            *comments,
            {
                "id": 3,
                "created_at": "2026-11-28T10:30:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "NEEDS SALIM (gemini)\nNeed product call.",
            },
        ]
        agent_still_claude, _ = gpr.detect_issue_agent(
            labels=["agent:any"],
            comments=comments_other_clear,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertEqual(agent_still_claude, "claude")

        # NEEDS SALIM from claude clears claude's own claim & PR match
        comments_cleared = [
            *comments_other_clear,
            {
                "id": 4,
                "created_at": "2026-11-28T10:35:00Z",
                "user": {"login": "salimocasio-dev"},
                "body": "NEEDS SALIM (claude)\nWaiting on Salim.",
            },
        ]
        agent_cleared, _ = gpr.detect_issue_agent(
            labels=["agent:any"],
            comments=comments_cleared,
            trusted_logins={"salimocasio-dev"},
            pr_number="50",
        )
        self.assertIsNone(agent_cleared)


class ShouldSkipForSelfReviewTests(unittest.TestCase):
    def test_workflow_dispatch_never_skips(self) -> None:
        skip, _ = gpr.should_skip_for_self_review(
            event_name="workflow_dispatch",
            repo="salimocasio-dev/field-notes",
            pr_number="100",
            pr_title="#10 Test",
            pr_body="Closes #10",
            head_ref="lane/feature_words/10",
            pr_labels=["agent:gemini"],
            gh_token="tok",
        )
        self.assertFalse(skip)

    def test_pr_label_gemini_skips_and_claude_runs(self) -> None:
        skip_gem, reason_gem = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="100",
            pr_title="Ad-hoc infra PR",
            pr_body="",
            head_ref="ci/gemini-pr-review",
            pr_labels=["agent:gemini"],
            gh_token="tok",
        )
        self.assertTrue(skip_gem)
        self.assertIn("agent:gemini", reason_gem)

        skip_cl, reason_cl = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="101",
            pr_title="Ad-hoc Claude PR",
            pr_body="",
            head_ref="ci/something",
            pr_labels=["agent:claude"],
            gh_token="tok",
        )
        self.assertFalse(skip_cl)
        self.assertIn("agent:claude", reason_cl)

    def test_linked_issue_claimed_by_gemini_skips(self) -> None:
        skip, reason = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="200",
            pr_title="#55 Add test",
            pr_body="Closes #55",
            head_ref="lane/feature_words/55",
            pr_labels=[],
            gh_token="tok",
            issue_fetcher=lambda n: {"number": n, "labels": [{"name": "agent:any"}]},
            comments_fetcher=lambda n: [
                {
                    "id": 10,
                    "created_at": "2026-11-29T01:00:00Z",
                    "user": {"login": "salimocasio-dev"},
                    "body": "CLAIM gemini\nBranch: `lane/feature_words/55`",
                }
            ],
        )
        self.assertTrue(skip)
        self.assertIn("issue #55", reason)

    def test_linked_issue_claimed_by_claude_runs(self) -> None:
        skip, _ = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="201",
            pr_title="#56 Fix contracts",
            pr_body="Closes #56",
            head_ref="contracts/56",
            pr_labels=[],
            gh_token="tok",
            issue_fetcher=lambda n: {"number": n, "labels": [{"name": "agent:claude"}]},
            comments_fetcher=lambda n: [],
        )
        self.assertFalse(skip)

    def test_mixed_or_unattributed_prs_fail_open_and_run(self) -> None:
        # Unlinked PR fails open
        skip_unlinked, _ = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="202",
            pr_title="Fix CI",
            pr_body="No linked issue",
            head_ref="ci/fix",
            pr_labels=[],
            gh_token="tok",
        )
        self.assertFalse(skip_unlinked)

        # Mixed linked issues (one gemini, one claude) fail open
        issues = {
            10: {"number": 10, "labels": [{"name": "agent:gemini"}]},
            11: {"number": 11, "labels": [{"name": "agent:claude"}]},
        }
        skip_mixed, _ = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="203",
            pr_title="#10 Combined",
            pr_body="Closes #10\nCloses #11",
            head_ref="story/10",
            pr_labels=[],
            gh_token="tok",
            issue_fetcher=lambda n: issues[n],
            comments_fetcher=lambda n: [],
        )
        self.assertFalse(skip_mixed)

    def test_github_api_error_fails_open(self) -> None:
        def _boom(_n: int):
            raise urllib.error.HTTPError(
                "https://api.github.com", 500, "err", {}, io.BytesIO(b"")
            )

        skip, _ = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="204",
            pr_title="#10 Test",
            pr_body="Closes #10",
            head_ref="lane/feature_words/10",
            pr_labels=[],
            gh_token="tok",
            issue_fetcher=_boom,
            comments_fetcher=lambda n: [],
        )
        self.assertFalse(skip)

    def test_linked_issue_404_ignored_and_comment_fetch_error_fails_open(self) -> None:
        def _fetch_issue(n: int):
            if n == 404:
                raise urllib.error.HTTPError(
                    "https://api.github.com", 404, "not found", {}, io.BytesIO(b"")
                )
            return {"number": n, "labels": [{"name": "agent:gemini"}]}

        skip_with_404, reason = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="205",
            pr_title="#404 Ignore missing issue",
            pr_body="Closes #404\nCloses #12",
            head_ref="lane/feature_words/12",
            pr_labels=[],
            gh_token="tok",
            issue_fetcher=_fetch_issue,
            comments_fetcher=lambda n: [],
        )
        self.assertTrue(skip_with_404)
        self.assertIn("issue #12", reason)

        def _comments_boom(_n: int):
            raise urllib.error.HTTPError(
                "https://api.github.com", 502, "bad gw", {}, io.BytesIO(b"")
            )

        skip_comment_err, _ = gpr.should_skip_for_self_review(
            event_name="pull_request",
            repo="salimocasio-dev/field-notes",
            pr_number="206",
            pr_title="#12 Test",
            pr_body="Closes #12",
            head_ref="lane/feature_words/12",
            pr_labels=[],
            gh_token="tok",
            issue_fetcher=lambda n: {"number": n, "labels": [{"name": "agent:gemini"}]},
            comments_fetcher=_comments_boom,
        )
        self.assertFalse(skip_comment_err)


class ExtractInteractionTextAndCallTests(unittest.TestCase):
    def test_extracts_steps_model_output_text_and_skips_thoughts(self) -> None:
        data = {
            "status": "completed",
            "steps": [
                {
                    "type": "user_input",
                    "content": [{"type": "text", "text": "prompt"}],
                },
                {
                    "type": "model_output",
                    "content": [
                        {"type": "thought", "summary": "thinking..."},
                        {
                            "type": "text",
                            "text": "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None",
                        },
                    ],
                },
            ],
        }
        text = gpr.extract_interaction_text(data)
        self.assertEqual(
            text,
            "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None",
        )

    def test_extracts_legacy_outputs_fallback(self) -> None:
        data = {
            "status": "completed",
            "outputs": [
                {"type": "thought", "text": "internal"},
                {"type": "text", "text": "- **Verdict:** COMMENT\n- **Blockers:** None"},
            ],
        }
        self.assertEqual(
            gpr.extract_interaction_text(data),
            "- **Verdict:** COMMENT\n- **Blockers:** None",
        )

    def test_failed_status_or_empty_text_raises(self) -> None:
        with self.assertRaises(RuntimeError):
            gpr.extract_interaction_text({"status": "failed", "errors": [{"message": "boom"}]})
        with self.assertRaisesRegex(RuntimeError, "max_output_tokens"):
            gpr.extract_interaction_text({"status": "incomplete", "steps": []})
        with self.assertRaises(RuntimeError):
            gpr.extract_interaction_text({"status": "completed", "steps": []})

    def test_call_gemini_sends_header_key_and_expected_payload(self) -> None:
        captured: dict[str, object] = {}

        class _FakeResp:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self) -> bytes:
                return json.dumps(
                    {
                        "status": "completed",
                        "steps": [
                            {
                                "type": "model_output",
                                "content": [
                                    {
                                        "type": "text",
                                        "text": "- **Verdict:** APPROVE\n- **Blockers:** None\n- **Warnings / Notes:** None",
                                    }
                                ],
                            }
                        ],
                    }
                ).encode("utf-8")

        def _fake_urlopen(req, timeout=0):
            captured["url"] = req.full_url
            captured["headers"] = {k.lower(): v for k, v in req.header_items()}
            captured["body"] = json.loads(req.data.decode("utf-8"))
            captured["timeout"] = timeout
            return _FakeResp()

        with mock.patch("urllib.request.urlopen", side_effect=_fake_urlopen):
            out = gpr.call_gemini("secret-test-key", "gemini-4-neon", "Review this diff")

        self.assertIn("APPROVE", out)
        self.assertEqual(captured["url"], gpr.GEMINI_API_URL)
        self.assertNotIn("secret-test-key", str(captured["url"]))
        headers = captured["headers"]
        self.assertIsInstance(headers, dict)
        self.assertEqual(headers["x-goog-api-key"], "secret-test-key")
        self.assertEqual(headers["api-revision"], gpr.GEMINI_API_REVISION)
        body = captured["body"]
        self.assertIsInstance(body, dict)
        self.assertEqual(body["model"], "gemini-4-neon")
        self.assertEqual(body["store"], False)
        self.assertEqual(body["input"], "Review this diff")
        self.assertIn("system_instruction", body)
        self.assertEqual(
            body["generation_config"],
            {"max_output_tokens": 16384, "thinking_level": "medium"},
        )

    def test_call_gemini_omits_thinking_level_when_default(self) -> None:
        captured: dict[str, object] = {}

        class _FakeResp:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self) -> bytes:
                return json.dumps(
                    {
                        "status": "completed",
                        "steps": [
                            {
                                "type": "model_output",
                                "content": [{"type": "text", "text": "- **Verdict:** APPROVE\n- **Blockers:** None"}],
                            }
                        ],
                    }
                ).encode("utf-8")

        def _fake_urlopen(req, timeout=0):
            captured["body"] = json.loads(req.data.decode("utf-8"))
            return _FakeResp()

        with mock.patch("urllib.request.urlopen", side_effect=_fake_urlopen):
            gpr.call_gemini("k", "gemini-4-neon", "hi", thinking_level="default")

        self.assertEqual(captured["body"]["generation_config"], {"max_output_tokens": 16384})

    def test_upsert_comment_creates_and_updates_marked_comment(self) -> None:
        calls: list[tuple[str, str, dict | None]] = []

        def _fake_gh(url: str, token: str, method: str = "GET", body: dict | None = None):
            calls.append((method, url, body))
            if method == "GET":
                return [
                    {
                        "id": 777,
                        "user": {"login": "github-actions[bot]"},
                        "body": f"{gpr.MARKER}\nold review",
                    }
                ]
            return {"id": 777}

        with mock.patch.object(gpr.cpr, "gh_request", side_effect=_fake_gh):
            gpr.upsert_comment(
                "salimocasio-dev/field-notes",
                "42",
                "tok",
                "- **Verdict:** APPROVE\n- **Blockers:** None",
                head_sha="abc1234",
                model_name="gemini-4-neon",
            )

        self.assertEqual(calls[-1][0], "PATCH")
        self.assertTrue(calls[-1][1].endswith("/issues/comments/777"))
        posted_body = calls[-1][2]["body"]
        self.assertIn(gpr.MARKER, posted_body)
        self.assertIn("`gemini-4-neon`", posted_body)
        self.assertIn("**Reviewed commit:** `abc1234`", posted_body)


class MainPathTests(unittest.TestCase):
    def test_main_missing_api_key_skips_and_writes_step_summary(self) -> None:
        import os
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            summary_file = Path(tmp) / "summary.md"
            with mock.patch.dict(
                os.environ,
                {"GEMINI_API_KEY": "", "GITHUB_STEP_SUMMARY": str(summary_file)},
                clear=False,
            ):
                rc = gpr.main()
            self.assertEqual(rc, 0)
            self.assertIn("Not a review pass", summary_file.read_text(encoding="utf-8"))

    def test_main_rejects_fork_pr_on_workflow_dispatch(self) -> None:
        import os

        env = {
            "GEMINI_API_KEY": "test-key",
            "GITHUB_TOKEN": "gh-tok",
            "GITHUB_REPOSITORY": "salimocasio-dev/field-notes",
            "GITHUB_EVENT_NAME": "workflow_dispatch",
            "PR_NUMBER": "99",
            "BASE_REF": "main",
            "PR_BASE_REF": "",
            "PR_BASE_SHA": "",
        }
        fake_pr = {
            "head": {"repo": {"full_name": "attacker/field-notes"}, "sha": "deadbeef", "ref": "x"},
            "base": {"ref": "main", "sha": "cafebabe"},
        }
        with (
            mock.patch.dict(os.environ, env, clear=True),
            mock.patch.object(gpr.cpr, "gh_request", return_value=fake_pr),
            mock.patch.object(gpr.subprocess, "run") as mock_run,
        ):
            rc = gpr.main()
        self.assertEqual(rc, 1)
        mock_run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
