# 41. Voiced Dynamic Town Quests on `coqui-next`: design, architecture and price

Written Dec 13, 2026; updated Dec 15, 2026 after 3-model architecture review; updated Dec 20, 2026 (`#1946`) to align with `coqui-next/` (TypeScript) and the reconciled 4-agent architecture audit (Epic `#1945`). No LLM/TTS API call and no spend in this document. Nothing paid runs until Salim approves Section 11.

## What Salim decided

- *(Dec 13, 2026)* Salim asked whether an LLM could make quests and actions respond to the player's own words. This was a question to explore, not an approval.
- *(Dec 13, 2026)* The problem to solve: a learner who mostly uses the app's other tools and then opens the Town gets bored if it is scripted, with nothing to do.
- *(Dec 13, 2026)* Quests need to be voiced.
- *(Dec 13, 2026)* Scripts do not solve it at A1 either. People may already know the words and not want to sit through scripts about them.
- *(Dec 15, 2026)* The whole app has one progress record. The Town must not save progress separately.
- *(Dec 15, 2026)* Which voices to use is not urgent. What matters is being able to test voices and swap them easily at any time, always, because there are different languages.
- *(Dec 15, 2026)* Start simple: prove the current quests first. The first couple are also the free ones. They become the formula for all newly generated quests. Then develop the same for A2 and the B levels.
- *(Dec 15, 2026)* Google Cloud is the backend. The project already uses it for text-to-speech, and Firebase will probably handle sign-in.
- *(Dec 15 & Dec 20, 2026)* Dynamic Town quests built from saved Video, Book, or Palabras words count toward the daily Town streak — including when other core Town needs remain open (AI implementation choice: add `|| this.dynamicQuestCompletedToday` to `dailyNeedsMet`, planned in `#1976`).
- *(Dec 20, 2026)* Migrate this design onto `coqui-next/` (TypeScript + React + Vanilla Three.js + Capacitor 8, Epic `#1571`) and apply the verified findings from the Dec 20 engineering audit. The specific architectural choices below (on-device deterministic `QuestSkeleton`, 1-pass delimited-text render, frozen static runtime schema, `AddedWord` sanitization, and template-built `hudPrompt`) are AI engineering choices.

> [!IMPORTANT]
> **Policy override note:** Once approved by Salim in Section 11, this design overrides the "No LLM in the Town" / "no on-demand audio" rules in [`28-town-epics.md`](28-town-epics.md), [`37-llm-generation.md`](37-llm-generation.md), and [`31-town-cast-voices.md`](31-town-cast-voices.md) §1.4. Every other standing guardrail remains locked: zero pet names (`mi amor`, `nene`, `nena`, `papi`, `mijo`, `cariño`), zero honor-system buttons, zero machine-translated lesson pages (single-word tap meaning preserved), deterministic SRS grading in `@coqui/world`, `historia/cuentos/` untouched, API keys on our Google Cloud Run backend only, and hard daily/monthly spend caps.

---

## 1. The short answer

Every surface in Coquí (**Town**, **Videos**, **Biblioteca**, **Palabras**, **Repaso**, **Hablar**, **Level Check**) reads and writes **one single word-progress record** per language (`ProgressStore` per skill: `ear`, `read`, `mouth` + `AddedWordsProgressStore` in `@coqui/contracts` / `@coqui/progress`).

Once the first few **free A1 starter quests** are proven, that exact quest formula powers dynamically generated, fully voiced quests across `coqui-next` Town — and then expands to **A2** and **B1/B2**. Alongside dynamic quests, Epic `#1943` (`Living 3D Town Spine`) delivers `$0` ambient neighborhood life (Smart Spots, overheard banter, and per-NPC epistemic information-gap storylets) so the Town feels alive even offline or at the daily cap.

| What happens | How it works (AI engineering design) | Usual cost (Dec 2026) | Usual cost (Jan 2027+) | Hard max (Jan 2027+) |
| --- | --- | --- | --- | --- |
| Learner needs a dynamic Town quest | `@coqui/world` builds a deterministic `QuestSkeleton` on device (`$0`) → **Google Cloud Run** (`coqui-next/services/quest-generator/`) runs **1 delimited-text prose render call** (no monolithic JSON, thinking disabled/minimal) + shared validator (max 1 slot-only repair) + parallel `gemini-3.8-flash-tts` → 24 kHz mono 48 kbps MP3s | **$0.0083** (Hydrogen) / **$0.0050** (Haiku) | **$0.0130** (Hydrogen) / **$0.0097** (Haiku) | **$0.0309** (Hydrogen) / **$0.0197** (Haiku) |
| Playing, re-listening, or going offline mid-quest | Prefetched atomic IndexedDB quest record (skeleton + lines + MP3s) runs locally on device with 0 ms latency | **$0** | **$0** | **$0** |
| Offline, non-`es-PR`, or at daily/monthly cap | Graceful fallback to local authored quests and `$0` Living Town interactions | **$0** | **$0** | **$0** |

