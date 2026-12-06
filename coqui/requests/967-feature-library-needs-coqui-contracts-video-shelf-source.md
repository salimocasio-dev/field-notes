# 967: `feature_library` needs `VideoShelfSource` in `coqui_contracts`

## What I need

Add a read-only `VideoShelfSource` contract in `coqui_contracts` (wired on `Services` in `coqui_wiring`, implemented by `feature_video`, and wired in `app`) exposing:

- Saved videos and playlists with:
  - `id`, `kind` (`video` or `playlist`), `title`
  - `thumbnailVideoId`, `openVideoId`, `playlistId`
  - `durationSeconds`, `watchedSeconds`, `totalMinutes`, `watchedMinutes`
  - `videoCount`, `watchedCount`
- Level-matched suggested playlists read from `feature_video`'s single playlist registry (`kPlaylists`), honouring each playlist's `enabled` flag and `kEnablePendingPermissionPlaylists`.
- A `Stream<void> get changes` stream so `ReadingHome` redraws whenever saved videos, watch progress, or playlists change.

## Why

Story #967 updates the Library Videos shelf to show YouTube thumbnail cards for saved videos/playlists and level-matched suggested playlists when nothing is saved, while `feature_library` must never import `feature_video` (boundary rule 1).

## What I am using meanwhile

`feature_library` reads `services.storage('video')` key `'saved'` directly and falls back to a local Spanish playlist catalog in `coqui/packages/features/feature_library/lib/src/video_shelf.dart`.

## Order and branch

- Order: `#967`
- Branch: `lane/feature_library/967`
