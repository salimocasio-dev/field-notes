# Report or verify the copy of an old learner's progress

## What I need

In `@coqui/progress`, `migrateLegacySpanish` (`shared-progress.ts`) should say when the copy of
`coqui.palabras.v1` did not reach storage, or check it itself before a store can open. Making a
`ProgressStores` or a `PalabrasStore` should not leave a live, empty store over an old learner's
progress.

The Flutter package has the same shape: `migrateLegacySpanish` in
`coqui_progress/lib/src/shared_progress.dart` writes through `safeWrite`, which ignores both kinds
of failure, and nothing reads the copy back. Its owner should check it too.

## Why

`safeWrite` swallows the failure, and the value that was waiting is dropped once the write settles.
With one refused write on a phone, or too little room in a browser, the Spanish store then reads
nothing and opens empty. Its next save writes an empty `coqui.es.palabras.v1`, and from then on the
copy is skipped because a record exists. The app's backup leaves the old key out, so restoring a
backup made then deletes the only copy of the words.

In the Flutter code, how far this goes depends on the storage: the web adapter
(`web_platform.dart`) ignores a `setItem` that fails, so the same case opens empty there. On a
phone `SharedPreferencesWithCache` changes its cache before the native write, so the running app
still reads the copy. I have read that code; I have not run a failing Flutter case.

## What I am using meanwhile

`requireMigrated` in `apps/coqui/src/start/start.ts`: after `new ProgressStores` it waits for the
writes, reads storage again and refuses to start while the old text is there and
`coqui.es.palabras.v1` or `coqui.shared.v1` is missing. It tries once more on its own, then shows
the failure screen.

## Order and branch

Order #1593, branch `lane/next-app/1593`.
