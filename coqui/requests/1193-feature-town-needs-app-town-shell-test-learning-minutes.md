# feature_town requests that `town_shell_test.dart` compare graded words rather than raw storage bytes across a Town tab leave

## What I need

Update the test `'a listening started in a room ends when a tab opens: nothing graded, nothing played, the mic ready again'` in `coqui/app/test/town_shell_test.dart` (lines 623–651) so that checking "nothing graded" compares the decoded word records (`(jsonDecode(app.storedFor('es')!) as Map)['palabras']`, and optionally `'dias'`) rather than raw string equality on `app.storedFor('es')` captured before leaving the Town tab (both at line 635 and line 643, while keeping line 651 verifying that `'palabras'` changes after `'silla'` is actually graded).

## Why

Story `#1193` adds active Town learning-minute tracking via `services.progress.addLearningMinutes(...)` (never marking a streak day) and flushes when the learner leaves the Town tab (`NocheFollowDeck` turns `TickerMode` off). In `town_shell_test.dart:617–628`, the test taps `_roomReview` and `_roomMic` inside a Town room and then leaves the Town via `app.services.nav.go(const TabRoute('words'))`. Leaving the Town flushes the brief active time via `PalabrasStore.addLearningMinutes(...)`, which writes minutes to `coqui.shared.v1` and calls `_save(syncSharedProgress: false)` on `coqui.es.palabras.v1`. Because `_chairToSay()` does not seed `"nivel":{"cefr":"A1"}`, that re-save adds the default `"nivel"` field while leaving `'palabras'` (`'silla'`) and `'dias'` untouched. This causes `coqui/app/test/town_shell_test.dart:635` (and `:643`) to fail raw string equality on `app.storedFor('es')`, blocking `coqui` CI on PR #1277 even though 287/288 `app` tests and all 737 `feature_town` tests pass.

## What I am using meanwhile

Nothing in `feature_town` can avoid flushing learning minutes when leaving the Town tab without violating `#1193`'s "Done when". PR `#1277` stays open and waits for a `lane:app` prerequisite PR (once `#1237` frees `lane:app`), matching the `#1236` / PR `#1276` precedent.

## Order and branch

Story `#1193`, branch `lane/feature_town/1193`, PR `#1277`.
