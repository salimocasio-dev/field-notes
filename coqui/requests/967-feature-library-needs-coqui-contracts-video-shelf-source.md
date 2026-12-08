# 967: `feature_library` needs `VideoShelfSource` in `coqui_contracts`

## What I need

- The read-only contract (`VideoShelfSource`, `VideoShelfData`, `VideoShelfCard`, `VideoShelfKind`) now exists in `coqui_contracts` (`lib/src/video_shelf.dart`), added on `contracts/1124`.
- Still needed:
  - An optional `VideoShelfSource? videoShelf` on `Services` (`coqui_wiring`).
  - `feature_video` implementing it from its playlist registry (`kPlaylists`, honouring each playlist's `enabled` flag and `kEnablePendingPermissionPlaylists`) and its saved-video storage, with the `changes` stream.
  - `app` wiring it.
  - `feature_library` mapping it onto its `LibraryVideoShelfData`.

## Why

Story #967 updates the Library Videos shelf to show YouTube thumbnail cards for saved videos/playlists and level-matched suggested playlists when nothing is saved, while `feature_library` must never import `feature_video` (boundary rule 1) or duplicate its playlist catalog / parse its private `'video'` storage space.

## What I am using meanwhile

`feature_library` defines pure data types (`LibraryVideoCard`, `LibraryVideoShelfData`, `LibraryVideoShelfSource`) in `lib/src/video_shelf.dart` with zero duplicated playlist data, zero hardcoded Spanish strings, and zero direct coupling to `feature_video`'s private `'video'` storage space. `ReadingHome` caches the shelf in state and defaults to `LibraryVideoShelfData.empty` (showing `"Videos"`, `"All videos"` opening `VideosRoute`, and `"Nothing saved yet."`, with no unprompted `i.ytimg.com` fetches) until the shared contract lands.

## Order and branch

- Order: `#967`
- Branch: `lane/feature_library/967`
