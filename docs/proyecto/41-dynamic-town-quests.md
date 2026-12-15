# 41. Voiced Dynamic Town Quests: design, architecture and price

Written Dec 13, 2026; updated Dec 15, 2026 after 3-model architecture review (Carbon, Fable 5.2, Astra 6.3) and Salim's product rulings. No LLM/TTS API call and no spend in this document. Nothing paid runs until Salim approves Section 11.

## Salim's words

- *(Dec 13, 2026)* "is it possible to integrate an llm into the game so that quests and actions are dynamic to the players words?"
- *(Dec 13, 2026)* "the problem i considered that should be solved is when a learner primarily uses other tools in the app then drops into the game, if its scripted, they will just be bored and have nothing to do"
- *(Dec 13, 2026)* "i dont understand how prerecorded would work. to me in needs to be voiced."
- *(Dec 13, 2026)* "i dont think A1 works as scripted as you run into the same problem, people may know words and not want to bother with A1 scripts they already know."
- *(Dec 15, 2026)* "that progress needs one record in the entire app. if the town save progress separate its completely useless."
- *(Dec 15, 2026)* "voices is not that big a deal right now because likely if i get the google cloud grant api will move to the company account. so the biggest thing right now is having it able to test and easily swapable for new voices at anytime. that should ALWAYS be the case since there's different language."
- *(Dec 15, 2026)* "Beginning is super simple. we first prove out these current quests. the first couple quests are also what's going to be free. then thats the formula for all new generates quests. aint that complicated. then we need to develop the same for A2 and B levels."
- *(Dec 15, 2026)* "Google Cloud is the obviously choice. we are already on TTS, probably going to use Firebase for auth, and they have generous credit grants."
- *(Dec 15, 2026)* On dynamic Town quests built from saved Video/Book/Palabras words counting toward the daily Town streak: "yo obviously"

> [!IMPORTANT]
> **Policy override note:** Once approved by Salim in Section 11, this design overrides the "No LLM in the Town" / "no on-demand audio" rules in [`28-town-epics.md`](28-town-epics.md), [`37-llm-generation.md`](37-llm-generation.md), [`31-town-cast-voices.md`](31-town-cast-voices.md) §1.4, `feature_town/AGENTS.md`, and `coqui_platform/AGENTS.md`. Every other standing guardrail remains locked: zero pet names (`mi amor`, `nene`, `nena`, `papi`, `mijo`, `cariño`), zero honor-system buttons, zero machine-translated lesson pages, deterministic SRS grading in Dart, `historia/cuentos/` untouched, API keys on our Google Cloud Run backend only, and hard daily/monthly spend caps.

---

## 1. The short answer

Every surface in Coquí (**Town**, **Videos**, **Biblioteca**, **Palabras**, **Repaso**, **Hablar**, **Level Check**) must read and write **one single word-progress record** per language (`ProgressStore` per skill: `ear`, `read`, `mouth` + `AddedWordsProgressStore`).

Once the first few **free A1 starter quests** are proven, that exact quest formula powers dynamically generated, fully voiced quests across the Town—and we then develop the same proven formula for **A2** and **B1/B2**:

| What happens | How it works | Usual cost (Dec 2026) | Usual cost (Jan 2027+) | Hard max (Jan 2027+) |
| --- | --- | --- | --- | --- |
| Learner drops into Town needing a quest | **Google Cloud Run** server makes **1 LLM call** to fill in natural Puerto Rican Spanish story/dialogue around app-selected pass rules + voices its 4–6 lines via `gemini-3.8-flash-tts` and converts to compact MP3s | **$0.016** (Hydrogen) / **$0.006** (Haiku) | **$0.020** (Hydrogen) / **$0.010** (Haiku) | **$0.067** (Hydrogen) / **$0.022** (Haiku) |
| Playing, re-listening, or going offline mid-quest | Cached quest JSON + MP3s run locally on device (IndexedDB on Web; app-support storage on iOS/Android) with 0 ms latency | **$0** | **$0** | **$0** |
| Offline or at daily/monthly spend cap | Graceful fallback to local Town interactions | **$0** | **$0** | **$0** |

