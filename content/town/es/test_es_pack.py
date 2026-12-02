#!/usr/bin/env python3
"""Comprehensive verification suite for the Puerto Rican Spanish v1 Town pack (`content/town/es/`)."""

from __future__ import annotations

import json
import re
import subprocess
import sys
import unittest
from pathlib import Path

PACK_DIR = Path(__file__).resolve().parent
REPO_ROOT = PACK_DIR.parents[2]
LEXICON_MD = REPO_ROOT / "docs" / "proyecto" / "30-a2-pr-lexicon.md"
SCENES_MD = REPO_ROOT / "docs" / "proyecto" / "02-all-40-scenes.md"
CAST_MD = REPO_ROOT / "docs" / "proyecto" / "31-town-cast-voices.md"

BANNED_REGIONAL_ID_TOKENS = ("china","guagua","zafacon","guineo","bizcocho","espejuelos","mahones","colmado","fonda","chancletas","sorbeto","marquesina","gaveta","frisa","abanico","janguear","bregar","chevere","corillo","pana","chavos","mantecado","piragua","pique","nevera","habichuelas","carro","tenis","pantallas","sortija","tapon","goma","parqueo","menudo","catarro","resume")

FORBIDDEN_CONTENT_PATTERNS = [
    (re.compile(r"\bmi amor\b", re.I), "pet name 'mi amor'"),
    (re.compile(r"\bnen[ea]\b", re.I), "pet name 'nene/a'"),
    (re.compile(r"\bcariño\b", re.I), "pet name 'cariño'"),
    (re.compile(r"\bvosotr[oa]s\b|\bvuestr[oa]s?\b", re.I), "vosotros"),
    (re.compile(r"\bsalir con alguien\b", re.I), "banned dating phrase"),
    (re.compile(r"\bprometid[oa]\b", re.I), "out-of-list 'prometido/a'"),
    (re.compile(r"\b(dios|iglesia|misa|rezar|oración|biblia|religi[oó]n)\b", re.I), "religious vocabulary"),
]

REQUIRED_PR_WORDS = ["marquesina","gaveta","abanico","zafacón","frisa","renta","dueño","rentar","fregar","mapear","botar","prender","se fue la luz","huracán","guineo","bizcocho","colmado","sorbeto","ordenar","hacer compra","mahones","traje","tenis","chancletas","medias","cartera","espejuelos","pantallas","sortija","especial","estar en especial","tapón","luz del semáforo","cuadra","parqueo","goma","licencia","guiar","parquear","coger pon","dar pon","echar gasolina","coger la guagua","menudo","celular","textear","chequear","hacer fila","hacer diligencias","pana","corillo","pelota","janguear","chévere","cogerlo suave","catarro","plan médico","sala de emergencia","sacar cita","resumé","bregar"]
PCIC_A1_GAP_WORDS = {"ayer","segundo","tercero","cero","mil","alguno","ninguno","restaurante","hijo","hija","ayudar","edad","nacionalidad","idioma"}
RECEPTIVE_FIRST_VFORMS = {"fueron","tuvieron","estuvieron","vinieron","supe","supo","quise","quiso","trajo","eran","estaban","iban","veía","sentía"}
ALLOWED_INLINE_TAGS = {"<short pause>","<laugh>","<sigh>","<gasp>","<cough>"}


class SpanishTownPackTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.manifest = json.loads((PACK_DIR / "manifest.json").read_text(encoding="utf-8"))
        cls.items = json.loads((PACK_DIR / "items.json").read_text(encoding="utf-8"))["items"]
        cls.items_by_id = {i["id"]: i for i in cls.items}
        cls.numbers = json.loads((PACK_DIR / "numbers.json").read_text(encoding="utf-8"))
        cls.layout = json.loads((PACK_DIR / "town_layout.json").read_text(encoding="utf-8"))
        cls.signs = json.loads((PACK_DIR / "signs.json").read_text(encoding="utf-8"))
        cls.npcs = json.loads((PACK_DIR / "npcs.json").read_text(encoding="utf-8"))["npcs"]
        cls.rules = json.loads((PACK_DIR / "dialogue_rules.json").read_text(encoding="utf-8"))["rules"]
        cls.audio = json.loads((PACK_DIR / "audio_manifest.json").read_text(encoding="utf-8"))
        cls.rooms = {}
        for rpath in cls.manifest["rooms"]:
            rdata = json.loads((PACK_DIR / rpath).read_text(encoding="utf-8"))
            cls.rooms[rdata["id"]] = rdata

    def test_manifest_and_language_chrome(self) -> None:
        self.assertEqual(self.manifest["schemaVersion"], 1)
        self.assertEqual(self.manifest["packCode"], "es")
        lang = self.manifest["language"]
        self.assertEqual(lang["code"], "es-PR")
        self.assertEqual(lang["recognitionLocale"], "es-PR")
        self.assertEqual(lang["direction"], "ltr")
        self.assertEqual(lang["script"], "Latn")
        self.assertEqual(lang["partnerName"], "Danny")
        self.assertEqual(lang["callAgentId"], "agent_3301m795q3xtfpx8c99zc0s870vm")
        self.assertEqual(len(self.manifest["rooms"]), 5)

    def test_exact_426_a2_items_and_tier_split(self) -> None:
        a1_items = [i for i in self.items if i["level"] == "a1"]
        a2_items = [i for i in self.items if i["level"] == "a2"]
        self.assertEqual(len(a2_items), 426)
        self.assertEqual(len(a1_items), 168)

        for item in a1_items:
            self.assertNotIn("situationId", item)

        for item in a2_items:
            self.assertIn(item.get("situationId"), {f"s{n}" for n in range(1, 11)})
            self.assertIn(item.get("speakingTier"), {"active", "receptiveFirst"})

        gaps = [i for i in a2_items if "pcic_a1_gap" in i.get("tags", [])]
        self.assertEqual(len(gaps), 14)
        self.assertEqual({i["lemma"] for i in gaps}, PCIC_A1_GAP_WORDS)
        for g in gaps:
            self.assertEqual(g["speakingTier"], "active")
            self.assertIn(g["situationId"], {"s1", "s2"})

        vforms = [i for i in a2_items if i["kind"] == "verbForm"]
        self.assertEqual(len(vforms), 48)
        vf_active = [i for i in vforms if i["speakingTier"] == "active"]
        vf_rec = [i for i in vforms if i["speakingTier"] == "receptiveFirst"]
        self.assertEqual(len(vf_active), 34)
        self.assertEqual(len(vf_rec), 14)
        self.assertEqual({i["lemma"] for i in vf_rec}, RECEPTIVE_FIRST_VFORMS)

        core_a2 = [
            i for i in a2_items
            if i["kind"] != "verbForm" and "pcic_a1_gap" not in i.get("tags", [])
        ]
        self.assertEqual(len(core_a2), 364)

        active_all = [i for i in a2_items if i["speakingTier"] == "active"]
        rec_all = [i for i in a2_items if i["speakingTier"] == "receptiveFirst"]
        self.assertTrue(256 <= len(active_all) <= 298, f"active={len(active_all)}")
        self.assertTrue(128 <= len(rec_all) <= 170, f"receptiveFirst={len(rec_all)}")

    def test_zero_a1_lemmas_tagged_a2(self) -> None:
        scenes_text = SCENES_MD.read_text(encoding="utf-8")
        scene_phrases: set[str] = set()
        for line in scenes_text.splitlines():
            if line.startswith("- **"):
                rest = re.sub(r"^- \*\*[^*]+\*\*\s*", "", line)
                word_part = re.sub(r"\([^)]*\)", "", rest.split(". ")[-1])
                for p in word_part.split(","):
                    p_clean = re.sub(r"[¿¡?!.]", "", p).strip().lower()
                    if p_clean:
                        scene_phrases.add(p_clean)
        # Note: A1 scene phrases include 'pantalón' (singular of 'pantalones') and 'dientes' (plural of 'diente'),
        # while 'traje de baño' != 'traje' and 'se baja' != 'bajo'.
        a2_lemmas = {i["lemma"].lower() for i in self.items if i["level"] == "a2"}
        # Check none of the 135 A1 overlaps ended up in A2
        direct_overlaps = a2_lemmas & scene_phrases
        self.assertEqual(direct_overlaps, set(), f"A1 scene lemmas tagged a2: {direct_overlaps}")

    def test_pr_words_synonyms_false_friends_and_pr_confirm(self) -> None:
        lemmas = {i["lemma"].lower() for i in self.items}
        for w in REQUIRED_PR_WORDS:
            self.assertIn(w.lower(), lemmas, f"Missing PR word: {w}")

        # Special synonym rules
        glasses = self.items_by_id["item_glasses"]
        self.assertEqual(glasses["lemma"], "espejuelos")
        self.assertEqual(glasses["level"], "a2")
        self.assertEqual(glasses["situationId"], "s4")
        self.assertIn("gafas", glasses["synonyms"])
        self.assertNotIn("gafas", lemmas)

        dress = self.items_by_id["item_dress"]
        self.assertEqual(dress["lemma"], "traje")
        self.assertEqual(dress["level"], "a2")
        self.assertEqual(dress["situationId"], "s4")
        self.assertIn("vestido", dress["synonyms"])
        self.assertNotIn("vestido", lemmas)

        hair = self.items_by_id["item_hair_formal"]
        self.assertEqual(hair["lemma"], "cabello")
        self.assertEqual(hair["level"], "a2")
        self.assertEqual(hair["situationId"], "s10")

        fiance = self.items_by_id["item_fiance"]
        self.assertEqual(fiance["lemma"], "novio")
        self.assertIn("novia", fiance["synonyms"])

        # Exact 33 false friends
        ff = [i for i in self.items if i.get("isFalseFriend", False)]
        self.assertEqual(len(ff), 33)

        # Exact 45 PR Confirm = Yes
        prc = [i for i in self.items if "pr_confirm" in i.get("tags", [])]
        self.assertEqual(len(prc), 45)
        for p in prc:
            self.assertIn("regional:pr", p.get("tags", []))
            self.assertTrue(len(p.get("synonyms", [])) >= 1, f"Missing LatAm synonym on PR Confirm item {p['id']}")

        # Zero Mexican/Peninsular overrides of PR defaults
        for forbidden_lemma in ("naranja", "autobús", "camión", "frijoles", "helado", "coche", "gafas", "vestido", "popote", "pajita", "calcetines", "chanclas", "estacionar", "conducir", "manejar", "alquilar", "cubo de basura"):
            self.assertNotIn(forbidden_lemma, lemmas)

    def test_morphological_forms_and_core_areas(self) -> None:
        valid_areas = {"hungry", "tired", "messyHome", "bills", "lonely"}
        for item in self.items:
            tags = item.get("tags", [])
            forms = item.get("forms", {})
            if item["id"].startswith("item_"):
                self.assertTrue(forms.get("singular", "").strip(), f"Missing singular on {item['id']}")
            if item.get("isCore", False):
                self.assertIn(item.get("area"), valid_areas, f"Core item {item['id']} missing valid area")
            if "measurable" in tags or "drink" in tags:
                self.assertTrue(forms.get("measureWord"), f"Missing measureWord on {item['id']}")
                self.assertTrue(forms.get("measurePlural"), f"Missing measurePlural on {item['id']}")
            if "countable" in tags:
                for k in ("singular", "plural", "gender", "article"):
                    self.assertTrue(forms.get(k), f"Missing {k} on countable {item['id']}")

        self.assertFalse(self.items_by_id["item_bun"].get("isCore", False))
        self.assertEqual(self.items_by_id["item_water"]["forms"]["measureWord"], "vaso de agua")
        self.assertEqual(self.items_by_id["item_water"]["forms"]["measurePlural"], "vasos de agua")
        self.assertEqual(self.items_by_id["item_water"]["forms"]["gender"], "f")
        self.assertEqual(self.items_by_id["item_water"]["forms"]["article"], "el")

        # Count 1 must have no default so gender agreement is strictly enforced
        self.assertEqual(self.numbers["countWords"]["1"], {"m": "un", "f": "una"})

    def test_dialect_neutral_ids_and_forbidden_content(self) -> None:
        all_ids = (
            [i["id"] for i in self.items]
            + [b["id"] for b in self.layout["buildings"]]
            + [r["id"] for r in self.rules]
            + list(self.signs)
            + [c["clipId"] for c in self.audio["clips"]]
        )
        for ident in all_ids:
            low = ident.lower()
            for tok in BANNED_REGIONAL_ID_TOKENS:
                self.assertNotIn(tok, low, f"Id {ident} contains regional token {tok}")
        for r in self.rules:
            self.assertNotRegex(r["template"], r"<[^>]+>")

        for json_path in list(PACK_DIR.glob("*.json")) + list((PACK_DIR / "rooms").glob("*.json")):
            raw = json_path.read_text(encoding="utf-8")
            for pat, desc in FORBIDDEN_CONTENT_PATTERNS:
                self.assertIsNone(pat.search(raw), f"Found forbidden {desc} in {json_path.name}")

        for clip in self.audio["clips"]:
            for t in re.findall(r"<[^>]+>", clip["text"]):
                self.assertIn(t, ALLOWED_INLINE_TAGS, f"Invalid inline tag {t} in {clip['clipId']}")
            self.assertNotRegex(clip["text"], r"\([^)]+\)|\[[^\]]+\]|\*[^*]+\*")

    def test_layout_rooms_npcs_and_dialogue_rules(self) -> None:
        self.assertEqual(len(self.layout["buildings"]), 12)
        self.assertEqual({b["id"] for b in self.layout["buildings"] if b["lockedUntilLevel"] == "a1"}, {"home", "grocery_store", "town_square"})
        for b in self.layout["buildings"]:
            for w in b["unlockWords"]:
                self.assertIn(w, self.items_by_id)

        adj: dict[str, set[str]] = {n["id"]: set() for n in self.layout["nodes"]}
        for st in self.layout["streets"]:
            adj[st["fromNodeId"]].add(st["toNodeId"])
            adj[st["toNodeId"]].add(st["fromNodeId"])
        visited: set[str] = set()
        stack = [self.layout["nodes"][0]["id"]]
        while stack:
            cur = stack.pop()
            if cur not in visited:
                visited.add(cur)
                stack.extend(adj[cur] - visited)
        self.assertEqual(len(visited), len(self.layout["nodes"]))

        colmado_items = {ta["itemId"] for ta in self.rooms["colmado_interior"]["touchAreas"]}
        self.assertIn("item_chicken", colmado_items)
        self.assertIn("item_bun", colmado_items)
        for room in self.rooms.values():
            w, h = room["sizeW"], room["sizeH"]
            self.assertEqual((w, h), (216, 384))
            for ta in room["touchAreas"]:
                self.assertIn(ta["itemId"], self.items_by_id)
                self.assertTrue(0 <= ta["x"] and 0 <= ta["y"] and ta["x"] + ta["w"] <= w and ta["y"] + ta["h"] <= h)
            for sa in room["signAnchors"]:
                self.assertIn(sa["textKey"], self.signs)
                self.assertTrue(0 <= sa["x"] and 0 <= sa["y"] and sa["x"] + sa["w"] <= w and sa["y"] + sa["h"] <= h)

        # 25 human Spanish NPCs with unique <id>__es-PR voiceIds
        self.assertEqual(len(self.npcs), 25)
        self.assertNotIn("coqui_mascota", {n["id"] for n in self.npcs})
        bldg_ids = {b["id"] for b in self.layout["buildings"]}
        for npc in self.npcs:
            self.assertEqual(npc["voiceId"], f"{npc['id']}__es-PR")
            self.assertIn(npc["homeBuildingId"], bldg_ids)

        # Part 7 all 200 utterances present (say = player mic, und = NPC audio)
        p7_rules = [r for r in self.rules if r["criteria"].get("curriculumPart") == "part7"]
        self.assertEqual(len(p7_rules), 200)
        for r in p7_rules:
            if "_say_" in r["id"]:
                self.assertNotIn("clipId", r, f"Player Output rule {r['id']} should omit clipId")
            else:
                self.assertTrue(r.get("clipId"), f"NPC Understand rule {r['id']} missing clipId")

        # Wrong-item bollo rule & ASR repeat rules & Quiet-mode rules
        rule_ids = {r["id"] for r in self.rules}
        self.assertIn("rule_wrong_item_bun", rule_ids)
        self.assertTrue(any(r["criteria"].get("event") == "unrecognized" for r in self.rules))
        quiet_rules = [r for r in self.rules if r["criteria"].get("promptKind") == "quietChoice"]
        self.assertGreaterEqual(len(quiet_rules), 4)

    def test_drink_1_to_5_and_freetap_agreement(self) -> None:
        rules_by_id = {r["id"]: r for r in self.rules}
        self.assertNotIn("rule_shop_drink_measure", rules_by_id)
        for rid in ("rule_shop_drink_1_m", "rule_shop_drink_1_f", "rule_shop_drink_pl"):
            self.assertIn(rid, rules_by_id)

        drinks = [i for i in self.items if "drink" in i.get("tags", []) and "measurable" in i.get("tags", [])]
        self.assertGreaterEqual(len(drinks), 6)
        count_words = self.numbers["countWords"]
        masc_containers = {"vaso", "plato", "galón", "puñado", "ataque"}
        fem_containers = {"taza", "botella", "lata", "copa", "jarra", "bolsa", "libra", "tarrina"}

        for d in drinks:
            tags = set(d.get("tags", []))
            forms = d["forms"]
            mw, mp = forms["measureWord"], forms["measurePlural"]
            container_head = mw.split()[0].lower()
            self.assertNotEqual(mw, mp)
            self.assertEqual(len(tags & {"measure_m", "measure_f"}), 1, f"{d['id']} needs exactly one measure_m/f tag")
            if "measure_m" in tags:
                self.assertIn(container_head, masc_containers)
                r1 = rules_by_id["rule_shop_drink_1_m"]
                rendered_1 = r1["template"].replace("{item:measureWord}", mw)
                self.assertEqual(rendered_1, f"Dame un {mw}, por favor.")
            else:
                self.assertIn(container_head, fem_containers)
                r1 = rules_by_id["rule_shop_drink_1_f"]
                rendered_1 = r1["template"].replace("{item:measureWord}", mw)
                self.assertEqual(rendered_1, f"Dame una {mw}, por favor.")
            r_pl = rules_by_id["rule_shop_drink_pl"]
            for n in range(2, 6):
                rendered_n = r_pl["template"].replace("{count}", count_words[str(n)]["default"]).replace("{item:measurePlural}", mp)
                self.assertEqual(rendered_n, f"Dame {count_words[str(n)]['default']} {mp}, por favor.")

        self.assertEqual(rules_by_id["rule_shop_drink_1_m"]["template"].replace("{item:measureWord}", self.items_by_id["item_water"]["forms"]["measureWord"]), "Dame un vaso de agua, por favor.")
        self.assertEqual(rules_by_id["rule_shop_drink_1_f"]["template"].replace("{item:measureWord}", self.items_by_id["item_coffee"]["forms"]["measureWord"]), "Dame una taza de café, por favor.")

        # Verify all 150 clip_count_* entries agree in gender and number for 1-5
        count_clips = [c for c in self.audio["clips"] if c["clipId"].startswith("clip_count_")]
        self.assertEqual(len(count_clips), 150)
        for clip in count_clips:
            iid, n_str = clip["clipId"][len("clip_count_"):].rsplit("_", 1)
            n = int(n_str)
            it = self.items_by_id[iid]
            forms, tags = it["forms"], set(it.get("tags", []))
            if "drink" in tags and "measurable" in tags:
                g = "m" if "measure_m" in tags else "f"
                unit = forms["measureWord"] if n == 1 else forms["measurePlural"]
            else:
                g = forms["gender"]
                unit = forms["singular"] if n == 1 else forms["plural"]
            num_w = count_words["1"][g] if n == 1 else count_words[str(n)]["default"]
            self.assertEqual(clip["text"], f"{num_w} {unit}", clip["clipId"])

        # Verify every clip_freetap_* matches article + plural (los/las) or singular (el/la)
        freetap_clips = [c for c in self.audio["clips"] if c["clipId"].startswith("clip_freetap_")]
        self.assertEqual(len(freetap_clips), 57)
        for clip in freetap_clips:
            forms = self.items_by_id[clip["clipId"][len("clip_freetap_"):]]["forms"]
            art = forms["article"]
            self.assertIn(art, ("el", "la", "los", "las"))
            expected = f"{art} {forms['plural'] if art in ('los', 'las') else forms['singular']}"
            self.assertEqual(clip["text"], expected, clip["clipId"])

    def test_audio_manifest_cost_and_zero_spend(self) -> None:
        self.assertEqual(self.audio["languageCode"], "es-PR")
        self.assertEqual(self.audio["ttsCallsExecuted"], 0)
        self.assertTrue(self.audio["approvalRequired"])
        self.assertEqual(len(self.audio["clips"]), 375)
        ce = self.audio["costEstimate"]
        self.assertEqual(ce["amountSpentUsd"], 0.0)
        self.assertEqual(ce["clipCount"], len(self.audio["clips"]))

        clips_by_id = {c["clipId"]: c for c in self.audio["clips"]}
        for r in self.rules:
            cid = r.get("clipId")
            if cid:
                self.assertIn(cid, clips_by_id)

        total_sec = round(sum(c["metadata"]["dur"] for c in self.audio["clips"]), 2)
        self.assertEqual(ce["totalDurationSec"], total_sec)
        self.assertEqual(ce["totalInputTokens"], sum(c["metadata"]["tok"] for c in self.audio["clips"]))
        expected_2026 = round(((ce["totalInputTokens"] / 1_000_000) * 0.25 + (ce["totalAudioOutputTokens"] / 1_000_000) * 4.50) * 1.25, 4)
        self.assertEqual(ce["batchWithRetakeBufferUsd2026"], expected_2026)

    def test_dart_loader_verifier(self) -> None:
        res_dart = subprocess.run(["dart", "run", "--packages=coqui/.dart_tool/package_config.json", "content/town/es/verify_with_loader.dart"], cwd=REPO_ROOT, capture_output=True, text=True, check=False)
        self.assertEqual(res_dart.returncode, 0, res_dart.stdout + res_dart.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
