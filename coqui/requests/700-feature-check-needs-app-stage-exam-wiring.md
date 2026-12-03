# feature_check needs app: wire the stage exam into CheckModule

## What I need

When the app builds `CheckModule`, it passes three more things, next to `levelCheck` and `soundTestClipId`:

- `stageExams`: a `Map<CheckLevel, CheckTest>` with the A1 exam under `CheckLevel.a1` (the content is `content/check/es/stage_exam_a1_form1.json`; `LevelCheckLoader.loadStageExam(...)` in `coqui_content`, from request 699, is merged and returns a `LoadedStageExam` with its `test`, its `soundTestClipId` and its clips).
- `stageExamSoundTestClipId`: the loaded exam's `soundTestClipId` (null: the sound test plays a tone).
- `imageUrl: bookImageUrl`: the same function the app already gives `ReviewModule`, so the exam's word pictures (`word_assets/...`) are found at `libros/<path>?v=39`.

`StageExamRoute` already has its address, `/examen/:id`, so the app needs no new route. `CheckModule.screenFor(StageExamRoute(stage))` opens the exam; with no test for that stage, or a test that lacks a paper or has a paper with no tasks, it shows "The A1 exam is not ready for this course yet."

## Why

Story 700 builds the A1 stage exam in `feature_check` (the door to the A2 stage). A feature gets no content through `Services`, so the shell hands it the exam, as it does for the level check. The loader exists now; only the app's wiring is missing.

## What I am using meanwhile

`CheckModule` takes the new parameters with safe defaults (`stageExams` empty, `imageUrl` the old site's relative path). `tool/fake_stage_exam.dart` is an English fake exam with the real shape, `tool/dev_exam_main.dart` opens it on `StageExamRoute(CheckLevel.a1)`, and the tests read the real form from `content/check/es/` on disk.

## Order and branch

Order 700, branch `lane/feature_check/700`. The wiring is a story for `lane:app` (#696).
