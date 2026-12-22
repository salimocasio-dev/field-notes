#!/usr/bin/env python3
"""Tests for tools/launch.py. No GitHub or T3 calls.  Run: python3 tools/test_launch.py"""
import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))

import board  # noqa: E402
import launch  # noqa: E402


def story(n, lanes, agent="any", status="status:ready", extra=()):
    labels = ["type:story", status, *([f"agent:{agent}"] if agent is not None else []), *(f"lane:{l}" for l in lanes), *extra]
    return {"number": n, "title": f"Story {n}", "labels": [{"name": l} for l in labels]}


class ChooseAgent(unittest.TestCase):
    def test_optimal_lane_sets_are_valid_and_disjoint(self):
        known_lanes = set(board.load_lanes().lanes)
        sets = (launch.OPTIMAL_CLAUDE_LANES, launch.OPTIMAL_CODEX_LANES, launch.OPTIMAL_GEMINI_LANES)
        for i, a in enumerate(sets):
            self.assertLessEqual(a, known_lanes)
            for b in sets[i + 1:]:
                self.assertFalse(a & b)

    def test_every_next_lane_is_in_exactly_one_optimal_set(self):
        next_lanes = {l for l in board.load_lanes().lanes if l.startswith("next-")}
        self.assertEqual(len(next_lanes), 32)
        for lane in sorted(next_lanes):
            homes = [name for name, group in (
                ("claude", launch.OPTIMAL_CLAUDE_LANES),
                ("codex", launch.OPTIMAL_CODEX_LANES),
                ("gemini", launch.OPTIMAL_GEMINI_LANES),
            ) if lane in group]
            self.assertEqual(len(homes), 1, f"{lane} is in {homes}")

    def test_next_lane_routing_table(self):
        table = {
            "claude": ["next-contracts", "next-ui", "next-platform", "next-app", "next-workspace",
                       "next-caption-proxy", "next-call-relay", "next-quest-generator",
                       "next-release", "next-retirement", "next-visual-qa", "next-town-stage", "next-feature-town"],
            "codex": ["next-progress", "next-content", "next-world", "next-wiring", "next-testing",
                      "next-guardrails", "next-parity", "next-asset-pipeline",
                      "next-feature-review", "next-feature-check", "next-content-tools", "next-e2e"],
            "gemini": ["next-town-scenes", "next-town-overlays",
                       "next-feature-words", "next-feature-library", "next-feature-video",
                       "next-feature-profile", "next-feature-speaking"],
        }
        self.assertEqual(sum(len(v) for v in table.values()), 32)
        for expected, lane_list in table.items():
            for lane in lane_list:
                with self.subTest(lane=lane):
                    self.assertEqual(launch.choose_agent(story(1, [lane]), "optimal"), expected)

    def test_opus_plans_ui_design_and_other_claude_stories(self):
        cases = (
            (story(1, ["next-app"]), "optimal"),
            (story(2, ["next-contracts"]), "optimal"),
            (story(3, ["next-ui"]), "optimal"),
            (story(4, ["coqui_ui"]), "optimal"),
            (story(5, ["design"]), "optimal"),
            (story(6, ["next-ui"]), "claude"),
            (story(7, ["coqui_ui"]), "claude"),
            (story(8, ["next-ui", "next-workspace"], extra=["multi-package-ok"]), "optimal"),
            (story(9, ["next-visual-qa"]), "optimal"),
            (story(10, ["next-town-stage", "next-feature-town"], extra=["multi-package-ok"]), "optimal"),
            (story(11, ["docs"]), "optimal"),
        )
        for item, mode in cases:
            with self.subTest(n=item["number"]):
                agent, runner = launch.choose_runner(item, mode)
                self.assertEqual((agent, runner["model"], runner["planner"]), ("claude", "claude-opus-5-6", "Opus"))
                with patch.object(launch, "t3_bin", return_value="t3"):
                    cmd = launch.t3_start_command(agent, item, "/repo", runner=runner)
                self.assertIn("claude-opus-5-6", cmd)
                self.assertIn("effort=high", cmd)
        agent, runner = launch.choose_runner(story(12, ["next-ui"]), "codex")
        self.assertEqual(agent, "codex")
        self.assertEqual(launch.choose_runner(story(13, ["next-ui"], agent="gemini"), "optimal")[0], "gemini")

    def test_no_auto_merge_paragraph_in_every_agent_prompt(self):
        lane_map = board.load_lanes()
        for lane in ("next-contracts", "next-release", "next-retirement", "coqui_contracts", "github"):
            issue = story(1, [lane])
            for agent in launch.RUNNERS:
                text = launch.render_prompt(agent, issue, "b", lane_map=lane_map)
                self.assertIn(f"NO AUTO-MERGE: lane(s) {lane} are marked no_auto_merge in tools/lanes.json.", text)
                self.assertIn("Never run `gh pr merge` for this story.", text)
                self.assertIn("stop at Status WAITING ON MERGE so Salim merges.", text)
            text = launch.render_prompt("codex", issue, "b")  # default lane map, as in a live --agent codex run
            self.assertIn("NO AUTO-MERGE", text)
        for agent in launch.RUNNERS:
            self.assertNotIn("NO AUTO-MERGE", launch.render_prompt(agent, story(2, ["next-ui"]), "b", lane_map=lane_map))

    @patch.object(launch.subprocess, "run", side_effect=AssertionError("unexpected subprocess"))
    @patch.object(launch, "resolve_codex_provider", side_effect=AssertionError("unexpected settings discovery"))
    def test_prompt_preview_carries_no_auto_merge_even_under_agent_override(self, _d, _r):
        saved = (board.load_lanes, board.held_issues_from_github, board.open_issues)
        lanes_ = board.load_lanes()
        board.load_lanes = lambda: lanes_
        board.held_issues_from_github = lambda: []
        board.open_issues = lambda q: [story(1, ["next-contracts"]), story(2, ["next-ui"])]
        try:
            for mode in ("codex", "optimal"):
                buf = io.StringIO()
                with contextlib.redirect_stdout(buf):
                    launch.main(["--agent", mode, "--prompts"])
                out = buf.getvalue()
                self.assertEqual(out.count("NO AUTO-MERGE"), 1, mode)
                self.assertIn("NO AUTO-MERGE: lane(s) next-contracts", out)
        finally:
            board.load_lanes, board.held_issues_from_github, board.open_issues = saved

    def test_merge_note_marks_no_auto_merge_lanes(self):
        lane_map = board.load_lanes()
        for lane in ("coqui_contracts", "github", "next-contracts", "next-release", "next-retirement"):
            self.assertIn("no auto-merge", launch.merge_note(story(1, [lane]), lane_map), lane)
        self.assertEqual(launch.merge_note(story(2, ["next-ui"]), lane_map), "")

    def test_non_optimal_mode_always_returns_mode(self):
        for mode in ("claude", "codex", "gemini"):
            self.assertEqual(launch.choose_agent(story(1, ["tool"], agent="gemini"), mode), mode)
            self.assertEqual(launch.choose_agent(story(2, ["docs"], agent="claude"), mode), mode)

    def test_optimal_routes_claude_lanes_to_claude(self):
        self.assertTrue({"app", "docs"} <= launch.OPTIMAL_CLAUDE_LANES)
        for lane in sorted(launch.OPTIMAL_CLAUDE_LANES):
            self.assertEqual(launch.choose_agent(story(1, [lane], agent="any"), "optimal"), "claude")
            self.assertEqual(launch.choose_agent(story(2, [lane], agent=None), "optimal"), "claude")

    def test_optimal_routes_codex_lanes_to_codex(self):
        self.assertTrue({"coqui_progress", "tool", "feature_check", "feature_review"} <= launch.OPTIMAL_CODEX_LANES)
        for lane in sorted(launch.OPTIMAL_CODEX_LANES):
            self.assertEqual(launch.choose_agent(story(1, [lane], agent="any"), "optimal"), "codex")
            self.assertEqual(launch.choose_agent(story(2, [lane], agent=None), "optimal"), "codex")

    def test_optimal_routes_other_lanes_to_gemini(self):
        gemini_lanes = (
            "feature_town",
            "feature_words",
            "feature_library",
            "feature_speaking",
            "feature_video",
            "feature_profile",
            "feature_map",
            "feature_story",
            "content",
            "scene.entrada",
        )
        for lane in gemini_lanes:
            self.assertEqual(launch.choose_agent(story(1, [lane], agent="any"), "optimal"), "gemini")
            self.assertEqual(launch.choose_agent(story(2, [lane], agent=None), "optimal"), "gemini")

    def test_optimal_tie_breaks_claude_over_codex_and_gemini(self):
        self.assertEqual(launch.choose_agent(story(1, ["coqui_platform", "coqui_progress"], agent="any"), "optimal"), "claude")
        self.assertEqual(launch.choose_agent(story(2, ["app", "feature_words"], agent="any"), "optimal"), "claude")
        self.assertEqual(launch.choose_agent(story(3, ["docs", "tool"], agent="any"), "optimal"), "claude")
        self.assertEqual(launch.choose_agent(story(4, ["coqui_progress", "feature_words"], agent="any"), "optimal"), "codex")

    def test_optimal_respects_explicit_agent_labels(self):
        cases = (
            (story(1, ["coqui_platform"], agent="gemini"), "agent:gemini", "gemini"),
            (story(2, ["docs"], agent="gemini"), "agent:gemini", "gemini"),
            (story(3, ["feature_words"], agent="claude"), "agent:claude", "claude"),
            (story(4, ["coqui_ui"], agent="codex"), "agent:codex", "codex"),
        )
        for item, expected_label, expected_agent in cases:
            self.assertEqual(board.pick(item, "agent:"), expected_label)
            self.assertEqual(launch.choose_agent(item, "optimal"), expected_agent)

    def test_optimal_handles_bare_agent_pick_result(self):
        saved_pick = board.pick
        try:
            for agent in ("claude", "codex", "gemini"):
                board.pick = lambda issue, prefix, a=agent: a if prefix == "agent:" else None
                self.assertEqual(launch.choose_agent(story(1, ["coqui_platform"], agent="any"), "optimal"), agent)
        finally:
            board.pick = saved_pick


