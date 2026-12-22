# @coqui/contracts

The shared types and rules of the TypeScript app: stored JSON schemas, word-key rules,
storage keys, the backup file shape, the Mulberry32 random source and the TownStage
contract. It is a TypeScript port of `coqui/packages/core/coqui_contracts` (the Dart
originals stay the reference), so both apps read the same saved data.

The package declares no dependencies and has one outside import: `zod`, used only by the Quest
Factory files in `src/quest/` and resolved from the workspace root until a request lands that
declares it here (`coqui/requests/1761-next-contracts-needs-next-workspace-zod-dependency.md`).
Every other file in `src/` imports only its own files, and none touches the DOM, the host
clock, the time zone or a random source. `src/index.ts` is the only public surface.

## What is here

| Area | Files |
| --- | --- |
| Platform seams | `platform.ts`, `audio.ts`, `speech.ts`, `phone-voice.ts`, `external-url.ts`, `import-sources.ts`, `subscribable.ts`, `time.ts` |
| Text rules | `normalize.ts`, `latin-rules.ts`, `normalize-table.ts`, `language.ts`, `dart-lowercase.ts`, `dart-unicode-classes.ts` |
| Words and progress | `word-progress-key.ts`, `word-keys.ts`, `added-words.ts`, `progress-records.ts`, `progress-store.ts` |
| Saved data | `storage-keys.ts`, `backup.ts`, `backup-envelope.ts`, `backup-books.ts`, `book-store.ts` (also the file picker types) |
| Course and app | `course.ts`, `dictionary.ts`, `entitlements.ts`, `routes.ts` (also the stage exam route) |
| Repaso | `repaso.ts` (data, parser, catalog capability), `repaso-serving.ts` (serving rules) |
| Word pictures | `word-pictures.ts` |
| Level check and stage exams | `check.ts` (levels, scoring, records, `CheckProgressStore`), `check-test.ts` (test shapes, parser, `CheckCatalog`) |
| Calls | `call.ts`, `call-frames.ts` (Town call frames) |
| Videos | `video-link.ts`, `video-shelf.ts` |
| Town | `town/` |
| Town renderer seam | `town-stage.ts` (also the optional actor mood, gaze and prop-state fields) |
| Town Living World (optional) | `town-resources.ts`, `town/life.ts`, `town/life-save.ts`, `town/ownership.ts`, `town/env-traces.ts` |
| Town actions (optional stage capability) | `town-actions.ts`, `town-action-ledger.ts` |
| Random | `mulberry32.ts` |
| Quest Factory | `quest/`: `ids.ts` (id format, issue lines), `world-manifest.ts` (manifest and id enum factory), `spatial-room.ts`, `declarative-quest.ts`, `extended-quest.ts` (strict superset for authored packs; not a wire schema), `wire-schema.ts` (strict cross-provider JSON Schema) |

A `CallBrief` in `course.ts` may carry optional Town call metadata (`town`); legacy briefs have none.

Town actions are an optional TownStage capability, added in #1732 for the 3D Family House: a
stage that supports them also implements `TownStageActions`, detected with
`supportsTownStageActions`. `TownStage`, its commands, events and snapshot (still version 1) are
unchanged. `createTownActionLedger` is the shared rule that gives every action exactly one terminal
outcome and drops late or duplicate events.

Living-World contracts (#1949) are additive and optional; existing data and behaviour are unchanged:

- Stage: an actor may carry a `mood` and a `lookTarget`, a snapshot may carry `propStates`, and
  `turnTo` takes a `style` (`immediate` or `reactive`). A snapshot without them is still valid.
- `town-resources.ts`: coordinate-free Smart Spot resources (capacity, postures, verbs) that
  several stage spot ids may alias, with `validateSpotResourceCatalog` and `resolveSpotResourceId`.
- `town/life.ts`: a per-locale fact dictionary and isolated authored storylets, with structural
  validators (caption, chain and duration caps, the no-leak rule).
- `TownSave.life`, `TownSave.ownership` and `TownSave.envTraces` are optional and omitted when empty,
  each with a bounded, versioned codec (`life` is a compact symbol table). A save without them
  reads and writes byte for byte as before.
- `town-action-ledger.ts`: `checkpoint()`, `restoreTownActionLedger` and a JSON codec, so a ledger
  can be saved and resumed.

`word-keys.ts` also holds the pure merge and alias-folding rules from
`coqui_progress/lib/src/palabras_word_records.dart`.

## Deliberately not ported

- The stage exam route is not a member of the `AppRoute` union: the shell's route handling
  is an exhaustive switch and would stop compiling. It is published on its own as
  `StageExamRoute`, `stageExamRoute` and `isStageExamRoute`, and joins the union once the
  shell handles it (see `coqui/requests/1705-next-contracts-needs-next-app-stage-exam-route.md`).
- From `check.dart`: the JSON codec and constructor checks of the result records
  (`@coqui/progress` owns them), `StageExamGroupResult` and the `toJson` of the test classes.
  `parseCheckTest` is the check feature's parser, which is stricter than `CheckTest.fromJson`
  (the header of `check-test.ts` lists how).
- The `CourseCatalog` capabilities of `repaso.dart` and `word_pictures.dart` accept a parsed
  value or null; a catalog that still returns raw JSON is read through `repasoDataOf` and
  `wordPictureIndexOf`, not through the `supports...` guards.
- Building a picture's address (`defaultWordImageUrl`) stays with the feature that shows it.
- Value equality, `hashCode` and `toString` of every ported Dart class.

Each piece that is still missing is ported when the story that uses it files a request in
`coqui/requests/` to the `next-contracts` lane.

The backup file codec (version conversion, restore, rollback, summaries) is not here
either: `parseProgressBackupEnvelope` checks only the shape of a file.

## TypeScript conventions

- A Dart enum is `export const X = [...] as const` plus
  `type X = (typeof X)[number]`. The values are the Dart names or JSON ids. No TS
  `enum`, `namespace` or parameter properties.
- A Dart abstract interface class is an `interface`.
- A Dart optional-capability interface is an `interface`, a `supportsX(object)` guard
  and free functions with the semantics of the Dart extension: they throw
  `UnsupportedCapabilityError` where Dart throws `UnsupportedError`, and return the
  Dart fallback where Dart has one.
- `Future<T>` is `Promise<T>`; `Stream<T>` is `Subscribable<T>`.
- A sealed class is a discriminated union. Without a JSON discriminator of its own, the
  `type` field is the Dart subclass name in lowerCamelCase.
- A value class is a readonly `interface`, with `parseX(json)` and `xToJson(value)`
  giving the same JSON as Dart. Parsers throw `TypeError` where Dart's casts,
  `ArgumentError` or `FormatException` would.
- Collections are readonly by type. Unlike Dart, they are not copied or frozen at run
  time except where a function says so. Value equality and `toString` are not ported.
- An instant is epoch milliseconds; a local calendar day is `LocalDayKey`
  (`YYYY-MM-DD`) or `CalendarDate`.
- Imports inside the package are relative and without extensions.
- Each ported function is marked with its Dart file and name. Behaviour is ported as
  it is, including faults; report them instead of fixing them here.

## Tests

`test/fixtures/parity-v1/` holds byte copies of fixtures from
`coqui-next/tools/parity/fixtures/v1/`; the tests check their SHA-256 against the
recorded digests. `test/fixtures/old-code.json` is
`coqui_contracts/test/fixtures/old_code.dart` encoded as JSON.

```sh
pnpm test
pnpm typecheck
```
