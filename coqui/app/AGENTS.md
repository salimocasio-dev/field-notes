# app

The shell: tabs, routes, wiring, web/, android/, ios/.

- Kind: Flutter package.
- Replaces: app.html's tab bar and page switching.
- Orders: 03 (site build; Android and iOS builds) and 26 (the shell). Both are the orchestrator's.
- The runbook is `../AGENTS.md`. Read it first.

## May depend on

- The plan's row: everything.
- Coquí packages: every package in the workspace (`coqui_testing` as a dev dependency only).
- Third party: `go_router` ^18.1.4 (only here), `material_ui` ^1.11.1.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- `coqui_testing` goes under `dev_dependencies` only. Nothing under `lib/` imports it.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. Routing (`go_router`) lives here and nowhere else. The browser is reached by `dart:js_interop` in
  `lib/src/web/browser_web.dart` only, behind a conditional import (`browser_io.dart` in a phone build).

## Public surface

- None. This is the app, not a library.
- `lib/main.dart` starts it: the address switches, read once, and the real platform (`lib/src/real_platform.dart`).
- `lib/src/modules.dart` is the one list of feature modules: the five tabs' own in v=39's order (Biblioteca, Palabras,
  Mapa, Hablar, Yo), then the story and Repaso / the level check, then the YouTube video module (`VideoModule`,
  feature_video), opened by `VideoRoute`. A route opens the first module whose `screenFor` answers it. The map module
  fills no tab: it is there for a place (`PlaceRoute`). Removing YouTube from the app is removing that one line and the
  dependency.
- `lib/src/app.dart`: `CoquiApp` on an `AppPlatform` (`lib/src/platform.dart`: fetch, content base, storage, clip
  player, speech, call, haptics, `AppInfo`, clock, the browser's back, optional `loadCourse` per language, the split content's
  fetch (`fetchSplit`, a path under `content/`), the Town's
  fetch, its optional pack loader and clip player, file picker, book file store, web page fetcher, the phone's voice, the offline dictionary).
  `coquiTheme()` with `NocheColors.ground` background and `SystemUiOverlayStyle` status bars; a ground `ColoredBox`
  around a root `SafeArea` paints behind transparent system bars, including Android 16; `MaterialApp.router` on
  go_router; the first tap anywhere calls `clips.unlock()`. The start is the loading surface until the storage
  (`ProgressStores` on its progress space and the clock, which moves a legacy `coqui.palabras.v1` Spanish record into
  `coqui.es.palabras.v1` and seeds `coqui.shared.v1` without deleting the old key) and the names are read; storage that
  cannot be opened shows the failed surface with "Try again". Then the one shell (below, "The Town and the parts"). The
  parts start the first time an address of theirs shows (a launch on the Town fetches nothing under `historia/`): the
  chosen language's course before their first screen (`loadCourse(code)`; else, for `fr` and `ar`, which have no course
  on the old site, a `TownCourseCatalogAdapter` on that language's Town pack, so they run on its own store; else the
  Spanish `ContentCatalog.load`), the voice test's file, the call session, and the active language's `PalabrasStore`
  and clip player. After a language's course loads, and after a profile import, the course's words in the old `db.extra`
  list are migrated to added words (`PalabrasStore.migrateLegacyExtra`); goals and other text stay. Parts'
  `Services`: `Mulberry32` seeded once from the clock; `reduceMotion` from `MediaQuery.disableAnimations` when the
  app first shows (fixed for the session, as `ScenePictures(still:)` is); `ScenePictures(pairs: course.pairs)` as the
  picture source; storage spaces by name; `progressStores` and `availableCourses`.
- `lib/src/town_host_screen.dart`, `town_runtime.dart`: the Town (below). `lib/src/home_chips.dart`: the two chips over
  it. `lib/src/home_speech.dart`: the Town's recogniser. `lib/src/welcome_once.dart`: the welcome is asked once per
  app. `lib/src/shell_names.dart`: the Town's name on the bar and the French and Arabic languages
  (`assets/shell/names.json`). `lib/src/wording.dart`: the chips' English words and labels. No course-language word is
  written in Dart here.