class PickWave(unittest.TestCase):
    def setUp(self):
        self.lanes = board.load_lanes()

    def numbers(self, wave):
        return [i["number"] for i, _ in wave]

    def test_one_story_per_lane_lowest_first(self):
        ready = [story(402, ["feature_words"]), story(400, ["feature_words"]), story(355, ["coqui_ui"])]
        wave, left = launch.pick_wave(self.lanes, "claude", ready, held=[])
        self.assertEqual(self.numbers(wave), [355, 400])
        self.assertEqual([i["number"] for i, _ in left], [402])

    def test_held_lane_is_skipped(self):
        held = [story(366, ["tool"], status="status:claimed")]
        wave, left = launch.pick_wave(self.lanes, "claude", [story(367, ["tool"])], held)
        self.assertEqual(wave, [])
        self.assertIn("#366", left[0][1])

    def test_parent_and_child_lanes_conflict(self):
        ready = [story(410, ["feature_library"]), story(411, ["feature_library.reader"])]
        wave, _ = launch.pick_wave(self.lanes, "claude", ready, held=[])
        self.assertEqual(self.numbers(wave), [410])

    def test_agent_labels(self):
        ready = [
            story(1, ["coqui_ui"], agent="gemini"),
            story(2, ["tool"], agent="claude"),
            story(3, ["docs"]),
            story(4, ["coqui_world"], agent="codex"),
        ]
        claude_wave, _ = launch.pick_wave(self.lanes, "claude", ready, held=[])
        codex_wave, _ = launch.pick_wave(self.lanes, "codex", ready, held=[])
        gemini_wave, _ = launch.pick_wave(self.lanes, "gemini", ready, held=[])
        self.assertEqual(self.numbers(claude_wave), [2, 3])
        self.assertEqual(self.numbers(codex_wave), [3, 4])
        self.assertEqual(self.numbers(gemini_wave), [1, 3])

    def test_only_skip_max(self):
        ready = [story(1, ["coqui_ui"]), story(2, ["tool"]), story(3, ["docs"]), story(4, ["coqui_progress"])]
        self.assertEqual(self.numbers(launch.pick_wave(self.lanes, "claude", ready, [], only={2, 4})[0]), [2, 4])
        self.assertEqual(self.numbers(launch.pick_wave(self.lanes, "claude", ready, [], skip={1})[0]), [2, 3, 4])
        self.assertEqual(self.numbers(launch.pick_wave(self.lanes, "claude", ready, [], limit=2)[0]), [1, 2])

    def test_branch_comes_from_board(self):
        wave, _ = launch.pick_wave(self.lanes, "claude", [story(355, ["coqui_ui"])], held=[])
        self.assertEqual(wave[0][1], board.branch_for(355, ["lane:coqui_ui"], self.lanes))

    def test_optimal_wave_picks_mixed_agents_and_honors_lane_conflicts(self):
        held = [story(10, ["github"], status="status:claimed")]
        ready = [
            story(11, ["github"], agent="any"),
            story(12, ["tool"], agent="any"),
            story(13, ["coqui_ui"], agent="codex"),
            story(14, ["docs"], agent="claude"),
            story(15, ["feature_words"], agent="any"),
            story(16, ["feature_words"], agent="gemini"),
            story(17, ["coqui_platform"], agent="gemini"),
        ]
        wave, left = launch.pick_wave(self.lanes, "optimal", ready, held=held)
        self.assertEqual(self.numbers(wave), [12, 13, 14, 15, 17])
        self.assertEqual([i["number"] for i, _ in left], [11, 16])
        self.assertIn("#10", left[0][1])
        self.assertIn("#15", left[1][1])


