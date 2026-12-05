# Request: Ensure preload bucket fairness in `feature_town` under `defaultMaxClips = 64`

## What I need
Update `coqui/packages/features/feature_town/lib/src/town_room_audio_preload.dart` (`TownRoomAudioPreload.selectRoomClipIds`) so high-variation buckets (`feedbackClips`, `roomItemTeachingClips`, `primaryGreetClips`) cannot starve essential room buckets (`roomItemTeachingClips`, `sceneBeatClips`, `activeNeedClips`) under `defaultMaxClips = 64` (e.g., per-bucket first-pass guarantees / round-robin / recorded-clip priority before filling variation depth), keeping `town_room_audio_preload_test.dart` green with Batch 1+ rich line banks.

## Why
Batch 1 (#942) adds 257 Wave 1 Mamá clips (including 61 Mamá feedback clips and 56 porch intro/ask clips), causing `feedbackClips` (65) + `roomPropClips` (8) + `primaryGreetClips` (6) to exhaust `defaultMaxClips = 64` before reaching `a1_mama_intro_door`, `a1_mama_where_window`, or `a1_sc_1_1_01` in `town_room_audio_preload_test.dart` (2 failing tests).

## What I am using meanwhile
`lane:content` cannot edit `coqui/packages/features/feature_town/`. All `lane:content` checks (`test_es_pack.py`, `verify_with_loader.dart`, `record_town_audio.py --dry-run`, `check_boundaries.dart`, `test_all.sh --base origin/main`) plus `coqui_content`, `coqui_world`, and `feature_town`'s `a1_teacher_and_navigation_test.dart` & `town_day1_room_cast_test.dart` pass. PR #942 is held from merging until this `lane:feature_town` fix and the `lane:tool` fix land on `main`.

## Order and branch
Order `#942`, branch `lane/content/942`.
