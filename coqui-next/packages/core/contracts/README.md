# @coqui/contracts

The shared types and rules of the TypeScript app: stored JSON schemas, word-key rules,
storage keys, the backup file shape, the Mulberry32 random source and the TownStage
contract. It is a TypeScript port of `coqui/packages/core/coqui_contracts` (the Dart
originals stay the reference), so both apps read the same saved data.

The package has no dependencies. `src/` imports only its own files and never touches the
DOM, the host clock, the time zone or a random source. `src/index.ts` is the only public
surface.

## What is here

| Area | Files |
| --- | --- |
| Platform seams | `platform.ts`, `audio.ts`, `speech.ts`, `phone-voice.ts`, `external-url.ts`, `import-sources.ts`, `subscribable.ts`, `time.ts` |
| Text rules | `normalize.ts`, `latin-rules.ts`, `normalize-table.ts`, `language.ts`, `dart-lowercase.ts`, `dart-unicode-classes.ts` |
| Words and progress | `word-progress-key.ts`, `word-keys.ts`, `added-words.ts`, `progress-records.ts`, `progress-store.ts` |
| Saved data | `storage-keys.ts`, `backup.ts`, `backup-envelope.ts`, `backup-books.ts`, `book-store.ts` |
| Course and app | `course.ts`, `dictionary.ts`, `entitlements.ts`, `routes.ts` |
| Town | `town/` |
| Town renderer seam | `town-stage.ts` |
| Random | `mulberry32.ts` |

`word-keys.ts` also holds the pure merge and alias-folding rules from
`coqui_progress/lib/src/palabras_word_records.dart`.

## Deliberately not ported

- `check.dart`
- `repaso.dart`
- `call.dart`
- `video_shelf.dart`
- `video_link.dart`
- `word_pictures.dart`
- the rest of `import_sources.dart` (`ScannedPageReader`, `WebPageBlockedException` and the Share inbox types; only `FetchedWebPage` and `WebPageFetcher` are here)
- the file picker types of `book_import.dart` (only `BookFileStore` and its
  storage-full error are here)
- what depends on the files above: the stage exam route, and the `CourseCatalog`
  extensions declared in `word_pictures.dart` and `repaso.dart`

Each is ported when the story that uses it files a request in `coqui/requests/` to the
`next-contracts` lane.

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
