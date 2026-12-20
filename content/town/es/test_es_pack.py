#!/usr/bin/env python3
"""Verification suite for the Puerto Rican Spanish v1 Town pack (`content/town/es/`)."""

from __future__ import annotations

import copy
import json
import math
import re
import subprocess
import tempfile
import unicodedata
import unittest
from pathlib import Path

PACK_DIR = Path(__file__).resolve().parent
REPO_ROOT = PACK_DIR.parents[2]
SCENES_MD = REPO_ROOT / "docs" / "proyecto" / "02-all-40-scenes.md"

BANNED_REGIONAL_ID_TOKENS = ("china","guagua","zafacon","guineo","bizcocho","espejuelos","mahones","colmado","fonda","chancletas","sorbeto","marquesina","gaveta","frisa","abanico","janguear","bregar","chevere","corillo","pana","chavos","mantecado","piragua","pique","nevera","habichuelas","carro","tenis","pantallas","sortija","tapon","goma","parqueo","menudo","catarro","resume")

FORBIDDEN_CONTENT_PATTERNS = [
  (re.compile(r"\bmi amor\b", re.I), "pet name 'mi amor'"),
  (re.compile(r"\bnen[ea]\b", re.I), "pet name 'nene/a'"),
  (re.compile(r"\bmi vida\b", re.I), "pet name 'mi vida'"),
  (re.compile(r"\bcariño\b", re.I), "pet name 'cariño'"),
  (re.compile(r"\bcorazón\b", re.I), "pet name 'corazón'"),
  (re.compile(r"\bvosotr[oa]s\b|\bvuestr[oa]s?\b", re.I), "vosotros"),
  (re.compile(r"\bsalir con alguien\b", re.I), "banned dating phrase"),
  (re.compile(r"\bprometid[oa]\b", re.I), "out-of-list 'prometido/a'"),
  (re.compile(r"\b(dios|iglesia|misa|rezar|oración|biblia|religi[oó]n)\b", re.I), "religious vocabulary"),
  (re.compile(r"\bentra en\b", re.I), "08-build-log: 'entra en' (use 'entra a')"),
  (re.compile(r"¡Ya!", re.I), "08-build-log: bare '¡Ya!' (use '¡Ya está!')"),
  (re.compile(r"\bmantequilla en el pan\b", re.I), "08-build-log: 'mantequilla en el pan'"),
  (re.compile(r"\bSal para el pollo\b", re.I), "08-build-log: 'Sal para el pollo'"),
  (re.compile(r"\bhuele a huevo\b", re.I), "08-build-log: 'huele a huevo'"),
]

REQUIRED_PR_WORDS = ["marquesina","gaveta","abanico","zafacón","frisa","renta","dueño","rentar","fregar","mapear","botar","prender","se fue la luz","huracán","guineo","bizcocho","colmado","sorbeto","ordenar","hacer compra","mahones","traje","tenis","chancletas","medias","cartera","espejuelos","pantallas","sortija","especial","estar en especial","tapón","luz del semáforo","cuadra","parqueo","goma","licencia","guiar","parquear","coger pon","dar pon","echar gasolina","coger la guagua","menudo","celular","textear","chequear","hacer fila","hacer diligencias","pana","corillo","pelota","janguear","chévere","cogerlo suave","catarro","plan médico","sala de emergencia","sacar cita","resumé","bregar"]
PCIC_A1_GAP_WORDS = {"ayer","segundo","tercero","cero","mil","alguno","ninguno","restaurante","hijo","hija","ayudar","edad","nacionalidad","idioma"}
RECEPTIVE_FIRST_VFORMS = {"fueron","tuvieron","estuvieron","vinieron","supe","supo","quise","quiso","trajo","eran","estaban","iban","veía","sentía"}
ALLOWED_INLINE_TAGS = {"<short pause>","<laugh>","<sigh>","<gasp>","<cough>"}
PR_IDIOM_RX = re.compile(r"\b(?:colmado|fonda|guaguas?|chinas?|guineos?|habichuelas?|mantecados?|chavos?|bizcochos?|sorbetos?|piraguas?|zafac[oó]n|frisas?|marquesina|gaveta|abanico|mapear|mape[oa]|botar|bot[oa]|prender|prende|fregar|friega|rentar|renta|dueñ[oa]|se fue la luz|mahones|chancletas|espejuelos|pantallas|sortija|tenis|medias|cartera|en especial|tap[oó]n|goma|guiar|gu[ií]es|parquear|parqueo|(?:coger|dar) pon|diligencias|hacer fila|hacer compra|textear|chequear|chequee|panas?|corillo|janguear|jangueamos|ch[eé]vere|pelota|c[oó]gelo suave|cogerlo suave|pasarla bien|la pasamos (?:muy )?bien|catarro|plan m[eé]dico|sala de emergencia|sacar cita|resum[eé]|bregar|medio tiempo|cuadras?|dobla[r]?|bollo|nevera|carro|celular|ordenar|echar gasolina|luz del sem[aá]foro|cambio o menudo)\b|(?:este|ese|un)\s+traje\b", re.I)

NEW_A1_ROOMS = {
  "family_house_front",
  "family_house_living",
  "family_house_kitchen",
  "family_house_bedroom",
  "family_house_bathroom",
  "family_house_patio",
  "park_path",
  "park_grounds",
  "bus_stop_platform",
  "beach_shore",
  "beach_shade",
  "diner_interior",
  "fort_approach",
  "fort_wall",
}

WAVE1_A1_VOICES = {
  "mama","papa","abuela","abuelo","hermana","coqui_mascota",
  "colmado_clerk","guagua_driver","police_civic","vendor_plaza",
  "fonda_mesera","fonda_cook","doctor",
}
WAVE1_SPEND_CAP_USD = 1.00
WAVE1_CLIP_COUNT_CEILING = 3200
WAVE1_ALL_IN_ESTIMATE_CAP_USD = 1.00
WAVE1_MIN_CLIP_COUNT = 860
WAVE2_CLIP_COUNT = 370
WAVE1_MIN_CAT_COUNTS = {
  "a1_poke": 8,
  "a1_greet": 48,
  "a1_asr": 13,
  "a1_prompt": 1,
  "a1_intro": 12,
  "a1_listen": 12,
  "a1_need": 4,
  "a1_outcome": 3,
  "a1_scene": 120,
  "a1_sendoff": 5,
  "a1_sign": 17,
  "a1_tap": 42,
  "tap": 138,
  "a1_word": 312,
  "count": 125,
}
INLINE_TAG_RX = re.compile(r"<[^>]+>")
WHITESPACE_RX = re.compile(r"\s+")

DAY1_ROOMS = ("family_house_front", "family_house_living")
DAY1_MAMA_CONCEPTS = (
  "house", "door", "window", "chair", "drinking_glass",
  "mom", "dad", "brother", "sister", "baby", "family",
)
SHIRT_COLOURS = {"shirt_teal", "shirt_coral", "shirt_gold", "shirt_indigo", "shirt_sage"}
V1_ROOMS = {
  "family_house_front",
  "family_house_living",
  "family_house_kitchen",
  "family_house_bedroom",
  "family_house_bathroom",
  "family_house_patio",
  "home_living",
  "home_kitchen",
  "home_doorstep",
  "colmado_interior",
  "plaza_square",
}
QUIET_ROOMS = {
  "family_house_bedroom",
  "family_house_bathroom",
  "home_living",
  "home_kitchen",
}
TIME_BLOCKS = ("morning", "midday", "afternoon", "evening", "night")
LEVEL_ORDER = {"a1": 0, "a2": 1, "b1": 2, "b2": 3}
STAGE_ORDER = {"a1_kid": 0, "a2_adult": 1}
WORLD_MANIFEST_PATH = REPO_ROOT / "coqui" / "packages" / "features" / "feature_town" / "assets" / "town_world_smooth_angled_manifest.json"


def _point_in_polygon(x: float, y: float, poly: list[dict]) -> bool:
  inside = False
  n = len(poly)
  for i in range(n):
    ax, ay = poly[i]["x"], poly[i]["y"]
    bx, by = poly[(i + 1) % n]["x"], poly[(i + 1) % n]["y"]
    # Boundary check
    cross = (x - ax) * (by - ay) - (y - ay) * (bx - ax)
    if abs(cross) <= 1e-9 and min(ax, bx) - 1e-9 <= x <= max(ax, bx) + 1e-9 and min(ay, by) - 1e-9 <= y <= max(ay, by) + 1e-9:
      return True
    if ((ay > y) != (by > y)) and (x < (bx - ax) * (y - ay) / (by - ay) + ax):
      inside = not inside
  return inside