class Prompts(unittest.TestCase):
    def test_every_placeholder_is_filled(self):
        issue = story(355, ["coqui_ui"])
        for agent in launch.RUNNERS:
            text = launch.render_prompt(agent, issue, "lane/coqui_ui/355")
            for key in ("{n}", "{title}", "{branch}", "{lanes}", "{planner}"):
                self.assertNotIn(key, text, f"{agent} prompt still has {key}")
            self.assertIn("#355", text)
            self.assertIn("lane/coqui_ui/355", text)
            self.assertIn(f"board.py review 355 {agent}", text)

    def test_right_planner_and_executor(self):
        issue = story(1, ["docs"])
        claude = launch.render_prompt("claude", issue, "b")
        codex = launch.render_prompt("codex", issue, "b")
        gemini = launch.render_prompt("gemini", issue, "b")
        self.assertIn("Opus", claude)
        self.assertIn("Sonnet 5.6", claude)
        self.assertIn("model: sonnet", claude)
        self.assertIn("claude-sonnet-5-6", claude)
        self.assertIn("never `max`", claude)
        self.assertIn("Astra", codex)
        self.assertIn("Sol", codex)
        self.assertIn("explicitly disclose", codex)
        self.assertIn("Neon", gemini)
        self.assertIn("Helium", gemini)
        self.assertIn("gemini-helium", gemini)
        self.assertIn("`low` for short mechanical transforms", gemini)
        self.assertNotIn("minimal", gemini)
        self.assertNotIn("Hydrogen", gemini)

    def test_selective_and_full_check_commands(self):
        issue = story(1630, ["tool"])
        branch = "lane/tool/1630"
        for agent in launch.RUNNERS:
            with self.subTest(agent=agent):
                text = launch.render_prompt(agent, issue, branch)
                checks = text.split("\n4. ", 1)[1].split("\n5. ", 1)[0]
                selective, full, next_checks = checks.split("\n   - ")[1:]
                self.assertIn("origin/main...HEAD", checks)
                for path in ("coqui-next/**", ".github/**", "tools/**", "docs/**", "coqui/requests/**"):
                    self.assertIn(f"`{path}`", selective)
                self.assertIn("no `coqui/` Dart/Flutter files changed", selective)
                self.assertIn("MUST run `bash coqui/tool/test_all.sh --base origin/main`", selective)
                self.assertIn(f"`python3 .github/scripts/check_lanes.py --base origin/main --head-ref {branch}`", selective)
                self.assertNotIn("`bash coqui/tool/test_all.sh`", selective)
                for command in ("dart format --output=none --set-exit-if-changed .", "flutter analyze",
                                "dart run tool/check_boundaries.dart", "bash coqui/tool/test_all.sh"):
                    self.assertIn(f"`{command}`", full)
                self.assertIn("package tests", full)
                for command in ("install --frozen-lockfile", "check:boundaries", "check:lanes", "check:strict",
                                "check:size", "check:noche", "check:motion", "check:pedagogy", "check:lint",
                                "check:types", "test", "build"):
                    self.assertIn(f"`pnpm --dir coqui-next {command}`", next_checks)

    def test_migration_merge_gate_and_follow_up_notes(self):
        issue = story(1630, ["tool"])
        for agent in launch.RUNNERS:
            with self.subTest(agent=agent):
                text = launch.render_prompt(agent, issue, "lane/tool/1630")
                review = text.split("\n6. ", 1)[1].split("\n7. ", 1)[0]
                self.assertRegex(review, r"P2 findings.*follow-up notes")
                self.assertIn("no fix commit and do not delay merge", review)
                self.assertIn("Never treat Codex silence as a pass", review)
                self.assertRegex(review, r"#1571.*M01–M39.*migration follow-ups.*both deterministic CI checks.*separate cross-company agent.*ChatGPT Codex Connector.*same `HEAD`.*zero blockers or P0/P1")
                self.assertIn("`gh pr merge <pr> --squash --delete-branch`", review)
                for lock in (".github/CODEOWNERS", "coqui_contracts", "no_auto_merge", "historia/cuentos/",
                             "coqui/BUILD", "paid spend", "M40–M42"):
                    self.assertIn(lock, review)

    def test_gemini_reviews_use_antigravity_and_claude_reviews_use_opus_5_6_low(self):
        issue = story(1630, ["tool"])
        for agent in ("claude", "codex"):
            with self.subTest(agent=agent):
                review = launch.render_prompt(agent, issue, "lane/tool/1630").split("\n6. ", 1)[1].split("\n7. ", 1)[0]
                self.assertIn("`gemini-4-neon` with `thought_level=xhigh` on `antigravity`", review)
                self.assertNotIn("`opencode`", review)
        for agent in ("codex", "gemini"):
            with self.subTest(reviewer_for=agent):
                review = launch.render_prompt(agent, issue, "lane/tool/1630").split("\n6. ", 1)[1].split("\n7. ", 1)[0]
                self.assertIn("`claude-opus-5-6` with `effort=low` on `claudeAgent`", review)
                self.assertNotIn("claude-opus-5-5", review)

    def test_security_audits_require_paired_astra_and_neon_xhigh_for_all_builders(self):
        issue = story(1630, ["tool"])
        for agent in launch.RUNNERS:
            with self.subTest(agent=agent):
                review = launch.render_prompt(agent, issue, "lane/tool/1630").split("\n6. ", 1)[1].split("\n7. ", 1)[0]
                self.assertIn("security, auth, cryptography, or license-sensitive diffs", review)
                self.assertIn("`gpt-6.3-astra` (`high`) audit **and** a separate `gemini-4-neon` (`thought_level=xhigh` on `antigravity`) audit on the same `HEAD`", review)
                self.assertIn("a Claude pass never satisfies the security audit", review)

    def test_no_file_an_agent_would_load_as_instructions(self):
        names = {p.name.lower() for p in launch.PROMPTS_DIR.iterdir()}
        self.assertFalse(names & {"claude.md", "gemini.md", "agents.md"})


