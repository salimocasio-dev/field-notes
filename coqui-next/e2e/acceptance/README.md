# Coquí acceptance

Run from `coqui-next` with the workspace's pinned Node and pnpm tooling. The
regular workspace test command runs the dependency-free acceptance package
automatically. It can use installed Chrome, the local Playwright Chromium
binary, or an executable selected by `COQUI_QA_CHROME`.

```sh
pnpm install --frozen-lockfile
pnpm --filter @coqui/acceptance typecheck
pnpm --filter @coqui/acceptance test
pnpm --filter @coqui/acceptance test:strict
```

## Production browser journey

A fresh headless Chromium context at 390 × 844 CSS px taps through the three
welcome steps, chooses a daily goal and a character, opens the Family House
front and its six-room picker, and closes and reloads the app. The test
checks the saved room and character and the persisted goal and welcome state.
A second cold launch starts with a synthetic Flutter-era
`coqui.palabras.v1` browser key and checks the byte-for-byte Spanish copy,
shared minutes and streak, visible word, and goal before and after reload.

The journey uses the actual tabs, dialogs, and feature controls. It switches
Words skills and adds a word, enters Review through the due card, opens
Library's import choices and Video's link form, confirms Speaking's starter
gate and return to Town, opens Check from Profile and answers a shipped reading
question, then selects Arabic through Profile and reloads. Video checks local
input validation. Listening, speaking recognition, remote video playback and
calls are outside this browser journey.

The server binds to loopback and serves an isolated production Vite output with
calls and optional packs disabled. Before the first page, the browser context
blocks service workers and external HTTP requests and WebSockets. Unexpected
resource failures, console errors, exceptions, and crashes fail the suite.
Spanish's two 404 probes for dialect audio overrides are expected. The suite
requires the shipped default audio indexes to load.

The mobile-sized audit reads browser accessibility roles and names and measures
enabled rendered control boxes, including scrollable controls. It measures CSS
px, with 48 px required on both axes. The browser observes the tab indicator's
completed CSS transform transition in normal mode and its immediate position
with zero duration and no animation under reduced motion. The test also
checks Arabic tab labels and Words direction, the fixed tab order, and the
application root's attribute and computed direction after selection and reload.

The baseline lists measured small targets by screen, role, accessible name,
and dimensions. The regular run prints each occurrence and fails on a new,
additional or smaller target. The regular run reports the known Arabic root
direction defect if it occurs.

The production CSP allows images from `https://i.ytimg.com` and frames from
`https://www.youtube-nocookie.com`. The browser test serves a local SVG for
matching YouTube thumbnail image requests (`/vi/<video-id>/mqdefault.jpg`) and
blocks other external requests. If the browser reports the old CSP violation for
either of two known thumbnail URLs on Library or Video, the regular run logs it
as a known defect. Strict mode fails on those violations, the Arabic root defect
and every undersized target.

## Private staged starter

Run one of these after arranging the private assets through the
[asset pipeline](../../tools/asset-pipeline/README.md). Keep the assets and
output directories outside the checkout.

```sh
COQUI_STARTER_PACK_DIR="$M16_STAGE" pnpm --filter @coqui/acceptance test:starter
COQUI_ACCEPTANCE_DIST="$STARTER_DIST" pnpm --filter @coqui/acceptance test:starter
```

The first command builds the real app with the pipeline's staged files. The
second serves an already assembled production tree unchanged. In both modes
Chromium starts offline from the welcome, renders the Family House front with
local GLB requests, opens the real room picker, and reloads the saved Town.
A graph traversal in the browser reads the shipped doorway links and reaches
all six room records. It does not advance the learner through the quest or
claim WebView, audible playback, or microphone coverage.

The M16 stage verification covered 775 files, 75 starter models, six rooms
and 654 recorded clips. The full M36 `assemble` attempt failed when the
licence inventory rejected the generated document import worker. See the
[asset pipeline request](../../../coqui/requests/1609-next-e2e-needs-next-asset-pipeline-document-worker-inventory.md).
The regular browser run builds with the shipped Check recordings, which are
absent from the M16 starter stage.