- **Backend (locked Dec 15):** **Google Cloud** (**Cloud Run** + **Cloud Storage** + **Firestore** + **Firebase Auth** + Gemini LLM & Gemini 3.8 Flash TTS) — one company account, covered by Google Cloud startup credits, able to run native MP3 audio conversion cleanly, with transactional Firestore spending caps and a direct path to hosting a custom fine-tuned language-teaching model later.
- **Default LLM:** **Gemini 4 Hydrogen** (`gemini-4-hydrogen`), validated first by a **blind Puerto Rican Spanish test** against **Claude Haiku 5.5** (`claude-haiku-5-5`) and **Claude Sonnet 5.5** (`claude-sonnet-5-5`) capped at **≤ $0.288** JSON + **≤ $0.005** 1-line TTS check = **≤ $0.293 combined** (Section 6).
- **Voices:** **Swappable voice config table** (`character + language + dialect -> voice_id + speed`) on the server so moving to a company Google Cloud account or adding/swapping voices for any language is a 1-file config swap. Abuela's live voice is kept (with faster pacing).

---

## 2. How it plays (proven quest formula, A1 → B2)

### Simple rollout progression
1. **Free A1 starter quests first:** Prove out the first few A1 quests (these also serve as the free tier and offline onboarding). Make sure they skip words the learner already knows.
2. **Dynamic quests using that exact formula:** Once proven, use the same beat structure to generate voiced quests dynamically from the learner's real `ProgressStore` + `AddedWordsProgressStore` words (skipping mastered words, targeting due/recent words from Videos, Biblioteca, Palabras, Repaso, and Level Check gaps).
3. **A2 and B1/B2 formulas next:** Develop the same proven quest templates for A2 (independent errands, multi-room situations) and B1/B2 (once high-frequency B1/B2 fluency word lists are added; until then, advanced learners practice their saved/due vocabulary and richer conversational tasks in existing rooms).

### App owns pass rules & grading; AI writes the story & voiced dialogue
The app never lets the LLM invent fake items, fake rooms, or self-grade quizzes:

1. **The app selects** from the unified `ProgressStore` + unlocked `TownPack` capabilities:
   - **1–3 target words** (prioritizing due/recent `AddedWord`s and due course words, never repeating already-mastered words unnecessarily),
   - **Real rooms, clickable props, and voiced NPCs** (never casting unvoiced NPCs or nonexistent props), and
   - **The exact pass condition per beat** (e.g., Step 1: tap `prop_stove` in `family_house_kitchen`; Step 2: walk to `colmado_interior` and speak `"aceite"`; Step 3: return to `abuela`).
2. **The AI writes** the creative storyline, character motivation, and short natural Puerto Rican Spanish lines (3–6 lines total) around those fixed pass rules.
3. **The engine validates and grades deterministically** inside `TownWorldEngine` (one grading door, one active room interaction owner):
   - Tapping a choice in Quiet Mode **never** awards `Skill.mouth` (speaking) credit.
   - Finishing **any** dynamic Town quest—including quests practicing words saved from Videos, Books, or Palabras—counts toward the learner's **daily Town streak**.

---

## 3. Bounded `DynamicQuest` schema & deterministic validator

The backend validates every quest **before** running TTS, and the app validates again before accepting:

