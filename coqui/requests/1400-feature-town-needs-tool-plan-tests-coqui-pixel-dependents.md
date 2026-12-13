# Request: update tool plan_tests reverse-dependency expectations for coqui_pixel

## What I need

Update `coqui/tool/test/test_plan_tests.py` (`test_coqui_pixel_dependents` and `test_ref_pp_maps_to_coqui_pixel_and_coqui_scenes`) so they no longer hardcode `"feature_town"` in `coqui_pixel`'s reverse-dependency set (either compute expected membership from `feature_town/pubspec.yaml` so it passes both before and after `#1400`, or update to `{"coqui_pixel", "coqui_scenes", "app"}` as soon as `#1400` lands).

## Why

Story `#1400` removes `coqui_pixel` from `coqui/packages/features/feature_town/pubspec.yaml`, which causes `python3 coqui/tool/test/test_plan_tests.py` (run during full `bash coqui/tool/test_all.sh` and `push` to `main`) to fail 3 assertions (`test_coqui_pixel_dependents` + 2 `test_ref_pp_maps_to_coqui_pixel_and_coqui_scenes` subtests).

## What I am using meanwhile

Selective PR CI (`coqui/tool/plan_tests.py` skips `tool_tests` when `coqui/tool/` is untouched) passes `feature_town` (`+930`), `app` (`+302`), `check_boundaries`, `dart format`, `flutter analyze`, and `flutter build web --no-web-resources-cdn`; full `test_all.sh` passes every check except those 3 hardcoded assertions in `coqui/tool/test/test_plan_tests.py`.

## Order and branch

Order `#1400`, branch `lane/feature_town/1400`.
