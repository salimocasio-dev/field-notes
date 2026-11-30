# Request: The app takes in shared items and wires the import sources

## What I need

1. iOS: a Share Extension and an app group, so other apps can share into Coquí.
2. Android: `ACTION_SEND` and `ACTION_SEND_MULTIPLE` intent filters for `text/plain`, `application/pdf`, `application/epub+zip` and `application/vnd.openxmlformats-officedocument.wordprocessingml.document`.
3. The shell checks `ShareInbox.hasPending` at start and each time `ShareInbox.arrived` fires, and goes to `ImportRoute()` when it is true.
4. The shell passes the three seams into `Services`: the `coqui_platform` implementations in the app, fakes in dev and tests.

This needs the `coqui_contracts`, `coqui_platform` and `coqui_wiring` requests from the same order first.

## Why

Order #117 (N5.6): "Or from any app: Share, then Coquí." Learners get Share, scanned pages and web pages only once the shell passes them in.

## What I am using meanwhile

`ImportScreen` takes the local types of `feature_library/lib/src/import_sources.dart` as optional parameters that the shell does not set, so the screen shows its notes and no Share line. Tests pass the fakes of `feature_library/test/import_fakes.dart`.

## Order and branch

- Order: #117
- Branch: `lane/feature_library/117`
