# Request: Lift pre-Batch-1 Day 1 seconds and manifest count assertions in `coqui/tool`

## What I need
Update `coqui/tool/test/make_town_audio_test.dart` (`expect(plan.seconds(), lessThan(180))` on the real `content/town/es` `day1` slice) and `coqui/tool/town_audio/test_record_town_audio.py` (`self.assertEqual((len(wave1), len(all_clips), skipped), (860, 1230, 0))`) to lift pre-Batch-1 hardcoded ceilings/exact counts to align with `#932` (`$1.00` cap) and `#933` (`>= 860` / `<= 3200`).

## Why
Batch 1 (#942) adds 257 unrecorded Wave 1 clips for `family_house_front` and Mamá shared pools (1,117 Wave 1 / 1,487 total clips; `$0.4094` all-in 2026 batch estimate, well under Salim's `$1.00` cap), which intentionally grows `day1` slice seconds above 180s and raises Wave 1 clip count above 860.

## What I am using meanwhile
`lane:content` cannot edit `coqui/tool/`. `bash coqui/tool/test_all.sh --base origin/main`, `test_es_pack.py`, `verify_with_loader.dart`, and `record_town_audio.py --dry-run --wave wave1_a1` all pass; `lane:tool` should land this update before or right alongside full-suite `main` runs.

## Order and branch
Order `#942`, branch `lane/content/942`.
