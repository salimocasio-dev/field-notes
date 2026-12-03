# Request: Keep `TownWorldEngine.exportSave()` / `loadSave()` round-trip equal after mid-session A1->A2 promotion

## What I need

In `coqui/packages/core/coqui_world/lib/src/town_world_engine.dart`, make `exportSave()` and `loadSave()` produce identical `TownSave` values when a pack does not support A1 Kid mode (`!packSupportsA1KidMode(pack)`) and the learner advances from A1 to A2 via `progress.presume(..., cefr: 'a2')` mid-session: either `exportSave()` should stay in sync with `_loadSaveInternal`'s `kTownLifeStageFlag` (`'lifeStage': 'a2_adult'`) / `kTownMovedOutFlag` (`'movedOut': true`) backfill, or `_loadSaveInternal` should leave them unset when absent on packs without A1 Kid mode.

## Why

Story `#722` requires `content/town/fr/verify_with_loader.dart` and `content/town/fr/test_fr_pack.py` to pass cleanly against `origin/main`. After `#736` (`6b00ca65`), `TownWorldEngine` initializes `_lifeStage = null` / `_movedOut = null` at A1 on `content/town/fr/`, exports a `TownSave` without `'lifeStage'`/`'movedOut'` after `progress.presume(..., cefr: 'a2')`, and then `_loadSaveInternal` backfills `'lifeStage': 'a2_adult'` and `'movedOut': true`, breaking `engine.exportSave() == exported` (the same pattern exists in `content/town/ar/verify_with_loader.dart`). `lane:content` cannot edit `coqui_world`.

## What I am using meanwhile

In `content/town/fr/verify_with_loader.dart`, asserting exact JSON round-trip equality (`roundTripped == exported`), asserting `reExported` matches `exported` on every field and `worldFlags` entry modulo the backfilled `kTownLifeStageFlag` (`kTownLifeStageAdult`) and `kTownMovedOutFlag` (`true`), and asserting strict idempotence on a second `loadSave`/`exportSave` cycle (`engine.exportSave() == reExported`).

## Order and branch

Order `#722` on branch `lane/content/722`.
