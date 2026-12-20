# 42. Juan calls on our own pipeline

**Status:** Reconciled v2, Dec 20, 2026 (`#1946`, Epic `#1944`). Two of the three Dec 17 checks in Section 7 were run locally for about `$0.16`. Replaces the legacy ElevenLabs Agent product in [page 25](25-call-token-server.md) on `coqui-next/` while leaving live Flutter / Danny ElevenLabs allowlist, origin lock, and rate limit completely untouched. What the calls are about and how the screen looks stay as in [page 36](36-town-calls.md).

---

## 1. What Salim decided

- *(Dec 17, 2026)* **We run the call ourselves.** Our server handles the turns, the words, and the rules. The ElevenLabs Agent product goes away on `coqui-next/`.
- *(Dec 17, 2026)* **He is called Juan.** Salim asked to rename Danny, and an AI chose the name Juan (`#1720`). Older pages and code names may still say Danny; it is the same character. `historia/notas/danny-prompt-v3.md` keeps its file name and stays untouched.
- *(Dec 17, 2026)* **Gemini writes his lines**, not Claude. The model is `gemini-3.5-flash-lite` (an AI's choice: Google's fastest model in that family, no shutdown date).
- *(Dec 17, 2026)* **ElevenLabs is the only voice company in v1.** It speaks Juan's lines (`eleven_v4_turbo`) and turns the learner's speech into text (`scribe_v3_live`).
- *(Dec 17, 2026)* **His voice can be any Puerto Rican one.** It starts as the current voice, `Danny-Boricua`, mapped behind one server-side logical voice alias so changing it needs no app release (overrides "his voice stays as it is" in page 36).
- *(Dec 17, 2026)* **Built for the TypeScript app** (`coqui-next/`, Epic `#1571`), not Flutter.
- *(Dec 20, 2026)* **Apply verified Dec 20 engineering findings:** Salim approved incorporating the verified engineering findings from the Dec 20 architecture audit into Coquí's implementation plan (keeping paid provider checks gated on Salim's explicit spend approval). The specific server reducer, picture handshake, and fake-only test architecture in §2–§4 are AI engineering choices (`#1965`).

---

## 2. Architecture & structural fixes for the Dec 17 bugs (AI engineering design)

Reusing the landed `coqui-next/services/call-relay/` foundation (`POST /v1/call-token` at `wire.ts:1` and `WSS /v1/call/ws?ticket=...` at `wire.ts:2`, which already passes 95/95 security/quota tests — note: do **not** introduce a second `/v1/voice/session` path that conflicts with `wire.ts:2` and `call-url.ts:47`), the AI engineering design adds a `<2 ms` deterministic server reducer (Plan → Diff → Validate → Apply) so the three Dec 17 bugs become structurally impossible and all automated tests run 100% fake/zero-spend until paid gates are approved:

```text
@coqui/feature-speaking (UI, captions, Help, verified progress writes)
  -> @coqui/platform (mic capture, local VAD, half-duplex playback, authenticated WSS /v1/call/ws)
  -> @coqui/call-relay (existing auth, App Check, quotas & lease control)
       |- ElevenLabs Scribe v3 Live (1 warm session per call; commit_strategy: turn_prediction; zero vocab hints)
       |- <2 ms Deterministic Turn Reducer (gateTurn: Plan -> Diff -> Validate -> Apply)
       |- Committed ActionOutcome
       |    |- Path A (Fast): reviewed lines for Help, silence, goodbye, unambiguous negatives (~449 ms)
       |    '- Path B (Dynamic): Gemini 3.5 Flash-Lite (550-tok projection, thinking_level: "minimal", store: false)
       |- Whole-line validator (max 1 retry -> safeLine)
       '- ElevenLabs eleven_v4_turbo -> revision-tagged PCM16 audio + audio_end / playback_done receipts
```

