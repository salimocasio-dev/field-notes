# @coqui/app

The app: a Vite and React shell, and the Capacitor hosts for Android and iOS. It starts the
services, shows the Town behind the tab bar, and loads the eight feature parts. It has no features
of its own.

## Layout

| Path | What is there |
|---|---|
| `src/start/` | The composition root (`start.ts`), the run that restarts (`controller.ts`), the Town save engine (ported from the Flutter `AppTownEngine`), the storage spaces, the check content, calls, what comes from the phone or browser (`platform-host.ts`) |
| `src/nav/` | The hash addresses, the same as the Flutter app's (and `/examen/<stage>`), and the rules for going back |
| `src/shell/` | The tab bar, loading, failure and "not in this build" screens, and the welcome |
| `src/modules/` | The seam the feature packages plug into, and `parts/`: one file per feature |
| `src/media/` | The optional media packs: the pins, the archive reader, the store and the manager |
| `vite/` | The content security policy, the content files, the audio worklets |
| `android/`, `ios/` | The hosts |
| `tool/prepare-native.mjs` | What a fresh checkout needs before `cap sync` |

## Commands

From this folder, after `pnpm install --frozen-lockfile` in `coqui-next/`:

```sh
pnpm run dev        # the dev server
pnpm run test
pnpm run typecheck
pnpm run build      # into dist/
pnpm run preview    # serves dist/
```

The scripts pass `--configLoader runner`: the Vite config imports `@coqui/platform`, which the
default loader cannot read.

## The module seam

`src/modules/registry.ts` holds `APP_MODULES`, in this order: library, words, speak, me, check,
review, town, video. A part is:

```ts
{ id, owns(route: ShellRoute), load(context: { run, host, navigator }): Promise<{ Screen }>, chrome? }
```

`ShellRoute` is the app's routes and the stage exam's (`/examen/a1` … `/examen/c2`). `owns` is a
static switch over every route type, with no default, so a new route type stops the build until each
part says whether it owns it. Town and Me are imported at once; the other six load with a dynamic
`import()` inside `load`. `Screen` gets the route and takes its services from `CoquiProvider`. Two
parts that own one address stop the app at start. A part that fails to load or throws shows "Try
again" and "Back to Town" in its own place; the shell stays. The voice test's address shows the
"missing part" screen when `historia/datos/prueba-voz.json` cannot be read.

The Town is the home screen and the centre tab. The welcome (`WelcomeGate`) is asked once per app.

## Content and the starter pack

A build copies the text the content loaders read (`content/`, `historia/` JSON, the shell names, the
dictionary and its notice, the level check's and the stage exam's JSON). With no starter pack it also
copies the level check's 14 recordings from `content/check/es/audio/`, and the course recordings under
`historia/audio/` (the top-level mp3s, about 41 MB). With a starter pack it copies
no audio: the recordings are used only if the pack holds them, and a define (`__COQUI_CHECK_AUDIO__`)
lists the ones the build really holds, as repository paths with the empty files left out. A clip
counts as recorded only when its manifest says so and its own file is in that list, for the level
check, its sound test and the A1 exam alike. The level check is given only when every paper of it can
be sat (every clip it names is recorded, and the sound test too); otherwise there is none, and the
check part shows its "not ready" page. An exam clip whose file is missing is not recorded, so the
exam shows "not ready" too.

`COQUI_STARTER_PACK_DIR=<folder> pnpm run build` also merges the folder the asset pipeline's
`stage` command makes into `dist/`, without replacing a file of the build. The build fails when the
variable is set and the folder is missing. The app reads `models/<id>.glb` from it. Without models
the Town draws plain shapes. When the pack carries `notices/README.md`, About > Licences also shows
the pipeline's notices (`README.md`, `software.md`, `native-software.md`) with the licence texts they
link to; a file that cannot be read is left out with a console warning.

Today `stage` lays text out as `town/…` and `dictionary/…`, while the loaders read `content/town/…`
and `coqui/app/assets/dictionary/…`. The starter-pack story (M36) has to settle that.

## Build settings

Settings are environment variables of the build, never `VITE_*` ones, so that the page cannot read
them from the environment.

| Setting | Meaning |
|---|---|
| `COQUI_STARTER_PACK_DIR` | The asset pipeline's staged folder (above) |
| `COQUI_CALL_TOKEN_URL` | The call server's token address (below). Unset: no calls |
| `COQUI_OPTIONAL_MEDIA` | `self` offers the optional packs from the app's own origin (below). Unset: none |
| `COQUI_BUILD` | The build label shown in the app |

## Calls

Calls are on only when both are true: the build names `COQUI_CALL_TOKEN_URL`, and the host can give
the learner's credential and a Firebase App Check token. Otherwise the call session is the one that
says "not available", `appInfo.callsAllowed` is false and the plan is `course`; with calls on the
plan is `courseAndCalls`. `entitlements.ts` is the only place the plan is decided.

