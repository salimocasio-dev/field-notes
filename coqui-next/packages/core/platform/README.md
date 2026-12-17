# @coqui/platform

The one place that touches the phone and the browser: storage, book files, secrets, web page
fetching, backup and dictionary files, the isolated YouTube player, the app's lifecycle, and audio,
speech and the microphone. TypeScript in `src/`, nine Capacitor 8 plugins in `ios/` (SPM only) and
`android/`.

## What it exposes

| Area | Web | Phone |
|---|---|---|
| Progress keys (`CoquiStorage`) | `openWebStorage()` | `openNativeStorage()` |
| Book bodies | `createWebBookFileStore()` | `createNativeBookFileStore()` |
| Restore journal | `createWebRestoreJournal()` | `createNativeRestoreJournal()` |
| Snapshot, restore, start over | `new ProgressStorage({ storage, books, journal })` | same, plus `backupStaging` |
| Backup file | `createWebBackupFileSaver()` | `createNativeBackupFileSaver()` |
| Text files (dictionary export) | `createWebTextFileSaver()` | `createNativeTextFileSaver()` |
| YouTube player | none (the feature uses its sandboxed iframe) | `createNativeYouTubePlayerBridge()` |
| Secrets | `createMemoryCredentialStore()` | `createNativeCredentialStore()` |
| Web pages | none (the browser cannot) | `createNativeWebPageFetcher()` |
| HTTP for `@coqui/caption-proxy` | none | `createNativeHttpGet()` |
| Lifecycle and intents | `createAppLifecycle()` | same |
| Clips, speech, voice, mic | `createAudioCoordinator()` | same |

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

## Audio, speech and the microphone

`createAudioCoordinator({ clipInfo, base })` is the single owner of audio. Its `clips`
(`ClipPlayer`), `speech` (`SpeechListener`), `voice` (`PhoneVoice`) and `mic` are the only way in;
the raw players are not exported. `base` is the absolute URL the clips' URLs are resolved against.

- One activity at a time: a clip, a listening turn, a spoken text or a mic capture. A new request
  ends the one before it at once: `play` and `speak` resolve false, a turn ends `aborted`, a capture
  answers `{ ok: false }`, and its mic tracks are stopped.
- The next activity starts when the old one has stopped, or after `stopTimeoutMs` (500), so a hung
  native stop cannot block. Late callbacks of ended activities are dropped and counted
  (`stats.staleDropped`).
- A request for something that cannot happen (an unknown clip, no voice for the locale) ends
  nothing. Asking to speak blank or unsayable text only stops an earlier text.
- The app going to the background, or an audio interruption, ends the activity and leaves the state
  `interrupted`. While in the background every request ends at once. A request made while the app is
  in front takes over, also when the interruption never reported its end. Nothing restarts by itself.
- Android pauses the app for its own permission dialog. Going to the background spares one activity:
  the running one, while a permission request it started is unanswered. Everything else still ends at
  once, and nothing new starts. When that activity is cancelled, ends or is interrupted, or when the
  answer comes and the app is still in the background, it is interrupted.
- `dispose()` removes the coordinator's native listeners. Session and utterance ids are never
  repeated for a plugin, so a late event of a disposed coordinator matches nothing in a new one.
- After listening, speaking or capture the playback session is put back and the audio context
  resumed before the next clip.
- `tone`, `noiseBurst` and `loop` are made sounds beside all this: a running loop goes on through
  an interruption, and only `loop(name, false)`, `muted` or `dispose()` ends it.

Clips and made sounds play in the WebView on Web Audio. Speech recognition and the offline voice are
`CoquiSpeech` and `CoquiVoice` on a phone, and the browser's own on the web.

### Session modes

| Mode | For | iOS category, mode, options | Android audio focus |
|---|---|---|---|
| `playback` | clips | `.playback`, `.default`, mix with others | given back |
| `record` | listening | `.playAndRecord`, `.measurement`, speaker + Bluetooth HFP | transient |
| `duplex` | mic capture | `.playAndRecord`, `.voiceChat`, speaker + Bluetooth HFP | transient |
| `spoken` | offline voice | `.playback`, `.spokenAudio`, duck others | transient |

