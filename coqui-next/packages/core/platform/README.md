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
| Snapshot, restore, start over | `new ProgressStorage({ storage, books, journal })` | same, plus `backupStaging` |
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
confirmed gone, every `write` and `delete` on that `CoquiStorage`, and every `writeBook` and
`deleteBook` on that book store, rejects, also when `recover()` fails. A successful `recover()` or
`eraseAll()` allows them again. A commit that cannot be read back rejects with
`detail: 'commit not confirmed'` and keeps writes refused until `recover()`.

Only the book stores of this package can refuse writes, and only on the instance that
`ProgressStorage` was given: pass it `createNativeBookFileStore()` or `createWebBookFileStore()`, and
write books through that same object. Another store, or a wrapper around one of these, still works
but is not held back, so a book saved while a recovery is waiting is lost when it runs.

`snapshot`, `replaceAll`, `recover` and `eraseAll` hold one exclusive Web Lock for the origin, so two
tabs cannot take each other's journal. Each reads the preferences again inside the lock. Refusing
writes is per instance: another tab that is already open can still write until it calls `recover()`
itself.

Without Web Locks, the phone app queues every `ProgressStorage` of its one page. A browser has no
safe way to keep another tab out, so there `replaceAll()` and `eraseAll()` reject with
`detail: 'no exclusive lock'` and change nothing, and `recover()` resolves `'none'` without a journal
and rejects, keeping the journal, with one. `snapshot()` still works. `lock` in the options replaces
all of this.

`replaceAll()` also changes nothing when a key it would write holds something that is not text, since
a rollback could not put that back.

On a phone, give `ProgressStorage` the backup saver as `backupStaging`. `eraseAll()` then removes the
copies an interrupted save left in the app, and fails if any stays. The file the learner picked is
never touched. On Android the copies are in `cacheDir/coqui_backup_staging/`, and are also removed
when the process starts, so a save that Android killed the app in the middle of fails and has to be
made again.
On iOS a backup is staged in `Library/Caches/coqui_backup_staging/`, emptied in the same ways, and then moved into Documents, where nothing else is listed or deleted.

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
journal write left behind (`<name>.<milliseconds>-<number>.tmp`, nothing else).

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
