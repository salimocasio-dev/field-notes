## What I need

Update `coqui/app/lib/src/shell.dart` (lines 605–615, 660–665) so `id == NocheTabs.map` uses `fullWidth: true` not only for `townInRoom || townOnboarding`, but also for the Town Map and the Mirror & Closet / Grow-Up Character Creator surfaces, and update `coqui/app/test/town_shell_test.dart` (lines 302–313) to cover full-width desktop layout (`1280x800`) for Town Map and Closet/Grow-Up Creator.

## Why

Issue `#1460` requires the Town Map to expand cleanly on desktop (`1280x800`) instead of being boxed into a 480 px strip, and the Character Creator to use a responsive 2-column layout (`>= 760 px` wide) in all entry modes (first-run onboarding, Mirror & Closet edit, and Grow-Up transition). `feature_town` now supports full-width desktop Town Map and 2-column Creator, but `shell.dart` currently constrains non-room, non-onboarding Town views to `NocheLessonFrame.columnMax` (480 px).

## What I am using meanwhile

`TownMapScreen` and `CharacterCreatorScreen` inside `feature_town` dynamically adapt to any width they receive (`>= 760 px` 2-column Creator; quantized landscape full-width Town Map) and are verified directly at `1280x800` in `feature_town` widget tests; onboarding Creator already receives full width via `townOnboarding`.

## Order and branch

Issue `#1460`, branch `lane/feature_town/1460`, PR `#1472`.