class T3Command(unittest.TestCase):
    @patch.object(launch, "resolve_codex_provider", side_effect=AssertionError("unexpected discovery"))
    @patch.object(launch, "t3_bin", return_value="t3")
    def test_models(self, _bin, _discovery):
        issue = story(355, ["coqui_ui"])
        claude = launch.t3_start_command("claude", issue, "/repo")
        codex = launch.t3_start_command("codex", issue, "/repo")
        gemini = launch.t3_start_command("gemini", issue, "/repo")
        self.assertEqual(claude[1:5], ["thread", "start", "/repo", "-"])
        self.assertIn("claude-opus-5-6", claude)
        self.assertIn("effort=high", claude)
        self.assertIn("codex", codex)
        self.assertIn("gpt-6.3-astra", codex)
        self.assertIn("reasoningEffort=high", codex)
        self.assertIn("gemini-4-neon", gemini)
        self.assertIn("thought_level=high", gemini)
        self.assertIn("#355 Story 355", claude)

    @patch.object(launch, "t3_bin", return_value="t3")
    @patch.object(launch, "resolve_codex_provider", return_value="codex_example")
    @patch.object(launch.subprocess, "run")
    @patch.dict(os.environ, {"COQUI_CODEX_PROVIDER": ""})
    def test_live_codex_start_passes_selected_instance_and_astra_options(self, run, discover, _bin):
        issue = story(355, ["tool"])
        run.return_value = subprocess.CompletedProcess([], 0, '{"threadId":"new-thread"}', "")
        self.assertEqual(launch.start_thread("codex", issue, "prompt", "/repo"), "new-thread")
        discover.assert_called_once_with()
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0][-7:], [
            "--provider", "codex_example", "--model", "gpt-6.3-astra", "--json",
            "--option", "reasoningEffort=high",
        ])

    @patch.object(launch, "t3_bin", return_value="t3")
    @patch.object(launch, "resolve_codex_provider", return_value="codex_example")
    @patch.object(launch.subprocess, "run")
    @patch.dict(os.environ, {"COQUI_CODEX_PROVIDER": ""})
    def test_ambiguous_start_failures_cannot_be_retried_as_provider_rejections(self, run, _discover, _bin):
        disabled = 'Provider instance "codex_example" is disabled for project project-1.'
        cases = (
            subprocess.TimeoutExpired("t3", 120),
            OSError("T3 unavailable"),
            subprocess.CompletedProcess([], 1, '{"threadId":"created"}', disabled),
            subprocess.CompletedProcess([], 1, "t3-thread://thread-created", disabled),
            subprocess.CompletedProcess([], 1, "", f"{disabled}\nThread created"),
            subprocess.CompletedProcess([], 1, "", f"Connection closed after message: {disabled}"),
            subprocess.CompletedProcess([], -9, "", disabled),
            subprocess.CompletedProcess([], 1, "", 'Provider instance "other" is disabled for project project-1.'),
            subprocess.CompletedProcess([], 1, "", "Connection closed before receipt"),
        )
        for case in cases:
            with self.subTest(case=case):
                run.reset_mock()
                run.side_effect = [case]
                with self.assertRaises(launch.LaunchError) as exc:
                    launch.start_thread("codex", story(355, ["tool"]), "prompt", "/repo")
                self.assertNotIsInstance(exc.exception, launch.ProviderUnavailable)
                run.assert_called_once()

    @patch.object(launch, "t3_bin", return_value="t3")
    @patch.object(Path, "read_text", side_effect=AssertionError("unexpected settings read"))
    @patch.object(launch.subprocess, "run")
    @patch.dict(os.environ, {"COQUI_CODEX_PROVIDER": " env-instance "})
    def test_explicit_override_precedence_and_rejection_without_retry(self, run, _read, _bin):
        for cli, expected in (("cli-instance", "cli-instance"), (None, "env-instance")):
            with self.subTest(cli=cli):
                run.reset_mock()
                run.return_value = subprocess.CompletedProcess(
                    [], 1, "", f'Provider instance "{expected}" is disabled for project target.'
                )
                with self.assertRaises(launch.ProviderUnavailable):
                    launch.start_thread("codex", story(355, ["tool"]), "prompt", "/repo", codex_provider=cli)
                run.assert_called_once()
                cmd = run.call_args.args[0]
                self.assertEqual(cmd[cmd.index("--provider") + 1], expected)


