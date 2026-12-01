# coqui_progress needs coqui_testing: FakeProgressStore CEFR level defaults and markA1Done

## What I need

Update `FakeProgressStore` in `coqui/packages/core/coqui_testing/lib/src/fake_progress.dart` to match `PalabrasStore`'s CEFR level behavior:

- Default `nivel: {'cefr': 'A1'}` on initial empty load, `load(json)` (preserving/healing existing `nivel` fields and upgrading `'A1'` to `'A2'` when `a1Done` is truthy), `import`, and `reset`.
- Update `presume(words, stories, log, {String? cefr})` to record `'cefr'` (defaulting to `'A1'`), never lower an existing higher CEFR level, and preserve `a1Done` and any extra fields on `nivel` across level-check retakes.
- Expose `String get cefrLevel`, `bool get a1Done`, and `void markA1Done()` (and implement `LevelProgressStore` once `coqui_contracts` adds it).

Coordinate this change with the feature test that currently assumes `FakeProgressStore` starts with `levelResult == null` (`coqui/packages/features/feature_profile/lib/src/yo_screen.dart`'s `historias` guard already landed in #589 / PR #592):

- `coqui/packages/features/feature_video/test/videos_screen_test.dart` (`'no recorded level: no A1 is assumed, registry order kept'`) still assumes `FakeProgressStore` starts with `levelResult == null` and should be coordinated when updating `FakeProgressStore`.

## Why

Order 584 guarantees every learner starts at `'A1'` in `db.nivel['cefr']` and supports fort-check completion via `markA1Done()`. Keeping `FakeProgressStore` aligned prevents drift between feature tests and `PalabrasStore` in the real app.

## What I am using meanwhile

`PalabrasStore` implements `cefrLevel`, `a1Done`, `markA1Done()`, and default `nivel: {'cefr': 'A1'}` in `coqui_progress`. `FakeProgressStore` is left untouched on this lane branch per boundary rule 5.

## Order and branch

Order 584, branch `lane/coqui_progress/584`.
