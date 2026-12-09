# Content requests feature_town to make locked A1 stage item test data-driven

## What I need

Update `coqui/packages/features/feature_town/test/a1_teacher_and_navigation_test.dart:424-432` so it no longer hardcodes `esPack.items['item_water']!` when asserting `TownA1Layer.isItemUnlockedForLevel(...) == isFalse` on a fresh save. Pick a genuinely locked `stage:a1_4` (or any non-`stage:a1_1`) item such as `esPack.items['item_egg']!` or dynamically select `esPack.items.values.firstWhere((i) => i.level == CefrLevel.a1 && i.tags.contains('stage:a1_4') && i.id != 'item_water' && i.id != 'item_juice')`.

## Why

Story `#1292` (`lane:content`) promotes `item_water` (`agua`) and `item_juice` (`jugo`) from `stage:a1_4` to `stage:a1_1` per Salim's approved V3 multi-room house loop spec so all 25 Porch loop words belong to `stage:a1_1`. With `item_water` in `stage:a1_1`, `TownA1Layer.isItemUnlockedForLevel(item: esPack.items['item_water']!, ...)` returns `true` on a fresh save, causing `a1_teacher_and_navigation_test.dart:424` to fail (739/740 `feature_town` tests pass).

## What I am using meanwhile

All `#1292` content changes, `test_es_pack.py`, and `verify_with_loader.dart` assertions are complete and passing on `lane/content/1292`; `#1292` waits for `feature_town` (coordinated with `#1293`) to land this 1-line data-driven test fix before squash-merging so `coqui.yml` and `bash coqui/tool/test_all.sh` pass cleanly.

## Order and branch

Story `#1292`, branch `lane/content/1292`.
