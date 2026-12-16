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
- call `ProgressStorage.recover()` at app start, before any progress read;
- give `ProgressStorage` this package's book store (`createNativeBookFileStore()`, or
  `createWebBookFileStore()` in a browser) and write books through that same object, never through
  another store or a wrapper: only that object refuses book writes during a restore;
- create the backup saver with `createNativeBackupFileSaver()` and pass it to `ProgressStorage` as
  `backupStaging`, or start over leaves an interrupted backup copy in the app;
- keep the Flutter app's `dev.salimocasio.coqui` bundle id and application id, or the stored
  progress is not found.

If the reader keeps `http://` import, the host must also allow cleartext page fetches. Flutter's
`dart:io` needed neither of these; without them such a fetch fails with a network error:

- Android: `android:usesCleartextTraffic` or a `network_security_config`;
- iOS: an `NSAppTransportSecurity` exception, `NSAllowsArbitraryLoads`.

The plugin expects Capacitor 8.x, any minor: `Package.swift` requires `capacitor-swift-pm` from
8.0.0, so a host pinned to the workspace's 8.6.3 resolves.

## Why

Story #1584 builds the adapters but may not change the app host.

## What I am using meanwhile

Fakes in the package tests, and a throwaway copy of the phone spike outside the repo for the native
compile check.

## Order and branch

Order #1584, branch `lane/next-platform/1584`.
