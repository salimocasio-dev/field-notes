# coqui_platform

Audio, speech recognition, the call connection, storage, haptics. The only package with plugins or browser code.

- Kind: Flutter package.
- Replaces: the sound code in juego.js, SpeechRecognition, the ElevenLabs client, localStorage, vibrate.
- One package is one lane. Branch: `lane/coqui_platform/<order number>`.
- Work orders: 18 and 19.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- The plan's row: contracts, plugins.
- Coquí packages: `coqui_contracts`.
- Third party: `file_selector` ^1.1.0, `just_audio` ^0.10.6, `path_provider` ^2.1.6, `shared_preferences` ^2.5.6, `web` ^1.1.2.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK).
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/coqui_platform.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- After order 18 it gives `createClipPlayer`, `createSpeechListener`, `openStorage` (`CoquiStorage`: `progress` and `space(name)`), `createHaptics`, `createAppInfo`, and the build settings `coquiBuild`, `coquiCallsAllowed`, `iosAudioSessionType`. Order 19 added `createCallSession` (`CallStub`, `CallStubScript`, `elevenLabsClientUrl`); N2.5 takes the call agent id from `CallBrief.agentId`; issue #249 added provisional `CallToken` / `CallTokenSource` and optional `tokenSource` on `createCallSession` (signed link / conversation token without `agentId` or client `dynamicVariables`). All browser code stays behind a conditional import (`src/web/`); the plugins are in `src/io/`.
- Order 19b: `CallSession.start` throws only the contract's `CallStartError` (`CallStartFailure.microphone` when the client's error name and message match llamada.js's microphone test, `library` when the voice library did not load, `failed` otherwise, `unavailable` in a phone build or with calls off); its text stays `<name>: <message>`.
- Order 19b: the call suspends the shared sound context at start (llamada.js's `AC.suspend()`) and resumes it once when the call is over (its `Ended`, a failed start, or `end()`), so story audio works after a call without a reload; a phone build suspends nothing and resumes nothing.
- `createImportFilePicker()` is the contract's `ImportFilePicker`: on the web an `<input type="file">` opened inside the tap (cancel gives null, an unreadable file throws); on Android and iOS the native document picker through `file_selector` (cancel gives null, a chosen file that cannot be read throws; the filter is one group with extensions, MIME types and UTIs, or none for an extension it does not know); null on any other non-web host, so `feature_library` shows its "picker unavailable" card.
- `createBookFileStore()` is the contract's `BookFileStore`: IndexedDB on the web; app-private files in a phone build, in `coqui_books` inside `path_provider`'s application support folder, looked up at the first use (a temp file, then a rename, so a failed write keeps the earlier body). A full disk (ENOSPC) or the browser's `QuotaExceededError` becomes `BookStorageFullException`. A book id is hex-encoded before it is a file name.
- `createQuestMediaCache()` is the process's one `QuestMediaCache`, a 50 MiB least-recently-used store of dynamic clips (lines made at run time, not in the course catalog; a clip id is 1 to 100 UTF-8 bytes, an extension one of `dynamicClipExtensions`): in a phone build app-private files plus an atomic `index.json` in `coqui_quest_media` inside `path_provider`'s application support folder (never the temp folder); on the web IndexedDB `coqui_quest_media`, one transaction per put, with a per-instance 8 MiB `MemoryQuestMediaCache` fallback when IndexedDB cannot open. `putClips` stores all of a batch or none and gives false, never throws, on a full disk or quota. Every put of an id gives it a higher `StoredClip.version`, and `DynamicClipSource.readClip` gives the entry and its bytes from one read; the web store reads IndexedDB in every transaction (never a cached index), so tabs share one budget. `createClipPlayer(dynamicClips:)` defaults to null (today's behaviour); with a `DynamicClipSource` a clip the catalog does not know is played from it (a dynamic clip is decoded at play time only, one clip per play, and published only if it is still the very version decoded, so a replaced or cleared clip is never played stale; preload only checks that the source has it; a catalog lookup that throws means not ready), the catalog always wins, and the web player keeps at most 24 (`defaultMaxDynamicBuffers`, counted over every player of one sound core, under keys no catalog id can have) decoded dynamic clips in RAM (static clips are never evicted); a phone player never remembers a dynamic file (the store may delete it).
- In a phone build `createAppInfo().callsAllowed` is always false, as `createCallSession` has no calls there until there is a token server.
- `createWebPageFetcher()` is the contract's `WebPageFetcher`: `dart:io` `HttpClient` in a phone build (manual redirect handling up to 5 hops, 20 s deadline, 20 MiB streaming cap, generic `Coqui/1.0` User-Agent) and browser `fetch` in CORS mode on the web (uses the browser's own redirect limit via `redirect: 'follow'`, 20 s `AbortController` deadline, 20 MiB streaming cap via `ReadableStreamDefaultReader`, mapping CORS/network `TypeError` and opaque responses to `WebPageBlockedException`).
- `createPhoneVoice()` is the contract's `PhoneVoice`: on the web the browser's `speechSynthesis` through `package:web`, offline voices only (`localService` exactly true, never a network voice); on Android and iOS the phone's own offline text-to-speech over the method channel `dev.salimocasio.coqui/phone_voice`, whose native side is in the app (`ios/Runner/AppDelegate.swift`, `android/.../PhoneVoiceChannel.kt`), with no third-party package and offline voices only (Android: not network-required, installed, no network synthesis; iOS: installed voices, no personal or novelty voices); null on any other host. The voice choice and the turn rules are plain Dart (`src/speech/phone_voice.dart`) so they run on the VM; `speak` calls the browser's speak before it returns, inside the learner's tap.
- `createSpeechListener()` is the contract's `SpeechListener`: on the web the browser's `SpeechRecognition`; on Android and iOS the app's own method channel `dev.salimocasio.coqui/speech` (`src/io/phone_speech.dart`, the protocol in `ChannelSpeechPlugin`'s class doc), whose native side is in the app (`ios/Runner/AppDelegate.swift`, `android/.../SpeechChannel.kt`). Every native event carries its session id, `stop` and `cancel` may name a `sessionId` and then act only on that session, a session sends exactly one `outcome` (its terminal, with its error in it, never a separate error after it), and the native side has no timer of its own and no pause or length extras: every stop comes from the per-attempt timers in `recognition.dart`, where the limit runs from `onaudiostart` and an attempt with no `onaudiostart` within 12 s ends with `'audio-capture'` (never `'aborted'`, which a turn treats as a manual cancel).
- Speech errors keep their Web Speech names on `SpeechResult.error`; every result of `RecognizerSpeechListener` is a `ClassifiedSpeechResult` with a `SpeechErrorKind` (`src/speech/plugin_errors.dart`, exported): the turn's own `cancel()` is `cancelled`, a recogniser "aborted" or busy is `interrupted`, the 12 s watchdog's "audio-capture" is `captureTimeout`, the grace abort after the limit is `resultTimeout`, "network" is `offline` when the device is offline. Only `permissionDenied`, `serviceUnavailable` and `languageUnsupported` set the session latch (`SpeechLatch`; on the web sessionStorage `coqui.habla.nodisp` holds the reason's name, an older `'1'` reads as `other`); "network" and "audio-capture" never do. `available()` clears a `permissionDenied` or `other` latch when the permission is seen granted again, and any turn that ends with no error or "no-speech" clears the latch.
- Clip players never leave a caller waiting: `preload` and `play` are bounded (`loadTimeout` for a fetch and decode, `setupTimeout` for each phone player call, the clip's length at its rate plus `completionSlack` for playing, `unknownLengthCap` for a phone clip of unknown length) and a `play` ends exactly once (completion, `stop`, its `limit`, a sync or async throw, an error or close of the completion events, or the safety deadline). A phone player whose setup is still pending goes back to the pool only once it settles; one whose setup timed out is dropped; completion events from before a clip's own `play()` are ignored.
- `createExternalUrlOpener()` is the contract's `ExternalUrlOpener`: only http and https with a host; on the web a blank tab opened inside the tap, its opener cut, then sent to the link, false when blocked (not the `noopener` feature, which makes `window.open` return null); on a phone the method channel `coqui/external_url`, method `openUrl` with `{'url': ...}`, true only when the native side answers true, false on a missing plugin, a platform error or anything else; the native side is in the app. `externalUrlChannelName` is exported too.
- `createBackupFileSaver()` is the contract's `BackupFileSaver`: on the web a download (blob and anchor), "your downloads"; on Android the system save screen over the method channel `coqui/backup_file`, method `saveDocument` with `{fileName, mimeType, bytes}` (`true` saved, `false` cancelled, native side in the app), "the folder you picked", and a missing native side or an error throws; on iOS the app's Documents folder, "the Files app", which the app makes visible by turning on Files sharing; null on any other host. `save` gives null only on a cancel (the web cannot tell one); a failed write throws and never gives a place.
- Every `CoquiStorage` space (`progress`, `space(name)`) implements the contract's `ListableKeyValueStore`: only keys that start with `coqui.`, the space's prefix stripped, a new list each call, a backend that cannot list throws. The progress space lists every `coqui.*` key; dropping `coqui.palabras.v1` and the like is the caller's job (`isBackupKey`). Both book stores (`IoBookFileStore`, `WebBookFileStore`) implement `ListableBookFileStore`: only files whose name is a book's own file name count, and a failed listing throws, never an empty list.

## Order 18's own tools

- `node tool/juego_sonido.mjs`: juego.js's sound code run in node on a recording AudioContext; writes `test/fixtures/juego_sonido.json` (byte-identical on a re-run).
- `node tool/llamada_stub.mjs`: llamada.js run in node with `?callstub=1`; writes `assets/call_stub.json` (the stub's test lines), `test/fixtures/llamada_stub_trace.json` (what the old stub does in each llamada_check.py scenario) and `test/fixtures/llamada_stub_js.dart` (installStub's own source, the fake JS client of the Chrome tests). Byte-identical on a re-run.
- `flutter test --platform chrome`: the interop tests (`test/web_test.dart`; `flutter test` alone skips them).
- `flutter build web -t tool/dev_main.dart --no-web-resources-cdn`, then `node tool/dev_check.mjs`: the dev screen in headless Chromium, with the worktree's `historia/audio/` (gaps on the output bus, the made sounds, one recognition, storage, haptics, AppInfo, the call library's load, a stub call). `--el=<dir>` serves a local `lib.iife.js` of `@elevenlabs/client@1.25.0` (from the npm package) in place of the CDN, which is blocked from the build machine.

## Run and test it alone

```
cd coqui/packages/core/coqui_platform
flutter test
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```

## Lines that apply

Quoted exactly from the pages. Where this file and a page differ, the page wins.

From 03-requirements, "Lessons":

- "I hear a robot voice and a script that repeats words. I told you a conversation." — rejected a script that plays lines and has him repeat words; rejected the phone's robot voice.

From 03-requirements, "The five plan decisions: all settled by him on Nov 13":

- 3. Saying a line back to Danny: approved. His objection to the earlier build was: "you had me repeating to no one, to myself, unheard by anyone or even the app. clicking 'i said it' which the app couldnt do anything with that information anyway." So: anything he says must be HEARD by the app or by Danny. Never a self-report button.

From 03-requirements, "What the app is":

- "Recorded listening for the bulk of the hours, live calls for speaking." (Live calls cost about $6.50/hour.)

From 03-requirements, "Audio and voice (Nov 13)":

- "Okay - we'll go recorded". The audio is made once and saved as files (on Azure). It is not generated on demand each time a line plays.

From 09-ui-plan, "What the doc says, in short":

- Speaking: a big mic in the bottom centre with clear states (idle, listening with a live wave, processing within 200 ms, system speaking in another colour); reply within about 0.6 to 1 s; pitch-contour feedback for intonation.
- Haptics: short crisp ticks on taps, a richer pattern on unlocking a place, never long buzzes. Synced with sound and visuals.
