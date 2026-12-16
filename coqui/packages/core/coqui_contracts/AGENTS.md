# coqui_contracts

Models, interfaces, routes. Pure Dart.

- Kind: pure Dart (no Flutter SDK).
- Replaces: the shapes in palabras.js, curso.js, the story file; `norm`.
- One package is one lane. Branch: `lane/coqui_contracts/<order number>`, or `contracts/<n>` when a change must touch switches in other packages (see "How contracts change").
- Work orders: 02, by the orchestrator. After order 02 only the orchestrator changes a contract, through a request.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- The plan's row: nothing.
- Coquí packages: none.
- Third party: `collection` ^1.19.1.
- Dev only: `lints`, `test`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/coqui_contracts.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- Since order 02 it holds page 12, section 2: the models, the interfaces, the routes, `normalize` (PAL.norm, through `lib/src/normalize_table.dart`) and `Mulberry32`. `coqui/tool/contracts/make_fixtures.mjs` makes the table and the test fixtures from the old code.

- Order 27: `RepasoData` and its parts (`lib/src/repaso.dart`), the typed `historia/datos/repaso.json` that
  `coqui/tool/make_repaso.py --app` writes, and `RepasoCatalog` (`RepasoData? get repaso`). It is an interface of its own,
  not a member of `CourseCatalog`: a new member there would break the catalogs other packages' tests implement.
- The readers' fixes to Repaso: `RepasoServing` and `repasoServing(course, progress)` (same file): the one rule for which
  words Repaso can serve now (a word with a picture pair and a sentence of his, or a sentence of a story he has finished
  that scores it with two fair wrong tiles among the words he has met). The session's plan, the Palabras tab's Repaso
  card ("N words today") and the map's Today card all ask it; it gives null when the course has not read the games'
  data, and the caller then keeps today's rule (a word with a picture pair). `repasoStoryFinished`, `repasoTokens`.
- N2.1: `Language`, `LanguageDirection`, `WordToken`, `LanguageCatalog` + `CourseLanguage` extension (`course.language`,
  default `Language.spanish`, separate interface like `RepasoCatalog` so existing catalogs keep compiling), `Plan`,
  `Feature`, `Entitlements`, `AllowAllEntitlements`, four new routes (`LanguagesRoute`, `PlansRoute`, `ImportRoute`,
  `PlaceRoute`), and `CallBrief.agentId` (default `spanishCallAgentId`). Global `normalize()` stays, delegating to
  `Language.spanish.normalize`, documented as deprecated until N2.11 removes it.
- Issue `#5`: `CallBrief` fields `id`, `title`, `jobEn`, `isMain`, and nullable `photo`; `CallsCatalog` + `CourseCalls`
  extension (`course.callsFor(placeId)`, separate interface falling back to `[callFor(placeId)]`); `CallRoute(placeId,
  {callId})`; and `CallProgressStore` + `CallProgress` extension (`progress.callDone(callId)`, separate interface
  defaulting to `false`).
- Issue `#61`: `StoryMeta.minApp` (optional `int?`, omitted from JSON when null); `MinAppCatalog` + `CourseMinApp`
  extension (`course.minApp` defaulting to `null`, `course.minAppFor(storyId)` returning the higher of course/story
  `minApp` or `null`); and `AppNumberInfo` + `AppInfoNumber` extension (`info.appNumber` parsing the leading numeric
  prefix of `build` or `0` for unnumbered/`'dev'` builds, and `info.supportsMinApp(minApp)`).
- Issue `#171`: `CallProgressStore.markCallDone(callId)` + `CallProgress.markCallDone(callId)` (no-op fallback);
  `LanguageProgressStore` + `LanguageProgress` extension (`language`, `minutesOn(day)`, `stageMax`, `streakFreezes`)
  and `ProgressStoreCollection`; optional `Language? language` parameter on `repasoTokens` and `RepasoServing`
  (with `repasoServing` forwarding `course.language`); `VariableSpeedClipPlayer` + `ClipPlayerSpeed.playAtRate`;
  and `DeletableKeyValueStore` + `KeyValueStoreDelete.delete`.