### Allowed beat kinds (fixed engine enum)
| `kind` | What the learner does | Skill graded (max 1 word/beat) | Works without a 3D prop? |
| --- | --- | --- | --- |
| `model_prop` | Beginner "show first" beat: NPC walks to prop, points/highlights, names it (impossible to fail) | Exposure / intro only | Uses existing room props |
| `go_to_room` | Walks or travels to a real unlocked `roomId` | None (navigation) | Yes |
| `talk_to_npc` | Taps `npcId` in `roomId`, hears voiced line | None (or `ear`/`read` if verified choice) | Yes |
| `tap_prop` | Hears voiced clue from `npcId`, taps real `touchAreaId` in `roomId` | `ear` | Uses existing room props |
| `speak_word` | Hears `npcId`, speaks target word/phrase via `SpeechListener` (at A1 Quiet mode, swaps to physical `tap_prop`; at A2+ Quiet mode, ungraded/receptive reply choice) | `mouth` (only on real verified speech) | Yes |
| `choose_reply` | A2+ only: hears `npcId`, picks 1 of 2–3 short Spanish replies | `ear` / `read` (or ungraded banter) | Yes |

### Strict deterministic checks (zero second LLM)
1. **Reachable capabilities only:** Every `roomId`, `buildingId`, `npcId`, and `touchAreaId` exists in the pre-filtered reachable capabilities snapshot sent by the app. Active quest NPCs stay pinned in their quest rooms (no nighttime disappearing acts).
2. **One due word per beat:** Checked across actual generated line text, not just metadata (`assertMaxOneDueWord`).
3. **Short captions:** A1 ≤ 7 words; A2–B2 ≤ 12 words (≤ 2 rows at 360 px width); 3–6 total lines per quest.
4. **Dialect & content rules (per-language pack config):** Zero banned pet names, zero *vosotros*, zero English inside Spanish lines, no dating themes, nothing religious.
5. **Retry rule:** At most 1 repair attempt naming exact failed rules. TTS **never** runs on a failed draft.

---

## 4. Voice synthesis, swappable cast table & cross-platform caching

Every quest line is genuinely voiced—never shown silent:

1. **Swappable voice table (server config, never hardcoded):** Maps `(characterId, language, dialect) -> { providerVoiceId, speed, stylePreset }`. Moving to a company Google Cloud account, speeding up Abuela's live voice, or adding French/Arabic voices is a single config update—zero app rebuild. Only NPCs with active entries in this table are eligible to be cast in quests.
2. **MP3 conversion on Cloud Run:** Because Cloud Run runs a real container, it converts raw `gemini-3.8-flash-tts` audio (PCM/WAV) into compact **24 kHz mono 48 kbps MP3s** (~15–25 KB/line, ~100 KB per quest) that play reliably on Safari Web Audio, iOS `just_audio`, and Android `just_audio` (no Opus container issues).
3. **Atomic delivery & permanent device cache:**
   - Cloud Run returns the validated quest JSON + its MP3 clips together in **one atomic response** (or fails cleanly if any line fails TTS—never half-voiced).
   - **Phones (iOS/Android):** Stored in permanent app-support storage (`getApplicationSupportDirectory()`, never purgeable `systemTemp`) with a 50 MB LRU cap.
   - **Web:** Stored in **IndexedDB** (`package:web`, 50 MB compressed LRU cap), with decoded Web Audio `AudioBuffer` RAM capped (e.g., 24 buffers LRU) so mobile Safari never runs out of memory.
   - **Playback integrity:** `RoomAudioChannel` never silently advances past a missing/failed dynamic quest voice clip.

---

## 5. Exact cost math (LLM + Voice)

### Token budgets enforced by Cloud Run + Firestore

| Stage | Usual per quest | Hard cap per try | Max tries |
| --- | --- | --- | --- |
| **LLM (quest JSON)** | `2,500` in / `1,000` out (incl. thinking) | `5,000` in / `2,200` out | 2 |
| **TTS (`gemini-3.8-flash-tts`)** | `300` text in / `500` audio out (~5 lines × ~2.4s) | `600` text in / `1,000` audio out *(whole-quest total, not per clip)* | 1 (only after JSON validates) |

### Combined cost per fully voiced 3-step quest (rates verified Dec 13, 2026)

