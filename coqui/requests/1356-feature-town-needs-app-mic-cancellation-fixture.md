## What I need

In `coqui/app/test/town_shell_test.dart`, change the setup for “a listening started in a room ends when a tab opens” to enter speaking practice with a companion-free test pack. Keep the assertions about cancelling capture, ignoring late results, preserving progress and grading the next attempt. Use a matching due word and answer from that pack.

## Why

Issue #1356, item 16, removes the floating Review button throughout a companion pack, including the bedroom. The Spanish fixture at line 625 tries to tap that button before capture starts. That setup conflicts with the requested behavior.

## What I am using meanwhile

The room tests cover the missing button, speech retries and cancellation separately. The unmodified app suite passes 298 tests and fails this one during setup. All 299 app tests passed with a temporary copy of the shell test using the French fixture. To apply the fix in the app lane, make these changes.

1. Rename `_chairToSay` to `_breadToSay`. In that helper, use `fr` for the selected language and storage key and `pain` for both word fields. Keep the due dates and skill levels.
2. Open that save and stay in the starting room after `_makeCharacter`. Remove the now-unused `_toRoomWithoutCompanion` helper and its call. The French pack has no companion, so Review is available there.
3. In this test only, read `app.storedFor('fr')` and submit `['pain']` for both speech results. Leave every assertion intact.

## Order and branch

Order #1356, branch `lane/feature_town/1356`.
