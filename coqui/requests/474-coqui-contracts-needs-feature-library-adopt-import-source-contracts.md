# Request: `feature_library` adopts the import source contracts

## What I need

1. Delete the local `ScannedPageReader`, `FetchedWebPage`, `WebPageBlockedException`, `WebPageFetcher`, `SharedImport`, `SharedText`, `SharedFile` and `ShareInbox` from `lib/src/import_sources.dart`. Delete the file if nothing is left.
2. Use the `coqui_contracts` ones. `SharedFile.file` is then the contracts' `PickedImportFile`, which needs the #371 adoption request (`371-coqui-contracts-needs-feature-library-adopt-import-contracts.md`) done first or together.
3. Remove the `hide` names order #474 added, in these files (all under `coqui/packages/features/feature_library/`): `lib/src/book_importer.dart`, `lib/src/import_screen.dart`, `test/web_share_screen_test.dart`, `test/import_fakes.dart`, `test/web_page_parser_test.dart`, `test/pdf_parser_test.dart`.
4. Remove the `// dart format off` / `// dart format on` pairs order #474 put around the `coqui_contracts` import in `lib/src/book_importer.dart`, `lib/src/import_screen.dart`, `test/web_share_screen_test.dart` and `test/import_fakes.dart`.

## Why

Order #474 moved these types into `coqui_contracts`. The local copies, the `hide` names and the format-off pairs are temporary.

## What I am using meanwhile

The local types, which the `hide` names keep in use.

## Order and branch

- Order: #474
- Branch: `contracts/474`
