## What I need

In `@coqui/progress`, take `CheckSkill`, `CheckLevel`, `ExamStage`, `SkillCheckResult`, `SkillCheckInProgress`, `StageExamPaperResult` and `StageExamResult` from `@coqui/contracts` and re-export them, instead of declaring them in `check-records.ts`. Declare that `PalabrasStore` implements `CheckProgressStore` (`implements CheckProgressStore`), so a change to either side fails to compile.

## Why

`@coqui/contracts` now publishes the check records and the `CheckProgressStore` capability (#1705), so the check feature and the progress package share one definition and cannot drift.

## What I am using meanwhile

The two sets of declarations are structurally identical. I checked it with a scratch type test, not committed: `PalabrasStore` is assignable to `CheckProgressStore`, and each record type, `CheckSkill`, `CheckLevel` and `ExamStage` is assignable in both directions to its twin in `@coqui/contracts`. The feature reads the records from `@coqui/progress` until this lands.

## Order and branch

Order #1705, branch `lane/next-contracts/1705`.
