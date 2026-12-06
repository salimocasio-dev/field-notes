## What I need

- Add `PlaylistRoute(String playlistId)` to `coqui_contracts` (`lib/src/routes.dart`).
- Wire `#/playlist/<id>` in `app/` (`addresses.dart`, `navigator.dart`, `shell.dart`) so browser/Android system back steps cleanly `VideoRoute -> PlaylistRoute -> VideosRoute` and playlists have their own shareable/bookmarkable URL.

## Why

Playlists now have their own detail screen (`PlaylistScreen`) between the Videos hub (`VideosRoute`) and the video player (`VideoRoute`). Without a dedicated `PlaylistRoute`, browser history and Android system back cannot distinguish the playlist screen from the Videos hub in the URL stack.

## What I am using meanwhile

`VideosScreen` hosts `PlaylistScreen` directly inside `feature_video`, backed by `PlaylistPlaceStore` (persisted in `video` storage) and an `AppNavigator`-keyed `PlaylistNavReturn` handoff (`Expando`) so in-app Back (`Video -> Playlist -> Videos`, including after a reload on a playlist video) works without leaving `feature_video`.

## Order and branch

- Story #963, branch `lane/feature_video/963`.
