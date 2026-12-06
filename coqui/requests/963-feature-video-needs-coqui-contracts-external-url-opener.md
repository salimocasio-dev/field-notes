## What I need

- Add an `ExternalUrlOpener` capability (`Future<bool> Function(Uri url)`) to `coqui_contracts` / `Services`, implemented in `coqui_platform` (opening YouTube/browser directly on Android, iOS, and web).

## Why

`PlaylistScreen` (for unqueueable playlists) and `VideoScreen` (when the embedded player fails to load) offer an `"Open in YouTube"` button that should launch the YouTube URL in the YouTube app or browser.

## What I am using meanwhile

`PlaylistScreen` and `VideoScreen` accept an injectable `ExternalUrlOpener? openExternalUrl`. Its default (`defaultOpenExternalUrl` in `lib/src/youtube_urls.dart`) copies the YouTube URL to the clipboard and displays a confirmation status line (`VideoWording.youTubeLinkCopied`).

## Order and branch

- Story #963, branch `lane/feature_video/963`.
