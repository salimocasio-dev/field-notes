# 1240: coqui_platform needs the app's backup file channel

## What I need

The app's Android native side of the method channel `coqui/backup_file`, method `saveDocument`, registered like the existing `coqui/external_url` channel.

- Dart sends `saveDocument` with `{'fileName': <String>, 'mimeType': 'application/json', 'bytes': <Uint8List>}` (the bytes are the UTF-8 of the backup text).
- Native opens the system "save as" screen with `Intent.ACTION_CREATE_DOCUMENT`, type `application/json`, `EXTRA_TITLE` = fileName, where the learner picks the folder.
- Native writes the bytes through `contentResolver.openOutputStream(uri, "wt")`.
- It answers `true` when the bytes are written, `false` when the learner cancelled, and raises a `PlatformException` when the write fails.

Also iOS Files sharing in the app's `Info.plist`: `UIFileSharingEnabled` true and `LSSupportsOpeningDocumentsInPlace` true, so the Documents folder where the iOS backup file is written shows in the Files app (the design already gives this to the app lane).

## Why

The story line: "on Android the learner picks a folder ... and the file is written there". With scoped storage, a raw path from a folder picker is not writable by the app; only the URI the system grants is. Codex's review of PR #1265 found this: the first version wrote with `dart:io` to the picked path.

## What I am using meanwhile

Until the native side lands, Android `save` throws (a missing native side is a failed save), so Yo shows "could not save". It never reports saved and never reports a cancel.

## Order and branch

Order 1240, branch `lane/coqui_platform/1240`. It fits the app story 1243 (`one backup file`).
