# 699: content needs `coqui_content` stage exam A1 loader

## What I need

In `coqui_content`, add a loader that:

1. Fetches and parses `content/check/<lang>/stage_exam_a1_form1.json` into a `CheckTest` via `CheckTest.fromJson(...)` (from `coqui_contracts`).
2. Reads `content/check/<lang>/stage_exam_a1_form1_scripts.json` (or the audio manifest once recorded) to resolve the sound-test, listening, and speaking examiner prompt clip IDs (`dele_es_a1_sound_test`, `dele_es_a1_f1_l1_ex0`, `dele_es_a1_f1_l1_q1`..`q5`, `dele_es_a1_f1_l2_ex0`, `dele_es_a1_f1_l2_q1`..`q5`, `dele_es_a1_f1_l3`, `dele_es_a1_f1_l4`, `dele_es_a1_f1_s3_c1`, `dele_es_a1_f1_s3_c2`) to their recorded audio files once Salim approves recording.
3. Resolves `word_assets/<slug>.png` picture paths used in `CheckOption.picture` (Reading Task 1, Listening Task 1, and Listening Task 2) from `historia/libros/word_assets/` (or the packaged app asset bundle).

## Why

Issue `#699` delivers the original Spanish (`es-PR`) DELE A1 2020 stage exam (`stage_exam_a1_form1.json`) and unrecorded audio scripts (`stage_exam_a1_form1_scripts.json`) under `content/check/es/`. `feature_check` needs `coqui_content` to load `CheckTest` (`stage: a1`, `kind: stageExam`) and resolve its audio clips and picture option assets instead of hardcoding content in Dart.

## What I am using meanwhile

`content/check/es/verify_stage_exam_a1_with_contracts.dart` loads `content/check/es/stage_exam_a1_form1.json` directly from disk and validates `CheckTest.fromJson(...)` / `toJson()` round-tripping and `StageExamResult` scoring against `coqui_contracts`. Until `coqui_content` exposes the loader, `feature_check` can run against fake `CheckTest` fixtures.

## Order and branch

- Issue: `#699`
- Branch: `lane/content/699`