class CodexProvider(unittest.TestCase):
    def setUp(self):
        home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, {"T3CODE_HOME": str(home)}, clear=True))
        self.enterContext(patch.object(launch.subprocess, "run", side_effect=AssertionError("unexpected T3 call")))
        self.settings_path = home / "userdata" / "settings.json"
        self.settings_path.parent.mkdir()

    def settings(self, instances, default=None, projects=None):
        self.settings_path.write_text(json.dumps({
            "providerInstances": instances,
            "defaultModelSelection": default,
            "projectSettingsOverrides": projects or {},
        }), encoding="utf-8")

    def test_missing_settings_falls_back_to_builtin(self):
        self.assertEqual(launch.resolve_codex_provider(), "codex")

    def test_default_home_is_dot_t3_userdata(self):
        os.environ.pop("T3CODE_HOME")
        with patch.object(Path, "expanduser", return_value=self.settings_path.parent.parent) as expand:
            self.settings({"codex": {"driver": "codex", "enabled": False},
                           "codex_example": {"driver": "codex", "enabled": True}})
            self.assertEqual(launch.resolve_codex_provider(), "codex_example")
        self.assertEqual(expand.call_args_list, [unittest.mock.call()])

    def test_enabled_builtin_is_preferred_even_with_named_default(self):
        for builtin in ({}, {"codex": {"driver": "codex", "enabled": True}}):
            with self.subTest(builtin=builtin):
                self.settings({**builtin, "codex_example": {"driver": "codex", "enabled": True}},
                              {"instanceId": "codex_example", "model": "gpt-6.2-sol"})
                self.assertEqual(launch.resolve_codex_provider(), "codex")

    def test_unique_enabled_codex_from_instance_map(self):
        self.settings({
            "codex": {"driver": "codex", "enabled": False},
            "codex_disabled": {"driver": "codex", "enabled": False},
            "claude_example": {"driver": "claudeAgent", "enabled": True},
            "codex_example": {"driver": "codex", "displayName": "Example account"},
        })
        self.assertEqual(launch.resolve_codex_provider(), "codex_example")

    def test_either_global_flag_can_disable_a_codex_instance(self):
        self.settings({
            "codex": {"driver": "codex", "enabled": True, "config": {"enabled": False}},
            "codex_disabled": {"driver": "codex", "enabled": False, "config": {"enabled": True}},
            "codex_example": {"driver": "codex", "config": {"enabled": True}},
        })
        self.assertEqual(launch.resolve_codex_provider(), "codex_example")

    @patch.object(launch.subprocess, "run")
    def test_project_rejection_retries_with_effective_provider_for_the_reported_project(self, run):
        for global_enabled in (True, False):
            with self.subTest(global_enabled=global_enabled):
                self.settings({
                    "codex_other_project": {"driver": "codex", "enabled": False},
                    "codex_disabled_here": {"driver": "codex", "enabled": True},
                    "codex_target": {"driver": "codex", "config": {"enabled": global_enabled}},
                }, default={"instanceId": "codex_other_project"}, projects={
                    "other": {"providerInstances": {"codex_other_project": {"enabled": True}}},
                    "target": {"providerInstances": {
                        "codex": {"enabled": False},
                        "codex_disabled_here": {"enabled": False},
                        "codex_target": {"enabled": True},
                    }},
                })
                run.reset_mock()
                run.side_effect = [
                    subprocess.CompletedProcess([], 1, "", 'Provider instance "codex" is disabled for project target.'),
                    subprocess.CompletedProcess([], 0, '{"threadId":"new-thread"}', ""),
                ]
                self.assertEqual(launch.start_thread("codex", story(355, ["tool"]), "prompt", "/repo"), "new-thread")
                self.assert_start_calls(run, [("/repo", "codex"), ("target", "codex_target")])

    @patch.object(launch.subprocess, "run")
    def test_project_overrides_defer_even_globally_disabled_builtin_to_t3(self, run):
        self.settings({
            "codex": {"driver": "codex", "enabled": False},
            "codex_named": {"driver": "codex", "enabled": True},
        }, projects={"target": {"providerInstances": {"codex": {"enabled": True}}}})
        run.return_value = subprocess.CompletedProcess([], 0, '{"threadId":"new-thread"}', "")
        self.assertEqual(launch.start_thread("codex", story(355, ["tool"]), "prompt", "/repo"), "new-thread")
        self.assert_start_calls(run, [("/repo", "codex")])

    @patch.object(launch.subprocess, "run")
    def test_second_definitive_rejection_does_not_retry_even_if_another_instance_is_eligible(self, run):
        self.settings({
            "codex_one": {"driver": "codex"},
            "codex_two": {"driver": "codex"},
        }, default={"instanceId": "codex_one"})
        # Settings may lag the server. Exclude each rejected ID from any retry.
        run.side_effect = [
            subprocess.CompletedProcess([], 1, "", 'Error: Provider instance "codex" is disabled for project target.'),
            subprocess.CompletedProcess([], 1, "", 'Provider instance "codex_one" is disabled for project target.'),
        ]
        with self.assertRaises(launch.ProviderUnavailable) as exc:
            launch.start_thread("codex", story(355, ["tool"]), "prompt", "/repo")
        self.assert_start_calls(run, [("/repo", "codex"), ("target", "codex_one")])
        self.assertNotIn("target", str(exc.exception))
        self.assertNotIn("codex_one", str(exc.exception))

    def assert_start_calls(self, run, expected):
        starts = []
        for call in run.call_args_list:
            cmd = call.args[0]
            starts.append((cmd[3], cmd[cmd.index("--provider") + 1]))
            self.assertEqual(call.kwargs["input"], "prompt")
        self.assertEqual(starts, expected)

    def test_eligible_default_breaks_named_codex_tie(self):
        self.settings({
            "codex": {"driver": "codex", "enabled": False},
            "codex_one": {"driver": "codex", "enabled": True},
            "codex_two": {"driver": "codex", "enabled": True},
        }, {"instanceId": "codex_two", "model": "gpt-6.2-sol"})
        self.assertEqual(launch.resolve_codex_provider(), "codex_two")

    def test_ineligible_defaults_leave_named_codex_tie_unresolved(self):
        for default_id in (None, "codex", "claude_example", "missing"):
            with self.subTest(default_id=default_id):
                self.settings({
                    "codex": {"driver": "codex", "enabled": False},
                    "codex_one": {"driver": "codex", "enabled": True},
                    "codex_two": {"driver": "codex", "enabled": True},
                    "claude_example": {"driver": "claudeAgent", "enabled": True},
                }, {"instanceId": default_id} if default_id else None)
                with self.assertRaisesRegex(launch.ProviderUnavailable, "Multiple.*--codex-provider"):
                    launch.resolve_codex_provider()

    def test_no_enabled_codex_reports_override_hint(self):
        self.settings({
            "codex": {"driver": "codex", "enabled": False},
            "codex_named": {"driver": "codex", "enabled": False},
            "codex_named_other_driver": {"driver": "claudeAgent", "enabled": True},
        })
        with self.assertRaisesRegex(launch.ProviderUnavailable, "No Codex.*--codex-provider"):
            launch.resolve_codex_provider()

    def test_malformed_settings_errors_do_not_include_file_contents(self):
        for raw in ('{"private-account"', '{"providerInstances": "private-account"}'):
            with self.subTest(raw=raw):
                self.settings_path.write_text(raw, encoding="utf-8")
                with self.assertRaisesRegex(launch.ProviderUnavailable, "T3 Code.*--codex-provider") as exc:
                    launch.resolve_codex_provider()
                self.assertNotIn("private-account", str(exc.exception))