### How this permanently eliminates all three Dec 17 bugs (§7)
1. **Bug A — Showing a picture for words that have none (`"hola"`, `"bien"`):**
   - Joining Call 1's 10 Town items (`content/town/es/items.json`) against `historia/libros/word_assets/index.json` shows **4 of 10** have dedicated PNGs (`mamá`, `abuelo`, `familia`, `casa`) and **6 of 10** do not (`hola`, `bien`, `hermana`, `aquí`, `¿cómo estás?`, `hasta mañana`).
   - **Fix:** Two-stage picture handshake (`show_picture` → `picture_result`, 150 ms fallback to `nonVisualAlternative`) intersected with the server's verified PNG catalog. Gemini has **no** tool to choose `show_picture` and is never permitted to emit `"¿Qué es esto?"` unless `ActionOutcome.picture` was verified and acknowledged as rendered (broken label fallback never counts as shown).
2. **Bug B — Answering `"Sí."` when the learner said `"No."`:**
   - **Fix:** `LearnerEvidence` separates **`polarity`** (`positive | negative | unknown`) from **correctness**. A negative utterance commits `action: 'acknowledge_negative'` (or a neutral follow-up such as `"¿Y abuelo?"`), and the whole-line validator rejects any affirmative acknowledgement on a negative outcome.
3. **Bug C — Truncated Help (`"¿Quién está en casa? ¿Quién"`) & silent audio drops:**
   - **Fix:** Help bypasses LLM generation entirely — the server already knows `lastQuestion` and `firstWordHint` (`"¿Quién está en casa? Mamá."`). At the transport layer, `audio_end` / `playback_done` receipts replace silent queue drops in `call-audio-engine.ts:184-208` and premature shutdown on `ended`.

### Planned relay & speaking gap fixes (open stories in Epic `#1944`)
None of the implementation stories below are merged on `main` yet; at this commit the relay still discards post-auth frames and the speaking controller still carries the legacy paths:
- **Relay (`coqui-next/services/call-relay/`, CODEOWNERS, planned in `#1964`–`#1965`):** (1) forward post-auth `ClientMediaFrame`s instead of discarding them (`socket-session.ts:359-386`); (2) emit `media_ready` only after `control.confirmed` resolves true; (3) add synchronous pre-billable `tryBeginTurn()`; (4) reject empty/insufficient `wordsOpen` on Town catalogs instead of expanding to every word (`request-body.ts:75-88`); (5) give server sole authority to trigger and finish timed `goodbye`.
- **Speaking (`@coqui/feature-speaking`, planned in `#1966`, `#1968`):** Remove obsolete `web-call-session.ts` ElevenLabs conversation bundle & exports, unify duplicate `CallStartError` (`call-contracts.ts:36`) onto `@coqui/contracts`, fix `CallReview.answer()` (`call-review.ts:34`) so Help **never** records an ear failure, enforce Town's 3-key/6-open unlock (`doc 36:25-38`) and 1-heard-utterance completion across all endings (including `pageHide`), and remove duplicate client-side 8 s auto-Help (`call-controller.ts:852-865`).
- **Zero-WASM verification (planned in `#1969`):** Verify capture/resampling at 44.1 kHz and 48 kHz with `WebAssembly` unavailable, decoupling the legacy Flutter-tree `libsamplerate.worklet.js` reference in `apps/coqui/vite/worklet.ts:8` before Flutter retirement.

---

## 3. One turn, latency budget & 40-turn context projection

### Turn flow
1. Pickup is instant: each call's approved opening line plays locally while the authenticated socket confirms (`media_ready`). Captured mic audio is never transmitted before `media_ready`.
2. **One warm Scribe v3 Live session per call** (never open a fresh socket per short reply, avoiding ~2 s initial buffering) using `commit_strategy: "turn_prediction"` (`end_of_turn_threshold: 0.90`, `eager_end_of_turn_threshold: 0.60`, `vad_silence_threshold_secs: 1.4`). Never send vocabulary lists as recognition hints.
3. On final recognition (or Help / silence / goodbye), `gateTurn()` commits an immutable `ActionOutcome` in `<2 ms`.
4. Path A uses reviewed complete lines (0 ms LLM); Path B calls Gemini 3.5 Flash-Lite (`thinking_level: "minimal"`, `max_output_tokens: 64`, `store: false`) with a **bounded 550-token CQRS state projection** (`300` static prefix + `130` dynamic state/outcome + `100` last 2 exchanges + `20` repair allowance — constant across 100 turns, defeating Context Rot).
5. Whole-line validation runs before TTS (max 1 retry if time budget allows, else `safeLine`). ElevenLabs `eleven_v4_turbo` streams PCM16 audio; Juan cannot be interrupted in v1 (half-duplex mic suppression prevents speaker echo).

