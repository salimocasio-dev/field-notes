## What I need

Have `PalabrasStore` in `coqui/packages/core/coqui_progress/lib/src/palabras_store.dart` add `LevelProgressStore` to its `implements` clause (and `@override` on its existing `cefrLevel`, `a1Done`, and `markA1Done()` members), with a test confirming `(store as ProgressStore).markA1Done()` delegates to `PalabrasStore.markA1Done()`.

## Why

Issue #613 added `LevelProgressStore` and `extension LevelProgress on ProgressStore` in `coqui_contracts`. Until `PalabrasStore` implements `LevelProgressStore`, calling `progress.markA1Done()` through a `ProgressStore` reference hits the extension's no-op fallback instead of persisting A1 completion.

## What I am using meanwhile

`extension LevelProgress on ProgressStore` already reads `levelResult?['cefr']` and `levelResult?['a1Done']` as a fallback for `cefrLevel` and `a1Done`, and treats `markA1Done()` as a no-op when `LevelProgressStore` is not implemented.

## Order and branch

Order 613, branch `lane/coqui_contracts/613`.
