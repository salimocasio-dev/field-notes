## What I need

- The `ExternalUrlOpener` typedef (`Future<bool> Function(Uri url)`) now exists in `coqui_contracts` (`lib/src/external_url.dart`), and `feature_video`'s local copy was removed on `contracts/1124`.
- Still needed:
  - An optional `ExternalUrlOpener? openExternalUrl` on `Services` (`coqui_wiring`).
  - A real implementation in `coqui_platform` (opening the YouTube app or the browser on Android, iOS and web).
  - Wiring in `app`.
  - `feature_video` using the `Services` opener before its clipboard fallback.

## Why

`PlaylistScreen` (for unqueueable playlists) and `VideoScreen` (when the embedded player fails to load) offer an `"Open in YouTube"` button that should launch the YouTube URL in the YouTube app or browser.

## What I am using meanwhile

`PlaylistScreen` and `VideoScreen` accept an injectable `ExternalUrlOpener? openExternalUrl`. Its default (`defaultOpenExternalUrl` in `lib/src/youtube_urls.dart`) copies the YouTube URL to the clipboard and displays a confirmation status line (`VideoWording.youTubeLinkCopied`).

## Order and branch

- Story #963, branch `lane/feature_video/963`.
