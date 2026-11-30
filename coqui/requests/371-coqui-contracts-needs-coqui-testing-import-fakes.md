# Request: Import fakes in `coqui_testing`

## What I need

1. `FakeImportFilePicker`: answers `pick` from a queue of files, where a null entry is a cancel, and records the `allowedExtensions` it was given.
2. `FakeBookFileStore`: in memory, with an optional byte quota that throws `BookStorageFullException`, and optional injected read and delete failures.

## Why

Order #371 added `ImportFilePicker` and `BookFileStore`. Features, the app and their dev entries need shared fakes to test and run against them.

## What I am using meanwhile

Small fakes inside `coqui_contracts/test/book_import_test.dart`. `feature_library` tests keep their own picker fakes.

## Order and branch

- Order: #371
- Branch: `contracts/371`
