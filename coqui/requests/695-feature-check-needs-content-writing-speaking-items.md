# 695: feature_check needs content Writing & Speaking items

## What I need

In `content/check/es/level_check_form1.json` (and `level_check_form1_scripts.json` for Speaking Task 1 and Task 4 audio prompts), add the Spanish (`es-PR`) Writing and Speaking papers to the level check:

1. **Writing paper (`CheckSkill.writing`)**:
   - `timeLimitSeconds: 3000`, `maxPoints: 250`, `allowsTaskNavigation: true`.
   - **Task 1** (`number: 1`, `kind: writtenAnswer`, `targetLevel: a1`, `targetLevelMax: b1`): one passage (short message/email) and one `CheckItem` with `answerKey.minWords: 100`, `maxWords: 150`, `requiredPoints`, and `sampleAnswers`.
   - **Task 2** (`number: 2`, `kind: writtenAnswer`, `targetLevel: b2`, `targetLevelMax: c1`, `choosePromptCount: 1`): two headline `CheckPassage` options and one `CheckItem` with `answerKey.minWords: 250`, `maxWords: 300`, `requiredPoints`, and `sampleAnswers`.
2. **Speaking paper (`CheckSkill.speaking`)**:
   - `timeLimitSeconds: 1200`, `maxPoints: 250`, `requiresAudioCheck: true`.
   - **Task 1** (`number: 1`, `kind: spokenAnswer`, `targetLevel: a1`, `maxPlays: 2`, `responseSeconds: 30`): four `CheckItem` personal questions each with an audio `clipId`, `minWords: 8`, and `sampleAnswers`.
   - **Task 2** (`number: 2`, `kind: spokenAnswer`, `targetLevel: a2`, `choosePromptCount: 1`, `prepSeconds: 15`, `responseSeconds: 30`): two photo `CheckPassage` choices (`picture` slug + instructions) and one `CheckItem` (`minWords: 16`).
   - **Task 3** (`number: 3`, `kind: spokenAnswer`, `targetLevel: b1`, `responseSeconds: 30`): two role-play `CheckItem`s, each with two non-objective `options` (`minWords: 24`).
   - **Task 4** (`number: 4`, `kind: spokenAnswer`, `targetLevel: b2`, `choosePromptCount: 1`, `prepSeconds: 30`, `responseSeconds: 30`, `maxPlays: 2`): two theme `CheckPassage` options (title + 80–120 word reading text) and three `CheckItem` audio questions (`clipId`, `minWords: 30`).
   - **Task 5** (`number: 5`, `kind: spokenAnswer`, `targetLevel: c1`, `choosePromptCount: 1`, `responseSeconds: 30`): two statement `CheckPassage` options and one `CheckItem` (`minWords: 40`).

## Why

Issue `#695` implements the Writing and Speaking runners and deterministic scoring in `feature_check`. Currently `content/check/es/level_check_form1.json` only defines Reading and Listening papers; without the Writing and Speaking papers in content, the real Spanish course cannot run Writing and Speaking or compute a full 4-skill placement stage.

## What I am using meanwhile

`coqui/packages/features/feature_check/tool/fake_level_check.dart` provides synthetic neutral-English Writing (2 tasks) and Speaking (5 tasks) papers using `fake-check-*` clip IDs so `tool/dev_main.dart` and `feature_check` tests exercise all four skills end-to-end.

## Order and branch

- Issue: `#695`
- Branch: `lane/feature_check/695`
