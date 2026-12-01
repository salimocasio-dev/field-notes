# coqui_progress needs coqui_contracts: optional LevelProgressStore interface and extension

## What I need

Add an optional `LevelProgressStore` interface and `extension LevelProgress on ProgressStore` in `coqui/packages/core/coqui_contracts/lib/src/progress.dart`, following the exact pattern of `CallProgressStore`, `LanguageProgressStore`, and `FlushableProgressStore`:

- `abstract interface class LevelProgressStore`:
  - `String get cefrLevel;`
  - `bool get a1Done;`
  - `void markA1Done();`
- `extension LevelProgress on ProgressStore`:
  - `String get cefrLevel` — delegates to `(this as LevelProgressStore).cefrLevel` when implemented, otherwise falls back to normalized `levelResult?['cefr']` or `'A1'`.
  - `bool get a1Done` — delegates to `(this as LevelProgressStore).a1Done` when implemented, otherwise returns whether `cefrLevel` is `'A2'` or higher (or `levelResult?['a1Done']` is truthy).
  - `void markA1Done()` — delegates to `(this as LevelProgressStore).markA1Done()` when implemented, or acts as a no-op otherwise.

Once `LevelProgressStore` exists in `coqui_contracts`, `PalabrasStore` (and `FakeProgressStore`) can implement `LevelProgressStore` without breaking any other `ProgressStore` implementations.

## Why

The fort check (`feature_check`, page 27 section 9) and feature hubs (Me, Words, Library, Videos) need to read `progress.cefrLevel` / `progress.a1Done` and call `progress.markA1Done()` through `ProgressStore` without importing `coqui_progress` (boundary rule 2).

## What I am using meanwhile

`PalabrasStore` exposes `String get cefrLevel`, `bool get a1Done`, and `void markA1Done()` directly on the class and keeps `levelResult['cefr']` always populated (`'A1'` by default, `'A2'` after `markA1Done()`, never lowered by `presume`).

## Order and branch

Order 584, branch `lane/coqui_progress/584`.