- **Backend (locked Dec 15):** **Google Cloud** (**Cloud Run** + **Cloud Storage** + **Firestore** + **Firebase Auth** + Gemini LLM & Gemini 3.8 Flash TTS) — one company account, covered by Google Cloud startup credits, with native container MP3 conversion, transactional Firestore integer-cent spending caps, and a clean path to future custom model distillation.
- **Default LLM:** Validated by **Gate A** (Section 6, hard cap **≤ $0.270** combined, strictly under `$0.293`) blind-comparing **Gemini 4 Hydrogen**, **Claude Haiku 5.5**, **Claude Sonnet 5.5**, and **Gemini 3.5 Flash-Lite** across **1-pass delimited text** vs. **static `QuestLinesWireV1` JSON** (thinking disabled/minimal in every arm).
- **Voices:** **Swappable voice config table** (`character + language + dialect -> voice_id + speed`) on the server so changing accounts or swapping voices for any language is a 1-file config update. Never casts Juan (phone-only call partner per [`36-town-calls.md`](36-town-calls.md):17 and `#1720`).

---

## 2. Architecture: deterministic skeleton on device, 1-pass delimited-text render on server

*Engineering choice (Dec 20, 2026 audit):* In Stage 1, the learner does not enter free-form open-world text; `@coqui/world` already decides rooms, props, NPCs, target words, and pass rules deterministically. Running a monolithic nested-JSON call with thinking enabled wastes tokens/latency and flattens Spanish dialogue diversity (empirical 2026 structured-output studies document both small-model reasoning drops in nested JSON and −0.22 bits phrasing-diversity compression inside JSON strings, whereas plain labeled/bracketed prose preserves natural voice).

```text
@coqui/world (on device, $0)
  buildQuestSkeleton(world, progress, compiledDefinition, rng)
    -> QuestSkeleton (1–3 due/saved words, voiced NPCs at verifiedAnchor, rooms with compiled SpatialRoom, pass rules, template hudPrompts)
@coqui/platform TownQuestClient
  POST /v1/generate { kind: "townQuest", skeleton, knownWordKeys <= 1000, idempotencyKey }
coqui-next/services/quest-generator (Cloud Run)
  1. Re-verify IDs against read-only manifest snapshot; reserve max integer-cent spend atomically
  2. RENDER: 1 LLM call (frozen >=1,024-tok prefix + ~220–320-tok state card; thinking disabled/minimal; plain delimited text)
  3. VERIFY: shared validateQuestLines() from @coqui/contracts
  4. REPAIR (at most 1): only when every diagnostic is repairable; rewrites only failed slots
  5. TTS: synthesize all lines in parallel (all-or-nothing) -> 24 kHz mono 48 kbps MP3
  6. Settle actual spend -> 1 atomic response { skeletonKey, lines, clips[] }
@coqui/platform DynamicClipCache
  1 atomic IndexedDB put per quest (50 MB LRU, 24 decoded Web Audio buffer cap)
@coqui/contracts validateQuestLines + @coqui/world materializeDynamicQuest -> compileQuest + solveQuest
@coqui/feature-town DynamicQuestDirector
  Prefetch, offer, play, grade solely via engine.recordLearningOutcome -> LearningOutcomes.recordExternal
```

### Why delimited text instead of monolithic JSON (AI design choice)
- **Default render output:** plain labeled lines with fixed static `SLOT_TAGS` (`T`, `L1`..`L6`, `R1`..`R3`) — the model never sees internal IDs:
  ```text
  T: <título de 2–5 palabras>
  L1: <línea>
  L2: <línea>
  R1: <respuesta correcta>        (A2+ choose_reply only)
  R2: <distractor>
  ```
