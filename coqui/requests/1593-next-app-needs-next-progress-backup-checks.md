# Check in the backup what the app needs to start, both ways

## What I need

In `@coqui/progress`, `AppProgressBackup` (`app-progress-backup.ts`):

1. `inspect`, and so `restore`, should refuse a file the app cannot start from:
   - a Town save whose `lastRealDayUtc` is not a real calendar day (`TownCalendar.parseDayKey`);
   - a language record with a word that cannot be read, such as `{"w":"casa"}` with no `ear`.
2. `makeFile` should not return a file that its own `inspect` refuses. A Town save that cannot be
   read should not stop the export: its raw text can go beside its key, as
   `…town_save_unreadable`, or the first free of `…_2`, `…_3`.

The Flutter app has the same shape, as far as I read it. `inspect` in
`coqui/app/lib/src/progress_backup.dart` checks a Town save with `TownSave.fromJson` only, and
`makeFile` writes every key as stored without inspecting the result. `_readSaved` in
`town_runtime.dart` uses the same parse, and `loadSave` in
`coqui_world/lib/src/engine/town_save_codec.dart` then refuses a day that is none. The word check
in `coqui_progress/lib/src/progress_file.dart` asks a word only for a string `w`. Its owner
should check these too. I have read that code; I have not run a failing Flutter case, and I did
not check what Flutter does at start with a word that has no `ear`.

## Why

`parseTownSave` takes any text for the day, and `loadTownSave` in `@coqui/world` throws on one
that is none. A file with such a day passed `inspect`, replaced a working save, and the app then
failed every start. A Spanish word with no `ear` did the same. And a stored Town save of broken
JSON went into the file under its own key, so the export succeeded and the file was refused.

## What I am using meanwhile

`GuardedProgressBackup` in `apps/coqui/src/start/backup.ts`, around `AppProgressBackup`. It runs
the two checks after the package's `inspect`, gives the export a read-only view of the storage
with an unreadable Town save moved aside, and rejects an export it cannot inspect.

## Order and branch

Order #1593, branch `lane/next-app/1593`.
