# Request: the shell shows `#/agregar` over the Words tab

## What I need

Once `feature_words` answers `AddWordRoute()`, the shell shows it over the Words tab, with the tab behind, as it does for `LanguagesRoute` (`keepsTabBehind` in `coqui/app/lib/src/shell.dart`). Add an app test that goes there and back.

The address itself is already mapped: `#/agregar` is `AddWordRoute()` in `coqui/app/lib/src/addresses.dart`, and the route is not a lesson route (`isLessonRoute`).

## Why

Orders #701 and #706: Repaso sends the learner straight to the add sheet. Without this, the sheet would open over a blank page.

## What I am using meanwhile

No module answers the route, so `ShellNavigator.go` logs "No screen registered" and stays put. Typing `#/agregar` opens the Town.

## Order and branch

- Order: #860
- Branch: `contracts/860`