- `lib/src/added_words.dart`: `AddedWord`, `AddedWordSource`, and `AddedWordsProgressStore` with the `AddedWordsProgress` extension on `ProgressStore`.
- `lib/src/book_import.dart`: `PickedImportFile`, `ImportFilePicker`, `BookFileStore` and `BookStorageFullException`.
- `lib/src/import_sources.dart`: `ScannedPageReader`, `WebPageFetcher`, `FetchedWebPage`, `WebPageBlockedException`, and the sealed `SharedImport` (`SharedText`, `SharedFile`) with `ShareInbox`.
- `lib/src/check.dart`: the level check and stage exam: `CheckTest`, `CheckPaper`, `CheckTask`, `CheckItem`, the result types (`SkillCheckResult`, `StageExamResult`), `CheckCatalog` with `CourseCheck`, and `CheckProgressStore` with `CheckProgress`.
- `lib/src/video_link.dart`: `isYouTubeVideoId`, `isYouTubePlaylistId`, `youTubeVideoId` and `youTubePlaylistId`. They never throw.
- `lib/src/video_shelf.dart`: `VideoShelfKind`, `VideoShelfCard` and `VideoShelfData` (with `==`, `hashCode` and `toString`; `VideoShelfData.empty`), and `VideoShelfSource` (`shelf`, `changes`): the read-only Videos shelf that screens outside the videos feature show. `shelf` never throws.
- `lib/src/external_url.dart`: `ExternalUrlOpener`, the typedef for opening a link in the YouTube app or the browser. It never throws and its future never fails.
- `lib/src/word_pictures.dart`: `WordPictureEntry`, `WordPictureIndex`, and `WordPictureCatalog` with `CourseWordPictures`.
- `lib/src/word_progress_key.dart`: `wordProgressKey(word)`, the one saved name of a word in the progress store (trim, collapse inner spaces, lowercase, accents kept; `addedWordKey` calls it), the optional `WordKeyMergeStore` (`mergeWordKey(from, into)`, its merge rules in its doc comment) and the `WordKeyMerge` extension on `ProgressStore` (`UnsupportedError` when not implemented). `TownItem.progressKey` (extension `TownItemProgressKey`, in `town_entities.dart`) is `wordProgressKey(lemma)`, never the item id; `TownPack.itemsForProgressKey(key)` (extension `TownPackProgressKeys`, in `town_engine.dart`) gives every item with that saved name, sorted by id.
- `lib/src/progress_backup.dart`: the one backup file. Constants `kBackupFormat`, `kBackupVersion`, `kBackupKeyPrefix`, `kBackupExcludedKeys`, `isBackupKey` and `backupFileName`; the optional `ListableKeyValueStore` (`KeyValueStoreKeys.keys`) and `ListableBookFileStore` (`BookFileStoreIds.bookIds`), which throw `UnsupportedError` when not implemented; `BackupFileSaver` (null only on cancel); `ProgressBackup` (`makeFile`, `inspect`, `restore` all or nothing, `eraseAll`), `BackupSummary` and `BackupFileException` with `BackupFileReason`. Seams only: the app implements `ProgressBackup`.
- `lib/src/town.dart` is a barrel that re-exports the Town contracts from `lib/src/town/`: `town_enums.dart` (`TownPoint` and the enums), `town_entities.dart` (`TownItem` with an optional `meaning`, `TownDialogueRule`, `CharacterAppearance`, `TownFlagCondition`, `TownNpc`), `town_layout.dart` (the layout `TownLayout`, `TownBuilding`, `TownStreet`, and rooms and doorways `TownRoomLayout`, `TownRoomDoorway`), `town_state.dart` (`TownPlan`, `TownSave`, `TownSnapshot` and the prompt types), `town_commands.dart` (the sealed `TownCommand` and its subclasses), `town_events.dart` (the sealed `TownEvent` and its subclasses) and `town_engine.dart` (`TownPack`, `TownEngine`, and the optional `RecordedClipsTownPack` read through the `TownPackRecordedClips.recordedClipIds` extension, null when a pack does not implement it, and the optional `LearningOutcomeTownEngine` (`recordLearningOutcome`) read through the `TownEngineLearningOutcome` extension, which returns false when an engine does not implement it). `town_codec.dart` holds the shared JSON and equality helpers and is not exported. Town files are standalone libraries (no `part`). A new `TownCommand` breaks exhaustive switches in other packages: add it on a `contracts/<n>` branch with a no-op arm in each of them, and a request for the real wiring.
- `lib/src/town/house_turns.dart` (exported through the `town.dart` barrel): the optional `HouseTurnsTownPack` read through the `TownPackHouseTurns.houseTurns` extension (null when a pack does not implement it), and the value classes `HouseTurns` (`slotById`, `slotForStep`), `HouseTurnSlot`, `HouseTurnOption`, `HouseTurnRedirect` and the enum `HouseTurnShape` (`plain`, `elige`). `fromJson` throws `FormatException` on malformed input and every collection is unmodifiable. No Spanish and no clip id in the contract: the turn data comes from the pack.
- `lib/src/phone_voice.dart`: `PhoneVoice` (`canSpeak`, `speak`, `stop`), the phone's own offline voice for a text the course has no recording for, reached as the optional `Services.phoneVoice`.
- `lib/src/dictionary.dart`: `DictionaryMeaning` (`headword`, `meaning`, with `==`, `hashCode` and `toString`) and `WordDictionary` (`languageCode`, `lookup`), the offline word meanings of page 38, section 6. An implementation never uses a network or a language model, never throws, and no returned future fails.
- `lib/src/routes.dart`: the sealed `AppRoute`. A new route breaks the shell's exhaustive switches (`addressOf`, `isLessonRoute`): add it on a `contracts/<n>` branch with one arm in each and its address both ways, and a request for the screen.
- Progress capabilities, each its own interface with an extension on `ProgressStore`: `FlushableProgressStore` (`flush`), `TownProgressStore`, `LevelProgressStore`, and `StreakDayProgressStore` (`addLearningMinutes` adds minutes and never marks a streak day; `recordStreakDay` marks today; `ProgressStore.addMinutes` does both), and `SkillPlacementProgressStore` (`presumeSkillSpread(skill, words, rng:, minDays:, maxDays:)`: Level Check placement for `Skill.read` and `Skill.mouth` only; touches only untouched records of that skill; never awards spoken mastery; the `SkillPlacementProgress` extension throws `UnsupportedError` when not implemented).
- `minutesOn(day)` reads the year, month and day of its argument as a civil day and ignores the time and the UTC flag. Callers pick the date in the learner's study calendar first.

