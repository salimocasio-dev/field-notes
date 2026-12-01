# feature_video

YouTube videos: YouTube's own embedded player, and Coquí's controls under it.

- Kind: Flutter package.
- One package is one lane. Branch: `lane/feature_video/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.
- This is the only package that knows YouTube. The app turns it on with one line (`VideoModule` in its module list); the Library opens it only through `VideoRoute`. Removing YouTube means removing that line and the Library's tile, nothing else.

## May depend on

- Coquí packages: `coqui_contracts`, `coqui_wiring`, `coqui_ui`.
- Third party: `material_ui` ^1.11.1, `youtube_player_iframe` ^6.0.4 (YouTube's own player, BSD-3, Android, iOS and web).
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.

## Public surface

- `lib/feature_video.dart` is the one public file. Everything else is under `lib/src/`.
- It exports `VideoModule`: no tab. It answers `VideoRoute(videoId, playlistId)` with the video screen and `VideosRoute()` with the Videos hub (paste a link, videos suggested for the learner's level, saved shelf). One module answers both routes, so removing YouTube stays one line.
- Saved videos and playlists live in this package's own storage space, `video`. They ignore the playlist kill switch; everything the hub shows from the registry goes through `enabledPlaylists()` or `playlistFor()`.
- The comprehension score (`TranscriptScorer`) is pure Dart. A word counts as known when it has any progress record. The learner's level is `A1` until progress carries a CEFR level.

## Rules for the player

- YouTube's own embedded player, at least 200 by 200 points, with nothing drawn over it. Its controls, subtitles and logo stay as YouTube shows them.
- Coquí's controls sit under the player and drive it through the player API.
- Subtitles are YouTube's own, in any language it has. Nothing here limits them to one language.
- Minutes the video plays count as minutes listened. Words do not count.