class SpanishTownPackTest(unittest.TestCase):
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
    self.assertEqual(self.manifest["packCode"], "es")
    self.assertEqual(
      self.manifest["files"],
      {
        "places": "town_layout.json",
        "signs": "signs.json",
        "audioManifest": "audio_manifest.json",
        "houseTurns": "house_v4_turns.json",
      },
    )
    for rel in self.manifest["files"].values():
      self.assertTrue((PACK_DIR / rel).is_file(), f"missing declared file {rel}")
    lang = self.manifest["language"]
    for k, v in [("code","es-PR"),("recognitionLocale","es-PR"),("direction","ltr"),("script","Latn"),("partnerName","Juan"),("callAgentId","agent_3301m795q3xtfpx8c99zc0s870vm")]:
      self.assertEqual(lang[k], v)
    self.assertEqual(len(self.manifest["rooms"]), 25)

  def test_exact_a1_and_a2_items_and_tier_split(self) -> None:
    a1 = [i for i in self.items if i["level"] == "a1"]
    a2 = [i for i in self.items if i["level"] == "a2"]
    self.assertEqual(len(self.items), 923)
    self.assertEqual((len(a2), len(a1)), (426, 497))
    stage_rx = re.compile(r"^stage:a1_(?:[1-9]|10)$")
    for i in a1:
      self.assertNotIn("situationId", i)
    self.assertEqual(len(self.items[594:]), 329)
    self.assertNotIn("item_the_night", self.items_by_id)
    night = self.items_by_id["item_night"]
    self.assertEqual(night["lemma"], "noche")
    self.assertIn("la noche", night.get("synonyms", []))
    self.assertTrue({"stage:a1_7", "stage:a1_9", "countable"} <= set(night.get("tags", [])))
    self.assertIn("doctora", self.items_by_id["item_doctor"].get("synonyms", []))
    for i in self.items[594:]:
      self.assertEqual(i["level"], "a1")
      self.assertTrue(any(stage_rx.match(t) for t in i.get("tags", [])), f"{i['id']} missing stage:a1_* tag")
    staged_a1 = [i for i in a1 if any(stage_rx.match(t) for t in i.get("tags", []))]
    self.assertEqual(len(staged_a1), 497)
    a1_core = [i for i in a1 if i.get("isCore")]
    self.assertEqual(len(a1_core), 281)
    untagged_a1_core = [i["id"] for i in a1_core if not any(stage_rx.match(t) for t in i.get("tags", []))]
    self.assertEqual(untagged_a1_core, [], f"A1 core items missing stage:a1_* tag: {untagged_a1_core}")
    for i in a1:
      if "quest_lookup" in i.get("tags", []):
        self.assertNotIn("clipId", i.get("forms", {}), f"{i['id']} quest_lookup must stay silent (no clipId)")
        continue
      cid = i.get("forms", {}).get("clipId")
      self.assertTrue(cid and cid in self.audio["clips"], f"{i['id']} missing valid forms.clipId={cid}")
      clip = self.audio["clips"][cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, f"{i['id']} clip {cid} not wave 1")
      self.assertIn(clip["speakerId"], WAVE1_A1_VOICES, f"{i['id']} clip {cid} non-wave1 speaker")
    self._assert_item_clip_texts_match(self.audio["clips"])
    for i in a2:
      self.assertIn(i.get("situationId"), {f"s{n}" for n in range(1, 11)})
      self.assertIn(i.get("speakingTier"), {"active", "receptiveFirst"})

    gaps = [i for i in a2 if "pcic_a1_gap" in i.get("tags", [])]
    self.assertEqual(len(gaps), 14)
    self.assertEqual({i["lemma"] for i in gaps}, PCIC_A1_GAP_WORDS)
    for g in gaps:
      self.assertEqual(g["speakingTier"], "active")
      self.assertIn(g["situationId"], {"s1", "s2"})

    vf = [i for i in a2 if i["kind"] == "verbForm"]
    vf_act = [i for i in vf if i["speakingTier"] == "active"]
    vf_rec = [i for i in vf if i["speakingTier"] == "receptiveFirst"]
    self.assertEqual((len(vf), len(vf_act), len(vf_rec)), (48, 34, 14))
    self.assertEqual({i["lemma"] for i in vf_rec}, RECEPTIVE_FIRST_VFORMS)

    core = [i for i in a2 if i["kind"] != "verbForm" and "pcic_a1_gap" not in i.get("tags", [])]
    self.assertEqual(len(core), 364)
    act_n = sum(1 for i in a2 if i["speakingTier"] == "active")
    rec_n = sum(1 for i in a2 if i["speakingTier"] == "receptiveFirst")
    self.assertTrue(256 <= act_n <= 298, f"active={act_n}")
    self.assertTrue(128 <= rec_n <= 170, f"receptiveFirst={rec_n}")

  def test_zero_a1_lemmas_tagged_a2_and_full_40_scenes_coverage(self) -> None:
    phrases: set[str] = set()
    for line in SCENES_MD.read_text(encoding="utf-8").splitlines():
      if line.startswith("- **"):
        rest = re.sub(r"^- \*\*[^*]+\*\*\s*", "", line)
        word_part = re.sub(r"\([^)]*\)", "", rest.split(". ")[-1])
        for p in word_part.split(","):
          pc = re.sub(r"[¿¡?!.]", "", p).strip().lower()
          if pc:
            phrases.add(pc)
    a2_lemmas = {i["lemma"].lower() for i in self.items if i["level"] == "a2"}
    self.assertEqual(a2_lemmas & phrases, set())

    # Verify 100% of 02-all-40-scenes.md words are covered in A1 (+ shared item_glasses / item_dress)
    covered: set[str] = set()
    for i in self.items:
      if i["level"] == "a1" or i["id"] in {"item_glasses", "item_dress"}:
        covered.add(re.sub(r"[¿¡?!.]", "", i["lemma"]).strip().lower())
        for s in i.get("synonyms", []):
          covered.add(re.sub(r"[¿¡?!.]", "", s).strip().lower())
        for fv in i.get("forms", {}).values():
          covered.add(re.sub(r"[¿¡?!.]", "", fv).strip().lower())

    inflected_existing_verbs = {
      "apaga": "verb_turn_off",
      "baila": "verb_dance",
      "canta": "verb_sing",
      "corre": "verb_run",
      "cruza": "verb_cross",
      "descansa": "verb_rest",
      "dobla": "verb_turn",
      "invita": "verb_invite",
      "juega": "verb_play_game",
      "nada": "verb_swim",
      "prende": "verb_turn_on",
      "prueba": "verb_taste",
      "recibe": "verb_receive",
      "se acuesta": "verb_go_to_bed",
      "se baja": "verb_get_off",
      "se baña": "verb_shower",
      "se despierta": "verb_wake_up",
      "se lava": "verb_wash",
      "se levanta": "verb_get_up",
      "se pone": "verb_put_on",
      "se quita": "verb_take_off",
      "se ríe": "verb_laugh",
      "se viste": "verb_get_dressed",
      "sigue": "verb_go_straight",
      "trae": "verb_bring",
      "vende": "verb_sell",
      "vuela": "verb_fly",
    }
    missing = []
    for tok in sorted(phrases):
      if tok in {"the numbers 11 to 20", "the tens from 30 to 100"}:
        continue
      if tok in inflected_existing_verbs:
        vid = inflected_existing_verbs[tok]
        if vid not in self.items_by_id or self.items_by_id[vid]["level"] != "a1":
          missing.append(tok)
        continue
      if tok == "soy / eres / es":
        if not {"soy", "eres", "es"} <= covered:
          missing.append(tok)
        continue
      if tok == "tengo … años":
        if "tengo … años" not in covered:
          missing.append(tok)
        continue
      if tok == "voy a":
        if not {"voy a comer", "voy a tomar", "voy a dormir"} <= covered:
          missing.append(tok)
        continue
      if tok == "vamos a":
        if not {"vamos a jugar", "vamos a bailar"} <= covered:
          missing.append(tok)
        continue
      if tok == "tiene…":
        if "tiene" not in covered:
          missing.append(tok)
        continue
      if tok not in covered:
        missing.append(tok)
    self.assertEqual(missing, [], f"Uncovered 02-all-40-scenes tokens: {missing}")

  def test_pr_words_synonyms_false_friends_and_pr_confirm(self) -> None:
    lemmas = {i["lemma"].lower() for i in self.items}
    for w in REQUIRED_PR_WORDS:
      self.assertIn(w.lower(), lemmas, f"Missing PR word: {w}")

    g = self.items_by_id["item_glasses"]
    self.assertEqual((g["lemma"], g["level"], g["situationId"]), ("espejuelos", "a2", "s4"))
    self.assertIn("gafas", g["synonyms"])
    self.assertIn("lentes", g["synonyms"])
    self.assertNotIn("gafas", lemmas)

    d = self.items_by_id["item_dress"]
    self.assertEqual((d["lemma"], d["level"], d["situationId"]), ("traje", "a2", "s4"))
    self.assertIn("vestido", d["synonyms"])
    self.assertNotIn("vestido", lemmas)

    h = self.items_by_id["item_hair_formal"]
    self.assertEqual((h["lemma"], h["level"], h["situationId"]), ("cabello", "a2", "s10"))
    self.assertNotIn("synonyms", h)
    self.assertNotIn("pelo", h.get("synonyms", []))
    self.assertEqual(self.items_by_id["item_hair"]["lemma"], "pelo")

    self.assertEqual(self.items_by_id["adv_there"]["lemma"], "allá")
    self.assertIn("allí", self.items_by_id["adv_there"]["synonyms"])
    self.assertEqual(self.items_by_id["item_ball"]["lemma"], "bola")
    self.assertIn("pelota", self.items_by_id["item_ball"]["synonyms"])
    self.assertEqual(self.items_by_id["item_comb"]["lemma"], "peinilla")
    self.assertIn("peine", self.items_by_id["item_comb"]["synonyms"])
    self.assertIn("regional:pr", self.items_by_id["item_comb"]["tags"])
    self.assertEqual(self.items_by_id["item_fort"]["lemma"], "fuerte")
    self.assertEqual(self.items_by_id["item_kitchen"]["lemma"], "cocina")

    f = self.items_by_id["item_fiance"]
    self.assertEqual(f["lemma"], "novio")
    self.assertIn("novia", f["synonyms"])

    self.assertEqual(sum(1 for i in self.items if i.get("isFalseFriend")), 33)
    prc = [i for i in self.items if "pr_confirm" in i.get("tags", [])]
    self.assertEqual(len(prc), 45)
    for p in prc:
      self.assertIn("regional:pr", p.get("tags", []))
      self.assertGreaterEqual(len(p.get("synonyms", [])), 1)

    for bad in ("naranja","autobús","camión","frijoles","helado","coche","gafas","vestido","popote","pajita","calcetines","chanclas","estacionar","conducir","manejar","alquilar","cubo de basura"):
      self.assertNotIn(bad, lemmas)

  def test_morphological_forms_and_core_areas(self) -> None:
    areas = {"hungry", "tired", "messyHome", "bills", "lonely"}
    for i in self.items:
      tags, forms = i.get("tags", []), i.get("forms", {})
      if i["id"].startswith("item_"):
        self.assertTrue(forms.get("singular", "").strip(), i["id"])
      if i.get("isCore"):
        self.assertIn(i.get("area"), areas, i["id"])
      if "measurable" in tags or "drink" in tags:
        self.assertTrue(forms.get("measureWord") and forms.get("measurePlural"), i["id"])
      if "countable" in tags:
        for k in ("singular", "plural", "gender", "article"):
          self.assertTrue(forms.get(k), f"{i['id']}.{k}")
      plural = forms.get("plural", "")
      if plural:
        self.assertNotRegex(plural, r"(?i)[áéíóú][ns]es$", f"{i['id']} plural={plural}")
    # New A1 items never use bills
    for i in self.items[594:]:
      if i.get("isCore"):
        self.assertIn(i.get("area"), {"hungry", "tired", "messyHome", "lonely"}, i["id"])
    self.assertEqual(self.items_by_id["item_hurricane"]["forms"]["plural"], "huracanes")
    self.assertEqual(self.items_by_id["item_month_april"]["forms"]["plural"], "abriles")
    self.assertEqual(self.items_by_id["item_television"]["forms"]["plural"], "televisiones")
    self.assertEqual(self.items_by_id["item_fish_animal"]["forms"]["plural"], "peces")
    self.assertFalse(self.items_by_id["item_bun"].get("isCore", False))
    wf = self.items_by_id["item_water"]["forms"]
    self.assertEqual((wf["measureWord"], wf["measurePlural"], wf["gender"], wf["article"]), ("vaso de agua", "vasos de agua", "f", "el"))
    lf = self.items_by_id["item_lemonade"]["forms"]
    self.assertEqual((lf["measureWord"], lf["measurePlural"]), ("vaso de limonada", "vasos de limonada"))
    self.assertIn("measure_m", self.items_by_id["item_lemonade"]["tags"])
    self.assertIn("countable", self.items_by_id["item_drink"]["tags"])
    self.assertNotIn("drink", self.items_by_id["item_drink"]["tags"])
    self.assertNotIn("measurable", self.items_by_id["item_drink"]["tags"])
    self.assertEqual(self.numbers["countWords"]["1"], {"m": "un", "f": "una"})
    for d in ("13","14","16","17","18","19","60","70","80","90"):
      self.assertIn(d, self.numbers["digitWords"])

  def test_dialect_neutral_ids_and_forbidden_content(self) -> None:
    self.assertIsInstance(self.audio["clips"], dict)
    all_ids = [i["id"] for i in self.items] + [b["id"] for b in self.layout["buildings"]] + [r["id"] for r in self.rules] + list(self.signs) + list(self.audio["clips"])
    for ident in all_ids:
      low = ident.lower()
      for tok in BANNED_REGIONAL_ID_TOKENS:
        self.assertNotIn(tok, low, f"{ident} has {tok}")
    for r in self.rules:
      self.assertNotRegex(r["template"], r"<[^>]+>")
      if r.get("clipId") and not r["criteria"].get("itemId"):
        # a rule pinned to one itemId may keep the slotted template: its clip says exactly what the slots render
        self.assertNotRegex(r["template"], r"\{[^}]+\}", f"{r['id']} binds static clipId {r['clipId']} on templated text")
    for jp in list(PACK_DIR.glob("*.json")) + list((PACK_DIR / "rooms").glob("*.json")):
      raw = jp.read_text(encoding="utf-8")
      for pat, desc in FORBIDDEN_CONTENT_PATTERNS:
        self.assertIsNone(pat.search(raw), f"{desc} in {jp.name}")
    for cid, clip in self.audio["clips"].items():
      self.assertNotIn("{", clip["text"], cid)
      self.assertNotIn("}", clip["text"], cid)
      self.assertNotRegex(clip["text"], r"\ballí\b", f"{cid} uses allí instead of allá")
      for t in re.findall(r"<[^>]+>", clip["text"]):
        self.assertIn(t, ALLOWED_INLINE_TAGS, f"{t} in {cid}")
      self.assertNotRegex(clip["text"], r"\([^)]+\)|\[[^\]]+\]|\*[^*]+\*")

  def test_layout_rooms_npcs_and_dialogue_rules(self) -> None:
    self.assertEqual(len(self.layout["nodes"]), 15)
    self.assertEqual(len(self.layout["streets"]), 19)
    self.assertEqual(len(self.layout["buildings"]), 15)
    self.assertEqual(
      {b["id"] for b in self.layout["buildings"] if b["lockedUntilLevel"] == "a1" and b["unlockWords"] == []},
      {"home", "family_house", "bus_stop", "grocery_store", "diner", "town_square", "town_park", "town_beach", "town_fort"},
    )
    for b in self.layout["buildings"]:
      for w in b["unlockWords"]:
        self.assertIn(w, self.items_by_id)

    adj: dict[str, set[str]] = {n["id"]: set() for n in self.layout["nodes"]}
    for st in self.layout["streets"]:
      adj[st["fromNodeId"]].add(st["toNodeId"])
      adj[st["toNodeId"]].add(st["fromNodeId"])
    vis, stk = set(), [self.layout["nodes"][0]["id"]]
    while stk:
      c = stk.pop()
      if c not in vis:
        vis.add(c)
        stk.extend(adj[c] - vis)
    self.assertEqual(len(vis), len(self.layout["nodes"]))

    self.assertEqual(len(self.rooms), 25)
    col = {ta["itemId"] for ta in self.rooms["colmado_interior"]["touchAreas"]}
    self.assertTrue({"item_chicken", "item_bun"} <= col)
    for rm in self.rooms.values():
      w, h = rm["sizeW"], rm["sizeH"]
      self.assertEqual((w, h), (216, 384))
      self.assertGreaterEqual(len(rm["walkablePolygon"]), 3)
      for pt in rm["walkablePolygon"]:
        self.assertTrue(0 <= pt["x"] <= w and 0 <= pt["y"] <= h)
      for sp_pt in rm["spots"].values():
        self.assertTrue(0 <= sp_pt["x"] <= w and 0 <= sp_pt["y"] <= h)
      for ta in rm["touchAreas"]:
        self.assertIn(ta["itemId"], self.items_by_id)
        self.assertTrue(0 <= ta["x"] and 0 <= ta["y"] and ta["x"] + ta["w"] <= w and ta["y"] + ta["h"] <= h)
      for sa in rm["signAnchors"]:
        self.assertIn(sa["textKey"], self.signs)
        self.assertTrue(0 <= sa["x"] and 0 <= sa["y"] and sa["x"] + sa["w"] <= w and sa["y"] + sa["h"] <= h)
      for ov in rm["dynamicOverlays"]:
        self.assertTrue(0 <= ov["x"] <= w and 0 <= ov["y"] <= h)

    for rid in NEW_A1_ROOMS | {"colmado_interior", "plaza_square"}:
      self.assertIn("mama_spot", self.rooms[rid]["spots"], rid)
    for rid in NEW_A1_ROOMS - V1_ROOMS:
      tas = self.rooms[rid]["touchAreas"]
      for idx in range(len(tas)):
        for jdx in range(idx + 1, len(tas)):
          a, b = tas[idx], tas[jdx]
          overlap = a["x"] < b["x"] + b["w"] and a["x"] + a["w"] > b["x"] and a["y"] < b["y"] + b["h"] and a["y"] + a["h"] > b["y"]
          self.assertFalse(overlap, f"Overlap in {rid}: {a['id']} & {b['id']}")
    for rid in V1_ROOMS:
      tas = self.rooms[rid]["touchAreas"]
      for ta in tas:
        self.assertGreaterEqual(ta["w"], 24, f"{rid} {ta['id']} w<24")
        self.assertGreaterEqual(ta["h"], 24, f"{rid} {ta['id']} h<24")
        is_grid = ta["x"] in {14, 62, 110, 158} and ta["w"] == 42 and ta["h"] == 24
        self.assertFalse(is_grid, f"4-column grid touchArea in {rid}: {ta['id']}")
      for idx in range(len(tas)):
        for jdx in range(idx + 1, len(tas)):
          a, b = tas[idx], tas[jdx]
          if a["itemId"] == b["itemId"]:
            continue
          dx = (a["x"] + a["w"] / 2.0) - (b["x"] + b["w"] / 2.0)
          dy = (a["y"] + a["h"] / 2.0) - (b["y"] + b["h"] / 2.0)
          self.assertGreaterEqual(dx * dx + dy * dy, 64, f"Centers < 8px apart in {rid}: {a['id']} & {b['id']}")
    for rid in NEW_A1_ROOMS:
      self.assertIn("spawn", self.rooms[rid]["spots"], rid)

    # Verify stage extraction & exact building unlock stage indices (TownA1Layer.extractStages semantics)
    by_stage: dict[str, set[str]] = {}
    for it in self.items:
      if it["level"] != "a1":
        continue
      for t in sorted(it.get("tags", [])):
        if t.startswith("stage:"):
          by_stage.setdefault(t[6:], set()).add(it["id"])
          break
    sorted_stages = sorted(by_stage, key=lambda s: int(s.split("_")[1]))
    self.assertEqual(sorted_stages, [f"a1_{n}" for n in range(1, 11)])
    buildings_by_id = {b["id"]: b for b in self.layout["buildings"]}
    for b_id in ("bank", "clinic", "clothing_shop", "garage", "pharmacy", "workplace"):
      self.assertIn(buildings_by_id[b_id]["lockedUntilLevel"], {"a2", "b1"}, b_id)
    earliest_idx: dict[str, int] = {}
    for idx, sk in enumerate(sorted_stages):
      iids = by_stage[sk]
      for rm in self.rooms.values():
        if rm["buildingId"] == "home" or buildings_by_id[rm["buildingId"]]["lockedUntilLevel"] != "a1":
          continue
        if any(ta.get("itemId") in iids for ta in rm["touchAreas"]):
          earliest_idx.setdefault(rm["buildingId"], idx)
    self.assertEqual(
      earliest_idx,
      {
        "family_house": 0,
        "town_park": 0,
        "grocery_store": 0,
        "bus_stop": 4,
        "town_square": 5,
        "town_beach": 6,
        "diner": 7,
        "town_fort": 9,
      },
    )

    self.assertEqual(len(self.npcs), 26)
    npcs_by_id = {n["id"]: n for n in self.npcs}
    self.assertIn("coqui_mascota", npcs_by_id)
    self.assertEqual(npcs_by_id["fonda_cook"]["level"], "a1")
    self.assertEqual({n["id"] for n in self.npcs if n["level"] == "a1"}, WAVE1_A1_VOICES)
    self.assertEqual(
      {n["id"] for n in self.npcs if n["level"] == "a2"},
      {"duena", "vecino", "vecina", "tienda_clerk", "mechanic", "bank_clerk", "pharmacist", "friend_m", "friend_f"},
    )
    self.assertEqual({n["id"] for n in self.npcs if n["level"] == "b1"}, {"boss", "coworker"})
    self.assertEqual({n["id"] for n in self.npcs if n["level"] == "b2"}, {"spouse_f", "spouse_m"})
    bids = {b["id"] for b in self.layout["buildings"]}
    for npc in self.npcs:
      self.assertEqual(npc["voiceId"], f"{npc['id']}__es-PR")
      self.assertIn(npc["homeBuildingId"], bids)

    p7 = [r for r in self.rules if r["criteria"].get("curriculumPart") == "part7"]
    self.assertEqual(len(p7), 200)
    for r in p7:
      if "_say_" in r["id"]:
        self.assertNotIn("clipId", r, r["id"])
      else:
        self.assertTrue(r.get("clipId"), r["id"])

    self.assertGreaterEqual(len(self.rules), 493)
    rids = {r["id"] for r in self.rules}
    self.assertIn("rule_wrong_item_bun", rids)
    self.assertIn("rule_need_hungry_offer", rids)
    self.assertTrue(any(r["criteria"].get("event") == "unrecognized" for r in self.rules))
    quiet_rules = [r for r in self.rules if r["criteria"].get("promptKind") == "quietChoice"]
    self.assertEqual(len(quiet_rules), 6)
    for qr in quiet_rules:
      self.assertNotIn("clipId", qr, qr["id"])
      self.assertNotEqual(qr["criteria"].get("level"), "a1")

    a1_rules = [r for r in self.rules if r["criteria"].get("level") == "a1"]
    self.assertGreaterEqual(len(a1_rules), 233)
    self.assertGreaterEqual(sum(1 for r in a1_rules if r["criteria"].get("event") == "poke"), 8)
    self.assertGreaterEqual(sum(1 for r in a1_rules if r["criteria"].get("event") == "greet" and r["criteria"].get("speaker") == "mama"), 12)
    self.assertGreaterEqual(sum(1 for r in a1_rules if r["criteria"].get("event") == "greet" and r["criteria"].get("speaker") != "mama"), 36)
    self.assertGreaterEqual(sum(1 for r in a1_rules if r["criteria"].get("event") == "unrecognized"), 13)
    self.assertGreaterEqual(sum(1 for r in a1_rules if r["criteria"].get("event") == "grow_up_sendoff"), 6)
    need_areas = ("hungry", "tired", "messyHome", "lonely", "bills")
    for area in need_areas:
      area_rules = [
        r for r in a1_rules
        if r["criteria"].get("event") == "need_cue"
        and r["criteria"].get("speaker") == "mama"
        and r["criteria"].get("activeNeed") == area
        and len(r["template"].split()) <= 5
      ]
      self.assertGreaterEqual(len(area_rules), 3, f"A1 mama need_cue rules for {area} < 3")
    scene_beats = [r for r in a1_rules if r["criteria"].get("event") == "scene_beat"]
    self.assertGreaterEqual(len(scene_beats), 120)
    self.assertEqual({r["criteria"]["a1Stage"] for r in scene_beats}, {f"a1_{s}" for s in range(1, 11)})
    self.assertEqual({r["criteria"]["a1Scene"] for r in scene_beats}, {f"{s}_{m}" for s in range(1, 11) for m in range(1, 5)})

    ridx = {r["id"]: idx for idx, r in enumerate(self.rules)}
    for c in DAY1_MAMA_CONCEPTS:
      self.assertLess(ridx["rule_a1_mama_listen_drink_f"], ridx[f"rule_a1_mama_intro_{c}"])
    self.assertLess(ridx["rule_a1_mama_listen_drink_f"], ridx["rule_a1_mama_intro_grandparent"])
    self.assertLess(ridx["rule_a1_mama_intro_countable_pl"], ridx["rule_a1_mama_intro_countable"])
    self.assertLess(ridx["rule_a1_mama_listen_countable_pl"], ridx["rule_a1_mama_listen_countable"])
    rby = {r["id"]: r for r in self.rules}
    self.assertNotIn("clipId", rby["rule_need_hungry_prompt"])
    self.assertNotIn("fresco", rby["rule_need_hungry_prompt"]["template"])
    self.assertEqual(rby["p7_s1_und_10"]["criteria"].get("speaker"), "vecino")
    self.assertEqual(rby["p7_s10_und_07"]["criteria"].get("speaker"), "spouse_m")
    intro_sg = rby["rule_a1_mama_intro_countable"]
    intro_pl = rby["rule_a1_mama_intro_countable_pl"]
    listen_sg = rby["rule_a1_mama_listen_countable"]
    listen_pl = rby["rule_a1_mama_listen_countable_pl"]
    for rid_rule in (intro_sg, intro_pl, listen_sg, listen_pl):
      self.assertEqual(rid_rule.get("cooldownTicks", 0), 0, rid_rule["id"])
    self.assertEqual(intro_pl["criteria"].get("itemTags"), ["countable", "plural_article"])
    self.assertEqual(listen_pl["criteria"].get("itemTags"), ["countable", "plural_article"])
    self.assertIn("la doctora", rby["rule_a1_scene_6_3_01"]["template"])
    self.assertNotIn("el doctor", rby["rule_a1_scene_6_3_01"]["template"])
    shoes = self.items_by_id["item_shoes"]
    sandals = self.items_by_id["item_sandals"]
    self.assertEqual(
      intro_pl["template"].replace("{item:article}", shoes["forms"]["article"]).replace("{item:plural}", shoes["forms"]["plural"]),
      "Mira, aquí están los zapatos.",
    )
    self.assertEqual(
      listen_pl["template"].replace("{item:article}", sandals["forms"]["article"]).replace("{item:plural}", sandals["forms"]["plural"]),
      "¿Dónde están las chancletas?",
    )
    for r in self.rules:
      self.assertNotRegex(r["template"], r"\b(gafas|vestido)\b", f"{r['id']} uses non-PR gafas/vestido")

  def _assert_tap_clip_article_agreement(self, entries: list[tuple[str, dict]], prefix_len: int) -> None:
    for cid, c in entries:
      suffix = cid[prefix_len:]
      item_key = f"item_{suffix}"
      if item_key not in self.items_by_id and suffix.endswith(f"_{c['speakerId']}"):
        item_key = f"item_{suffix[: -len(c['speakerId']) - 1]}"
      self.assertIn(item_key, self.items_by_id, f"{cid} maps to unknown item {item_key!r}")
      forms = self.items_by_id[item_key]["forms"]
      art = forms["article"]
      self.assertIn(art, ("el", "la", "los", "las"))
      self.assertEqual(c["text"], f"{art} {forms['plural'] if art in ('los', 'las') else forms['singular']}", cid)

  def test_drink_1_to_5_and_freetap_agreement(self) -> None:
    rby = {r["id"]: r for r in self.rules}
    self.assertNotIn("rule_shop_drink_measure", rby)
    for rid in ("rule_shop_drink_1_m", "rule_shop_drink_1_f", "rule_shop_drink_pl"):
      self.assertIn(rid, rby)

    drinks = [i for i in self.items if "drink" in i.get("tags", []) and "measurable" in i.get("tags", [])]
    self.assertGreaterEqual(len(drinks), 7)
    cw = self.numbers["countWords"]
    mc = {"vaso", "plato", "galón", "puñado", "ataque"}
    fc = {"taza", "botella", "lata", "copa", "jarra", "bolsa", "libra", "tarrina"}
    for d in drinks:
      tags, forms = set(d.get("tags", [])), d["forms"]
      mw, mp = forms["measureWord"], forms["measurePlural"]
      head = mw.split()[0].lower()
      self.assertNotEqual(mw, mp)
      self.assertEqual(len(tags & {"measure_m", "measure_f"}), 1)
      if "measure_m" in tags:
        self.assertIn(head, mc)
        self.assertEqual(rby["rule_shop_drink_1_m"]["template"].replace("{item:measureWord}", mw), f"Dame un {mw}, por favor.")
      else:
        self.assertIn(head, fc)
        self.assertEqual(rby["rule_shop_drink_1_f"]["template"].replace("{item:measureWord}", mw), f"Dame una {mw}, por favor.")
      for n in range(2, 6):
        self.assertEqual(rby["rule_shop_drink_pl"]["template"].replace("{count}", cw[str(n)]["default"]).replace("{item:measurePlural}", mp), f"Dame {cw[str(n)]['default']} {mp}, por favor.")

    self.assertEqual(rby["rule_shop_drink_1_m"]["template"].replace("{item:measureWord}", self.items_by_id["item_water"]["forms"]["measureWord"]), "Dame un vaso de agua, por favor.")
    self.assertEqual(rby["rule_shop_drink_1_f"]["template"].replace("{item:measureWord}", self.items_by_id["item_coffee"]["forms"]["measureWord"]), "Dame una taza de café, por favor.")

    cnt = [(cid, c) for cid, c in self.audio["clips"].items() if cid.startswith("cnt_")]
    self.assertEqual(len(cnt), 275)
    self.assertEqual(len({cid[4:].rsplit("_", 1)[0] for cid, _ in cnt}), 55)
    for cid, c in cnt:
      concept, n_str = cid[4:].rsplit("_", 1)
      n = int(n_str)
      it = self.items_by_id[f"item_{concept}"]
      forms, tags = it["forms"], set(it.get("tags", []))
      if "drink" in tags and "measurable" in tags:
        g, unit = ("m" if "measure_m" in tags else "f"), (forms["measureWord"] if n == 1 else forms["measurePlural"])
      else:
        g, unit = forms["gender"], (forms["singular"] if n == 1 else forms["plural"])
      nw = cw["1"][g] if n == 1 else cw[str(n)]["default"]
      self.assertEqual(c["text"], f"{nw} {unit}", cid)

    tap = [(cid, c) for cid, c in self.audio["clips"].items() if cid.startswith("tap_")]
    self.assertGreaterEqual(len(tap), 195)
    self.assertEqual(sum(1 for _, c in tap if c["metadata"].get("wave", 2) == 2), 57)
    self.assertGreaterEqual(sum(1 for _, c in tap if c["metadata"].get("wave", 2) == 1), 138)
    self._assert_tap_clip_article_agreement(tap, 4)

    a1_tap = [(cid, c) for cid, c in self.audio["clips"].items() if cid.startswith("a1_tap_")]
    self.assertGreaterEqual(len(a1_tap), 42)
    self._assert_tap_clip_article_agreement(a1_tap, 7)

    a1_word = [(cid, c) for cid, c in self.audio["clips"].items() if cid.startswith("a1_word_")]
    self.assertGreaterEqual(len(a1_word), 312)

  def test_pr_idiom_dialogue_rules_tagged(self) -> None:
    tagged = [r for r in self.rules if "regional:pr" in r.get("tags", [])]
    self.assertGreaterEqual(len(tagged), 40)
    for r in self.rules:
      if PR_IDIOM_RX.search(r["template"]):
        self.assertEqual(r.get("tags"), ["regional:pr"], r["id"])

  def _assert_audio_manifest_spend_and_recordings(self, audio: dict, pack_dir: Path) -> None:
    calls = audio["ttsCallsExecuted"]
    self.assertIs(type(calls), int, f"ttsCallsExecuted must be int, got {type(calls).__name__}")
    self.assertGreaterEqual(calls, 0)

    ce = audio["costEstimate"]
    w1 = ce["waves"]["wave1_a1"]
    w2 = ce["waves"]["wave2_a2"]
    for label, val in (
      ("costEstimate.amountSpentUsd", ce["amountSpentUsd"]),
      ("waves.wave1_a1.amountSpentUsd", w1["amountSpentUsd"]),
      ("waves.wave2_a2.amountSpentUsd", w2["amountSpentUsd"]),
    ):
      self.assertTrue(
        isinstance(val, (int, float)) and not isinstance(val, bool) and math.isfinite(val),
        f"{label} must be finite number, got {val!r}",
      )

    self.assertGreaterEqual(ce["amountSpentUsd"], 0.0)
    self.assertLessEqual(ce["amountSpentUsd"], WAVE1_SPEND_CAP_USD)
    self.assertGreaterEqual(w1["amountSpentUsd"], 0.0)
    self.assertLessEqual(w1["amountSpentUsd"], WAVE1_SPEND_CAP_USD)
    self.assertEqual(w2["amountSpentUsd"], 0.0)
    self.assertAlmostEqual(
      ce["amountSpentUsd"],
      w1["amountSpentUsd"] + w2["amountSpentUsd"],
      places=6,
      msg=(
        f"costEstimate.amountSpentUsd ({ce['amountSpentUsd']}) must equal "
        f"wave1_a1 ({w1['amountSpentUsd']}) + wave2_a2 ({w2['amountSpentUsd']})"
      ),
    )

    pack_root = pack_dir.resolve()
    recorded_count = 0
    recorded_rel_paths: set[str] = set()
    for cid, clip in audio["clips"].items():
      if "recordedVoice" in clip:
        recorded_count += 1
        voice = clip["recordedVoice"]
        self.assertTrue(isinstance(voice, str) and bool(voice.strip()), f"{cid} invalid recordedVoice={voice!r}")
        self.assertEqual(clip["metadata"].get("wave", 2), 1, f"{cid} non-wave1 clip has recordedVoice")
        rel = clip.get("path")
        self.assertIsInstance(rel, str, cid)
        self.assertEqual(rel, f"audio/es-PR/{cid}.mp3", cid)
        mp3_path = pack_dir / rel
        self.assertFalse(mp3_path.is_symlink(), f"{cid} mp3 is a symlink: {mp3_path}")
        self.assertTrue(mp3_path.resolve().is_relative_to(pack_root), f"{cid} mp3 escapes pack_dir: {mp3_path}")
        self.assertTrue(mp3_path.is_file(), f"{cid} missing recorded mp3: {mp3_path}")
        self.assertGreater(mp3_path.stat().st_size, 0, f"{cid} empty recorded mp3: {mp3_path}")
        recorded_rel_paths.add(rel)

    audio_es_pr_dir = pack_dir / "audio" / "es-PR"
    if audio_es_pr_dir.is_dir():
      disk_mp3s = {
        p.relative_to(pack_dir).as_posix()
        for p in audio_es_pr_dir.rglob("*.mp3")
        if p.is_file() or p.is_symlink()
      }
      orphans = sorted(disk_mp3s - recorded_rel_paths)
      self.assertEqual(
        orphans,
        [],
        f"Orphan .mp3 file(s) not marked with recordedVoice: {orphans[:10]}",
      )

    if recorded_count > 0:
      self.assertGreater(calls, 0)

  def _assert_item_clip_texts_match(self, clips: dict) -> None:
    def norm_clip_text(raw: str) -> str:
      cleaned = INLINE_TAG_RX.sub("", raw)
      cleaned = re.sub(r"[¿¡?!.,:;\"'()]+", "", cleaned)
      cleaned = WHITESPACE_RX.sub(" ", cleaned).strip().lower()
      return re.sub(r"^(?:el|la|los|las)\s+", "", cleaned)

    for it in self.items:
      cid = it.get("forms", {}).get("clipId")
      if not cid:
        continue
      self.assertIn(cid, clips, f"{it['id']} missing forms.clipId={cid} in audio_manifest")
      clip_norm = norm_clip_text(clips[cid]["text"])
      candidates = [it["lemma"]] + it.get("synonyms", []) + [
        v for k, v in it.get("forms", {}).items() if k not in ("gender", "article", "clipId")
      ]
      cand_norms = {norm_clip_text(c) for c in candidates if isinstance(c, str) and c.strip()}
      self.assertIn(
        clip_norm,
        cand_norms,
        f"{it['id']} clip {cid} text {clips[cid]['text']!r} ({clip_norm!r}) does not match lemma/synonyms/forms {sorted(cand_norms)}",
      )

  def _assert_wave1_manifest_bounds_and_integrity(self, audio: dict, rules: list[dict]) -> None:
    clips = audio["clips"]
    ce = audio["costEstimate"]
    w1 = ce["waves"]["wave1_a1"]
    w2 = ce["waves"]["wave2_a2"]

    self.assertGreaterEqual(len(clips), WAVE1_MIN_CLIP_COUNT + WAVE2_CLIP_COUNT)
    self.assertEqual(ce["clipCount"], len(clips))
    self.assertEqual(w1["clipCount"] + w2["clipCount"], ce["clipCount"])
    self.assertGreaterEqual(w1["clipCount"], WAVE1_MIN_CLIP_COUNT)
    self.assertEqual(w2["clipCount"], WAVE2_CLIP_COUNT)
    self.assertLessEqual(w1["clipCount"], WAVE1_CLIP_COUNT_CEILING)
    self.assertLessEqual(w1["allInWithAuditionsAndBufferUsd2026"], WAVE1_ALL_IN_ESTIMATE_CAP_USD)

    w1_voices = set(w1["voices"])
    self.assertEqual(w1_voices, WAVE1_A1_VOICES)
    npcs = {n["id"]: n for n in self.npcs}

    for cid, c in clips.items():
      self.assertEqual(c["path"], f"audio/es-PR/{cid}.mp3", cid)
      self.assertTrue(bool(c.get("text", "").strip()), f"{cid} missing non-empty text")
      self.assertTrue(bool(c.get("style", "").strip()), f"{cid} missing non-empty style")
      sp = c["speakerId"]
      self.assertIn(sp, npcs, f"{cid} unknown speakerId={sp!r}")
      self.assertEqual(c["voiceId"], f"{sp}__es-PR", cid)
      self.assertEqual(c["voiceId"], npcs[sp]["voiceId"], cid)
      self.assertIn(c["metadata"].get("wave", 2), (1, 2), cid)
      if c["metadata"].get("wave", 2) == 1:
        self.assertIn(sp, w1_voices, f"{cid} wave 1 speaker {sp} not in wave1_a1.voices")

    for it in (i for i in self.items if i["level"] == "a1"):
      iid = it["id"]
      if "quest_lookup" in it.get("tags", []):
        self.assertNotIn("clipId", it.get("forms", {}), f"{iid} quest_lookup must stay silent (no clipId)")
        continue
      concept = iid[5:] if iid.startswith("item_") else iid
      base_cands = [f"a1_tap_{concept}", f"tap_{concept}", f"a1_word_{concept}"]
      matches = [cid for cid in base_cands if cid in clips and clips[cid]["metadata"].get("wave") == 1]
      for base in base_cands:
        for sp in sorted(w1_voices):
          cand = f"{base}_{sp}"
          if cand in clips and clips[cand]["metadata"].get("wave") == 1:
            matches.append(cand)
      self.assertGreaterEqual(len(matches), 1, f"{iid} expected >= 1 wave-1 clip in {base_cands}, got {matches}")
      for cid in matches:
        self.assertIn(clips[cid]["speakerId"], w1_voices, f"{iid} clip {cid} non-wave1 speaker")

    w1_clips = [c for c in clips.values() if c["metadata"].get("wave", 2) == 1]
    w2_clips = [c for c in clips.values() if c["metadata"].get("wave", 2) == 2]
    self.assertEqual(len(w1_clips), w1["clipCount"])
    self.assertEqual(len(w2_clips), w2["clipCount"])
    self.assertGreaterEqual(len(w1_clips), WAVE1_MIN_CLIP_COUNT)
    self.assertEqual(len(w2_clips), WAVE2_CLIP_COUNT)

    w1_cats: dict[str, int] = {}
    for c in w1_clips:
      cat = c["metadata"].get("cat")
      self.assertTrue(isinstance(cat, str) and bool(cat.strip()), f"wave1 clip missing valid metadata.cat: {c!r}")
      w1_cats[cat] = w1_cats.get(cat, 0) + 1
    for cat, min_count in WAVE1_MIN_CAT_COUNTS.items():
      self.assertGreaterEqual(
        w1_cats.get(cat, 0),
        min_count,
        f"wave1 category {cat} count {w1_cats.get(cat, 0)} < {min_count}",
      )
    self.assertEqual(sum(w1_cats.values()), len(w1_clips))

    for r in rules:
      if r.get("clipId"):
        cid = r["clipId"]
        self.assertIn(cid, clips, r["id"])
        clip = clips[cid]
        if r["criteria"].get("speaker"):
          self.assertEqual(clip["speakerId"], r["criteria"]["speaker"], r["id"])
        self.assertEqual(clip["voiceId"], npcs[clip["speakerId"]]["voiceId"], r["id"])
        tmpl = r["template"]
        if "{" in tmpl:
          if (iid := r["criteria"].get("itemId")) in self.items_by_id:
            forms = self.items_by_id[iid]["forms"]
            if "article" in forms:
              tmpl = tmpl.replace("{item:article}", forms["article"])
            if "singular" in forms:
              tmpl = tmpl.replace("{item:singular}", forms["singular"])
            if "plural" in forms:
              tmpl = tmpl.replace("{item:plural}", forms["plural"])
        if "{" not in tmpl:
          manifest_text = WHITESPACE_RX.sub(" ", INLINE_TAG_RX.sub("", clip["text"])).strip()
          rule_text = WHITESPACE_RX.sub(" ", tmpl).strip()
          self.assertEqual(manifest_text, rule_text, f"{r['id']} / {cid} subtitle-to-manifest mismatch")
    self._assert_item_clip_texts_match(clips)

  def test_recorded_clip_durations(self) -> None:
    clips = self.audio["clips"]
    for cid, clip in clips.items():
      meta = clip["metadata"]
      if "recordedVoice" in clip:
        self.assertGreater(meta["estimatedDur"], 0, cid)
        self.assertGreater(meta["dur"], 0, cid)
        self.assertTrue(math.isfinite(meta["dur"]), cid)
      else:
        self.assertNotIn("estimatedDur", meta, cid)

    # Decoded seconds for the opening praise and both drink prompts (N7).
    self.assertEqual(clips["a1_house_v3_q00_muy_bien_mami"]["metadata"]["dur"], 5.4)
    self.assertEqual(clips["a1_house_v3_q03_calor_tengo_sed_agua"]["metadata"]["dur"], 8.088)
    self.assertEqual(clips["a1_house_v3_q04_abuela_ahora_quiero_jugo"]["metadata"]["dur"], 8.04)

  def test_audio_manifest_cost_and_zero_spend(self) -> None:
    self.assertEqual(self.audio["languageCode"], "es-PR")
    self.assertTrue(self.audio["approvalRequired"])
    clips = self.audio["clips"]
    self.assertIsInstance(clips, dict)
    self.assertNotIn("nd_hungry_prompt", clips)
    self.assertFalse(any(cid.startswith("q_") for cid in clips))
    self.assertEqual(clips["p7_s1_u10"]["speakerId"], "vecino")
    self.assertEqual(clips["p7_s10_u07"]["speakerId"], "spouse_m")
    self._assert_audio_manifest_spend_and_recordings(self.audio, PACK_DIR)
    self._assert_wave1_manifest_bounds_and_integrity(self.audio, self.rules)

    ce = self.audio["costEstimate"]
    w1, w2 = ce["waves"]["wave1_a1"], ce["waves"]["wave2_a2"]
    self.assertEqual(w1["pacingStandard"], "A1 Gentle Slow")
    self.assertTrue(w1.get("pacingBaselineStyle"))
    self.assertIn("la doctora", clips["a1_sc_6_3_01"]["text"])
    self.assertNotIn("el doctor", clips["a1_sc_6_3_01"]["text"])

    w1_clips = [c for c in clips.values() if c["metadata"].get("wave", 2) == 1]
    w2_clips = [c for c in clips.values() if c["metadata"].get("wave", 2) == 2]
    new_sign_clips = [cid for cid, c in clips.items() if c["metadata"].get("cat") == "a1_sign"]
    self.assertGreaterEqual(len(new_sign_clips), 17)
    for cid in new_sign_clips:
      self.assertIn(cid, self.signs, cid)
    for rid in NEW_A1_ROOMS:
      for sa in self.rooms[rid]["signAnchors"]:
        if sa["textKey"] not in {"sign_bus_stop", "sign_diner"}:
          self.assertIn(sa["textKey"], clips, f"Missing sign clip for {rid}:{sa['textKey']}")

    for block, subset in ((ce, list(clips.values())), (w1, w1_clips), (w2, w2_clips)):
      # The budget uses pre-recording estimates. Recorded dur is playback time.
      estimated = sum(c["metadata"].get("estimatedDur", c["metadata"]["dur"]) for c in subset)
      dur = round(estimated, 2)
      tok = sum(c["metadata"]["tok"] for c in subset)
      out_tok = round(estimated * 25, 2)
      b26 = round((tok / 1_000_000) * 0.25 + (out_tok / 1_000_000) * 4.50, 4)
      br26 = round(((tok / 1_000_000) * 0.25 + (out_tok / 1_000_000) * 4.50) * 1.25, 4)
      b27 = round((tok / 1_000_000) * 0.50 + (out_tok / 1_000_000) * 9.00, 4)
      br27 = round(((tok / 1_000_000) * 0.50 + (out_tok / 1_000_000) * 9.00) * 1.25, 4)
      self.assertEqual(block["totalDurationSec"], dur)
      self.assertEqual(block["totalDurationMin"], round(dur / 60, 2))
      self.assertEqual(block["totalInputTokens"], tok)
      self.assertEqual(block["totalAudioOutputTokens"], out_tok)
      self.assertEqual(block["batchUsd2026"], b26)
      self.assertEqual(block["batchWithRetakeBufferUsd2026"], br26)
      self.assertEqual(block["batchUsd2027"], b27)
      self.assertEqual(block["batchWithRetakeBufferUsd2027"], br27)
    aud = w1["auditions"]
    self.assertEqual(w1["allInWithAuditionsAndBufferUsd2026"], round(w1["batchWithRetakeBufferUsd2026"] + aud["standardUsd2026"], 4))
    self.assertEqual(w1["allInWithAuditionsAndBufferUsd2027"], round(w1["batchWithRetakeBufferUsd2027"] + aud["standardUsd2027"], 4))

  def _build_recorded_wave1_fixture(self, source_audio: dict, wave1_cid: str) -> dict:
    valid = copy.deepcopy(source_audio)
    for clip in valid["clips"].values():
      clip.pop("recordedVoice", None)
    valid["ttsCallsExecuted"] = 3
    valid["costEstimate"]["amountSpentUsd"] = WAVE1_SPEND_CAP_USD
    valid["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"] = WAVE1_SPEND_CAP_USD
    valid["costEstimate"]["waves"]["wave2_a2"]["amountSpentUsd"] = 0.0
    valid["clips"][wave1_cid]["recordedVoice"] = "Aoede"
    return valid

  def test_audio_manifest_recorded_wave1_state(self) -> None:
    wave1_cids = [cid for cid, c in self.audio["clips"].items() if c["metadata"].get("wave", 2) == 1]
    wave1_cid, other_wave1_cid = wave1_cids[0], wave1_cids[1]
    wave2_cid = next(cid for cid, c in self.audio["clips"].items() if c["metadata"].get("wave", 2) == 2)

    with tempfile.TemporaryDirectory() as tmp_dir:
      tmp_path = Path(tmp_dir)
      valid = self._build_recorded_wave1_fixture(self.audio, wave1_cid)

      w1_mp3 = tmp_path / valid["clips"][wave1_cid]["path"]
      w1_mp3.parent.mkdir(parents=True, exist_ok=True)
      w1_mp3.write_bytes(b"ID3dummy")
      self._assert_audio_manifest_spend_and_recordings(valid, tmp_path)

      # Pre-existing recordedVoice markers on other clips in the copied manifest are stripped.
      seeded = copy.deepcopy(self.audio)
      seeded["clips"][other_wave1_cid]["recordedVoice"] = "Aoede"
      seeded["clips"][wave2_cid]["recordedVoice"] = "Aoede"
      isolated = self._build_recorded_wave1_fixture(seeded, wave1_cid)
      self._assert_audio_manifest_spend_and_recordings(isolated, tmp_path)

      # a. Missing .mp3 file for clip with recordedVoice
      w1_mp3.unlink()
      with self.assertRaises(AssertionError):
        self._assert_audio_manifest_spend_and_recordings(valid, tmp_path)

      # b. Empty (0-byte) .mp3 file for clip with recordedVoice
      w1_mp3.write_bytes(b"")
      with self.assertRaises(AssertionError):
        self._assert_audio_manifest_spend_and_recordings(valid, tmp_path)

      # Restore valid non-empty file for subsequent cases
      w1_mp3.write_bytes(b"ID3dummy")

      # c. Total amountSpentUsd > 1.00 fails specifically on the cap check
      bad_total = copy.deepcopy(valid)
      bad_total["costEstimate"]["amountSpentUsd"] = round(WAVE1_SPEND_CAP_USD + 0.0001, 4)
      with self.assertRaisesRegex(
        AssertionError, rf"not less than or equal to {re.escape(str(WAVE1_SPEND_CAP_USD))}$"
      ):
        self._assert_audio_manifest_spend_and_recordings(bad_total, tmp_path)

      # d. waves.wave1_a1.amountSpentUsd > 1.00 fails specifically on the cap check
      bad_w1 = copy.deepcopy(valid)
      bad_w1["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"] = round(WAVE1_SPEND_CAP_USD + 0.0001, 4)
      with self.assertRaisesRegex(
        AssertionError, rf"not less than or equal to {re.escape(str(WAVE1_SPEND_CAP_USD))}$"
      ):
        self._assert_audio_manifest_spend_and_recordings(bad_w1, tmp_path)

      # e. waves.wave2_a2.amountSpentUsd != 0.0
      bad_w2 = copy.deepcopy(valid)
      bad_w2["costEstimate"]["waves"]["wave2_a2"]["amountSpentUsd"] = 0.01
      with self.assertRaises(AssertionError):
        self._assert_audio_manifest_spend_and_recordings(bad_w2, tmp_path)

      # f. Negative ttsCallsExecuted (-1) and boolean ttsCallsExecuted (True)
      for bad_calls in (-1, True):
        bad_calls_manifest = copy.deepcopy(valid)
        bad_calls_manifest["ttsCallsExecuted"] = bad_calls
        with self.assertRaises(AssertionError):
          self._assert_audio_manifest_spend_and_recordings(bad_calls_manifest, tmp_path)

      # g. Clip has recordedVoice while ttsCallsExecuted == 0
      zero_calls = copy.deepcopy(valid)
      zero_calls["ttsCallsExecuted"] = 0
      with self.assertRaises(AssertionError):
        self._assert_audio_manifest_spend_and_recordings(zero_calls, tmp_path)

      # h. Wave 2 clip has recordedVoice (even when its dummy .mp3 file exists)
      wave2_recorded = copy.deepcopy(valid)
      wave2_recorded["clips"][wave2_cid]["recordedVoice"] = "Aoede"
      w2_mp3 = tmp_path / wave2_recorded["clips"][wave2_cid]["path"]
      w2_mp3.parent.mkdir(parents=True, exist_ok=True)
      w2_mp3.write_bytes(b"ID3dummy")
      with self.assertRaises(AssertionError):
        self._assert_audio_manifest_spend_and_recordings(wave2_recorded, tmp_path)
      w2_mp3.unlink()

      # i. Total amountSpentUsd must equal wave1_a1 + wave2_a2
      for total_usd, w1_usd in ((0.0, 0.15), (0.15, 0.0)):
        mismatch = copy.deepcopy(valid)
        mismatch["costEstimate"]["amountSpentUsd"] = total_usd
        mismatch["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"] = w1_usd
        with self.assertRaisesRegex(AssertionError, "must equal wave1_a1"):
          self._assert_audio_manifest_spend_and_recordings(mismatch, tmp_path)

      # j. Orphan .mp3 file on disk not marked with recordedVoice fails
      orphan_mp3 = tmp_path / "audio" / "es-PR" / "orphan_clip.mp3"
      orphan_mp3.write_bytes(b"ID3dummy")
      with self.assertRaisesRegex(AssertionError, "Orphan .mp3"):
        self._assert_audio_manifest_spend_and_recordings(valid, tmp_path)
      orphan_mp3.unlink()

  def test_wave1_unrecorded_tone_polish_and_dedup(self) -> None:
    clips = self.audio["clips"]
    w1_entries = [(cid, c) for cid, c in clips.items() if c["metadata"].get("wave", 2) == 1]
    recorded = [(cid, c) for cid, c in w1_entries if "recordedVoice" in c]
    unrecorded = [(cid, c) for cid, c in w1_entries if "recordedVoice" not in c]
    self.assertEqual(len(w1_entries), 2419)
    self.assertGreaterEqual(len(recorded), 860)
    self.assertEqual(len(recorded) + len(unrecorded), 2419)
    self.assertEqual(self.audio["ttsCallsExecuted"], len(recorded))
    spent = self.audio["costEstimate"]["amountSpentUsd"]
    self.assertGreaterEqual(spent, 0.2962225)
    self.assertLessEqual(spent, 1.00)

    punct_rx = re.compile(r"[¿¡?!.,;:\"'()«»…—–-]")
    seen_by_speaker: dict[tuple[str, str], list[str]] = {}
    for cid, clip in unrecorded:
      norm = INLINE_TAG_RX.sub("", clip["text"])
      norm = punct_rx.sub("", norm)
      norm = WHITESPACE_RX.sub(" ", norm).strip().lower()
      seen_by_speaker.setdefault((clip["speakerId"], norm), []).append(cid)
    dups = {k: v for k, v in seen_by_speaker.items() if len(v) > 1}
    self.assertEqual(dups, {}, f"Duplicate normalized unrecorded Wave 1 clips: {dups}")

    baby_item_cids = {
      r["clipId"]
      for r in self.rules
      if r.get("criteria", {}).get("itemId") == "item_baby" and r.get("clipId")
    } | {cid for cid in clips if re.search(r"(?:^|_)baby(?:_|$)", cid)} | {"a1_sc_1_3_03"}
    pet_rx = re.compile(r"\b(?:mi amor|nen[ea]|mi vida|cariño|corazón)\b", re.I)
    bebe_rx = re.compile(r"\bbebé\b", re.I)
    for cid, clip in w1_entries:
      text = clip["text"]
      self.assertIsNone(pet_rx.search(text), f"{cid} contains banned pet name: {text!r}")
      if cid not in baby_item_cids:
        self.assertIsNone(bebe_rx.search(text), f"{cid} contains pet name 'bebé': {text!r}")

    expected_spots = {
      "a1_mama_come_13": "¡Dale, ven conmigo!",
      "a1_mama_greet_papa_02": "¡Mira quién está aquí! ¡Papá!",
      "a1_mama_context_kitchen_02": "Abuela, ¡te quedó riquísimo!",
      "a1_papa_intro_morning_v1": "Mira, ya llegó la mañana.",
      "a1_mama_retry_02": "No importa, trata otra vez.",
      "a1_mama_greet_evening_04": "Ya se hace de noche.",
      "a1_mama_context_bathroom_08": "¡Qué limpios quedaron los dientes!",
      "a1_mama_intro_shower_v2": "De la ducha sale agua.",
      "a1_mama_intro_shower_v4": "¡Mira la ducha! ¡Qué limpia!",
      "a1_mama_intro_mom_v2": "¡Mira! Esa es mamá.",
      "a1_mama_cheer_mom_v1": "¡Sí! ¡Esa es mamá!",
      "a1_papa_intro_dad_v1": "¡Mira! Ese es papá.",
      "a1_mama_ask_morning_v2": "Señala la mañana.",
      "a1_mama_ask_bedroom_v1": "¿Dónde está el cuarto?",
      "a1_mama_ask_bathroom_v4": "Busca el baño.",
      "a1_papa_ask_bed_v1": "¿Dónde está la cama?",
      "a1_papa_ask_morning_v1": "¿Cuál es la mañana?",
      "a1_papa_ask_morning_v2": "Enséñame la mañana.",
    }
    for cid, expected in expected_spots.items():
      self.assertEqual(clips[cid]["text"], expected, cid)
    for mama_cid in (
      "a1_mama_retry_02",
      "a1_mama_greet_evening_04",
      "a1_mama_context_bathroom_08",
      "a1_mama_intro_shower_v2",
      "a1_mama_intro_shower_v4",
    ):
      self.assertLessEqual(len(clips[mama_cid]["text"].split()), 5, mama_cid)

    room_listening_rules = [
      r
      for r in self.rules
      if r.get("criteria", {}).get("promptKind") == "listening"
      and r.get("criteria", {}).get("itemId") in {"item_kitchen", "item_bedroom", "item_bathroom"}
    ]
    self.assertEqual(len(room_listening_rules), 14)

    batch_a1_listening_rules = [
      r
      for r in self.rules
      if r.get("criteria", {}).get("level") == "a1"
      and r.get("criteria", {}).get("promptKind") == "listening"
      and re.search(r"_v\d+$", r["id"])
    ]
    self.assertGreaterEqual(len(batch_a1_listening_rules), 300)

    action_cue_rx = re.compile(
      r"(?:toca|señala|enséñame|me enseñas|busca|¿dónde está|¿cuál es|me das|me pasas|muéstrame|dame|encuentra)",
      re.I,
    )
    yes_no_rx = re.compile(r"¿ves |¿estamos\b|¿ya llegamos\b|\bes aquí\b", re.I)
    for r in batch_a1_listening_rules:
      tpl = r["template"]
      self.assertRegex(tpl, action_cue_rx, f"{r['id']} missing tap/find cue: {tpl!r}")
      self.assertIsNone(yes_no_rx.search(tpl), f"{r['id']} is a yes/no question: {tpl!r}")
      cid = r.get("clipId")
      if cid:
        self.assertEqual(clips[cid]["text"], tpl, r["id"])

  def test_every_person_has_a_valid_shirt_colour(self) -> None:
    for n in self.npcs:
      self.assertIn(n["appearance"].get("primaryColorId"), SHIRT_COLOURS, n["id"])
    by_id = {n["id"]: n["appearance"] for n in self.npcs}
    self.assertEqual(by_id["coqui_mascota"]["primaryColorId"], "shirt_sage")
    self.assertGreater(len({a["primaryColorId"] for a in by_id.values()}), 1)
    self.assertEqual(by_id["mama"]["primaryColorId"], "shirt_coral")
    self.assertEqual(by_id["papa"]["primaryColorId"], "shirt_indigo")
    self.assertEqual(by_id["abuelo"]["primaryColorId"], "shirt_gold")

  def test_abuelo_hair_shows_his_face(self) -> None:
    abuelo = next(n for n in self.npcs if n["id"] == "abuelo")
    self.assertEqual(abuelo["appearance"]["hairId"], "hair_side_part")
    self.assertIn("acc_mustache", abuelo["appearance"]["gearIds"])

  def _render_day1(self, template: str, item: dict) -> str:
    f = item["forms"]
    return template.replace("{item:article}", f["article"]).replace("{item:singular}", f["singular"])

  def test_mama_day1_lines_have_their_own_clips(self) -> None:
    clips = self.audio["clips"]
    rby = {r["id"]: r for r in self.rules}
    generic = {
      "intro": rby["rule_a1_mama_intro_countable"]["template"],
      "listen": rby["rule_a1_mama_listen_countable"]["template"],
    }
    wanted: set[str] = set()
    for rid in DAY1_ROOMS:
      for ta in self.rooms[rid]["touchAreas"]:
        item = self.items_by_id[ta["itemId"]]
        if "stage:a1_1" in item.get("tags", []):
          wanted.add(item["id"])
    wanted_countable = {f"item_{c}" for c in DAY1_MAMA_CONCEPTS}
    # item_water and item_juice are measurable drinks promoted to stage:a1_1 for the V3 Porch loop;
    # their dedicated v1..v4 intro/ask/cheer rules are verified in test_batch1_porch_and_mama_toddler_pools.
    self.assertEqual(wanted, wanted_countable | {"item_water", "item_juice"})
    self.assertNotIn("item_grandparent", wanted)
    covered: set[str] = set()
    for c in (*DAY1_MAMA_CONCEPTS, "grandparent"):
      item = self.items_by_id[f"item_{c}"]
      for kind, rule_id, clip_id, cat in (
        ("intro", f"rule_a1_mama_intro_{c}", f"a1_mama_intro_{c}", "a1_intro"),
        ("listen", f"rule_a1_mama_listen_{c}", f"a1_mama_where_{c}", "a1_listen"),
      ):
        r = rby[rule_id]
        crit = r["criteria"]
        base = rby[f"rule_a1_mama_{kind}_countable"]
        self.assertEqual(crit["itemId"], item["id"], rule_id)
        self.assertEqual({k: v for k, v in crit.items() if k != "itemId"}, base["criteria"], rule_id)
        self.assertEqual(r["template"], generic[kind], rule_id)
        self.assertEqual(r.get("dueWordSlot"), "item", rule_id)
        self.assertEqual(r["clipId"], clip_id, rule_id)
        clip = clips[clip_id]
        self.assertEqual(clip["text"], self._render_day1(r["template"], item), rule_id)
        self.assertEqual((clip["speakerId"], clip["voiceId"]), ("mama", "mama__es-PR"), clip_id)
        self.assertEqual(clip["style"], "A1 Gentle Slow.")
        self.assertEqual((clip["metadata"]["wave"], clip["metadata"]["cat"]), (1, cat), clip_id)
        words = len(clip["text"].split())
        self.assertEqual(clip["metadata"]["estimatedDur"], round(max(2.2, 0.42 * words), 2), clip_id)
        self.assertEqual(clip["metadata"]["tok"], 27 + words, clip_id)
        if c in DAY1_MAMA_CONCEPTS:
          covered.add(item["id"])
    self.assertEqual(covered, wanted_countable)
    own = {r["id"] for r in self.rules if r["id"].startswith(("rule_a1_mama_intro_", "rule_a1_mama_listen_")) and r["criteria"].get("itemId")}
    self.assertGreaterEqual(len(own), 24)
    intro_listen_clips = {cid for cid, c in clips.items() if c["metadata"].get("cat") in ("a1_intro", "a1_listen")}
    self.assertTrue({r["clipId"] for r in self.rules if r["id"] in own} <= intro_listen_clips)

  def test_npc_schedules_level_gates_props_and_spots(self) -> None:
    npcs_by_id = {n["id"]: n for n in self.npcs}
    world_manifest = json.loads(WORLD_MANIFEST_PATH.read_text(encoding="utf-8"))
    world_sprites = set(world_manifest["sprites"])

    # 1. Every NPC has homeRoomId, minLifeStage, and all 5 roomSchedule keys (no "off_stage").
    for npc in self.npcs:
      nid = npc["id"]
      self.assertTrue(npc.get("homeRoomId") in self.rooms, f"{nid} missing valid homeRoomId")
      self.assertEqual(self.rooms[npc["homeRoomId"]]["buildingId"], npc["homeBuildingId"], nid)
      self.assertIn(npc.get("minLifeStage"), STAGE_ORDER, nid)
      sched = npc.get("roomSchedule")
      self.assertIsInstance(sched, dict, nid)
      self.assertEqual(set(sched.keys()), set(TIME_BLOCKS), nid)
      for tb, rid in sched.items():
        self.assertNotEqual(rid, "off_stage", f"{nid}.{tb} uses string off_stage")
        if rid is not None:
          self.assertIn(rid, self.rooms, f"{nid}.{tb}={rid} unknown")

    # 8 & 9. Coquí mascot & spouse invariants.
    coqui = npcs_by_id["coqui_mascota"]
    self.assertEqual(coqui.get("spriteId"), "ani_coqui")
    self.assertIn("animal", coqui.get("tags", []))
    for sid in ("spouse_f", "spouse_m"):
      sp = npcs_by_id[sid]
      self.assertEqual(sp["level"], "b2", sid)
      self.assertEqual(sp["minLifeStage"], "a2_adult", sid)
      self.assertEqual(sp.get("requiresFlag"), {"key": "chosenSpouseId", "equals": sid}, sid)

    # 10. All propIds exist in town_world_smooth_angled_manifest.json; every v1 room has >= 1 propId and >= 1 doorway.
    for rid, rm in self.rooms.items():
      prop_count = 0
      for ta in rm["touchAreas"]:
        pid = ta.get("propId")
        if pid is not None:
          self.assertIn(pid, world_sprites, f"{rid} {ta['id']} propId={pid} missing from manifest")
          prop_count += 1
      if rid in V1_ROOMS:
        self.assertGreater(prop_count, 0, f"{rid} has zero propIds")
        self.assertGreater(len(rm.get("doorways", [])), 0, f"{rid} has zero doorways")

    def is_visible(npc: dict, level: str, stage: str, flags: dict) -> bool:
      if LEVEL_ORDER[level] < LEVEL_ORDER[npc["level"]]:
        return False
      if STAGE_ORDER[stage] < STAGE_ORDER[npc["minLifeStage"]]:
        return False
      req = npc.get("requiresFlag")
      if req is not None and flags.get(req["key"]) != req.get("equals"):
        return False
      return True

    tested_states = [
      ("a1", "a1_kid", {}),
      ("a2", "a2_adult", {}),
      ("b1", "a2_adult", {}),
      ("b2", "a2_adult", {}),
      ("b2", "a2_adult", {"chosenSpouseId": "spouse_f"}),
      ("b2", "a2_adult", {"chosenSpouseId": "spouse_m"}),
    ]

    # 4. In (a1, a1_kid), no a2/b1/b2 or a2_adult NPC is visible.
    forbidden_in_a1 = {
      "spouse_f", "spouse_m", "duena", "vecino", "vecina",
      "friend_m", "friend_f", "tienda_clerk", "mechanic",
      "bank_clerk", "pharmacist", "boss", "coworker",
    }
    for npc in self.npcs:
      vis_a1 = is_visible(npc, "a1", "a1_kid", {})
      if npc["level"] in {"a2", "b1", "b2"} or npc["minLifeStage"] == "a2_adult" or npc["id"] in forbidden_in_a1:
        self.assertFalse(vis_a1, f"{npc['id']} must not be visible in (a1, a1_kid)")

    # 6. duena, vecino, vecina never appear outside home_doorstep or plaza_square.
    for nid in ("duena", "vecino", "vecina"):
      npc = npcs_by_id[nid]
      rooms_used = {npc["homeRoomId"]} | {r for r in npc["roomSchedule"].values() if r is not None}
      self.assertTrue(rooms_used <= {"home_doorstep", "plaza_square"}, f"{nid} in {rooms_used}")

    # 3 & 11 (polygon check on all actor spots).
    for rid, rm in self.rooms.items():
      poly = rm["walkablePolygon"]
      for key, pt in rm["spots"].items():
        if key == "spawn" or key == "mama_spot" or key in npcs_by_id:
          if rid == "colmado_interior" and key in {"clerk", "colmado_clerk"}:
            continue
          self.assertTrue(
            _point_in_polygon(pt["x"], pt["y"], poly),
            f"{rid}.spots.{key} ({pt['x']}, {pt['y']}) outside walkablePolygon",
          )

    for tb in TIME_BLOCKS:
      # 3. Quiet rooms always 0 scheduled NPCs.
      for qrid in QUIET_ROOMS:
        sched_here = [n["id"] for n in self.npcs if n["roomSchedule"][tb] == qrid]
        self.assertEqual(sched_here, [], f"Quiet room {qrid} at {tb} has {sched_here}")

      for level, stage, flags in tested_states:
        mama_awake = (
          level == "a1"
          and stage == "a1_kid"
          and is_visible(npcs_by_id["mama"], level, stage, flags)
          and npcs_by_id["mama"]["roomSchedule"][tb] is not None
        )
        for rid, rm in self.rooms.items():
          scheduled = [
            n["id"]
            for n in self.npcs
            if n["roomSchedule"][tb] == rid and is_visible(n, level, stage, flags)
          ]
          # 9. Never both spouses visible simultaneously.
          self.assertFalse("spouse_f" in scheduled and "spouse_m" in scheduled, f"Both spouses in {rid} at {tb}")

          active = list(scheduled)
          if (
            mama_awake
            and rm["level"] == "a1"
            and rid not in QUIET_ROOMS
            and len(scheduled) < 2
            and "mama" not in scheduled
          ):
            active.append("mama")

          # 2. <= 2 visible NPCs simultaneously in any room.
          self.assertLessEqual(len(active), 2, f"{rid} at {tb} ({level},{stage},{flags}): {active}")

          # 5. family_house_front in (a1, a1_kid) morning has ONLY ['mama'].
          if rid == "family_house_front" and (level, stage) == ("a1", "a1_kid") and tb == "morning":
            self.assertEqual(scheduled, ["mama"])
            self.assertEqual(active, ["mama"])

          # 7. colmado_clerk solo in colmado_interior (morning..evening) in a2_adult, <= 2 with mama in a1_kid.
          if rid == "colmado_interior" and tb != "night":
            if stage == "a2_adult":
              self.assertEqual(active, ["colmado_clerk"], f"colmado at {tb} {stage}: {active}")
            else:
              self.assertIn("colmado_clerk", active)
              self.assertLessEqual(len(active), 2)

          # 11. Spot existence and >= 28px Euclidean / >= 34px same-band separation.
          actors: list[tuple[str, float, float]] = []
          if "spawn" in rm["spots"]:
            sp = rm["spots"]["spawn"]
            actors.append(("spawn", sp["x"], sp["y"]))
          for nid in active:
            spot_key = "mama_spot" if nid == "mama" else nid
            self.assertIn(spot_key, rm["spots"], f"{rid} missing spot {spot_key} for {nid} at {tb}")
            pt = rm["spots"][spot_key]
            actors.append((nid, pt["x"], pt["y"]))
          for i in range(len(actors)):
            for j in range(i + 1, len(actors)):
              a_id, ax, ay = actors[i]
              b_id, bx, by = actors[j]
              dx = ax - bx
              dy = ay - by
              self.assertGreaterEqual(
                dx * dx + dy * dy,
                28 * 28,
                f"Separation < 28px in {rid} at {tb} ({level},{stage}): {a_id} & {b_id}",
              )
              if abs(dy) < 20:
                self.assertGreaterEqual(
                  abs(dx),
                  34,
                  f"Same-band horizontal separation < 34px in {rid} at {tb} ({level},{stage}): {a_id} & {b_id}",
                )

  def test_wave1_multi_variation_growth_and_ceilings(self) -> None:
    def add_synthetic_w1(manifest: dict, target_w1: int) -> None:
      clips = manifest["clips"]
      current_w1 = sum(1 for c in clips.values() if c["metadata"].get("wave", 2) == 1)
      idx = 0
      while current_w1 < target_w1:
        cid = f"a1_family_var_{idx:04d}"
        idx += 1
        if cid in clips:
          continue
        clips[cid] = {
          "path": f"audio/es-PR/{cid}.mp3",
          "text": "Hola.",
          "style": "A1 Gentle Slow.",
          "speakerId": "papa",
          "voiceId": "papa__es-PR",
          "metadata": {"wave": 1, "cat": "a1_family_var", "dur": 2.2, "tok": 28},
        }
        current_w1 += 1
      manifest["costEstimate"]["waves"]["wave1_a1"]["clipCount"] = current_w1
      manifest["costEstimate"]["clipCount"] = len(clips)

    pos_audio = copy.deepcopy(self.audio)
    pos_rules = copy.deepcopy(self.rules)
    pos_audio["clips"]["a1_tap_chair_papa"] = {
      "path": "audio/es-PR/a1_tap_chair_papa.mp3",
      "text": "la silla",
      "style": "A1 Gentle Slow.",
      "speakerId": "papa",
      "voiceId": "papa__es-PR",
      "metadata": {"wave": 1, "cat": "a1_tap", "dur": 2.2, "tok": 29},
    }
    add_synthetic_w1(pos_audio, 2800)
    pos_audio["costEstimate"]["waves"]["wave1_a1"]["allInWithAuditionsAndBufferUsd2026"] = 0.95
    self._assert_wave1_manifest_bounds_and_integrity(pos_audio, pos_rules)

    # a. Wave 1 clip count above WAVE1_CLIP_COUNT_CEILING (3,201) fails
    over_ceiling = copy.deepcopy(pos_audio)
    add_synthetic_w1(over_ceiling, WAVE1_CLIP_COUNT_CEILING + 1)
    with self.assertRaises(AssertionError):
      self._assert_wave1_manifest_bounds_and_integrity(over_ceiling, pos_rules)

    # b. allInWithAuditionsAndBufferUsd2026 > 1.00 fails
    over_est = copy.deepcopy(pos_audio)
    over_est["costEstimate"]["waves"]["wave1_a1"]["allInWithAuditionsAndBufferUsd2026"] = 1.0001
    with self.assertRaises(AssertionError):
      self._assert_wave1_manifest_bounds_and_integrity(over_est, pos_rules)

    # c. Dropping a baseline category below WAVE1_MIN_CAT_COUNTS fails
    low_cat = copy.deepcopy(pos_audio)
    poke_cids = [
      cid
      for cid, c in low_cat["clips"].items()
      if c["metadata"].get("wave", 2) == 1 and c["metadata"].get("cat") == "a1_poke"
    ]
    remove_count = max(1, len(poke_cids) - WAVE1_MIN_CAT_COUNTS["a1_poke"] + 1)
    removed_pokes = set(poke_cids[:remove_count])
    for cid in removed_pokes:
      del low_cat["clips"][cid]
    low_cat["costEstimate"]["waves"]["wave1_a1"]["clipCount"] -= len(removed_pokes)
    low_cat["costEstimate"]["clipCount"] -= len(removed_pokes)
    low_cat_rules = [r for r in pos_rules if r.get("clipId") not in removed_pokes]
    with self.assertRaisesRegex(AssertionError, "wave1 category a1_poke"):
      self._assert_wave1_manifest_bounds_and_integrity(low_cat, low_cat_rules)

    # d. Removing all Wave 1 name clips for an A1 item (chair) fails
    no_chair = copy.deepcopy(pos_audio)
    chair_prefixes = ("a1_tap_chair", "tap_chair", "a1_word_chair")
    w1_voices = set(no_chair["costEstimate"]["waves"]["wave1_a1"]["voices"])
    chair_cids = {
      cid
      for p in chair_prefixes
      for cid in (p, *(f"{p}_{sp}" for sp in w1_voices))
    }
    removed_cats: list[str] = []
    for cid in list(no_chair["clips"]):
      if cid in chair_cids and no_chair["clips"][cid]["metadata"].get("wave", 2) == 1:
        clip = no_chair["clips"].pop(cid)
        removed_cats.append(clip["metadata"]["cat"])
    for idx, cat in enumerate(removed_cats):
      repl_cid = f"a1_extra_{cat}_{idx}"
      no_chair["clips"][repl_cid] = {
        "path": f"audio/es-PR/{repl_cid}.mp3",
        "text": "la casa",
        "style": "A1 Gentle Slow.",
        "speakerId": "mama",
        "voiceId": "mama__es-PR",
        "metadata": {"wave": 1, "cat": cat, "dur": 2.2, "tok": 29},
      }
    no_chair["costEstimate"]["waves"]["wave1_a1"]["clipCount"] = sum(
      1 for c in no_chair["clips"].values() if c["metadata"].get("wave", 2) == 1
    )
    no_chair["costEstimate"]["clipCount"] = len(no_chair["clips"])
    with self.assertRaisesRegex(AssertionError, "item_chair expected >= 1 wave-1 clip"):
      self._assert_wave1_manifest_bounds_and_integrity(no_chair, pos_rules)

    # e. Rule clipId whose manifest text disagrees with its subtitle template fails
    bad_text_audio = copy.deepcopy(pos_audio)
    target_rule = next(r for r in pos_rules if r.get("clipId") and "{" not in r["template"])
    bad_text_audio["clips"][target_rule["clipId"]]["text"] = "Texto completamente distinto."
    with self.assertRaisesRegex(AssertionError, "subtitle-to-manifest mismatch"):
      self._assert_wave1_manifest_bounds_and_integrity(bad_text_audio, pos_rules)

    # f. Wave 1 clip assigned to a non-Wave-1 speaker (vecino) fails
    bad_sp_audio = copy.deepcopy(pos_audio)
    bad_sp_cid = "a1_family_var_vecino"
    bad_sp_audio["clips"][bad_sp_cid] = {
      "path": f"audio/es-PR/{bad_sp_cid}.mp3",
      "text": "Hola.",
      "style": "A1 Gentle Slow.",
      "speakerId": "vecino",
      "voiceId": "vecino__es-PR",
      "metadata": {"wave": 1, "cat": "a1_family_var", "dur": 2.2, "tok": 28},
    }
    bad_sp_audio["costEstimate"]["waves"]["wave1_a1"]["clipCount"] += 1
    bad_sp_audio["costEstimate"]["clipCount"] += 1
    with self.assertRaisesRegex(AssertionError, "not in wave1_a1.voices"):
      self._assert_wave1_manifest_bounds_and_integrity(bad_sp_audio, pos_rules)

  def test_batch1_porch_and_mama_toddler_pools(self) -> None:
    clips = self.audio["clips"]
    recorded = [cid for cid, c in clips.items() if "recordedVoice" in c]
    self.assertGreaterEqual(len(recorded), 860)

    porch_props = (
      "door", "window", "chair", "drinking_glass", "water", "juice", "house",
    )
    a1_rules = [r for r in self.rules if r["criteria"].get("level") == "a1"]
    mama_rules = [r for r in a1_rules if r["criteria"].get("speaker") == "mama"]

    def check_new_rule_and_clip(r: dict) -> None:
      cid = r["clipId"]
      self.assertIn(cid, clips, r["id"])
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["speakerId"], "mama", cid)
      self.assertEqual(r["template"], clip["text"], r["id"])
      words = len(clip["text"].split())
      self.assertTrue(1 <= words <= 5, f"{cid} word count={words}: {clip['text']!r}")

    for prop in porch_props:
      iid = f"item_{prop}"
      name_cands = [
        f"a1_tap_{prop}_mama", f"a1_tap_{prop}",
        f"tap_{prop}_mama", f"tap_{prop}",
        f"a1_word_{prop}_mama", f"a1_word_{prop}",
      ]
      mama_names = [
        cid for cid in name_cands
        if cid in clips and clips[cid]["speakerId"] == "mama" and clips[cid]["metadata"].get("wave") == 1
      ]
      self.assertGreaterEqual(len(mama_names), 1, f"{iid} missing wave-1 mama name clip")

      intros = [
        r for r in mama_rules
        if r["criteria"].get("event") == "intro"
        and r["criteria"].get("itemId") == iid
        and re.search(r"_v\d+$", r["id"])
      ]
      asks = [
        r for r in mama_rules
        if r["criteria"].get("event") == "prompt"
        and r["criteria"].get("promptKind") == "listening"
        and r["criteria"].get("itemId") == iid
        and re.search(r"_v\d+$", r["id"])
      ]
      cheers = [
        r for r in mama_rules
        if r["criteria"].get("event") == "speech_accepted"
        and r["criteria"].get("itemId") == iid
      ]
      self.assertGreaterEqual(len(intros), 3, f"{iid} new intros < 3")
      self.assertGreaterEqual(len(asks), 3, f"{iid} new asks < 3")
      self.assertGreaterEqual(len(cheers), 2, f"{iid} cheers < 2")
      for r in intros + asks + cheers:
        check_new_rule_and_clip(r)

    for cid in ("a1_tap_water_mama", "a1_tap_juice_mama"):
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["speakerId"], "mama", cid)

    cheer_pool = [r for r in mama_rules if re.fullmatch(r"rule_a1_mama_cheer_\d+", r["id"])]
    retry_pool = [r for r in mama_rules if re.fullmatch(r"rule_a1_mama_retry_\d+", r["id"])]
    come_pool = [r for r in mama_rules if re.fullmatch(r"rule_a1_mama_come_\d+", r["id"])]
    room_move_pool = [r for r in mama_rules if r["id"].startswith("rule_a1_mama_room_move_")]
    greet_pool = [r for r in mama_rules if r["id"].startswith("rule_a1_mama_greet_")]
    need_pool = [r for r in mama_rules if r["id"].startswith("rule_a1_mama_need_")]
    reaction_pool = [
      r for r in mama_rules
      if r["criteria"].get("event") in ("idle_nudge", "repeat_tap", "bedtime")
      or (r["criteria"].get("event") == "poke" and re.fullmatch(r"rule_a1_mama_poke_(?:09|1\d)", r["id"]))
    ]
    context_pool = [r for r in mama_rules if r["id"].startswith("rule_a1_mama_context_")]
    speak_pool = [r for r in mama_rules if re.fullmatch(r"rule_a1_mama_speak_\d+", r["id"])]
    asr_pool = [r for r in mama_rules if re.fullmatch(r"rule_a1_mama_asr_\d+", r["id"])]

    self.assertGreaterEqual(len(cheer_pool), 12)
    self.assertGreaterEqual(len(retry_pool), 10)
    self.assertGreaterEqual(len(come_pool), 10)
    self.assertGreaterEqual(len(reaction_pool), 10)
    self.assertEqual(
      {r["criteria"].get("targetRoom") for r in room_move_pool if "targetRoom" in r["criteria"]},
      {
        "family_house_front", "family_house_living", "family_house_patio",
        "family_house_kitchen", "family_house_bedroom", "family_house_bathroom",
      },
    )
    for tb in TIME_BLOCKS:
      tb_rules = [r for r in greet_pool if r["criteria"].get("timeBlock") == tb]
      self.assertGreaterEqual(len(tb_rules), 3, f"greet {tb} < 3")
    for area in ("hungry", "tired", "messyHome", "lonely", "bills"):
      area_rules = [r for r in need_pool if r["criteria"].get("activeNeed") == area]
      self.assertGreaterEqual(len(area_rules), 3, f"need {area} < 3")

    for r in (
      cheer_pool + retry_pool + come_pool + room_move_pool
      + greet_pool + need_pool + reaction_pool
      + context_pool + speak_pool + asr_pool
    ):
      check_new_rule_and_clip(r)

  def test_batch2_living_patio_and_resident_pools(self) -> None:
    clips = self.audio["clips"]
    recorded = [cid for cid, c in clips.items() if "recordedVoice" in c]
    self.assertGreaterEqual(len(recorded), 860)
    self.assertEqual(self.audio["ttsCallsExecuted"], len(recorded))
    self.assertGreaterEqual(self.audio["costEstimate"]["amountSpentUsd"], 0.2962225)
    self.assertLessEqual(self.audio["costEstimate"]["amountSpentUsd"], 1.00)
    self.assertLess(
      self.audio["costEstimate"]["waves"]["wave1_a1"]["allInWithAuditionsAndBufferUsd2026"],
      1.00,
    )

    def norm_text(t: str) -> str:
      return re.sub(r"[^\wáéíóúüñ]+", " ", t.lower()).strip()

    def has_wave1_tap_for(slug: str, speaker: str) -> bool:
      cands = (
        f"a1_tap_{slug}_{speaker}",
        f"a1_tap_{slug}",
        f"tap_{slug}_{speaker}",
        f"tap_{slug}",
      )
      return any(
        cid in clips
        and clips[cid]["speakerId"] == speaker
        and clips[cid]["metadata"].get("wave") == 1
        for cid in cands
      )

    def check_batch2_rule_and_clip(r: dict, expected_speaker: str) -> None:
      cid = r["clipId"]
      self.assertIn(cid, clips, r["id"])
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["style"], "A1 Gentle Slow.", cid)
      self.assertEqual(clip["speakerId"], expected_speaker, cid)
      self.assertEqual(r["template"], clip["text"], r["id"])
      words = len(clip["text"].split())
      self.assertTrue(1 <= words <= 6, f"{cid} word count={words}: {clip['text']!r}")

    for cid in (
      "a1_tap_sofa_mama", "a1_tap_sofa_papa",
      "a1_tap_dinner_mama", "a1_tap_dinner_papa",
    ):
      self.assertIn(cid, clips)
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["style"], "A1 Gentle Slow.", cid)

    a1_rules = [r for r in self.rules if r["criteria"].get("level") == "a1"]
    living_items = [ta["itemId"] for ta in self.rooms["family_house_living"]["touchAreas"]]
    self.assertEqual(len(living_items), 16)
    for iid in living_items:
      slug = iid[5:]
      for sp, min_i, min_a, min_c in (("mama", 2, 2, 1), ("papa", 2, 2, 1)):
        self.assertTrue(has_wave1_tap_for(slug, sp), f"{iid} missing wave-1 tap clip for {sp}")
        intros = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "intro"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        asks = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "prompt"
          and r["criteria"].get("promptKind") == "listening"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        cheers = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "speech_accepted"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        self.assertGreaterEqual(len(intros), min_i, f"{iid} {sp} intros < {min_i}")
        self.assertGreaterEqual(len(asks), min_a, f"{iid} {sp} asks < {min_a}")
        self.assertGreaterEqual(len(cheers), min_c, f"{iid} {sp} cheers < {min_c}")
        for r in intros + asks + cheers:
          check_batch2_rule_and_clip(r, sp)

    patio_items = [ta["itemId"] for ta in self.rooms["family_house_patio"]["touchAreas"]]
    self.assertEqual(len(patio_items), 7)
    for iid in patio_items:
      slug = iid[5:]
      for sp, min_i, min_a, min_c in (
        ("hermana", 2, 2, 1),
        ("abuelo", 1, 1, 1),
        ("coqui_mascota", 1, 1, 1),
      ):
        self.assertTrue(has_wave1_tap_for(slug, sp), f"{iid} missing wave-1 tap clip for {sp}")
        intros = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "intro"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        asks = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "prompt"
          and r["criteria"].get("promptKind") == "listening"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        cheers = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "speech_accepted"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        self.assertGreaterEqual(len(intros), min_i, f"{iid} {sp} intros < {min_i}")
        self.assertGreaterEqual(len(asks), min_a, f"{iid} {sp} asks < {min_a}")
        self.assertGreaterEqual(len(cheers), min_c, f"{iid} {sp} cheers < {min_c}")
        for r in intros + asks + cheers:
          check_batch2_rule_and_clip(r, sp)

    mama_res_greets = [
      r for r in a1_rules
      if re.fullmatch(r"rule_a1_mama_greet_(?:papa|hermana|coqui|abuelo)_\d+", r["id"])
    ]
    self.assertGreaterEqual(len(mama_res_greets), 8)
    for r in mama_res_greets:
      check_batch2_rule_and_clip(r, "mama")

    context_and_greet_texts: list[str] = []
    for sp, short in (
      ("papa", "papa"),
      ("hermana", "hermana"),
      ("abuelo", "abuelo"),
      ("coqui_mascota", "coqui"),
    ):
      greets = [r for r in a1_rules if re.fullmatch(rf"rule_a1_{short}_greet_\d+", r["id"])]
      contexts = [r for r in a1_rules if re.fullmatch(rf"rule_a1_{short}_context_\d+", r["id"])]
      cheers = [r for r in a1_rules if re.fullmatch(rf"rule_a1_{short}_cheer_\d+", r["id"])]
      retries = [r for r in a1_rules if re.fullmatch(rf"rule_a1_{short}_retry_\d+", r["id"])]
      pokes = [r for r in a1_rules if re.fullmatch(rf"rule_a1_{short}_poke_\d+", r["id"])]
      self.assertGreaterEqual(len(greets), 4, f"{sp} greets < 4")
      self.assertGreaterEqual(len(contexts), 6, f"{sp} contexts < 6")
      self.assertGreaterEqual(len(cheers), 4, f"{sp} cheers < 4")
      self.assertGreaterEqual(len(retries), 4, f"{sp} retries < 4")
      self.assertGreaterEqual(len(pokes), 2, f"{sp} pokes < 2")
      for r in greets + contexts + cheers + retries + pokes:
        check_batch2_rule_and_clip(r, sp)
      for r in greets + contexts:
        context_and_greet_texts.append(r["template"].lower())

    joined = " \n ".join(context_and_greet_texts)
    for phrase in ("hola", "gracias", "por favor", "ven", "sí", "no", "mira", "qué bueno"):
      self.assertRegex(joined, rf"\b{re.escape(phrase)}\b", f"Missing natural phrase {phrase!r} in Batch 2 context/greet pools")

    # No duplicate normalized text within the same (speaker, event, itemId) pool among Batch 2 rules
    # and every Batch 2 item-specific intro/ask/cheer rule mentions the target item's lemma.
    def fold_accents(t: str) -> str:
      return "".join(
        ch for ch in unicodedata.normalize("NFD", t.lower())
        if unicodedata.category(ch) != "Mn"
      )

    batch2_rules = [r for r in self.rules[748:1068] if r.get("criteria", {}).get("event") != "quest"]
    batch2_ids = {r["id"] for r in batch2_rules}
    for r in batch2_rules:
      c = r["criteria"]
      iid = c.get("itemId")
      ev = c.get("event")
      pk = c.get("promptKind")
      if iid and (ev in ("intro", "speech_accepted") or (ev == "prompt" and pk == "listening")):
        lemma = self.items_by_id[iid]["lemma"]
        self.assertIn(
          fold_accents(lemma),
          fold_accents(r["template"]),
          f"{r['id']} template {r['template']!r} missing target lemma {lemma!r} ({iid})",
        )

    pool_seen: dict[tuple, set[str]] = {}
    for r in a1_rules:
      c = r["criteria"]
      key = (c.get("speaker"), c.get("event"), c.get("promptKind"), c.get("itemId"), c.get("timeBlock"), c.get("activeNeed"), c.get("targetRoom"))
      nt = norm_text(r["template"])
      seen = pool_seen.setdefault(key, set())
      if r["id"] in batch2_ids:
        self.assertNotIn(nt, seen, f"Duplicate normalized text in pool {key}: {r['id']} ({r['template']!r})")
      seen.add(nt)

  def test_batch3_kitchen_and_abuela_pools(self) -> None:
    clips = self.audio["clips"]
    recorded = [cid for cid, c in clips.items() if "recordedVoice" in c]
    self.assertGreaterEqual(len(recorded), 860)
    self.assertEqual(self.audio["ttsCallsExecuted"], len(recorded))
    self.assertGreaterEqual(self.audio["costEstimate"]["amountSpentUsd"], 0.2962225)
    self.assertLessEqual(self.audio["costEstimate"]["amountSpentUsd"], 1.00)
    self.assertLess(
      self.audio["costEstimate"]["waves"]["wave1_a1"]["allInWithAuditionsAndBufferUsd2026"],
      1.00,
    )

    def norm_text(t: str) -> str:
      return re.sub(r"[^\wáéíóúüñ]+", " ", t.lower()).strip()

    def fold_accents(t: str) -> str:
      return "".join(
        ch for ch in unicodedata.normalize("NFD", t.lower())
        if unicodedata.category(ch) != "Mn"
      )

    def has_wave1_tap_or_word_for(slug: str, speaker: str) -> bool:
      cands = (
        f"a1_tap_{slug}_{speaker}",
        f"a1_tap_{slug}",
        f"tap_{slug}_{speaker}",
        f"tap_{slug}",
        f"a1_word_{slug}_{speaker}",
        f"a1_word_{slug}",
      )
      return any(
        cid in clips
        and clips[cid]["speakerId"] == speaker
        and clips[cid]["metadata"].get("wave") == 1
        for cid in cands
      )

    def check_batch3_rule_and_clip(r: dict, expected_speaker: str) -> None:
      cid = r["clipId"]
      self.assertIn(cid, clips, r["id"])
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["style"], "A1 Gentle Slow.", cid)
      self.assertEqual(clip["speakerId"], expected_speaker, cid)
      self.assertEqual(r["template"], clip["text"], r["id"])
      max_words = 5 if expected_speaker == "mama" else 6
      words = len(clip["text"].split())
      self.assertTrue(1 <= words <= max_words, f"{cid} word count={words} (max {max_words}): {clip['text']!r}")

    for cid in (
      "a1_word_salt_abuela", "a1_word_salt_mama",
      "a1_word_sugar_abuela", "a1_word_sugar_mama",
      "a1_tap_stove_abuela", "a1_tap_stove_mama",
    ):
      self.assertIn(cid, clips, cid)
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["style"], "A1 Gentle Slow.", cid)

    a1_rules = [r for r in self.rules if r["criteria"].get("level") == "a1"]
    touch_items = [ta["itemId"] for ta in self.rooms["family_house_kitchen"]["touchAreas"]]
    self.assertEqual(len(touch_items), 25)
    kitchen_items = touch_items + ["item_stove"]
    self.assertEqual(len(kitchen_items), 26)

    for iid in kitchen_items:
      slug = iid[5:]
      lemma = self.items_by_id[iid]["lemma"]
      for sp in ("abuela", "mama"):
        self.assertTrue(has_wave1_tap_or_word_for(slug, sp), f"{iid} missing wave-1 tap/word clip for {sp}")
        intros = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "intro"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        asks = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "prompt"
          and r["criteria"].get("promptKind") == "listening"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        cheers = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "speech_accepted"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        self.assertGreaterEqual(len(intros), 2, f"{iid} {sp} intros < 2")
        self.assertGreaterEqual(len(asks), 2, f"{iid} {sp} asks < 2")
        self.assertGreaterEqual(len(cheers), 1, f"{iid} {sp} cheers < 1")
        for r in intros + asks + cheers:
          check_batch3_rule_and_clip(r, sp)
          self.assertIn(
            fold_accents(lemma),
            fold_accents(r["template"]),
            f"{r['id']} template {r['template']!r} missing target lemma {lemma!r} ({iid})",
          )

    mama_greets = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_greet_abuela_\d+", r["id"])]
    abuela_greets = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_greet_\d+", r["id"])]
    self.assertGreaterEqual(len(mama_greets), 6)
    self.assertGreaterEqual(len(abuela_greets), 8)
    for r in mama_greets:
      check_batch3_rule_and_clip(r, "mama")
    for r in abuela_greets:
      check_batch3_rule_and_clip(r, "abuela")
    self.assertIn("¡Hola, Abuela! ¿Cómo estás?", {r["template"] for r in mama_greets})
    self.assertIn("¡Hola! Aquí cocinando arroz y habichuelas.", {r["template"] for r in abuela_greets})

    abuela_need_hungry = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_need_hungry_\d+", r["id"])]
    abuela_need_messy = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_need_messyHome_\d+", r["id"])]
    self.assertGreaterEqual(len(abuela_need_hungry), 3)
    self.assertGreaterEqual(len(abuela_need_messy), 3)
    for r in abuela_need_hungry:
      self.assertEqual(r["criteria"].get("event"), "need_cue", r["id"])
      self.assertEqual(r["criteria"].get("activeNeed"), "hungry", r["id"])
      self.assertFalse(re.search(r"\bsed\b", r["template"], re.I), f"Thirst leaked into hungry rule {r['id']}: {r['template']!r}")
      check_batch3_rule_and_clip(r, "abuela")
    for r in abuela_need_messy:
      self.assertEqual(r["criteria"].get("event"), "need_cue", r["id"])
      self.assertEqual(r["criteria"].get("activeNeed"), "messyHome", r["id"])
      check_batch3_rule_and_clip(r, "abuela")

    abuela_resolve_hungry = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_resolve_hungry_\d+", r["id"])]
    abuela_resolve_messy = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_resolve_messyHome_\d+", r["id"])]
    mama_resolve_hungry = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_resolve_hungry_\d+", r["id"])]
    mama_resolve_messy = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_resolve_messyHome_\d+", r["id"])]
    self.assertGreaterEqual(len(abuela_resolve_hungry), 3)
    self.assertGreaterEqual(len(abuela_resolve_messy), 3)
    self.assertGreaterEqual(len(mama_resolve_hungry), 2)
    self.assertGreaterEqual(len(mama_resolve_messy), 2)
    for r, sp in (
      [(r, "abuela") for r in abuela_resolve_hungry]
      + [(r, "mama") for r in mama_resolve_hungry]
    ):
      self.assertEqual(r["criteria"].get("event"), "resolve", r["id"])
      self.assertEqual(r["criteria"].get("activeNeed"), "hungry", r["id"])
      self.assertFalse(re.search(r"\bsed\b", r["template"], re.I), f"Thirst leaked into hungry rule {r['id']}: {r['template']!r}")
      check_batch3_rule_and_clip(r, sp)
    for r, sp in (
      [(r, "abuela") for r in abuela_resolve_messy]
      + [(r, "mama") for r in mama_resolve_messy]
    ):
      self.assertEqual(r["criteria"].get("event"), "resolve", r["id"])
      self.assertEqual(r["criteria"].get("activeNeed"), "messyHome", r["id"])
      check_batch3_rule_and_clip(r, sp)

    abuela_thirst_cues = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_thirst_cue_\d+", r["id"])]
    abuela_thirst_resolves = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_thirst_resolve_\d+", r["id"])]
    mama_thirst_cues = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_thirst_cue_\d+", r["id"])]
    mama_thirst_resolves = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_thirst_resolve_\d+", r["id"])]
    self.assertGreaterEqual(len(abuela_thirst_cues), 3)
    self.assertGreaterEqual(len(abuela_thirst_resolves), 3)
    self.assertGreaterEqual(len(mama_thirst_cues), 3)
    self.assertGreaterEqual(len(mama_thirst_resolves), 2)
    thirst_rules = (
      abuela_thirst_cues + abuela_thirst_resolves
      + mama_thirst_cues + mama_thirst_resolves
    )
    for r, sp in (
      [(r, "abuela") for r in abuela_thirst_cues + abuela_thirst_resolves]
      + [(r, "mama") for r in mama_thirst_cues + mama_thirst_resolves]
    ):
      self.assertEqual(r["criteria"].get("event"), "context_cue", r["id"])
      self.assertNotIn("activeNeed", r["criteria"], r["id"])
      self.assertEqual(r["criteria"].get("itemTags"), ["drink"], r["id"])
      self.assertEqual(r["criteria"].get("room"), "family_house_kitchen", r["id"])
      check_batch3_rule_and_clip(r, sp)

    abuela_contexts = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_context_\d+", r["id"])]
    mama_contexts = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_context_kitchen_\d+", r["id"])]
    self.assertGreaterEqual(len(abuela_contexts), 8)
    self.assertGreaterEqual(len(mama_contexts), 6)
    for r in abuela_contexts:
      check_batch3_rule_and_clip(r, "abuela")
    for r in mama_contexts:
      check_batch3_rule_and_clip(r, "mama")

    kitchen_phrases_joined = " \n ".join(
      r["template"].lower()
      for r in (
        mama_greets + abuela_greets
        + abuela_need_hungry + abuela_need_messy
        + abuela_resolve_hungry + abuela_resolve_messy
        + mama_resolve_hungry + mama_resolve_messy
        + thirst_rules
        + abuela_contexts + mama_contexts
      )
    )
    for phrase in ("gracias", "por favor", "qué rico", "buen provecho", "más agua", "hambre", "sed"):
      self.assertRegex(
        kitchen_phrases_joined,
        rf"\b{re.escape(phrase)}\b",
        f"Missing natural phrase {phrase!r} in Batch 3 kitchen pools",
      )

    abuela_cheers = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_cheer_\d+", r["id"])]
    abuela_retries = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_retry_\d+", r["id"])]
    abuela_pokes = [r for r in a1_rules if re.fullmatch(r"rule_a1_abuela_poke_\d+", r["id"])]
    self.assertGreaterEqual(len(abuela_cheers), 6)
    self.assertGreaterEqual(len(abuela_retries), 4)
    self.assertGreaterEqual(len(abuela_pokes), 4)
    for r in abuela_cheers + abuela_retries + abuela_pokes:
      check_batch3_rule_and_clip(r, "abuela")

    batch3_rules = self.rules[1068:1392]
    self.assertEqual(len(batch3_rules), 324)
    batch3_ids = {r["id"] for r in batch3_rules}
    for r in batch3_rules:
      sp = r["criteria"].get("speaker")
      self.assertIn(sp, ("abuela", "mama"), r["id"])
      check_batch3_rule_and_clip(r, sp)
      if r["criteria"].get("event") in ("need_cue", "resolve"):
        m = re.search(r"_(?:need|resolve)_(hungry|messyHome)_\d+$", r["id"])
        self.assertIsNotNone(m, f"Unexpected need_cue/resolve Batch 3 rule ID {r['id']}")
        self.assertEqual(r["criteria"].get("activeNeed"), m.group(1), r["id"])

    pool_seen: dict[tuple, set[str]] = {}
    for r in a1_rules:
      c = r["criteria"]
      key = (c.get("speaker"), c.get("event"), c.get("promptKind"), c.get("itemId"), c.get("timeBlock"), c.get("activeNeed"), c.get("targetRoom"))
      nt = norm_text(r["template"])
      seen = pool_seen.setdefault(key, set())
      if r["id"] in batch3_ids:
        self.assertNotIn(nt, seen, f"Duplicate normalized text in pool {key}: {r['id']} ({r['template']!r})")
      seen.add(nt)

  def test_batch4_bedroom_bathroom_and_family_house_room_cleanup(self) -> None:
    clips = self.audio["clips"]
    recorded = [cid for cid, c in clips.items() if "recordedVoice" in c]
    self.assertGreaterEqual(len(recorded), 860)
    self.assertEqual(self.audio["ttsCallsExecuted"], len(recorded))
    actual_spent = self.audio["costEstimate"]["amountSpentUsd"]
    self.assertGreaterEqual(actual_spent, 0.2962225)
    self.assertLessEqual(actual_spent, 1.00)
    w1_est = self.audio["costEstimate"]["waves"]["wave1_a1"]
    self.assertLessEqual(w1_est["allInWithAuditionsAndBufferUsd2026"], 0.95)

    pending_w1 = [
      c for c in clips.values()
      if c["metadata"].get("wave", 2) == 1 and "recordedVoice" not in c
    ]
    pending_tok = sum(c["metadata"]["tok"] for c in pending_w1)
    pending_out_tok = sum(c["metadata"]["dur"] * 25 for c in pending_w1)
    pending_w1_batch = (pending_tok / 1_000_000) * 0.25 + (pending_out_tok / 1_000_000) * 4.50
    cumulative_spend = actual_spent + pending_w1_batch * 1.25
    self.assertLessEqual(cumulative_spend, 0.95, f"Cumulative Wave 1 spend {cumulative_spend:.4f} > 0.95")

    def norm_text(t: str) -> str:
      return re.sub(r"[^\wáéíóúüñ]+", " ", t.lower()).strip()

    def fold_accents(t: str) -> str:
      return "".join(
        ch for ch in unicodedata.normalize("NFD", t.lower())
        if unicodedata.category(ch) != "Mn"
      )

    def has_wave1_tap_or_word_for(slug: str, speaker: str) -> bool:
      cands = (
        f"a1_tap_{slug}_{speaker}",
        f"a1_tap_{slug}",
        f"tap_{slug}_{speaker}",
        f"tap_{slug}",
        f"a1_word_{slug}_{speaker}",
        f"a1_word_{slug}",
      )
      return any(
        cid in clips
        and clips[cid]["speakerId"] == speaker
        and clips[cid]["metadata"].get("wave") == 1
        for cid in cands
      )

    def check_batch4_rule_and_clip(r: dict, expected_speaker: str) -> None:
      cid = r["clipId"]
      self.assertIn(cid, clips, r["id"])
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["style"], "A1 Gentle Slow.", cid)
      self.assertEqual(clip["speakerId"], expected_speaker, cid)
      self.assertEqual(r["template"], clip["text"], r["id"])
      max_words = 5 if expected_speaker == "mama" else 6
      words = len(clip["text"].split())
      self.assertTrue(1 <= words <= max_words, f"{cid} word count={words} (max {max_words}): {clip['text']!r}")

    a1_rules = [r for r in self.rules if r["criteria"].get("level") == "a1"]

    bedroom_items = [ta["itemId"] for ta in self.rooms["family_house_bedroom"]["touchAreas"]]
    self.assertEqual(len(bedroom_items), 9)
    for iid in bedroom_items:
      slug = iid[5:]
      lemma = self.items_by_id[iid]["lemma"]
      for sp in ("mama", "papa"):
        self.assertTrue(has_wave1_tap_or_word_for(slug, sp), f"{iid} missing wave-1 tap/word clip for {sp}")
        intros = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "intro"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        asks = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "prompt"
          and r["criteria"].get("promptKind") == "listening"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        cheers = [
          r for r in a1_rules
          if r["criteria"].get("speaker") == sp
          and r["criteria"].get("event") == "speech_accepted"
          and r["criteria"].get("itemId") == iid
          and re.search(r"_v\d+$", r["id"])
        ]
        self.assertGreaterEqual(len(intros), 3, f"{iid} {sp} intros < 3")
        self.assertGreaterEqual(len(asks), 3, f"{iid} {sp} asks < 3")
        self.assertGreaterEqual(len(cheers), 2, f"{iid} {sp} cheers < 2")
        for r in intros + asks + cheers:
          check_batch4_rule_and_clip(r, sp)
          self.assertIn(
            fold_accents(lemma),
            fold_accents(r["template"]),
            f"{r['id']} template {r['template']!r} missing target lemma {lemma!r} ({iid})",
          )

    bathroom_items = [ta["itemId"] for ta in self.rooms["family_house_bathroom"]["touchAreas"]]
    self.assertEqual(len(bathroom_items), 8)
    for iid in bathroom_items:
      slug = iid[5:]
      lemma = self.items_by_id[iid]["lemma"]
      self.assertTrue(has_wave1_tap_or_word_for(slug, "mama"), f"{iid} missing wave-1 tap/word clip for mama")
      intros = [
        r for r in a1_rules
        if r["criteria"].get("speaker") == "mama"
        and r["criteria"].get("event") == "intro"
        and r["criteria"].get("itemId") == iid
        and re.search(r"_v\d+$", r["id"])
      ]
      asks = [
        r for r in a1_rules
        if r["criteria"].get("speaker") == "mama"
        and r["criteria"].get("event") == "prompt"
        and r["criteria"].get("promptKind") == "listening"
        and r["criteria"].get("itemId") == iid
        and re.search(r"_v\d+$", r["id"])
      ]
      cheers = [
        r for r in a1_rules
        if r["criteria"].get("speaker") == "mama"
        and r["criteria"].get("event") == "speech_accepted"
        and r["criteria"].get("itemId") == iid
        and re.search(r"_v\d+$", r["id"])
      ]
      self.assertGreaterEqual(len(intros), 4, f"{iid} mama intros < 4")
      self.assertGreaterEqual(len(asks), 4, f"{iid} mama asks < 4")
      self.assertGreaterEqual(len(cheers), 3, f"{iid} mama cheers < 3")
      for r in intros + asks + cheers:
        check_batch4_rule_and_clip(r, "mama")
        self.assertIn(
          fold_accents(lemma),
          fold_accents(r["template"]),
          f"{r['id']} template {r['template']!r} missing target lemma {lemma!r} ({iid})",
        )

    bedroom_greets_mama = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_greet_bedroom_\d+", r["id"])]
    bedroom_greets_papa = [r for r in a1_rules if re.fullmatch(r"rule_a1_papa_greet_bedroom_\d+", r["id"])]
    mama_tired_cues = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_need_tired_bedroom_\d+", r["id"])]
    papa_tired_cues = [r for r in a1_rules if re.fullmatch(r"rule_a1_papa_need_tired_\d+", r["id"])]
    mama_tired_resolves = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_resolve_tired_\d+", r["id"])]
    papa_tired_resolves = [r for r in a1_rules if re.fullmatch(r"rule_a1_papa_resolve_tired_\d+", r["id"])]
    mama_bedtime = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_bedtime_bedroom_\d+", r["id"])]
    papa_bedtime = [r for r in a1_rules if re.fullmatch(r"rule_a1_papa_bedtime_\d+", r["id"])]
    mama_bedroom_ctx = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_context_bedroom_\d+", r["id"])]
    papa_bedroom_ctx = [r for r in a1_rules if re.fullmatch(r"rule_a1_papa_context_bedroom_\d+", r["id"])]

    self.assertEqual(len(bedroom_greets_mama), 4)
    self.assertEqual(len(bedroom_greets_papa), 4)
    self.assertEqual(len(mama_tired_cues), 4)
    self.assertEqual(len(papa_tired_cues), 4)
    self.assertEqual(len(mama_tired_resolves), 4)
    self.assertEqual(len(papa_tired_resolves), 4)
    self.assertEqual(len(mama_bedtime), 4)
    self.assertEqual(len(papa_bedtime), 6)
    self.assertEqual(len(mama_bedroom_ctx), 8)
    self.assertEqual(len(papa_bedroom_ctx), 8)

    for r in mama_tired_cues + papa_tired_cues:
      self.assertEqual(r["criteria"].get("event"), "need_cue", r["id"])
      self.assertEqual(r["criteria"].get("activeNeed"), "tired", r["id"])
    for r in mama_tired_resolves + papa_tired_resolves:
      self.assertEqual(r["criteria"].get("event"), "resolve", r["id"])
      self.assertEqual(r["criteria"].get("activeNeed"), "tired", r["id"])
    for r in mama_bedtime + papa_bedtime:
      self.assertEqual(r["criteria"].get("event"), "bedtime", r["id"])

    bedroom_pool_rules = (
      bedroom_greets_mama + bedroom_greets_papa
      + mama_tired_cues + papa_tired_cues
      + mama_tired_resolves + papa_tired_resolves
      + mama_bedtime + papa_bedtime
      + mama_bedroom_ctx + papa_bedroom_ctx
    )
    bedroom_joined = " \n ".join(r["template"].lower() for r in bedroom_pool_rules)
    for phrase in ("cama", "almohada", "ropa", "espejo", "dormir", "buenas noches", "sueño"):
      self.assertRegex(
        bedroom_joined,
        rf"\b{re.escape(phrase)}\b",
        f"Missing bedroom key phrase {phrase!r}",
      )

    bathroom_greets = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_greet_bathroom_\d+", r["id"])]
    bathroom_ctx = [r for r in a1_rules if re.fullmatch(r"rule_a1_mama_context_bathroom_\d+", r["id"])]
    self.assertEqual(len(bathroom_greets), 4)
    self.assertEqual(len(bathroom_ctx), 16)
    bathroom_joined = " \n ".join(r["template"].lower() for r in bathroom_greets + bathroom_ctx)
    for phrase in ("manos", "jabón", "dientes", "cepillo", "ducha", "toalla", "peinilla", "espejo"):
      self.assertRegex(
        bathroom_joined,
        rf"\b{re.escape(phrase)}\b",
        f"Missing bathroom key phrase {phrase!r}",
      )

    batch4_rules = [r for r in self.rules[1392:1684] if r.get("criteria", {}).get("event") != "quest"]
    self.assertEqual(len(batch4_rules), 292)
    batch4_ids = {r["id"] for r in batch4_rules}
    banned_pet_rx = re.compile(r"\b(?:mi amor|nen[ea]|mi vida|cariño|corazón|bebé)\b", re.I)
    for r in batch4_rules:
      sp = r["criteria"].get("speaker")
      self.assertIn(sp, ("mama", "papa"), r["id"])
      check_batch4_rule_and_clip(r, sp)
      self.assertIsNone(banned_pet_rx.search(r["template"]), f"Banned pet name in {r['id']}: {r['template']!r}")

    pool_seen: dict[tuple, set[str]] = {}
    for r in a1_rules:
      c = r["criteria"]
      key = (c.get("speaker"), c.get("event"), c.get("promptKind"), c.get("itemId"), c.get("timeBlock"), c.get("activeNeed"), c.get("targetRoom"))
      nt = norm_text(r["template"])
      seen = pool_seen.setdefault(key, set())
      if r["id"] in batch4_ids:
        self.assertNotIn(nt, seen, f"Duplicate normalized text in pool {key}: {r['id']} ({r['template']!r})")
      seen.add(nt)

    batch4_clip_ids = [r["clipId"] for r in batch4_rules]
    for iid in bedroom_items + bathroom_items:
      slug = iid[5:]
      for sp in ("mama", "papa"):
        cid = f"a1_tap_{slug}_{sp}"
        if cid in clips and cid not in batch4_clip_ids:
          batch4_clip_ids.append(cid)
    if "a1_abuela_poke_04" in clips and "a1_abuela_poke_04" not in batch4_clip_ids:
      batch4_clip_ids.append("a1_abuela_poke_04")
    seen_batch4_speaker_text: dict[tuple[str, str], str] = {}
    for cid in batch4_clip_ids:
      clip = clips[cid]
      speaker_text_key = (clip["speakerId"], norm_text(clip["text"]))
      self.assertNotIn(
        speaker_text_key,
        seen_batch4_speaker_text,
        f"Duplicate normalized text for speaker {clip['speakerId']}: "
        f"{cid} duplicates {seen_batch4_speaker_text.get(speaker_text_key)} ({clip['text']!r})",
      )
      seen_batch4_speaker_text[speaker_text_key] = cid

    world_manifest = json.loads(WORLD_MANIFEST_PATH.read_text(encoding="utf-8"))
    world_sprites = set(world_manifest["sprites"])
    fh_rooms = (
      "family_house_front",
      "family_house_living",
      "family_house_kitchen",
      "family_house_bedroom",
      "family_house_bathroom",
      "family_house_patio",
    )
    front_exit = next(d for d in self.rooms["family_house_front"]["doorways"] if d["id"] == "exit_to_town_map")
    self.assertEqual((front_exit["x"], front_exit["y"], front_exit["w"], front_exit["h"]), (76, 352, 64, 32))

    for rid in fh_rooms:
      rm = self.rooms[rid]
      size_w, size_h = rm["sizeW"], rm["sizeH"]
      for ta in rm["touchAreas"]:
        self.assertFalse(
          ta["w"] == 42 and ta["h"] == 24 and ta["x"] in {14, 62, 110, 158},
          f"{rid} {ta['id']} still uses 4-column grid rect",
        )
        self.assertIn(ta["itemId"], self.items_by_id, f"{rid} {ta['id']} unknown itemId")
        if "propId" in ta and ta["propId"] is not None:
          self.assertIn(ta["propId"], world_sprites, f"{rid} {ta['id']} unknown propId")

      for d in rm["doorways"]:
        dx, dy, dw, dh = d["x"], d["y"], d["w"], d["h"]
        direction = d["direction"]
        if direction in ("south", "exit"):
          self.assertEqual(dy + dh, size_h, f"{rid} {d['id']} does not sit at south edge")
          self.assertGreaterEqual(dy, 346, f"{rid} {d['id']} encroaches on floor")
        elif direction == "north":
          self.assertLessEqual(dy + dh, 180, f"{rid} {d['id']} encroaches on walkable floor")
        elif direction == "west":
          self.assertLessEqual(dx, 10, f"{rid} {d['id']} not at west edge")
          self.assertLessEqual(dx + dw, 32, f"{rid} {d['id']} encroaches on floor")
        elif direction == "east":
          self.assertGreaterEqual(dx, 172, f"{rid} {d['id']} not at east edge")
          self.assertLessEqual(dx + dw, size_w, f"{rid} {d['id']} exceeds sizeW")

        for spot_name in ("spawn", "mama_spot"):
          if spot_name in rm["spots"]:
            pt = rm["spots"][spot_name]
            inside = dx <= pt["x"] <= dx + dw and dy <= pt["y"] <= dy + dh
            self.assertFalse(inside, f"{rid}.spots.{spot_name} lies inside doorway {d['id']}")

  def test_porch_room1_quest_pack(self) -> None:
    clips = self.audio["clips"]
    quest_rules = [
      r for r in self.rules
      if r.get("criteria", {}).get("event") == "quest"
      and r.get("criteria", {}).get("room") == "family_house_front"
    ]
    self.assertEqual(len(quest_rules), 49)
    banned_pet_rx = re.compile(r"\b(?:mi amor|nen[ea]|mi vida|cariño|corazón|bebé)\b", re.I)

    proved_words: set[str] = set()
    plant_sizes: set[str] = set()
    for r in quest_rules:
      c = r["criteria"]
      self.assertEqual(c.get("event"), "quest", r["id"])
      self.assertEqual(c.get("room"), "family_house_front", r["id"])
      self.assertEqual(c.get("building"), "family_house", r["id"])
      self.assertEqual(c.get("level"), "a1", r["id"])
      self.assertTrue(isinstance(c.get("quest"), str) and bool(c["quest"].strip()), r["id"])
      self.assertTrue(isinstance(c.get("beat"), str) and bool(c["beat"].strip()), r["id"])
      sp = c.get("speaker")
      self.assertIn(sp, ("mama", "abuela"), r["id"])
      pw = c.get("provesWords")
      self.assertIsInstance(pw, list, r["id"])
      for iid in pw:
        self.assertIn(iid, self.items_by_id, f"{r['id']} unknown provesWords item {iid!r}")
        proved_words.add(iid)
      if c.get("quest") == "thirsty_plants" and "plantSize" in c:
        plant_sizes.add(c["plantSize"])

      cid = r.get("clipId")
      self.assertIn(cid, clips, r["id"])
      self.assertFalse(
        cid in {"a1_asr_abuela", "a1_asr_mama"} or cid.startswith("a1_mama_asr_"),
        f"{r['id']} must not use ASR failure clip {cid}",
      )
      clip = clips[cid]
      self.assertEqual(clip["metadata"].get("wave"), 1, f"{r['id']} clip {cid} not wave 1")
      self.assertTrue(bool(clip.get("recordedVoice")), f"{r['id']} clip {cid} missing recordedVoice")
      self.assertEqual(clip["speakerId"], sp, f"{r['id']} speaker mismatch")
      self.assertEqual(r["template"], clip["text"], f"{r['id']} template mismatch")
      mp3_path = PACK_DIR / clip["path"]
      self.assertTrue(mp3_path.is_file(), f"{r['id']} missing audio file {mp3_path}")
      self.assertIsNone(banned_pet_rx.search(r["template"]), f"Banned pet name in {r['id']}: {r['template']!r}")

    rules_by_id = {r["id"]: r for r in self.rules}
    expected_porch_rule_clips = {
      "rule_quest_fh_front_call_abuela_knock_unheard": ("a1_abuela_context_02", "¡Qué rico huele la comida!"),
      "rule_quest_fh_front_mama_juice_prank_catch_reclaim": ("a1_mama_ask_juice_v2", "¿Me das el jugo?"),
      "rule_quest_fh_front_mama_juice_prank_spots_moustache": ("a1_mama_repeat_tap_01", "¡Te gustó mucho!"),
      "rule_quest_fh_front_shutter_prank_first_slam_abuela": ("a1_word_verb_wait", "espera"),
      "rule_quest_fh_front_shutter_prank_first_slam_mama": ("a1_mama_poke_16", "Con calma, sin prisa."),
      "rule_quest_fh_front_idle_beckon": ("a1_mama_come_12", "Por aquí, ven."),
    }
    def norm_words(raw: str) -> list[str]:
      stripped = re.sub(r"[¿¡?!.,;:\"'()«»…—–-]+", " ", raw.lower()).strip()
      return stripped.split() if stripped else []

    def contains_word_seq(haystack: list[str], needle: list[str]) -> bool:
      if not needle or len(needle) > len(haystack):
        return False
      return any(
        haystack[i : i + len(needle)] == needle
        for i in range(len(haystack) - len(needle) + 1)
      )

    for rule_id, (exp_clip, exp_template) in expected_porch_rule_clips.items():
      self.assertIn(rule_id, rules_by_id, f"Missing rule {rule_id}")
      rule = rules_by_id[rule_id]
      self.assertEqual(rule.get("clipId"), exp_clip, rule_id)
      self.assertEqual(rule.get("template"), exp_template, rule_id)
      template_words = norm_words(rule["template"])
      for word_id in rule["criteria"]["provesWords"]:
        item = self.items_by_id[word_id]
        candidates = [item["lemma"]] + list(item.get("synonyms", [])) + [
          v for k, v in item.get("forms", {}).items() if k not in ("gender", "article", "clipId")
        ]
        self.assertTrue(
          any(contains_word_seq(template_words, norm_words(cand)) for cand in candidates),
          f"{rule_id} provesWords {word_id!r} does not appear in template {rule['template']!r}",
        )

    self.assertEqual(rules_by_id["rule_a1_mama_intro_table_v1"]["template"], "¡Mira! La mesa.")
    self.assertEqual(rules_by_id["rule_a1_mama_intro_table_v2"]["template"], "Aquí está la mesa.")

    expected_porch_words = {
      "verb_knock", "item_house", "item_door", "item_grandmother", "item_grandparent",
      "phrase_hello", "adv_yes", "adv_no", "verb_open", "verb_close", "item_window",
      "adj_big", "adj_small", "phrase_goodbye", "item_juice", "item_water",
      "item_drinking_glass", "item_chair", "verb_drink_take", "phrase_thank_you",
      "phrase_youre_welcome", "phrase_please", "verb_want_1sg", "phrase_how_are_you",
      "adv_well", "verb_sit_down",
    }
    self.assertTrue(
      expected_porch_words <= proved_words,
      f"Missing Porch words in provesWords: {sorted(expected_porch_words - proved_words)}",
    )
    self.assertEqual(plant_sizes, {"grande", "pequeña"})

    expected_quest_signs = {
      "quest_fh_front_call_abuela": "Llama a Abuela.",
      "quest_fh_front_thirsty": "Todos tienen sed.",
      "quest_fh_front_plants": "Las matas tienen sed.",
      "quest_fh_front_juice_prank": "Tómate el jugo de Mamá.",
      "quest_fh_front_shutter_prank": "Cierra la ventana. ¡Adiós, Abuela!",
      "quest_fh_front_enter": "Entra a la casa.",
    }
    for key, text in expected_quest_signs.items():
      self.assertEqual(self.signs.get(key), text, f"Sign mismatch for {key}")

    expected_held_signs = {
      "town_held_drink": "Tomar",
      "town_held_put_down": "Soltar",
    }
    for key, text in expected_held_signs.items():
      self.assertEqual(self.signs.get(key), text, f"Sign mismatch for {key}")

    def fold_accents(t: str) -> str:
      return "".join(
        ch for ch in unicodedata.normalize("NFD", t.lower())
        if unicodedata.category(ch) != "Mn"
      )

    exact_idx: dict[str, dict] = {}
    folded_idx: dict[str, dict] = {}
    for item in self.items:
      keys = [item["lemma"]] + [
        v for k, v in item.get("forms", {}).items() if k not in ("gender", "article", "clipId")
      ] + item.get("synonyms", [])
      for raw_key in keys:
        ex = raw_key.strip().lower()
        if ex and ex not in exact_idx:
          exact_idx[ex] = item
        fl = fold_accents(raw_key.strip())
        if fl and fl not in folded_idx:
          folded_idx[fl] = item

    def resolve_word(word: str) -> dict | None:
      ex = word.strip().lower()
      return exact_idx.get(ex) or folded_idx.get(fold_accents(ex))

    expected_resolutions = {
      "llama": "verb_call",
      "abuela": "item_grandmother",
      "todos": "pron_everyone",
      "tienen": "verb_have_3sg",
      "sed": "item_thirst",
      "matas": "item_plant",
      "tómate": "verb_drink_take",
      "tomate": "item_tomato",
      "jugo": "item_juice",
      "mamá": "item_mom",
      "cierra": "verb_close",
      "ventana": "item_window",
      "adiós": "phrase_goodbye",
      "entra": "verb_enter",
      "casa": "item_house",
      "siéntate": "verb_sit_down",
      "grande": "adj_big",
      "pequeña": "adj_small",
      "pequeñas": "adj_small",
    }
    for word, expected_id in expected_resolutions.items():
      resolved = resolve_word(word)
      self.assertIsNotNone(resolved, f"Word {word!r} failed to resolve")
      self.assertEqual(resolved["id"], expected_id, f"Word {word!r} resolved to {resolved['id']}, expected {expected_id}")
      self.assertTrue(bool(resolved.get("meaning", "").strip()), f"{resolved['id']} missing meaning")

    self.assertEqual(self.items_by_id["item_grandmother"]["meaning"], "grandmother")
    self.assertNotIn("abuela", self.items_by_id["item_grandparent"].get("synonyms", []))
    front_room = self.rooms["family_house_front"]
    front_tas_by_id = {ta["id"]: ta for ta in front_room["touchAreas"]}
    self.assertNotIn("ta_fh_front_grandparent", front_tas_by_id)
    front_item_ids = {ta["itemId"] for ta in front_room["touchAreas"]}
    self.assertNotIn("item_grandparent", front_item_ids)
    for chair_ta_id in ("ta_fh_front_chair", "ta_fh_front_chair_2"):
      self.assertIn(chair_ta_id, front_tas_by_id, f"Missing {chair_ta_id} in family_house_front")
      self.assertEqual(front_tas_by_id[chair_ta_id]["itemId"], "item_chair", chair_ta_id)

    front_poly = front_room["walkablePolygon"]
    self.assertGreaterEqual(min(pt["y"] for pt in front_poly), 203)
    self.assertGreaterEqual(min(pt["x"] for pt in front_poly), 36)
    self.assertLessEqual(max(pt["x"] for pt in front_poly), 180)
    self.assertFalse(_point_in_polygon(40, 360, front_poly))
    self.assertFalse(_point_in_polygon(176, 360, front_poly))
    self.assertTrue(_point_in_polygon(108, 362, front_poly))
    abuela = next((n for n in self.npcs if n["id"] == "abuela"), None)
    self.assertIsNotNone(abuela)
    self.assertEqual(abuela["level"], "a1")
    self.assertEqual(abuela["homeBuildingId"], "family_house")
    call_abuela_rules = [r for r in quest_rules if r["criteria"].get("quest") == "call_abuela"]
    self.assertTrue(any(r["criteria"].get("speaker") == "abuela" for r in call_abuela_rules))
    call_abuela_proved = {w for r in call_abuela_rules for w in r["criteria"].get("provesWords", [])}
    self.assertTrue({"item_grandparent", "item_grandmother"} <= call_abuela_proved)

  def test_items_have_meanings(self) -> None:
    for item in self.items:
      m = item.get("meaning")
      self.assertTrue(
        isinstance(m, str) and m == m.strip() and len(m) > 0,
        f"{item['id']} missing valid non-empty trimmed meaning: {m!r}",
      )

  def test_item_clip_ids_are_recorded_on_disk_and_no_recorded_tap_unwired(self) -> None:
    clips = self.audio["clips"]

    def assert_recorded_clip(cid: str, context: str) -> None:
      self.assertIn(cid, clips, f"{context} clip {cid!r} missing from audio_manifest.json")
      clip = clips[cid]
      voice = clip.get("recordedVoice")
      self.assertTrue(
        isinstance(voice, str) and bool(voice.strip()),
        f"{context} clip {cid!r} missing non-empty recordedVoice",
      )
      mp3_path = PACK_DIR / clip["path"]
      self.assertTrue(mp3_path.is_file(), f"{context} clip {cid!r} missing file {mp3_path}")
      self.assertGreater(mp3_path.stat().st_size, 0, f"{context} clip {cid!r} empty file {mp3_path}")

    for item in self.items:
      cid = item.get("forms", {}).get("clipId")
      if isinstance(cid, str) and cid.strip():
        assert_recorded_clip(cid, item["id"])

    self.assertEqual(self.items_by_id["item_sofa"]["forms"]["clipId"], "a1_tap_sofa_mama")
    self.assertEqual(self.items_by_id["item_stove"]["forms"]["clipId"], "a1_tap_stove_abuela")

    expected_porch_staged_items = {
      "item_mailbox": ("buzón", "mailbox", "buzones", "m", "el"),
      "item_umbrella": ("paraguas", "umbrella", "paraguas", "m", "el"),
    }
    for iid, (lemma, meaning, plural, gender, article) in expected_porch_staged_items.items():
      item = self.items_by_id.get(iid)
      self.assertIsNotNone(item, f"Missing staged Porch item {iid}")
      self.assertEqual(item["level"], "a1", iid)
      self.assertEqual(item["lemma"], lemma, iid)
      self.assertEqual(item["meaning"], meaning, iid)
      forms = item.get("forms", {})
      self.assertEqual(forms.get("plural"), plural, iid)
      self.assertEqual(forms.get("gender"), gender, iid)
      self.assertEqual(forms.get("article"), article, iid)

    expected_a1_porch_wired = {
      "item_plant": "a1_tap_plant",
      "item_mailbox": "a1_tap_mailbox",
      "item_umbrella": "a1_tap_umbrella",
    }
    for iid, expected_cid in expected_a1_porch_wired.items():
      item = self.items_by_id.get(iid)
      self.assertIsNotNone(item, f"Missing A1 Porch item {iid}")
      self.assertEqual(item.get("forms", {}).get("clipId"), expected_cid, iid)
      tags = set(item.get("tags", []))
      self.assertTrue({"countable", "stage:a1_1"} <= tags, f"{iid} missing countable/stage:a1_1 tags: {tags}")
      self.assertNotIn("quest_lookup", tags, f"{iid} still has temporary quest_lookup tag")

    self.assertEqual(self.items_by_id["item_dress"].get("forms", {}).get("clipId"), "tap_dress")
    self.assertEqual(self.items_by_id["item_glasses"].get("forms", {}).get("clipId"), "tap_glasses")

    expected_porch_tap_clips = {
      "a1_tap_plant": "la mata",
      "a1_tap_mailbox": "el buzón",
      "a1_tap_umbrella": "el paraguas",
      "tap_dress": "el traje",
      "tap_glasses": "los espejuelos",
    }
    for cid, expected_text in expected_porch_tap_clips.items():
      clip = clips.get(cid)
      self.assertIsNotNone(clip, f"Missing Wave 1 Porch tap clip {cid}")
      self.assertEqual(clip.get("recordedVoice"), "voice_thlgpp3y3u7y", cid)
      self.assertEqual(clip["speakerId"], "mama", cid)
      self.assertEqual(clip["voiceId"], "mama__es-PR", cid)
      self.assertEqual(clip["style"], "A1 Gentle Slow.", cid)
      self.assertEqual(clip["text"], expected_text, cid)
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      assert_recorded_clip(cid, "porch_tap")

    family_house_rooms = (
      "family_house_front",
      "family_house_living",
      "family_house_kitchen",
      "family_house_bedroom",
      "family_house_bathroom",
      "family_house_patio",
    )
    for room_id in family_house_rooms:
      for ta in self.rooms[room_id]["touchAreas"]:
        item = self.items_by_id[ta["itemId"]]
        cid = item.get("forms", {}).get("clipId", "")
        self.assertTrue(
          isinstance(cid, str) and bool(cid.strip()),
          f"{room_id}.{ta['id']} -> {item['id']} missing non-empty forms.clipId",
        )
        assert_recorded_clip(cid, f"{room_id}.{ta['id']} ({item['id']})")

    recorded_on_disk = {
      cid
      for cid, clip in clips.items()
      if isinstance(clip.get("recordedVoice"), str)
      and clip["recordedVoice"].strip()
      and (PACK_DIR / clip["path"]).is_file()
      and (PACK_DIR / clip["path"]).stat().st_size > 0
    }
    unwired_recorded: list[tuple[str, str]] = []
    for item in self.items:
      if "quest_lookup" in item.get("tags", []):
        continue
      cid = item.get("forms", {}).get("clipId", "")
      if isinstance(cid, str) and cid.strip():
        continue
      stem = item["id"][5:] if item["id"].startswith("item_") else item["id"]
      base_ids = (f"tap_{stem}", f"a1_tap_{stem}")
      for rec_cid in recorded_on_disk:
        speaker = clips[rec_cid]["speakerId"]
        if rec_cid in base_ids or rec_cid in (f"tap_{stem}_{speaker}", f"a1_tap_{stem}_{speaker}"):
          unwired_recorded.append((item["id"], rec_cid))
    self.assertEqual(
      unwired_recorded,
      [],
      f"Items lacking forms.clipId have recorded on-disk tap clips: {unwired_recorded}",
    )

  def test_house_v3_staged_clips_and_rules(self) -> None:
    clips = self.audio["clips"]
    w1_entries = [(cid, c) for cid, c in clips.items() if c["metadata"].get("wave", 2) == 1]
    recorded = [(cid, c) for cid, c in w1_entries if "recordedVoice" in c]
    unrecorded = [(cid, c) for cid, c in w1_entries if "recordedVoice" not in c]
    v3_clips = [(cid, c) for cid, c in clips.items() if cid.startswith("a1_house_v3_")]

    self.assertEqual(len(w1_entries), 2419)
    self.assertGreaterEqual(len(recorded), 2344)
    self.assertEqual(len(recorded) + len(unrecorded), 2419)
    self.assertEqual(len(v3_clips), 187)
    self.assertEqual(self.audio["ttsCallsExecuted"], len(recorded))
    spent = self.audio["costEstimate"]["amountSpentUsd"]
    self.assertGreaterEqual(spent, 0.8641795)
    self.assertLessEqual(spent, WAVE1_SPEND_CAP_USD)
    self.assertEqual(self.audio["costEstimate"]["waves"]["wave1_a1"]["amountSpentUsd"], spent)
    self.assertLessEqual(self.audio["costEstimate"]["waves"]["wave1_a1"]["allInWithAuditionsAndBufferUsd2026"], 0.95)

    expected_v3_voices = {
      "mama": "voice_thlgpp3y3u7y",
      "abuela": "voice_470806xpb2y3",
      "papa": "Algieba",
      "hermana": "Leda",
    }
    speaker_counts: dict[str, int] = {}
    elder_rx = re.compile(r"(?:70-year-old|elder\s+grandmother)", re.I)
    contrast_rx = re.compile(r"(?:deeper|lower-pitched|weathered|raspy\s+elder\s+alto)", re.I)
    syllable_dir_rx = re.compile(r"(?:syllable|slowly)", re.I)
    banned_pet_rx = re.compile(r"\b(?:mi amor|nen[ea]|mi vida|cariño|corazón|bebé)\b", re.I)

    syllable_clips = 0
    for cid, clip in v3_clips:
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["metadata"].get("cat"), "a1_house_v3", cid)
      self.assertEqual(clip["path"], f"audio/es-PR/{cid}.mp3", cid)
      sp = clip["speakerId"]
      self.assertIn(sp, expected_v3_voices, cid)
      self.assertEqual(
        clip.get("recordedVoice"),
        expected_v3_voices[sp],
        f"{cid} recordedVoice mismatch for {sp}: {clip.get('recordedVoice')!r}",
      )
      mp3_path = PACK_DIR / clip["path"]
      self.assertTrue(
        mp3_path.is_file() and mp3_path.stat().st_size > 0,
        f"{cid} missing non-empty mp3 at {mp3_path}",
      )
      self.assertEqual(clip["voiceId"], f"{sp}__es-PR", cid)
      speaker_counts[sp] = speaker_counts.get(sp, 0) + 1

      text = clip["text"]
      self.assertNotIn("{", text, cid)
      self.assertNotIn("}", text, cid)
      self.assertIsNone(banned_pet_rx.search(text), f"{cid} has banned pet name: {text!r}")

      style = clip["style"]
      self.assertTrue(style.startswith("A1 Gentle Slow. "), f"{cid} must start with 'A1 Gentle Slow. '")
      self.assertNotEqual(style.strip(), "A1 Gentle Slow.", cid)
      after_prefix = style[len("A1 Gentle Slow. "):].strip()
      self.assertGreaterEqual(len(after_prefix), 45, f"{cid} style direction too short: {style!r}")

      if sp == "abuela":
        self.assertRegex(style, elder_rx, f"{cid} abuela style missing elder cue")
        self.assertRegex(style, contrast_rx, f"{cid} abuela style missing vocal contrast cue")
      if "—" in text:
        syllable_clips += 1
        self.assertRegex(style, syllable_dir_rx, f"{cid} slow syllable clip missing syllable direction")

    self.assertEqual(speaker_counts, {"mama": 106, "abuela": 50, "papa": 15, "hermana": 16})
    self.assertEqual(syllable_clips, 14)

    punct_rx = re.compile(r"[¿¡?!.,;:\"'()«»…—–-]")
    norm_seen: dict[tuple[str, str], list[str]] = {}
    for cid, clip in unrecorded:
      norm = punct_rx.sub("", INLINE_TAG_RX.sub("", clip["text"]))
      norm = WHITESPACE_RX.sub(" ", norm).strip().lower()
      norm_seen.setdefault((clip["speakerId"], norm), []).append(cid)
    self.assertEqual({k: v for k, v in norm_seen.items() if len(v) > 1}, {})

    legacy_front_rules = [
      r for r in self.rules
      if r.get("criteria", {}).get("event") == "quest"
      and r.get("criteria", {}).get("room") == "family_house_front"
    ]
    self.assertEqual(len(legacy_front_rules), 49)

    v3_rules = [
      r for r in self.rules
      if r.get("criteria", {}).get("quest") == "house_v3"
    ]
    self.assertEqual(len(v3_rules), 200)

    seen_rule_ids: set[str] = set()
    quests_covered: set[str] = set()
    rule_speakers: set[str] = set()
    boy_rules: list[dict] = []
    girl_rules: list[dict] = []
    for r in v3_rules:
      rid = r["id"]
      self.assertTrue(rid.startswith("rule_quest_house_v3_"), rid)
      self.assertNotIn(rid, seen_rule_ids, f"Duplicate V3 rule {rid}")
      seen_rule_ids.add(rid)
      crit = r["criteria"]
      self.assertEqual(crit.get("event"), "quest", rid)
      self.assertEqual(crit.get("level"), "a1", rid)
      self.assertEqual(crit.get("building"), "family_house", rid)
      self.assertEqual(crit.get("quest"), "house_v3", rid)
      self.assertEqual(crit.get("room"), "family_house_v3", rid)
      beat = crit.get("beat", "")
      self.assertRegex(beat, r"^q(?:0\d|1[0-5])_", rid)
      quests_covered.add(beat[:3])
      sp = crit.get("speaker")
      self.assertIn(sp, {"mama", "abuela", "papa", "hermana"}, rid)
      rule_speakers.add(sp)

      cid = r.get("clipId")
      self.assertIn(cid, clips, rid)
      self.assertTrue(cid.startswith("a1_house_v3_"), rid)
      self.assertEqual(r["template"], clips[cid]["text"], rid)
      self.assertNotIn("{", r["template"], rid)
      self.assertNotIn("}", r["template"], rid)
      self.assertIsNone(banned_pet_rx.search(r["template"]), rid)

      lg = crit.get("learnerGender")
      if lg == "boy":
        self.assertTrue(cid.endswith("_boy"), rid)
        boy_rules.append(r)
      elif lg == "girl":
        self.assertTrue(cid.endswith("_girl"), rid)
        girl_rules.append(r)
      else:
        self.assertIsNone(lg, rid)
        self.assertFalse(cid.endswith(("_boy", "_girl")), rid)

    self.assertEqual(quests_covered, {f"q{i:02d}" for i in range(16)})
    self.assertEqual(rule_speakers, {"mama", "abuela", "papa", "hermana"})
    self.assertEqual(len(boy_rules), 15)
    self.assertEqual(len(girl_rules), 15)
    self.assertEqual(len({r["clipId"] for r in boy_rules}), 14)
    self.assertEqual(len({r["clipId"] for r in girl_rules}), 14)
    self.assertEqual(
      {r["id"][:-4] for r in boy_rules},
      {r["id"][:-5] for r in girl_rules},
    )

  def test_house_v4_staged_clips_and_rules(self) -> None:
    clips = self.audio["clips"]
    v4_clips = [(cid, c) for cid, c in clips.items() if cid.startswith("a1_house_v4_")]
    self.assertEqual(len(v4_clips), 75)

    expected_v4_voices = {
      "mama": "voice_thlgpp3y3u7y",
      "abuela": "voice_470806xpb2y3",
      "papa": "Algieba",
      "hermana": "Leda",
    }
    speaker_counts: dict[str, int] = {}
    elder_rx = re.compile(r"(?:70-year-old|elder\s+grandmother)", re.I)
    contrast_rx = re.compile(r"(?:deeper|lower-pitched|weathered|raspy\s+elder\s+alto)", re.I)
    banned_pet_rx = re.compile(r"\b(?:mi amor|nen[ea]|mi vida|cariño|corazón|bebé)\b", re.I)

    for cid, clip in v4_clips:
      self.assertEqual(clip["metadata"].get("wave"), 1, cid)
      self.assertEqual(clip["metadata"].get("cat"), "a1_house_v4", cid)
      self.assertEqual(clip["path"], f"audio/es-PR/{cid}.mp3", cid)
      sp = clip["speakerId"]
      self.assertIn(sp, expected_v4_voices, cid)
      self.assertEqual(clip["voiceId"], f"{sp}__es-PR", cid)
      speaker_counts[sp] = speaker_counts.get(sp, 0) + 1

      if "recordedVoice" in clip:
        self.assertEqual(
          clip["recordedVoice"],
          expected_v4_voices[sp],
          f"{cid} recordedVoice mismatch for {sp}: {clip['recordedVoice']!r}",
        )
        mp3_path = PACK_DIR / clip["path"]
        self.assertTrue(
          mp3_path.is_file() and mp3_path.stat().st_size > 0,
          f"{cid} missing non-empty mp3 at {mp3_path}",
        )

      text = clip["text"]
      self.assertNotIn("{", text, cid)
      self.assertNotIn("}", text, cid)
      self.assertIsNone(banned_pet_rx.search(text), f"{cid} has banned pet name: {text!r}")

      style = clip["style"]
      self.assertTrue(style.startswith("A1 Gentle Slow. "), f"{cid} must start with 'A1 Gentle Slow. '")
      after_prefix = style[len("A1 Gentle Slow. "):].strip()
      self.assertGreaterEqual(len(after_prefix), 45, f"{cid} style direction too short: {style!r}")
      if sp == "abuela":
        self.assertRegex(style, elder_rx, f"{cid} abuela style missing elder cue")
        self.assertRegex(style, contrast_rx, f"{cid} abuela style missing vocal contrast cue")

    self.assertEqual(speaker_counts, {"mama": 42, "abuela": 19, "papa": 6, "hermana": 8})

    v4_rules = [
      r for r in self.rules
      if r.get("criteria", {}).get("quest") == "house_v4"
    ]
    self.assertEqual(len(v4_rules), 252)

    seen_rule_ids: set[str] = set()
    quests_covered: set[str] = set()
    rule_speakers: set[str] = set()
    boy_rules: list[dict] = []
    girl_rules: list[dict] = []
    referenced_v4_cids: set[str] = set()
    for r in v4_rules:
      rid = r["id"]
      self.assertTrue(rid.startswith("rule_quest_house_v4_"), rid)
      self.assertNotIn(rid, seen_rule_ids, f"Duplicate V4 rule {rid}")
      seen_rule_ids.add(rid)
      crit = r["criteria"]
      self.assertEqual(crit.get("event"), "quest", rid)
      self.assertEqual(crit.get("level"), "a1", rid)
      self.assertEqual(crit.get("building"), "family_house", rid)
      self.assertEqual(crit.get("quest"), "house_v4", rid)
      self.assertEqual(crit.get("room"), "family_house_v4", rid)
      beat = crit.get("beat", "")
      self.assertRegex(beat, r"^q(?:0\d|1[0-5])_", rid)
      quests_covered.add(beat[:3])
      sp = crit.get("speaker")
      self.assertIn(sp, expected_v4_voices, rid)
      rule_speakers.add(sp)

      cid = r.get("clipId")
      self.assertIn(cid, clips, rid)
      self.assertEqual(clips[cid]["metadata"].get("wave"), 1, rid)
      if cid.startswith("a1_house_v4_"):
        referenced_v4_cids.add(cid)
      self.assertEqual(r["template"], clips[cid]["text"], rid)
      self.assertNotIn("{", r["template"], rid)
      self.assertNotIn("}", r["template"], rid)
      self.assertIsNone(banned_pet_rx.search(r["template"]), rid)

      lg = crit.get("learnerGender")
      if lg == "boy":
        self.assertTrue(cid.endswith("_boy"), rid)
        boy_rules.append(r)
      elif lg == "girl":
        self.assertTrue(cid.endswith("_girl"), rid)
        girl_rules.append(r)
      else:
        self.assertIsNone(lg, rid)
        self.assertFalse(cid.endswith(("_boy", "_girl")), rid)

    self.assertEqual(referenced_v4_cids, {cid for cid, _ in v4_clips})
    self.assertEqual(quests_covered, {f"q{i:02d}" for i in range(16)})
    self.assertEqual(rule_speakers, {"mama", "abuela", "papa", "hermana"})
    self.assertEqual(len(boy_rules), 14)
    self.assertEqual(len(girl_rules), 14)
    self.assertEqual(len({r["clipId"] for r in boy_rules}), 13)
    self.assertEqual(len({r["clipId"] for r in girl_rules}), 13)
    self.assertEqual(
      {r["id"][:-4] for r in boy_rules},
      {r["id"][:-5] for r in girl_rules},
    )

  def test_v3_house_loop_pack_polish(self) -> None:
    for iid in ("item_water", "item_juice"):
      tags = self.items_by_id[iid].get("tags", [])
      self.assertIn("stage:a1_1", tags, iid)
      self.assertNotIn("stage:a1_4", tags, iid)

    v3_porch_words = (
      "phrase_hello",
      "verb_knock",
      "item_door",
      "item_window",
      "item_grandmother",
      "phrase_how_are_you",
      "adv_well",
      "verb_open",
      "item_water",
      "item_drinking_glass",
      "phrase_youre_welcome",
      "item_juice",
      "verb_want_1sg",
      "adj_big",
      "adj_small",
      "verb_drink_take",
      "phrase_please",
      "phrase_thank_you",
      "verb_close",
      "phrase_goodbye",
      "item_house",
      "adv_yes",
      "adv_no",
      "item_chair",
      "verb_sit_down",
    )
    self.assertEqual(len(v3_porch_words), 25)
    for wid in v3_porch_words:
      self.assertIn("stage:a1_1", self.items_by_id[wid].get("tags", []), wid)

    npcs_by_id = {n["id"]: n for n in self.npcs}
    self.assertEqual(npcs_by_id["mama"]["name"], "Mami (Elena)")
    self.assertEqual(npcs_by_id["mama"]["voiceId"], "mama__es-PR")
    self.assertEqual(npcs_by_id["papa"]["name"], "Papi (Carlos)")
    self.assertEqual(npcs_by_id["papa"]["voiceId"], "papa__es-PR")
    self.assertEqual(npcs_by_id["hermana"]["name"], "Sofía (Hermana)")
    self.assertEqual(npcs_by_id["hermana"]["voiceId"], "hermana__es-PR")

    front = self.rooms["family_house_front"]
    front_spots = front["spots"]
    front_poly = front["walkablePolygon"]
    self.assertEqual(front_spots["spawn"], {"x": 108, "y": 332})
    self.assertEqual(front_spots["mama_spot"], {"x": 68, "y": 326})
    self.assertEqual(front_spots["balcony_chair"], {"x": 54, "y": 250})

    abuela_spots = ("abuela_window_a1", "abuela_door_a2", "abuela_planter_a3")
    mama_right_spots = ("mama_steps_m0", "mama_door_m1", "mama_table_m2")
    all_v3_spots = (*abuela_spots, *mama_right_spots, "mama_window_mw")
    for k in all_v3_spots:
      self.assertIn(k, front_spots, f"missing family_house_front spot {k}")
    for k, pt in front_spots.items():
      self.assertTrue(
        _point_in_polygon(pt["x"], pt["y"], front_poly),
        f"family_house_front.spots.{k} ({pt['x']}, {pt['y']}) outside walkablePolygon",
      )
    for k in abuela_spots:
      self.assertLess(front_spots[k]["x"], 88, f"{k} must be left of door (x < 88)")
    for k in mama_right_spots:
      self.assertGreater(front_spots[k]["x"], 128, f"{k} must be right of door (x > 128)")

    for k in all_v3_spots:
      pt = front_spots[k]
      for ta in front["touchAreas"]:
        inside_ta = (
          ta["x"] <= pt["x"] <= ta["x"] + ta["w"]
          and ta["y"] <= pt["y"] <= ta["y"] + ta["h"]
        )
        self.assertFalse(
          inside_ta,
          f"family_house_front spot {k} ({pt['x']}, {pt['y']}) overlaps touchArea {ta['id']}",
        )

    def to_world(pt: dict) -> tuple[float, float]:
      min_lx, max_lx = 20.0, 196.0
      min_ly, max_ly = 196.0, 372.0
      min_wx, max_wx = -3.0, 3.0
      min_wy, max_wy = -2.6, 2.6
      wx = min_wx + (pt["x"] - min_lx) / (max_lx - min_lx) * (max_wx - min_wx)
      wy = min_wy + (pt["y"] - min_ly) / (max_ly - min_ly) * (max_wy - min_wy)
      return wx, wy

    # mama_window_mw is used exclusively while shutters hide Abuela (per V3 Section 3),
    # which is why simultaneous Abuela-vs-Mami >= 2.2m checks compare abuela_spots against mama_right_spots.
    for ak in abuela_spots:
      ax, ay = to_world(front_spots[ak])
      for mk in mama_right_spots:
        mx, my = to_world(front_spots[mk])
        dist = math.hypot(ax - mx, ay - my)
        self.assertGreaterEqual(dist, 2.2, f"{ak} vs {mk} too close: {dist:.3f}m < 2.2m")

    living = self.rooms["family_house_living"]
    living_spots = living["spots"]
    living_poly = living["walkablePolygon"]
    papa_pt = living_spots["papa"]
    self.assertEqual(papa_pt, {"x": 144, "y": 268})
    self.assertLessEqual(papa_pt["x"], 158)
    self.assertTrue(
      _point_in_polygon(papa_pt["x"], papa_pt["y"], living_poly),
      f"family_house_living.spots.papa {papa_pt} outside walkablePolygon",
    )
    for ta in living["touchAreas"]:
      inside_ta = (
        ta["x"] <= papa_pt["x"] <= ta["x"] + ta["w"]
        and ta["y"] <= papa_pt["y"] <= ta["y"] + ta["h"]
      )
      self.assertFalse(
        inside_ta,
        f"family_house_living spot papa ({papa_pt['x']}, {papa_pt['y']}) overlaps touchArea {ta['id']}",
      )
    for d in living["doorways"]:
      inside_door = (
        d["x"] <= papa_pt["x"] <= d["x"] + d["w"]
        and d["y"] <= papa_pt["y"] <= d["y"] + d["h"]
      )
      self.assertFalse(inside_door, f"papa spot inside doorway {d['id']}")
    for other_key in ("spawn", "mama_spot"):
      other = living_spots[other_key]
      px_dist = math.hypot(papa_pt["x"] - other["x"], papa_pt["y"] - other["y"])
      self.assertGreaterEqual(px_dist, 28.0, f"papa too close to {other_key}: {px_dist:.2f}px")

  def test_sign_town_map(self) -> None:
    self.assertEqual(self.signs.get("sign_town_map"), "El pueblo")

  def test_house_v4_turns_and_speech_synonyms(self) -> None:
    self.assertIn("buenas", self.items_by_id["phrase_hello"].get("synonyms", []))
    how_syns = self.items_by_id["phrase_how_are_you"].get("synonyms", [])
    for expected_syn in ("como estas", "¿cómo está?", "como esta"):
      self.assertIn(expected_syn, how_syns)

    data = json.loads((PACK_DIR / "house_v4_turns.json").read_text(encoding="utf-8"))
    self.assertEqual(data.get("schemaVersion"), 1)
    slots = data.get("slots", [])
    expected_slots = [
      ("S01", "q1MeetAbuela"),
      ("S02", "q2HowAreYou"),
      ("S03", "q5WaterSmall"),
      ("S04", "q6AskWater"),
      ("S05", "q6JuiceOffer"),
      ("S06", "q7Goodbye"),
      ("S07", "q8GreetPapi"),
      ("S08", "q9HungryChoice"),
      ("S09", "q10GivePapaGuineo"),
      ("S10", "q12MeetSofia"),
      ("S11", "q12WantPlay"),
      ("S12", "q12Goodbye"),
      ("S13", "q13TakeEat"),
      ("S14", "q14HelloAbuela"),
    ]
    self.assertEqual([(s["id"], s["stepName"]) for s in slots], expected_slots)
    self.assertEqual(len({s["id"] for s in slots}), 14)
    self.assertEqual(len({s["stepName"] for s in slots}), 14)

    hv4_beats: dict[str, str] = {}
    for rule in self.rules:
      criteria = rule.get("criteria", {})
      if criteria.get("quest") == "house_v4":
        beat = criteria.get("beat")
        clip_id = rule.get("clipId")
        if beat:
          self.assertTrue(clip_id and clip_id in self.audio["clips"], f"house_v4 beat {beat} missing valid clipId={clip_id}")
          hv4_beats[beat] = clip_id

    def assert_phrase_list(phrases: list, ctx: str) -> None:
      self.assertIsInstance(phrases, list, ctx)
      seen: set[str] = set()
      for p in phrases:
        self.assertIsInstance(p, str, f"{ctx}: non-str {p!r}")
        self.assertTrue(p and p == p.strip(), f"{ctx}: empty or untrimmed phrase {p!r}")
        self.assertNotIn(p, seen, f"{ctx}: duplicate phrase {p!r}")
        seen.add(p)

    elige_clip_ids: list[str] = []
    for slot in slots:
      sid = slot["id"]
      shape = slot["shape"]
      self.assertIn(shape, ("plain", "elige"), f"{sid} invalid shape {shape}")
      expected_keys = {"plain"} if shape == "plain" else {"yes", "no"}
      expected_opt_ids = ["plain"] if shape == "plain" else ["yes", "no"]
      self.assertEqual(set(slot["modelLineKeys"].keys()), expected_keys, f"{sid} modelLineKeys")
      self.assertEqual([o["id"] for o in slot["options"]], expected_opt_ids, f"{sid} options ids")

      for opt_key, beat in slot["modelLineKeys"].items():
        self.assertIn(beat, hv4_beats, f"{sid}.modelLineKeys.{opt_key} beat {beat} not in house_v4 rules")
        if shape == "elige":
          elige_clip_ids.append(hv4_beats[beat])

      for opt in slot["options"]:
        core = opt["coreItemId"]
        bonuses = opt["bonusItemIds"]
        self.assertIn(core, self.items_by_id, f"{sid}.{opt['id']} unknown coreItemId {core}")
        self.assertEqual(len(bonuses), len(set(bonuses)), f"{sid}.{opt['id']} duplicate bonusItemIds")
        self.assertNotIn(core, bonuses, f"{sid}.{opt['id']} coreItemId in bonusItemIds")
        for b in bonuses:
          self.assertIn(b, self.items_by_id, f"{sid}.{opt['id']} unknown bonusItemId {b}")
        assert_phrase_list(opt["phrases"], f"{sid}.{opt['id']}.phrases")

      for idx, redir in enumerate(slot["redirects"]):
        assert_phrase_list(redir["phrases"], f"{sid}.redirects[{idx}].phrases")
        self.assertGreater(len(redir["phrases"]), 0, f"{sid}.redirects[{idx}] empty phrases")
        r_beat = redir["replayLineKey"]
        self.assertIn(r_beat, hv4_beats, f"{sid}.redirects[{idx}] beat {r_beat} not in house_v4 rules")

      assert_phrase_list(slot["passPhrases"], f"{sid}.passPhrases")

    self.assertEqual(len(elige_clip_ids), 6)
    self.assertEqual(len(set(elige_clip_ids)), 6, f"elige model beats share clipIds: {elige_clip_ids}")

    slots_by_id = {s["id"]: s for s in slots}
    self.assertEqual(
      slots_by_id["S04"]["redirects"],
      [{"phrases": ["agua", "quiero agua"], "replayLineKey": "q06_2_u2"}],
    )
    self.assertEqual(
      slots_by_id["S05"]["options"],
      [
        {"id": "yes", "coreItemId": "adv_yes", "bonusItemIds": ["phrase_please"], "phrases": ["quiero jugo", "jugo, por favor"]},
        {"id": "no", "coreItemId": "adv_no", "bonusItemIds": ["phrase_thank_you"], "phrases": ["no quiero"]},
      ],
    )
    self.assertEqual(
      slots_by_id["S08"]["options"],
      [
        {"id": "yes", "coreItemId": "adv_yes", "bonusItemIds": [], "phrases": ["tengo hambre", "quiero un guineo"]},
        {"id": "no", "coreItemId": "adv_no", "bonusItemIds": [], "phrases": ["ahora no"]},
      ],
    )
    self.assertEqual(
      slots_by_id["S11"]["options"],
      [
        {"id": "yes", "coreItemId": "adv_yes", "bonusItemIds": ["verb_want_1sg"], "phrases": ["quiero jugar", "vamos a jugar"]},
        {"id": "no", "coreItemId": "adv_no", "bonusItemIds": ["phrase_thank_you"], "phrases": ["ahora no"]},
      ],
    )
    self.assertEqual(slots_by_id["S12"]["passPhrases"], ["nos vemos"])
    self.assertEqual(
      slots_by_id["S14"]["redirects"],
      [{"phrases": ["hola"], "replayLineKey": "q14_5_u3"}],
    )

  _REQUIRED_CAST_VOICE_KEYS = {
    "slotId",
    "characterId",
    "dialect",
    "earTrainingDialect",
    "languageCode",
    "fallbackLanguageCode",
    "voiceId",
    "voiceKind",
    "speed",
    "speedMultiplier",
    "status",
    "wave",
    "overrideDialects",
    "notes",
  }
  _STORED_CUSTOM_VOICE_ID_RX = re.compile(r"^voice_[a-z0-9]+$")
  _PREBUILT_VOICE_ID_RX = re.compile(r"^[A-Za-z][A-Za-z0-9_-]*$")

  def _validate_cast_voices_config(
    self,
    pack_code: str,
    vdata: dict,
    pack_npcs: list[dict],
    audio_clips: dict[str, dict],
  ) -> tuple[dict[str, dict], dict[str, dict]]:
    self.assertEqual(vdata.get("schemaVersion"), 1, pack_code)
    self.assertEqual(vdata.get("packCode"), pack_code, pack_code)
    self.assertEqual(vdata.get("provider"), "google_gemini_tts", pack_code)
    self.assertEqual(vdata.get("model"), "gemini-3.8-flash-tts", pack_code)
    presets = vdata.get("speedPresets")
    self.assertIsInstance(presets, dict, pack_code)
    self.assertGreater(len(presets), 0, pack_code)
    for pname, pval in presets.items():
      self.assertGreater(pval.get("multiplier", 0), 0, f"{pack_code}.{pname}")
      self.assertTrue(isinstance(pval.get("styleGuidance"), str) and pval["styleGuidance"].strip(), f"{pack_code}.{pname}")

    entries = vdata.get("voices")
    self.assertIsInstance(entries, list, pack_code)
    seen_pairs: set[tuple[str, str]] = set()
    seen_slots: set[str] = set()
    by_char: dict[str, dict] = {}
    by_slot: dict[str, dict] = {}
    for entry in entries:
      self.assertEqual(set(entry.keys()), self._REQUIRED_CAST_VOICE_KEYS, f"{pack_code} entry keys")
      cid = entry["characterId"]
      dialect = entry["dialect"]
      slot = entry["slotId"]
      self.assertEqual(slot, f"{cid}__{dialect}", f"{pack_code} slotId mismatch")
      self.assertNotIn((cid, dialect), seen_pairs, f"{pack_code} duplicate ({cid}, {dialect})")
      seen_pairs.add((cid, dialect))
      self.assertNotIn(slot, seen_slots, f"{pack_code} duplicate slotId {slot}")
      seen_slots.add(slot)
      self.assertIn(entry["speed"], presets, f"{pack_code} {slot} unknown speed")
      self.assertEqual(entry["speedMultiplier"], presets[entry["speed"]]["multiplier"], f"{pack_code} {slot} multiplier")
      self.assertIsInstance(entry["overrideDialects"], list, f"{pack_code} {slot}")
      status = entry["status"]
      voice_kind = entry["voiceKind"]
      voice_id = entry["voiceId"]
      if status == "active":
        self.assertIn(voice_kind, ("stored_custom", "prebuilt"), f"{pack_code} {slot} voiceKind")
        self.assertTrue(isinstance(voice_id, str) and bool(voice_id.strip()), f"{pack_code} {slot} active missing voiceId")
        if voice_kind == "stored_custom":
          self.assertRegex(
            voice_id,
            self._STORED_CUSTOM_VOICE_ID_RX,
            f"{pack_code} {slot} invalid stored_custom voiceId {voice_id!r}",
          )
        else:
          self.assertRegex(
            voice_id,
            self._PREBUILT_VOICE_ID_RX,
            f"{pack_code} {slot} invalid prebuilt voiceId {voice_id!r}",
          )
          self.assertFalse(
            voice_id.startswith("voice_"),
            f"{pack_code} {slot} prebuilt voiceId must not start with voice_: {voice_id!r}",
          )
      else:
        self.assertEqual(status, "pending", f"{pack_code} {slot} status")
        self.assertIsNone(voice_id, f"{pack_code} {slot} pending voiceId must be null")
        self.assertEqual(voice_kind, "unassigned", f"{pack_code} {slot} voiceKind")
      by_char[cid] = entry
      by_slot[slot] = entry

    for npc in pack_npcs:
      self.assertIn(npc["id"], by_char, f"{pack_code}/cast_voices.json missing NPC {npc['id']}")
      self.assertIn(npc["voiceId"], by_slot, f"{pack_code}/cast_voices.json missing slotId {npc['voiceId']}")
      self.assertEqual(by_slot[npc["voiceId"]]["characterId"], npc["id"], f"{pack_code} slot {npc['voiceId']} characterId mismatch")

    for cid_clip, clip in audio_clips.items():
      clip_slot = clip.get("voiceId")
      self.assertTrue(isinstance(clip_slot, str) and clip_slot in by_slot, f"{pack_code} audio_manifest clip {cid_clip} voiceId {clip_slot} missing from cast_voices.json")
      self.assertEqual(by_slot[clip_slot]["characterId"], clip["speakerId"], f"{pack_code} audio_manifest clip {cid_clip} speakerId mismatch")

    return by_char, by_slot

  def test_night_schedules_adult_room_touch_areas_and_cast_voices_config(self) -> None:
    npcs_by_id = {n["id"]: n for n in self.npcs}
    night_scheduled = {
      nid: npc["roomSchedule"]["night"]
      for nid, npc in npcs_by_id.items()
      if npc["roomSchedule"]["night"] is not None
    }
    self.assertGreaterEqual(len(night_scheduled), 15)
    expected_night_rooms = {
      "mama": "family_house_living",
      "papa": "family_house_living",
      "abuela": "family_house_kitchen",
      "abuelo": "plaza_square",
      "hermana": "family_house_patio",
      "duena": "home_doorstep",
      "colmado_clerk": "colmado_interior",
      "fonda_cook": "diner_interior",
      "fonda_mesera": "diner_interior",
      "vecino": "home_doorstep",
      "tienda_clerk": "clothing_shop_interior",
      "guagua_driver": "bus_stop_platform",
      "mechanic": "garage_bay",
      "bank_clerk": "bank_lobby",
      "friend_m": "park_grounds",
      "friend_f": "park_grounds",
      "doctor": "clinic_reception",
      "pharmacist": "pharmacy_counter",
      "boss": "workplace_office",
      "coworker": "workplace_office",
      "police_civic": "plaza_square",
      "vendor_plaza": "beach_shade",
      "coqui_mascota": "family_house_patio",
    }
    for nid, expected_room in expected_night_rooms.items():
      self.assertEqual(npcs_by_id[nid]["roomSchedule"]["night"], expected_room, nid)
    for nid in ("vecina", "spouse_f", "spouse_m"):
      self.assertIsNone(npcs_by_id[nid]["roomSchedule"]["night"], nid)
    for qrid in QUIET_ROOMS:
      self.assertEqual(
        [n["id"] for n in self.npcs if n["roomSchedule"]["night"] == qrid],
        [],
        f"Quiet room {qrid} must have 0 scheduled NPCs at night",
      )

    expected_evening_rooms = {
      "tienda_clerk": "clothing_shop_interior",
      "mechanic": "garage_bay",
      "bank_clerk": "bank_lobby",
      "doctor": "clinic_reception",
      "boss": "workplace_office",
      "coworker": "workplace_office",
      "vendor_plaza": "beach_shade",
      "friend_f": "park_grounds",
    }
    for nid, expected_room in expected_evening_rooms.items():
      self.assertEqual(npcs_by_id[nid]["roomSchedule"]["evening"], expected_room, nid)
    for nid in ("hermana", "duena", "police_civic"):
      self.assertIsNone(npcs_by_id[nid]["roomSchedule"]["evening"], nid)
    for continuous_room in (
      "clinic_reception",
      "clothing_shop_interior",
      "garage_bay",
      "bank_lobby",
      "workplace_office",
      "beach_shade",
      "park_grounds",
    ):
      self.assertTrue(
        any(n["roomSchedule"]["evening"] == continuous_room for n in self.npcs),
        f"{continuous_room} must stay populated in evening",
      )
      self.assertTrue(
        any(n["roomSchedule"]["night"] == continuous_room for n in self.npcs),
        f"{continuous_room} must stay populated at night",
      )

    world_manifest = json.loads(WORLD_MANIFEST_PATH.read_text(encoding="utf-8"))
    world_sprites = set(world_manifest["sprites"])
    adult_rooms = (
      "bank_lobby",
      "clinic_reception",
      "clothing_shop_interior",
      "garage_bay",
      "pharmacy_counter",
      "workplace_office",
    )
    for rid in adult_rooms:
      rm = self.rooms[rid]
      tas = rm["touchAreas"]
      self.assertGreater(len(tas), 0, f"{rid} must have non-empty touchAreas")
      seen_ids: set[str] = set()
      for idx, ta in enumerate(tas):
        self.assertTrue(ta["id"] and ta["id"] not in seen_ids, f"duplicate/empty touchArea id in {rid}: {ta['id']}")
        seen_ids.add(ta["id"])
        self.assertIn(ta["itemId"], self.items_by_id, f"{rid} {ta['id']} unknown itemId")
        self.assertGreaterEqual(ta["w"], 24, f"{rid} {ta['id']} w < 24")
        self.assertGreaterEqual(ta["h"], 24, f"{rid} {ta['id']} h < 24")
        self.assertTrue(
          0 <= ta["x"] and 0 <= ta["y"] and ta["x"] + ta["w"] <= rm["sizeW"] and ta["y"] + ta["h"] <= rm["sizeH"],
          f"{rid} {ta['id']} out of room bounds",
        )
        pid = ta.get("propId")
        if pid is not None:
          self.assertIn(pid, world_sprites, f"{rid} {ta['id']} propId={pid} missing from manifest")
        for other in tas[idx + 1:]:
          ox = ta["x"] < other["x"] + other["w"] and other["x"] < ta["x"] + ta["w"]
          oy = ta["y"] < other["y"] + other["h"] and other["y"] < ta["y"] + ta["h"]
          self.assertFalse(ox and oy, f"{rid} overlapping touchAreas: {ta['id']} & {other['id']}")
        for sp_name, sp in rm["spots"].items():
          in_x = ta["x"] <= sp["x"] <= ta["x"] + ta["w"]
          in_y = ta["y"] <= sp["y"] <= ta["y"] + ta["h"]
          self.assertFalse(in_x and in_y, f"{rid} {ta['id']} overlaps spot {sp_name}")
        for dw in rm["doorways"]:
          ox = ta["x"] < dw["x"] + dw["w"] and dw["x"] < ta["x"] + ta["w"]
          oy = ta["y"] < dw["y"] + dw["h"] and dw["y"] < ta["y"] + ta["h"]
          self.assertFalse(ox and oy, f"{rid} {ta['id']} overlaps doorway {dw['id']}")

    expected_es_ear_training = {
      "vecina": "es-DO",
      "tienda_clerk": "es-CO",
      "mechanic": "es-MX",
      "bank_clerk": "es-PE",
      "friend_m": "es-VE",
      "friend_f": "es-AR",
      "pharmacist": "es-CU",
      "coworker": "es-MX",
      "spouse_m": "es-CO",
    }

    for pack_code in ("es", "fr", "ar"):
      pack_dir = REPO_ROOT / "content" / "town" / pack_code
      vdata = json.loads((pack_dir / "cast_voices.json").read_text(encoding="utf-8"))
      pack_npcs = json.loads((pack_dir / "npcs.json").read_text(encoding="utf-8"))["npcs"]
      audio_clips = (
        self.audio["clips"]
        if pack_code == "es"
        else json.loads((pack_dir / "audio_manifest.json").read_text(encoding="utf-8"))["clips"]
      )
      by_char, _ = self._validate_cast_voices_config(pack_code, vdata, pack_npcs, audio_clips)
      entries = vdata["voices"]

      if pack_code == "es":
        self.assertEqual(len(entries), 26)
        self.assertEqual(by_char["mama"]["voiceId"], "voice_thlgpp3y3u7y")
        self.assertEqual(by_char["mama"]["status"], "active")
        self.assertEqual(by_char["abuela"]["voiceId"], "voice_470806xpb2y3")
        self.assertEqual(by_char["abuela"]["status"], "active")
        self.assertGreater(by_char["abuela"]["speedMultiplier"], 1.0)
        self.assertEqual(by_char["abuela"]["speed"], "a1_gentle_slow_faster")
        wave1_active = [e for e in entries if e["wave"] == 1 and e["status"] == "active"]
        self.assertEqual(len(wave1_active), 13)
        for entry in entries:
          cid = entry["characterId"]
          self.assertEqual(entry["dialect"], "es-PR", f"{cid} dialect must be es-PR")
          self.assertEqual(entry["slotId"], f"{cid}__es-PR", f"{cid} slotId must be {cid}__es-PR")
          if cid in expected_es_ear_training:
            self.assertEqual(entry["earTrainingDialect"], expected_es_ear_training[cid], cid)
            self.assertEqual(entry["languageCode"], expected_es_ear_training[cid], cid)
          else:
            self.assertIsNone(entry["earTrainingDialect"], cid)
            self.assertEqual(entry["languageCode"], "es-PR", cid)
      elif pack_code == "fr":
        self.assertEqual(set(by_char.keys()), {"epicier", "voisine"})
        for entry in entries:
          self.assertIsNone(entry["earTrainingDialect"], entry["slotId"])
      elif pack_code == "ar":
        self.assertEqual(set(by_char.keys()), {"baqqal", "jara"})
        self.assertEqual(by_char["jara"]["voiceId"], "voice_8sux89qs7ga5")
        self.assertEqual(by_char["jara"]["status"], "active")
        self.assertEqual(by_char["jara"]["dialect"], "ar-EG")
        for entry in entries:
          self.assertIsNone(entry["earTrainingDialect"], entry["slotId"])

  def test_cast_voices_config_only_swap_regression(self) -> None:
    es_voices = json.loads((PACK_DIR / "cast_voices.json").read_text(encoding="utf-8"))

    # (a) Swap papa__es-PR from Algieba to prebuilt Aoede without re-recording audio.
    swapped_prebuilt = copy.deepcopy(es_voices)
    papa_entry = next(e for e in swapped_prebuilt["voices"] if e["slotId"] == "papa__es-PR")
    papa_entry["voiceKind"] = "prebuilt"
    papa_entry["voiceId"] = "Aoede"
    self._validate_cast_voices_config("es", swapped_prebuilt, self.npcs, self.audio["clips"])

    # (b) Swap papa__es-PR to a new company-account stored_custom voice ID without re-recording audio.
    swapped_custom = copy.deepcopy(es_voices)
    papa_custom = next(e for e in swapped_custom["voices"] if e["slotId"] == "papa__es-PR")
    papa_custom["voiceKind"] = "stored_custom"
    papa_custom["voiceId"] = "voice_newcompany123"
    self._validate_cast_voices_config("es", swapped_custom, self.npcs, self.audio["clips"])

    # (c) Negative check: mutating vecina__es-PR slotId to vecina__es-DO must fail validation.
    bad_slot = copy.deepcopy(es_voices)
    vecina_entry = next(e for e in bad_slot["voices"] if e["slotId"] == "vecina__es-PR")
    vecina_entry["slotId"] = "vecina__es-DO"
    with self.assertRaises(AssertionError):
      self._validate_cast_voices_config("es", bad_slot, self.npcs, self.audio["clips"])

    # (d) Negative check: invalid stored_custom voiceId on active entry must fail validation.
    bad_custom = copy.deepcopy(es_voices)
    mama_entry = next(e for e in bad_custom["voices"] if e["slotId"] == "mama__es-PR")
    mama_entry["voiceKind"] = "stored_custom"
    mama_entry["voiceId"] = "bad_id"
    with self.assertRaises(AssertionError):
      self._validate_cast_voices_config("es", bad_custom, self.npcs, self.audio["clips"])

  def _validate_town_calls_data(self, data: dict) -> None:
    approved_v3_glue_words = [
      "sí",
      "no",
      "y",
      "el",
      "la",
      "un",
      "una",
      "es",
      "está",
      "de",
      "eso",
      "o",
      "quieres",
      "¿y tú?",
      "gracias",
      "por favor",
      "toma",
      "¿qué es esto?",
    ]
    non_spoken_keys = {
      "catalogVersion",
      "language",
      "packCode",
      "partnerName",
      "id",
      "stage",
      "level",
      "buildingId",
      "roomId",
      "job",
      "keyWords",
      "words",
      "goodbyeItemIds",
      "excludedFromReviewItemIds",
      "assetPath",
      "entryNodeId",
      "goodbyeNodeId",
      "afterJobBehavior",
      "negativeResponseMode",
      "reviewOrder",
      "phase",
      "mode",
      "pictureItemId",
      "targetItemId",
      "acceptedItemIds",
      "positive",
      "negative",
      "silenceExhausted",
      "goodbye",
      "triggers",
      "silenceFallbackPolicy",
      "steps",
      "useNonVisualAlternativeWhenPictureUnavailable",
    }
    visual_only_prompts = ("¿qué es esto?", "¿quién es?")
    affirmative_tokens = {"sí", "eso", "bien", "gracias"}
    token_rx = re.compile(r"[a-záéíóúüñ]+", re.I)

    def extract_token_list(text: str) -> list[str]:
      return [t.lower() for t in token_rx.findall(unicodedata.normalize("NFC", text))]

    def extract_tokens(text: str) -> set[str]:
      return set(extract_token_list(text))

    def first_token(text: str, label: str) -> str:
      toks = extract_token_list(text)
      self.assertGreaterEqual(len(toks), 1, f"{label} has no word token: {text!r}")
      return toks[0]

    def norm_phrase(text: str) -> str:
      return " ".join(extract_token_list(text))

    def assert_no_visual_prompt(text: str, label: str) -> None:
      low = unicodedata.normalize("NFC", text).lower()
      for vp in visual_only_prompts:
        self.assertNotIn(vp, low, f"{label} contains visual-only prompt {vp!r}: {text!r}")

    def assert_balanced_line(line: str, label: str, allowed: set[str]) -> None:
      self.assertLessEqual(len(line), 120, f"{label} exceeds 120 chars: {line!r}")
      self.assertEqual(line.count("¿"), line.count("?"), f"{label} unbalanced ¿/?: {line!r}")
      self.assertEqual(line.count("¡"), line.count("!"), f"{label} unbalanced ¡/!: {line!r}")
      self.assertLessEqual(line.count("?"), 1, f"{label} has >1 '?': {line!r}")
      unknown = extract_tokens(line) - allowed
      self.assertEqual(unknown, set(), f"{label} uses out-of-vocab tokens {sorted(unknown)}: {line!r}")

    def assert_sentence_bounds(line: str, label: str, min_words: int, max_words: int = 5) -> None:
      segs = [token_rx.findall(seg) for seg in re.split(r"[.!?¿¡]+", line)]
      non_empty = [s for s in segs if s]
      self.assertGreaterEqual(len(non_empty), 1, f"{label} has no words: {line!r}")
      for sent_words in non_empty:
        self.assertLessEqual(len(sent_words), max_words, f"{label} sentence >{max_words} words ({sent_words}): {line!r}")
        self.assertGreaterEqual(len(sent_words), min_words, f"{label} sentence <{min_words} words ({sent_words}): {line!r}")

    # 1. Top-level fields & pinned glueWords
    self.assertEqual(data["schemaVersion"], 1)
    self.assertEqual(data["language"], "es-PR")
    self.assertEqual(data["packCode"], "es")
    self.assertEqual(data["partnerName"], "Juan")
    self.assertIsInstance(data.get("catalogVersion"), str)
    self.assertTrue(data["catalogVersion"].strip())
    self.assertEqual(data.get("glueWords"), approved_v3_glue_words, "glueWords must match pinned v3 allowlist")

    # 2. call_a1_1 metadata
    calls_by_id = {c["id"]: c for c in data["calls"]}
    self.assertIn("call_a1_1", calls_by_id)
    call = calls_by_id["call_a1_1"]
    self.assertEqual(call["stage"], "a1_1")
    self.assertEqual(call["level"], "a1")
    buildings_by_id = {b["id"]: b for b in self.layout["buildings"]}
    self.assertEqual(call["buildingId"], "family_house")
    self.assertIn(call["buildingId"], buildings_by_id)
    self.assertEqual(call["roomId"], "family_house_living")
    self.assertIn(call["roomId"], self.rooms)
    self.assertEqual(self.rooms[call["roomId"]]["buildingId"], "family_house")
    self.assertEqual(call["title"], "¿Quién está en casa?")
    self.assertEqual(call["opening"], "¡Hola! Soy Juan. ¿Cómo estás?")
    self.assertEqual(call["minutes"], 5)
    self.assertEqual(call["minOpenWords"], 6)

    # 3. Exact 10 words and 3 keyWords
    words = call["words"]
    key_words = call["keyWords"]
    self.assertEqual(len(words), 10)
    self.assertEqual(len(set(words)), 10)
    self.assertEqual(key_words, ["phrase_hello", "item_mom", "adv_well"])
    for kw in key_words:
      self.assertIn(kw, words)
    for wid in words:
      self.assertIn(wid, self.items_by_id, f"unknown item id {wid}")
      item = self.items_by_id[wid]
      self.assertEqual(item["level"], "a1", wid)
      self.assertIn("stage:a1_1", item.get("tags", []), wid)

    # Build strict allowed vocabulary from the 10 lemmas + title + opening + pinned glueWords
    allowed_tokens: set[str] = set()
    for wid in words:
      allowed_tokens |= extract_tokens(self.items_by_id[wid]["lemma"])
    allowed_tokens |= extract_tokens(call["title"])
    allowed_tokens |= extract_tokens(call["opening"])
    for gw in approved_v3_glue_words:
      allowed_tokens |= extract_tokens(gw)

    # 4. Forbidden patterns + recursive scan of EVERY string in data
    extra_forbidden = [
      (re.compile(r"\bpapi\b", re.I), "pet name 'papi'"),
      (re.compile(r"\bmij[oa]\b", re.I), "pet name 'mijo/a'"),
      (re.compile(r"\bamig[oa]\b", re.I), "pet/casual address 'amigo/a'"),
      (re.compile(r"\bdanny\b", re.I), "legacy partner name 'Danny'"),
    ]
    all_forbidden = list(FORBIDDEN_CONTENT_PATTERNS) + extra_forbidden

    def walk_and_check(obj: object, path: str, key: str | None) -> None:
      if isinstance(obj, str):
        for pat, desc in all_forbidden:
          self.assertIsNone(pat.search(obj), f"{desc} at {path}: {obj!r}")
        if key not in non_spoken_keys:
          assert_balanced_line(obj, path, allowed_tokens)
      elif isinstance(obj, list):
        for idx, elem in enumerate(obj):
          walk_and_check(elem, f"{path}[{idx}]", key)
      elif isinstance(obj, dict):
        for k, val in obj.items():
          walk_and_check(val, f"{path}.{k}" if path else k, k)

    walk_and_check(data, "$", None)

    # 5. Read-only validation against historia/libros/word_assets/index.json
    libros_dir = REPO_ROOT / "historia" / "libros"
    wa_index = json.loads((libros_dir / "word_assets" / "index.json").read_text(encoding="utf-8"))["palabras"]
    wa_by_w: dict[str, list[dict]] = {}
    for entry in wa_index:
      wa_by_w.setdefault(entry["w"], []).append(entry)

    verified_visual_ids = {"item_mom", "item_grandparent", "item_family", "item_house"}
    non_visual_ids = {
      "phrase_hello",
      "adv_well",
      "item_sister",
      "adv_here",
      "phrase_how_are_you",
      "phrase_see_you_tomorrow",
    }
    self.assertEqual(verified_visual_ids | non_visual_ids, set(words))

    verified_pics = call["verifiedPictures"]
    self.assertEqual(set(verified_pics.keys()), verified_visual_ids)
    for vid in sorted(verified_visual_ids):
      item = self.items_by_id[vid]
      pic = verified_pics[vid]
      self.assertEqual(pic["word"], item["lemma"], vid)
      matches = [e for e in wa_by_w.get(item["lemma"], []) if e.get("img") == pic["assetPath"]]
      self.assertEqual(len(matches), 1, f"{vid} expected unique word_assets match for {item['lemma']!r}")
      entry = matches[0]
      self.assertEqual(entry["w"], item["lemma"], vid)
      self.assertIs(entry["picturable"], True, vid)
      self.assertIsNone(entry.get("espera"), vid)
      self.assertEqual(entry["img"], pic["assetPath"], vid)
      self.assertTrue((libros_dir / entry["img"]).is_file(), f"missing PNG {entry['img']}")

    for nvid in sorted(non_visual_ids):
      item = self.items_by_id[nvid]
      self.assertNotIn(nvid, verified_pics)
      entries = wa_by_w.get(item["lemma"], [])
      self.assertGreaterEqual(len(entries), 1, f"{nvid} missing from word_assets/index.json")
      for entry in entries:
        self.assertIsNone(entry.get("img"), f"{nvid} unexpectedly has img={entry.get('img')!r}")
        self.assertTrue(
          entry.get("picturable") is False or entry.get("espera") == "pose",
          f"{nvid} non-visual entry must have picturable=False or espera='pose'",
        )

    # 6. reviewedLines policy checks
    reviewed_lines = call["reviewedLines"]
    self.assertEqual(reviewed_lines.get("silenceFallbackPolicy"), "use_active_variant_silence_lines")
    self.assertNotIn("silenceFallbackLines", reviewed_lines)
    self.assertNotIn("englishFallbackLine", reviewed_lines)
    efp = reviewed_lines.get("englishFallbackPolicy")
    self.assertIsInstance(efp, dict)
    self.assertEqual(
      efp.get("steps"),
      [
        "repeat_active_variant_help_line",
        "speak_active_variant_model_answer",
        "acknowledge_eso_and_advance",
      ],
    )
    self.assertIs(efp.get("useNonVisualAlternativeWhenPictureUnavailable"), True)
    self.assertEqual(efp.get("step3Ack"), "Eso.")
    self.assertIn(efp["step3Ack"], reviewed_lines["positiveAcks"])

    for group_name in ("positiveAcks", "negativeLines", "goodbyeLines"):
      self.assertIsInstance(reviewed_lines.get(group_name), list, group_name)
      self.assertGreater(len(reviewed_lines[group_name]), 0, group_name)
      for idx, line in enumerate(reviewed_lines[group_name]):
        assert_no_visual_prompt(line, f"reviewedLines.{group_name}[{idx}]")

    # 7. Bounded graph invariants & unified variant validator
    def validate_active_variant(
      variant: dict,
      label: str,
      target_item_id: str,
      forbid_visual_prompts: bool,
    ) -> None:
      for req_key in ("question", "firstWordHint", "helpLine", "silenceLines", "modelAnswer"):
        self.assertIn(req_key, variant, f"{label} missing {req_key}")
      question = variant["question"]
      hint = variant["firstWordHint"]
      help_line = variant["helpLine"]
      silence_lines = variant["silenceLines"]
      model_answer = variant["modelAnswer"]
      lemma = self.items_by_id[target_item_id]["lemma"]
      lemma_tokens = extract_token_list(lemma)

      self.assertEqual(question.count("?"), 1, f"{label}.question must have exactly 1 '?'")
      self.assertEqual(question.count("¿"), 1, f"{label}.question must have exactly 1 '¿'")
      assert_sentence_bounds(question, f"{label}.question", min_words=2)
      assert_sentence_bounds(hint, f"{label}.firstWordHint", min_words=1)
      assert_sentence_bounds(model_answer, f"{label}.modelAnswer", min_words=1)

      hint_tokens = extract_token_list(hint)
      self.assertEqual(len(hint_tokens), 1, f"{label}.firstWordHint must be strictly 1 word, got {hint!r}")
      hint_first = hint_tokens[0]
      model_first = first_token(model_answer, f"{label}.modelAnswer")
      lemma_first = lemma_tokens[0]
      self.assertEqual(hint_first, model_first, f"{label} hint vs modelAnswer mismatch")
      self.assertEqual(hint_first, lemma_first, f"{label} hint vs lemma mismatch")

      self.assertEqual(help_line, f"{question} {hint}.", f"{label}.helpLine mismatch")
      q_part, _, hint_part = help_line.partition("?")
      assert_sentence_bounds(q_part, f"{label}.helpLine.question", min_words=2)
      assert_sentence_bounds(hint_part, f"{label}.helpLine.hint", min_words=1)

      self.assertIsInstance(silence_lines, list, f"{label}.silenceLines")
      self.assertEqual(len(silence_lines), 3, f"{label}.silenceLines must have 3 entries")
      self.assertEqual(silence_lines[0], question, f"{label}.silenceLines[0] must match question")
      self.assertEqual(silence_lines[2], model_answer, f"{label}.silenceLines[2] must match modelAnswer")
      if len(lemma_tokens) == 1:
        self.assertEqual(
          silence_lines[1],
          f"{hint}.",
          f"{label}.silenceLines[1] must equal '{hint}.' for single-word lemma {lemma!r}",
        )
      else:
        self.assertEqual(
          norm_phrase(silence_lines[1]),
          norm_phrase(lemma),
          f"{label}.silenceLines[1] must match multi-word lemma {lemma!r}",
        )
      assert_sentence_bounds(silence_lines[0], f"{label}.silenceLines[0]", min_words=2)
      assert_sentence_bounds(silence_lines[1], f"{label}.silenceLines[1]", min_words=1)
      assert_sentence_bounds(
        silence_lines[2],
        f"{label}.silenceLines[2]",
        min_words=1 if silence_lines[2] == model_answer else 2,
      )

      if forbid_visual_prompts:
        for line in [question, help_line, model_answer] + list(silence_lines):
          assert_no_visual_prompt(line, label)

    graph = call["graph"]
    self.assertEqual(graph.get("afterJobBehavior"), "walk_review_order_with_wraparound")
    self.assertEqual(graph.get("negativeResponseMode"), "use_destination_negative_entry")
    nodes = graph["nodes"]
    nodes_by_id = {n["id"]: n for n in nodes}
    self.assertEqual(len(nodes_by_id), len(nodes), "duplicate node ids")
    entry_id = graph["entryNodeId"]
    goodbye_id = graph["goodbyeNodeId"]
    self.assertIn(entry_id, nodes_by_id)
    self.assertIn(goodbye_id, nodes_by_id)

    review_order = graph["reviewOrder"]
    non_goodbye_ids = {n["id"] for n in nodes if n["id"] != goodbye_id}
    self.assertEqual(len(non_goodbye_ids), 9)
    self.assertEqual(len(review_order), len(set(review_order)), "duplicate reviewOrder entries")
    self.assertEqual(set(review_order), non_goodbye_ids)
    self.assertNotIn(goodbye_id, review_order)
    for rid in review_order:
      self.assertNotEqual(nodes_by_id[rid]["targetItemId"], "phrase_see_you_tomorrow")

    words_set = set(words)
    targeted_ids: set[str] = set()
    node_pic_ids: set[str] = set()
    end_of_job_nodes: list[str] = []
    active_nodes: list[dict] = []
    variant_count = 0

    for node in nodes:
      nid = node["id"]
      tid = node["targetItemId"]
      self.assertIn(tid, words_set, f"{nid}.targetItemId={tid}")
      targeted_ids.add(tid)
      for aid in node["acceptedItemIds"]:
        self.assertIn(aid, words_set, f"{nid}.acceptedItemIds contains {aid}")
      self.assertIn(tid, node["acceptedItemIds"], f"{nid}.targetItemId must be in acceptedItemIds")
      self.assertNotIn("negativeResponse", node, f"{nid} must not carry source-side negativeResponse")
      lemma_first = first_token(self.items_by_id[tid]["lemma"], f"{tid}.lemma")

      # Exact visual / non-visual ownership
      if tid in verified_visual_ids:
        self.assertEqual(node["mode"], "visual", f"{nid} visual target must have mode='visual'")
        self.assertEqual(node.get("pictureItemId"), tid, f"{nid}.pictureItemId must equal targetItemId={tid}")
        node_pic_ids.add(tid)
        alt = node.get("nonVisualAlternative")
        self.assertIsInstance(alt, dict, f"{nid} missing nonVisualAlternative")
        validate_active_variant(alt, f"{nid}.nonVisualAlternative", tid, forbid_visual_prompts=True)
        variant_count += 1
      else:
        self.assertIn(tid, non_visual_ids, nid)
        self.assertEqual(node["mode"], "non_visual", f"{nid} non-visual target must have mode='non_visual'")
        self.assertNotIn("pictureItemId", node, f"{nid} non-visual node must not have pictureItemId")
        self.assertNotIn("nonVisualAlternative", node, f"{nid} non-visual node must not have nonVisualAlternative")
        for field in ("leadIn", "closingLine"):
          val = node.get(field)
          if isinstance(val, str):
            assert_no_visual_prompt(val, f"{nid}.{field}")

      if nid == goodbye_id:
        self.assertIs(node.get("excludeFromReview"), True)
        self.assertIs(node.get("juanInitiatesGoodbye"), False)
        self.assertEqual(node.get("triggers"), ["learner_goodbye", "server_time_limit"])
        self.assertIsNone(node.get("question"))
        self.assertNotIn("negativeEntry", node)
        self.assertEqual(node.get("transitions"), {})
        self.assertEqual(node["closingLine"], node["modelAnswer"])
        gb_hint_tokens = extract_token_list(node["firstWordHint"])
        self.assertEqual(len(gb_hint_tokens), 1, f"{nid}.firstWordHint must be 1 word")
        gb_model_first = first_token(node["modelAnswer"], f"{nid}.modelAnswer")
        self.assertEqual(gb_hint_tokens[0], gb_model_first, f"{nid} hint vs modelAnswer mismatch")
        self.assertEqual(gb_hint_tokens[0], lemma_first, f"{nid} hint vs lemma mismatch")
        continue

      active_nodes.append(node)
      if node.get("endOfJob") is True:
        end_of_job_nodes.append(nid)

      # Primary variant
      validate_active_variant(
        node,
        nid,
        tid,
        forbid_visual_prompts=(node["mode"] == "non_visual"),
      )
      variant_count += 1

      # Destination negativeEntry variant
      neg_entry = node.get("negativeEntry")
      self.assertIsInstance(neg_entry, dict, f"{nid} missing negativeEntry")
      validate_active_variant(neg_entry, f"{nid}.negativeEntry", tid, forbid_visual_prompts=True)
      variant_count += 1

      neg_q = neg_entry["question"]
      self.assertNotIn(neg_q, reviewed_lines["positiveAcks"], f"{nid}.negativeEntry.question in positiveAcks")
      self.assertEqual(
        extract_tokens(neg_q) & affirmative_tokens,
        set(),
        f"{nid}.negativeEntry.question contains affirmative token: {neg_q!r}",
      )
      if tid != "adv_well":
        lemma_toks = extract_tokens(self.items_by_id[tid]["lemma"])
        self.assertTrue(
          bool(extract_tokens(neg_q) & lemma_toks),
          f"{nid}.negativeEntry.question {neg_q!r} does not reference target lemma {self.items_by_id[tid]['lemma']!r}",
        )

    self.assertEqual(variant_count, 22, "expected 9 primary + 4 nonVisualAlternative + 9 negativeEntry = 22 variants")
    self.assertEqual(targeted_ids, words_set, "graph must target all 10 call words")
    self.assertEqual(node_pic_ids, verified_visual_ids, "all 4 visual items must appear as pictureItemId")
    self.assertEqual(end_of_job_nodes, ["q_how_are_you"], "exactly q_how_are_you must have endOfJob=True")
    self.assertEqual(call.get("goodbyeItemIds"), ["phrase_see_you_tomorrow"])
    self.assertEqual(call.get("excludedFromReviewItemIds"), ["phrase_see_you_tomorrow"])

    # reviewedLines set alignment
    self.assertEqual(
      {n["positiveAck"] for n in active_nodes},
      set(reviewed_lines["positiveAcks"]),
      "reviewedLines.positiveAcks must match active nodes' positiveAck set",
    )
    self.assertEqual(
      {n["negativeEntry"]["question"] for n in active_nodes},
      set(reviewed_lines["negativeLines"]),
      "reviewedLines.negativeLines must match active nodes' negativeEntry.question set",
    )
    self.assertEqual(
      {nodes_by_id[goodbye_id]["closingLine"]},
      set(reviewed_lines["goodbyeLines"]),
      "reviewedLines.goodbyeLines must match q_goodbye.closingLine",
    )

    # Transitions check
    for node in active_nodes:
      nid = node["id"]
      tr = node["transitions"]
      for key in ("positive", "negative", "silenceExhausted"):
        self.assertIn(key, tr, f"{nid} missing transition {key}")
        if node.get("endOfJob") is True:
          self.assertIsNone(tr[key], f"{nid}.{key} on endOfJob node must be None")
        else:
          self.assertIsInstance(tr[key], str, f"{nid}.{key} must be a node id")
          self.assertIn(tr[key], nodes_by_id, f"{nid}.{key} unknown target {tr[key]}")
          self.assertNotEqual(tr[key], goodbye_id, f"{nid}.{key} must not initiate {goodbye_id}")
      self.assertEqual(tr.get("goodbye"), goodbye_id, f"{nid}.goodbye must point to {goodbye_id}")

    # BFS reachability: full (all 10 nodes) and active-only (all 9 active nodes, never q_goodbye)
    def bfs(include_goodbye: bool) -> set[str]:
      seen: set[str] = set()
      queue = [entry_id]
      while queue:
        cur = queue.pop(0)
        if cur in seen:
          continue
        seen.add(cur)
        cur_node = nodes_by_id[cur]
        for key, nxt in cur_node["transitions"].items():
          if key == "goodbye" and not include_goodbye:
            continue
          if nxt is None:
            if cur_node.get("endOfJob") is True:
              nxt = review_order[0]
            else:
              continue
          self.assertIn(nxt, nodes_by_id, f"{cur}.{key} unknown target {nxt}")
          if nxt not in seen:
            queue.append(nxt)
      return seen

    self.assertEqual(bfs(include_goodbye=True), set(nodes_by_id.keys()), "all 10 nodes must be reachable")
    active_reachable = bfs(include_goodbye=False)
    self.assertEqual(active_reachable, non_goodbye_ids, "active BFS must reach all 9 active nodes")
    self.assertNotIn(goodbye_id, active_reachable, "active BFS must never reach q_goodbye")

    # 8. Full job + two-pass review simulation with wraparound
    def assert_negative_step(src_id: str, dest_id: str) -> dict:
      self.assertNotEqual(dest_id, goodbye_id, f"negative step from {src_id} entered {goodbye_id}")
      dest = nodes_by_id[dest_id]
      active = dest["negativeEntry"]
      # Help, English step 1, and 1st silence all repeat active["question"] verbatim
      self.assertTrue(active["helpLine"].startswith(f"{active['question']} "), f"{src_id}->{dest_id} Help prefix")
      self.assertEqual(active["silenceLines"][0], active["question"], f"{src_id}->{dest_id} 1st silence")
      self.assertIn(dest["targetItemId"], dest["acceptedItemIds"], f"{dest_id} target not accepted")
      return dest

    # Walk job phase from entryNodeId through endOfJob using negative transitions
    cur_id = entry_id
    job_visited: list[str] = [cur_id]
    for _ in range(len(non_goodbye_ids) + 1):
      cur_node = nodes_by_id[cur_id]
      nxt_id = cur_node["transitions"]["negative"]
      if nxt_id is None:
        self.assertIs(cur_node.get("endOfJob"), True)
        break
      assert_negative_step(cur_id, nxt_id)
      job_visited.append(nxt_id)
      cur_id = nxt_id
    else:
      self.fail("job simulation did not reach endOfJob")
    self.assertEqual(cur_id, "q_how_are_you")
    self.assertEqual(set(job_visited), non_goodbye_ids)

    # Walk two full passes of reviewOrder + wraparound to index 0 (indices 0..8, 0..8, 0)
    review_seq = review_order + review_order + [review_order[0]]
    saw_how_to_greeting = False
    saw_greeting_to_mom = False
    for idx in range(len(review_seq) - 1):
      src_id = review_seq[idx]
      dest_id = review_seq[idx + 1]
      dest = assert_negative_step(src_id, dest_id)
      if src_id == "q_how_are_you" and dest_id == "q_greeting":
        saw_how_to_greeting = True
        active = dest["negativeEntry"]
        self.assertEqual(active["question"], "¿Cómo estás?")
        self.assertEqual(active["helpLine"], "¿Cómo estás? Bien.")
        self.assertEqual(active["silenceLines"][0], "¿Cómo estás?")
        self.assertIn("adv_well", dest["acceptedItemIds"])
      if src_id == "q_greeting" and dest_id == "q_mom":
        saw_greeting_to_mom = True
    self.assertTrue(saw_how_to_greeting, "review simulation must cover q_how_are_you -> q_greeting")
    self.assertTrue(saw_greeting_to_mom, "review simulation must cover q_greeting -> q_mom")

    # 9. A1 sentence-length bounds (2-5 words; narrow single-word exceptions only)
    assert_sentence_bounds(call["title"], "title", min_words=2)
    opening_segs = [token_rx.findall(seg) for seg in re.split(r"[.!?¿¡]+", call["opening"]) if token_rx.findall(seg)]
    self.assertGreaterEqual(len(opening_segs), 2, "opening must have greeting + question")
    for idx, sent_words in enumerate(opening_segs):
      min_w = 1 if idx == 0 and sent_words == ["Hola"] else 2
      self.assertLessEqual(len(sent_words), 5, f"opening[{idx}] >5 words: {sent_words}")
      self.assertGreaterEqual(len(sent_words), min_w, f"opening[{idx}] <{min_w} words: {sent_words}")

    for gw in data["glueWords"]:
      assert_sentence_bounds(gw, "glueWords", min_words=1)
    for wid, pic in verified_pics.items():
      assert_sentence_bounds(pic["word"], f"verifiedPictures.{wid}.word", min_words=1)
    for idx, line in enumerate(reviewed_lines["positiveAcks"]):
      assert_sentence_bounds(line, f"reviewedLines.positiveAcks[{idx}]", min_words=1)
    for idx, line in enumerate(reviewed_lines["negativeLines"]):
      assert_sentence_bounds(line, f"reviewedLines.negativeLines[{idx}]", min_words=2)
    for idx, line in enumerate(reviewed_lines["goodbyeLines"]):
      assert_sentence_bounds(line, f"reviewedLines.goodbyeLines[{idx}]", min_words=2)

    for node in nodes:
      nid = node["id"]
      if isinstance(node.get("leadIn"), str):
        assert_sentence_bounds(node["leadIn"], f"{nid}.leadIn", min_words=2)
      if isinstance(node.get("closingLine"), str):
        assert_sentence_bounds(node["closingLine"], f"{nid}.closingLine", min_words=2)
      if nid != goodbye_id:
        assert_sentence_bounds(node["positiveAck"], f"{nid}.positiveAck", min_words=1)

  def test_town_calls_a1_1_graph_and_assets(self) -> None:
    calls_path = PACK_DIR / "calls.json"
    self.assertTrue(calls_path.is_file(), f"missing {calls_path}")
    raw = calls_path.read_text(encoding="utf-8")
    self.assertEqual(raw, unicodedata.normalize("NFC", raw), "calls.json must be UTF-8 NFC")
    data = json.loads(raw)
    self._validate_town_calls_data(data)

  def test_town_calls_a1_1_negative_regressions(self) -> None:
    base = json.loads((PACK_DIR / "calls.json").read_text(encoding="utf-8"))

    def node_by_id(d: dict, nid: str) -> dict:
      return next(n for n in d["calls"][0]["graph"]["nodes"] if n["id"] == nid)

    def sync_negative_lines(d: dict) -> None:
      d["calls"][0]["reviewedLines"]["negativeLines"] = [
        n["negativeEntry"]["question"]
        for n in d["calls"][0]["graph"]["nodes"]
        if n["id"] != "q_goodbye"
      ]

    # 1. Hint / modelAnswer / lemma mismatch on q_mom
    m1 = copy.deepcopy(base)
    q_mom = node_by_id(m1, "q_mom")
    q_mom["firstWordHint"] = "Casa"
    q_mom["helpLine"] = f"{q_mom['question']} Casa."
    with self.assertRaisesRegex(AssertionError, "hint vs modelAnswer mismatch"):
      self._validate_town_calls_data(m1)

    # 2. negativeEntry question does not reference target lemma
    m2 = copy.deepcopy(base)
    ne2 = node_by_id(m2, "q_hello")["negativeEntry"]
    ne2["question"] = "¿Y mamá?"
    ne2["helpLine"] = f"¿Y mamá? {ne2['firstWordHint']}."
    ne2["silenceLines"][0] = "¿Y mamá?"
    sync_negative_lines(m2)
    with self.assertRaisesRegex(AssertionError, "does not reference target lemma"):
      self._validate_town_calls_data(m2)

    # 3. Picture moved to non-visual target
    m3 = copy.deepcopy(base)
    q_hello = node_by_id(m3, "q_hello")
    q_hello["mode"] = "visual"
    q_hello["pictureItemId"] = "item_mom"
    q_hello["nonVisualAlternative"] = copy.deepcopy(node_by_id(base, "q_mom")["nonVisualAlternative"])
    with self.assertRaisesRegex(AssertionError, "non-visual target must have mode='non_visual'"):
      self._validate_town_calls_data(m3)

    # 4. Visual-only prompt on non-visual node q_sister
    m4 = copy.deepcopy(base)
    q_sister = node_by_id(m4, "q_sister")
    q_sister["question"] = "¿Qué es esto?"
    q_sister["helpLine"] = "¿Qué es esto? Hermana."
    q_sister["silenceLines"][0] = "¿Qué es esto?"
    with self.assertRaisesRegex(AssertionError, "contains visual-only prompt"):
      self._validate_town_calls_data(m4)

    # 5. Visual-only prompt on q_mom.negativeEntry
    m5 = copy.deepcopy(base)
    ne5 = node_by_id(m5, "q_mom")["negativeEntry"]
    ne5["question"] = "¿Qué es esto?"
    ne5["helpLine"] = "¿Qué es esto? Mamá."
    ne5["silenceLines"][0] = "¿Qué es esto?"
    sync_negative_lines(m5)
    with self.assertRaisesRegex(AssertionError, "contains visual-only prompt"):
      self._validate_town_calls_data(m5)

    # 6. Unauthorized glue word added (isolated from unknown spoken field)
    m6 = copy.deepcopy(base)
    m6["glueWords"].append("hello")
    with self.assertRaisesRegex(AssertionError, "pinned v3 allowlist"):
      self._validate_town_calls_data(m6)

    # 7. Unknown spoken field on q_mom without modifying glueWords
    m7 = copy.deepcopy(base)
    node_by_id(m7, "q_mom")["safeLine"] = "Hello."
    with self.assertRaisesRegex(AssertionError, "out-of-vocab tokens"):
      self._validate_town_calls_data(m7)

    # 8. One-word negative question violates A1 2-word lower bound
    m8 = copy.deepcopy(base)
    ne8 = node_by_id(m8, "q_grandparent")["negativeEntry"]
    ne8["question"] = "¿Abuelo?"
    ne8["helpLine"] = f"¿Abuelo? {ne8['firstWordHint']}."
    ne8["silenceLines"][0] = "¿Abuelo?"
    sync_negative_lines(m8)
    with self.assertRaisesRegex(AssertionError, "sentence <2 words"):
      self._validate_town_calls_data(m8)

    # 9. Affirmative reply on negativeEntry
    m9 = copy.deepcopy(base)
    ne9 = node_by_id(m9, "q_mom")["negativeEntry"]
    ne9["question"] = "Bien."
    ne9["helpLine"] = f"Bien. {ne9['firstWordHint']}."
    ne9["silenceLines"][0] = "Bien."
    sync_negative_lines(m9)
    with self.assertRaisesRegex(AssertionError, "question must have exactly 1 '\\?'|affirmative token|sentence <2 words"):
      self._validate_town_calls_data(m9)

    # 10. Multi-word firstWordHint on q_mom.nonVisualAlternative
    m10 = copy.deepcopy(base)
    alt10 = node_by_id(m10, "q_mom")["nonVisualAlternative"]
    alt10["firstWordHint"] = "Mamá está en casa"
    alt10["helpLine"] = f"{alt10['question']} Mamá está en casa."
    with self.assertRaisesRegex(AssertionError, "firstWordHint must be strictly 1 word"):
      self._validate_town_calls_data(m10)

    # 11. Wrong silenceLines[1] on q_sister
    m11 = copy.deepcopy(base)
    node_by_id(m11, "q_sister")["silenceLines"][1] = "Casa."
    with self.assertRaisesRegex(AssertionError, "silenceLines\\[1\\] must equal"):
      self._validate_town_calls_data(m11)

  def test_dart_loader_verifier(self) -> None:
    res = subprocess.run(["dart", "run", "--packages=coqui/.dart_tool/package_config.json", "content/town/es/verify_with_loader.dart"], cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    self.assertEqual(res.returncode, 0, res.stdout + res.stderr)


if __name__ == "__main__":
  unittest.main(verbosity=2)
