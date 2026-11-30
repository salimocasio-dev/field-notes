# Request: Import source seams on `Services` in `coqui_wiring`

## What I need

Three optional named members on `Services`, each defaulting to null, so every existing `Services(...)` call keeps compiling:

- `ScannedPageReader? scannedPages`
- `WebPageFetcher? webPages`
- `ShareInbox? shareInbox`

Then `feature_library`'s module passes them to `ImportScreen` (`scannedPageReader`, `webPageFetcher`, `shareInbox`); that step is `feature_library`'s own.

This needs the `coqui_contracts` request from the same order first.

## Why

Order #117 (N5.6). Features reach platform capabilities through `Services`.

## What I am using meanwhile

`ImportScreen` takes its own optional parameters with the local types of `feature_library/lib/src/import_sources.dart`; `LibraryModule` passes none, so the screen shows its notes and no Share line. Tests pass the fakes of `feature_library/test/import_fakes.dart`.

## Order and branch

- Order: #117
- Branch: `lane/feature_library/117`
