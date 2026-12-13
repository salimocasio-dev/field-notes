# Coquí: The Town (A1–B2) — Epics & Stories

Derived from Drive doc **`20 The Town (A1–B2): draft spec`** (Dec 1, 2026) and Salim's Dec 1 approvals/overrides, reconciled with `main` (`coqui_contracts`, `coqui_progress`, `coqui_pixel` `#403` `frame: 2`, `coqui_ui` Noche tokens, `tools/lanes.json`) plus the 114 Meshy 3D assets in `7 Town Assets (Meshy)/`.

> [!IMPORTANT]
> **Approved by Salim (Dec 1, 2026; A1-First Override Dec 2, 2026).** Live tracking lives exclusively on GitHub Issues (`salimocasio-dev/field-notes`). Issue numbers are written next to each epic and story below.

> [!NOTE]
> **Rendering superseded (Dec 13, 2026, Epic #1393):** Salim removed pixelation and `coqui_pixel` (*"I'd like to remove it completely. its useless"*). Wherever this page prescribes `coqui_pixel`, `PpEngine`, `PixelView`, `frame: 2`, 14 fps, whole-number scaling or pixel sprites for the Town, read smooth, anti-aliased GPU Flutter `Canvas` rendering at up to 60 fps with the existing HD sprites and props (page 34, §0.7). The T2 engine stories below are kept as history.

---

## Part 1: Standing Town Rules (Every PR Must Hold These)

> [!NOTE]
> **Salim's Dec 1 & Dec 2, 2026 Overrides (supersede `20 The Town (A1–B2): draft spec` where they disagree):**
> - **A1 First inside the Unified Town (Dec 2, 2026 Override):** `"there are no learners. its just me. A1 comes firrst."` / `"A1 inside the new town. reworks to fit the new design. as long as we can still use the frensh proof it can still go"`. Because there are no external learners, `T7` (A1 Kid + Mamá inside the unified Town world; see [`docs/proyecto/32-a1-in-town-spec.md`](32-a1-in-town-spec.md)) comes **first** ahead of A2 expansion. `T5.3` (`#544`) wires Town directly as the primary A1-first experience (keeping the language switcher for `es`, French `#542`, and Arabic `#543` proof packs), and legacy `feature_story` / `coqui_scenes` retirement follows once Salim confirms A1-in-Town parity.
> - **One Coherent Connected Town (no random island / no separate A1 "place" model):** The world is a single small town with a real, coherent street structure where you walk/drive/ride between buildings. A1 plays in the **exact same town** as A2, B1, and B2 — most buildings and interactions are simply locked/word-gated until A2+. Do not rework legacy A1 `coqui_scenes`.
> - **Meshy 3D Assets are the visual pipeline:** Draft Section 10's "people drawn in code" is superseded. Characters, gear, vehicles, animals, props, and landmarks use Meshy GLBs (`7 Town Assets (Meshy)/`) pre-baked into pixel sprites.
> - **Google Gemini 3.8 Flash TTS + Voice Design for every character:** Use **`gemini-3.8-flash-tts`** + the Voice Design API (`/v1beta/voices`) for **all** Town characters (including Mamá — re-recording lines for cohesive acting, custom voices, and Puerto Rican accent control across Spanish, French, and Arabic). Still **never** touch `historia/cuentos/` and **never** run a paid batch without showing exact cost and getting Salim's yes.
> - **Both French and Arabic proof packs in v1:** Test both `fr` and `ar` packs (Arabic tests RTL + non-Latin script; French tests Latin elision/liaison/gender).
> - **Speech gate & `1–5` audio locked:** Platform speech stays if wrong-word false accepts < 5% (< 1 in 20) and clear right-word accepts ≥ 85% (with garbled audio → `"¿Perdón?"`, never a miss). Record natural short phrases for `1–5` counts (never stitched), only after Salim approves exact cost.

1. **One coherent small town, A1 to B2.** The town has one real street/neighborhood structure that you walk, ride, or drive through — never an abstract island of disconnected places. Buildings and interactions open up by `CefrLevel` (`a1`, `a2`, `b1`, `b2`) and known words. Pack items declare `ItemKind` (`word`, `phrase`, `pattern`), tracked in the same `WordRecord` so B1/B2 drop in without save migrations.
2. **Engine knows no language.** Zero Spanish text, zero clip IDs, and zero Spanish-specific grammar rules in `coqui_world`, `coqui_pixel`, or `feature_town`. All words, morphological forms, synonyms, number-word maps, dialogue rules, and signs live in language packs (`coqui_content` / `content/`).
3. **100% deterministic simulation.** All time comes from injected `Clock`; all randomness comes from injected `Rng` (`Mulberry32`). Never use `DateTime.now()` or `dart:math` `Random` inside `coqui_world` or `coqui_progress`. Day boundaries use UTC day keys consistently (fixing the local-vs-UTC mismatch in `_nextMorning`).
4. **No LLM, no "I said it", no translation, no death, no XP.**
   - Town speech understanding uses zero LLMs.
   - No honor-system / self-report buttons.
   - Nothing is translated inside the town (even in Quiet mode: A2+ reply bubbles are Spanish-only, give zero credit, and never appear at A1).
   - No bars or numbers on screen for needs; no overdue counts on the town map.
   - Passing out from slump costs zero money, zero words, and zero items.
5. **Memory & grading invariants.**
   - Only `met` words create needs (free taps and ambient chatter are never tracked).
   - Meeting a word requires acting on it + one same-session re-check before spacing takes over.
   - **Max 1 due word per graded line** (enforced by pack validator and runtime assertion).
   - Early right answers scale `gap` proportionally to elapsed wait fraction; same-real-day right answers change nothing; clean misses always count fully (`gap / 3`, 3 misses park 7 days).
   - ASR failure (`"¿Perdón?"`), repeat requests, and walking away are **never** misses.
   - Speaking uses **top-1 guess only**; a speaking miss never touches `ear`; a word is "fully learned" only once spoken (`mouth` passed).
   - Long-session binges never trigger an unfair slump the next day when normal daily needs are met.
6. **Puerto Rican Spanish pack & A2 Research Syllabus (final — see `docs/proyecto/30-a2-pr-lexicon.md`).**
   - Everyday Puerto Rican Spanish everywhere in the Spanish pack (including all PR A2 words, `coger`, **ustedes** only — never *vosotros* — and **pretérito indefinido** + **imperfecto** for A2 active speaking; *pretérito perfecto* receptive-only until B1).
   - **Authoritative audited A2 syllabus (`docs/proyecto/30-a2-pr-lexicon.md`):** **426 net new A2 SRS items** across **10 situations (`S1`–`S10`)** in dependency order = **364** genuinely new core lexical/phrase items (after deduplicating 135 A1 overlaps against `02-all-40-scenes.md` and removing `#498 salir con alguien` per Salim's no-dating rule, with `#453 el novio / la novia` scoped to fiancé(e)/groom & bride) + **14** PCIC A1 gap-audit words missing from A1 (`ayer, segundo, tercero, cero, mil, alguno, ninguno, restaurante, hijo, hija, ayudar, edad, nacionalidad, idioma`) + **48** standalone irregular past, imperfect, and polite-request verb forms (`ItemKind.verbForm`: **34 Active** speaking + **14 Receptive-first**).
   - **Receptive vs. productive tiering:** Target **100% listening & reading** across all 426 new A2 items and **60%–70% active speaking** (`SpeakingTier.active`: **256–298** items including all 34 active irregular verb forms, all 43 kept set phrases, all 24 S2 small words/connectors, core verbs, and high-frequency concrete nouns); keep the remaining **30%–40%** (`SpeakingTier.receptiveFirst`: **128–170** items including the 14 receptive-first verb forms + specialized/late-A2 nouns) in listening/reading before prompting spoken production. Default for non-A2 items when omitted in JSON: `speakingTier = SpeakingTier.active`, `isFalseFriend = false`.
   - Synonym pairs (`espejuelos`/`gafas`, `traje`/`vestido`, plus the 45 `PR Confirm = Yes` pairs in page 30) accept either spoken variant (townspeople use PR defaults); `cabello` stands alone; 33 false friends carry `isFalseFriend: true`. B1/B2 draw from Instituto Cervantes *Plan curricular* adapted to everyday PR Spanish.
7. **Visuals & Noche conformance.**
   - Drawn on Flutter's GPU `Canvas` at up to 60 fps (Dec 13, 2026; was `coqui_pixel` `frame: 2`, integer scaling, 14 fps) **gated on passing the Phone Speed Test (`T2.3`)**.
   - Nothing new builds on legacy `coqui_scenes` or the old 3,100-line Sheet reader. Rooms are data-driven files (spots, touch areas, sign anchors, walkable floor).
   - Sign text is rendered as sharp Flutter text (`NocheType.forScript` + RTL `Directionality`) overlaid on the room picture — never a pixel font.
   - Zero raw `Color(0x...)`, `fontFamily:`, or `fontSize:` outside `coqui_ui`; use `package:material_ui/material_ui.dart` (never `package:flutter/material.dart`).
8. **Lane & spend guardrails.**
   - One story = one package/lane (`check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh`).
   - Never modify `coqui_contracts` from a feature lane (file a request in `coqui/requests/`; `coqui_contracts` changes require Claude sign-off + cross-company review).
   - **Never touch `historia/cuentos/`** and **never spend money/credits** (Google/Gemini TTS, Azure, ElevenLabs, Meshy) without Salim's explicit approval of the exact cost.
   - Ship A1-first inside the unified Town world (`T7` `#646`/`#648`/`#649` + `T5.3` `#544`); retire legacy `feature_story` / `coqui_scenes` in a clean follow-up once Salim confirms A1-in-Town parity.

---

## Part 2: New Packages, Lanes & Parallel Waves

### New Packages (Registered in `T0.2`)

Matches Coquí's existing boundary architecture: features never import `coqui_world` directly — they depend on `coqui_contracts` interfaces wired by `app` via `coqui_wiring`.

| Package | Kind | May depend on | Dev only | New Lane |
| --- | --- | --- | --- | --- |
| `coqui_world` | pure Dart | `coqui_contracts`, `collection` | `lints`, `test`, `coqui_progress` *(test-only for 30-day sim!)* | `lane:coqui_world` |
| `feature_town` | Flutter | `coqui_contracts`, `coqui_ui`, `coqui_wiring`, `material_ui` (`coqui_pixel` until `#1400` removes it) | `coqui_testing`, `flutter_lints`, `flutter_test` | `lane:feature_town` |

> [!NOTE]
> Keeping `coqui_progress` as a **`dev_dependency` only** on `coqui_world` lets the 30-day simulation (`T1.3`) test `coqui_world` directly against the **real** `PalabrasStore` scheduler while keeping `coqui_world/lib/` strictly coupled only to `coqui_contracts`'s `ProgressStore` interface.

### Parallel Execution Plan

```mermaid
flowchart TD
    T01["T0.1 Contracts (coqui_contracts)"]
    T02["T0.2 Register coqui_world & feature_town (tool)"]
    T03["T0.3 Scheduler Upgrades (coqui_progress)"]
    T04["T0.4 Town Fakes (coqui_testing)"]

    T11["T1.1 Clocks, Needs, Slump, Economy (coqui_world)"]
    T12["T1.2 Interactions, Speech Match, Plans (coqui_world)"]
    T13["T1.3 30-Day Simulation Suite (coqui_world)"]

    T21["T2.1 Pixel v2 & Room Layout (coqui_pixel)"]
    T22["T2.2 PixelView Coalescing & Seams (coqui_wiring)"]
    T23["T2.3 GATE: Phone Speed Test (app)"]
    T24["T2.4 Meshy Sprite Baker (tool)"]

    T31["T3.1 Top-1 Speech & Confidence (coqui_platform)"]
    T32["T3.2 GATE: Real-Learner Speech Test (tool)"]

    T41["T4.1 Town UI Kit & Goldens (design)"]
    T42["T4.2 Character Creator (feature_town)"]

    T51["T5.1 Home & El Colmado (feature_town)"]
    T52["T5.2 Town Map, 3rd Place & Sleep (feature_town)"]
    T53["T5.3 Wire A1-First Town into App (app)"]

    T60["T6.0 Cast Bible & Voice Map (docs)"]
    T61["T6.1 L4D2 Dialogue & Slot Renderer (coqui_world)"]
    T62["T6.2 Town Pack Loader & Validator (coqui_content)"]
    T63["T6.3 PR Spanish v1 Pack (content)"]
    T64a["T6.4a Tiny French Proof Pack (content)"]
    T64b["T6.4b Tiny Arabic Proof Pack (content)"]

    T71["T7.1 A1-in-Town Spec (docs, #646)"]
    T72["T7.2 A1 Spanish Pack Layer (content, #648)"]
    T73["T7.3 Kid + Mamá Mode (feature_town, #649)"]
    T8["Epic T8: A2->B1->B2 Life Arcs (Post-A1/v1 backlog)"]

    T01 --> T03
    T01 --> T04
    T01 --> T11
    T01 --> T21
    T01 --> T22
    T01 --> T31
    T01 --> T41
    T01 --> T62

    T02 --> T11
    T11 --> T12
    T12 --> T13
    T03 --> T13

    T21 --> T23
    T22 --> T23

    T31 --> T32

    T04 --> T42
    T24 --> T42
    T41 --> T42

    T13 --> T51
    T23 --> T51
    T32 --> T51
    T42 --> T51
    T51 --> T52

    T12 --> T61
    T60 --> T63
    T60 --> T71
    T62 --> T63
    T62 --> T64a
    T62 --> T64b

    T71 --> T72
    T62 --> T72
    T63 --> T72
    T71 --> T73
    T51 --> T73

    T72 --> T53
    T73 --> T53
    T52 --> T53
    T61 --> T53
    T64a --> T53
    T64b --> T53
    T53 --> T8
```

### Wave Summary (Max Parallelism Across Agents)

| Wave | Stories Running in Parallel | Distinct Lanes | Gate at End of Wave |
| --- | --- | --- | --- |
| **Wave 0** | `T0.1` (`#521` Contracts) + `T0.2` (`#522` Scaffolding) + `T2.4` (`#531` Meshy Baker, queued after `T0.2` on `lane:tool`) + `T6.0` (`#538` Cast Bible & Gemini 3.8 TTS Voice Map) | `coqui_contracts`, `tool`, `docs` | Contracts merged (Claude sign-off); new lanes live; Cast/Voice map approved |
| **Wave 1** | `T0.3`, `T0.4`, `T2.1`, `T2.2`, `T3.1`, `T4.1`, `T6.2` | 7 independent lanes! | Scheduler + pixel v2 + speech + UI kit + pack loader ready |
| **Wave 2 (Go/No-Go)** | `T1.1→T1.2→T1.3` (30-day sim), `T2.3` (Phone speed test), `T3.2` (Speech test), `T6.3` (ES pack), `T6.4a` (FR pack), `T6.4b` (AR pack), `T7.1` (`#646` A1-in-Town Spec) | `coqui_world`, `app`, `tool`, `content`, `docs` | **3 hard gates pass** + `T7.1` A1-in-Town spec approved |
| **Wave 3** | `T4.2` (Character Creator), `T6.1` (L4D2 Dialogue), `T5.1` (Home + El colmado), `T7.2` (`#648` A1 Content Pack Layer — waits for `T7.1` + `T6.2` + `T6.3`) | `feature_town`, `coqui_world`, `content` | Core rooms playable + A1 Spanish content layer validated |
| **Wave 4 (A1-First Launch)** | `T5.2` (Map + 3rd place + sleep) & `T7.3` (`#649` Kid + Mamá & grow-up transition — waits for `T7.1` + `T5.1`, serialized with `T5.2` on `lane:feature_town`) → `T5.3` (`#544` Direct A1-first app wiring w/ `es`/`fr`/`ar` switcher) | `feature_town`, `app` | **A1-first Town complete** on Salim's phone (`fr`/`ar` proof packs intact); legacy A1 retirement follows parity check |
| **Post-A1/v1 Backlog** | `T8` (A2→B1→B2 life arcs & full A2 expansion) | — | Opens after A1-first Town ships and Salim says go |

---

## Part 3: Epics & Agent-Ready Stories

---

### Epic T0. Foundation: Contracts, Scheduler & Scaffolding (#512)

Unlocks every Town lane in parallel. Nothing in `coqui_world` or `feature_town` starts until `T0.1` and `T0.2` land.

---

#### T0.1 `coqui_contracts`: Town world, pack, reading skill & top-1 speech contracts (#521)

- **Labels:** `type:story`, `agent:claude`, `lane:coqui_contracts`, `status:ready`
- **Branch:** `contracts/town-foundation` (Claude sign-off + cross-company review; no auto-merge)
- **Waits for:** Nothing (file request in `coqui/requests/` first if triggered from outside)

**Salim's words**
> "Lock the basics in coqui_contracts (through coqui/requests, Claude sign-off): the world's commands and save format with a version number; the pack format (forms, item kind, level); a reading skill record; the early-practice, same-day and miss rules. Clock and random numbers already exist."

**What to build**
1. **Reading skill & extended progress hooks (`progress.dart`):**
   - Add `Skill.read` to `enum Skill { ear, mouth, read }`.
   - Add optional lazy `SkillRecord? read` to `WordRecord` (omitted from `toJson()` when null/untouched so existing A1 JSON saves stay byte-identical).
   - Add optional `TownProgressStore` interface + extension on `ProgressStore` (matching `CallProgressStore` / `LanguageProgressStore` pattern so no existing store breaks):
     - `bool isMet(String w)` / `bool needsSessionRecheck(String w)` / `void markMet(String w)`
     - `bool isFullyLearned(String w)` (true iff `mouth` passed; hearing or quiet mode alone is never true)
     - `void presumeSpread(List<String> words, List<String> stories, List<Object?> log, {required Rng rng, int minDays = 14, int maxDays = 21})`
2. **Speech confidence (`speech.dart`):**
   - Add optional `double? confidence` (0.0–1.0, null when unavailable) and `String? get topGuess => alternatives.isEmpty ? null : alternatives.first` to `SpeechResult`.
3. **Town pack & world contracts (new `lib/src/town.dart`, exported from `coqui_contracts.dart`):**
   - `enum CefrLevel { a1, a2, b1, b2 }`
   - `enum ItemKind { word, phrase, pattern, verbForm }` (supports the 48 standalone irregular past/imperfect/polite verb forms from `docs/proyecto/30-a2-pr-lexicon.md`)
   - `enum SpeakingTier { active, receptiveFirst }` (supports 100% receptive / 60%–70% active speaking tiering from A2 research)
   - `enum NeedArea { hungry, tired, messyHome, bills, lonely }`
   - `enum TownTimeBlock { morning, midday, afternoon, evening, night }`
   - `TownItem`: `id`, `lemma`, `kind`, `level`, `speakingTier`, `situationId` (`String?`, e.g. `s1`..`s10`), `area` (`NeedArea?` — null for side words), `isFalseFriend` (`bool`), `forms` (map of morphological keys: `singular`, `plural`, `gender`, `article`, `measureWord`, plus arbitrary pack-defined keys), `synonyms` (`List<String>`), `tags` (`Set<String>`), `isCore` (`bool`).
   - `TownDialogueRule`: `id`, `criteria` (map of key→matcher for speaker/place/timeBlock/need/event/level/itemTags), `template` (supports `{count}` / `{item}` / pack slots), `clipId` (optional), `cooldownTicks`, `dueWordSlot` (at most 1).
   - `TownLayout`: coherent small-town street graph (`nodes`, `streets`, `buildings` with exact coordinates, `lockedUntilLevel`, `unlockWords`, and travel/drive route segments — NOT an abstract island).
   - `TownRoomLayout`: data-driven interior/exterior schema (`id`, `buildingId`, `level`, `sizeW`, `sizeH`, `spots`, `touchAreas`, `signAnchors`, `walkablePolygon`, `dynamicOverlays` for lights/doors).
   - `CharacterAppearance`: `bodyId`, `skinToneId`, `hairId`, `hairColorId`, `accentColorId`, `gearIds` (`List<String>`), JSON round-trip.
   - `TownSave` (`schemaVersion = 1`): `townDay`, `timeBlock`, `currentPlaceId`, `money`, `slumpLevel`, `ownedHomeItems`, `activePlans`, `appearance`, `dialogueCooldowns`, `worldFlags`, `normalDailyNeedTarget`, `lastRealDayUtc`, JSON round-trip.
   - Sealed `TownCommand` hierarchy: `TapObject`, `TapPerson`, `SubmitListeningPick`, `SubmitSpeech`, `SubmitQuietBubble`, `RepeatPrompt`, `WalkAway`, `TravelTo`, `SleepAtHome`, `BuyItem`, `PlaceHomeItem`, `UpdateAppearance`.
   - `TownSnapshot` (immutable view state: active place, time block, town day, need indicators per area & place without raw numbers, slump tier, active prompt/dialogue, home item states, active plans, money, appearance).
   - Abstract interfaces `TownEngine` (`TownSnapshot get state; Stream<TownSnapshot> get changes; TownEvent dispatch(TownCommand cmd); TownSave exportSave(); void loadSave(TownSave save);`) and `TownPack` (items, rooms, places, NPCs, dialogue rules, number-word map for `1..5`+, `Language`).

**Done when**
- All new types compile cleanly in pure Dart with zero Flutter or third-party imports (beyond existing `collection`).
- Unit tests verify JSON round-trips for `TownSave` (`schemaVersion: 1`), `CharacterAppearance`, `TownItem`, `TownRoomLayout`, and `WordRecord` (proving untouched `read` is omitted from JSON and old A1 saves parse unchanged).
- Every existing test in `coqui` passes (`check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh`).

**Lane**
`lane:coqui_contracts`.

**Links**
Drive doc `20 The Town (A1–B2): draft spec` (Sections 2, 4, 5, 6, 7, 10, 12.0); `coqui/packages/core/coqui_contracts/lib/src/progress.dart`.

---

#### T0.2 `tool`: Register `coqui_world` and `feature_town` packages and lanes (#522)

- **Labels:** `type:story`, `agent:claude`, `lane:tool`, `status:ready`
- **Waits for:** Nothing

**Salim's words**
> "One branch changes one package under `coqui/`." / "coqui_world with no screen"

**What to build**
- Scaffold minimal valid workspace packages:
  - `coqui/packages/core/coqui_world/` (pure Dart; `dependencies: coqui_contracts, collection`; `dev_dependencies: coqui_progress, lints, test`; `lib/coqui_world.dart`, `AGENTS.md` with standing rules only).
  - `coqui/packages/features/feature_town/` (Flutter; `dependencies: coqui_contracts, coqui_pixel, coqui_ui, coqui_wiring, material_ui`; `dev_dependencies: coqui_testing, flutter_lints, flutter_test`; `lib/feature_town.dart`, `tool/dev_main.dart`, `AGENTS.md` with standing rules only).
- Register both packages in `coqui/pubspec.yaml`, `coqui/tool/check_boundaries.dart` (enforcing exact dependency rules, including `coqui_progress` dev-only on `coqui_world`), `tools/lanes.json` (`lane:coqui_world`, `lane:feature_town`), and `coqui/AGENTS.md` dependency table.

**Done when**
- `flutter pub get`, `dart run tool/check_boundaries.dart`, `dart test tool/test`, `flutter analyze`, and `bash tool/test_all.sh` all pass.
- `check_boundaries.dart` rejects `coqui_world/lib/` importing `coqui_progress` or `flutter`, and rejects `feature_town` importing `coqui_world` or any other `feature_*`.

**Lane**
`lane:tool` (orchestrator scaffolding PR touching workspace config + new empty package roots).

**Links**
`coqui/AGENTS.md`, `coqui/tool/check_boundaries.dart`, `tools/lanes.json`.

---

#### T0.3 `coqui_progress`: Early-practice scaling, same-day cap, `Skill.read`, met re-check & Day-1 `presume` spread (#523)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_progress`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "Practising a word before it is due: a right answer counts a little. The gap grows in proportion to how much of the wait has passed (halfway = half the usual growth). Same real day: a right answer on a word already graded that real day changes nothing. A miss counts fully, even before the word is due and even on the same day. Spread those first due dates over 2 to 3 weeks."

**What to build**
Update `PalabrasStore` (and implement `TownProgressStore`) with zero regression to legacy A1 save imports:
1. **Deterministic UTC day boundary:** Replace local-timezone `_nextMorning(t)` with a deterministic UTC-day-aligned boundary (or explicit injected timezone offset defaulting to UTC `0` in tests) so the same `Clock` timestamp produces identical due dates on every machine.
2. **Same-real-day right answer:** If `ok == true` and the skill was already graded (`ultima`) on the same real day (`_isoDay(ultima) == _isoDay(now)`), do **not** increase `gap` or push `due` further out (only record attempt count if needed, or return unchanged record — keep spacing untouched).
3. **Proportional early-practice scaling:** When `ok == true` and `now < due` (on a later real day than `ultima`) with existing `gap > 0`:
   - `elapsed = (now - ultima) / DAY_MS`
   - `fraction = (elapsed / gap).clamp(0.0, 1.0)`
   - Effective growth factor = `1.0 + (2.5 - 1.0) * fraction` (so halfway → `×1.75`, i.e., half of the usual `+1.5×` growth; at/after due → full `×2.5`).
4. **Full clean misses:** When `ok == false`, always apply full penalty (`gap / 3`, park 7 days after 3 misses), even before `due` and even on the same real day. Speaking miss (`Skill.mouth`) never mutates `Skill.ear`.
5. **Reading skill (`Skill.read`):** Supported via `answer(w, Skill.read, ...)` and `due(Skill.read)`; lazily created only when first graded so A1 words remain untouched.
6. **Met + same-session re-check & speaking gate:**
   - `markMet(w)` marks a word acted on and sets `needsSessionRecheck = true`; the first right check clears `needsSessionRecheck` and starts normal ear spacing. Ambient `heard()` does **not** set `met`.
   - `openForSpeaking(w)` opens after 2–3 successful ear days (matching R1), or immediately if `presunta != null` (level-checked).
   - `isFullyLearned(w)` returns true only when `mouth` has succeeded (never from `ear` or `read` alone).
7. **`presumeSpread(...)`:** Deterministically spreads initial `due` dates of presumed A1 words uniformly across `14..21` days using the injected `Rng` (never dumping all presumed words on Day 2).

**Done when**
- Unit tests cover: halfway early right answer (`fraction = 0.5` → `gap * 1.75`), same-day second right answer (no gap/due change), same-day & early miss (full `gap / 3` + 3-miss 7-day park), speaking miss leaving `ear` unchanged, `Skill.read` lazy creation & JSON omission when unused, `markMet` + re-check gate, `isFullyLearned` false for ear-only / true after mouth pass, `presumeSpread` histogram across days 14–21 with zero Day-2 spike, and identical results across timezones.
- Existing A1 `palabras_store` tests still pass (updating only tests that explicitly asserted the old Day-2 dump if applicable, or keeping `presume()` backward compatible while `presumeSpread()` is used by Town).
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_progress`.

**Links**
Drive doc `20` (Section 5); `coqui/packages/core/coqui_progress/lib/src/palabras_store.dart`.

---

#### T0.4 `coqui_testing`: Town fakes (`FakeTownEngine`, `FakeTownPack`, `FakeTownStorage`) (#524)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_testing`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "A builder that needs something from a package it may not touch files a request, uses the fake or a local copy, and carries on."

**What to build**
- Add `FakeTownEngine` (implements `TownEngine`, scriptable snapshots, records dispatched `TownCommand`s), `FakeTownPack` (tiny in-memory 2-room Home + El colmado fixture with 10 items + 1 NPC), and update `FakeSpeechListener` to support scripted `confidence` values and multi-alternative vs top-1 test cases.

**Done when**
- Unit tests verify `FakeTownEngine` command recording + stream notifications and `FakeSpeechListener` top-1/confidence behaviour.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_testing`.

**Links**
`coqui/packages/core/coqui_testing/lib/coqui_testing.dart`.

---

### Epic T1. Headless Town Engine & 30-Day Simulation (coqui_world) (#513)

Runs in parallel with Epic T2 (Phone Speed Test) and Epic T3 (Speech Test). Zero UI or Flutter dependencies.

---

#### T1.1 `coqui_world`: Clocks, five needs, slump machine, economy & save/load (#525)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_world`, `status:blocked`
- **Waits for:** `T0.1`, `T0.2`

**Salim's words**
> "Two clocks (the town's day and real days). Time and randomness come from outside the world, so the same inputs always give the same day."
> "Passing out costs nothing: no money, words or things lost. Getting out of a slump: work through the reviews that piled up. It lifts bit by bit as needs clear."

**What to build**
- `TownWorldEngine` implementing `TownEngine` with injected `Clock`, `Rng`, `ProgressStore`, and `TownPack`.
- **Two clocks:**
  - Real clock (`Clock`) advances due dates & builds unmet needs while away.
  - Town clock (`morning → midday → afternoon → evening → night`): completing stops/errands advances blocks (~4–6 stops/day); `SleepAtHome` ends the town day, increments `townDay`, and deterministically refreshes weather, shop stock, and NPC presence via `Rng`. No "skip time" command.
- **Five need areas (`hungry`, `tired`, `messyHome`, `bills`, `lonely`):**
  - Only core words already `met` (`isMet(w)`) can create a need. Area with 0 met words has 0 need.
  - Each area's need severity is a capped share of that area's due words (not a raw count).
  - **Binge-day slump immunity:** Track normal daily need target; if a long session introduced many new words yesterday, meeting a normal day's needs today prevents slump escalation even if extra binge reviews remain due.
- **Slump state machine:** Escalates smoothly across missed real days, caps at pass-out (player wakes at home, `currentPlaceId = home`, **zero** money/words/items lost), and steps down incrementally as needs clear.
- **Economy & home items:** Words unlock items/interactions/areas (`CefrLevel` gated); money earned from errands/work pays for food, bills, rent, and functional home items (e.g. table enables coffee visits, radio plays news, fan cools room).
- **Save/load:** Full `TownSave` (`schemaVersion: 1`) serialization with deterministic round-trip.

**Done when**
- Unit tests verify: two-clock advancement, sleep refresh determinism, unmet-word-zero-need rule, binge-day slump immunity, zero-cost pass-out & incremental recovery, word-gated unlocks, and `TownSave` v1 round-trip.
- Zero `DateTime.now()`, zero `dart:math` `Random`, zero Spanish strings in `coqui_world/lib/`.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_world`.

**Links**
Drive doc `20` (Sections 1, 2, 6, 7, 8).

---

#### T1.2 `coqui_world`: Interactions, listening/speaking grading, plans & Quiet mode (#526)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_world`, `status:blocked`
- **Waits for:** `T1.1`

**Salim's words**
> "Each graded line holds only one due word. Asking them to say it again never counts against you. Walking away never counts. Asking for the wrong thing gets you the wrong thing (say 'bollo' for 'pollo' and the clerk puts a bun on the counter: '¿Un bollo?'). Speech the service could not make out gets an in-character '¿Perdón?' or '¿Cómo?' and no penalty."

**What to build**
- **Free tapping (`TapObject` outside a challenge):** Emits immediate sound/reaction + item name event; never calls `ProgressStore.answer` or `markMet`.
- **Listening challenges (`SubmitListeningPick`):** Presents 3–4 plausible on-screen items; **first pick** is graded (`Skill.ear`). Wrong pick emits correction event holding up the right item. `RepeatPrompt` and `WalkAway` never grade or penalize; need stays open.
- **Speaking challenges (`SubmitSpeech`):**
  - Uses **top-1 guess only** (`result.topGuess`), normalized through `TownPack`'s language rules (including digit→word normalization like `"3"` → `"tres"`).
  - **Three distinct outcomes:**
    1. Matches due target word (or any registered synonym, e.g. `espejuelos`/`gafas`) → grades `Skill.mouth` `ok: true`, satisfies need.
    2. Matches a *different valid scene item* (e.g. `"bollo"` for `"pollo"`, or safe known word `"pan"` when `"sopa"` is due) → **in-world consequence** event (clerk places `"bollo"` on counter; player can retry before paying or accept; does **not** satisfy the `"sopa"` need; clean miss recorded only if they confirm wrong item or fail target).
    3. Unrecognized / low-confidence / empty ASR → emits in-character repeat-request (`"¿Perdón?"` key from pack), **zero penalty**.
- **Max-1-due-word guard:** Any graded interaction asserts at most 1 due word per line; throws in debug/test if violated.
- **Plans (`mañana`, `después`, `siempre`):** Scheduled on `(townDay, timeBlock, placeId)`. Showing up on time resolves remembered; missing resolves forgotten. **Real-clock grading rule:** grades the plan word ONLY if that word is due on the real clock and not already graded today; otherwise the plan still plays out in-world with no progress mutation.
- **Quiet mode:** Tapping room objects grades `Skill.ear` only (never `Skill.mouth`). At `A2+`, non-object replies offer 2–3 target-language-only bubble choices (first tap plays audio, second tap selects, **zero progress credit**). Bubbles are forbidden at `A1`.

**Done when**
- Unit tests cover every rule above: free tap untracked, listening 3–4 choice first-pick grading, repeat/walk-away zero penalty, top-1 speech target vs synonym vs wrong-valid-item vs ASR garble, safe-word rejection for due need, max-1-due-word guard, plan real-clock-only grading across multi-day sessions, and Quiet mode A1-no-bubbles / A2-zero-credit rules.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_world`.

**Links**
Drive doc `20` (Sections 5, 6, 8, 9).

---

#### T1.3 `coqui_world`: 30-day deterministic simulation suite (Go/No-Go Gate #1) (#527)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_world`, `status:blocked`
- **Waits for:** `T0.3`, `T1.2`

**Salim's words**
> "coqui_world with no screen: a 30-day simulation on the real scheduler with a fake clock. Three bots: plays daily, skips a week, tested into A2. Proves no day-2 starvation, a slump that stops, and the same inputs give the same diary."

**What to build**
- Pure-Dart test suite in `coqui_world/test/sim_30_days_test.dart` wiring `TownWorldEngine` to the **real** `PalabrasStore` (`coqui_progress` dev dep) + deterministic `FakeClock` + `Mulberry32`, running a realistic **426-item A2 fixture pack** (matching `docs/proyecto/30-a2-pr-lexicon.md`: `S1`–`S10` unlock order, 48 standalone verb forms split 34 `active` / 14 `receptiveFirst`) across 30 real days for 4 bots:
  1. **Daily player bot:** Plays ~1 town day (4–6 stops) every real day.
  2. **Skip-a-week bot:** Plays days 1–5, skips days 6–12 completely (enters slump / pass-out), returns days 13–30 and works back out.
  3. **Tested-into-A2 bot:** Calls `presumeSpread` for A1 words on Day 0, starts in bare A2 apartment on Day 1.
  4. **Long-session binge bot:** Meets 30 new words in one marathon session on Day 3, then plays only normal daily needs on Day 4.
- Produces a deterministic structured diary (per day: due counts by area, active needs, slump level, pass-outs, money, words learned, plans resolved).

**Done when**
- All 4 bots run 30 simulated days in < 2 seconds with zero exceptions.
- Assertions prove:
  - Tested-into-A2 bot has **zero Day-2 starvation** (due words spread across days 14–21; Day 2 needs stay bounded).
  - Skip-a-week bot enters slump, caps cleanly (zero money/words/items lost on pass-out), and fully clears slump within days of resuming.
  - Long-session binge bot does **not** enter slump on Day 4 when completing normal daily needs.
  - Running each bot twice with identical `(seed, startMs)` yields **byte-identical** JSON diaries.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_world`.

**Links**
Drive doc `20` (Sections 5, 6, 7, 12.1).

---

### Epic T2. Engine Gate: Phone Speed Test, coqui_pixel v2 & Meshy Sprite Pipeline (#514)

Runs in parallel with Epics T1 and T3. **Hard Go/No-Go gate (`T2.3`) before building full Town screens.**

---

#### T2.1 `coqui_pixel`: Fast per-tick buffers, dynamic light/door overlays & data-driven `TownRoomLayout` (#528)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_pixel`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "Build on coqui_pixel at 14 frames a second, the speed A1's map and rooms run at today. Only if the phone test passes. Fixes, cheapest first: build every state of a room during the map travel animation; make lights and doors layers on top so they never rebuild the room... From v1, files hold where things are in a room: spots, touch areas, signs and walkable floor."

**What to build**
1. **Per-tick speedups (no visual change to existing A1 scenes):**
   - `BakedSet.restoreInto`: copy only `pix` and `zb` on normal ticks (skip redundant copying of static ground/kind/staticShadow buffers unless modified).
   - `PpEngine.applyShadows`: track dirty shadow bounding box from `castShadow` calls and scan only that rect instead of all 51,840+ pixels.
   - Add fast screen-space affine quad/wall rasterizer helper (`planeFace`) for new Town rooms while preserving legacy `PpBuild.block` byte-identical for A1 golden tests.
2. **Dynamic overlay layers:** Support compositing lightweight sprite/tint overlays (doors open/closed, lights/time-of-day lamps, home need states like dishes/bills) directly on top of a cached `BakedSet` without re-baking the room.
3. **Data-driven Town room runtime:** Consume `TownRoomLayout` (from `coqui_contracts`) for hit-testing touch areas, computing crisp Flutter sign overlay rects in display coordinates (`pictureToDisplay`), and pathing/clamping characters on the walkable floor — zero dependency on `coqui_scenes` or `SceneSheet`.
4. **Build on `#403` `frame: 2`:** Works cleanly with `216 × 384` max portrait frames, integer scaling, and multi-space views already in `coqui_pixel`.

**Done when**
- All existing `coqui_pixel` and `coqui_scenes` tests pass byte-identical.
- New unit tests verify: dirty-rect shadow output matches full-buffer shadow output pixel-for-pixel; light/door overlay toggles in < 1 ms without calling `buildSet`; `TownRoomLayout` hit-testing, sign screen-rect mapping, and walkable-floor clamping pass.
- Micro-benchmark test verifies 4 walking sprites + shadows + overlay tick stays well under 8 ms on Dart VM.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_pixel`.

**Links**
Drive doc `20` (Sections 10, 11); `#403` (`docs/proyecto/26-story-frame.md`).

---

#### T2.2 `coqui_wiring`: Coalesced `PixelView` texture uploads & `Services` Town seams (#529)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_wiring`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "Record: time per tick, time to put each picture on screen, the phone's frame timings, first and later build time of each room state."

**What to build**
- Update `PixelView` (`coqui_wiring/lib/src/pixel_view.dart`) to coalesce in-flight `decodeImageFromPixels` uploads (drop stale frames instead of queueing allocations when UI thread is busy) and reuse its RGBA upload buffer instead of allocating ~170 KB every tick.
- Add optional telemetry callback (`onFrameMetrics`) reporting tick ms and upload ms (no-op when null).
- Add optional `TownEngine?` and `TownPack?` seams on `Services` (null by default, matching `#497` optional-seam pattern so existing features are untouched).

**Done when**
- Widget test verifies coalescing under slow decode, proper disposal of replaced `ui.Image`s (zero GPU image leak), and telemetry reporting.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_wiring`.

**Links**
Drive doc `20` (Sections 10, 11); `coqui/packages/core/coqui_wiring/lib/src/pixel_view.dart`.

---

#### T2.3 `app`: Phone Speed Test Bench (Go/No-Go Gate #2) (#530)

- **Labels:** `type:story`, `agent:any`, `lane:app`, `status:blocked`
- **Waits for:** `T2.1`, `T2.2`

**Salim's words**
> "Where: Salim's Android in Chrome, installed and as the APK, plus one tester's iPhone in Safari. On screen: the shop inside (the slowest room), 4 stand-in people walking with depth and shadows, one sign over the picture, a light or door change every 10 s, for 3 minutes. Pass: 95% of ticks at 8 ms or less, no pause over 100 ms during play, first builds hidden inside the travel animation."

**What to build**
- Add a hidden/dev-accessible route (`/dev/town-bench`, gated so normal learners never see it) in `app`:
  - Simulates a map travel animation (e.g. 600–900 ms) that pre-bakes the room states during the transition.
  - Renders El colmado inside (the slowest room) at 14 fps with 4 stand-in characters walking along walkable floor paths with depth sorting and cast shadows, 1 crisp Flutter `Text` sign aligned over the pixel sign anchor, and a dynamic light/door overlay toggle every 10 seconds for a 3-minute run.
  - Captures `WidgetsBinding.instance.addTimingsCallback` (`FrameTiming` build & raster ms), tick compute ms, texture upload ms, and first vs cached room-bake ms.
  - Displays a clean on-screen pass/fail summary card + "Copy JSON report" button so Salim and the iOS tester can paste results directly.

**Done when**
- Automated widget/integration test verifies the bench runs, records all 4 required metric series, and computes the exact pass criteria (`p95_tick_ms <= 8.0`, `max_play_pause_ms <= 100.0`, `first_bake_hidden_in_travel == true`).
- Manual run recorded by Salim on Android Chrome (tab + installed WebAPK), Android APK, and one iPhone Safari tester — results logged on the issue to pass or fail the engine gate.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:app`.

**Links**
Drive doc `20` (Section 11).

---

#### T2.4 `tool`: Pure-Dart Meshy GLB-to-Pixel Sprite Baker & Missing Asset Wave (#531)

- **Labels:** `type:story`, `agent:any`, `lane:tool`, `status:ready`
- **Waits for:** Nothing (Meshy assets confirmed by Salim)

**Salim's words**
> "yes we need new assets, you probably want to see what other assets were missing too. we use the meshy assets, the doc is wrong."

**What to build**
- Productionize our proven pure-Dart glTF 2.0 + 24-bone skeletal skinning + orthographic cel-shaded pixel rasterizer (`coqui/tool/bake_town_sprites.dart`, zero Blender or Python dependency).
- Reads `7 Town Assets (Meshy)/` GLBs (10 bald rigged bodies + `_walking`/`_running`, procedural idle/hungry/tired/unwell/slump/seated/**Mamá kneeling** poses, 10 hollow hairstyles scaled cleanly to both adult and child `Head` bones, 14 gear pieces, 6 vehicles, 5 animals, 68 props) and outputs:
  - Compact palette-indexed pixel sprite sheets (base body + separate Head-bone hair layer + gear layer, with clean skin/hair/accent palette index masks for instant runtime recoloring) + 1-px dark pixel outline.
  - Semi-transparent pixel rule for glasses lenses (`acc_glasses_*`) and helmet visor (`acc_helmet_moto`).
  - JSON manifest with anchor points, frame timings, and bounding boxes.
- **Verified Missing Meshy Assets (vs `manifest.md`'s 114 existing models — ZERO Meshy credits spent until Salim approves exact wave):**
  1. **Kid / Toddler Character Creator bodies (3–4 rigged · ~90–120 cr):** Drive only has 1 child body (`body_child.glb`, ~7 yrs old). Missing: toddler/kid overalls/romper, kid skirt/dress, kid hoodie/pajamas (plus toddler proportion variant if aging in two stages).
  2. **Missing functional Home & PR need-visual props (~10–12 static · ~240–290 cr):** Dining table (coffee visits), retro radio (town news), floor/desk fan (`el abanico`), unopened bills/envelopes, piled dirty dishes, separate trash bin (`el zafacón`), folded blanket (`la frisa`), mop (`mapear`), separate mailbox with animatable flag (replacing fused `ext_street_set.glb`), rice-and-beans / `piragua` PR hero food props.
  3. **Exteriors, architecture, nature & street furniture (`exteriors/` is currently empty except 1 fused street set):** Building exteriors/landmarks (`bldg_colmado`, `bldg_fonda`, `bldg_home`, `bldg_apt`, `bldg_plaza_gazebo`, etc.), modular facade details (balconies, shutters, awnings, AC units, sign brackets), plaza/nature (fountain, flamboyán/palm trees, benches), and street lamps/crosswalks (full list in `town_asset_catalog.md`, Section E; ~56 items total, can be generated in small waves as areas open).
  4. **Optional Wave-2 cleanups:** Re-bake smooth clay `veh_moto_red` (current one is faceted) and split `ext_street_set.glb` into separate bin/mailbox/bench.
- Deterministic output (same GLB + config = identical bytes).

**Done when**
- Runs on a checked-in sample fixture in CI (`dart test tool/test`) and bakes the full Drive `7 Town Assets (Meshy)/` catalog locally in < 30 seconds.
- Outputs visual contact-sheet PNGs verifying walk/idle/slump poses + hair/gear alignment + live skin/hair/shirt palette swaps with zero clipping or holes.
- `check_boundaries.dart`, `dart format`, `flutter analyze` pass.

**Lane**
`lane:tool`.

**Links**
`7 Town Assets (Meshy)/manifest.md`; artifact `town_asset_catalog.md`.

---

### Epic T3. Speech Gate: Real-Learner Recognition Test & Top-1 Matcher (#515)

Runs in parallel with Epics T1 and T2. **Hard Go/No-Go gate (`T3.2`) for platform speech vs on-device recognizer.**

---

#### T3.1 `coqui_platform`: Top-1 speech confidence & language-pack digit normalization (#532)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_platform`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "Use only the speech service's top guess. A1 accepts the word if it is in any of 5 guesses, which is too lenient for 'ask for the wrong thing, get the wrong thing'. Map digits to number words (the service writes '3' for 'tres')."

**What to build**
- Update `PhoneSpeech` (`coqui_platform/lib/src/io/phone_speech.dart`) and Web Speech adapter (`coqui_platform/lib/src/web/...`) to populate `SpeechResult.confidence` from the platform result (instead of dropping it) while keeping `alternatives` intact for existing A1 callers.
- Ensure `listen(..., maxAlternatives: 1)` works cleanly across Android, iOS, and Web Speech.
- Keep `coqui_platform` language-agnostic (digit→number-word mapping runs via `TownPack`'s rules in `coqui_world`, not hardcoded Spanish in `coqui_platform`).

**Done when**
- Unit tests on IO and Web adapters verify `confidence` preservation, `topGuess` behavior, and zero regression on existing A1 speech tests.
- Never touches Danny's ElevenLabs allowlist, origin lock, or rate limit (`lib/src/call/**`).
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_platform`.

**Links**
Drive doc `20` (Section 9).

---

#### T3.2 `tool`: Real-Learner Speech Accuracy Test Harness (Go/No-Go Gate #3) (#533)

- **Labels:** `type:story`, `agent:any`, `lane:tool`, `status:blocked`
- **Waits for:** `T3.1`

**Salim's words**
> "Test it first with real learner recordings. Switch to our own recognizer inside the app only if the test shows too many wrong answers being accepted. That would add about 40 to 50 MB and a new third-party package."

**What to build**
- Lightweight test bench + scoring script (`coqui/tool/speech_eval/`) that runs real learner recordings (or live device capture checklist on Android/iOS/Chrome/Safari) through top-1 matching on:
  - Minimal pairs (`pollo` vs `bollo`, `pan` vs `plan`, `pera` vs `perra`, `sopa` vs `ropa`),
  - Spoken numbers `1–5` (`uno..cinco`, verifying `"3"` → `"tres"` normalization),
  - Puerto Rican vocabulary (`guineo`, `china`, `espejuelos`, `zafacón`, `mahones`, `guagua`),
  - Unintelligible / background-noise clips (verifying `"¿Perdón?"` instead of false accept or false miss).
- Outputs a markdown/JSON scorecard: **false-accept rate**, **false-reject rate**, and **unrecognized rate** per platform.

**Done when**
- Automated unit tests verify the scorer logic on fixture transcripts (including digit normalization and synonym acceptance).
- Real learner recordings run on Android + iOS produce a pass/fail recommendation against the approved threshold (default: ≤ 5% false accepts, ≥ 85% true accepts) — logged on the issue to close Gate #3.
- Zero paid API calls.

**Lane**
`lane:tool`.

**Links**
Drive doc `20` (Sections 9, 12.3).

---

### Epic T4. Character Creator & Town UI Kit (#516)

---

#### T4.1 `design` (`coqui_ui`): Town UI components & gallery goldens (#534)

- **Labels:** `type:story`, `agent:any`, `lane:design`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "Sign words are drawn as sharp app text placed over the sign, not with the pixel font (it cannot do Arabic or Chinese)."
> "No bars or numbers on screen."
> "From A2, when a reply can't be acted out with objects: 2 or 3 short Spanish-only reply bubbles. Tap once to hear it, tap again to choose it. Never English, never at A1."

**What to build**
In `coqui_ui` (with Noche tokens only, `package:material_ui/material_ui.dart`, and gallery + `matchesGoldenFile` tests for every widget):
1. `TownSignOverlay`: Positions crisp `NocheType.forScript` text (respecting `LanguageDirection.rtl` / `ltr`) accurately over pixel sign anchors, scaling cleanly across phones (360×640 up to large phones).
2. `TownQuietReplyBubbles`: 2–3 target-language-only reply bubbles with 2-step state (1st tap = preview/playing highlight, 2nd tap = confirm); zero English text, zero credit badge.
3. `TownNeedBadge`: Wordless, high-contrast, phone-readable icon badge (48 px touch target) for town map buildings — zero numbers or bars.
4. `CharacterSwatchBar` & `CharacterPartPicker`: Accessible Noche-styled picker controls for the Character Creator (skin tone, hair style, hair color, outfit/body, gear).

**Done when**
- Every new widget appears in `coqui_ui/tool/gallery/` with passing golden tests (`matchesGoldenFile`) in both `Latn` (LTR) and `Arab` (RTL) scripts.
- Contrast tests verify ≥ 4.5:1 WCAG contrast on all text/icon surfaces.
- `check_boundaries.dart`, `check_noche_tokens.py`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:design` (`coqui_ui` + `docs/proyecto/noche/` only).

**Links**
Drive doc `20` (Sections 7, 8, 10); `docs/proyecto/22-noche-epics.md` (N1.1).

---

#### T4.2 `feature_town`: Character Creator screen (#535)

- **Labels:** `type:story`, `agent:any`, `lane:feature_town`, `status:blocked`
- **Waits for:** `T0.2`, `T0.4`, `T2.4`, `T4.1`

**Salim's words**
> "I want people to be able to create their own character in the begining"

**What to build**
- Full-screen Character Creator inside `feature_town`, runnable standalone via `tool/dev_main.dart` on fakes:
  - Live 14 fps pixel-art animated preview (idle + walk toggle, turn left/right) built from the layered Meshy sprite sheets (`T2.4`) with live palette swaps (skin tone, hair color, outfit accent).
  - Pickers for body/outfit, hairstyle, hair color, skin tone, and starter gear (glasses/cap/backpack).
  - Dispatches `UpdateAppearance` to `TownEngine` and persists in `TownSave`.
  - Accessible on first Town entry AND later from the mirror/closet at Home.
- All screen strings in `feature_town/lib/src/wording.dart`.

**Done when**
- Widget tests verify picking every category updates the live preview, dispatches `UpdateAppearance`, and restores saved `CharacterAppearance` on reload.
- Zero raw `Color(0x...)` / `fontFamily:` / `fontSize:` (passes `check_noche_tokens.py`).
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:feature_town`.

**Links**
`town_asset_catalog.md`; `T2.4`; `T4.1`.

---

### Epic T5. Playable Town v1: Coherent Town, Rooms, Clocks & Day Loop (#517)

Starts only after all 3 Wave-2 Go/No-Go gates (`T1.3`, `T2.3`, `T3.2`) pass.

---

#### T5.1 `feature_town`: Home & El colmado playable rooms (#536)

- **Labels:** `type:story`, `agent:any`, `lane:feature_town`, `status:blocked`
- **Waits for:** `T1.3`, `T2.3`, `T3.2`, `T4.2`

**Salim's words**
> "Home and El colmado: free tapping, tap a person to talk, listening and speaking."
> "The home shows needs: an empty fridge, piled dishes or an unmade bed, unopened bills by the door, a dim, quiet room. Meeting a need fixes that part of the room at once."

**What to build**
- Core interactive room screen in `feature_town` rendering data-driven `TownRoomLayout` via `PixelView` (`frame: 2`, 14 fps) + `TownSignOverlay` for sharp text signs (100% data-driven and level-aware so A1 `T7.2`/`T7.3`, A2, French `#542`, and Arabic `#543` run on the exact same core room screen):
  - **Free tapping:** Every object in Home and El colmado reacts immediately (bounce/sparkle + SFX + spoken target-language word via `AudioPlayer`), zero tracking, zero wrong-tap buzzer.
  - **Tap-to-talk NPCs:** Tapping clerk/neighbour opens in-world dialogue (no translation, no bars/numbers).
  - **Listening flow:** 3–4 plausible objects highlighted/presented; first tap graded; wrong tap shows in-character correction holding up the right item; repeat button & walk away cost nothing.
  - **Speaking flow:** Integrates mic button (`coqui_ui` Noche mic states) with `SpeechListener` (`maxAlternatives: 1`) → dispatches `SubmitSpeech`. Wrong valid item shows clerk placing it on counter (`¿Un bollo?`) with fix-or-keep choice; ASR garble shows `"¿Perdón?"` with zero penalty.
  - **Quiet mode toggle:** Mutes mic only (keeps audio on); room-object taps work for listening; `TownQuietReplyBubbles` appears at `A2+` only when an answer cannot be acted out with objects (never at A1, zero credit).
  - **Visual needs & home items:** Home overlays immediately reflect `hungry` (fridge), `tired` (unmade bed), `messyHome` (piled dishes), `bills` (mail by door), `lonely` (dim quiet room), and clear instantaneously on need resolution. Functional home items (table, radio, fan) are buyable/placeable and interactive. Player sprite shows top need / slump pose.

**Done when**
- Widget & integration tests on `FakeTownEngine` + `FakeTownPack` verify: free tap, listening correct/wrong/repeat/walk-away, speaking correct/wrong-item/garble, Quiet mode A1-vs-A2 behavior, immediate Home visual need clearing, and functional item interaction.
- Standalone `feature_town/tool/dev_main.dart` runs Home + El colmado smoothly on fakes.
- `check_boundaries.dart`, `check_noche_tokens.py`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:feature_town`.

**Links**
Drive doc `20` (Sections 5, 7, 8, 10, 12.4).

---

#### T5.2 `feature_town`: Coherent town layout, street/drive travel, 3 open buildings, clocks & sleep (#537)

- **Labels:** `type:story`, `agent:any`, `lane:feature_town`, `status:blocked`
- **Waits for:** `T5.1`

**Salim's words**
> "the world is a small town you drive between places. most are just locked until A2, so rather than an island with randomness, its a town with an actual coherent structure."
> "Town map: never an overdue count. A place with a need shows a live animation (steam, a waving neighbour, a raised mailbox flag) and a wordless icon over the building, big enough to see on a phone."

**What to build**
- **Coherent town view & street/drive travel:** Renders the unified small-town layout (`TownLayout`) with real streets connecting Home, El colmado, La plaza, and locked A2+/B1/B2 buildings visible in place (closed shutters / locked doors until your level & words open them — never a random island).
- **Live wordless need cues:** Open buildings with active needs show live animations (steam, waving neighbour, raised mailbox flag) + `TownNeedBadge` wordless icon (strictly zero overdue counts or numbers).
- **Drive/ride travel hides pre-baking:** Choosing a destination plays the short drive/ride/walk street transition (using your vehicle/character sprite from `T2.4`) while pre-baking the destination interior's `BakedSet` states so entry never stalls > 100 ms.
- **Day & sleep cycle:** Lighting/sky shifts across the 5 town blocks (`morning..night`); tapping the bed at Home dispatches `SleepAtHome`, plays sleep transition, advances town day, and refreshes weather/stock/NPCs.
- **Plans in action:** Arriving at the planned building/block (e.g., La plaza after lunch) triggers the scheduled neighbour interaction and grades on the real clock per `T1.2`.

**Done when**
- Widget tests verify: coherent town shows open + locked buildings in one street layout, need badges have zero numeric counts, drive/street travel pre-bakes target room before first interior tick, sleep advances town day & refreshes room state, and plan arrival triggers NPC encounter.
- `check_boundaries.dart`, `check_noche_tokens.py`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:feature_town`.

**Links**
Drive doc `20` (Sections 6, 7, 10, 12.5).

---

#### T5.3 `app`: Wire Town directly as the primary A1-first experience (#544)

- **Labels:** `type:story`, `agent:claude`, `lane:app`, `status:blocked`
- **Waits for:** `T5.2` (`#537`), `T6.1` (`#539`), `T6.4a` (`#542`), `T6.4b` (`#543`), `T7.2` (`#648` — builds on merged `T6.3` `#541`), `T7.3` (`#649`)

**Salim's words**
> "there are no learners. its just me. A1 comes firrst."
> "A1 inside the new town. reworks to fit the new design. as long as we can still use the frensh proof it can still go"

**What to build**
- Wire concrete `TownWorldEngine` (`coqui_world`), `TownPackLoader` (`coqui_content`), `PalabrasStore` (`coqui_progress`), and `FeatureTownModule` directly into `app` (`Services` + `go_router`) as the primary A1-first experience (no external-learner opt-in toggle; starts in `a1_kid` at `family_house`).
- Keep the language switcher hook in Town / dev settings so Salim can load the Spanish pack (`es`), the tiny French proof pack (`T6.4a` `#542`), or the tiny Arabic proof pack (`T6.4b` `#543`) on the exact same engine.
- Keep legacy A1 retirement (`feature_story` / `coqui_scenes`) as a clean follow-up PR once Salim confirms A1-in-Town parity.

**Done when**
- End-to-end app test launches directly into A1-first Town: Character Creator (`a1_kid`) → `family_house` (Kid + Mamá) → unified Town map → `El colmado` → `La plaza` → Sleep / grow-up hook, and switches cleanly to both the French (`T6.4a`) and Arabic (`T6.4b`) proof packs.
- Existing legacy A1 packages (`feature_story` / `coqui_scenes`) and their existing smoke/unit tests continue to build and pass cleanly until the separate post-parity legacy retirement follow-up removes them.
- `(cd coqui/app && flutter build web --no-web-resources-cdn)` succeeds cleanly.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:app`.

**Links**
Drive doc `20` (Section 12.6, 12.7).

---

### Epic T6. Cast Voices, L4D2 Dialogue, PR Spanish Pack & French/Arabic Proof Packs (Completes v1!) (#518)

---

#### T6.0 `docs`: Town Cast Bible & Gemini 3.8 Flash TTS Voice Design Registry (#538)

- **Labels:** `type:story`, `agent:claude`, `lane:docs`, `status:ready`
- **Waits for:** Nothing

**Salim's words**
> "every character needs their own voice... I think I want google for everything, no problem to re-record lines. The acting and custom voices are worth it."

**What to build**
- Create a single cast & voice registry (`docs/proyecto/31-town-cast-voices.md`; page 29 is `#506` and page 30 is the A2 lexicon) covering every named character across A1–B2 (Mamá, Papá, Abuela, Abuelo, El colmado clerk, La fonda cook, Neighbours, Friends, Future spouse, Boss, Clinic doctor/pharmacist, Bus driver/mechanic, Side NPCs).
- **Custom Gemini 3.8 Flash TTS voice per character:** Define each character's **`gemini-3.8-flash-tts`** Voice Design prompt (`/v1beta/voices`, `store=True`), `language_code`, gender, Puerto Rican accent profile, baseline `speech_metadata.style` acting cues, and allowed inline vocal tags (`<laugh>`, `<sigh>`, `<short pause>`), plus corresponding voice specs for the French (`T6.4a`) and Arabic (`T6.4b`) proof packs.
- Zero duplicate voices in the same area.
- Output an exact **batch cost estimate** (`gemini-3.8-flash-tts` Batch pricing: \$0.001125 / 10s audio thru Dec 31, 2026; \$0.00225 / 10s Jan 1, 2027+) for v1 lines before any TTS generation runs.

**Done when**
- Every character across A1–B2 has: character ID, role, level tag (`A1`–`B2`), Meshy body/hair/gear recipe, and Gemini 3.8 Flash TTS Voice Design prompt + acting profile.
- Salim approves the cast, voice design prompts, and exact batch cost before any recording runs (`historia/cuentos/` untouched).

**Lane**
`lane:docs`.

**Links**
Drive doc `20` (Sections 2, 4); `7 Town Assets (Meshy)/manifest.md`; Gemini 3.8 Flash TTS & Voice Design docs.

---

#### T6.1 `coqui_world`: L4D2-style rule-based dialogue selector & inflected slot renderer (#539)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_world`, `status:blocked`
- **Waits for:** `T1.2`

**Salim's words**
> "People talk by rules, like Left 4 Dead 2's dialogue: lines picked by who, where, the time of day, what is going on, and what you need."
> "Even '{count} {item}' breaks Spanish: pan/panes, un/una, está/están, veintiún. Each pack item carries every form a line needs: singular, plural, gender, article, measure word. Lines are picked by those tags. Counts are 1 to 5 in v1, written out in full."

**What to build**
- **Criterion matcher (`DialogueSelector`):** Evaluates a `TownPack`'s `TownDialogueRule`s against the current world context `(speaker, place, timeBlock, activeNeed, recentEvent, level, worldFlags, itemTags)`.
  - Picks the highest-specificity matching rule, breaks ties deterministically via `Rng`, enforces per-rule anti-repeat cooldowns, and guarantees **at most 1 due word** in any graded line.
- **Language-agnostic inflected slot renderer (`SlotRenderer`):**
  - Resolves `{count}` (1–5 written out in full from pack number forms keyed by item gender/tags — e.g. `un`/`una`, `dos`..`cinco`), `{item}` (`singular` for 1, `plural` for 2–5, or `measureWord` when required), `{article}`, and verb-agreement tags (`sg`/`pl`) purely by reading `TownItem.forms` and `TownPack` tables.
  - Zero Spanish words or Spanish grammar branches in code.

**Done when**
- Unit tests verify: specificity ranking, anti-repeat cooldowns, deterministic tie-breaking, max-1-due-word enforcement, and accurate rendering of 1–5 Spanish agreement cases (`un pan`, `dos panes`, `una manzana`, `tres manzanas`, `un vaso de agua`) PLUS a synthetic non-Spanish grammar fixture (e.g. dual form / measure classifier) using the exact same engine code.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_world`.

**Links**
Drive doc `20` (Sections 1, 4, 12.6).

---

#### T6.2 `coqui_content`: Town pack loader & schema validator (#540)

- **Labels:** `type:story`, `agent:any`, `lane:coqui_content`, `status:blocked`
- **Waits for:** `T0.1`

**Salim's words**
> "The engine knows no language. Each language is a pack." / "From v1, files hold where things are in a room: spots, touch areas, signs and walkable floor."

**What to build**
- `TownPackLoader` in `coqui_content` loading language-pack JSON (`items.json`, `rooms/*.json`, `dialogue_rules.json`, `numbers.json`, `places.json`, `npcs.json`) into `TownPack`.
- Strict load-time validator failing loudly on:
  - Missing `level` (`A1`–`B2`) or `kind` (`word`/`phrase`/`pattern`/`verbForm`), or missing explicit `speakingTier` (`active`/`receptiveFirst`) on `level: a2` items (A1/B1/B2 items default to `speakingTier: active` and all items default `isFalseFriend: false` when omitted),
  - Missing required morphological forms referenced by any dialogue rule template,
  - Any graded dialogue rule that can bind > 1 due word,
  - Invalid room layout (empty walkable polygon, out-of-bounds sign anchors/touch areas),
  - Core item missing a `NeedArea`.

**Done when**
- Unit tests cover valid pack loading and every validation failure case above.
- `check_boundaries.dart`, `dart format`, `flutter analyze`, `bash tool/test_all.sh` pass.

**Lane**
`lane:coqui_content`.

**Links**
Drive doc `20` (Sections 1, 2, 4, 10).

---

#### T6.3 `content`: Puerto Rican Spanish v1 Town pack (#541)

- **Labels:** `type:story`, `agent:any`, `lane:content`, `status:blocked`
- **Waits for:** `T6.0`, `T6.2`

**Salim's words**
> "Everyday Puerto Rican Spanish, everywhere: A1, the town, the lines people say, signs and the voices. This is the course rule and it is final."
> "espejuelos / gafas and traje / vestido: one thing in the town each, and saying either word counts. Townspeople say espejuelos and traje. A1's gafas and vestido are never wrong. cabello is its own normal word, not a clash. The 13 words the A2 list assumed from A1 but A1 never taught become ordinary A2 words in the pack. The 40 Puerto Rican A2 words stay on purpose."

**What to build**
- Spanish Town pack under `content/town/es/` grounded in **`docs/proyecto/30-a2-pr-lexicon.md`** (never touching `historia/cuentos/`!):
  - **Lexicon (`items.json`):** All **426 net new A2 SRS items** mapped across the **10 situations (`S1`–`S10`)** and the 5 need areas (`hungry`, `tired`, `messyHome`, `bills`, `lonely`):
    - **364** genuinely new A2 core items (135 A1 overlaps stay tagged `level: a1`; `#498 salir con alguien` excluded per no-dating rule; `#453 el novio / la novia` scoped to fiancé(e)/groom & bride),
    - **14** PCIC A1 gap-audit words missing from `02-all-40-scenes.md` (`ayer, segundo, tercero, cero, mil, alguno, ninguno, restaurante, hijo, hija, ayudar, edad, nacionalidad, idioma`) added as ordinary A2 items,
    - **48** standalone irregular past, imperfect, and polite-request verb forms (`ItemKind.verbForm`: 34 `SpeakingTier.active` + 14 `SpeakingTier.receptiveFirst`),
    - Synonym pairs (`espejuelos`/`gafas`, `traje`/`vestido`, plus all 45 `PR Confirm = Yes` pairs), `cabello` standalone, `isFalseFriend: true` on all 33 flagged false friends, complete morphological forms (`singular`, `plural`, `gender`, `article`, `measureWord`), and `1–5` number-word agreement table.
  - **Town layout & rooms (`town_layout.json`, `rooms/`):** Coherent small-town street layout mapping all 10 situations (`S1`–`S10`): `S2` (Calendar, Weather & Connectors) is **town-wide** (clocks, weather, plans across all streets/buildings); the v1 playable vertical slice opens Home (`S1`), town-wide `S2`, El colmado (`S3`), and La plaza (`S7` for the `lonely` need & plans) while keeping `S4`, `S5`, `S6`, `S8`, `S9`, and `S10` visible as locked buildings along the streets; full A2 learner progression unlocks `S1 → S2 → S3 → S4 → S5 → S6 → S7 → S8 → S9 → S10` in dependency order.
  - **Dialogue rules (`dialogue_rules.json`):** L4D2-style everyday PR Spanish lines (anchored on *pretérito indefinido* + *imperfecto* + *ustedes*, never *vosotros*, drawing from page 30's Part 7 "Must Say / Must Understand" utterances) for greetings, needs, shopping (`1–5` full natural phrases), wrong-item reaction (`¿Un bollo?`), ASR repeat (`¿Perdón?`, `¿Cómo?`), plans (`mañana después del almuerzo`), and Quiet-mode A2 bubbles.
  - **Audio manifest (Gemini 3.8 Flash TTS):** Maps every clip to its `T6.0` character Voice ID + `speech_metadata.style` cue and outputs an exact batch audio duration & dollar cost estimate (**zero TTS calls executed without Salim's explicit approval**).

**Done when**
- Pack passes `TownPackLoader` validation with zero errors or warnings.
- Automated content test verifies:
  - All 426 net new A2 items present (364 core + 14 PCIC A1 gap words superseding the earlier 13-word estimate + 48 standalone verb forms split 34 `active` / 14 `receptiveFirst`), with 60%–70% (`256–298`) tagged `active` and 30%–40% (`128–170`) tagged `receptiveFirst`.
  - All 40 Puerto Rican A2 words cited by Salim in Drive doc `20` Section 4 remain present verbatim.
  - Zero A1 duplicates tagged `a2`, zero dating items (`salir con alguien` absent; `novio`/`novia` scoped to fiancé(e)/groom & bride), `espejuelos`/`gafas` and `traje`/`vestido` synonym rules verified, all 33 false friends tagged, zero *vosotros* or Mexican/Peninsular overrides of PR defaults, every graded rule has ≤ 1 due word.
- `historia/cuentos/` untouched.

**Lane**
`lane:content`.

**Links**
`docs/proyecto/30-a2-pr-lexicon.md`; Drive doc `20` (Sections 4, 7, 12.6).

---

#### T6.4a `content`: Tiny French proof-pack (Latin-script grammar stress test) (#542)

- **Labels:** `type:story`, `agent:any`, `lane:content`, `status:blocked`
- **Waits for:** `T6.2`

**Salim's words**
> "we need to test arabic and french because arabic is a completely different test than french."

**What to build**
- Minimal complete Town pack under `content/town/fr/` (15–20 words, Home + Corner Shop, 1 NPC, morphological forms covering French gender/elision/partitives `un`/`une`/`l'`/`du`/`de la`, counts `1–5`, French digit→word map, and 15–20 L4D2 dialogue rules).
- Proves the Town engine handles a second Latin-script language with different inflection/elision rules with **zero code changes**.

**Done when**
- Pack passes `TownPackLoader` validation and completes a full simulated day + UI smoke test (free tap, listening, speaking, crisp sign rendering, sleep) with zero code edits outside `content/`.

**Lane**
`lane:content`.

**Links**
Drive doc `20` (Sections 1, 4, 12.6).

---

#### T6.4b `content`: Tiny Arabic proof-pack (RTL & non-Latin script stress test — Completes v1!) (#543)

- **Labels:** `type:story`, `agent:any`, `lane:content`, `status:blocked`
- **Waits for:** `T6.2`

**Salim's words**
> "we need to test arabic and french because arabic is a completely different test than french."

**What to build**
- Minimal complete Town pack under `content/town/ar/` (15–20 words, Home + Corner Shop, 1 NPC, morphological forms including Arabic singular/dual/plural for `1–5`, crisp RTL sign text using bundled Noto Sans Arabic via `NocheType.forScript('Arab')`, Arabic digit→word normalization, and 15–20 L4D2 dialogue rules).
- Proves the entire Town stack (`coqui_world`, `coqui_content`, `coqui_pixel`, `coqui_ui`, `feature_town`) handles RTL layout, non-Latin script signs, and non-Latin grammar with **zero code changes**.

**Done when**
- Pack passes `TownPackLoader` validation and completes a full simulated day + RTL UI smoke test (free tap, listening, speaking, crisp RTL sign rendering, Quiet-mode RTL bubbles, sleep) with zero code edits outside `content/`.

**Lane**
`lane:content`.

**Links**
Drive doc `20` (Sections 1, 10, 12.6).

---

### Epic T7. A1 First: A1 Inside the Same Town World (Kid + Mamá & Retiring Legacy A1) (#519)

> [!IMPORTANT]
> **Epic status: Active / Unblocked (Dec 2, 2026 A1-First Override).**
>
> **Salim's Dec 1 & Dec 2 Overrides:** `"there are no learners. its just me. A1 comes firrst."` / `"A1 inside the new town. reworks to fit the new design. as long as we can still use the frensh proof it can still go"`. No separate "place" or legacy `coqui_scenes` rework — A1 plays inside the **exact same Town world as A2**, with interactions gated by met words, starting in Kid + Mamá mode per [`docs/proyecto/32-a1-in-town-spec.md`](32-a1-in-town-spec.md).

- **T7.1 (`#646`, `lane:docs`, `agent:any` — Required Gate):** Unified A1-in-Town curriculum & interaction map ([`docs/proyecto/32-a1-in-town-spec.md`](32-a1-in-town-spec.md)) — maps 100% of `02-all-40-scenes.md` onto the 15-node unified Town world (`family_house` promoted to `a1` start + `town_park`, `town_beach`, `town_fort`), specifies Kid + Mamá (`mama_kneeling` + zero-pet-name warm pokes) & grow-up transition, maps all 13 Wave 1 A1 voices to Gemini 3.8 Flash TTS slots (`$0.8548` 2026 / `$1.7097` 2027+ w/ FR+AR+auditions+25% buffer), and confirms Wave-1 kid/toddler Meshy outfits (`$0` spent until approved). Salim approves before T7.2 (`#648`), T7.3 (`#649`), or any TTS/Meshy spend starts.
- **T7.2 (`#648`, `lane:content`, `agent:any`, waits for `T7.1` `#646`, `T6.2` `#540`, & `T6.3` `#541`):** Populate the A1 Spanish pack layer under `content/town/es/` (`family_house` promoted to `a1` multi-room layout, `town_park`/`town_beach`/`town_fort` nodes, all 40 scenes' items/rooms/L4D2 rules/audio manifest), keeping all 426 net A2 items invariant and `fr` (`#542`) / `ar` (`#543`) proof packs 100% intact.
- **T7.3 (`#649`, `lane:feature_town`, `agent:any`, waits for `T7.1` `#646` & `T5.1` `#536`; serialized with `T5.2` `#537` on `lane:feature_town`, both feeding `T5.3` `#544`):** Kid + Mamá mode & word-gated interaction layer — Character Creator starts in `a1_kid` and transitions to adult body on moving out to `home`; interactions unlock progressively (`>= 75%` stage words met); `mama` trails & uses `mama_kneeling` with zero-pet-name warm pokes; Quiet mode strictly forbids reply bubbles at `CefrLevel.a1`.
- **Legacy A1 Retirement (`lane:app`, after `#544` & Salim parity sign-off):** Retire the old standalone A1 course (`feature_story` / legacy `coqui_scenes`) once Salim confirms A1-in-Town parity.

---

### Epic T8. Post-A1/v1 Backlog: A2→B1→B2 Life Progression (#520)

> [!WARNING]
> **Epic status: `status:blocked` (Backlog — stories not posted until A1-first Town ships and Salim says go).**

- **T8.1 (`lane:docs`, `agent:claude`):** B1 freer speech understanding spike — explicitly **no LLM**; investigates deterministic intent/slot/pattern matching for B1 storytelling and opinions before any B1 speech code is written.
- **T8.2 (Late A2):** Job interview, meeting someone, and side places/people holding extra A2 words beyond the core 409.
- **T8.3 (B1):** Job with boss & shifts, friends' problems, getting to know someone, telling what happened & giving opinions (Instituto Cervantes *Plan curricular* + everyday PR Spanish). Pull shifts to work, friendships, and quests while needs stay in the background.
- **T8.4 (B2):** Promotion, wedding (no dating — getting to know someone → marriage), renting/buying a home, settling disagreements.

---

## Part 4: Decisions Locked by Salim (Dec 1 & Dec 2, 2026)

1. **Coherent Connected Town:** One small town with a real street layout where you drive/ride/walk between buildings; A1 lives in the exact same town with A2+ buildings and interactions locked until your words unlock them (no random island, no legacy A1 scene rework).
2. **Meshy Assets + Missing Asset Audit:** Pre-bake `7 Town Assets (Meshy)/` GLBs at build time into layered, palette-swappable pixel sprites (`T2.4`), and track missing kid/toddler bodies, functional home/PR props, and exterior landmarks/streets (zero Meshy spend without Salim's explicit approval per wave).
3. **Google Gemini 3.8 Flash TTS (`gemini-3.8-flash-tts`) + Voice Design for Every Character:** Custom designed voice + acting/accent control for every character across Spanish, French, and Arabic (including Mamá; re-recording lines is approved once each batch's exact cost is confirmed; `historia/cuentos/` stays untouched).
4. **Both French (`T6.4a`) and Arabic (`T6.4b`) Proof Packs in v1:** French tests Latin elision/liaison/gender; Arabic tests RTL, bundled Noto Sans Arabic, crisp Flutter sign overlays, and non-Latin grammar.
5. **Speech Gate Bar (`T3.2`) & Full `1–5` Phrases (`T6.3`):** Stay on built-in phone speech if wrong-word false accepts < 5% (< 1 in 20) and clear right-word accepts ≥ 85% (garbled audio → `"¿Perdón?"`, never a miss); otherwise adopt ~45 MB on-device recognizer. Record natural short phrases for `1–5` counts (never stitched).
6. **App Entry (`T5.3` `#544`) & Dec 2, 2026 A1-First Override:** There are no external learners (`"its just me. A1 comes firrst."`). `T7` (`#646`, `#648`, `#649`) runs **first** ahead of A2 expansion; `T5.3` wires Town directly as the primary A1-first experience while keeping the `es` / `fr` (`#542`) / `ar` (`#543`) pack switcher, and legacy A1 (`feature_story` / `coqui_scenes`) is retired once Salim confirms parity.