- **App owns every structural rule:**
  - `hudPrompts` (≤ 80 chars) are always built from deterministic templates on device (never written by the model, preventing bare-noun HUD regressions).
  - The learner's spoken target line (`speakerId: null`) is always the target word itself.
  - For A2+ `choose_reply`, `R1` must contain the target word and `R2`/`R3` must each contain a chosen known distractor without the target word, keeping grading 100% deterministic with zero second model.
  - Only rooms with compiled 3D `SpatialRoom` data and anchors passing `verifiedAnchor` (`world/src/quest-definition.ts:322-324`) are eligible (starting with the Family House and expanding automatically as additional 3D rooms compile under `#1729`).
- **Stage 2 note:** When Stage 2 adds live mid-quest free-speech branching, Report 1's Pass 1 intent compiler fits naturally by slicing allowed actions directly from `compileQuest(...).enabledActions` (`world/src/quest-machine.ts:225-227`).

---

## 3. Contracts, static runtime schema & security rules (`@coqui/contracts`)

All shared types and validators will live in `coqui-next/packages/core/contracts/src/quest/dynamic-quest.ts` and `language-pack-rules.ts` (planned in `#1975`, Zod as only import):

### Allowed beat kinds (fixed engine enum)
| `kind` | What the learner does | Skill graded (max 1 word/beat) | Works without a 3D prop? |
| --- | --- | --- | --- |
| `model_prop` | Beginner "show first" beat: NPC walks to prop, points/highlights, names it (impossible to fail) | Exposure / intro only | Uses existing room props |
| `go_to_room` | Walks or travels to a real unlocked `roomId` | None (navigation) | Yes |
| `talk_to_npc` | Taps `npcId` in `roomId`, hears voiced line | None (or `ear`/`read` if verified choice) | Yes |
| `tap_prop` | Hears voiced clue from `npcId`, taps real `touchAreaId` in `roomId` | `ear` | Uses existing room props |
| `speak_word` | Hears `npcId`, speaks target word/phrase via `SpeechListener` (at A1 Quiet mode, swaps to physical `tap_prop`; at A2+ Quiet mode, ungraded/receptive reply choice) | `mouth` (only on real verified speech; refused in Quiet mode at `learning.ts:64`) | Yes |
| `choose_reply` | A2+ only: hears `npcId`, picks 1 of 2–3 short Spanish replies | `ear` / `read` (or ungraded banter) | Yes |

### Static runtime wire schema vs. offline Quest Factory enums
- **Offline Quest Factory (`43-quest-factory.md` §5.1 Rule 7):** Keeps quest-scoped `scopeWorldManifest` enums on the wire for CI/agent authoring.
- **Live Cloud Run (`quest-generator`):** **Never** puts dynamic manifest IDs into a wire JSON schema (which busts provider schema compilation and prompt caches). Runtime uses delimited text by default and exposes one frozen, SHA-256-pinned `QuestLinesWireV1` schema (referencing only static `SLOT_TAGS`) for the Gate A JSON comparison arm. All entity/anchor IDs are validated locally on the server and again on device via `compileDefinition` + `solveQuest`.

### Strict deterministic checks & prompt-injection defense
1. **`AddedWord` sanitization (security requirement):** Saved words can originate from YouTube captions or user typing. Before entering any prompt, normalize via `wordProgressKey`, cap at 40 characters, allow language letters only, and wrap inside `<palabra>` XML delimiters.
2. **One due word per beat & caption limits:** Checked across actual generated text (`A1 ≤ 7 words`, `A2–B2 ≤ 12 words`, ≤ 2 rows at 360 px, zero bare-noun captions, 3–6 lines total).
3. **Dialect & content rules (`LanguagePackRules`):** Zero banned pet names, zero `vosotros`, zero English inside Spanish lines, no dating themes, nothing religious. French and Arabic fail closed locally (zero network calls) until their Stage 2 packs exist.
4. **Provider API guardrails:** Explicitly disable/minimize thinking (`Haiku 5.5`: `thinking: { type: "disabled" }`; `Sonnet 5.5`: `thinking: { type: "between_tools" }`; `Gemini`: `thinking_level: "minimal"`/`off`); never send `temperature` on Claude (API 2026-10-21+ returns HTTP 400).
5. **Bounded repair (`RejectionDiagnostic`):** At most 1 slot-only repair retry when every diagnostic is repairable (never retry provider refusals, timeouts, or TTS failures). TTS **never** runs on a failed draft.