class Args(unittest.TestCase):
    def exits(self, argv):
        with self.assertRaises(SystemExit) as ctx:
            launch.parse_args(argv)
        return str(ctx.exception.code)

    def test_empty_only_is_refused(self):
        for bad in ("", ",", " , "):
            self.assertIn("at least one story", self.exits(["--only", bad, "--go"]))

    def test_bad_numbers_exit_cleanly(self):
        self.assertIn("story numbers", self.exits(["--only", "3a5"]))
        self.assertIn("story numbers", self.exits(["--skip", "x"]))
        self.assertIn("--max takes", self.exits(["--max", "three"]))
        self.assertIn("--max takes", self.exits(["--max", "0"]))
        self.assertIn("needs a value", self.exits(["--only"]))

    def test_good_args(self):
        a = launch.parse_args(["--agent", "gemini", "--only", "355, 366", "--max", "2", "--go"])
        self.assertEqual((a["agent"], a["only"], a["max"], a["go"]), ("gemini", {355, 366}, 2, True))
        c = launch.parse_args(["--agent", "codex", "--only", "770"])
        self.assertEqual((c["agent"], c["only"], c["go"]), ("codex", {770}, False))
        o = launch.parse_args(["--agent", "optimal"])
        self.assertEqual((o["agent"], o["go"], o["prompts"]), ("optimal", False, False))

    def test_codex_provider_args(self):
        self.assertEqual(launch.parse_args(["--codex-provider", "named"])["codex_provider"], "named")
        self.assertIn("needs a value", self.exits(["--codex-provider"]))
        for invalid in (" ", "--go"):
            self.assertIn("needs a Codex provider instance ID", self.exits(["--codex-provider", invalid]))

    def test_bad_agent_lists_optimal(self):
        msg = self.exits(["--agent", "unknown"])
        self.assertIn("optimal", msg)
        self.assertIn("codex", msg)

    def test_empty_only_set_picks_nothing(self):
        wave, _ = launch.pick_wave(board.load_lanes(), "claude", [story(1, ["docs"])], [], only=set())
        self.assertEqual(wave, [])


