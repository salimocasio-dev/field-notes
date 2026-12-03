#!/usr/bin/env python3
"""Verification suite for the Spanish DELE A1 stage exam (`content/check/es/`)."""

from __future__ import annotations

import json
import re
import unittest
from collections import Counter
from pathlib import Path

CHECK_DIR = Path(__file__).resolve().parent
REPO_ROOT = CHECK_DIR.parent.parent.parent
FORM_PATH = CHECK_DIR / "stage_exam_a1_form1.json"
SCRIPTS_PATH = CHECK_DIR / "stage_exam_a1_form1_scripts.json"
WORD_ASSETS_INDEX = REPO_ROOT / "historia" / "libros" / "word_assets" / "index.json"
WORD_ASSETS_DIR = REPO_ROOT / "historia" / "libros"

WORD_RX = re.compile(r"[0-9A-Za-zÁÉÍÓÚÜÑáéíóúüñ]+")
EMAIL_RX = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")
OPTION_PREFIX_RX = re.compile(r"^[A-L]\.\s+")
OPTION_REF_RX = re.compile(r"^((?:Mensaje|Anuncio)\s+)[A-J]$")

HUMAN_TEXT_KEYS = {
    "title",
    "instructions",
    "text",
    "prompt",
    "spokenText",
    "points",
    "requiredPoints",
    "sampleAnswers",
    "name",
}
NON_HUMAN_META_KEYS = {
    "id",
    "kind",
    "languageCode",
    "stage",
    "skill",
    "targetLevel",
    "targetLevelMax",
    "label",
    "picture",
    "passageId",
    "clipId",
    "correctOptionId",
    "correctOptionIds",
    "testId",
    "dialect",
    "paperSkill",
    "taskId",
    "itemId",
    "level",
    "pacingStyle",
    "role",
    "speaker",
}

# Language & guardrail patterns
VOSOTROS_PRONOUN_RX = re.compile(
    r"\b(?:vosotr[oa]s|vuestr[oa]s?|os|sois)\b", re.IGNORECASE
)
VOSOTROS_AIS_EIS_RX = re.compile(
    r"\b[a-záéíóúüñ]+(?:áis|éis)\b", re.IGNORECASE
)
ALLOWED_AIS_EIS_WORDS = {"seis", "dieciséis", "veintiséis"}
WORD_ENDING_IS_RX = re.compile(r"\b[a-záéíóúüñ]+ís\b", re.IGNORECASE)
ALLOWED_IS_WORDS = {"país"}
BANNED_PET_NAMES_RX = re.compile(
    r"\b(?:mi\s+amor|nen[ea]|cariño)\b", re.IGNORECASE
)
DEPRECATED_FRAMING_RX = re.compile(
    r"\b(?:fort|fuerte|muralla|map|mapa|119|cuento\s+\d+|historia\s+\d+|story\s+\d+)\b",
    re.IGNORECASE,
)

DEPRECATED_VOCAB_WORDS = {"fuerte", "muralla", "mapa"}
SLUG_ARTIFACTS = {
    "camal",
    "camar",
    "choc",
    "cq",
    "denada",
    "fo",
    "hab",
    "mant",
    "pzhuevo",
    "pzpollo",
    "salhuevo",
    "salpollo",
    "toc",
}

# Explicit, short, documented list of non-course words used in rubrics, forms, and names.
# Strictly <= 65 words, disjoint from the A1 course vocabulary, every entry actually used.
ALLOWED_EXTRA_WORDS = {
    # Essential DELE rubric & instruction words
    "anuncio",
    "anuncios",
    "complete",
    "contestar",
    "conteste",
    "conversación",
    "conversaciones",
    "ejemplo",
    "elija",
    "escriba",
    "escuche",
    "examinador",
    "formulario",
    "frase",
    "frases",
    "hable",
    "imagen",
    "imágenes",
    "lea",
    "leer",
    "mensaje",
    "mensajes",
    "opción",
    "opciones",
    "palabras",
    "pregunta",
    "preguntas",
    "pregunte",
    "preséntese",
    "programa",
    "puntos",
    "relacione",
    "respuestas",
    "segundos",
    "sonido",
    "tarjetas",
    "tema",
    "usar",
    # Essential DELE A1 form & everyday words
    "apellidos",
    "ciudad",
    "cocinar",
    "cuesta",
    "edad",
    "electrónico",
    "empieza",
    "gratis",
    "país",
    "persona",
    "puede",
    "termina",
    # Proper names & Puerto Rican city/surname
    "carlos",
    "elena",
    "mateo",
    "ponce",
    "rivera",
    "rosa",
    "sofía",
}


def count_words(text: str) -> int:
    return len(WORD_RX.findall(text))


