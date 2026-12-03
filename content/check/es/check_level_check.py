#!/usr/bin/env python3
"""Verification suite for the Spanish SIELE-format level check (`content/check/es/`)."""

from __future__ import annotations

import json
import re
import unittest
from collections import Counter
from pathlib import Path

CHECK_DIR = Path(__file__).resolve().parent
FORM_PATH = CHECK_DIR / "level_check_form1.json"
SCRIPTS_PATH = CHECK_DIR / "level_check_form1_scripts.json"

WORD_RX = re.compile(r"[0-9A-Za-zÁÉÍÓÚÜÑáéíóúüñ]+")
GAP_RX = re.compile(r"\{(\d+)\}")

# Language & guardrail patterns
VOSOTROS_PRONOUN_RX = re.compile(
    r"\b(?:vosotr[oa]s|vuestr[oa]s?|os|sois)\b", re.IGNORECASE
)
VOSOTROS_AIS_EIS_RX = re.compile(
    r"\b[a-záéíóúüñ]+(?:áis|éis)\b", re.IGNORECASE
)
ALLOWED_AIS_EIS_WORDS = {
    "seis",
    "dieciséis",
    "veintiséis",
}
WORD_ENDING_IS_RX = re.compile(r"\b[a-záéíóúüñ]+ís\b", re.IGNORECASE)
ALLOWED_IS_WORDS = {
    "país",
    "parís",
    "anís",
    "arcoíris",
    "crisis",
    "tesis",
    "énfasis",
    "oasis",
    "dosis",
    "análisis",
    "chasis",
    "bisturís",
    "esquís",
    "manís",
    "rubís",
    "jabalís",
}
BANNED_PET_NAMES_RX = re.compile(
    r"\b(?:mi\s+amor|nen[ea]|cariño)\b", re.IGNORECASE
)
DEPRECATED_FORT_RX = re.compile(
    r"\b(?:el\s+fuerte|fort\s+check)\b", re.IGNORECASE
)


def count_words(text: str) -> int:
    """Count Spanish words excluding `{n}` gap markers."""
    return len(WORD_RX.findall(GAP_RX.sub(" ", text)))


def siele_points_from_correct(correct: int, total: int = 38) -> int:
    """Mirror `sielePointsFromCorrect` in `coqui_contracts/lib/src/check.dart`."""
    return round(correct * 250 / total)


def siele_level_for_points(skill: str, points: int) -> str:
    """Mirror `sieleLevelForPoints` in `coqui_contracts/lib/src/check.dart`."""
    thresholds = {
        "reading": [33, 66, 118, 178, 217],
        "listening": [33, 66, 112, 164, 211],
    }[skill]
    levels = ["belowA1", "a1", "a2", "b1", "b2", "c1"]
    for limit, level in zip(thresholds, levels):
        if points < limit:
            return level
    return "c1"


def collect_spanish_strings(obj: object) -> list[str]:
    """Collect human-facing Spanish text values from JSON structures."""
    out: list[str] = []
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k in {
                "title",
                "instructions",
                "text",
                "prompt",
                "spokenText",
            } and isinstance(v, str):
                out.append(v)
            else:
                out.extend(collect_spanish_strings(v))
    elif isinstance(obj, list):
        for item in obj:
            out.extend(collect_spanish_strings(item))
    return out


class LevelCheckValidationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.form = json.loads(FORM_PATH.read_text(encoding="utf-8"))
        cls.scripts = json.loads(SCRIPTS_PATH.read_text(encoding="utf-8"))

    def test_top_level_schema_and_papers(self) -> None:
        self.assertEqual(self.form["id"], "siele_es_form1")
        self.assertEqual(self.form["kind"], "levelCheck")
        self.assertEqual(self.form["languageCode"], "es")
        self.assertNotIn("stage", self.form)

        papers = self.form["papers"]
        self.assertEqual(len(papers), 2)

        reading, listening = papers
        self.assertEqual(reading["id"], "siele_es_form1_reading")
        self.assertEqual(reading["skill"], "reading")
        self.assertEqual(reading["timeLimitSeconds"], 3600)
        self.assertEqual(reading["maxPoints"], 250)
        self.assertFalse(reading.get("allowsTaskNavigation", False))
        self.assertFalse(reading.get("requiresAudioCheck", False))
        self.assertEqual(len(reading["tasks"]), 5)

        self.assertEqual(listening["id"], "siele_es_form1_listening")
        self.assertEqual(listening["skill"], "listening")
        self.assertEqual(listening["timeLimitSeconds"], 3300)
        self.assertEqual(listening["maxPoints"], 250)
        self.assertFalse(listening.get("allowsTaskNavigation", False))
        self.assertTrue(listening.get("requiresAudioCheck", False))
        self.assertEqual(len(listening["tasks"]), 6)

    def test_unique_ids_and_non_empty_strings(self) -> None:
        paper_ids: set[str] = set()
        task_ids: set[str] = set()
        for paper in self.form["papers"]:
            self.assertTrue(paper["id"].strip())
            self.assertNotIn(paper["id"], paper_ids)
            paper_ids.add(paper["id"])

            for idx, task in enumerate(paper["tasks"], start=1):
                self.assertEqual(task["number"], idx)
                self.assertTrue(task["id"].strip())
                self.assertNotIn(task["id"], task_ids)
                task_ids.add(task["id"])
                self.assertTrue(task["title"].strip())
                self.assertTrue(task["instructions"].strip())

                passage_ids: set[str] = set()
                for p in task.get("passages", []):
                    self.assertTrue(p["id"].strip())
                    self.assertNotIn(p["id"], passage_ids)
                    passage_ids.add(p["id"])
                    if "text" in p:
                        self.assertTrue(p["text"].strip())

                shared_ids: set[str] = set()
                for o in task.get("sharedOptions", []):
                    self.assertTrue(o["id"].strip())
                    self.assertNotIn(o["id"], shared_ids)
                    shared_ids.add(o["id"])
                    self.assertTrue(o["text"].strip())

                item_ids: set[str] = set()
                for item in task["items"]:
                    self.assertTrue(item["id"].strip())
                    self.assertNotIn(item["id"], item_ids)
                    item_ids.add(item["id"])
                    self.assertTrue(item["prompt"].strip())
                    if "passageId" in item:
                        self.assertIn(item["passageId"], passage_ids)
                    opt_ids: set[str] = set()
                    for o in item.get("options", []):
                        self.assertTrue(o["id"].strip())
                        self.assertNotIn(o["id"], opt_ids)
                        opt_ids.add(o["id"])
                        self.assertTrue(o["text"].strip())

    def test_reading_structure_and_word_counts(self) -> None:
        reading = self.form["papers"][0]
        tasks = reading["tasks"]

        total_select = sum(
            i.get("selectCount", 1) for t in tasks for i in t["items"]
        )
        total_points = sum(
            i.get("points", 1) for t in tasks for i in t["items"]
        )
        self.assertEqual(total_select, 38)
        self.assertEqual(total_points, 38)

        expected_specs = [
            ("reading_t1", "threeOptions", "a1", 5),
            ("reading_t2", "threeOptions", "a2", 5),
            ("reading_t3", "match", "b1", 8),
            ("reading_t4", "fillGap", "b2", 8),
            ("reading_t5", "fillGap", "c1", 12),
        ]
        for task, (tid, kind, lvl, n_items) in zip(tasks, expected_specs):
            self.assertEqual(task["id"], tid)
            self.assertEqual(task["kind"], kind)
            self.assertEqual(task["targetLevel"], lvl)
            self.assertTrue(task.get("allowBackNavigation", False))
            self.assertEqual(len(task["items"]), n_items)

        # R1: 5 passages, 40-80 words each, 3 options per item
        r1 = tasks[0]
        self.assertEqual(len(r1["passages"]), 5)
        for p in r1["passages"]:
            wc = count_words(p["text"])
            self.assertGreaterEqual(wc, 40, f"{p['id']} too short: {wc}")
            self.assertLessEqual(wc, 80, f"{p['id']} too long: {wc}")
        for item in r1["items"]:
            self.assertEqual(len(item["options"]), 3)
            opt_ids = {o["id"] for o in item["options"]}
            self.assertIn(item["answerKey"]["correctOptionId"], opt_ids)

        # R2: 1 passage, 250-300 words, 3 options per item
        r2 = tasks[1]
        self.assertEqual(len(r2["passages"]), 1)
        r2_wc = count_words(r2["passages"][0]["text"])
        self.assertGreaterEqual(r2_wc, 250, f"r2_p1 too short: {r2_wc}")
        self.assertLessEqual(r2_wc, 300, f"r2_p1 too long: {r2_wc}")
        for item in r2["items"]:
            self.assertEqual(len(item["options"]), 3)
            opt_ids = {o["id"] for o in item["options"]}
            self.assertIn(item["answerKey"]["correctOptionId"], opt_ids)

        # R3: 3 passages, 100-120 words each, 3 sharedOptions
        r3 = tasks[2]
        self.assertEqual(len(r3["passages"]), 3)
        self.assertEqual(len(r3["sharedOptions"]), 3)
        shared_ids = {o["id"] for o in r3["sharedOptions"]}
        for p in r3["passages"]:
            wc = count_words(p["text"])
            self.assertGreaterEqual(wc, 100, f"{p['id']} too short: {wc}")
            self.assertLessEqual(wc, 120, f"{p['id']} too long: {wc}")
        for item in r3["items"]:
            self.assertEqual(item.get("options", []), [])
            self.assertIn(item["answerKey"]["correctOptionId"], shared_ids)

        # R4: 2 passages, 4 gaps each, 5 options per item (1 leftover), base & filled in [230, 280]
        r4 = tasks[3]
        self.assertEqual(len(r4["passages"]), 2)
        expected_gaps = {"r4_p1": ["1", "2", "3", "4"], "r4_p2": ["5", "6", "7", "8"]}
        for p in r4["passages"]:
            pid = p["id"]
            markers = GAP_RX.findall(p["text"])
            self.assertEqual(markers, expected_gaps[pid], f"markers mismatch in {pid}")
            base_wc = count_words(p["text"])
            self.assertGreaterEqual(base_wc, 230, f"{pid} base too short: {base_wc}")
            self.assertLessEqual(base_wc, 280, f"{pid} base too long: {base_wc}")

            p_items = [i for i in r4["items"] if i["passageId"] == pid]
            self.assertEqual(len(p_items), 4)
            shared_opt_dump = [i["options"] for i in p_items]
            for opt_list in shared_opt_dump:
                self.assertEqual(len(opt_list), 5)
                self.assertEqual(opt_list, shared_opt_dump[0])

            keys = [i["answerKey"]["correctOptionId"] for i in p_items]
            self.assertEqual(len(set(keys)), 4, f"{pid} must use 4 distinct fragments")

            filled = p["text"]
            for item in p_items:
                gap_num = re.search(r"(\d+)$", item["prompt"]).group(1)
                cid = item["answerKey"]["correctOptionId"]
                ctext = next(o["text"] for o in item["options"] if o["id"] == cid)
                filled = filled.replace("{" + gap_num + "}", ctext)
            filled_wc = count_words(filled)
            self.assertGreaterEqual(filled_wc, 230, f"{pid} filled too short: {filled_wc}")
            self.assertLessEqual(filled_wc, 280, f"{pid} filled too long: {filled_wc}")

        # R5: 1 passage, 12 gaps {1}..{12}, 3 options each, base & filled in [375, 425]
        r5 = tasks[4]
        self.assertEqual(len(r5["passages"]), 1)
        p5 = r5["passages"][0]
        self.assertEqual(
            GAP_RX.findall(p5["text"]), [str(n) for n in range(1, 13)]
        )
        r5_base_wc = count_words(p5["text"])
        self.assertGreaterEqual(r5_base_wc, 375, f"r5_p1 base too short: {r5_base_wc}")
        self.assertLessEqual(r5_base_wc, 425, f"r5_p1 base too long: {r5_base_wc}")
        r5_items_by_gap: dict[int, dict] = {}
        for item in r5["items"]:
            m = re.fullmatch(r"Hueco (\d+)", item["prompt"])
            self.assertIsNotNone(m, f"Unexpected R5 prompt: {item['prompt']}")
            gap_num = int(m.group(1))
            self.assertNotIn(gap_num, r5_items_by_gap, f"Duplicate R5 gap {gap_num}")
            r5_items_by_gap[gap_num] = item
        self.assertEqual(set(r5_items_by_gap.keys()), set(range(1, 13)))

        filled5 = p5["text"]
        for gap_num in range(1, 13):
            item = r5_items_by_gap[gap_num]
            self.assertEqual(len(item["options"]), 3)
            opt_ids = {o["id"] for o in item["options"]}
            cid = item["answerKey"]["correctOptionId"]
            self.assertIn(cid, opt_ids)
            ctext = next(o["text"] for o in item["options"] if o["id"] == cid)
            filled5 = filled5.replace("{" + str(gap_num) + "}", ctext)
        r5_filled_wc = count_words(filled5)
        self.assertGreaterEqual(r5_filled_wc, 375, f"r5_p1 filled too short: {r5_filled_wc}")
        self.assertLessEqual(r5_filled_wc, 425, f"r5_p1 filled too long: {r5_filled_wc}")

    def test_listening_structure_and_scripts(self) -> None:
        listening = self.form["papers"][1]
        tasks = listening["tasks"]

        total_select = sum(
            i.get("selectCount", 1) for t in tasks for i in t["items"]
        )
        total_points = sum(
            i.get("points", 1) for t in tasks for i in t["items"]
        )
        self.assertEqual(total_select, 38)
        self.assertEqual(total_points, 38)

        expected_specs = [
            ("listening_t1", "optionBank", "a1", "lc_es_f1_l1", 5),
            ("listening_t2", "threeOptions", "a2", "lc_es_f1_l2", 5),
            ("listening_t3", "match", "b1", "lc_es_f1_l3", 8),
            ("listening_t4", "threeOptions", "b2", "lc_es_f1_l4", 8),
            ("listening_t5", "threeOptions", "c1", "lc_es_f1_l5", 6),
            ("listening_t6", "optionBank", "c1", "lc_es_f1_l6", 1),
        ]
        for task, (tid, kind, lvl, cid, n_items) in zip(tasks, expected_specs):
            self.assertEqual(task["id"], tid)
            self.assertEqual(task["kind"], kind)
            self.assertEqual(task["targetLevel"], lvl)
            self.assertEqual(task["clipId"], cid)
            self.assertEqual(task["maxPlays"], 2)
            self.assertFalse(task.get("allowBackNavigation", False))
            self.assertEqual(len(task["items"]), n_items)

        # L1: 15 sharedOptions, 5 distinct keys
        l1 = tasks[0]
        self.assertEqual(len(l1["sharedOptions"]), 15)
        l1_shared_ids = {o["id"] for o in l1["sharedOptions"]}
        l1_keys = [i["answerKey"]["correctOptionId"] for i in l1["items"]]
        self.assertTrue(set(l1_keys) <= l1_shared_ids)
        self.assertEqual(len(set(l1_keys)), 5)

        # L2, L4, L5: 3 options each
        for t in (tasks[1], tasks[3], tasks[4]):
            for item in t["items"]:
                self.assertEqual(len(item["options"]), 3)
                opt_ids = {o["id"] for o in item["options"]}
                self.assertIn(item["answerKey"]["correctOptionId"], opt_ids)

        # L3: 11 sharedOptions, 8 distinct keys (3 leftover)
        l3 = tasks[2]
        self.assertEqual(len(l3["sharedOptions"]), 11)
        l3_shared_ids = {o["id"] for o in l3["sharedOptions"]}
        l3_keys = [i["answerKey"]["correctOptionId"] for i in l3["items"]]
        self.assertTrue(set(l3_keys) <= l3_shared_ids)
        self.assertEqual(len(set(l3_keys)), 8)

        # L6: 12 sharedOptions, 1 item selectCount=6, points=6, 6 distinct correctOptionIds
        l6 = tasks[5]
        self.assertEqual(len(l6["sharedOptions"]), 12)
        l6_shared_ids = {o["id"] for o in l6["sharedOptions"]}
        l6_item = l6["items"][0]
        self.assertEqual(l6_item["selectCount"], 6)
        self.assertEqual(l6_item["points"], 6)
        l6_keys = l6_item["answerKey"]["correctOptionIds"]
        self.assertEqual(len(l6_keys), 6)
        self.assertEqual(len(set(l6_keys)), 6)
        self.assertTrue(set(l6_keys) <= l6_shared_ids)

    def test_scripts_metadata_and_counts(self) -> None:
        self.assertEqual(self.scripts["schemaVersion"], 1)
        self.assertEqual(self.scripts["testId"], "siele_es_form1")
        self.assertEqual(self.scripts["languageCode"], "es")
        self.assertEqual(self.scripts["dialect"], "es-PR")
        self.assertIs(self.scripts["recorded"], False)
        self.assertEqual(self.scripts["ttsCallsExecuted"], 0)
        self.assertIs(self.scripts["approvalRequired"], True)

        clips = self.scripts["clips"]
        self.assertEqual(len(clips), 7)
        expected_ids = [
            "lc_es_sound_test",
            "lc_es_f1_l1",
            "lc_es_f1_l2",
            "lc_es_f1_l3",
            "lc_es_f1_l4",
            "lc_es_f1_l5",
            "lc_es_f1_l6",
        ]
        self.assertEqual([c["clipId"] for c in clips], expected_ids)

        clips_by_id = {c["clipId"]: c for c in clips}
        for task in self.form["papers"][1]["tasks"]:
            self.assertIn(task["clipId"], clips_by_id)
            self.assertEqual(clips_by_id[task["clipId"]]["taskId"], task["id"])

        recomputed_total_words = 0
        recomputed_total_chars = 0
        recomputed_task_chars = 0
        recomputed_sound_chars = 0
        recomputed_chars_no_spaces = 0
        recomputed_duration = 0

        for c in clips:
            joined = " ".join(line["text"] for line in c["lines"])
            self.assertEqual(c["spokenText"], joined)
            wc = len(WORD_RX.findall(joined))
            cc = len(joined)
            cc_ns = len(re.sub(r"\s+", "", joined))
            est_dur = round(wc * 60 / c["wpmTarget"])
            self.assertEqual(c["wordCount"], wc, f"wordCount mismatch in {c['clipId']}")
            self.assertEqual(c["charCount"], cc, f"charCount mismatch in {c['clipId']}")
            self.assertEqual(
                c["charCountNoSpaces"],
                cc_ns,
                f"charCountNoSpaces mismatch in {c['clipId']}",
            )
            self.assertEqual(
                c["estimatedDurationSeconds"],
                est_dur,
                f"estimatedDurationSeconds mismatch in {c['clipId']}",
            )
            if c["maxDurationSeconds"] is not None:
                self.assertLessEqual(
                    c["estimatedDurationSeconds"],
                    c["maxDurationSeconds"],
                    f"{c['clipId']} exceeds maxDurationSeconds",
                )
            speaker_ids = {s["id"] for s in c["speakers"]}
            for line in c["lines"]:
                self.assertIn(line["speaker"], speaker_ids)

            recomputed_total_words += wc
            recomputed_total_chars += cc
            recomputed_chars_no_spaces += cc_ns
            recomputed_duration += est_dur
            if c["taskId"] is None:
                recomputed_sound_chars += cc
            else:
                recomputed_task_chars += cc

        summary = self.scripts["summary"]
        self.assertEqual(summary["clipCount"], 7)
        self.assertEqual(summary["taskClipCount"], 6)
        self.assertEqual(summary["soundTestClipCount"], 1)
        self.assertEqual(summary["totalWordCount"], recomputed_total_words)
        self.assertEqual(summary["totalCharCount"], recomputed_total_chars)
        self.assertEqual(summary["taskClipsCharCount"], recomputed_task_chars)
        self.assertEqual(summary["soundTestCharCount"], recomputed_sound_chars)
        self.assertEqual(summary["totalCharCountNoSpaces"], recomputed_chars_no_spaces)
        self.assertEqual(summary["estimatedTotalDurationSeconds"], recomputed_duration)

        # Task-specific script assertions
        self.assertLessEqual(clips_by_id["lc_es_f1_l1"]["estimatedDurationSeconds"], 120)
        self.assertLessEqual(clips_by_id["lc_es_f1_l2"]["estimatedDurationSeconds"], 180)
        self.assertEqual(len(clips_by_id["lc_es_f1_l2"]["lines"]), 5)
        self.assertEqual(len(clips_by_id["lc_es_f1_l3"]["speakers"]), 8)
        self.assertEqual(len(clips_by_id["lc_es_f1_l3"]["lines"]), 8)
        self.assertLessEqual(clips_by_id["lc_es_f1_l4"]["estimatedDurationSeconds"], 240)
        self.assertEqual(len(clips_by_id["lc_es_f1_l4"]["speakers"]), 2)
        self.assertEqual(len(clips_by_id["lc_es_f1_l5"]["lines"]), 6)
        self.assertEqual(len(clips_by_id["lc_es_f1_l6"]["speakers"]), 1)

    def test_anti_guessing_and_option_distribution(self) -> None:
        # 1) In every threeOptions task, no single option gets >= half of items.
        for paper in self.form["papers"]:
            for task in paper["tasks"]:
                if task["kind"] == "threeOptions":
                    counts = Counter(
                        i["answerKey"]["correctOptionId"] for i in task["items"]
                    )
                    n_items = len(task["items"])
                    for opt_id, cnt in counts.items():
                        self.assertLess(
                            cnt * 2,
                            n_items,
                            f"{task['id']} option {opt_id} appears {cnt}/{n_items} (>= half)",
                        )

        # 2) Simulate tapping option index 0, 1, or 2 (or full selectCount slices
        #    for multi-select items) with stop-when-under-half rule.
        for paper in self.form["papers"]:
            skill = paper["skill"]
            for opt_index in (0, 1, 2):
                correct = 0
                for task in paper["tasks"]:
                    task_correct = 0
                    task_total = sum(
                        i.get("selectCount", 1) for i in task["items"]
                    )
                    shared = task.get("sharedOptions", [])
                    for item in task["items"]:
                        opts = item.get("options") or shared
                        select_count = item.get("selectCount", 1)
                        key = item["answerKey"]
                        if select_count > 1:
                            if len(opts) < select_count:
                                continue
                            picked_ids = {
                                opts[(opt_index + j) % len(opts)]["id"]
                                for j in range(select_count)
                            }
                            task_correct += sum(
                                1
                                for pid in picked_ids
                                if pid in key["correctOptionIds"]
                            )
                        else:
                            if opt_index >= len(opts):
                                continue
                            picked = opts[opt_index]["id"]
                            if "correctOptionId" in key:
                                if picked == key["correctOptionId"]:
                                    task_correct += 1
                            elif "correctOptionIds" in key:
                                if picked in key["correctOptionIds"]:
                                    task_correct += 1
                    correct += task_correct
                    if task_correct * 2 < task_total:
                        break
                pts = siele_points_from_correct(correct)
                lvl = siele_level_for_points(skill, pts)
                # verify_with_contracts.dart verifies exact sieleLevelForPoints
                # thresholds directly against coqui_contracts.
                self.assertLessEqual(
                    pts,
                    32,
                    f"{skill} blind tap index {opt_index} scored {pts} pts ({lvl})",
                )
                self.assertEqual(lvl, "belowA1")

            # Also verify multi-select items (e.g. L6) cannot get > half on
            # first-k, last-k, or shifted-window blind selections.
            for task in paper["tasks"]:
                shared = task.get("sharedOptions", [])
                for item in task["items"]:
                    select_count = item.get("selectCount", 1)
                    if select_count <= 1:
                        continue
                    opts = item.get("options") or shared
                    self.assertGreaterEqual(len(opts), select_count)
                    correct_ids = set(item["answerKey"]["correctOptionIds"])
                    slices = [
                        ("first", opts[:select_count]),
                        ("last", opts[-select_count:]),
                    ] + [
                        (
                            f"shift_{opt_index}",
                            opts[opt_index : opt_index + select_count],
                        )
                        for opt_index in (0, 1, 2)
                        if opt_index + select_count <= len(opts)
                    ]
                    for label, opt_slice in slices:
                        matched = sum(
                            1 for o in opt_slice if o["id"] in correct_ids
                        )
                        self.assertLessEqual(
                            matched,
                            select_count // 2,
                            f"{task['id']} {item['id']} {label} slice got {matched}/{select_count}",
                        )

    def test_spanish_guardrails(self) -> None:
        all_strings = collect_spanish_strings(self.form) + collect_spanish_strings(
            self.scripts
        )
        combined = "\n".join(all_strings)
        self.assertIn("ustedes", combined.lower())

        for text in all_strings:
            m = VOSOTROS_PRONOUN_RX.search(text)
            self.assertIsNone(m, f"Forbidden vosotros pronoun '{m and m.group(0)}' in: {text}")
            for m in VOSOTROS_AIS_EIS_RX.finditer(text):
                w = m.group(0).lower()
                self.assertIn(
                    w,
                    ALLOWED_AIS_EIS_WORDS,
                    f"Forbidden -áis/-éis verb '{m.group(0)}' in: {text}",
                )
            for m in WORD_ENDING_IS_RX.finditer(text):
                w = m.group(0).lower()
                self.assertIn(w, ALLOWED_IS_WORDS, f"Suspicious -ís word '{w}' in: {text}")
            m = BANNED_PET_NAMES_RX.search(text)
            self.assertIsNone(m, f"Banned pet name '{m and m.group(0)}' in: {text}")
            m = DEPRECATED_FORT_RX.search(text)
            self.assertIsNone(m, f"Deprecated fort wording '{m and m.group(0)}' in: {text}")