class ThreadLink(unittest.TestCase):
    def test_shapes(self):
        self.assertEqual(launch.thread_link('{"link": "https://x/t/1", "threadId": "1"}'), "https://x/t/1")
        self.assertEqual(launch.thread_link('[{"threadId": "abc"}]'), "abc")
        self.assertIsNone(launch.thread_link("[]"))
        self.assertIsNone(launch.thread_link("{}"))
        self.assertIsNone(launch.thread_link("not json"))
        self.assertIsNone(launch.thread_link('"just a string"'))


class RunWave(unittest.TestCase):
    """The --go path, with board.py and T3 replaced by fakes that record calls."""

    def setUp(self):
        self.calls = []
        self.agent_calls = []
        self.says = []
        self.releases = []
        self.fail_claim, self.fail_release, self.fail_say = set(), set(), set()
        self.saved = (board.cmd_claim, board.cmd_release, board.say)

        def claim(n, agent):
            self.calls.append(("claim", n))
            self.agent_calls.append(("claim", n, agent))
            if n in self.fail_claim:
                sys.exit(f"Lost the race on #{n}")

        def release(n, agent, why):
            self.calls.append(("release", n))
            self.agent_calls.append(("release", n, agent))
            self.releases.append(why)
            if n in self.fail_release:
                sys.exit("gh api failed")

        def say(n, text):
            self.calls.append(("say", n))
            self.says.append((n, text))
            if n in self.fail_say:
                sys.exit("gh api failed")

        board.cmd_claim, board.cmd_release, board.say = claim, release, say
        self.wave = [(story(n, [lane]), f"lane/{lane}/{n}") for n, lane in
                     ((1, "docs"), (2, "tool"), (3, "coqui_ui"))]

    def tearDown(self):
        board.cmd_claim, board.cmd_release, board.say = self.saved

    def starter(self, fail=()):
        def start(agent, issue, prompt, project, runner=None):
            self.calls.append(("start", issue["number"]))
            self.agent_calls.append(("start", issue["number"], agent))
            self.assertIn(f"#{issue['number']}", prompt)
            if issue["number"] in fail:
                raise launch.LaunchError("T3 is closed")
            return f"https://t3/{issue['number']}"
        return start

    def outcomes(self, results):
        return [(n, o) for n, o, _ in results]

    def test_all_start(self):
        r = launch.run_wave("claude", self.wave, "/repo", start=self.starter())
        self.assertEqual(self.outcomes(r), [(1, "started"), (2, "started"), (3, "started")])
        self.assertEqual(self.calls[:3], [("claim", 1), ("start", 1), ("say", 1)])

    def test_thread_failure_releases_and_stops(self):
        r = launch.run_wave("claude", self.wave, "/repo", start=self.starter(fail={2}))
        self.assertEqual(self.outcomes(r), [(1, "started"), (2, "failed"), (3, "not-tried")])
        self.assertIn(("release", 2), self.calls)
        self.assertNotIn(("claim", 3), self.calls)

    def test_release_failure_is_reported(self):
        self.fail_release = {1}
        r = launch.run_wave("claude", self.wave, "/repo", start=self.starter(fail={1}))
        self.assertEqual(self.outcomes(r), [(1, "failed-claim-held"), (2, "not-tried"), (3, "not-tried")])

    def test_lost_claim_skips_that_story_only(self):
        self.fail_claim = {1}
        r = launch.run_wave("claude", self.wave, "/repo", start=self.starter())
        self.assertEqual(self.outcomes(r), [(1, "not-claimed"), (2, "started"), (3, "started")])
        self.assertNotIn(("start", 1), self.calls)

    def test_comment_failure_does_not_stop_the_wave(self):
        self.fail_say = {1}
        r = launch.run_wave("claude", self.wave, "/repo", start=self.starter())
        self.assertEqual(self.outcomes(r), [(1, "link-not-posted"), (2, "started"), (3, "started")])

    def test_prompt_is_built_before_the_claim(self):
        saved = launch.PROMPTS_DIR
        launch.PROMPTS_DIR = Path("/nonexistent")
        try:
            r = launch.run_wave("claude", self.wave, "/repo", start=self.starter())
        finally:
            launch.PROMPTS_DIR = saved
        self.assertEqual(self.outcomes(r), [(1, "failed"), (2, "not-tried"), (3, "not-tried")])
        self.assertEqual(self.calls, [])

    def test_optimal_uses_resolved_story_agent(self):
        wave = [
            (story(1, ["feature_words"], agent="any"), "lane/feature_words/1"),
            (story(2, ["coqui_platform"], agent="any"), "lane/coqui_platform/2"),
            (story(3, ["tool"], agent="any"), "lane/tool/3"),
        ]
        prompts = {}

        def recording_start(agent, issue, prompt, project, runner=None):
            prompts[issue["number"]] = prompt
            return self.starter()(agent, issue, prompt, project, runner=runner)

        r = launch.run_wave("optimal", wave, "/repo", start=recording_start)
        self.assertEqual(self.outcomes(r), [(1, "started"), (2, "started"), (3, "started")])
        self.assertEqual(
            self.agent_calls,
            [
                ("claim", 1, "gemini"),
                ("start", 1, "gemini"),
                ("claim", 2, "claude"),
                ("start", 2, "claude"),
                ("claim", 3, "codex"),
                ("start", 3, "codex"),
            ],
        )
        self.assertTrue(self.says[0][1].startswith("LAUNCHED gemini\n"))
        self.assertTrue(self.says[1][1].startswith("LAUNCHED claude\n"))
        self.assertTrue(self.says[2][1].startswith("LAUNCHED codex\n"))
        self.assertIn("Neon", prompts[1])
        self.assertIn("Opus", prompts[2])
        self.assertIn("Astra", prompts[3])

    def test_optimal_release_uses_resolved_story_agent(self):
        wave = [
            (story(1, ["feature_words"], agent="any"), "lane/feature_words/1"),
            (story(2, ["tool"], agent="any"), "lane/tool/2"),
        ]
        r = launch.run_wave("optimal", wave, "/repo", start=self.starter(fail={2}))
        self.assertEqual(self.outcomes(r), [(1, "started"), (2, "failed")])
        self.assertIn(("release", 2, "codex"), self.agent_calls)
        self.assertNotIn(("release", 2, "optimal"), self.agent_calls)

    @patch.object(launch, "t3_bin", return_value="t3")
    @patch.object(launch, "resolve_codex_provider")
    @patch.object(launch.subprocess, "run")
    @patch.dict(os.environ, {"COQUI_CODEX_PROVIDER": ""})
    def test_provider_rejection_releases_and_continues_independent_runners(self, run, discover, _bin):
        discover.side_effect = ["codex_example", launch.ProviderUnavailable("No enabled Codex instance")]
        run.side_effect = [
            subprocess.CompletedProcess([], 1, "", 'Error: Provider instance "codex_example" '
                                        'is disabled for project private-project.'),
            subprocess.CompletedProcess([], 0, '{"threadId":"claude-thread"}', ""),
            subprocess.CompletedProcess([], 0, '{"threadId":"gemini-thread"}', ""),
        ]
        wave = [(story(n, [lane]), f"lane/{lane}/{n}") for n, lane in
                ((1, "tool"), (2, "docs"), (3, "coqui_progress"), (4, "feature_words"))]
        results = launch.run_wave("optimal", wave, "/repo")
        self.assertEqual(self.outcomes(results), [(1, "failed"), (2, "started"), (3, "failed"), (4, "started")])
        self.assertEqual(run.call_count, 3)
        self.assertEqual(discover.call_args_list, [
            unittest.mock.call(),
            unittest.mock.call(project_id="private-project", excluded="codex_example"),
        ])
        self.assertIn(("release", 1, "codex"), self.agent_calls)
        self.assertNotIn(("claim", 3), self.calls)
        self.assertIn("claim released", results[0][2])
        self.assertIn("not claimed", results[2][2])
        self.assertNotIn("private-project", self.releases[0])
        self.assertNotIn("codex_example", self.releases[0])