## How contracts change

- **New capability = new interface; existing interfaces never gain members.** Adding an abstract member to an existing interface breaks implementers and fakes in other packages. Declare a new small `abstract interface class` for the capability and, when callers need a helper on the base interface, expose it via an `extension` that checks `this is NewCapability`.
- **No `abstract mixin class` defaults for contracts.** Most implementers use `implements`, which inherits no default implementation and would still break if a member were added.
- **Explicit fallback rule (never quiet success on sensitive capabilities).** When a store or platform lacks a capability, the caller must be told. For **delete, grant, pay, sign-in, and call tokens**, the fallback refuses or throws (for example `UnsupportedError`) and never reports quiet success. Safe read-only queries may return a documented default only when that default cannot mask a failed write, deletion, grant, payment, sign-in, or token request.
- **Conformance branches (`contracts/<n>`).** A `contracts/<n>` branch may pair changes in `coqui/packages/core/coqui_contracts/lib/` with small in-place conformance edits in existing `.dart` files of implementing packages (capped at 6 added+deleted lines per file to accommodate `dart format` wrapping of one-line `implements`/`@override` updates). Both `coqui/tool/check_boundaries.dart` and `.github/scripts/check_lanes.py` (via `tools/lanes.json`) enforce `^contracts/[0-9]+$`, require a change under `coqui/packages/core/coqui_contracts/lib/`, and deny locked paths (Danny/ElevenLabs call code, mobile build configs, and `historia/cuentos/`).

## Run and test it alone

```
cd coqui/packages/core/coqui_contracts
dart test -p vm
dart test -p chrome   # needs CHROME_EXECUTABLE, see the runbook
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```

## Lines that apply

Quoted exactly from the pages. Where this file and a page differ, the page wins.

None apply directly.
