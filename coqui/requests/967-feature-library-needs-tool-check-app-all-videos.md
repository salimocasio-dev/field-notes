# 967: `feature_library` needs `tool/check_app.mjs` updated to `All videos`

## What I need

Update `coqui/tool/check_app.mjs` line 225 from matching `/^Open videos/` to `/^All videos/` (and update the error message on line 236 accordingly).

## Why

Story #967 replaces the old `"Open videos"` button card on `ReadingHome` with the `"All videos"` heading link (`Key('library-videos-entry')`) per `docs/proyecto/noche/Noche-Biblioteca-Nueva.dc.html`.

## What I am using meanwhile

`feature_library` keeps `Key('library-videos-entry')` on the `"All videos"` `Pressable` so `coqui/app/test/town_shell_test.dart` passes unchanged, and this lane branch does not modify `coqui/tool/check_app.mjs` (outside `lane:feature_library`).

## Order and branch

- Order: `#967`
- Branch: `lane/feature_library/967`