The M16 browser run reached the front room, reloaded the saved character,
loaded 13 GLBs and reached all six room records in the graph. It failed the
network check because `models/body_child.glb` was missing. See the
[Town stage request](../../../coqui/requests/1609-next-e2e-needs-next-town-stage-character-model-mapping.md).
It also printed 404s for `packs/optional-media.json`, `notices/software.md`
and `notices/native-software.md`. Those files belong to full assembly, so
these three 404s describe the preliminary M16 stage. Checks against a full
release tree require a successful assembly.

## Storage and backup parity

The regular suite loads the checked-in Flutter `progress_backup` fixture from
`tools/parity`. The TypeScript production backup restores and exports every
key and book body, reopens the language records, and checks the shared record
and the Town save. A one-shot failure on the second book verifies rollback of
the earlier records and bodies before a successful retry. A malformed Town
record verifies refusal before any writes.

The live check runs a single targeted Flutter test. Prepare the pinned Flutter
workspace once with `flutter pub get` from `coqui/`, then run this from
`coqui-next`.

```sh
pnpm --filter @coqui/acceptance test:roundtrip
```

Flutter's production `AppProgressBackup` exports synthetic Spanish and Arabic
progress, shared history, a Town save, a shelf and two UTF-8 book bodies.
The TypeScript production backup restores the Flutter file and makes a fresh
export. A new Flutter instance restores that export and compares all five
records and both bodies exactly against the source. It then opens the
restored language stores for word, streak, minutes and active-language checks.
The two transfer files live in an automatically cleaned temporary directory.
The normal CI test command uses the captured fixture and needs no Flutter SDK.

## Native hosts

```sh
pnpm --filter @coqui/acceptance test:native ios
ANDROID_HOME="$ANDROID_SDK" pnpm --filter @coqui/acceptance test:native android
```

The scripts copy the committed native hosts to temporary space, build and sync
the production web bundle, and clean the copies afterward. iOS needs Xcode
with the simulator SDK and builds the generic iOS Simulator target with
signing disabled. Android needs JDK 21 or newer and Android SDK 36. It builds
the debug APK and an unsigned smoke variant copied from the release build
type, then requires a nonempty R8 mapping. Its final dry-run verifies that
production `assembleRelease` refuses missing signing configuration. These
are local build checks. The static suite independently compares the app and
bundle IDs to Flutter, the Android signing guard and debug key, the R8
configuration in Capacitor, the iOS deployment target and project, and the audio permissions.

## Physical Gate C and M40 sign-off

Run on a physical iPhone and a physical Android phone (Pixel for the release
gate). Use the release candidate's verified staged assets and a recorded
course clip that is present in the synced bundle. Calls and optional media
stay off. A developer build exposes the Gate C hook in the WebView inspector.

1. From `apps/coqui`, build with
   `NODE_ENV=development COQUI_STARTER_PACK_DIR="$RELEASE_STAGE" pnpm run build`.
   Verify that the chosen clip is in `dist/` and `pnpm run cap:sync`.
2. Run the development build on the intended device. Connect Safari Web
   Inspector on iPhone or Chrome's Android WebView inspector on Pixel. Start
   with microphone and speech permissions in their first-run state. Use
   airplane mode with Wi-Fi off and an installed offline voice.
3. On each device run `await coquiGateC('ahora_tu', 'es-US')` or substitute a
   verified packaged recording. Allow the real prompts. Keep the app in
   front through all 20 cycles. Listen for the opening clip, the clips after
   recognition and capture, offline speech, and resumed audio following the
   interruption.
4. Save the complete JSON result and actual permission dialog count. Require
   20 completed cycles, zero leaked microphone tracks, at most one permission
   request, maximum recovery of 1,000 ms or less, and an empty failures array.
   Observe the system mic indicator turning off and verify audible output
   comes back after interruptions. Record dropped stale callbacks as reported.
5. Separately install the intended native builds, including the actual
   R8-minified Android candidate. Begin the starter flow in airplane mode
   with fresh app data, verify packaged media and Town, then cold-relaunch and
   confirm progress persists. On an authorized upgrade test installation, use
   synthetic Flutter progress and verify the native update preserves it.
   Cover Arabic layout, platform touch sizes and reduced motion on each
   WebView, and record the feature routes exercised.

Attach the exact commit and build IDs, device models and OS/WebView versions,
network and permission states, staged asset receipt, per-device observations,
Gate C reports and failed steps with reproduction instructions. Record manual
sign-off separately for each device. A production build must omit the
development hook. The current work includes no device runs, production signing
or release approval.
