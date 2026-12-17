# next-feature-video needs next-wiring: Video storage space, caption fetcher, native player bridge, and file picker

## What I need

1. In `@coqui/wiring` (`CoquiServices`): expose the optional/platform capabilities consumed by `@coqui/feature-video`:
   - `storageSpace(space: string): KeyValueStore` (so `storageSpace('video')` returns the scoped `coqui.video.` namespace matching `@coqui/contracts` `VIDEO_SAVED_KEY`, `VIDEO_WATCH_PROGRESS_KEY`, `VIDEO_PLAYLIST_PLACES_KEY`, and `videoTranscriptKey`).
   - `webPageFetcher?: WebPageFetcher` (for on-demand caption fetching on web when enabled).
   - `nativeHttpGet?: NativeHttpGet` / `captionClient?: NativeCaptionClient` (for `@coqui/caption-proxy` on native builds).
   - `isolatedYouTubeBridge?: IsolatedYouTubeWebViewBridge` (from `@coqui/platform` `CoquiYouTubePlayer` plugin).
   - `filePicker?: ImportFilePicker` (for loading `.srt`/`.vtt` subtitle files or local audio files on native/web).

## Why

Issue #1599 (`M28 [Migration] Port @coqui/feature-video isolated YouTube player & transcript parity`) requires `@coqui/feature-video` to store data in its own `'video'` namespace, fetch captions on demand through `@coqui/platform`/`@coqui/caption-proxy`, host the native bridge-free YouTube WebView on iOS/Android, and support native file picking.

## What I am using meanwhile

`@coqui/feature-video` uses `resolveVideoStorage` (which checks `storageSpace('video')` when present and otherwise wraps `services.keyValueStore` with `'coqui.video.'` prefix), checks optional `webPageFetcher` / `captionClient` / `filePicker` fields via `Reflect.get`, provides a browser `<input type="file" accept=".srt,.vtt">` fallback in `TranscriptEditor`, and uses `WebYouTubePort` when no native bridge is wired.

## Order and branch

Order #1599, branch `lane/next-feature-video/1599`.