---

## 4. Prompt layout, prefix caching, voice synthesis & device cache

### Prompt budget & realistic caching policy (AI engineering design)
| Segment | Cache policy | Tokens (AI estimate) | Contents |
| --- | --- | --- | --- |
| **1. Frozen static prefix** *(1 per `lang-dialect-band`, tagged `promptVersion`)* | Byte-frozen; ≥ 1,024 tokens so OpenAI/Gemini auto-cache works; Anthropic `cache_control` enabled **only** once recent traffic ≥ 1 req / 5 min (at 16–33 quests/day write fees otherwise lose money); **never** pay Gemini explicit cache storage | ~1,050–1,150 | Format rules (~140), Puerto Rican register & banned rules (~200), CEFR rules (~150), voiced NPC persona cards (~240), 2 free A1 formula examples (~300). Zero timestamps or dynamic IDs. |
| **2. Dynamic `<quest>` state card** | Per-request fresh projection | ~220–320 | CEFR band, learner gender, Spanish room/prop labels, beat list (`L2 abuela tap_prop "aceite"`), ≤ 40 allowed known words, ≤ 3 recent titles, sanitized `<palabra>` targets. |
| **3. Slot-only repair (~15% of calls)** | Reuses segment 1 seconds later | +~250 | `<draft>` + deterministic `<problems>` from `RejectionDiagnostic.repairHint`. |

### Voice synthesis & atomic device caching on `coqui-next`
1. **Swappable voice table (server config):** Maps `(characterId, language, dialect) -> { providerVoiceId, speed, stylePreset }`. Only voiced entries are eligible to be cast.
2. **MP3 conversion on Cloud Run:** Converts raw `gemini-3.8-flash-tts` audio to **24 kHz mono 48 kbps MP3s** (~15–25 KB/line, ~100 KB/quest) for Safari Web Audio, iOS, and Android compatibility.
3. **Atomic delivery & IndexedDB cache (`@coqui/platform`, planned in `#1977`):**
   - Cloud Run returns quest lines + every MP3 clip in **one atomic response** (any TTS failure fails the whole quest — never half-voiced).
   - Stage 1 stores each quest (skeleton + lines + all clips) in **one atomic IndexedDB `put`** via `SingleStoreDatabase` (`platform/src/idb.ts:12`), enforcing a **50 MB compressed LRU cap** and **24 decoded Web Audio `AudioBuffer` cap**, and resolves `dq_` clips through `GraphClipPlayer` (`platform/src/audio/clip-player.ts:46`) via its injected `fetchBytes` option (`clip-player.ts:36`).
   - **OS storage purge policy:** An atomic `put` guarantees complete writes (never a half-voiced record), though an OS IndexedDB purge can still evict both played and unplayed prefetched quests. On any cache miss, the app falls back calmly to local quests without triggering a second paid render (re-fetching only if cached server-side under the same `idempotencyKey` at zero additional LLM/TTS spend, or waiting for the next normal budget-permitted slot). Native filesystem caching can be added later if needed.
   - **Prefetching:** Generate the next quest in the background when the current quest finishes or on Town entry with due saved words, hiding the ~3.5–6.5 s server round trip so the learner experiences 0 ms wait.

---

## 5. Exact cost math (LLM + Voice)

### Token budgets enforced by Cloud Run + Firestore
| Stage | Usual per quest (incl. ~15% 1-slot repair) | Hard cap per try | Max tries |
| --- | --- | --- | --- |
| **LLM (1-pass delimited render)** | `1,300` in / `150` out (`1,532` in / `173` out expected) | `2,000` in / `400` out | 2 |
| **TTS (`gemini-3.8-flash-tts`)** | `300` text in / `500` audio out (~5 lines × ~2.4 s) | `600` text in / `1,000` audio out *(whole quest)* | 1 (only after validation passes) |