### Who gets the microphone in the WebView

Only the app's own page, and only the microphone. The asking origin must have exactly the app
origin's scheme, host and effective port: on iOS the bridge's `localURL` (`capacitor://localhost`),
for both the named origin and the main frame's own; on Android the bridge's app URL.
Only a missing port is the scheme's default; an explicit `:0`
is a port of its own (WebKit alone reports 0 for no port). `allowNavigation` hosts are refused, which Capacitor's own handlers would trust. The rule is in `src/audio/mic-origin.ts`,
`MicOriginPolicy.swift` and `MicOriginPolicy.kt`, with vectors in
`test/fixtures/mic-origins.json`. **`CoquiAudioSession` installs it when it loads**: without that
plugin the WebView keeps Capacitor's looser rule.

### Gate C and the relay check

`runGateCTorture(coordinator, { clipId, locale })` runs 20 cycles of clip, listen, capture, offline
voice, interruption and clip again, and reports leaked mic tracks, permission requests, the longest
time from a mic release to the next clip, dropped late callbacks and failures. `gate-c.test.ts` runs
it on fakes and also checks that nothing but the clip URLs is requested (no relay, no ElevenLabs,
no `WebSocket`).

**Release step, not done by the tests:** run `runGateCTorture` on a physical iPhone and a physical
Pixel and record the result before cutover. Only a device can show whether Android's recogniser takes
the audio focus for itself (which would end the app's own listening), how many permission dialogs
the first use shows, and whether ducking ends after a spoken text.

The ElevenLabs client's worklet (`ELEVENLABS_CLIENT_VERSION`) is served by the app host from its
own origin, never a CDN. This package holds only its path (`libsampleratePath(appBase)` gives the
URL) and its hash (`LIBSAMPLERATE_WORKLET_GIT_BLOB`), not its bytes.

## Calls with Danny

A call goes from the phone to **our call server** (page 25, `docs/proyecto/25-call-token-server.md`)
and nowhere else. The phone never talks to the ElevenLabs agent, and no address in this code
names ElevenLabs.

What the app passes in:

- `createCallTokenSource({ tokenUrl, language, credentials, appCheck })` asks the call server for
  a single-use ticket. `tokenUrl` must be `https://<call server>/v1/call-token`.
- `createRelayCallSession({ tokenSource, tokenUrl, credentials, appCheck, audio, engine })` is the
  `CallSession` the speaking feature takes. `audio` is `coordinator.call`; `tokenUrl` is the same
  address as the token source's (`COQUI_CALL_TOKEN_URL`). A token address on ElevenLabs is refused
  when either is made, and the ticket's socket must be on `tokenUrl`'s host (case and a trailing dot
  do not matter), at `/v1/call/ws`, whatever token source is given.
- `createWebCallAudioEngine({ appBase })` is the engine: the microphone to 20 ms chunks, and
  Danny's chunks to the speaker.
- `coordinator.call.start()` takes the audio for the call (a duplex session, state `call`). It
  gives the microphone stream, `ended` (resolves with `cancelled` or `interrupted` when the
  coordinator ends the call itself, never after the holder's own `stop()`) and `stop()`.

The order of a start, each step checked again before the next:

1. The microphone (`coordinator.call.start()`). A refusal ends the start here.
2. The audio engine. It resolves only when both worklets loaded, the audio context is running
   (`resume()` worked) and the capture worklet said `ready`, all within one 5 second deadline that
   starts before the first module loads. A capture error at any time (`no-resampler`, or the
   node's `processorerror`), a timeout or a refused resume ends the start here, before any ticket
   is asked for; after the start it ends the call. A failed start's cleanup is bounded at 500 ms,
   so the microphone is always released.
3. The microphone must be ready: a track that is `live`, enabled and not muted (track state only,
   never how loud anyone is). A muted one gets `micReadyTimeoutMs` (3 seconds) to unmute; if it
   does not, the start fails with no ticket asked for.
4. The call ticket from the call server.
5. A fresh credential and a fresh App Check token for the auth frame, together within
   `min(10 seconds, the ticket's expiry)`; a stalled provider fails the start and releases
   everything.
6. The call socket opens. Right before the **first frame**, `auth` (which the relay needs within 5
   seconds), the microphone and the audio context are checked again; if either is lost, no `auth`
   is sent and the start fails. Nothing else is sent, and no microphone audio, until `ready`.
7. `ready` arrives: the call is live.

From the moment the `auth` frame is sent, one call-health watch runs, through `ready` and the
live call. An outage begins when every audio track is muted or not live, or the audio context is
not `running`, and ends when neither holds. Each continuous outage has exactly one deadline of 3
seconds from its start, and exactly one `resume()` attempt, made when the context part begins; a
switch between `interrupted` and `suspended`, or between mute and context loss, restarts neither.
If the outage is still on at the deadline, a start that has not had `ready` sends the `end`
frame, closes the socket and fails with `failed` "The call could not connect."; a live call
finishes as `interrupted` with the `end` frame. If the outage ends first, the deadline is
cancelled; a `ready` that arrives during an outage makes the call live and the same deadline
keeps running. The watch's listeners and timers are removed on every exit. Before the `auth`
frame nothing is charged, so a lost audio context fails the start at once.

Any failure frees the engine and the microphone before the start rejects, so no token is asked
for with the microphone refused, and no microphone is left open after a failure.

Every pending step can be cancelled: the run holds an `AbortSignal` that `end()` fires first. It
cancels a microphone request that has not been answered (no permission prompt starts if it had
not, and a stream that opens late is stopped), a stalled worklet load or resume (the context is
closed) and the ticket request (no POST is sent after a hang-up). A `start()` that replaces a
running call announces that call's `ended` at once and can itself be ended while the old call is
still being stopped. If the microphone track ends (it is unplugged, or the system takes it), the coordinator ends the
call's audio as `interrupted`, and a start whose track is gone asks for no ticket. The server's
`ended` frame ends the call at once, without waiting for the
socket to close.

### Socket wire v1

Every frame is a JSON text frame; binary frames are ignored. Audio is PCM16 little-endian,
16 kHz mono, in 20 ms chunks (320 samples), as base64 inside the JSON.

| Direction | Message | Fields |
|---|---|---|
| app to server | `auth` | `credential`, `appCheck` |
| app to server | `audio` | `pcm` (base64) |
| app to server | `user_text` | `text` (at most 500 characters) |
| app to server | `end` | none |
| server to app | `ready` | `maxDurationSeconds` (above 0, at most 3600) |
| server to app | `goodbye` | none |
| server to app | `agent_line`, `heard` | `text` (1 to 2000 characters) |
| server to app | `mode` | `speaking` or `listening` |
| server to app | `show_picture` | `picture` (1 to 200 characters) |
| server to app | `audio` | `pcm` (base64, even byte count, at most 320000 bytes) |
| server to app | `error` | none read; the app shows a fixed text |
| server to app | `ended` | `reason` |

A server frame over 1,048,576 characters, bad JSON, an unknown type or a wrong field type is
ignored. Before `ready`, a socket close or error, `ended`, `error` or 8 seconds without `ready`
fails the start.

### When a call cannot start

| What happened | `CallStartError` |
|---|---|
| Microphone refused | `microphone` |
| Microphone could not open or stayed muted, audio context lost, sign-in stalled, no usable call server answer, any other refusal, socket failure | `failed` |
| Worklet or audio engine did not load | `library` |
| No credential, or the server says sign-in is needed (401 `auth_required` / `auth_invalid`) | `authRequired` |
| 429 `daily_limit_reached` | `dailyLimit` |
| 503 `service_busy` | `serviceBusy` |

Error texts are fixed, whatever token source or server said (a `CallStartError` from a token
source keeps its kind and gets the text for that kind). They never hold a credential, an App Check token, a ticket, a signed
address or the text the server sent.

### Worklets and the host

`assets/call/pcm-capture.worklet.js` (in this package, pinned by `PCM_CAPTURE_WORKLET_GIT_BLOB`;
it posts `{ ready: true }` once it can take audio and `{ error: 'no-resampler' }` if it cannot)
and `libsamplerate.worklet.js` are served by the app host from its own origin, never a CDN.
`pcmCaptureWorkletPath(appBase)` and `libsampleratePath(appBase)` give the URLs and refuse any
other origin. The capture worklet needs the libsamplerate one loaded first when the audio
context does not run at 16 kHz.

### Ending a call

`end()` sends the end frame, closes the socket, frees the microphone and puts the playback
session back within 1 second, even if the engine's stop hangs. Sending the app to the
background ends the call the same way, as `interrupted`. The next lesson clip plays right after.

### Gate D1 (release step, not run by the tests)

It needs Salim's explicit yes and an exact capped amount before it runs. Nothing in this package
or its tests contacts the call server or ElevenLabs.

Prerequisites:

- The call server and the voice pipeline are deployed, each with his yes.
- Firebase App Check is set up for both apps.
- The restricted ElevenLabs key exists, with its credit quota.

Steps: one real call on a physical iPhone and one on a physical Android phone, both on cellular
data with Wi-Fi off (2 calls in all).

Pass when:

- the call connects;
- Danny is heard on the speaker and on Bluetooth, and the learner is heard;
- hanging up turns the microphone indicator off and the next lesson clip plays within 1 second;
- sending the app to the background in the middle of a call ends the call and frees the microphone;
- the server logs show no ticket.

Record the results on the GitHub issue.

## Isolated YouTube player

`CoquiYouTubePlayer` shows a YouTube embed in a native child web view laid over the app's web view.
`createNativeYouTubePlayerBridge()` has the shape `@coqui/feature-video` takes as its isolated
bridge; `isAvailable()` is false on the web.

- **No channel from the page to native code.** The child is made from a fresh configuration (never
  the Capacitor bridge's), with no JavaScript interface, script message handler or web message
  listener. Native writes the host page itself from a constant template (TypeScript never sends
  HTML or script) and learns the player state only by polling `window.coquiYT.snapshot()` every
  250 ms. It sanitises what it reads and emits `stateChange`, `metadata` and `error` on change.
- **Embed URL.** Native never loads the caller's query. It checks the caller's URL (embed host,
  path `/embed/<videoId>`, no port, credentials or fragment) and builds the one it loads from
  trusted settings: `enablejsapi=1`, `controls=1`, `cc_load_policy=1`, `cc_lang_pref` (when set),
  `playsinline=1`, `rel=0`, `origin` and `widget_referrer` (the app origin) and `autoplay=1` (when
  asked, and on every `loadVideo`). The TypeScript bridge also rejects a URL whose query lacks
  exactly one `enablejsapi=1` and one `controls=1`, or whose `origin` or `widget_referrer` repeats
  or differs from the app origin.
- **Load generations and a command queue.** Each load of the host page has a number that native
  writes into the page and that the snapshot repeats; a snapshot of another number is ignored, so a
  late answer from the previous video cannot mark the next one. Until the first snapshot of the
  current number arrives, `play`, `pause`, `seekTo` and `setRate` wait in a native queue (16 at
  most, the oldest dropped; emptied by `loadVideo`) and then run in order. Every command checks the
  page's number before it runs.
- **Process loss.** If the web view's renderer (Android) or web content process (iOS) ends, the
  player reports a main-frame `webResourceError`, stops polling, removes itself from the screen
  and is forgotten, without being navigated; later calls on its id reject `NOT_MOUNTED`.
  `getCurrentTime` always settles once: the page's time, or the last polled time after 1 s or on
  teardown.
- **Main frame.** Android answers any main-frame network load (a form POST skips
  `shouldOverrideUrlLoading`) with an empty 204, so the host page cannot be replaced. Native's own
  data load does not pass through it.
- **Identity.** The host page loads with the https app origin as its base URL
  (`COQUI_YOUTUBE_APP_ORIGIN`), so YouTube sees an https document and Referer and does not answer
  Error 153. `capacitor://`, `file://`, `localhost` (also `localhost.`, any host with a final dot) and IP
  origins are refused.
- **Storage.** iOS uses a non-persistent data store. Android's WebView shares the process cookie
  store with the app's own web view; that is a known limit.
- **Permissions.** Microphone, camera and geolocation are always denied.
- **Navigation.** The main frame never moves after the first load; sub frames may load https only.
  A new window, or a main-frame link, to `youtube.com`, `www.youtube.com`, `m.youtube.com` or
  `youtu.be` opens in the system browser; anything else is dropped. Fullscreen is not offered.
- **`webResourceError`.** `isForMainFrame` is true for the main frame, for the player document
  (`https://<embed host>/embed/...`) and, on Android, for an HTTP status of 400 or more on either.
  Every other subresource error is sent with `isForMainFrame: false` and is not fatal. A web content
  process that ends is a main-frame error.
- **Ready timeout.** If YouTube's player is not ready 15 s after the page loads, the page raises an
  `error` with code -1.
- At most four players; a fifth `mount` rejects `BUSY`. An unknown player id rejects `NOT_MOUNTED`.
  Native checks every argument again and rejects `BAD_ARGUMENT`.

## Typed text files

`createNativeTextFileSaver()` and `createWebTextFileSaver()` save the dictionary export under its
exact file name and MIME type (`es-en.tsv` as `text/tab-separated-values;charset=utf-8`,
`NOTICE.md` as `text/markdown;charset=utf-8`). Only `text/*` and `application/json` with UTF-8 are
accepted, and file names are plain (no path, no leading dot, no control characters, 255 units at
most). Android gives the system picker the MIME essence; iOS writes into Documents like a backup.

## What the app host must wire

- Android: `android:launchMode="singleTop"` on the main activity, so later intents arrive as events.
- Register the nine plugins: `CoquiStorage`, `CoquiCredentials`, `CoquiWebPage`, `CoquiLifecycle`,
  `CoquiBackupFile`, `CoquiSpeech`, `CoquiVoice`, `CoquiAudioSession`, `CoquiYouTubePlayer` (Android `registerPlugin` in
  `MainActivity` if they are not found automatically; iOS add the `CoquiPlatform` SPM product).
- iOS: `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` in `Info.plist`.
  Without them the app is killed at the first permission request.
- Serve `libsamplerate.worklet.js` at `assets/elevenlabs/libsamplerate.worklet.js` under the app's
  web root, byte-identical to the file in
  `coqui/packages/core/coqui_platform/assets/elevenlabs/` (`LIBSAMPLERATE_WORKLET_GIT_BLOB`).
- Serve `assets/call/pcm-capture.worklet.js` at that path under the app's web root, byte-identical
  to the file in this package's `assets/call/` (`PCM_CAPTURE_WORKLET_GIT_BLOB`).
- Call `createNativeYouTubePlayerBridge().destroyAll()` once at start-up, so a reloaded page never
  leaves an overlay behind.
- Give `createNativeYouTubePlayerBridge()` to `@coqui/feature-video` as its `isolatedYouTubeBridge`
  service and `createNativeTextFileSaver()` to `@coqui/feature-profile` as its
  `dictionaryFileSaver` (wiring is the app host's work).
- iOS: `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, so saved backups show in the
  Files app.
- `http://` pages need cleartext traffic allowed on Android and an App Transport Security exception
  on iOS. Without them they fail with `network`.

On a cold start an intent can be given both by `launchIntent()` and as a retained `onNewIntent`
event on iOS, so handle it idempotently.