def extract_a1_course_vocabulary() -> set[str]:
    """Dynamically extract committed A1 course Spanish word tokens."""
    vocab: set[str] = set()

    def add_text(value: object) -> None:
        if not isinstance(value, str):
            return
        for raw in WORD_RX.findall(value):
            wl = raw.lower()
            if len(wl) == 1 and wl not in {"a", "e", "o", "u", "y"}:
                continue
            if any(ch.isdigit() for ch in wl):
                continue
            if wl in DEPRECATED_VOCAB_WORDS or wl in SLUG_ARTIFACTS:
                continue
            vocab.add(wl)

    for path in sorted((REPO_ROOT / "content" / "lines" / "es").glob("*.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        if path.name == "words.json":
            # Use only the Spanish keys of words.json (values are validated Spanish-only separately).
            for k in data.get("words", {}).keys():
                add_text(k)
            continue
        for field in ("focus_words", "back_again", "also_heard"):
            for item in data.get(field, []):
                add_text(item)
        for v in data.get("palabras", {}).values():
            add_text(v)
        clips = data.get("clips", {})
        if isinstance(clips, dict):
            for c in clips.values():
                if isinstance(c, dict):
                    add_text(c.get("text"))
        elif isinstance(clips, list):
            for c in clips:
                if isinstance(c, dict):
                    add_text(c.get("text"))

    for path in sorted(
        (REPO_ROOT / "coqui" / "app" / "assets" / "previa" / "cuentos").glob("*.json")
    ):
        data = json.loads(path.read_text(encoding="utf-8"))
        for field in ("focus_words", "back_again", "also_heard"):
            for item in data.get(field, []):
                add_text(item)
        for v in data.get("palabras", {}).values():
            add_text(v)
        clips = data.get("clips", {})
        if isinstance(clips, dict):
            for c in clips.values():
                if isinstance(c, dict):
                    add_text(c.get("text"))
        elif isinstance(clips, list):
            for c in clips:
                if isinstance(c, dict):
                    add_text(c.get("text"))

    sig = json.loads(
        (REPO_ROOT / "historia" / "datos" / "significados.json").read_text(
            encoding="utf-8"
        )
    )
    for k in sig.get("palabras", {}).keys():
        add_text(k)

    return vocab


def collect_human_strings(obj: object) -> list[str]:
    """Collect all human-facing Spanish strings from form or scripts JSON."""
    out: list[str] = []
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k in HUMAN_TEXT_KEYS:
                if isinstance(v, str):
                    out.append(v)
                    continue
                if isinstance(v, list) and all(isinstance(s, str) for s in v):
                    out.extend(v)
                    continue
            out.extend(collect_human_strings(v))
    elif isinstance(obj, list):
        for item in obj:
            out.extend(collect_human_strings(item))
    return out


def load_word_assets() -> set[str]:
    idx = json.loads(WORD_ASSETS_INDEX.read_text(encoding="utf-8"))
    return {p["img"] for p in idx["palabras"] if p.get("img")}


class StageExamA1ValidationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.form = json.loads(FORM_PATH.read_text(encoding="utf-8"))
        cls.scripts = json.loads(SCRIPTS_PATH.read_text(encoding="utf-8"))
        cls.course_vocab = extract_a1_course_vocabulary()
        cls.word_assets = load_word_assets()

    def _assert_picture_valid(self, pic_path: str) -> None:
        self.assertIn(pic_path, self.word_assets, f"{pic_path} not in word_assets/index.json")
        self.assertTrue(
            (WORD_ASSETS_DIR / pic_path).is_file(),
            f"{pic_path} missing on disk under {WORD_ASSETS_DIR}",
        )

    def test_top_level_schema_and_papers(self) -> None:
        self.assertEqual(self.form["id"], "dele_es_a1_form1")
        self.assertEqual(self.form["kind"], "stageExam")
        self.assertEqual(self.form["languageCode"], "es")
        self.assertEqual(self.form["stage"], "a1")

        papers = self.form["papers"]
        self.assertEqual(len(papers), 4)

        reading, listening, writing, speaking = papers
        self.assertEqual(reading["id"], "dele_es_a1_form1_reading")
        self.assertEqual(reading["skill"], "reading")
        self.assertEqual(reading["timeLimitSeconds"], 2700)
        self.assertEqual(reading["maxPoints"], 25)
        self.assertTrue(reading.get("allowsTaskNavigation", False))
        self.assertNotIn("prepSeconds", reading)

        self.assertEqual(listening["id"], "dele_es_a1_form1_listening")
        self.assertEqual(listening["skill"], "listening")
        self.assertEqual(listening["timeLimitSeconds"], 1500)
        self.assertEqual(listening["maxPoints"], 25)
        self.assertTrue(listening.get("requiresAudioCheck", False))
        self.assertFalse(listening.get("allowsTaskNavigation", False))

        self.assertEqual(writing["id"], "dele_es_a1_form1_writing")
        self.assertEqual(writing["skill"], "writing")
        self.assertEqual(writing["timeLimitSeconds"], 1500)
        self.assertEqual(writing["maxPoints"], 25)
        self.assertTrue(writing.get("allowsTaskNavigation", False))

        self.assertEqual(speaking["id"], "dele_es_a1_form1_speaking")
        self.assertEqual(speaking["skill"], "speaking")
        self.assertEqual(speaking["timeLimitSeconds"], 600)
        self.assertEqual(speaking["prepSeconds"], 600)
        self.assertEqual(speaking["maxPoints"], 25)
        self.assertTrue(speaking.get("requiresAudioCheck", False))
        self.assertFalse(speaking.get("allowsTaskNavigation", False))

        for paper in papers:
            scored_points = sum(
                i.get("points", 1)
                for t in paper["tasks"]
                for i in t["items"]
                if not i.get("isExample", False)
            )
            self.assertEqual(
                scored_points,
                25,
                f"{paper['id']} scored points = {scored_points} != 25",
            )

    def test_unique_ids_and_non_empty_strings(self) -> None:
        paper_ids: set[str] = set()
        task_ids: set[str] = set()
        for paper in self.form["papers"]:
            self.assertNotIn(paper["id"], paper_ids)
            paper_ids.add(paper["id"])
            for idx, task in enumerate(paper["tasks"], start=1):
                self.assertEqual(task["number"], idx)
                self.assertEqual(task["targetLevel"], "a1")
                self.assertNotIn(task["id"], task_ids)
                task_ids.add(task["id"])
                self.assertTrue(task["title"].strip())
                self.assertTrue(task["instructions"].strip())

                passage_ids: set[str] = set()
                for p in task.get("passages", []):
                    self.assertNotIn(p["id"], passage_ids)
                    passage_ids.add(p["id"])
                    if "text" in p:
                        self.assertTrue(p["text"].strip())

                shared_ids: set[str] = set()
                for o in task.get("sharedOptions", []):
                    self.assertNotIn(o["id"], shared_ids)
                    shared_ids.add(o["id"])
                    self.assertTrue(o.get("text") or o.get("picture"))

                item_ids: set[str] = set()
                for item in task["items"]:
                    self.assertNotIn(item["id"], item_ids)
                    item_ids.add(item["id"])
                    self.assertTrue(item["prompt"].strip())
                    if "passageId" in item:
                        self.assertIn(item["passageId"], passage_ids)
                    if item.get("isExample", False):
                        self.assertEqual(item.get("points"), 0)
                    else:
                        self.assertGreater(item.get("points", 1), 0)

    def test_reading_structure(self) -> None:
        reading = self.form["papers"][0]
        tasks = reading["tasks"]
        self.assertEqual(len(tasks), 4)

        expected = [
            ("reading_t1", "threeOptions", 1, 5, 3),
            ("reading_t2", "match", 1, 6, 10),
            ("reading_t3", "match", 1, 6, 10),
            ("reading_t4", "threeOptions", 1, 8, 3),
        ]
        for task, (tid, kind, n_ex, n_sc, n_opts) in zip(tasks, expected):
            self.assertEqual(task["id"], tid)
            self.assertEqual(task["kind"], kind)
            self.assertTrue(task.get("allowBackNavigation", False))
            examples = [i for i in task["items"] if i.get("isExample", False)]
            scored = [i for i in task["items"] if not i.get("isExample", False)]
            self.assertEqual(len(examples), n_ex)
            self.assertEqual(len(scored), n_sc)
            if kind == "match":
                self.assertEqual(len(task["sharedOptions"]), n_opts)
            else:
                for item in task["items"]:
                    self.assertEqual(len(item["options"]), n_opts)

        # R1: email 90-130 words, >= 2 scored items with picture options (no text), max 2 per option
        r1 = tasks[0]
        self.assertEqual(len(r1["passages"]), 1)
        r1_wc = count_words(r1["passages"][0]["text"])
        self.assertGreaterEqual(r1_wc, 90)
        self.assertLessEqual(r1_wc, 130)
        r1_scored = [i for i in r1["items"] if not i.get("isExample", False)]
        pic_items = 0
        for item in r1_scored:
            has_pic = all("picture" in o and "text" not in o for o in item["options"])
            if has_pic:
                pic_items += 1
                pics = [o["picture"] for o in item["options"]]
                self.assertEqual(len(set(pics)), 3)
                for p in pics:
                    self._assert_picture_valid(p)
        self.assertGreaterEqual(pic_items, 2)
        r1_counts = Counter(i["answerKey"]["correctOptionId"] for i in r1_scored)
        self.assertTrue(all(v <= 2 for v in r1_counts.values()), f"R1 key skew: {r1_counts}")

        # R2 & R3: 10 passages A..J, 10 neutral sharedOptions A..J, example A, 6 distinct B..J
        for t, ref_prefix in ((tasks[1], "Mensaje"), (tasks[2], "Anuncio")):
            self.assertEqual(len(t["passages"]), 10)
            self.assertEqual(
                [o["id"] for o in t["sharedOptions"]],
                list("ABCDEFGHIJ"),
            )
            self.assertEqual(
                [o["label"] for o in t["sharedOptions"]],
                list("ABCDEFGHIJ"),
            )
            self.assertEqual(
                [o["text"] for o in t["sharedOptions"]],
                [f"{ref_prefix} {letter}" for letter in "ABCDEFGHIJ"],
            )
            ex = [i for i in t["items"] if i.get("isExample", False)][0]
            self.assertEqual(ex["answerKey"]["correctOptionId"], "A")
            sc_keys = [
                i["answerKey"]["correctOptionId"]
                for i in t["items"]
                if not i.get("isExample", False)
            ]
            self.assertEqual(len(sc_keys), 6)
            self.assertEqual(len(set(sc_keys)), 6)
            self.assertTrue(set(sc_keys) <= set("BCDEFGHIJ"))

        # R4: 1 passage, max 3 per option across 8 scored items
        r4 = tasks[3]
        self.assertEqual(len(r4["passages"]), 1)
        r4_scored = [i for i in r4["items"] if not i.get("isExample", False)]
        r4_counts = Counter(i["answerKey"]["correctOptionId"] for i in r4_scored)
        self.assertTrue(all(v <= 3 for v in r4_counts.values()), f"R4 key skew: {r4_counts}")

    def test_listening_structure(self) -> None:
        listening = self.form["papers"][1]
        tasks = listening["tasks"]
        self.assertEqual(len(tasks), 4)

        expected = [
            ("listening_t1", "pictureOptions", 1, 5),
            ("listening_t2", "match", 1, 5),
            ("listening_t3", "match", 1, 8),
            ("listening_t4", "optionBank", 1, 7),
        ]
        for task, (tid, kind, n_ex, n_sc) in zip(tasks, expected):
            self.assertEqual(task["id"], tid)
            self.assertEqual(task["kind"], kind)
            self.assertEqual(task["maxPlays"], 2)
            self.assertFalse(task.get("allowBackNavigation", False))
            examples = [i for i in task["items"] if i.get("isExample", False)]
            scored = [i for i in task["items"] if not i.get("isExample", False)]
            self.assertEqual(len(examples), n_ex)
            self.assertEqual(len(scored), n_sc)

        # L1: pictureOptions, 3 distinct real pictures per item (no text), max 2 per option
        l1 = tasks[0]
        for item in l1["items"]:
            self.assertTrue(item.get("clipId", "").startswith("dele_es_a1_f1_l1_"))
            self.assertEqual(len(item["options"]), 3)
            pics = []
            for opt in item["options"]:
                self.assertIn("picture", opt)
                self.assertNotIn("text", opt)
                self._assert_picture_valid(opt["picture"])
                pics.append(opt["picture"])
            self.assertEqual(len(set(pics)), 3)
        l1_scored = [i for i in l1["items"] if not i.get("isExample", False)]
        l1_counts = Counter(i["answerKey"]["correctOptionId"] for i in l1_scored)
        self.assertTrue(all(v <= 2 for v in l1_counts.values()), f"L1 key skew: {l1_counts}")

        # L2: 9 sharedOptions A..I with real pictures (no text), 5 distinct from B..I
        l2 = tasks[1]
        self.assertEqual([o["id"] for o in l2["sharedOptions"]], list("ABCDEFGHI"))
        l2_pics = []
        for opt in l2["sharedOptions"]:
            self.assertIn("picture", opt)
            self.assertNotIn("text", opt)
            self._assert_picture_valid(opt["picture"])
            l2_pics.append(opt["picture"])
        self.assertEqual(len(set(l2_pics)), 9)
        l2_ex = [i for i in l2["items"] if i.get("isExample", False)][0]
        self.assertEqual(l2_ex["answerKey"]["correctOptionId"], "A")
        l2_keys = [
            i["answerKey"]["correctOptionId"]
            for i in l2["items"]
            if not i.get("isExample", False)
        ]
        self.assertEqual(len(set(l2_keys)), 5)
        self.assertTrue(set(l2_keys) <= set("BCDEFGHI"))

        # L3: 12 sharedOptions A..L, single task clipId, 8 distinct from B..L
        l3 = tasks[2]
        self.assertEqual(l3.get("clipId"), "dele_es_a1_f1_l3")
        self.assertEqual([o["id"] for o in l3["sharedOptions"]], list("ABCDEFGHIJKL"))
        l3_ex = [i for i in l3["items"] if i.get("isExample", False)][0]
        self.assertEqual(l3_ex["answerKey"]["correctOptionId"], "A")
        l3_keys = [
            i["answerKey"]["correctOptionId"]
            for i in l3["items"]
            if not i.get("isExample", False)
        ]
        self.assertEqual(len(set(l3_keys)), 8)
        self.assertTrue(set(l3_keys) <= set("BCDEFGHIJKL"))

        # L4: 9 sharedOptions A..I, preReadSeconds=30, 7 distinct from B..I
        l4 = tasks[3]
        self.assertEqual(l4.get("clipId"), "dele_es_a1_f1_l4")
        self.assertEqual(l4.get("preReadSeconds"), 30)
        self.assertEqual([o["id"] for o in l4["sharedOptions"]], list("ABCDEFGHI"))
        l4_ex = [i for i in l4["items"] if i.get("isExample", False)][0]
        self.assertEqual(l4_ex["answerKey"]["correctOptionId"], "A")
        l4_keys = [
            i["answerKey"]["correctOptionId"]
            for i in l4["items"]
            if not i.get("isExample", False)
        ]
        self.assertEqual(len(set(l4_keys)), 7)
        self.assertTrue(set(l4_keys) <= set("BCDEFGHI"))

    def test_writing_structure_and_sample_word_counts(self) -> None:
        writing = self.form["papers"][2]
        tasks = writing["tasks"]
        self.assertEqual(len(tasks), 2)

        w1, w2 = tasks
        self.assertEqual(w1["id"], "writing_t1")
        self.assertEqual(w1["kind"], "writtenAnswer")
        self.assertTrue(w1.get("allowBackNavigation", False))
        self.assertEqual(len(w1["items"]), 9)
        for f_item in w1["items"][:6]:
            self.assertEqual(f_item["selectCount"], 0)
            self.assertEqual(f_item["points"], 0.5)
            self.assertEqual(f_item["answerKey"]["minWords"], 1)
            self.assertEqual(f_item["answerKey"]["maxWords"], 5)

        expected_short = [
            ("w1_a1", 3, 5, 10),
            ("w1_a2", 3, 5, 10),
            ("w1_a3", 3.5, 10, 15),
        ]
        for item, (iid, pts, mn, mx) in zip(w1["items"][6:], expected_short):
            self.assertEqual(item["id"], iid)
            self.assertEqual(item["selectCount"], 0)
            self.assertEqual(item["points"], pts)
            ak = item["answerKey"]
            self.assertEqual(ak["minWords"], mn)
            self.assertEqual(ak["maxWords"], mx)
            self.assertTrue(ak["requiredPoints"])
            self.assertTrue(ak["sampleAnswers"])

        self.assertEqual(w2["id"], "writing_t2")
        self.assertEqual(w2["kind"], "writtenAnswer")
        self.assertTrue(w2.get("allowBackNavigation", False))
        self.assertEqual(len(w2["passages"]), 1)
        self.assertEqual(len(w2["passages"][0]["points"]), 4)
        self.assertEqual(len(w2["items"]), 1)
        w2_item = w2["items"][0]
        self.assertEqual(w2_item["id"], "w2_q1")
        self.assertEqual(w2_item["selectCount"], 0)
        self.assertEqual(w2_item["points"], 12.5)
        self.assertEqual(w2_item["answerKey"]["minWords"], 30)
        self.assertEqual(w2_item["answerKey"]["maxWords"], 40)
        self.assertEqual(len(w2_item["answerKey"]["requiredPoints"]), 4)

        for task in tasks:
            for item in task["items"]:
                ak = item["answerKey"]
                mn, mx = ak["minWords"], ak["maxWords"]
                for sample in ak["sampleAnswers"]:
                    wc = count_words(sample)
                    self.assertGreaterEqual(wc, mn, f"{item['id']} sample too short: {wc}")
                    self.assertLessEqual(wc, mx, f"{item['id']} sample too long: {wc}")

    def test_speaking_structure(self) -> None:
        speaking = self.form["papers"][3]
        tasks = speaking["tasks"]
        self.assertEqual(len(tasks), 3, "DELE A1 2020 has exactly 3 speaking tasks (no Task 4)")

        s1, s2, s3 = tasks
        self.assertEqual(s1["id"], "speaking_t1")
        self.assertEqual(s1["kind"], "spokenAnswer")
        self.assertEqual(s1["prepSeconds"], 300)
        self.assertEqual(s1["responseSeconds"], 120)
        self.assertEqual(len(s1["passages"]), 1)
        self.assertEqual(len(s1["passages"][0]["points"]), 6)
        self.assertEqual(len(s1["items"]), 1)
        self.assertEqual(s1["items"][0]["selectCount"], 0)
        self.assertEqual(s1["items"][0]["points"], 8)

        self.assertEqual(s2["id"], "speaking_t2")
        self.assertEqual(s2["kind"], "spokenAnswer")
        self.assertEqual(s2["prepSeconds"], 300)
        self.assertEqual(s2["responseSeconds"], 180)
        self.assertEqual(s2["choosePromptCount"], 1)
        self.assertEqual(len(s2["passages"]), 2)
        for card in s2["passages"]:
            self.assertEqual(len(card["points"]), 5)
        self.assertEqual(len(s2["items"]), 1)
        self.assertEqual(s2["items"][0]["selectCount"], 0)
        self.assertEqual(s2["items"][0]["points"], 8)
        self.assertEqual(len(s2["items"][0]["answerKey"]["sampleAnswers"]), 2)

        self.assertEqual(s3["id"], "speaking_t3")
        self.assertEqual(s3["kind"], "spokenAnswer")
        self.assertNotIn("prepSeconds", s3)
        self.assertEqual(s3["responseSeconds"], 240)
        self.assertEqual(len(s3["passages"]), 2)
        self.assertEqual(s3["passages"][0]["clipId"], "dele_es_a1_f1_s3_c1")
        self.assertEqual(s3["passages"][1]["clipId"], "dele_es_a1_f1_s3_c2")
        self.assertEqual(len(s3["items"]), 2)
        self.assertEqual(s3["items"][0]["id"], "s3_answer")
        self.assertEqual(s3["items"][0]["selectCount"], 0)
        self.assertEqual(s3["items"][0]["points"], 5)
        self.assertEqual(s3["items"][1]["id"], "s3_ask")
        self.assertEqual(s3["items"][1]["selectCount"], 0)
        self.assertEqual(s3["items"][1]["points"], 4)
        self.assertEqual(len(s3["items"][1]["answerKey"]["requiredPoints"]), 2)

    def test_scripts_integrity_and_counts(self) -> None:
        self.assertEqual(self.scripts["schemaVersion"], 1)
        self.assertEqual(self.scripts["testId"], "dele_es_a1_form1")
        self.assertEqual(self.scripts["languageCode"], "es")
        self.assertEqual(self.scripts["dialect"], "es-PR")
        self.assertIs(self.scripts["recorded"], False)
        self.assertEqual(self.scripts["ttsCallsExecuted"], 0)
        self.assertIs(self.scripts["approvalRequired"], True)

        clips = self.scripts["clips"]
        self.assertEqual(len(clips), 17)
        clips_by_id = {c["clipId"]: c for c in clips}
        self.assertEqual(len(clips_by_id), 17)

        # Collect all clipIds referenced in form
        form_clip_ids: set[str] = set()
        for paper in self.form["papers"]:
            for task in paper["tasks"]:
                if "clipId" in task:
                    form_clip_ids.add(task["clipId"])
                for p in task.get("passages", []):
                    if "clipId" in p:
                        form_clip_ids.add(p["clipId"])
                for i in task["items"]:
                    if "clipId" in i:
                        form_clip_ids.add(i["clipId"])

        self.assertEqual(
            set(clips_by_id.keys()),
            form_clip_ids | {"dele_es_a1_sound_test"},
        )

        tot_words = 0
        tot_chars = 0
        tot_no_spc = 0
        tot_dur = 0
        l_chars = 0
        s_chars = 0
        st_chars = 0

        for c in clips:
            joined = " ".join(line["text"] for line in c["lines"])
            self.assertEqual(c["spokenText"], joined)
            wc = count_words(joined)
            cc = len(joined)
            cc_ns = len(re.sub(r"\s+", "", joined))
            est_dur = round(wc * 60 / c["wpmTarget"])
            self.assertEqual(c["wordCount"], wc)
            self.assertEqual(c["charCount"], cc)
            self.assertEqual(c["charCountNoSpaces"], cc_ns)
            self.assertEqual(c["estimatedDurationSeconds"], est_dur)
            if c["maxDurationSeconds"] is not None:
                self.assertLessEqual(est_dur, c["maxDurationSeconds"])
            speaker_ids = {s["id"] for s in c["speakers"]}
            for line in c["lines"]:
                self.assertIn(line["speaker"], speaker_ids)

            tot_words += wc
            tot_chars += cc
            tot_no_spc += cc_ns
            tot_dur += est_dur
            if c["paperSkill"] == "listening":
                l_chars += cc
            elif c["paperSkill"] == "speaking":
                s_chars += cc
            elif c["paperSkill"] == "sound_test":
                st_chars += cc
            else:
                self.fail(f"Unexpected paperSkill: {c['paperSkill']}")

        summary = self.scripts["summary"]
        self.assertEqual(summary["clipCount"], 17)
        self.assertEqual(summary["listeningClipCount"], 14)
        self.assertEqual(summary["speakingClipCount"], 2)
        self.assertEqual(summary["soundTestClipCount"], 1)
        self.assertEqual(summary["totalWordCount"], tot_words)
        self.assertEqual(summary["listeningClipsCharCount"], l_chars)
        self.assertEqual(summary["speakingClipsCharCount"], s_chars)
        self.assertEqual(summary["soundTestCharCount"], st_chars)
        self.assertEqual(summary["totalCharCount"], tot_chars)
        self.assertEqual(summary["totalCharCountNoSpaces"], tot_no_spc)
        self.assertEqual(summary["estimatedTotalDurationSeconds"], tot_dur)

    def test_a1_course_vocabulary_and_allowed_extras(self) -> None:
        self.assertLessEqual(
            len(ALLOWED_EXTRA_WORDS),
            65,
            f"ALLOWED_EXTRA_WORDS has {len(ALLOWED_EXTRA_WORDS)} words (> 65)",
        )
        overlap = self.course_vocab & ALLOWED_EXTRA_WORDS
        self.assertEqual(
            overlap,
            set(),
            f"ALLOWED_EXTRA_WORDS overlaps course vocab: {sorted(overlap)}",
        )

        used_tokens: set[str] = set()
        unknown_tokens: dict[str, list[str]] = {}
        all_strings = collect_human_strings(self.form) + collect_human_strings(
            self.scripts
        )
        for text in all_strings:
            cleaned = EMAIL_RX.sub(" ", text)
            cleaned = OPTION_PREFIX_RX.sub("", cleaned)
            cleaned = OPTION_REF_RX.sub(r"\1", cleaned)
            for raw in WORD_RX.findall(cleaned):
                tok = raw.lower()
                if tok.isdigit():
                    continue
                used_tokens.add(tok)
                if tok not in self.course_vocab and tok not in ALLOWED_EXTRA_WORDS:
                    unknown_tokens.setdefault(tok, []).append(text)

        self.assertEqual(
            unknown_tokens,
            {},
            f"Unapproved non-A1 tokens found: { {k: v[0] for k, v in unknown_tokens.items()} }",
        )
        unused_extras = sorted(ALLOWED_EXTRA_WORDS - used_tokens)
        self.assertEqual(
            unused_extras,
            [],
            f"Unused ALLOWED_EXTRA_WORDS must be removed: {unused_extras}",
        )

    def test_spanish_guardrails(self) -> None:
        all_strings = collect_human_strings(self.form) + collect_human_strings(
            self.scripts
        )
        combined = "\n".join(all_strings)
        self.assertIn("ustedes", combined.lower())

        for text in all_strings:
            m = VOSOTROS_PRONOUN_RX.search(text)
            self.assertIsNone(m, f"Forbidden vosotros pronoun '{m and m.group(0)}' in: {text}")
            for m in VOSOTROS_AIS_EIS_RX.finditer(text):
                w = m.group(0).lower()
                self.assertIn(w, ALLOWED_AIS_EIS_WORDS, f"Forbidden -áis/-éis verb '{w}' in: {text}")
            for m in WORD_ENDING_IS_RX.finditer(text):
                w = m.group(0).lower()
                self.assertIn(w, ALLOWED_IS_WORDS, f"Suspicious -ís word '{w}' in: {text}")
            m = BANNED_PET_NAMES_RX.search(text)
            self.assertIsNone(m, f"Banned pet name '{m and m.group(0)}' in: {text}")
            m = DEPRECATED_FRAMING_RX.search(text)
            self.assertIsNone(m, f"Deprecated framing '{m and m.group(0)}' in: {text}")

    def test_anti_guessing_blind_tapping(self) -> None:
        # 1. Blind tapping every option index (0..max_opts-1) across Reading & Listening
        #    using weighted item points must score strictly < 12/25.
        # 2. Worst-case single-key frequency per task (weighted) must sum to < 12/25,
        #    with match/optionBank <= 1 pt/task and 3-option tasks < half of task points.
        for paper in self.form["papers"][:2]:
            max_opts = max(
                len(item.get("options") or task.get("sharedOptions", []))
                for task in paper["tasks"]
                for item in task["items"]
                if not item.get("isExample", False)
            )
            for opt_index in range(max_opts):
                score = 0.0
                for task in paper["tasks"]:
                    shared = task.get("sharedOptions", [])
                    for item in task["items"]:
                        if item.get("isExample", False):
                            continue
                        opts = item.get("options") or shared
                        if opt_index < len(opts):
                            if opts[opt_index]["id"] == item["answerKey"]["correctOptionId"]:
                                score += item.get("points", 1)
                self.assertLess(
                    score,
                    12,
                    f"{paper['id']} blind tap index {opt_index} scored {score}/25 (>= 12)",
                )

            worst_paper_sum = 0.0
            for task in paper["tasks"]:
                key_points: Counter[str] = Counter()
                task_scored_points = 0.0
                for item in task["items"]:
                    if item.get("isExample", False):
                        continue
                    pts = item.get("points", 1)
                    task_scored_points += pts
                    key_points[item["answerKey"]["correctOptionId"]] += pts
                best_pts = max(key_points.values())
                if task["kind"] in ("match", "optionBank"):
                    self.assertLessEqual(
                        best_pts,
                        1,
                        f"{task['id']} repeats key for {best_pts} pts (> 1)",
                    )
                else:
                    self.assertLess(
                        best_pts * 2,
                        task_scored_points,
                        f"{task['id']} single key reaches {best_pts}/{task_scored_points} (>= half)",
                    )
                worst_paper_sum += best_pts
            self.assertLess(
                worst_paper_sum,
                12,
                f"{paper['id']} worst-case single-key sum = {worst_paper_sum}/25 (>= 12)",
            )

    def test_exhaustive_json_key_coverage(self) -> None:
        self.assertEqual(HUMAN_TEXT_KEYS & NON_HUMAN_META_KEYS, set())
        allowed_keys = HUMAN_TEXT_KEYS | NON_HUMAN_META_KEYS
        unknown_keys: list[str] = []

        def check_keys(obj: object, path: str) -> None:
            if isinstance(obj, dict):
                for k, v in obj.items():
                    child_path = f"{path}.{k}"
                    if isinstance(v, str) or (
                        isinstance(v, list) and any(isinstance(x, str) for x in v)
                    ):
                        if k not in allowed_keys:
                            unknown_keys.append(child_path)
                        if k == "label":
                            self.assertRegex(
                                str(v),
                                r"^[A-L]$",
                                f"Unexpected non-letter option label at {child_path}: {v!r}",
                            )
                    check_keys(v, child_path)
            elif isinstance(obj, list):
                for idx, item in enumerate(obj):
                    check_keys(item, f"{path}[{idx}]")

        check_keys(self.form, "form")
        check_keys(self.scripts, "scripts")
        self.assertEqual(
            unknown_keys,
            [],
            f"Unclassified string keys must be added to HUMAN_TEXT_KEYS or NON_HUMAN_META_KEYS: {unknown_keys}",
        )

    def test_words_json_has_no_english_glosses(self) -> None:
        words_data = json.loads(
            (REPO_ROOT / "content" / "lines" / "es" / "words.json").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(words_data.get("lang"), "es")
        sig = json.loads(
            (REPO_ROOT / "historia" / "datos" / "significados.json").read_text(
                encoding="utf-8"
            )
        )
        en_glosses = {entry["en"].lower() for entry in sig.get("palabras", {}).values()}
        es_words = {k.lower() for k in sig.get("palabras", {}).keys()}
        # 'red' is valid Spanish for fishing net in words.json ("red": "red").
        en_only_glosses = en_glosses - es_words - {"red"}

        words_map = words_data.get("words", {})
        self.assertTrue(words_map)
        english_hits = [
            (k, v)
            for k, v in words_map.items()
            if isinstance(v, str) and v.lower() in en_only_glosses
        ]
        self.assertEqual(
            english_hits,
            [],
            f"English glosses found in words.json: {english_hits}",
        )


def print_summary() -> None:
    form = json.loads(FORM_PATH.read_text(encoding="utf-8"))
    scripts = json.loads(SCRIPTS_PATH.read_text(encoding="utf-8"))
    vocab = extract_a1_course_vocabulary()

    print("=== DELE A1 Stage Exam Form 1 Summary ===")
    for paper in form["papers"]:
        scored_items = [
            i
            for t in paper["tasks"]
            for i in t["items"]
            if not i.get("isExample", False)
        ]
        scored_pts = sum(i.get("points", 1) for i in scored_items)
        prep = f", prep={paper['prepSeconds']}s" if "prepSeconds" in paper else ""
        print(
            f"Paper: {paper['id']} ({paper['skill']}) | tasks={len(paper['tasks'])} "
            f"| scoredItems={len(scored_items)} | scoredPoints={scored_pts}/{paper['maxPoints']} "
            f"| time={paper['timeLimitSeconds']}s{prep}"
        )
        for t in paper["tasks"]:
            ex_cnt = sum(1 for i in t["items"] if i.get("isExample", False))
            sc_items = [i for i in t["items"] if not i.get("isExample", False)]
            t_pts = sum(i.get("points", 1) for i in sc_items)
            print(
                f"  - T{t['number']} {t['id']} [{t['kind']}]: "
                f"examples={ex_cnt}, scored={len(sc_items)}, pts={t_pts}"
            )

    print("\n=== Audio Scripts (Character Counts to Record) ===")
    print(
        f"{'clipId':<24} {'paperSkill':<11} {'taskId':<14} {'words':>5} {'chars':>6} "
        f"{'noSpc':>6} {'estSec':>6}"
    )
    for c in scripts["clips"]:
        print(
            f"{c['clipId']:<24} {c['paperSkill']:<11} {str(c['taskId']):<14} "
            f"{c['wordCount']:>5} {c['charCount']:>6} {c['charCountNoSpaces']:>6} "
            f"{c['estimatedDurationSeconds']:>6}"
        )
    s = scripts["summary"]
    print(
        f"\nTotals: clips={s['clipCount']} "
        f"(listening={s['listeningClipCount']}, speaking={s['speakingClipCount']}, "
        f"soundTest={s['soundTestClipCount']}), "
        f"words={s['totalWordCount']}, "
        f"listeningChars={s['listeningClipsCharCount']}, "
        f"speakingChars={s['speakingClipsCharCount']}, "
        f"soundTestChars={s['soundTestCharCount']}, "
        f"totalCharCount={s['totalCharCount']}, "
        f"totalCharCountNoSpaces={s['totalCharCountNoSpaces']}, "
        f"estDuration={s['estimatedTotalDurationSeconds']}s, "
        f"recorded={scripts['recorded']}, ttsCallsExecuted={scripts['ttsCallsExecuted']}"
    )
    print(f"\nA1 Course Vocabulary Size: {len(vocab)}")
    print(
        f"ALLOWED_EXTRA_WORDS ({len(ALLOWED_EXTRA_WORDS)}): "
        f"{', '.join(sorted(ALLOWED_EXTRA_WORDS))}"
    )


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(StageExamA1ValidationTest)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    print()
    print_summary()
    if not result.wasSuccessful():
        raise SystemExit(1)