class OptimalMainDisplay(unittest.TestCase):
    def setUp(self):
        self.saved = (board.load_lanes, board.held_issues_from_github, board.open_issues)
        self.lanes = board.load_lanes()
        board.load_lanes = lambda: self.lanes

    def tearDown(self):
        board.load_lanes, board.held_issues_from_github, board.open_issues = self.saved

    @patch.object(launch.subprocess, "run", side_effect=AssertionError("unexpected subprocess"))
    @patch.object(launch, "resolve_codex_provider", side_effect=AssertionError("unexpected settings discovery"))
    def test_dry_run_and_prompts_display_per_story_runners(self, _discover, _run):
        board.held_issues_from_github = lambda: []
        board.open_issues = lambda q: [
            story(10, ["feature_words"], agent="any"),
            story(20, ["coqui_platform"], agent="any"),
            story(30, ["tool"], agent="any"),
        ]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            launch.main(["--agent", "optimal", "--prompts"])
        out = buf.getvalue()
        self.assertIn("WAVE for optimal: 3 stories can run at the same time", out)
        self.assertIn("[gemini/gemini-4-neon]", out)
        self.assertIn("[claude/claude-opus-5-6]", out)
        self.assertIn("[codex/gpt-6.3-astra]", out)
        self.assertIn("#10  ->  new gemini thread [gemini/gemini-4-neon]", out)
        self.assertIn("#20  ->  new claude thread [claude/claude-opus-5-6]", out)
        self.assertIn("#30  ->  new codex thread [codex/gpt-6.3-astra]", out)

    @patch.object(launch, "project_dir", return_value="/repo")
    @patch.object(launch, "t3_reachable", return_value=(True, None))
    @patch.object(launch.subprocess, "run")
    @patch.object(launch, "run_wave")
    def test_failed_provider_reports_story_and_exits_nonzero(self, run_wave, _run, _reach, _project):
        board.held_issues_from_github = lambda: []
        board.open_issues = lambda q: [story(1, ["tool"]), story(2, ["docs"])]
        run_wave.return_value = [(1, "failed", "No enabled Codex instance (claim released)"),
                                 (2, "started", "claude-thread")]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf), self.assertRaises(SystemExit) as exc:
            launch.main(["--agent", "optimal", "--go", "--codex-provider", "named"])
        self.assertEqual(exc.exception.code, 1)
        self.assertIn("#1: FAILED  No enabled Codex instance (claim released)", buf.getvalue())
        self.assertIn("#2: started  claude-thread", buf.getvalue())
        self.assertEqual(run_wave.call_args.kwargs["start"].keywords["codex_provider"], "named")

    def test_starting_models_summary(self):
        wave = [
            (story(1, ["feature_town"], agent="any"), "lane/feature_town/1"),
            (story(2, ["feature_words"], agent="any"), "lane/feature_words/2"),
            (story(3, ["coqui_platform"], agent="any"), "lane/coqui_platform/3"),
            (story(4, ["tool"], agent="any"), "lane/tool/4"),
        ]
        self.assertEqual(launch.starting_models_summary("claude", wave), "claude-opus-5-6")
        self.assertEqual(
            launch.starting_models_summary("optimal", wave),
            "2x gemini-4-neon, 1x claude-opus-5-6, 1x gpt-6.3-astra",
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
