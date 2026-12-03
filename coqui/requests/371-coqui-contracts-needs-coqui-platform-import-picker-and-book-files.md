# Request: Import file picker and book file store in `coqui_platform`

## What I need

1. `ImportFilePicker` implementations:
   - Web: an `<input type="file">` through `package:web`, with `accept` built from `allowedExtensions`. Cancel completes with null. A read error throws.
   - iOS and Android: a native document picker, with the same cancel and error rules. Any new plugin needs the orchestrator to add it to the allowlist first.
2. `BookFileStore` implementations:
   - Web: IndexedDB. `QuotaExceededError` becomes `BookStorageFullException`.
   - iOS and Android: app-private files. Write to a temporary file, then rename it. `ENOSPC` becomes `BookStorageFullException`.
3. Both stores keep the failure rules in the contract's doc comments: no dropped write, no half-written body, an unreadable body throws, a failed delete throws, deleting a missing body completes normally.
4. Tests of each implementation against the contract's failure rules: a failed write keeps the earlier body, an unreadable read throws, a failed delete throws, cancel gives null. On iOS and Android, the book id is checked or encoded before it is used to build a file path.

The `SpaceStore` item in the fulfilled request `115` for the book file store (implement `DeletableKeyValueStore`; file pruned in `#799`) is already on main (#337). Nothing more is asked for it.

## Why

Order #371 added the two contracts for Biblioteca imports (`coqui_contracts/lib/src/book_import.dart`). The picker button has no platform picker yet, and imported books are bound by browser storage limits.

## What I am using meanwhile

`feature_library` keeps its own picker types, shows its "picker unavailable" card when no picker is passed, and stores book bodies in a `KeyValueStore`.

## Order and branch

- Order: #371
- Branch: `contracts/371`
