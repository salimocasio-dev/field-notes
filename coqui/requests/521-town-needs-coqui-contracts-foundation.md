# Town foundation contracts (`coqui_contracts`)

## What I need

In `coqui_contracts` (pure Dart, zero Flutter imports, backward-compatible A1 JSON serialization):

1. **Reading skill & Town progress hooks (`lib/src/progress.dart`):**
   - Add `Skill.read` to `enum Skill { ear, mouth, read }`.
     - **Downstream exhaustive-switch & `Skill.values` audit required:** Adding a third value to `enum Skill` can break exhaustive `switch (skill)` statements AND silently alter loops over `Skill.values` (mastery, "all skills done", due counts); audit both across the workspace with a regression test on the `contracts/` branch (per `tools/lanes.json` `contracts_conformance_paths`).
   - Add optional lazy `SkillRecord? read` to `WordRecord` (omitted from `toJson()` when null/untouched so existing A1 saves stay byte-identical; `fromJson` tolerates a missing `'read'` key).
   - Add optional `TownProgressStore` interface + `extension TownProgress on ProgressStore` (same non-breaking extension pattern as `CallProgressStore` / `LanguageProgressStore`):
     - `bool isMet(String w)` — true once the learner has acted on `w` (free tapping and ambient audio never call `markMet`). Persisted in `PalabrasStore` JSON under a backward-compatible optional key (`met: true`, omitted when false).
     - `bool needsSessionRecheck(String w)` — set `true` by `markMet(w)` and persisted (`recheck: true`, omitted when false) so closing/restarting the app before finishing the initial check still requires that check before normal spacing takes over; cleared to `false` on the first successful re-check.
     - `void markMet(String w)` — records initial interactive encounter only (never called on ambient `heard()` or free tap).
     - `bool isFullyLearned(String w)` — true **only** when `Skill.mouth` has succeeded; listening (`Skill.ear`), reading (`Skill.read`), and Quiet mode replies never make a word fully learned.
     - `void presumeSpread(List<String> words, List<String> stories, List<Object?> log, {required Rng rng, int minDays = 14, int maxDays = 21})` — mirrors existing `ProgressStore.presume(words, stories, log)` (same `stories` and level-check `log` parameters for parity) while spreading initial due dates deterministically across `minDays..maxDays` via `rng`.

2. **Speech confidence & top-1 helper (`lib/src/speech.dart`):**
   - Add optional `double? confidence` and `String? get topGuess => alternatives.isEmpty ? null : alternatives.first` to `SpeechResult`.
   - **Concrete adapter normalization rule:**
     - Mobile (`speech_to_text`): if `result.hasConfidenceRating && result.confidence > 0.0`, pass `result.confidence.clamp(0.0, 1.0)`; otherwise pass `null`.
     - Web Speech (`SpeechRecognitionAlternative.confidence`): browsers that omit confidence (including Android Chrome and Safari) return `0.0`; pass `confidence > 0.0 ? confidence.clamp(0.0, 1.0) : null`.

