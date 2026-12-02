#!/usr/bin/env python3
"""Verification suite for the Puerto Rican Spanish v1 Town pack (`content/town/es/`)."""

from __future__ import annotations

import json
import re
import subprocess
import unittest
from pathlib import Path

PACK_DIR = Path(__file__).resolve().parent
REPO_ROOT = PACK_DIR.parents[2]
SCENES_MD = REPO_ROOT / "docs" / "proyecto" / "02-all-40-scenes.md"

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
PR_IDIOM_RX = re.compile(r"\b(?:colmado|fonda|guaguas?|chinas?|guineos?|habichuelas?|mantecados?|chavos?|bizcochos?|sorbetos?|piraguas?|zafac[oó]n|frisas?|marquesina|gaveta|abanico|mapear|mape[oa]|botar|bot[oa]|prender|prende|fregar|friega|rentar|renta|dueñ[oa]|se fue la luz|mahones|chancletas|espejuelos|pantallas|sortija|tenis|medias|cartera|en especial|tap[oó]n|goma|guiar|gu[ií]es|parquear|parqueo|(?:coger|dar) pon|diligencias|hacer fila|hacer compra|textear|chequear|chequee|panas?|corillo|janguear|jangueamos|ch[eé]vere|pelota|c[oó]gelo suave|cogerlo suave|pasarla bien|la pasamos (?:muy )?bien|catarro|plan m[eé]dico|sala de emergencia|sacar cita|resum[eé]|bregar|medio tiempo|cuadras?|dobla[r]?|bollo|nevera|carro|celular|ordenar|echar gasolina|luz del sem[aá]foro|cambio o menudo)\b|(?:este|ese|un)\s+traje\b", re.I)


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
    lang = self.manifest["language"]
    for k, v in [("code","es-PR"),("recognitionLocale","es-PR"),("direction","ltr"),("script","Latn"),("partnerName","Danny"),("callAgentId","agent_3301m795q3xtfpx8c99zc0s870vm")]:
      self.assertEqual(lang[k], v)
    self.assertEqual(len(self.manifest["rooms"]), 5)

  def test_exact_426_a2_items_and_tier_split(self) -> None:
    a1 = [i for i in self.items if i["level"] == "a1"]
    a2 = [i for i in self.items if i["level"] == "a2"]
    self.assertEqual((len(a2), len(a1)), (426, 168))
    for i in a1:
      self.assertNotIn("situationId", i)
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

  def test_zero_a1_lemmas_tagged_a2(self) -> None:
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
    self.assertEqual(self.items_by_id["item_hurricane"]["forms"]["plural"], "huracanes")
    self.assertEqual(self.items_by_id["item_month_april"]["forms"]["plural"], "abriles")
    self.assertFalse(self.items_by_id["item_bun"].get("isCore", False))
    wf = self.items_by_id["item_water"]["forms"]
    self.assertEqual((wf["measureWord"], wf["measurePlural"], wf["gender"], wf["article"]), ("vaso de agua", "vasos de agua", "f", "el"))
    self.assertEqual(self.numbers["countWords"]["1"], {"m": "un", "f": "una"})

  def test_dialect_neutral_ids_and_forbidden_content(self) -> None:
    self.assertIsInstance(self.audio["clips"], dict)
    all_ids = [i["id"] for i in self.items] + [b["id"] for b in self.layout["buildings"]] + [r["id"] for r in self.rules] + list(self.signs) + list(self.audio["clips"])
    for ident in all_ids:
      low = ident.lower()
      for tok in BANNED_REGIONAL_ID_TOKENS:
        self.assertNotIn(tok, low, f"{ident} has {tok}")
    for r in self.rules:
      self.assertNotRegex(r["template"], r"<[^>]+>")
      if r.get("clipId"):
        self.assertNotRegex(r["template"], r"\{[^}]+\}", f"{r['id']} binds static clipId {r['clipId']} on templated text")
    for jp in list(PACK_DIR.glob("*.json")) + list((PACK_DIR / "rooms").glob("*.json")):
      raw = jp.read_text(encoding="utf-8")
      for pat, desc in FORBIDDEN_CONTENT_PATTERNS:
        self.assertIsNone(pat.search(raw), f"{desc} in {jp.name}")
    for cid, clip in self.audio["clips"].items():
      self.assertNotIn("{", clip["text"], cid)
      self.assertNotIn("}", clip["text"], cid)
      for t in re.findall(r"<[^>]+>", clip["text"]):
        self.assertIn(t, ALLOWED_INLINE_TAGS, f"{t} in {cid}")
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
    vis, stk = set(), [self.layout["nodes"][0]["id"]]
    while stk:
      c = stk.pop()
      if c not in vis:
        vis.add(c)
        stk.extend(adj[c] - vis)
    self.assertEqual(len(vis), len(self.layout["nodes"]))

    col = {ta["itemId"] for ta in self.rooms["colmado_interior"]["touchAreas"]}
    self.assertTrue({"item_chicken", "item_bun"} <= col)
    for rm in self.rooms.values():
      w, h = rm["sizeW"], rm["sizeH"]
      self.assertEqual((w, h), (216, 384))
      for ta in rm["touchAreas"]:
        self.assertIn(ta["itemId"], self.items_by_id)
        self.assertTrue(0 <= ta["x"] and 0 <= ta["y"] and ta["x"] + ta["w"] <= w and ta["y"] + ta["h"] <= h)
      for sa in rm["signAnchors"]:
        self.assertIn(sa["textKey"], self.signs)
        self.assertTrue(0 <= sa["x"] and 0 <= sa["y"] and sa["x"] + sa["w"] <= w and sa["y"] + sa["h"] <= h)

    self.assertEqual(len(self.npcs), 25)
    self.assertNotIn("coqui_mascota", {n["id"] for n in self.npcs})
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

    self.assertEqual(len(self.rules), 260)
    rids = {r["id"] for r in self.rules}
    self.assertIn("rule_wrong_item_bun", rids)
    self.assertIn("rule_need_hungry_offer", rids)
    self.assertTrue(any(r["criteria"].get("event") == "unrecognized" for r in self.rules))
    quiet_rules = [r for r in self.rules if r["criteria"].get("promptKind") == "quietChoice"]
    self.assertEqual(len(quiet_rules), 6)
    for qr in quiet_rules:
      self.assertNotIn("clipId", qr, qr["id"])
    rby = {r["id"]: r for r in self.rules}
    self.assertNotIn("clipId", rby["rule_need_hungry_prompt"])
    self.assertNotIn("fresco", rby["rule_need_hungry_prompt"]["template"])
    self.assertEqual(rby["p7_s1_und_10"]["criteria"].get("speaker"), "vecino")
    self.assertEqual(rby["p7_s10_und_07"]["criteria"].get("speaker"), "spouse_m")

  def test_drink_1_to_5_and_freetap_agreement(self) -> None:
    rby = {r["id"]: r for r in self.rules}
    self.assertNotIn("rule_shop_drink_measure", rby)
    for rid in ("rule_shop_drink_1_m", "rule_shop_drink_1_f", "rule_shop_drink_pl"):
      self.assertIn(rid, rby)

    drinks = [i for i in self.items if "drink" in i.get("tags", []) and "measurable" in i.get("tags", [])]
    self.assertGreaterEqual(len(drinks), 6)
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
    self.assertEqual(len(cnt), 150)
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
    self.assertEqual(len(tap), 57)
    for cid, c in tap:
      forms = self.items_by_id[f"item_{cid[4:]}"] ["forms"]
      art = forms["article"]
      self.assertIn(art, ("el", "la", "los", "las"))
      self.assertEqual(c["text"], f"{art} {forms['plural'] if art in ('los', 'las') else forms['singular']}", cid)

  def test_pr_idiom_dialogue_rules_tagged(self) -> None:
    tagged = [r for r in self.rules if "regional:pr" in r.get("tags", [])]
    self.assertGreaterEqual(len(tagged), 40)
    for r in self.rules:
      if PR_IDIOM_RX.search(r["template"]):
        self.assertEqual(r.get("tags"), ["regional:pr"], r["id"])

  def test_audio_manifest_cost_and_zero_spend(self) -> None:
    self.assertEqual(self.audio["languageCode"], "es-PR")
    self.assertEqual(self.audio["ttsCallsExecuted"], 0)
    self.assertTrue(self.audio["approvalRequired"])
    clips = self.audio["clips"]
    self.assertIsInstance(clips, dict)
    self.assertEqual(len(clips), 369)
    self.assertNotIn("nd_hungry_prompt", clips)
    self.assertFalse(any(cid.startswith("q_") for cid in clips))
    self.assertEqual(clips["p7_s1_u10"]["speakerId"], "vecino")
    self.assertEqual(clips["p7_s10_u07"]["speakerId"], "spouse_m")
    ce = self.audio["costEstimate"]
    self.assertEqual((ce["amountSpentUsd"], ce["clipCount"]), (0.0, 369))
    npcs = {n["id"]: n for n in self.npcs}
    for cid, c in clips.items():
      self.assertEqual(c["path"], f"audio/es-PR/{cid}.mp3", cid)
      sp = c["speakerId"]
      self.assertEqual(c["voiceId"], f"{sp}__es-PR", cid)
      self.assertEqual(c["voiceId"], npcs[sp]["voiceId"], cid)
    for r in self.rules:
      if r.get("clipId"):
        self.assertIn(r["clipId"], clips)
        if r["criteria"].get("speaker"):
          self.assertEqual(clips[r["clipId"]]["speakerId"], r["criteria"]["speaker"], r["id"])
    self.assertEqual(ce["totalDurationSec"], round(sum(c["metadata"]["dur"] for c in clips.values()), 2))
    self.assertEqual(ce["totalInputTokens"], sum(c["metadata"]["tok"] for c in clips.values()))
    self.assertEqual(ce["batchWithRetakeBufferUsd2026"], round(((ce["totalInputTokens"] / 1_000_000) * 0.25 + (ce["totalAudioOutputTokens"] / 1_000_000) * 4.50) * 1.25, 4))

  def test_dart_loader_verifier(self) -> None:
    res = subprocess.run(["dart", "run", "--packages=coqui/.dart_tool/package_config.json", "content/town/es/verify_with_loader.dart"], cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    self.assertEqual(res.returncode, 0, res.stdout + res.stderr)


if __name__ == "__main__":
  unittest.main(verbosity=2)
