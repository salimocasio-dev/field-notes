## What I need

Allow registry playlist slugs (`_id.hasMatch(id) || isYouTubePlaylistId(id)`) in `coqui/app/lib/src/addresses.dart` (`routeOf` `case 'playlist':`), so future short registry playlist ids without a verified `youTubePlaylistId` resolve to `PlaylistRoute(id)` instead of `null` (which redirects to Town).

## Why

`VideosScreen` navigates all playlists via `nav.go(PlaylistRoute(playlistId))`. All seven currently shipped playlists in `kPlaylists` satisfy `isYouTubePlaylistId` (after renaming `videoele-a1` to `videoele-spanish-a1`, 19 chars, with a legacy alias in `playlistFor`/`playlistById`), so they route cleanly through `addresses.dart` today; however, any future short (<13-char) registry slug without a verified `youTubePlaylistId` would still hit the 13-char floor in `isYouTubePlaylistId`.

## What I am using meanwhile

`videoele-a1` was renamed to `videoele-spanish-a1` (19 chars, with a legacy alias in `playlistFor`/`playlistById`) so every currently shipped playlist in `kPlaylists` satisfies `isYouTubePlaylistId` and routes cleanly through `addresses.dart` today, and `VideoModule.screenFor(PlaylistRoute(id), s)` already accepts any enabled registry playlist via `playlistFor(id) != null || isYouTubePlaylistId(id)`.

## Order and branch

Story #1186, branch `lane/feature_video/1186`.
