#!/usr/bin/env python3
"""Verification suite for the Tiny Arabic proof-pack (`content/town/ar/`)."""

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
    (re.compile(r"(?<![\w\u0600-\u06FF])(حبيب[تي]|يا قلبي|يا روحي)(?![\w\u0600-\u06FF])"), "Arabic pet name"),
    (re.compile(r"(?<![\w\u0600-\u06FF])(الله|دين|صلاة|مسجد|كنيسة|صيام|قرآن|إنجيل)(?![\w\u0600-\u06FF])"), "religious vocabulary"),
]

EASTERN_DIGITS = str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩")


class ArabicTownPackTest(unittest.TestCase):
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
        self.assertEqual(self.manifest["packCode"], "ar")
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
            ("code", "ar-XA"),
            ("englishName", "Arabic"),
            ("nativeName", "العربية"),
            ("recognitionLocale", "ar-SA"),
            ("direction", "rtl"),
            ("script", "Arab"),
            ("partnerName", "أبو كريم"),
            ("callAgentId", "town_ar_proof_pack_unassigned"),
        ]:
            self.assertEqual(lang[k], v)
        self.assertEqual(
            lang["micWords"],
            {
                "ready": "اضغط وتكلم",
                "listening": "أستمع إليك",
                "thinking": "لحظة واحدة",
                "theySpeak": "استمع",
                "right": "ممتاز!",
                "notYet": "مرة أخرى",
            },
        )
        self.assertEqual(
            lang["tabNames"],
            {
                "library": "المكتبة",
                "words": "الكلمات",
                "map": "الخريطة",
                "speak": "تكلم",
                "me": "أنا",
            },
        )
        self.assertEqual(
            lang["a11yWords"],
            {
                "close": "إغلاق",
                "repeat": "إعادة",
                "quietMode": "الوضع الهادئ",
                "map": "خريطة المدينة",
            },
        )
        self.assertEqual(
            self.manifest["rooms"],
            ["rooms/home_living.json", "rooms/corner_shop_interior.json"],
        )

    def test_items_arabic_grammar_tags_and_levels(self) -> None:
        self.assertEqual(len(self.items), 18)
        a1 = [i for i in self.items if i["level"] == "a1"]
        a2 = [i for i in self.items if i["level"] == "a2"]
        self.assertEqual(len(a1), 14)
        self.assertEqual(len(a2), 4)

        valid_areas = {"hungry", "tired", "messyHome", "bills", "lonely"}
        for item in self.items:
            self.assertEqual(item["kind"], "word", item["id"])
            self.assertTrue(item.get("isCore"), item["id"])
            self.assertIn(item.get("area"), valid_areas, item["id"])
            tags = set(item.get("tags", []))
            self.assertFalse(
                {"countable", "measurable"}.issubset(tags),
                f"{item['id']} cannot have both countable and measurable",
            )
            self.assertFalse(
                {"shop", "home"}.issubset(tags),
                f"{item['id']} cannot have both shop and home",
            )
            forms = item["forms"]
            for k in ("singular", "dual", "dualAcc", "plural", "gender", "definite", "vocalized", "clipId"):
                self.assertTrue(forms.get(k), f"{item['id']} missing forms.{k}")
            self.assertIn(forms["gender"], {"m", "f"}, item["id"])
            if item["level"] == "a1":
                self.assertNotIn("situationId", item, item["id"])
            else:
                self.assertEqual(item.get("speakingTier"), "active", item["id"])
                self.assertIn(item.get("situationId"), {"s1", "s3"}, item["id"])
            if "measurable" in tags and "shop" in tags:
                self.assertTrue(forms.get("measureWord"), f"{item['id']} missing forms.measureWord")
                self.assertIn(forms.get("measureGender"), {"m", "f"}, f"{item['id']} invalid forms.measureGender")
                self.assertNotIn("measureDual", forms, f"{item['id']} should not have conflicting measureDual")
                self.assertNotIn("measurePlural", forms, f"{item['id']} should not have conflicting measurePlural")

        shop_countable = [i for i in self.items if {"shop", "countable"}.issubset(i["tags"])]
        shop_measurable = [i for i in self.items if {"shop", "measurable"}.issubset(i["tags"])]
        home_countable = [i for i in self.items if {"home", "countable"}.issubset(i["tags"])]
        self.assertEqual(len(shop_countable), 6)
        self.assertEqual(len(shop_measurable), 8)
        self.assertEqual(len(home_countable), 4)

    def test_items_have_meanings(self) -> None:
        for item in self.items:
            m = item.get("meaning")
            self.assertTrue(
                isinstance(m, str) and m == m.strip() and len(m) > 0,
                f"{item['id']} missing valid non-empty trimmed meaning: {m!r}",
            )

    def test_numbers_and_counts(self) -> None:
        cw = self.numbers["countWords"]
        self.assertEqual(cw["1"], {"m": "واحد", "f": "واحدة", "default": "واحد"})
        self.assertEqual(cw["2"], {"m": "اثنان", "f": "اثنتان", "default": "اثنان"})
        self.assertEqual(cw["3"], {"m": "ثلاثة", "f": "ثلاث", "default": "ثلاثة"})
        self.assertEqual(cw["4"], {"m": "أربعة", "f": "أربع", "default": "أربعة"})
        self.assertEqual(cw["5"], {"m": "خمسة", "f": "خمس", "default": "خمسة"})

        dw = self.numbers["digitWords"]
        western = {
            "0": "صفر", "1": "واحد", "2": "اثنان", "3": "ثلاثة", "4": "أربعة",
            "5": "خمسة", "6": "ستة", "7": "سبعة", "8": "ثمانية", "9": "تسعة",
            "10": "عشرة", "11": "أحد عشر", "12": "اثنا عشر", "13": "ثلاثة عشر",
            "14": "أربعة عشر", "15": "خمسة عشر", "16": "ستة عشر", "17": "سبعة عشر",
            "18": "ثمانية عشر", "19": "تسعة عشر", "20": "عشرون", "30": "ثلاثون",
            "40": "أربعون", "50": "خمسون", "60": "ستون", "70": "سبعون",
            "80": "ثمانون", "90": "تسعون", "100": "مائة",
        }
        expected = dict(western)
        for k, v in western.items():
            expected[k.translate(EASTERN_DIGITS)] = v
        self.assertEqual(len(expected), 58)
        self.assertEqual(len(dw), 58)
        for k, v in expected.items():
            self.assertEqual(dw.get(k), v, f"digitWords[{k!r}]")

    def test_layout_rooms_and_npc(self) -> None:
        self.assertEqual([b["id"] for b in self.layout["buildings"]], ["home", "corner_shop"])
        self.assertEqual(len(self.layout["nodes"]), 2)
        self.assertEqual(len(self.layout["streets"]), 1)
        self.assertEqual(self.layout["streets"][0]["id"], "street_suq_al_hayy")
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
            poly = rm["walkablePolygon"]
            self.assertGreaterEqual(len(poly), 3)
            twice_area = sum(
                poly[i]["x"] * poly[(i + 1) % len(poly)]["y"]
                - poly[(i + 1) % len(poly)]["x"] * poly[i]["y"]
                for i in range(len(poly))
            )
            self.assertGreater(abs(twice_area), 0)

        self.assertEqual(len(self.rooms["home_living"]["touchAreas"]), 5)
        shop_room = self.rooms["corner_shop_interior"]
        self.assertEqual(len(shop_room["touchAreas"]), 14)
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
        self.assertEqual(npc["id"], "baqqal")
        self.assertEqual(npc["name"], "أبو كريم")
        self.assertEqual(npc["role"], "grocer")
        self.assertEqual(npc["homeBuildingId"], "corner_shop")
        self.assertEqual(npc["voiceId"], "baqqal__ar-XA")
        self.assertIn(
            npc["appearance"]["primaryColorId"],
            {"shirt_teal", "shirt_coral", "shirt_gold", "shirt_indigo", "shirt_sage"},
        )
        self.assertEqual(npc["appearance"]["primaryColorId"], "shirt_gold")

    def test_dialogue_rules_and_audio_manifest(self) -> None:
        self.assertEqual(len(self.rules), 19)

        # Ensure no two rules have identical criteria except quietChoice variants.
        seen_criteria = {}
        for r in self.rules:
            crit = r["criteria"]
            if crit.get("event") == "quietChoice":
                continue
            key = json.dumps(crit, sort_keys=True, ensure_ascii=False)
            self.assertNotIn(key, seen_criteria, f"Duplicate criteria in {r['id']} and {seen_criteria.get(key)}")
            seen_criteria[key] = r["id"]

        rules_by_id = {r["id"]: r for r in self.rules}
        self.assertEqual(rules_by_id["rule_order_dual_2"]["template"], "أريد {item:dualAcc} من فضلك.")
        self.assertEqual(rules_by_id["rule_order_plural_3_5"]["criteria"].get("count"), [3, 4, 5])

        clips = self.audio["clips"]
        self.assertEqual(len(clips), 56)
        self.assertEqual(self.audio["ttsCallsExecuted"], 0)
        self.assertTrue(self.audio["approvalRequired"])
        ce = self.audio["costEstimate"]
        self.assertEqual(ce["amountSpentUsd"], 0.0)
        self.assertEqual(ce["clipCount"], 56)

        total_dur = round(sum(c["metadata"]["dur"] for c in clips.values()), 2)
        total_tok = sum(c["metadata"]["tok"] for c in clips.values())
        self.assertEqual(ce["totalDurationSec"], total_dur)
        self.assertEqual(ce["totalInputTokens"], total_tok)
        self.assertEqual(ce["totalAudioOutputTokens"], round(total_dur * 25, 2))
        self.assertEqual(ce["retakeBufferMultiplier"], 1.25)

        for r in self.rules:
            self.assertNotRegex(r["template"], r"<[^>]+>")
            if r.get("dueWordSlot"):
                self.assertNotIn(" ", r["dueWordSlot"].strip())
                self.assertNotIn(",", r["dueWordSlot"].strip())
            if r.get("clipId"):
                self.assertIn(r["clipId"], clips, r["id"])
                self.assertNotRegex(r["template"], r"\{[^}]+\}", r["id"])

        for cid, c in clips.items():
            self.assertEqual(c["path"], f"audio/ar-XA/{cid}.mp3", cid)
            self.assertEqual(c["speakerId"], "baqqal", cid)
            self.assertEqual(c["voiceId"], "baqqal__ar-XA", cid)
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
        self.assertEqual(self.signs.get("sign_town_map"), "المدينة")

    def test_dart_loader_verifier(self) -> None:
        res = subprocess.run(
            ["dart", "run", "--packages=coqui/.dart_tool/package_config.json", "content/town/ar/verify_with_loader.dart"],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_flutter_ui_smoke(self) -> None:
        res = subprocess.run(
            ["flutter", "test", "../../content/town/ar/ui_smoke_test.dart"],
            cwd=REPO_ROOT / "coqui" / "app",
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