3. **Town world, pack, layout & appearance contracts (new `lib/src/town.dart`, exported from `lib/coqui_contracts.dart`):**
   - `enum CefrLevel { a1, a2, b1, b2 }`
   - `enum ItemKind { word, phrase, pattern, verbForm }` (`verbForm` supports the 48 standalone high-frequency irregular past, imperfect, and polite-request verb forms in `docs/proyecto/30-a2-pr-lexicon.md`)
   - `enum SpeakingTier { active, receptiveFirst }` (supports 100% listening/reading vs 60%–70% active speaking tiering from `docs/proyecto/30-a2-pr-lexicon.md`; defaults to `SpeakingTier.active` when omitted on non-A2 items)
   - `enum NeedArea { hungry, tired, messyHome, bills, lonely }`
   - `enum TownTimeBlock { morning, midday, afternoon, evening, night }`
   - `TownItem`: `String id`, `String lemma`, `ItemKind kind`, `CefrLevel level`, `SpeakingTier speakingTier` (default `SpeakingTier.active`), `String? situationId` (e.g. `'s1'`..`'s10'`), `NeedArea? area`, `bool isFalseFriend` (default `false`), `Map<String, String> forms` (`singular`, `plural`, `gender`, `article`, `measureWord`, etc.), `List<String> synonyms`, `Set<String> tags`, `bool isCore`.
   - `TownDialogueRule`: `String id`, `Map<String, Object?> criteria`, `String template`, `String? clipId`, `int cooldownTicks`, `String? dueWordSlot` (at most one due-word slot per graded line).
   - `TownLayout` (coherent small-town street graph, JSON round-trip):
     - `List<TownNode> nodes` (`String id`, `double x`, `double y`)
     - `List<TownStreet> streets` (`String id`, `String fromNodeId`, `String toNodeId`, `List<({double x, double y})> waypoints`)
     - `List<TownBuilding> buildings` (`String id`, `String nodeId`, `CefrLevel lockedUntilLevel`, `List<String> unlockWords`, `String entryRoomId`, `NeedArea? primaryArea`)
   - `TownRoomLayout` (data-driven interior/exterior layout, JSON round-trip):
     - `String id`, `String buildingId`, `CefrLevel level`, `int sizeW`, `int sizeH`, `Map<String, ({double x, double y})> spots`,
     - `List<TownTouchArea> touchAreas` (`String id`, `String? itemId`, `double x`, `double y`, `double w`, `double h`),
     - `List<TownSignAnchor> signAnchors` (`String id`, `String textKey`, `double x`, `double y`, `double w`, `double h`),
     - `List<({double x, double y})> walkablePolygon`,
     - `List<TownOverlaySpec> dynamicOverlays` (`String id`, `String kind`, `String stateFlag`, `double x`, `double y`).
   - `CharacterAppearance`: `String bodyId`, `String skinToneId`, `String hairId`, `String hairColorId`, `String accentColorId`, `List<String> gearIds`, JSON round-trip.
   - `TownSave` (`int schemaVersion = 1`): `int townDay`, `TownTimeBlock timeBlock`, `String currentBuildingId`, `int money`, `int slumpLevel`, `List<String> ownedHomeItems`, `List<TownPlan> activePlans` (`String id`, `String wordId`, `String buildingId`, `int townDay`, `TownTimeBlock timeBlock`), `CharacterAppearance appearance`, `Map<String, int> dialogueCooldowns`, `Map<String, Object?> worldFlags`, `int normalDailyNeedTarget`, `String lastRealDayUtc`, JSON round-trip.
   - Sealed `TownCommand` hierarchy: `TapObject`, `TapPerson`, `SubmitListeningPick`, `SubmitSpeech`, `SubmitQuietBubble`, `RepeatPrompt`, `WalkAway`, `TravelTo`, `SleepAtHome`, `BuyItem`, `PlaceHomeItem`, `UpdateAppearance`.
     - **Quiet mode contract (`SubmitQuietBubble`):** Allowed only at `A2+` when an interaction cannot be acted out with room objects (rejected at `A1`). Dispatches dialogue progression only and **never** calls `ProgressStore.answer` or awards listening/speaking/mastery credit (prevents any self-report / "I said it" path under Standing Rule 4).
   - Immutable `TownSnapshot` (active building/room, time block, town day, need indicators without raw numbers, slump tier, active prompt/dialogue, home item states, active plans, money, appearance).
   - Abstract interfaces `TownEngine` and `TownPack`:
     - `TownPack` exposes `Language language`, `TownLayout layout`, `Map<String, TownItem> items`, `Map<String, TownRoomLayout> rooms`, `List<TownDialogueRule> dialogueRules`, `Map<int, Map<String, String>> countWords` (integer count `1..5`+ → morphological form key such as `'default'`/`'m'`/`'f'` → written-out number word), and `Map<String, String> digitWords` (ASR digit strings like `'3'` → target-language word like `'tres'`).

## Acceptance tests requested for `#521`

- Existing A1 `WordRecord` with `read == null` serializes byte-identical to today (no `'read'` key written), and `WordRecord.fromJson` tolerates JSON without `'read'`.
- `WordRecord` with a populated `read` `SkillRecord` round-trips cleanly through `toJson`/`fromJson`.
- Full JSON round-trip tests for `TownSave` (`schemaVersion: 1`), `CharacterAppearance`, `TownItem`, `TownLayout`, and `TownRoomLayout`.
- `SpeechResult.topGuess` returns `null` when empty and `alternatives.first` when populated; `confidence` preserves `null` and `[0.0, 1.0]` values.
- Any exhaustive `switch (skill)` and `Skill.values` iteration across the workspace compiles and preserves existing A1 behaviour with `Skill.read`.
- Downstream behaviour test ownership: `TownProgressStore` (`markMet`/`needsSessionRecheck`/`isFullyLearned`/`presumeSpread`) runtime tests are verified in `#523` (`coqui_progress`); `SubmitQuietBubble` A1-rejection and zero-credit tests are verified in `#526` (`coqui_world`).

## Why

Story `#521` (`T0.1`, Epic `#512`, `docs/proyecto/28-town-epics.md`) unlocks all Wave-1 Town lanes (`coqui_progress` `#523`, `coqui_testing` `#524`, `coqui_world` `#525`–`#527`, `coqui_pixel` `#528`, `coqui_wiring` `#529`, `coqui_platform` `#532`, `design`/`coqui_ui` `#534`, and `coqui_content` `#540`) so they can build in parallel without modifying `coqui_contracts` from downstream lanes.

## What I am using meanwhile

Nothing yet — Wave-1 downstream stories (`#523`–`#544`) are held at `status:blocked` on `#521` until `coqui_contracts` lands with Claude sign-off and cross-company review.

## Order and branch

- Story: `#521` (`T0.1`, Epic `#512`)
- Request filed on branch: `lane/docs/512`
