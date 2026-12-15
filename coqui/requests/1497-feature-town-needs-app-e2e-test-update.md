## What I need

Update two Build-36-era assertions in `coqui/app/test/town_app_e2e_test.dart`:

1. Line 504: `expect(find.byKey(clothingShopLockKey), findsOneWidget);` — under Fable's approved Room Names Redesign (#1497, Criterion 15), locked places on `TownMapScreen` show zero lock glyphs at rest and reveal `clothingShopLockKey` for `NocheMotion.lockHold` (1400 ms) when tapped. Update line 504 to assert `clothingShopLockKey` is hidden at rest (`findsNothing`) and appears (`findsOneWidget`) upon tapping `TownMapKeys.buildingCardKey('clothing_shop')` (waiting out or ignoring the 1400 ms hold).
2. Line 653: `roomTexts.where((t) => t.textDirection == TextDirection.rtl)` — `TownRoomTitlePlate` and `TownDoorwaySign` now wrap `coqui_ui`'s `NocheTag`, which applies direction via `Directionality(textDirection: direction, ...)` rather than setting `Text.textDirection` on each leaf `Text`. Update line 653–662 to inspect effective directionality (`t.textDirection ?? Directionality.of(element)`).

## Why

`coqui/tool/test_all.sh` runs `coqui/app/test/town_app_e2e_test.dart` on PR `#1538`, and `lane/feature_town/1497` cannot edit files under `coqui/app/`.

## What I am using meanwhile

All `feature_town` unit and widget tests pass locally and on CI, including `test/room_names_redesign_test.dart` covering Criteria 1–21 in ES (LTR) and AR (RTL).

## Order and branch

`#1497`, `lane/feature_town/1497` (PR `#1538`).
