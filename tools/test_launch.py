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
        ready = [story(1, ["coqui_ui"], agent="gemini"), story(2, ["tool"], agent="claude"), story(3, ["docs"])]
        claude_wave, _ = launch.pick_wave(self.lanes, "claude", ready, held=[])
        gemini_wave, _ = launch.pick_wave(self.lanes, "gemini", ready, held=[])
        self.assertEqual(self.numbers(claude_wave), [2, 3])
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
        gemini = launch.render_prompt("gemini", issue, "b")
        self.assertIn("Opus", claude)
        self.assertIn("Sonnet", claude)
        self.assertIn("Neon", gemini)
        self.assertIn("Hydrogen", gemini)

    def test_no_file_an_agent_would_load_as_instructions(self):
        names = {p.name.lower() for p in launch.PROMPTS_DIR.iterdir()}
        self.assertFalse(names & {"claude.md", "gemini.md", "agents.md"})


class T3Command(unittest.TestCase):
    def test_models(self):
        issue = story(355, ["coqui_ui"])
        claude = launch.t3_start_command("claude", issue, "lane/coqui_ui/355", "/repo")
        gemini = launch.t3_start_command("gemini", issue, "lane/coqui_ui/355", "/repo")
        self.assertEqual(claude[1:5], ["thread", "start", "/repo", "-"])
        self.assertIn("claude-opus-5-5", claude)
        self.assertIn("effort=high", claude)
        self.assertIn("gemini-4-neon", gemini)
        self.assertIn("thought_level=high", gemini)
        self.assertIn("#355 Story 355", claude)


if __name__ == "__main__":
    unittest.main(verbosity=2)
