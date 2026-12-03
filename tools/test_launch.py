#!/usr/bin/env python3
"""Tests for tools/launch.py. No GitHub or T3 calls.  Run: python3 tools/test_launch.py"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import board  # noqa: E402
import launch  # noqa: E402


def story(n, lanes, agent="any", status="status:ready", extra=()):
    labels = ["type:story", status, f"agent:{agent}", *(f"lane:{l}" for l in lanes), *extra]
    return {"number": n, "title": f"Story {n}", "labels": [{"name": l} for l in labels]}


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


class Prompts(unittest.TestCase):
    def test_every_placeholder_is_filled(self):
        issue = story(355, ["coqui_ui"])
        for agent in launch.RUNNERS:
            text = launch.render_prompt(agent, issue, "lane/coqui_ui/355")
            for key in ("{n}", "{title}", "{branch}", "{lanes}"):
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
        self.assertIn("Sonnet", claude)
        self.assertIn("Astra", codex)
        self.assertIn("Sol", codex)
        self.assertIn("Neon", gemini)
        self.assertIn("Hydrogen", gemini)

    def test_no_file_an_agent_would_load_as_instructions(self):
        names = {p.name.lower() for p in launch.PROMPTS_DIR.iterdir()}
        self.assertFalse(names & {"claude.md", "gemini.md", "agents.md"})


class T3Command(unittest.TestCase):
    def test_models(self):
        issue = story(355, ["coqui_ui"])
        claude = launch.t3_start_command("claude", issue, "/repo")
        codex = launch.t3_start_command("codex", issue, "/repo")
        gemini = launch.t3_start_command("gemini", issue, "/repo")
        self.assertEqual(claude[1:5], ["thread", "start", "/repo", "-"])
        self.assertIn("claude-opus-5-5", claude)
        self.assertIn("effort=high", claude)
        self.assertIn("codex", codex)
        self.assertIn("gpt-6.2-astra", codex)
        self.assertIn("reasoningEffort=high", codex)
        self.assertIn("gemini-4-neon", gemini)
        self.assertIn("thought_level=high", gemini)
        self.assertIn("#355 Story 355", claude)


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
        self.fail_claim, self.fail_release, self.fail_say = set(), set(), set()
        self.saved = (board.cmd_claim, board.cmd_release, board.say)

        def claim(n, agent):
            self.calls.append(("claim", n))
            if n in self.fail_claim:
                sys.exit(f"Lost the race on #{n}")

        def release(n, agent, why):
            self.calls.append(("release", n))
            if n in self.fail_release:
                sys.exit("gh api failed")

        def say(n, text):
            self.calls.append(("say", n))
            if n in self.fail_say:
                sys.exit("gh api failed")

        board.cmd_claim, board.cmd_release, board.say = claim, release, say
        self.wave = [(story(n, [lane]), f"lane/{lane}/{n}") for n, lane in
                     ((1, "docs"), (2, "tool"), (3, "coqui_ui"))]

    def tearDown(self):
        board.cmd_claim, board.cmd_release, board.say = self.saved

    def starter(self, fail=()):
        def start(agent, issue, prompt, project):
            self.calls.append(("start", issue["number"]))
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


if __name__ == "__main__":
    unittest.main(verbosity=2)