### Modeled latency budget (end of learner sound → first audible Juan sample)
| Component | Path A (Reviewed fast path) | Path B (Dynamic Flash-Lite) | Path C (Matching eager-turn speculative text, opt-in) |
| --- | ---: | ---: | ---: |
| Last capture chunk + upstream delivery | 55 ms | 55 ms | 55 ms |
| Endpoint prediction + final STT | 155 ms | 155 ms | 155 ms |
| `gateTurn()` + whole-line validation | 2 ms | 4 ms | 4 ms |
| Remaining Gemini time | 0 ms | 550 ms | 300 ms |
| ElevenLabs v4 Turbo first audio | 160 ms | 160 ms | 160 ms |
| Return network + playback buffer | 75 ms | 75 ms | 75 ms |
| **Estimated first audible sound** | **447–449 ms** | **~999 ms** | **~749 ms** |

- **Targets (measured from learner's last sound to Juan's first audible sample):** complete answers **p50 ≤ 1.0 s**, **p90 ≤ 1.5 s** (stretch **p50 ≤ 800 ms**). Never synthesize speculative audio before final commitment. For trailing/incomplete answers held 1.4 s, use a locally available support line so hold expiry does not miss the 1.5 s mark.

---

## 4. Price & hard spending controls

Estimates for a 5-minute A1 call (~40 turns, 90–300 s billed Scribe audio, 1,100 characters from Juan, **uncached** 550-token Gemini projection at 16 output tokens/turn):

| Part | Verified Dec 2026 rate | Low case | Conservative case |
| --- | --- | ---: | ---: |
| Juan's voice, `eleven_v4_turbo` | `$0.04` / 1,000 chars | `$0.0440` | `$0.0440` |
| Hearing the learner, Scribe v3 Live | `$0.22` / hour | `$0.0055` (90 s) | `$0.0183` (300 s) |
| What Juan says, Gemini 3.5 Flash-Lite (`$0.30` in / `$2.50` out, uncached) | 22K in / 640 out (40 turns) | `$0.0082` | `$0.0082` |
| Server, Cloud Run | shared | `$0.0010` | `$0.0080` |
| **Total per 5-min call** | | **`$0.059`** | **`$0.079`** |
| ElevenLabs Agent legacy baseline ([page 05](05-build-and-tools.md)) | 650 credits/min | | **`$0.540`** |

- One call/day for 30 days is **~$1.76–$2.36/month** (or ~$2.69/month with 25% extra abandoned synthesis) vs. ~$16/month on the old agent. If 20 turns take the reviewed fast path, uncached LLM cost drops to **~$0.0041/call**. Budget the uncached `$0.0082` case (do not rely on guaranteed implicit cache hits on a 300-token prefix).
- **Hard spending envelope (new `spend-budget.ts`, planned in `#1965`):** Keep all existing `call-relay` count limits (1 concurrent/caller, 3/caller/UTC day, 12 global/UTC day, 2 global concurrent, 7 min + 15 s goodbye grace, 100 turns max) **plus** atomic per-call and per-UTC-day caps on synthesis characters, STT seconds, and Gemini tokens so 100-turn calls cannot breach the `$1.50/day` target.
- **Provider swappability:** Keep `RecognitionPort`, `SpeechSynthesisPort`, and `DialoguePort` behind clean server-side interfaces (v1 implements ElevenLabs + Gemini only; zero alternative providers built in v1) so future languages or provider changes require zero UI/reducer rewrites.

---

## 5. Rules the server enforces

