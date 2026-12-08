## What I need

Allow registry playlist slugs (`_id.hasMatch(id) || isYouTubePlaylistId(id)`) in `coqui/app/lib/src/addresses.dart` (`routeOf` `case 'playlist':`), so short registry playlist ids without a verified `youTubePlaylistId` (specifically `videoele-a1`, 11 chars) resolve to `PlaylistRoute(id)` instead of `null` (which redirects to Town).

## Why

`VideosScreen` now navigates all playlists via `nav.go(PlaylistRoute(playlistId))`. Six of the seven playlists in `kPlaylists` satisfy `isYouTubePlaylistId` (length 15-34), but `videoele-a1` is 11 chars and currently fails `routeOf('/playlist/videoele-a1')` in `app/`.

## What I am using meanwhile

`VideoModule.screenFor(PlaylistRoute(id), s)` already accepts any enabled registry playlist via `playlistFor(id) != null || isYouTubePlaylistId(id)`, so `videoele-a1` renders `PlaylistScreen` once `app/lib/src/addresses.dart` accepts registry slugs.

## Order and branch

Story #1186, branch `lane/feature_video/1186`.
