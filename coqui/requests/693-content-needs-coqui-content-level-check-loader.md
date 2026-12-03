# 693: content needs `coqui_content` level check loader

## What I need

In `coqui_content`, add a loader that:

1. Fetches and parses `content/check/<lang>/level_check_form1.json` into a `CheckTest` via `CheckTest.fromJson(...)` (from `coqui_contracts`).
2. Reads `content/check/<lang>/level_check_form1_scripts.json` (or the audio manifest once recorded) to resolve the listening clip IDs (`lc_es_sound_test`, `lc_es_f1_l1` through `lc_es_f1_l6`) to their recorded audio files once Salim approves recording.

## Why

Issue `#693` delivers the original Spanish (`es-PR`) SIELE-format level check data (`level_check_form1.json`) and unrecorded listening scripts (`level_check_form1_scripts.json`) under `content/check/es/`. `feature_check` (`#694`) needs `coqui_content` to load `CheckTest` from this content directory and resolve its listening clip IDs instead of hardcoding content in Dart.

## What I am using meanwhile

`content/check/es/verify_with_contracts.dart` loads `content/check/es/level_check_form1.json` directly from disk and validates `CheckTest.fromJson(...)` / `toJson()` round-tripping against `coqui_contracts`. Until `coqui_content` exposes the loader, `feature_check` (`#694`) can run against fake `CheckTest` fixtures.

## Order and branch

- Issue: `#693`
- Branch: `lane/content/693`