def print_summary() -> None:
    form = json.loads(FORM_PATH.read_text(encoding="utf-8"))
    scripts = json.loads(SCRIPTS_PATH.read_text(encoding="utf-8"))

    print("=== SIELE Level Check Form 1 Summary ===")
    for paper in form["papers"]:
        total_q = sum(i.get("selectCount", 1) for t in paper["tasks"] for i in t["items"])
        print(
            f"Paper: {paper['id']} ({paper['skill']}) | tasks={len(paper['tasks'])} "
            f"| scoredQuestions={total_q} | time={paper['timeLimitSeconds']}s"
        )
        for t in paper["tasks"]:
            tq = sum(i.get("selectCount", 1) for i in t["items"])
            print(
                f"  - T{t['number']} {t['id']} [{t['targetLevel'].upper()} {t['kind']}]: "
                f"{tq} scored pts/questions"
            )
            for p in t.get("passages", []):
                bw = count_words(p["text"])
                extra = ""
                if t["kind"] == "fillGap":
                    filled = p["text"]
                    for item in t["items"]:
                        if item["passageId"] == p["id"]:
                            g = re.search(r"(\d+)$", item["prompt"]).group(1)
                            cid = item["answerKey"]["correctOptionId"]
                            ct = next(o["text"] for o in item["options"] if o["id"] == cid)
                            filled = filled.replace("{" + g + "}", ct)
                    extra = f", filled={count_words(filled)}w"
                print(f"      passage {p['id']}: base={bw}w{extra}")

    print("\n=== Listening Clips (Character Counts to Record) ===")
    print(
        f"{'clipId':<18} {'taskId':<14} {'lvl':<10} {'words':>5} {'chars':>6} "
        f"{'noSpc':>6} {'estSec':>6}"
    )
    for c in scripts["clips"]:
        print(
            f"{c['clipId']:<18} {str(c['taskId']):<14} {c['level']:<10} "
            f"{c['wordCount']:>5} {c['charCount']:>6} "
            f"{c['charCountNoSpaces']:>6} {c['estimatedDurationSeconds']:>6}"
        )
    s = scripts["summary"]
    print(
        f"\nTotals: clips={s['clipCount']} (task={s['taskClipCount']}, soundTest={s['soundTestClipCount']}), "
        f"words={s['totalWordCount']}, "
        f"taskClipsCharCount={s['taskClipsCharCount']}, "
        f"soundTestCharCount={s['soundTestCharCount']}, "
        f"totalCharCount={s['totalCharCount']}, "
        f"totalCharCountNoSpaces={s['totalCharCountNoSpaces']}, "
        f"estDuration={s['estimatedTotalDurationSeconds']}s, "
        f"recorded={scripts['recorded']}, ttsCallsExecuted={scripts['ttsCallsExecuted']}"
    )


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(LevelCheckValidationTest)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    print()
    print_summary()
    if not result.wasSuccessful():
        raise SystemExit(1)
