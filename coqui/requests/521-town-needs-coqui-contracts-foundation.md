# Town foundation contracts (`coqui_contracts`)

## What I need

In `coqui_contracts` (pure Dart, zero Flutter imports, zero breaking changes to existing stores or A1 JSON saves):

1. **Reading skill & Town progress hooks (`lib/src/progress.dart`):**
   - Add `Skill.read` to `enum Skill { ear, mouth, read }`.
   - Add optional lazy `SkillRecord? read` to `WordRecord` (omitted from `toJson()` when null/untouched so existing A1 saves stay byte-identical).
   - Add optional `TownProgressStore` interface + `extension TownProgress on ProgressStore` (same backward-compatible pattern as `CallProgressStore` / `LanguageProgressStore`):
     - `bool isMet(String w)`
     - `bool needsSessionRecheck(String w)`
     - `void markMet(String w)`
     - `bool isFullyLearned(String w)` (true only when `Skill.mouth` has succeeded; hearing or quiet mode alone is never true)
     - `void presumeSpread(List<String> words, List<String> stories, List<Object?> log, {required Rng rng, int minDays = 14, int maxDays = 21})`

2. **Speech confidence & top-1 helper (`lib/src/speech.dart`):**
   - Add optional `double? confidence` (`0.0..1.0`, nullable) and `String? get topGuess => alternatives.isEmpty ? null : alternatives.first` to `SpeechResult`.

3. **Town world, pack, layout & appearance contracts (new `lib/src/town.dart`, exported from `lib/coqui_contracts.dart`):**
   - `enum CefrLevel { a1, a2, b1, b2 }`
   - `enum ItemKind { word, phrase, pattern }`
   - `enum NeedArea { hungry, tired, messyHome, bills, lonely }`
   - `enum TownTimeBlock { morning, midday, afternoon, evening, night }`
   - `TownItem`: `id`, `lemma`, `kind`, `level`, `area` (`NeedArea?`), `forms` (`Map<String, String>` for `singular`, `plural`, `gender`, `article`, `measureWord`, etc.), `synonyms` (`List<String>`), `tags` (`Set<String>`), `isCore` (`bool`).
   - `TownDialogueRule`: `id`, `criteria` (`Map<String, Object?>`), `template`, `clipId` (`String?`), `cooldownTicks` (`int`), `dueWordSlot` (`String?` — enforces max 1 due word per graded line).
   - `TownLayout`: coherent small-town street graph (`nodes`, `streets`, `buildings` with coordinates, `lockedUntilLevel`, `unlockWords`, travel/drive route segments).
   - `TownRoomLayout`: data-driven interior/exterior layout (`id`, `buildingId`, `level`, `sizeW`, `sizeH`, `spots`, `touchAreas`, `signAnchors`, `walkablePolygon`, `dynamicOverlays` for lights/doors).
   - `CharacterAppearance`: `bodyId`, `skinToneId`, `hairId`, `hairColorId`, `accentColorId`, `gearIds` (`List<String>`), JSON round-trip.
   - `TownSave` (`schemaVersion = 1`): `townDay`, `timeBlock`, `currentBuildingId`, `money`, `slumpLevel`, `ownedHomeItems`, `activePlans`, `appearance`, `dialogueCooldowns`, `worldFlags`, `normalDailyNeedTarget`, `lastRealDayUtc`, JSON round-trip.
   - Sealed `TownCommand` hierarchy: `TapObject`, `TapPerson`, `SubmitListeningPick`, `SubmitSpeech`, `SubmitQuietBubble`, `RepeatPrompt`, `WalkAway`, `TravelTo`, `SleepAtHome`, `BuyItem`, `PlaceHomeItem`, `UpdateAppearance`.
   - Immutable `TownSnapshot` (active building, time block, town day, need indicators without raw numbers, slump tier, active prompt/dialogue, home item states, active plans, money, appearance).
   - Abstract interfaces `TownEngine` and `TownPack` (items, layouts, rooms, buildings, NPCs, dialogue rules, number-word map `1..5`+, `Language`).

## Why

Story `#521` (`T0.1`, Epic `#512`, `docs/proyecto/28-town-epics.md`) unlocks all Wave-1 Town lanes (`coqui_progress` `#523`, `coqui_testing` `#524`, `coqui_world` `#525`–`#527`, `coqui_pixel` `#528`, `coqui_wiring` `#529`, `coqui_platform` `#532`, `design`/`coqui_ui` `#534`, and `coqui_content` `#540`) so they can build in parallel without modifying `coqui_contracts` from downstream lanes.

## What I am using meanwhile

Nothing yet — Wave-1 downstream stories (`#523`–`#544`) are held at `status:blocked` on `#521` until `coqui_contracts` lands with Claude sign-off and cross-company review.

## Order and branch

- Story: `#521` (`T0.1`, Epic `#512`)
- Request filed on branch: `lane/docs/512`
