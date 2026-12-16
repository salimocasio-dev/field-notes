# @coqui/app

The app: a Vite and React shell, and the Capacitor hosts for Android and iOS. It starts the
services, shows the Town behind the tab bar, and loads the feature parts. It has no features of its
own.

## Layout

| Path | What is there |
|---|---|
| `src/start/` | The composition root (`start.ts`), the run that restarts (`controller.ts`), the Town save engine (ported from the Flutter `AppTownEngine`), what comes from the phone or browser (`platform-host.ts`) |
| `src/nav/` | The hash addresses, the same as the Flutter app's, and the rules for going back |
| `src/shell/` | The tab bar, the Town home, loading, failure and "not in this build" screens |
| `src/modules/` | The seam the feature packages plug into |
| `vite/` | The dev server's content security policy, the content files, the audio worklet |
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

`src/modules/registry.ts` holds `APP_MODULES`, empty today. A part is:

```ts
{ id, owns(route), load(): Promise<{ Screen }>, chrome?: 'tabBar' | 'full' }
```

`load` should be a dynamic `import()`. `Screen` gets the route and takes its services from
`CoquiProvider`. Two parts that own one address stop the app at start. A part that fails to load or
throws shows "Try again" and "Back to Town" in its own place; the shell stays.

## Content and the starter pack

A build copies the text the content loaders read (`content/`, `historia/` JSON, the shell names and
the dictionary). It copies no audio and no models.

`COQUI_STARTER_PACK_DIR=<folder> pnpm run build` also merges the folder the asset pipeline's
`stage` command makes into `dist/`, without replacing a file of the build. The build fails when the
variable is set and the folder is missing. The app reads `models/<id>.glb` from it. Without models
the Town draws plain shapes.

Today `stage` lays text out as `town/…` and `dictionary/…`, while the loaders read `content/town/…`
and `coqui/app/assets/dictionary/…`. The starter-pack story (M36) has to settle that.

## Native builds

Capacitor is the workspace's pin, 8.6.3 (story #1593 names 8.7.1; the pin decides).

```sh
pnpm run build
pnpm run cap:sync   # prepare-native.mjs, then cap sync
```

`prepare-native.mjs` links `@coqui/platform` into this folder's `node_modules`, so that Capacitor
finds its eight plugins (see `coqui/requests/1593-next-app-needs-next-workspace-app-dependencies.md`),
and unpacks the Gradle wrapper from the pinned `@capacitor/cli`. The wrapper is not committed, as in
the Flutter host.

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
2. The clip steps need audio: `mkdir -p dist/historia/audio && cp -R ../../../historia/audio/. dist/historia/audio/`
3. `pnpm run cap:sync`, then run the debug build on the phone from Xcode or `./gradlew installDebug`.
4. Attach Safari's Web Inspector (iPhone) or `chrome://inspect` (Pixel) and run, in the console:
   `await coquiGateC('ahora_tu')`, or another clip id of the course.
5. Allow the microphone and speech prompts, and keep the app in front.
6. Record the printed report, how many permission dialogs showed, and whether other audio came back
   after the spoken text.

Then build again with plain `pnpm run build` before any release.

## Not here yet

- The feature parts (Biblioteca, Palabras, Hablar, Yo and the lessons).
- Audio files and 3D models (the starter pack).
- Calls, billing, and anything that takes what another app shares.
- A service worker.
- Carrying the Flutter app's course words in `db.extra` over to added words.
- The app icon is the Flutter host's, which is still Flutter's placeholder.
