# Request: Native file picker and app folder plugins for `coqui_platform`

## What I need

The orchestrator, with Salim's approval (`coqui/tool/check_boundaries.dart` is a CODEOWNERS path), allowlists two plugins for `coqui_platform` only:

1. A native document picker plugin for iOS and Android. Suggestion: `file_selector` (first-party, flutter.dev, no extra permissions). A later `coqui_platform` story can then return a real `ImportFilePicker` in a phone build, with the contract's cancel and error rules.
2. `path_provider` (first-party, flutter.dev), so the phone `BookFileStore` can use `getApplicationSupportDirectory()` instead of deriving the app's private folder from `Directory.systemTemp.parent`.

## Why

Story #480 and the request from order #371 ask for a native picker on iOS and Android and for app-private files. #480 is scoped to zero new plugins.

## What I am using meanwhile

`createImportFilePicker()` returns null in a phone build, so `feature_library` shows its "picker unavailable" card. The phone book store uses `Directory.systemTemp.parent` plus `files/coqui_books` (Android) or `Library/Application Support/coqui_books` (iOS).

## Order and branch

- Order: #480
- Branch: `lane/coqui_platform/480`
