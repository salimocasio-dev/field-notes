# 967: `feature_library` needs `VideoShelfSource` in `coqui_contracts`

## What I need

Add a read-only `VideoShelfSource` contract in `coqui_contracts` (wired via `Services` in `coqui_wiring`, implemented by `feature_video` using its single playlist registry (`kPlaylists`) + `enabled` / `kEnablePendingPermissionPlaylists` switches + full saved-video metadata + watch/playlist progress + `changes` stream, and wired in `app`) exposing:

- Saved videos and playlists with:
  - `id`, `kind` (`video` or `playlist`), `title`
  - `thumbnailVideoId`, `openVideoId`, `playlistId`
  - `durationSeconds`, `watchedSeconds`, `totalMinutes`, `watchedMinutes`
  - `videoCount`, `watchedCount`
- Level-matched suggested playlists read from `feature_video`'s single playlist registry (`kPlaylists`), honouring each playlist's `enabled` flag and `kEnablePendingPermissionPlaylists`.
- A `Stream<void> get changes` stream so `ReadingHome` redraws whenever saved videos, watch progress, or playlists change.

## Why

Story #967 updates the Library Videos shelf to show YouTube thumbnail cards for saved videos/playlists and level-matched suggested playlists when nothing is saved, while `feature_library` must never import `feature_video` (boundary rule 1) or duplicate its playlist catalog / parse its private `'video'` storage space.

## What I am using meanwhile

`feature_library` defines pure data types (`LibraryVideoCard`, `LibraryVideoShelfData`, `LibraryVideoShelfSource`) in `lib/src/video_shelf.dart` with zero duplicated playlist data, zero hardcoded Spanish strings, and zero direct coupling to `feature_video`'s private `'video'` storage space. `ReadingHome` caches the shelf in state and defaults to `LibraryVideoShelfData.empty` (showing `"Videos"`, `"All videos"` opening `VideosRoute`, and `"Nothing saved yet."`, with no unprompted `i.ytimg.com` fetches) until the shared contract lands.

## Order and branch

- Order: `#967`
- Branch: `lane/feature_library/967`
