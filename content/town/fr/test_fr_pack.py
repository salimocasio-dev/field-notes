#!/usr/bin/env python3
"""Verification suite for the Tiny French proof-pack (`content/town/fr/`)."""

from __future__ import annotations

import json
import re
import subprocess
import unittest
from pathlib import Path

PACK_DIR = Path(__file__).resolve().parent
REPO_ROOT = PACK_DIR.parents[2]

ALLOWED_INLINE_TAGS = {"<short pause>", "<laugh>", "<sigh>", "<gasp>", "<cough>"}

FORBIDDEN_CONTENT_PATTERNS = [
    (re.compile(r"\bmi amor\b", re.I), "pet name 'mi amor'"),
    (re.compile(r"\bnen[ea]\b", re.I), "pet name 'nene/a'"),
    (re.compile(r"\bmon ch[eé]ri\b|\bma ch[eé]rie\b", re.I), "pet name 'mon chéri/ma chérie'"),
    (re.compile(r"\bmon cœur\b|\bmon coeur\b", re.I), "pet name 'mon cœur'"),
    (re.compile(r"\bsortir avec quelqu'un\b", re.I), "dating phrase"),
    (re.compile(r"\b(dieu|église|messe|prier|prière|bible|religion)\b", re.I), "religious vocabulary"),
]


class FrenchTownPackTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        def load(rel: str):
            return json.loads((PACK_DIR / rel).read_text(encoding="utf-8"))

        cls.manifest = load("manifest.json")
        cls.items = load("items.json")["items"]
        cls.items_by_id = {i["id"]: i for i in cls.items}
        cls.numbers = load("numbers.json")
        cls.layout = load("town_layout.json")
        cls.signs = load("signs.json")
        cls.npcs = load("npcs.json")["npcs"]
        cls.rules = load("dialogue_rules.json")["rules"]
        cls.audio = load("audio_manifest.json")
        cls.rooms = {r["id"]: r for r in (load(p) for p in cls.manifest["rooms"])}

    def test_manifest_and_language_chrome(self) -> None:
        self.assertEqual(self.manifest["schemaVersion"], 1)
        self.assertEqual(self.manifest["packCode"], "fr")
        self.assertEqual(
            self.manifest["files"],
            {
                "places": "town_layout.json",
                "signs": "signs.json",
                "audioManifest": "audio_manifest.json",
            },
        )
        self.assertNotIn("houseTurns", self.manifest["files"])
        self.assertFalse((PACK_DIR / "house_v4_turns.json").exists())
        for rel in self.manifest["files"].values():
            self.assertTrue((PACK_DIR / rel).is_file(), f"missing declared file {rel}")
        lang = self.manifest["language"]
        for k, v in [
            ("code", "fr-FR"),
            ("englishName", "French"),
            ("nativeName", "Français"),
            ("recognitionLocale", "fr-FR"),
            ("direction", "ltr"),
            ("script", "Latn"),
            ("partnerName", "Henri"),
        ]:
            self.assertEqual(lang[k], v)
        self.assertEqual(lang["callAgentId"], "town_fr_proof_pack_unassigned")
        self.assertEqual(
            set(lang["micWords"].keys()),
            {"ready", "listening", "thinking", "theySpeak", "right", "notYet"},
        )
        self.assertEqual(
            set(lang["tabNames"].keys()),
            {"library", "words", "map", "speak", "me"},
        )
        self.assertEqual(len(self.manifest["rooms"]), 2)

    def test_items_french_grammar_and_levels(self) -> None:
        self.assertTrue(15 <= len(self.items) <= 20, f"items={len(self.items)}")
        self.assertEqual(len(self.items), 18)

        valid_areas = {"hungry", "tired", "messyHome", "bills", "lonely"}
        for item in self.items:
            forms = item["forms"]
            for k in ("singular", "plural", "gender", "article", "indefinite", "elided", "clipId"):
                self.assertTrue(forms.get(k), f"{item['id']} missing forms.{k}")
            self.assertIn(forms["gender"], {"m", "f"}, item["id"])
            if item.get("isCore"):
                self.assertIn(item.get("area"), valid_areas, item["id"])
            if item["level"] == "a1":
                self.assertNotIn("situationId", item, item["id"])
            else:
                self.assertEqual(item["level"], "a2", item["id"])
                self.assertIn(item.get("speakingTier"), {"active", "receptiveFirst"}, item["id"])
                self.assertIn(item.get("situationId"), {f"s{n}" for n in range(1, 11)}, item["id"])
            if "partitive_item" in item.get("tags", []):
                self.assertTrue(forms.get("partitive"), f"{item['id']} missing partitive")
            if "elided_vowel" in item.get("tags", []):
                self.assertEqual(forms["article"], "l'", item["id"])
                self.assertTrue(forms["elided"].startswith("l'"), item["id"])
                if "partitive" in forms:
                    self.assertTrue(forms["partitive"].startswith("de l'"), item["id"])
            if "measurable" in item.get("tags", []):
                self.assertTrue(forms.get("measureWord") and forms.get("measurePlural"), item["id"])

        self.assertEqual(self.items_by_id["item_cake"]["forms"]["plural"], "gâteaux")
        self.assertEqual(self.items_by_id["item_egg"]["forms"]["singular"], "œuf")
        self.assertNotIn("synonyms", self.items_by_id["item_egg"])

    def test_items_have_meanings(self) -> None:
        for item in self.items:
            m = item.get("meaning")
            self.assertTrue(
                isinstance(m, str) and m == m.strip() and len(m) > 0,
                f"{item['id']} missing valid non-empty trimmed meaning: {m!r}",
            )

    def test_numbers_and_counts(self) -> None:
        cw = self.numbers["countWords"]
        self.assertEqual(cw["1"], {"m": "un", "f": "une"})
        self.assertEqual(cw["2"], {"default": "deux"})
        self.assertEqual(cw["3"], {"default": "trois"})
        self.assertEqual(cw["4"], {"default": "quatre"})
        self.assertEqual(cw["5"], {"default": "cinq"})
        dw = self.numbers["digitWords"]
        expected_digits = {
            "0": "zéro",
            "1": "un",
            "2": "deux",
            "3": "trois",
            "4": "quatre",
            "5": "cinq",
            "6": "six",
            "7": "sept",
            "8": "huit",
            "9": "neuf",
            "10": "dix",
            "11": "onze",
            "12": "douze",
            "13": "treize",
            "14": "quatorze",
            "15": "quinze",
            "16": "seize",
            "17": "dix-sept",
            "18": "dix-huit",
            "19": "dix-neuf",
            "20": "vingt",
            "30": "trente",
            "40": "quarante",
            "50": "cinquante",
            "60": "soixante",
            "70": "soixante-dix",
            "80": "quatre-vingts",
            "90": "quatre-vingt-dix",
            "100": "cent",
        }
        self.assertEqual(len(dw), len(expected_digits))
        for k, v in expected_digits.items():
            self.assertEqual(dw.get(k), v, f"digitWords[{k!r}]")

    def test_layout_rooms_and_npc(self) -> None:
        self.assertEqual([b["id"] for b in self.layout["buildings"]], ["home", "corner_shop"])
        self.assertEqual(len(self.layout["nodes"]), 2)
        self.assertEqual(len(self.layout["streets"]), 1)
        self.assertEqual(set(self.rooms.keys()), {"home_living", "corner_shop_interior"})

        for rm in self.rooms.values():
            w, h = rm["sizeW"], rm["sizeH"]
            self.assertEqual((w, h), (216, 384))
            areas = rm["touchAreas"]
            for idx, ta in enumerate(areas):
                self.assertIn(ta["itemId"], self.items_by_id)
                self.assertTrue(0 <= ta["x"] and 0 <= ta["y"] and ta["x"] + ta["w"] <= w and ta["y"] + ta["h"] <= h)
                for other in areas[idx + 1:]:
                    overlap_x = ta["x"] < other["x"] + other["w"] and other["x"] < ta["x"] + ta["w"]
                    overlap_y = ta["y"] < other["y"] + other["h"] and other["y"] < ta["y"] + ta["h"]
                    self.assertFalse(overlap_x and overlap_y, f"Overlapping touchAreas: {ta['id']} & {other['id']}")
            for sa in rm["signAnchors"]:
                self.assertIn(sa["textKey"], self.signs)
                self.assertTrue(0 <= sa["x"] and 0 <= sa["y"] and sa["x"] + sa["w"] <= w and sa["y"] + sa["h"] <= h)
            self.assertGreaterEqual(len(rm["walkablePolygon"]), 3)

        shop_room = self.rooms["corner_shop_interior"]
        clerk_spot = shop_room["spots"]["clerk"]
        for ta in shop_room["touchAreas"]:
            in_x = ta["x"] <= clerk_spot["x"] <= ta["x"] + ta["w"]
            in_y = ta["y"] <= clerk_spot["y"] <= ta["y"] + ta["h"]
            self.assertFalse(
                in_x and in_y,
                f"spots.clerk {clerk_spot} overlaps touchArea {ta['id']}",
            )

        self.assertEqual(len(self.npcs), 1)
        npc = self.npcs[0]
        self.assertEqual(npc["id"], "epicier")
        self.assertEqual(npc["name"], "Henri")
        self.assertEqual(npc["homeBuildingId"], "corner_shop")
        self.assertEqual(npc["voiceId"], "epicier__fr-FR")
        self.assertIn(
            npc["appearance"]["primaryColorId"],
            {"shirt_teal", "shirt_coral", "shirt_gold", "shirt_indigo", "shirt_sage"},
        )
        self.assertEqual(npc["appearance"]["primaryColorId"], "shirt_indigo")

    def test_dialogue_rules_and_audio_manifest(self) -> None:
        self.assertTrue(15 <= len(self.rules) <= 20, f"rules={len(self.rules)}")
        self.assertEqual(len(self.rules), 19)

        clips = self.audio["clips"]
        self.assertEqual(len(clips), 56)
        self.assertEqual(self.audio["ttsCallsExecuted"], 0)
        self.assertTrue(self.audio["approvalRequired"])
        ce = self.audio["costEstimate"]
        self.assertEqual(ce["amountSpentUsd"], 0.0)
        self.assertEqual(ce["clipCount"], 56)

        for r in self.rules:
            self.assertNotRegex(r["template"], r"<[^>]+>")
            if r.get("dueWordSlot"):
                self.assertNotIn(" ", r["dueWordSlot"].strip())
                self.assertNotIn(",", r["dueWordSlot"].strip())
            if r.get("clipId"):
                self.assertIn(r["clipId"], clips, r["id"])
                self.assertNotRegex(r["template"], r"\{[^}]+\}", r["id"])

        for cid, c in clips.items():
            self.assertEqual(c["path"], f"audio/fr-FR/{cid}.mp3", cid)
            self.assertEqual(c["speakerId"], "epicier", cid)
            self.assertEqual(c["voiceId"], "epicier__fr-FR", cid)
            self.assertNotIn("{", c["text"], cid)
            self.assertNotIn("}", c["text"], cid)
            for tag in re.findall(r"<[^>]+>", c["text"]):
                self.assertIn(tag, ALLOWED_INLINE_TAGS, f"{tag} in {cid}")
            self.assertNotRegex(c["text"], r"\([^)]+\)|\[[^\]]+\]|\*[^*]+\*")

        for jp in list(PACK_DIR.glob("*.json")) + list((PACK_DIR / "rooms").glob("*.json")):
            raw = jp.read_text(encoding="utf-8")
            for pat, desc in FORBIDDEN_CONTENT_PATTERNS:
                self.assertIsNone(pat.search(raw), f"{desc} in {jp.name}")

    def test_sign_town_map(self) -> None:
        self.assertEqual(self.signs.get("sign_town_map"), "La ville")

    def test_dart_loader_verifier(self) -> None:
        res = subprocess.run(
            ["dart", "run", "--packages=coqui/.dart_tool/package_config.json", "content/town/fr/verify_with_loader.dart"],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_flutter_ui_smoke(self) -> None:
        res = subprocess.run(
            ["flutter", "test", "../../content/town/fr/ui_smoke_test.dart"],
            cwd=REPO_ROOT / "coqui" / "app",
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