Every line is validated before TTS:
- Every token is in the call's two word lists, the call's title, approved glue, or the opening.
- A1 lines are short (2–5 words/sentence, ≤ 120 chars, balanced Spanish punctuation, at most 1 question; explicit approved exceptions for opening, goodbye, single-word Help hints, and model answers).
- Zero banned pet names, zero English, no name for the learner, and exact agreement with `ActionOutcome.polarity` and verified `picture`.
- Failed candidate gets at most 1 retry if deadline permits, then `ActionOutcome.safeLine`.
- **Credit for speaking:** Awarded once per canonical `townItemProgressKey` on **final** recognized learner speech matching the call's open list. Never hint the speech recognizer with the call's word list. A call never marks a word wrong (including Help or silence). Marks call done after ≥ 1 heard learner utterance and adds learning minutes without awarding a streak day.
- **Privacy:** Zero audio or transcripts in logs, analytics, or Firestore. Gemini uses `store: false`; verify ElevenLabs zero-retention account settings before external users call.

---

## 6. Build order on `coqui-next` (Epic `#1944`)

Tickets `#1603–#1608` are **closed** (relay auth/quota foundation and platform transport landed). Remaining work is tracked cleanly under Epic `#1944`:
1. `#1960` (`JC01`, `lane:next-contracts`, manual review) — Call & course contract extensions.
2. `#1961` (`JC02`, `lane:content`, `status:ready`) — `content/town/es/calls.json` & bounded `call_a1_1` graph (`$0`).
3. `#1962` (`JC03`, `lane:next-content-tools`) & `#1963` (`JC04`, `lane:next-content`) — Static verifier/snapshot emitter & Town call loader.
4. `#1964` (`JC05`) → `#1965` (`JC06`, `lane:next-call-relay`, CODEOWNERS) — Confirmed-only `/v1/call/ws` media bridge, `<2 ms` deterministic turn/picture engine, injected provider adapters & spend envelope (100% fake tests, providers off by default).
5. `#1966` (`JC07a`, `lane:next-feature-speaking`) — Remove obsolete `WebCallSession` & unify `CallStartError`.
6. `#1967` (`JC08`, `lane:next-platform`, CODEOWNERS) — Local VAD, half-duplex, typed controls, `playback_done` & `picture_result`.
7. `#1968` (`JC07b`, `lane:next-feature-speaking`) — Town call eligibility (3 keys/6 open), verified pictures & zero-penalty Help/progress rules.
8. `#1969` (`JC09`, `lane:next-asset-pipeline`) — Inventory call worklet/PNGs/opening & prove zero-WASM resampling.
9. `#1970` (`JC10`, `lane:next-app`) — Wire relay for explicitly enabled Spanish A1 builds.
10. `#1971` (`JC11`, `lane:next-e2e`) — Zero-spend synthetic-audio 40-turn fake-relay E2E suite.
11. `#1972` (`JC12`, `lane:docs`, `status:needs-salim`) — **Paid Gate** (beginner STT, live 40-turn latency, physical Gate D1).

---

## 7. Verification & pending paid gates

Local checks from Dec 16–17, 2026 (Salim approved `$0.50` cap; ~`$0.16` spent so far):

| Check | Passes when | Status |
| --- | --- | --- |
| Rules & 6 scenarios in `danny-prompt-v3.md` | 0 out-of-list words reach learner; ≤ 1 in 20 needs safe line | **Passed** with title words allowed (0/108 needed safe line); structural fixes for the 3 weak spots move into `gateTurn()` (`#1965`). |
| 40-turn pause (including real STT) | Complete answers p50 ≤ 1.0 s, p90 ≤ 1.5 s | **Pending (`#1972`)** — Dec 17 run excluded STT (p50 1.00 s, p90 1.10 s). Re-measure after `#1965` fast-path + Scribe `turn_prediction`. |
| Beginner recognition (3 consenting adults × 10 words) | ≥ 9/10 right words heard, 0 wrong words credited | **Pending (`#1972`)**. |
| Physical Gate D1 (`platform/README.md:305-327`) | 1 real cellular call each on iPhone & Android + Bluetooth/speaker + ≤ 1 s recovery | **Pending (`#1972`)**. |

## 8. Not in version 1

Barge-in interruption, speculative TTS synthesis, second LLM intent-parsing call, persistent cross-call transcripts/vector memory, local ONNX/WASM speech models, alternative voice companies, ambient phone noise, A2+, French, and Arabic.
