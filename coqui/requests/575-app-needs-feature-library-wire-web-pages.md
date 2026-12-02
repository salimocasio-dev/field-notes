# Request: feature_library reads Services.webPages in LibraryModule and ImportScreen

## What I need

1. In `coqui/packages/features/feature_library/lib/src/module.dart`, forward `webPageFetcher: s.webPages` into `ImportScreen` inside `LibraryModule.screenFor(ImportRoute, s)`.
2. In `coqui/packages/features/feature_library/lib/src/import_screen.dart`, fall back to `_s.webPages` when `widget.webPageFetcher` is null (mirroring `_filePicker => widget.filePicker ?? _s.filePicker` and `_bookFiles => widget.bookFiles ?? _s.bookFiles`).

## Why

Order #575 wires `createWebPageFetcher()` from `coqui_platform` into `AppPlatform.webPages` and `Services.webPages` for #117 (N5.6 web page import). Until `feature_library` reads `Services.webPages`, `ImportScreen` still sees a null `webPageFetcher` when opened from the shell.

## What I am using meanwhile

`coqui/app` wires `AppPlatform.webPages` into `Services.webPages` and verifies shell-to-`Services` and `LibraryModule` route wiring with `FakeWebPageFetcher` without touching `feature_library` (outside `lane:app`).

## Order and branch

- Order: #575
- Branch: `lane/app/575`
