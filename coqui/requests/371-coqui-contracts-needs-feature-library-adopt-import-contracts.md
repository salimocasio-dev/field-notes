# Request: `feature_library` adopts the import contracts

## What I need

1. Delete the local `PickedImportFile` and `ImportFilePicker` from `lib/src/book_importer.dart`.
2. Remove the five `hide ImportFilePicker, PickedImportFile` clauses (`lib/src/import_screen.dart`, `lib/src/docx_parser.dart`, `lib/src/epub_parser.dart`, `test/import_screen_test.dart`, `test/epub_docx_importer_test.dart`).
3. In `LibraryModule.screenFor(ImportRoute(), s)`, read the picker from `Services.filePicker`.
4. When `Services.bookFiles` is present, store book bodies there instead of in `body:<id>` `KeyValueStore` entries. Keep reading old `body:<id>` entries and inline bodies.
5. Map `BookStorageFullException` to the existing storage-full card.
6. Call `deleteBook` when a book is removed.

Items 3 to 6 need the `coqui_wiring` request from the same order first.

## Why

Order #371 moved the picker types into `coqui_contracts` and added `BookFileStore`. The local copies and the `hide` clauses are temporary.

## What I am using meanwhile

The local types, which shadow the new ones, and the `hide` clauses where a file imports both libraries.

## Order and branch

- Order: #371
- Branch: `contracts/371`
