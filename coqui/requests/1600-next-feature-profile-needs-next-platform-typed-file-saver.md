# Add native typed text file saver to @coqui/platform for dictionary export

## What I need

In `@coqui/platform` (plus the native Capacitor Android/iOS backup/file plugin if needed), expose a typed text file saver accepting `(fileName, mimeType, text)` (matching `DictionaryFileSaver`: `{ save(file: { fileName: string; mimeType: string; text: string }): Promise<string | null> }`) that writes files with their exact `fileName` and `mimeType` (`text/tab-separated-values;charset=utf-8` for `es-en.tsv` and `text/markdown;charset=utf-8` for `NOTICE.md`) on Android (Storage Access Framework `ACTION_CREATE_DOCUMENT` with the supplied MIME type) and iOS (Documents / Files), returning the user-facing place string or `null` if cancelled.

## Why

`CoquiBackupFilePlugin.kt` hardcodes `application/json` when creating documents on Android, which causes Android's document picker to append `.json` (`es-en.tsv.json`, `NOTICE.md.json`) if dictionary export were routed through `backupFileSaver`. `@coqui/feature-profile` (`lane:next-feature-profile`) cannot modify `@coqui/platform` or native Android/iOS plugin code.

## What I am using meanwhile

`@coqui/feature-profile` defines `DictionaryFileSaver` in `ProfileExtras` (`src/types.ts`), never falls back to `backupFileSaver` for dictionary export, uses one-click-per-file browser Blob downloads with a 60-second revoke delay on web, and reports honest unavailability on native hosts until `dictionaryFileSaver` is wired.

## Order and branch

Order #1600, branch `lane/next-feature-profile/1600`.