- `lib/src/shell.dart`: the one shell, `AppShell`: five tabs over one floating `NocheTabBar`. The centre tab is `home`,
  given from outside; the other four and every screen are the modules', on the parts' `Services`, which may be null (not
  loaded, failed, or reloading): then no tab or screen of theirs is made, `cover` shows in their place under the bar (a
  lesson takes the whole screen), and `languages` still opens. A tab is built the first time it is shown and then kept
  (offstage, tickers off, out of focus when not shown: Hablar reads `call.available`, which loads the ElevenLabs
  library, only once it is shown; the tabs are kept and followed by `coqui_ui`'s `NocheFollowDeck`). The parts' tabs and
  screens are keyed by an epoch, so new `services` or `modules` discard their state; home's key never changes. The bar's
  names are `tabs` (`FeatureTab.icon` and `FeatureTab.label` are not used). A lesson screen is over everything, the bar
  hidden. `Directionality` sets the course language's direction on lesson routes (`isLessonRoute`) while the tabs, the
  bar and the other routes stay LTR. Its `PopScope` is the shell's only back handler: away from home the system back is
  `nav.back()`; at home it goes to a screen of home's that takes it, else it leaves the app. Nothing here calls
  `SystemNavigator.pop`. While a Town room fills home (`Services.onTownRoomModeChanged` reported true, passed as
  `AppShell.townInRoom`), home drops the chips and their clearance, the shell hides the bar and drops its clearance, and the phone's back never leaves the app from a room.
- `lib/src/orientation.dart`: the phone stays upright everywhere except a YouTube video (`VideoRoute`), where it may also turn sideways (portrait up, landscape left and right) for feature_video's sideways layout; `RouteOrientation` in the shell applies it on every route change and puts the phone upright again when the video is left; `main.dart` sets upright before the first frame; the web build makes no orientation call (the browser and `web/manifest.json` decide).
- `lib/src/place_gate.dart`: a story opens behind the place gate (`PlaceCodeGate` around the story module in `modules.dart`): on the web its place's scenes download first, with the shell's loading surface (`lib/src/loading.dart`) and the course-load failed surface (Try again) if the download fails; phones load nothing. The gate finds a story's place from the course (`Place.stories`), while `loadSheet` loads the scene's place from `scenePlaces`; `place_scenes_course_test.dart` keeps the two the same.
- `lib/src/navigator.dart`: `ShellNavigator`, the `AppNavigator` (see "Addresses" below).
- `lib/src/content.dart`: the content base, the split content base (`../content/`) and the cache rules. `lib/src/previa.dart`: the preview content (below), the
  fetch the catalog is given. `lib/src/switches.dart`: the address switches.
  `lib/src/scripted_speech.dart`: the recogniser of `?mic=stub:` / `?mic=off`. `lib/src/voice_test_data.dart`: the voice
  test's file read; `modules.dart` builds from it the `VoiceTestContent` of `SpeakingModule(voiceTest:)`, so `#/prueba-voz`
  opens the voice test (no entry to it on a tab: v=39 links it from nowhere).
- `web/index.html` carries `translate="no"`, `<meta name="google" content="notranslate">`, the old app's viewport,
  Noche `theme-color` (`#0C1926`), the Apple web-app tags, the title "Coquí", and `NocheColors.ground` (`#0C1926`) behind
  everything until the first frame. `web/manifest.json` and `web/icons/` are the home-screen app. The Flutter engine
  rewrites the page's `lang` and viewport when it starts. There is no service worker in `web/`; the site build
  (`../tool/build_sitio.sh`) adds a network-only `sw.js` and `sw-register.js` so that Android offers to install the
  app. It caches nothing.
- `android/`: application id `dev.salimocasio.coqui`, display name "Coquí". `RECORD_AUDIO` and `INTERNET`, and the
  `RecognitionService` query, as the speech_to_text README gives them. `android/debug.keystore` is the standard Android
  debug key, not a secret: it is in the repo so every build installs over the last. Not for the store. The gradle files
  are Kotlin (`build.gradle.kts`). A phone build has no page to take a base from, so it reads its base URL from
  `--dart-define=COQUI_APP_BASE` (defaulting to `https://salimocasio-dev.github.io/field-notes/app/`, resolving
  `../historia/`). The manifest launches upright and the app widens it at runtime on a video.
- `ios/`: bundle id `dev.salimocasio.coqui`, display name "Coquí", the microphone and speech-recognition usage lines in
  `Runner/Info.plist`, which allows landscape on iPhone (portrait only on iPad); the app keeps itself upright outside a
  video. Built unsigned, weekly, by CI.
- The app's native code holds the phone voice's handlers: channel `dev.salimocasio.coqui/phone_voice`, `ios/Runner/AppDelegate.swift` (AVSpeechSynthesizer), `android/.../PhoneVoiceChannel.kt` (TextToSpeech), and the manifest's `TTS_SERVICE` query. The protocol is owned by coqui_platform's `channel_synthesizer.dart`; both sides change together.
- Do not run `flutter create` here again. If a platform file must change, change it by hand.

## Addresses

Hash addresses (GitHub Pages has no fallback for path addresses). Reloading an address opens that screen; an address
that names nothing opens the Town, and so does a lesson no module answers when it is opened by its address (a story the
course does not have, a call for a place with none, or a Noche route whose module does not yet have its screen): the
app logs a line and does not crash.

| Screen | Address |
| --- | --- |
| the Town, home (`TabRoute('town')`); `?pack=es`, `fr` or `ar` sets the language once | `#/town` |
| a tab (`library`, `words`, `speak`, `me`); `#/tab/map`, the centre tab's other name, is the Town | `#/tab/<id>` |
| a story / told straight through | `#/cuento/<id>` / `#/cuento/<id>?oir=1` |
| Repaso / practice | `#/repaso` / `#/repaso?practica=1` |
| the level check | `#/nivel` |
| a book | `#/libro/<id>` |
| the call for a place | `#/llamada/<placeId>` |
| the voice test | `#/prueba-voz` |
| the language picker | `#/idiomas` |
| adding a word or a goal (a sheet over Palabras) | `#/agregar` |
| the subscription plans | `#/planes` |
| adding own books/texts | `#/importar` |
| one place on the map | `#/lugar/<placeId>` |
| the Videos page | `#/videos` |
| a YouTube playlist | `#/playlist/<playlistId>` |
| a YouTube video | `#/video/<videoId>` |

go_router's paths are `addressPatterns` in `lib/src/addresses.dart`; every address needs its pattern there, or the address
matches no route.

How the app moves:

- The Town is home, the centre tab. A tab opened from it is a new step in the history; from tab to tab it is switched in
  place (`history.replaceState`). Back from any tab is the Town, and so is the centre tab. At the Town the phone's back
  leaves the app, except on the first run, until the character is made.
- `go(TabRoute('map'))` means home.
- Repaso is opened from Palabras and the Videos page from Biblioteca: neither has an item on the bar.
- A lesson opened from home or a tab is a new step in the history; one opened from a lesson (Next story) takes its
  place.
- `back()` (a lesson's X, Android's system back) returns to what opened the lesson, kept while he moves from story to
  story (juego.js `origen`). On the web it is the browser's own `history.back()`, so the browser's back and the X do the
  same thing and the history is as it was before the lesson. A lesson whose address was opened as it is (a reload)
  returns to the Town.
- A place (`#/lugar/<id>`) and the Videos page (`#/videos`) are steps above what opened them, and a screen opened from
  one (a story, a call, a video) is a step above it: `back()` from that screen returns to the place or the Videos page,
  and `back()` again to what opened that (`isHub` in `navigator.dart`). A playlist (`#/playlist/<id>`) opened from the
  Videos page is a step above it, and a video opened from the playlist a step above that: back steps Video -> Playlist ->
  Videos -> the tab. A playlist opened by its address goes back to the Videos page then home, in place; a video with a
  playlist opened by its address goes back to that playlist, the Videos page, then home, in place.
- `go(TabRoute(...))` from a lesson (a story's Map, Repaso's way back to Palabras, the level check's "To the map")
  leaves it for that tab, or for the Town. Leaving for the Town steps back past the tab under the lesson; leaving a
  lesson the Town opened for a tab puts the tab on top of the Town.
- The add-word sheet (`#/agregar`, Repaso's way to add a word) is over Palabras wherever it was opened from: Palabras stays on screen behind it, the bar hidden, and `back()` (its close, its scrim, the phone's back) and the browser's own back return to Palabras (`keepsTabBehind` in `shell.dart`; `AddWordRoute` in `navigator.dart`'s `_arrive`).

Repaso (order 27): `ReviewModule(imageUrl: bookImageUrl)` gets the book pictures' address, as Biblioteca does. The phone's own voice (`AppPlatform.phoneVoice`, `createPhoneVoice()` in the real app) is made once and is both `Services.phoneVoice` and `ReviewModule`'s `speakText`, `stopSpeaking` and `canSpeakText`, so Words and Repaso share one voice and one text is said at a time; with no voice all are null. The pictures
of a whole session for readers:

```
flutter test tool/repaso_shots_test.dart --dart-define=OUT=<dir>   # 390 x 844 at ratio 2: NNN-<moment>.png and index.json
```

It plays sessions until every game has been answered once right and once wrong, with at least two words missed in the
first, a returned item, a Parejas slip, Dilo's listening and not-heard tries, and the end screens (top and bottom of the
list). It fails the run if any picture has an `ErrorWidget` or a picture that failed to draw (coqui_scenes' own red box),
if a game's layout moved between the moment it was asked and a later one, if an end screen leaves out a scored word, or if
a "Touch the word you heard" item is asked with a tile that has no speaker (every word has a clip of itself said alone).

## The Town and the parts

- Every address is one go_router page with one key, so one screen for the app's whole life: one `AppShell`, with the
  welcome over all of it, the bar too. The shell is the only one; the Town is what its centre tab shows.
- The Town is built the first time its tab shows and then kept, through every language change. Off the stage its tickers
  are stopped, it is out of focus and its clips stop. When it comes back on, the parts' clips stop.
- The parts are the other four tabs and every screen. While their course loads, and when it cannot be loaded, their
  place shows the shell's loading surface (`lib/src/loading.dart`) or one line, "Coquí could not load. Check your
  connection.", with "Try again" and "Back to Town", above the bar. The Town and the languages sheet need no part.
- The languages sheet, the welcome and the chips run on `Services` made from storage alone (the chosen language's store,
  a catalog that holds only the language, no sound, no call), so they work before a course is loaded, with no network
  and after a failed load.
- A sheet is on the root navigator, over the shell: when the address changes to the Town, any sheet still open is
  closed after the frame (the browser's back would leave it over the Town). No other change of address closes one, and
  a page's route is never popped.
- One language for the whole app: `stores.currentLanguageCode` is the only record of it. The Town shows that language's
  pack (`es`, `fr`, `ar`; Spanish for any other, writing nothing) and reloads when it changes. The languages sheet writes
  it and nothing else; `?pack=` writes it once, and the address is then `/town` again. A change shows at once on the bar
  and the chips; parts already started reload behind, and a screen of theirs on show goes home at once. Parts never
  started are not loaded for it.
- The welcome is asked once per app: `bienvenida` is kept per language, and a language loaded after one whose welcome
  is finished takes the setting (`welcome_once.dart`). A first start is the welcome over the Town, then the character
  creator, then the room.
- The bar is Biblioteca, Palabras, the Town, Hablar and Yo, in that order, always left to right, named in the chosen
  language. It shows on every tab and on a place, and is hidden on a lesson. `NocheTabBar` caps its own names' text size
  to fit the bar, in every language; the shell adds no cap.
- Over the Town, in every phase (loading, failed, ready): the language pill (its English name and the level; it opens
  the languages sheet) and, with a streak, the streak pill. The Town is told what the chips and the bar cover through its
  `MediaQuery` padding.
- The names are data, `assets/shell/names.json`, by language code: `town`, and for `fr` and `ar` `language`, an exact copy
  of `language` in `content/town/<code>/manifest.json` (a test fails if they differ, so change both). Spanish is
  `Language.spanish`. They are read once with the storage and never from a loaded pack, so nothing changes when a pack
  arrives. The start never fails for the file: what it does not give is Spanish, and the Town goes by the map tab's name.
- The Town stays alive behind a tab, so its `Services.speech` is `HomeSpeech`: leaving the Town, or tearing its runtime
  down, cancels the turn under way and ends it as `aborted` at once, whatever the recogniser gives later; a listen asked
  while the Town is away never opens the microphone.
- The Town's recordings are under its pack's own folder, `content/town/<pack>/` (`townClipBaseOf` in `content.dart`,
  `AppPlatform.townClipPlayer`), and its player's clip ids are scoped `town-<pack>::`: on the web every player shares
  one cache of sounds by clip id.

## Address switches

Before the `#`, read once at the start, never kept: `?perf=1` (the map's bake and frame times and a story's scene bake in
corner chips: `MapModule(showPerf:)`, `StoryModule(showPerf:)`), `?callstub=1` with `stub=` and `clock=` (the call is
coqui_platform's `CallStub`), `?mic=stub:<r1>|<r2>|...` and `?mic=off` (the scripted recogniser,
docs/hablar/01-decisiones.md, "Machine tests"), and `?txt=con|tras|no` (juego.js's TXT: when a story's words show, as the
line is spoken, right after it, never; anything else is `con`; `StoryModule(txt:)`).

## The cache rules (the old pages')

`audio/ready.json`, `audio/marcas.json`, `datos/*.json` and `cuentos/*.json`: `cache: "no-store"`. `libros/*.json` and the
books' pictures: `?v=39`. Clips: `audio/<id>.mp3?v=<ready.json's v>` (the catalog's url, from the content base).

## Preview content (previa)

Stories of places 4 to 10 that are not on the old site yet, bundled here so that a published build plays them, silent,
before they are recorded (`../AGENTS.md`, "Preview content (previa)", has the whole rule).

- `assets/previa/curso.json` (the overlay: each place id's preview stories in order, each story's `t` and `min`, nothing
  else) and `assets/previa/cuentos/<id>.json` (the generators' story files, byte for byte), listed in `pubspec.yaml`.
  Made only by `python3 coqui/tool/make_previa.py --places <ids>` from the repo root; `--check` says whether they are
  current. The committed overlay is empty until a place's four scenes are ported.
- `lib/src/previa.dart` wraps the platform's fetch (`AppPlatform.previa`: the root bundle in the app, none in the tests
  unless a test gives one): `datos/curso.json` gains each overlay story the site's file does not list, and such a story's
  file is the bundled one. The site wins for every story it lists. No overlay: every file is the site's, byte for byte.
  The catalog's split fetch (`previaFetches`) never asks `content/` for a preview story: it is not there, so the catalog
  falls back to the bundled file.
- `modules.dart`'s `storyScenes`: a scene id `sceneRegistry` does not have opens feature_story's "This story is not in the
  new app yet." screen, as an unconverted scene does (it was an empty frame and a reported `ArgumentError`).
- Nothing goes under `historia/cuentos/`: `git status --porcelain historia/` is empty before every commit.
- `test/previa_test.dart`: the merge, the fetch, no overlay is today, and a preview story played by its address to its end.

## The offline dictionary

- `lib/src/dictionary.dart`: the offline Spanish dictionary, `assets/dictionary/es-en.tsv`, read once with the root bundle through `OfflineDictionary.load`; the shell starts loading it after the first frame and passes it as `Services.dictionary` to the parts, the shell's own screens and the Town. No network call or language model on a lookup.

## Run and test it alone

```
cd coqui/app
flutter test
flutter run -d chrome
flutter build web --no-web-resources-cdn
```

The tests run the real modules, the real `PalabrasStore`, the real `ContentCatalog` on the files of `historia/` read
from disk and the real `ScenePictures`; fakes only for sound, speech, the call, the clock, haptics, `AppInfo`, the import
file picker, the book file store and the web page fetcher (`test/support/harness.dart`).

Gate A's pictures (a tool, not a test; it is not run by `flutter test`): `tool/gate_a_frames_test.dart` plays stories 1 to 3
(El frente), each right and wrong, by touches in the real app on a 390 x 844 screen at ratio 2, and saves what is seen.
`STORIES` plays other stories instead (order 30b: `--dart-define=STORIES=el-jugo,que-calor`, El balcón's), each right and wrong:

```
flutter test tool/gate_a_frames_test.dart --dart-define=OUT=<dir>   # [--dart-define=ONLY=la-lluvia-right,...] [--dart-define=TXT=con|tras|no] [--dart-define=STORIES=el-jugo,que-calor]
flutter test tool/gate_a_sheets_test.dart --dart-define=OUT=<dir>   # the contact sheets again, from the pictures on disk
```

It writes `<dir>/<story>-<plan>/NN-<kind>.png`, `index.json` and `sheet-NN.png` (4 pictures a sheet), and `<dir>/summary.json`.
`--dart-define=ASKW=yes` also writes the story's W and frame number at each ask picture into `index.json` (`askW`, `askF`),
for a scene's test of its asks against its JS preview (coqui_scenes' `tool/estufa_asks_ref.mjs --plays`, order 38b). An
option no thing is named for is touched on the thing the step's `alias` lets stand for it (h-estufa's olla_fria: olla0).
`--dart-define=LIMIT_S=<n>` gives each play n seconds of story time to reach its end screen (300 by default): La nevera's
no-hay-leche played by the wrong learner ends at 302 s (order 39b: play it with LIMIT_S=600).
`TXT` (default `con`) starts the app as the address `?txt=` does (`AppSwitches.fromQuery({'txt': ...})`): when the story's words
show, as the line is spoken, right after it, or never. With `no` nothing of the story's words is on the screen (the speech
bubble's mic and tick, the end title and the buttons still are, as in the old page). The tool still finds its way: it reads the
runner and the clip player, not the screen. In `index.json` each picture's `caption` and `bubble` are what the runner shows
(empty with `no`); `said` is the text of the last line the story began to speak, whether it shows or not; `txt` names the setting.

The build the live site gets, and the browser checks of it:

```
COQUI_BUILD=$(cat ../BUILD) bash ../tool/build_sitio.sh <dir>
node ../tool/check_app.mjs <dir> --out=<shots dir>   # serves <dir> at /field-notes/app/ and the repo's historia/ beside it
node ../tool/check_sitio.mjs <dir>                   # the same serving: the app reads historia/, Yo shows "build <BUILD>"
```

## Lines that apply

Quoted exactly from the pages. Where this file and a page differ, the page wins.

From 03-requirements, "The app structure":

- "You made the whole app the map and game., when the map is just one part and it's how you interact with the lessons. The rest of the app should still exist."
- UI vision: a simple welcome explaining how it works; A1→A2 as a classic Super Mario Bros. 3 style world map (16-bit, seen at an angle, roads, numbered stops, landmarks; places match what is learned), worked through daily; a profile showing where he is; a simple streak; a way to add words or state a goal ("I want to be able to speak to my 1-year-old son around the house") and get extra material; course adjusted to time commitment.

From 09-ui-plan, "What the doc says, in short":

- Home is the 16-bit course map, in the centre tab of a persistent bottom tab bar (3 to 5 tabs). Map = home; flashcards/review; library/reading; stats/profile; optional community.
- Lessons go full screen; the tab bar hides and comes back on exit. Learning screens are calm (white, off-white or dark grey); colour only for meaning (green right, red/orange wrong, blue/purple system and active tab).
- Each tab keeps its state (scroll, place in a deck).

From 03-requirements, "His instructions to the build chat (Nov 13)":

- "Why are the captions English. Everything should be in spanish." (The code was all Spanish; most likely his phone translated the page. Pages are now marked do-not-translate.) Then: "It's good. Continue". So: nothing on screen in a lesson may turn into English, by any route.