*(Derived TTS rates from Dec 13 rate cards — re-verify on Google's pricing page before Gate A: `$0.75/M` text in / `$9/M` audio out in Dec 2026 → `$0.004725/quest`; `$1.50/M` / `$18/M` from Jan 1, 2027 → `$0.00945/quest` usual, `$0.0189` max. From Jan 2027, voice is ~65–97% of total quest cost.)*

### Combined cost per fully voiced 3-step quest
| Model + Gemini 3.8 Flash TTS | Dec 2026 usual | Jan 2027+ usual | Jan 2027+ max | Voiced quests per `$10/mo` (2027 usual) |
| --- | --- | --- | --- | --- |
| **Claude Haiku 5.5** (`$0.10/$0.50`) + TTS | **`$0.0050`** | **`$0.0097`** | **`$0.0197`** | **~1,030 quests** (~34/day) |
| **Gemini 3.5 Flash-Lite** (`$0.30/$2.50`) + TTS | `$0.0056` | `$0.0103` | `$0.0221` | ~965 quests (~32/day) |
| **Gemini 4 Hydrogen** (`$1.50/$7.50`) + TTS | **`$0.0083`** | **`$0.0130`** | **`$0.0309`** | **~765 quests** (~25/day) |
| **Claude Sonnet 5.5** (`$2.00/$10.00`) + TTS | `$0.0095` | `$0.0142` | `$0.0349` | ~700 quests (~23/day) |

---

## 6. Revised Gate A: blind PR Spanish test & 1-line TTS smoke check (`≤ $0.270` hard max)

Before enabling live LLM generation (`#1983`), run **5 realistic learner snapshots × 4 models** (**Gemini 4 Hydrogen**, **Claude Haiku 5.5**, **Claude Sonnet 5.5**, **Gemini 3.5 Flash-Lite** — no new OpenAI vendor key needed) **× 2 formats**, model names hidden for blind review by Salim, thinking disabled/minimal in every arm:

1. True A1 beginner (0 known words, Family House with Mamá)
2. Mid-A1 learner who knows 40% of A1 from Biblioteca + saved YouTube words
3. A2 learner with Palabras goal-pack words
4. A2 learner with abstract/book words (no 3D prop in Town)
5. B1 Level-Check learner with due/saved vocabulary

| Gate A arm | Cap per try | Exact theoretical maximum |
| --- | --- | --- |
| 1-pass delimited text (4 models × 5 snapshots, 1 try + up to 1 repair) | `2,000` in / `400` out | **`$0.16000`** |
| Static `QuestLinesWireV1` JSON (4 models × 5 snapshots, 1 try) | `2,500` in / `550` out | **`$0.10513`** *(exact `$0.105125`)* |
| 1-line Gemini 3.8 Flash TTS MP3 smoke check (Jan 2027 rate, Safari/iOS/Android playback) | `200` in / `250` out | **`$0.00480`** |
| **Combined hard cap** | | **`$0.26993` (`≤ $0.270`)** *(strictly under `$0.293`; `$0.24330` without Flash-Lite)* |

- Runner prints exact max cost first, hard-stops at the cap, never runs in CI, and logs first-try pass rate (≥ 80% target), post-repair pass rate (≥ 95% target), `DynamicRuleCode` counts, TTFT, and total latency. If formats tie on Salim's blind read, prefer delimited text.

---

## 7. Backend architecture, auth, privacy & spend locks (Google Cloud)

- **Service (`coqui-next/services/quest-generator/`, Cloud Run `POST /v1/generate`):** Mirrors `coqui-next/services/call-relay/` (injected ports, fake-mode tests, closed zero-PII logger, separate from `call-relay` and Juan's ElevenLabs secrets). Serves `townQuest` alongside `37-llm-generation.md`'s generation kinds when enabled.
- **Auth:** **Firebase Auth** ID token + App Check verified on Cloud Run.
- **Atomic spend locks (Firestore transaction, integer cents):**
  - Per learner/day: **5 voiced quests/day** (configurable).
  - Global caps: **$2.00/day** and **$10.00/month** (shared across all generation kinds), with idempotency keys (`questKey`), spending on failed quests counted against the cap, and failing closed if Firestore is unreachable.
- **Keys & privacy:** Keys stay strictly in Google Cloud Secret Manager. Never log user IDs, raw typed goals, book passages, or video URLs. Zero-PII `RejectionDiagnostic` verdict rows (`kind`, `lang`, `dialect`, `cefr`, `failedRuleCodes`) keep future NSF SBIR 26-510 distillation readiness clean.

---

## 8. `coqui-next` Mapping & `$0` Prep Status (Audited Dec 20, 2026)

| Original Flutter item (§8) | `coqui-next` status on Dec 20, 2026 |
| --- | --- |
| Mixed-case word split (`PalabrasAddedWords`) | **Fixed in `@coqui/contracts`** (`wordProgressKey` lowercases, `addedWordKey` uses it). |
| Level Check word placement (`presumeSpread`) | **Done** (`packages/features/check/src/placement.ts:68`). |
| Story coverage counts unique words | **Done** (`packages/features/library/src/reading.ts:1173-1175`). |
| One grading door (`recordLearningOutcome`) | **Exists** (`world/src/learning.ts:54`), **but** `family-house-outcomes.ts` still drops non-pack `AddedWord`s (`lines 111, 149`) and has fallback direct writes (`lines 139, 155, 159`) → **planned** in `#1974` (`DQ02`, open). |
| Daily Town streak credit on dynamic quests | Missing on `main` (`world-state.ts:305-318` still requires cleared needs) → **planned** in `#1976` (`DQ04`, open) per Salim's Dec 20 ruling. |
| Persistent atomic dynamic audio cache | Missing in `coqui-next` (legacy Flutter `#1525` is in PR `#1535`) → **planned** in `#1977` (`DQ05`, open). |
| 3D `SpatialRoom` coverage | Family House compiled; dynamic quests filter strictly to `verifiedAnchor`s in compiled 3D rooms until additional rooms compile under `#1729`. |

---

## 9. Build Order on `coqui-next` (Epic `#1945`)

All build/test stories run at `$0` behind `import.meta.env.COQUI_GENERATE_URL` (absent by default):
1. `#1973` (`DQ01`, `lane:tool`, `status:ready`) — Register `next-quest-generator` in `tools/lanes.json` & `test_lanes_next.py`.
2. `#1974` (`DQ02`, `lane:next-feature-town`, `status:ready`) — Fix `family-house-outcomes.ts` single grading door & saved `AddedWord` grading.
3. `#1975` (`DQ03`, `lane:next-contracts`, manual review) — `QuestSkeleton`, `parseQuestLines`, `validateQuestLines`, `RejectionDiagnostic`, static `QuestLinesWireV1`.
4. `#1976` (`DQ04`, `lane:next-world`) — `buildQuestSkeleton`, `materializeDynamicQuest`, `AddedWord` sanitization, Dec 20 streak credit.
5. `#1977` (`DQ05`, `lane:next-platform`) — Atomic IndexedDB `DynamicClipCache` (50 MB LRU, 24-buffer cap) & `TownQuestClient`.
6. `#1978` (`DQ06`, `lane:next-quest-generator`) — Cloud Run `quest-generator` service (fake-mode tested, `GENERATOR_LIVE=1` guard).
7. `#1979` (`DQ07`, `lane:next-wiring`) & `#1980` (`DQ08`, `lane:next-testing`) — Optional `Services.townQuests` & `FakeTownQuestService`.
8. `#1981` (`DQ09`, `lane:next-feature-town`) — Non-blocking `DynamicQuestDirector`.
9. `#1982` (`DQ10`, `lane:next-app`) — Optional `COQUI_GENERATE_URL` + Firebase ID-token wiring.
10. `#1983` (`DQ11`, `lane:next-quest-generator`, `status:needs-salim`) — **Paid Gate A** blind test + 1-line TTS smoke check (`≤ $0.270`).

---

## 10. Deferred (Stage 2 & NSF SBIR 26-510 Phase I)

- Live per-turn free-speech branching mid-quest (using Pass 1 intent compilation over `compileQuest(...).enabledActions`).
- B1/B2 vocabulary packs and French/Arabic dynamic quests.
- Opt-in consent-cleared verifier trajectory collection and compact custom language-teaching model distillation.

---

## 11. Salim's approval gates

Nothing paid runs until Salim explicitly approves:

- [ ] **Gate A (`#1983`) — Blind PR Spanish test + 1-line TTS smoke check (`≤ $0.270` combined hard max: `$0.16000` delimited text + `$0.10513` static JSON at `550` out + `$0.00480` TTS = `$0.26993`; `$0.24330` without Flash-Lite):** Compare **Gemini 4 Hydrogen**, **Claude Haiku 5.5**, **Claude Sonnet 5.5**, and **Gemini 3.5 Flash-Lite** across both formats plus 1 live MP3 playback check on Safari, iOS, and Android.
- [ ] **Gate B — Production Cloud Run rollout (`$2.00/day`, `$10.00/month` cap):** Enable Voiced Dynamic Town Quests on the Gate A winner + Gemini 3.8 Flash TTS.
- [ ] **Changes requested:** ______