| Model + Gemini 3.8 Flash TTS | Dec 2026 (usual / max) | Jan 2027+ (usual / max) | Voiced quests per $10/month (2027 usual) |
| --- | --- | --- | --- |
| **Claude Haiku 5.5** (`$0.10/$0.50`) + TTS | `$0.006 / $0.013` | `$0.010 / $0.022` | **~1,000 quests** (~33/day) |
| **Gemini 4 Hydrogen** (`$1.50/$7.50`) + TTS *(default)* | **`$0.016 / $0.058`** | **`$0.020 / $0.067`** | **~500 quests** (~16/day) |
| **Claude Sonnet 5.5** (`$2.00/$10.00`) + TTS | `$0.020 / $0.074` | `$0.024 / $0.083` | **~415 quests** (~13/day) |

---

## 6. Blind Puerto Rican Spanish test & 1-line TTS smoke check (≤ $0.293 combined hard max)

Before building live LLM integration, run **5 realistic learner snapshots** across **3 models** (**Gemini 4 Hydrogen**, **Claude Haiku 5.5**, **Claude Sonnet 5.5**) — **15 quests total, 1 try each, JSON only (no TTS)**, with max output capped at **2,200 tokens** (`$0.120` Hydrogen + `$0.008` Haiku + `$0.160` Sonnet = **$0.288 theoretical maximum**, strictly under `$0.30`):

1. True A1 beginner (0 known words, Family House with Mamá)
2. Mid-A1 learner who already knows 40% of A1 from Biblioteca + saved YouTube words
3. A2 learner with Palabras goal-pack words
4. A2 learner with abstract/book words (no 3D prop in Town)
5. B1 Level-Check learner with due/saved vocabulary

Plus a **1-line live TTS smoke test** through Cloud Run (capped at `200` text input + `250` audio output tokens, 1 try: **$0.0024** Dec 2026 / **$0.0047** Jan 2027+, hard-capped at **$0.005**) to verify MP3 playback on Safari, iOS, and Android. **Combined Gate A hard ceiling: `$0.288 + $0.005 = $0.293`** (strictly under `$0.30`).

---

## 7. Backend architecture, auth, privacy & spend locks (Google Cloud)

- **Unified service (`POST /v1/generate` on Google Cloud Run):** Serves `townQuest` alongside `37-llm-generation.md`'s `story`, `goalPack`, and `wordPicture` (note: word pictures draw via a pure-Canvas `CustomPainter` in `coqui_ui`, since `coqui_pixel` has been retired; story coverage counts *unique* known vs. unknown words).
- **Auth:** **Firebase Auth** ID token verified on Cloud Run (replaces ad-hoc tester codes once wired).
- **Atomic spend locks (Firestore transaction, integer cents):**
  - Per learner/day: **5 voiced quests/day** (configurable).
  - Global caps: **$2.00/day** and **$10.00/month** (shared across all 4 generation kinds), with idempotency keys so retries never double-charge and failing closed if Firestore is unreachable.
- **Keys:** Stored only in Google Cloud Secret Manager (`GOOGLE_AI_API_KEY` / Vertex AI service account; `ANTHROPIC_API_KEY` only if Haiku/Sonnet wins). Never in Git, app binary, Drive, or logs.
- **Privacy & future NSF Phase I custom-LLM readiness:** Never log user IDs, raw typed goals, book passages, or video URLs. Fix a clean, opt-in zero-PII verifier verdict schema (`kind`, `lang`, `dialect`, `cefr`, `validatorFlags`, `failedRuleCodes`) for future consent-cleared distillation research (NSF SBIR 26-510).

---

## 8. Immediate `$0` Prep & Cleanup (Before Any AI/Spend)

All three architecture reviewers converged on these `$0` fixes that improve Coquí immediately and prepare the codebase cleanly:

