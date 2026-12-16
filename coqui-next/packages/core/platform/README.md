# @coqui/platform

The one place that touches the phone and the browser: storage, book files, secrets, web page
fetching, backup files and the app's lifecycle. TypeScript in `src/`, five Capacitor 8 plugins in
`ios/` (SPM only) and `android/`.

## What it exposes

| Area | Web | Phone |
|---|---|---|
| Progress keys (`CoquiStorage`) | `openWebStorage()` | `openNativeStorage()` |
| Book bodies | `createWebBookFileStore()` | `createNativeBookFileStore()` |
| Restore journal | `createWebRestoreJournal()` | `createNativeRestoreJournal()` |
| Snapshot, restore, start over | `new ProgressStorage({ storage, books, journal })` | same |
| Backup file | `createWebBackupFileSaver()` | `createNativeBackupFileSaver()` |
| Secrets | `createMemoryCredentialStore()` | `createNativeCredentialStore()` |
| Web pages | none (the browser cannot) | `createNativeWebPageFetcher()` |
| HTTP for `@coqui/caption-proxy` | none | `createNativeHttpGet()` |
| Lifecycle and intents | `createAppLifecycle()` | same |

`isNativeHost()` says which column applies.

**Call `ProgressStorage.recover()` at app start, before anything reads the progress.** It undoes a
restore that the app was killed in the middle of. `snapshot()` does not do this itself.
`replaceAll()` is all or nothing: the old progress is written to the journal first, and clearing the
journal commits the restore. A `RestoreFailedError` with `rolledBack: false` means the old progress
is not verified back, or the journal is not confirmed gone, so `recover()` has to run again.

A journal that stays could be replayed over later progress. So from before it is written until it is
confirmed gone, every `write` and `delete` on that `CoquiStorage` rejects, also when `recover()`
fails. A successful `recover()` or `eraseAll()` allows them again.

`snapshot`, `replaceAll`, `recover` and `eraseAll` hold one exclusive Web Lock for the origin, so two
tabs cannot take each other's journal. Refusing writes is per `CoquiStorage`: another tab that is
already open can still write progress keys until it calls `recover()` itself. Without Web Locks the
lock is per instance; `lock` in the options replaces it.

Before the journal is cleared, preferences are flushed. On Android a change is on disk when the
write resolves. On iOS `UserDefaults.synchronize()` asks for the write, but whether it survives a
sudden loss of power is up to the system.

Secrets are never in localStorage, preferences or a backup.

## Stored formats

These are the places the Flutter app (`dev.salimocasio.coqui`) wrote, so an update keeps the
learner's progress. They apply only if the new app keeps that bundle id / application id.

| Data | Android | iOS | Web |
|---|---|---|---|
| Progress | DataStore `FlutterSharedPreferences`, unprefixed keys | `UserDefaults.standard`, unprefixed keys | `localStorage`, raw keys |
| Books | `files/coqui_books/` | `Library/Application Support/coqui_books/` | IndexedDB `coqui_books` v1 |
| Restore journal | `files/coqui_restore_journal.json` | `Library/Application Support/coqui_restore_journal.json` | IndexedDB `coqui_restore_journal` v1 |

Only `coqui.` keys with text values are read. On Android, values with the Flutter plugin's list,
double or big-integer prefixes are not text: they are skipped on read and refused on write. Start
over removes every `coqui.` key, whatever it holds, and the temporary files an interrupted book or
journal write left behind.

New in this package: secrets are in the iOS Keychain (service `<bundle id>.credentials`, this
device only, not synchronised) and, on Android, in `noBackupFilesDir/coqui_credentials/`,
encrypted with an Android Keystore key.

## Web page fetching (SSRF policy)

The URL can come from the learner or from a page, so it must not reach the phone or its network.

- Only `http` and `https`, with no user name or password.
- `localhost`, private, loopback, link-local, multicast, documentation and other reserved ranges are
  blocked, including IPv4 carried inside IPv6. The same table is in `src/blocked-address.ts`,
  `BlockedAddress.kt` and `BlockedAddress.swift`; the vectors are in
  `test/fixtures/blocked-addresses.json`.
- Redirects are followed by hand and every hop is checked. No cookies, and no system proxy.
- Ceilings: 20 MiB, 20 seconds, 5 redirects. JavaScript can only lower them; native clamps again.

On Android the check runs on the DNS answer and again on the connected address, before the request
is sent.

**Residual risk on iOS.** `URLSession` does not let the app choose the address it connects to. The
name is resolved and checked before the request, and the connected address is checked before the
response is accepted. A name that changes its answer between those two (DNS rebinding) can
therefore receive one `GET` on a private address; its response is discarded. `URLSession` also
upgrades HSTS hosts to `https` itself, which does not count as a redirect.

`createNativeHttpGet()` is a separate path for the caption service. It drops the `Origin` and
`Cookie` headers the caller passes and has **no** SSRF guard, so never give it a learner's URL.
`CapacitorHttp` may still attach cookies from the platform's own cookie store.

## What the app host must wire

- Android: `android:launchMode="singleTop"` on the main activity, so later intents arrive as events.
- Register the five plugins: `CoquiStorage`, `CoquiCredentials`, `CoquiWebPage`, `CoquiLifecycle`,
  `CoquiBackupFile` (Android `registerPlugin` in `MainActivity` if they are not found
  automatically; iOS add the `CoquiPlatform` SPM product).
- iOS: `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, so saved backups show in the
  Files app.
- `http://` pages need cleartext traffic allowed on Android and an App Transport Security exception
  on iOS. Without them they fail with `network`.

On a cold start an intent can be given both by `launchIntent()` and as a retained `onNewIntent`
event on iOS, so handle it idempotently.
