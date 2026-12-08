# Content requests feature_town to make Porch mama_catches_alert test assertion data-driven

## What I need

Update `coqui/packages/features/feature_town/test/town_porch_play_test.dart:474` to resolve the expected `mama_catches_alert` template from `esPack.dialogueRules` instead of hardcoding the literal Spanish string `'¡Oye! Por aquí.'` (per `coqui/AGENTS.md` Rule #9: no Spanish text in engine/feature code).

## Why

Story `#1215` (`lane:content`) audited and updated mismatched Porch dialogue clips in `content/town/es/dialogue_rules.json`. Because `town_porch_play_test.dart:474` hardcodes `'¡Oye! Por aquí.'`, `lane:content` cannot swap `rule_quest_fh_front_mama_juice_prank_catch_alert` (e.g., to `a1_mama_retry_04` / `"Ese no. Mira aquí."`) without breaking `feature_town` tests.

## What I am using meanwhile

Retained `a1_mama_idle_02` (`"¡Oye! Por aquí."`) on `rule_quest_fh_front_mama_juice_prank_catch_alert` (valid wave-1 alert clip) while fixing the other 5 mismatched Porch rules (`knock_unheard`, `mama_catches_reclaim`, `mama_spots_moustache`, `first_slam_abuela`, `first_slam_mama`) and adding `rule_quest_fh_front_idle_beckon`.

## Order and branch

Story `#1215`, branch `lane/content/1215`.
