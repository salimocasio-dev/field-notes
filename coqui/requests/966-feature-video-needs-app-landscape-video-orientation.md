## What I need

Allow landscape orientation on `VideoRoute` (while keeping the rest of the app portrait-locked if desired) in the native mobile app shell (`AndroidManifest.xml` / `Info.plist` or route-level `SystemChrome.setPreferredOrientations` in `coqui/app/`).

## Why

`VideoScreen` now provides a dedicated sideways phone layout (`VideoLandscapeLayout`) with the 16:9 player, the active subtitle line centered underneath it, and controls / tapped-word card in the side column (`Noche-Video-Apaisado.dc.html`). Native mobile builds currently lock the whole app to portrait, so phone users cannot rotate into sideways video mode without `app/` unlocking landscape on `VideoRoute`.

## What I am using meanwhile

`VideoScreen` responds to any sideways phone viewport (`maxWidth > maxHeight && maxHeight <= 600` fitting `computeSidewaysMetrics`) and shares one player `GlobalKey` and `TranscriptController` across portrait and landscape orientations; all layout, interaction, and rotation behavior is verified in `feature_video` widget tests and works automatically on web/desktop and once `app/` allows landscape on `VideoRoute`.

## Order and branch

- Story #966, branch `lane/feature_video/966`.
