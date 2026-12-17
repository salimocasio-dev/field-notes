# next-feature-video needs next-platform: Isolated Capacitor 8 CoquiYouTubePlayer plugin

## What I need

1. In `@coqui/platform` (iOS Swift + Android Kotlin Capacitor 8 plugin named `CoquiYouTubePlayer`): a native plugin implementing the `IsolatedYouTubeWebViewBridge` contract defined in `@coqui/feature-video`:
   - `isAvailable(): boolean`
   - `mount(options: NativeYouTubeMountOptions): Promise<void>`
   - `updateBounds({ playerId, bounds }): Promise<void>`
   - `play({ playerId }): Promise<void>`
   - `pause({ playerId }): Promise<void>`
   - `seekTo({ playerId, seconds }): Promise<void>`
   - `setRate({ playerId, rate }): Promise<void>`
   - `loadVideo({ playerId, videoId, embedUrl }): Promise<void>`
   - `getCurrentTime({ playerId }): Promise<number>`
   - `destroy({ playerId }): Promise<void>`
   - Events via `addListener`: `'stateChange'`, `'metadata'`, `'error'`, `'webResourceError'` (with `isForMainFrame`).
2. Strict isolation & identity invariants on iOS (`WKWebView`) and Android (`WebView`):
   - Dedicated **bridge-free** child `WKWebView` / Android `WebView` (`allowCapacitorBridge: false`, `bridgeFree: true` — zero Capacitor JS bridge exposed to the YouTube origin).
   - Load with `https://dev.salimocasio.coqui/` (`appOrigin` / `referer`) as the embed base URL and `Referer` header so YouTube receives a valid HTTPS domain identity and does not fail with Error 153 (`capacitor://` / `ionic://` / `file://` rejected).
   - Deny microphone and camera permissions (`allowMicrophone: false`, `allowCamera: false`).
   - Preserve YouTube's own controls (`showControls: true`), logo, and native subtitle menu in any language (`enableCaption: true`).
   - Surface main-frame navigation/resource failures (`isForMainFrame: true`) as `webResourceError` while keeping subresource errors (`isForMainFrame: false`) non-fatal.

## Why

Issue #1599 (`M28 [Migration] Port @coqui/feature-video isolated YouTube player & transcript parity`) requires YouTube playback on iOS and Android inside an isolated, bridge-free child WebView with a verified `https://dev.salimocasio.coqui` origin so Capacitor's main app WebView bridge and microphone/camera permissions are never exposed to third-party embed content.

## What I am using meanwhile

`@coqui/feature-video` defines `IsolatedYouTubeWebViewBridge`, `IsolatedNativeYouTubePort`, `validateAppIdentityOrigin`, and `createYouTubePlayerPort` locally and tests them against an in-memory fake bridge, falling back to the sandboxed `WebYouTubePort` iframe when no native bridge is wired.

## Order and branch

Order #1599, branch `lane/next-feature-video/1599`.
