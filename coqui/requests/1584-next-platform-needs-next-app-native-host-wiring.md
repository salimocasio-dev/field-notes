# Wire the @coqui/platform plugins into the native app host

## What I need

The app host (M22) should:

- set `android:launchMode="singleTop"` on the Android main activity;
- register the five plugins `CoquiStorage`, `CoquiCredentials`, `CoquiWebPage`, `CoquiLifecycle` and
  `CoquiBackupFile` (Android `registerPlugin` in `MainActivity` if they are not registered
  automatically; iOS add the `CoquiPlatform` SPM product);
- keep `allowBackup` rules that exclude nothing needed for progress;
- add the iOS keys `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, for the backup
  saved in the Documents folder;
- call `ProgressStorage.recover()` at start, before anything reads the progress;
- keep the Flutter app's `dev.salimocasio.coqui` bundle id and application id, or the stored
  progress is not found.

Two things need a decision first:

- `http://` pages need cleartext traffic allowed on Android (`usesCleartextTraffic` or a network
  security config) and an App Transport Security exception on iOS. Without them they fail with a
  network error. The Flutter fetcher was not subject to either rule.
- `Package.swift` requires `capacitor-swift-pm` from 8.7.1, while the workspace catalog pins
  `@capacitor/core` 8.6.3. A host that pins the native Capacitor to exactly 8.6.3 will not resolve.

## Why

Story #1584 builds the adapters but may not change the app host.

## What I am using meanwhile

Fakes in the package tests, and a throwaway copy of the phone spike outside the repo for the native
compile check.

## Order and branch

Order #1584, branch `lane/next-platform/1584`.