1. **`lane:coqui_progress`:** Fix `PalabrasAddedWords` mixed-case SRS split bug (`'Aceite'` vs. `'aceite'`) so every word has one canonical progress record across the whole app.
2. **`lane:feature_check`:** Wire Level Check results (`CheckStateStore.saveResult`) to word-level placement (`presumeSpread`) so placed learners aren't treated as 0-word beginners.
3. **`lane:coqui_world`:** Unify Town SRS grading behind one engine grading door, align `TownEncounterHandler` NPC presence with room + timeBlock, add non-pack `AddedWord` speaking/matching support, and ensure dynamic quests credit the daily Town streak.
4. **`lane:feature_library`:** Fix story reading coverage to count unique known vs. unique unknown words (stop penalizing repeated occurrences of a target new word).
5. **`lane:content`:** Stop Town NPCs from disappearing at night (`npcs.json`), add clickable props/touch areas to the 6 empty adult rooms (`bank_lobby`, `clinic_reception`, `clothing_shop_interior`, `garage_bay`, `pharmacy_counter`, `workplace_office`), and reconcile the swappable cast voice config table (keeping Abuela's live voice + noting faster pacing; `$0` TTS).
6. **`lane:coqui_platform`:** Build `$0` offline-tested cross-platform local audio clip storage (Web IndexedDB + mobile `getApplicationSupportDirectory()` + 50 MB LRU + Web Audio decoded buffer RAM LRU cap).
7. **`lane:app`:** Clean up Town dual-save flag merging (`AppTownEngine` unified save), pass `phoneVoice` into `TownHostScreen._servicesFor`, and align Town + shell service wiring.
8. **`lane:feature_town`:** Route all Town progress writes through the single engine grading door, make `FamilyHouseScript` skip already-known words, enforce one active room interaction owner, resolve `AddedWord.meaning` on subtitle word taps, and add explicit audio success/failure outcomes in `RoomAudioChannel`.

---

## 9. Stage 1 Build Order (After Salim's Gate A & Gate B Sign-Off)

One story per lane, gated behind `--dart-define=COQUI_GENERATE_URL=...`:
1. `tool` — Gate A blind 15-quest PR Spanish test (`≤ $0.288`) + shared Dart/JS validator fixture suite.
2. `coqui_contracts` *(Claude sign-off)* — `DynamicQuest` types, `QuestRequestSpec`, validator, and quest engine commands/events.
3. `coqui_wiring` + `coqui_testing` — Optional `Services.townQuests` + `FakeTownQuestService`.
4. `coqui_platform` — Google Cloud Run `POST /v1/generate` service (`townQuest` + Firestore atomic budget + swappable voice table + MP3 conversion + fake-mode tests) & Flutter client.
5. `coqui_world` — `TownQuestSelector` + `TownQuestRunner` (app-selected pass rules, deterministic SRS grading, daily streak credit, NPC room pinning).
6. `feature_town` — Non-blocking quest director, voiced playback, beat UI.
7. `app` — Wire `COQUI_GENERATE_URL` + Firebase Auth into `TownHostScreen` and `CoquiApp`.

---

## 10. Deferred (Stage 2 & NSF SBIR 26-510 Phase I)

- Live per-turn free-speech branching mid-quest.
- B1/B2 vocabulary packs (after Deep Research fluency lists are finalized) and French/Arabic dynamic quests.
- Opt-in consent-cleared verifier trajectory collection and compact custom language-teaching model distillation.

---

## 11. Salim's approval gates

Nothing paid runs until you explicitly approve:

- [ ] **Gate A — Blind test + 1-line TTS check (≤ $0.293 combined hard max: ≤ $0.288 JSON + ≤ $0.005 TTS):** Run the 15-quest blind test comparing **Gemini 4 Hydrogen**, **Claude Haiku 5.5**, and **Claude Sonnet 5.5** plus 1 live TTS line to verify Safari/iOS/Android MP3 playback.
- [ ] **Gate B — Stage 1 build ($2.00/day, $10.00/month cap on Google Cloud Run):** Build Voiced Dynamic Town Quests on the blind-test winner + Gemini 3.8 Flash TTS.
- [ ] **Changes requested:** ______
