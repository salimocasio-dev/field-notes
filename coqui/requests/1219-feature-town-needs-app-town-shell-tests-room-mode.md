# feature_town requests that the app's Town shell tests stop assuming the tab bar in a room

## What I need

The app tests `app/test/town_shell_test.dart` (21 tests) and `app/test/town_app_e2e_test.dart` (1 test) must stop assuming the tab bar is on screen while the Town shows a room. Where a test needs the bar or the home chips, it leaves the room for the map first.

## Why

Story `#1219` says: "Notify `services.onTownRoomModeChanged?.call(true)` when entering an active room". The shell (story `#1217`) hides the tab bar while a room is shown, so these 22 tests now fail with the room open. Example: `_expectTownShown` at `app/test/town_shell_test.dart:241` finds no `NocheTabBar`. The tests encode the old behaviour; this is not a feature_town bug.

## What I am using meanwhile

Nothing in feature_town can avoid it, so the part 1 pull request waits for the app story, board story `#1271` (app lane).

## Order and branch

Story `#1219`, branch `lane/feature_town/1219-part1`.
