# app: use NocheFollowDeck for the tab follow

## What I need

In `AppShell` (`coqui/app/lib/src/shell.dart`), replace the local keep-alive tab follow with `NocheFollowDeck<String>` from `coqui_ui`:

- `current`: the current tab id;
- `children`: a map of the tabs built so far, in `tabIds` order (the deck order sets the side the new tab comes from);
- `offstage` and `tickerEnabled`: set from the overlay routes and the waiting state, so that every visited tab stays mounted while an overlay or the waiting screen is up.

The shell's keys map as `ShellKeys.tabMotion`, `ShellKeys.tabOpacity` and `ShellKeys.tab` to `NocheFollowDeck.motionKey`, `NocheFollowDeck.opacityKey` and `NocheFollowDeck.slotKey`. Update the app tests that look them up.

## Why

Story 1134 added `NocheFollowDeck`: it keeps every visited tab mounted (offstage, tickers stopped, touch, semantics and focus ignored) without a fresh `GlobalKey` per change and without unmounting the outgoing tab after `press`, which the shell's own copy of the follow had to work around.

## What I am using meanwhile

The shell's local keep-alive tab follow.

## Order and branch

Follow-up to 1134 (branch `lane/coqui_ui/1134`). Lane: `lane/app/<its own order number>`. Merge after 1134.
