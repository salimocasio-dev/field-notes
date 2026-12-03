# feature_check needs coqui_testing: FakeProgressStore implements CheckProgressStore

## What I need

Have `FakeProgressStore` in `coqui/packages/core/coqui_testing/lib/src/fake_progress.dart` implement `CheckProgressStore` from `coqui_contracts`:

- `skillCheckResults` / `skillCheckResult(skill)` / `saveSkillCheckResult(result)`
- `skillCheckInProgress(skill)` / `saveSkillCheckInProgress(progress)` / `clearSkillCheckInProgress(skill)`
- `stageExamResults` / `latestStageExamResult(stage)` / `stageExamPassed(stage)` / `saveStageExamResult(result)`
- Preserve and reset check state on `load(json)`, `toJson()`, and `reset()`.

## Why

Order 694 uses `CheckProgressStore` via `CheckStateStore` when available and falls back to `services.storage('feature_check')` otherwise. Implementing `CheckProgressStore` on `FakeProgressStore` lets `feature_check` and `app/` integration tests exercise the unified `CheckProgress` contract directly against `fakeServices()`.

## What I am using meanwhile

`CheckStateStore` detects `progress is CheckProgressStore` and falls back to `services.storage('feature_check')` (`FakeKeyValueStore` in `fakeServices()`), while unit/widget tests also test a local `CheckProgressStore` subclass of `FakeProgressStore`. `coqui_testing` is left untouched on this lane branch per boundary rule 5.

## Order and branch

Order 694, branch `lane/feature_check/694`.