`COQUI_CALL_TOKEN_URL` is checked as strictly as the app checks it (https, `…/v1/call-token`, no
query, no sign-in part): a wrong value fails the build. When it is set, the built page's policy gets
exactly that origin and its `wss:` twin in `connect-src` (the dev server's policy too), and the build
emits the call's capture worklet `assets/call/pcm-capture.worklet.js`, checked against the git blob
the platform package expects. When it is unset the built policy is `index.html`'s, byte for byte, and
the worklet is not emitted.

The real host has no App Check client yet (request `1608-next-app-needs-next-workspace`), so calls
stay off in a real build until it has.

## Optional media

Two packs, `town_extended` (3D models) and `town_audio` (recorded lines), installed from the app's
own origin at `packs/<filename>` when the build sets `COQUI_OPTIONAL_MEDIA=self`. The pins (size,
SHA-256 and every file) come from the build's `packs/optional-media.json`. An install checks the
archive's size and SHA-256 before it unpacks, requires exactly the pinned files with their size and
hash, and then replaces the stored pack in one IndexedDB transaction; any failure leaves the previous
install usable. A stored pack is checked against the current pins when it is opened. Installed files
are served as blob URLs, else the build's own file. Without `DecompressionStream` or `crypto.subtle`
no install is offered. A pack never changes the plan.

## Native builds

Capacitor is the workspace's pin, 8.6.3 (story #1593 names 8.7.1; the pin decides).

```sh
pnpm run build
pnpm run cap:sync   # prepare-native.mjs, then cap sync
```

`prepare-native.mjs` unpacks the Gradle wrapper from the pinned `@capacitor/cli`. The wrapper is not
committed, as in the Flutter host. Capacitor finds its plugins through this app's own
`@coqui/platform` dependency (`pnpm exec cap ls` lists it for both hosts).

The application id and bundle id are the Flutter app's, `dev.salimocasio.coqui`, so that an update
keeps the learner's progress.

### Android

```sh
cd android
./gradlew assembleDebug
./gradlew assembleRelease   # minified; needs the release key
```

Needs JDK 21 or newer and the Android SDK 36 (`ANDROID_HOME`). The release key comes from
`android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) or
`COQUI_ANDROID_STORE_FILE`, `_STORE_PASSWORD`, `_KEY_ALIAS`, `_KEY_PASSWORD`. Without them a release
build fails. A debug build is signed with the Flutter host's committed debug key, so it installs over
a Flutter debug build.

Permissions: `INTERNET`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`.

Back is asked of the page first (`window.coquiNativeBack`); at the Town it does what Android does.

### iOS

Open `ios/App/App.xcodeproj`. Swift Package Manager only, iOS 15. No signing team is committed: pick
yours for a device. A simulator build needs its usual "Sign to Run Locally", or the keychain refuses
secrets.

### Plain `http://`

Both hosts allow cleartext traffic for one feature: a learner may import a page whose address is
`http://`, which the native page fetcher reads with its own address checks. The WebView stays on the
app's own files, and the page's Content-Security-Policy allows no other origin.

## Gate C on a phone

Not run on any device yet. It needs a physical iPhone and a physical Pixel.

1. `NODE_ENV=development pnpm run build`. Only a development build has the hook.
2. The clip steps need audio. A build without a starter pack already holds it; this step is needed only for a starter-pack build: `mkdir -p dist/historia/audio && cp -R ../../../historia/audio/. dist/historia/audio/`
3. `pnpm run cap:sync`, then run the debug build on the phone from Xcode or `./gradlew installDebug`.
4. Attach Safari's Web Inspector (iPhone) or `chrome://inspect` (Pixel) and run, in the console:
   `await coquiGateC('ahora_tu')`, or another clip id of the course.
5. Allow the microphone and speech prompts, and keep the app in front.
6. Record the printed report, how many permission dialogs showed, and whether other audio came back
   after the spoken text.

Then build again with plain `pnpm run build` before any release.

## Not here yet

- The airplane-mode run on phones and the paid Gate D1 call checks have not been run. They belong to
  M38 and M40.
- Audio files and 3D models for a real build (the starter pack, M36).
- Billing, and anything that takes what another app shares (no share inbox, page scanner or document
  worker is wired).
- Calls in a real build: the App Check client (see Calls).
- Video playback in a browser: thumbnails load from `https://i.ytimg.com` (`img-src`), but the player
  frame is still blocked by `frame-src 'none'` (request `1608-next-app-needs-orchestrator-video-page-policy`).
- The Town does not pause in place when the app goes to the background (request
  `1608-next-app-needs-next-feature-town`).
- The stage exam's audio manifest (`stage_exam_a1_form1_audio_manifest.json`) does not exist, so the
  exam stays unavailable.
- A service worker.
- Carrying the Flutter app's course words in `db.extra` over to added words.
- The app icon is the Flutter host's, which is still Flutter's placeholder.
