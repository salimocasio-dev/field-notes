# Request: the Languages sheet must keep a pending language switch across a same-language Services refresh

## What I need
`LanguagesSheet.didUpdateWidget` (`feature_profile`, `lib/src/languages_sheet.dart`, about lines 88 to 94) cancels a pending language selection (the 420 ms delay) whenever `services` changes identity. Keep a pending selection when the new `services` are for the same current language (only `townEngine`, `townPack` or other non-language fields changed). Cancel it only when the current language or the progress stores changed.

## Why
`app` now gives the sheet new `Services` when the active Town engine loads or changes, with the language unchanged. A tap on another language while the Town loads is then lost: the app stays on the old language.

## What I am using meanwhile
The race exists only while the Town loads. `app` passes the new `Services` after the frame.

## Order and branch
Order `#1504`, branch `lane/app/1504`.
