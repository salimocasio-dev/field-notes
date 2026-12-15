// The app in a widget test: the real modules, the real progress store, the real catalog reading the real files under
// historia/ from disk, the real scene pictures; fakes only where a phone is needed (sound, speech, the call, the clock,
// haptics, the build facts, the import file picker, the book file store and the web page fetcher).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/src/app.dart';
import 'package:app/src/content.dart';
import 'package:app/src/entitlements.dart';
import 'package:app/src/home_chips.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/switches.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'listable_stores.dart';

/// The repository's root (the tests run in coqui/app).
final String repoRoot = Directory.current.parent.parent.path;

/// A file of the repository, as text.
String repoFile(String path) => File('$repoRoot/$path').readAsStringSync();

/// The progress the old app keeps under `coqui.palabras.v1`: a seed of `coqui/ref/pantallas/seeds/` (as one line).
String seed(String name) =>
    repoFile('coqui/ref/pantallas/seeds/$name.json').replaceAll('\n', '');

/// The time the seeds were made for: 2026-11-19 16:00 UTC (`window.__PAL_NOW` of coqui/ref/pantallas/README.md).
const int seedNow = 1795104000000;

/// The progress store's key, where the old app left it.
const String progressKey = 'coqui.palabras.v1';

/// A clip player whose lines take as long as their marks say, on the test's time.
class TimedClips extends FakeClipPlayer {
  TimedClips(ClipInfo? Function(String id) lookup)
    : super(
        lengthOf: (id) {
          final c = lookup(id);
          return c == null ? null : c.endMs - c.startMs;
        },
      );

  @override
  Future<bool> play(String clipId, {Duration? limit}) => _playTimed(
    clipId,
    rate: 1.0,
    limit: limit,
    callSuper: () => super.play(clipId, limit: limit),
  );

  @override
  Future<bool> playAtRate(
    String clipId, {
    double rate = 1.0,
    Duration? limit,
  }) => _playTimed(
    clipId,
    rate: rate,
    limit: limit,
    callSuper: () => super.playAtRate(clipId, rate: rate, limit: limit),
  );

  Future<bool> _playTimed(
    String clipId, {
    required double rate,
    required Duration? limit,
    required Future<bool> Function() callSuper,
  }) async {
    final ok = await callSuper();
    played[played.length - 1] = ScopedClipPlayer.unscope(played.last);
    final len = lengthOf!(clipId);
    if (len != null) {
      final scaledLen = (len / rate).round();
      final cap = limit?.inMilliseconds;
      // a new line cuts the one playing, as the real player does
      _cancelPlayback();
      final done = Completer<void>();
      _playback = done;
      _timer = Timer(
        Duration(
          milliseconds: cap != null && cap < scaledLen ? cap : scaledLen,
        ),
        () {
          if (identical(_playback, done)) {
            _playback = null;
            _timer = null;
          }
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future;
    }
    return ok;
  }

  /// The timer of the line playing now, or null.
  Timer? _timer;

  /// Completes when the line playing now ends or is stopped.
  Completer<void>? _playback;

  /// True while a line's timer is running.
  bool get isPlaying => _timer?.isActive ?? false;

  /// Cancels the line playing now and lets its [play] return at once, so no timer is left behind.
  void _cancelPlayback() {
    _timer?.cancel();
    _timer = null;
    final done = _playback;
    _playback = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  @override
  Future<void> stop() {
    _cancelPlayback();
    return super.stop();
  }
}

/// One store of strings for every space: the progress store's key as it is, a space's under `coqui.<name>.`, as
/// coqui_platform keeps them in the browser.
class Spaces {
  /// With [listable], the progress store lists its keys ([ListableFakeKeyValueStore]), as the real one does.
  Spaces([Map<String, String>? values, bool listable = false])
    : kv = listable
          ? ListableFakeKeyValueStore(values)
          : FakeKeyValueStore(values);

  static final RegExp _validSpaceName = RegExp(r'^[A-Za-z0-9_-]+$');

  final FakeKeyValueStore kv;
  late final AppStorage storage = AppStorage(
    progress: kv,
    space: (name) {
      if (!_validSpaceName.hasMatch(name)) {
        throw ArgumentError.value(
          name,
          'name',
          'a space is letters, digits, _ or -',
        );
      }
      return _Prefixed(kv, 'coqui.$name.');
    },
  );
}

class _Prefixed implements KeyValueStore {
  _Prefixed(this.kv, this.prefix);
  final KeyValueStore kv;
  final String prefix;

  @override
  String? read(String key) => kv.read('$prefix$key');

  @override
  Future<void> write(String key, String value) =>
      kv.write('$prefix$key', value);
}

/// The app, open in a test.
class TestApp {
  TestApp(this.tester);

  final WidgetTester tester;
  final FakeClock clock = FakeClock(seedNow);
  late Spaces spaces;
  TimedClips? clips;
  late FakeSpeechListener speech;
  late FakeCallSession call;
  final FakeHaptics haptics = FakeHaptics();
  final FakeAppInfo info = FakeAppInfo(build: '42');

  /// Every path the catalog fetched, in order.
  final List<String> fetched = [];

  /// Every path the Town pack loader fetched, in order.
  final List<String> townFetched = [];

  /// Every path the split content fetch asked for (under `content/`), in order; empty unless [split] is on.
  final List<String> fetchedSplit = [];

  /// Gives the app the split content fetch ([AppPlatform.fetchSplit]), reading `content/` of the repository; off by
  /// default, so every test that does not ask for it reads `historia/` only.
  bool split = false;

  /// The network is down: every fetch fails.
  bool offline = false;

  /// Changes a content file as it is fetched (its path under historia/, its text): a test's own content.
  String Function(String path, String text)? editContent;

  /// Optional replacement for the opening of [AppPlatform.storage] (a test that holds it back or fails it); null:
  /// [spaces]'s storage, at once.
  Future<AppStorage> Function()? openStorage;

  /// Optional per-language course loader passed to [AppPlatform.loadCourse].
  Future<CourseCatalog> Function(String languageCode)? loadCourse;

  /// Optional Town content fetcher passed to [AppPlatform.townFetch].
  FetchText? townFetch;

  /// Optional Town pack loader override passed to [AppPlatform.loadTownPack].
  Future<LoadedTownPack> Function(String packCode)? loadTownPack;

  /// Optional clip player factory passed to [AppPlatform.clipPlayer].
  ClipPlayer Function(ClipInfo? Function(String id) lookup)? clipPlayerFactory;

  /// Optional Town clip player passed to [AppPlatform.townClipPlayer]; null: the Town uses [AppPlatform.clipPlayer].
  ClipPlayer Function(String packCode, ClipInfo? Function(String id) lookup)?
  townClipPlayer;

  /// Optional recogniser in place of [speech] (a test that holds its results back).
  SpeechListener? speechListener;

  /// Optional override for [AppPlatform.call].
  Future<CallSession> Function(AppInfo info)? callFactory;

  /// Explicit entitlements passed to [AppPlatform.entitlements].
  Entitlements? entitlements;

  /// The browser's `history.back()` passed to [AppPlatform.historyBack] (a web build); null: a phone build.
  void Function()? historyBack;

  /// Scripted import file picker passed to [AppPlatform.filePicker]. Defaults
  /// to a fresh [FakeImportFilePicker]; set to null to simulate a platform
  /// with no native picker.
  FakeImportFilePicker? filePicker = FakeImportFilePicker();

  /// In-memory book file store passed to [AppPlatform.bookFiles]. Defaults to
  /// a fresh [FakeBookFileStore].
  FakeBookFileStore? bookFiles = FakeBookFileStore();

  /// Scripted web page fetcher passed to [AppPlatform.webPages]. Defaults to
  /// a fresh [FakeWebPageFetcher].
  FakeWebPageFetcher? webPages = FakeWebPageFetcher();

  /// The progress store lists its keys, so the app makes its backup. Off by default.
  bool listableProgress = false;

  /// The saver passed to [AppPlatform.backupFileSaver]. Null by default.
  BackupFileSaver? backupFileSaver;

  /// The phone's voice passed to [AppPlatform.phoneVoice]. Null by default (a platform with no voice).
  PhoneVoice? phoneVoice;

  /// The dictionary passed to [AppPlatform.dictionary]. Null by default (tests and fakes carry none).
  WordDictionary? dictionary;

  /// The opener passed to [AppPlatform.openExternalUrl]. Null by default.
  ExternalUrlOpener? openExternalUrl;

  /// The stored progress for the active language, read back (falling back to
  /// the legacy key when no per-language record has been written yet).
  String? get stored {
    final shell = find.byType(AppShell).evaluate().isNotEmpty
        ? tester.widget<AppShell>(find.byType(AppShell)).services
        : null;
    final code = shell?.course.language.code ?? _sharedLanguageCode();
    try {
      return storedFor(code) ?? spaces.kv.read(progressKey);
    } on ArgumentError {
      return storedFor(Language.spanish.code) ?? spaces.kv.read(progressKey);
    }
  }

  String _sharedLanguageCode() {
    final raw = sharedStored;
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map &&
            decoded['idioma'] is String &&
            (decoded['idioma'] as String).isNotEmpty) {
          return decoded['idioma'] as String;
        }
      } catch (_) {}
    }
    return Language.spanish.code;
  }

  /// The cross-language shared progress snapshot (`coqui.shared.v1`).
  String? get sharedStored => spaces.kv.read(PalabrasStore.sharedStorageKey);

  /// The stored progress for language [code] (`coqui.<code>.palabras.v1`).
  String? storedFor(String code) =>
      spaces.kv.read(PalabrasStore.storageKeyFor(code));

  /// Lets [ms] of time go by, in steps of 20 ms, the clock and the frames together.
  Future<void> advance(int ms) async {
    for (var t = 0; t < ms; t += 20) {
      clock.advance(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Gives real time to what reads the assets (the scenes' sheets and old pictures), with frames in between.
  Future<void> settle({int rounds = 40}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Pumps until [ok] is true (giving real time to asset reads); fails after [rounds].
  Future<void> until(
    bool Function() ok, {
    int rounds = 400,
    String what = 'the condition',
  }) async {
    for (var i = 0; i < rounds; i++) {
      if (ok()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      clock.advance(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
    if (!ok()) fail('$what never came');
  }

  /// Taps [finder] and lets the frame and a little time follow.
  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await advance(100);
  }

  AppPlatform platform() => AppPlatform(
    fetch: (path) {
      fetched.add(path);
      if (offline) return Future.error(const SocketException('offline'));
      final f = File('$repoRoot/historia/$path');
      if (!f.existsSync()) return Future.error(StateError('404 $path'));
      final text = f.readAsStringSync();
      return Future.value(editContent?.call(path, text) ?? text);
    },
    bundle: rootBundle,
    contentBase: contentBaseOf(Uri.parse('http://127.0.0.1/field-notes/app/')),
    storage: openStorage ?? () async => spaces.storage,
    clipPlayer: (lookup) =>
        clipPlayerFactory?.call(lookup) ?? (clips = TimedClips(lookup)),
    speech: speechListener ?? speech,
    call: callFactory ?? (info) async => call,
    haptics: haptics,
    info: info,
    entitlements:
        entitlements ??
        ReleaseEntitlements.preBilling(callsAllowed: info.callsAllowed),
    clock: clock,
    fetchSplit: split
        ? (path) {
            fetchedSplit.add(path);
            if (offline) return Future.error(const SocketException('offline'));
            final f = File('$repoRoot/content/$path');
            if (!f.existsSync()) {
              return Future.error(StateError('404 content/$path'));
            }
            return Future.value(f.readAsStringSync());
          }
        : null,
    loadCourse: loadCourse,
    townFetch:
        townFetch ??
        (path) {
          townFetched.add(path);
          if (offline) return Future.error(const SocketException('offline'));
          final f = File('$repoRoot/content/town/$path');
          if (!f.existsSync()) {
            return Future.error(StateError('404 town/$path'));
          }
          return Future.value(f.readAsStringSync());
        },
    loadTownPack: loadTownPack,
    townClipPlayer: townClipPlayer,
    historyBack: historyBack,
    filePicker: filePicker,
    bookFiles: bookFiles,
    webPages: webPages,
    phoneVoice: phoneVoice,
    dictionary: dictionary,
    openExternalUrl: openExternalUrl,
    backupFileSaver: backupFileSaver,
  );

  /// Opens the app at [location] with the stored progress [stored] (a seed's text, or nothing) and optional extra
  /// [initialStorage] entries (e.g. `coqui.shared.v1` and per-language stores). With no [location]: on a part (Yo), so
  /// that the course is loaded; with [parts] false, on the Town.
  Future<void> open({
    String? stored,
    Map<String, String>? initialStorage,
    String? location,
    bool parts = true,
    AppSwitches switches = const AppSwitches(),
    bool welcomeDone = false,
    Size size = const Size(412, 915),
    double ratio = 2.625,
    bool reduceMotion = true,
    List<String> micStub = const [],
    bool speechAvailable = true,
  }) async {
    tester.view.physicalSize = Size(size.width * ratio, size.height * ratio);
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: reduceMotion);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    spaces = Spaces({
      progressKey: ?stored,
      ...?initialStorage,
    }, listableProgress);
    speech = FakeSpeechListener(results: micStub, isAvailable: speechAvailable);
    call = FakeCallSession(stub: switches.stubOptions);
    addTearDown(call.dispose);
    await tester.pumpWidget(
      CoquiApp(
        platform: platform(),
        switches: switches,
        initialLocation: location ?? (parts ? '/tab/me' : null),
      ),
    );
    await settle(rounds: 10);
  }

  /// A Town room fills home, as the shell was last told ([AppShell.townInRoom]): the bar and the home chips are hidden.
  bool get townInRoom =>
      tester.widget<AppShell>(find.byType(AppShell)).townInRoom;

  /// The first-run character creator fills home, as the shell was last told ([AppShell.townOnboarding]): the bar is
  /// hidden.
  bool get townOnboarding =>
      tester.widget<AppShell>(find.byType(AppShell)).townOnboarding;

  /// Leaves a Town room for the Town Map by the room's Map button, and waits for the bar. Does nothing when no such
  /// button can be tapped. The button decides, not [townInRoom], so a test takes the same path whether or not the Town
  /// reports its rooms.
  Future<void> leaveTownRoom() async {
    // feature_town exports only its module, so the room's key is written here.
    const mapButton = ValueKey<String>('town_room_map_button');
    final button = find.byKey(mapButton).hitTestable();
    if (button.evaluate().isEmpty) return;
    await tester.ensureVisible(button);
    await tester.pump();
    await tap(button);
    await settle(rounds: 10);
    await advance(1000);
    await settle(rounds: 5);
    await until(() => tabBarShown && !townInRoom, what: 'the Town Map');
  }

  /// Goes back from the Town Map into the room it was opened from, by the map's own button, and waits for the room. For
  /// a test that must check something in a room after [leaveTownRoom].
  Future<void> returnToTownRoom() async {
    // feature_town exports only its module, so the map's and the room's keys are written here.
    final button = find.byKey(const ValueKey<String>('town_map_back_to_room'));
    const room = ValueKey<String>('town_home_entry_screen');
    await tester.ensureVisible(button);
    await tester.pump();
    await tap(button);
    await settle(rounds: 10);
    await advance(1000);
    await settle(rounds: 5);
    await until(() => find.byKey(room).evaluate().isNotEmpty, what: 'the room');
  }

  /// The tab bar is on screen.
  bool get tabBarShown => find.byType(NocheTabBar).evaluate().isNotEmpty;

  /// The selected tab.
  String get selectedTab =>
      tester.widget<NocheTabBar>(find.byType(NocheTabBar)).selectedId;

  /// Ends the first start's welcome over the Town with "I'm new", when it shows.
  Future<void> finishWelcomeIfShown() async {
    await settle(rounds: 5);
    if (find.byKey(const ValueKey('welcome-step-0')).evaluate().isEmpty) return;
    await tap(find.byKey(const Key('welcome-next-button')));
    await tap(find.byKey(const Key('welcome-next-button')));
    await tap(find.byKey(const Key('welcome-new-button')));
    await advance(1000);
  }

  /// Makes the first-run character with the creator's default look and leaves the room for the Town Map, as a learner
  /// must before the bar shows on home.
  Future<void> makeCharacter() async {
    await finishWelcomeIfShown();
    // feature_town exports only its module, so the creator's key is written here.
    final confirm = find.byKey(
      const ValueKey<String>('town_character_creator_confirm'),
    );
    await until(
      () => confirm.evaluate().isNotEmpty,
      what: 'the character creator',
    );
    await tester.ensureVisible(confirm);
    await tester.pump();
    await tap(confirm);
    await settle(rounds: 5);
    await until(() => !townOnboarding, what: 'the character made');
    await leaveTownRoom();
  }

  /// Taps the item [id] of the tab bar (`map` is its centre disc, which goes home to the Town). While the first-run
  /// creator fills home the bar is hidden: the character is made first ([makeCharacter]), and also after opening home
  /// (`map`) when it is the creator that shows there.
  Future<void> openTab(String id) async {
    if (!tabBarShown && townOnboarding) await makeCharacter();
    await tap(find.byKey(NocheTabBar.itemKey(id)));
    await settle(rounds: 5);
    // home itself shows the creator: the bar is gone again until the character is made
    if (id == NocheTabs.map && townOnboarding) await makeCharacter();
  }

  /// The services the app gave its parts, else (the course not loaded) the Town's.
  Services get services =>
      tester.widget<AppShell>(find.byType(AppShell)).services ??
      TownHostScreen.debugServicesOf(
        tester.element(find.byKey(TownHostKeys.screen, skipOffstage: false)),
      )!;

  /// Chooses the language [code] in "Your languages", opened from the Town's language chip.
  Future<void> chooseLanguage(String code) async {
    await tap(find.byKey(HomeChipKeys.language));
    await settle(rounds: 10);
    final started = find.byKey(ValueKey('language-card-$code'));
    final add = find.byKey(ValueKey('add-language-$code'));
    final option = started.evaluate().isNotEmpty ? started : add;
    await tester.ensureVisible(option);
    await tester.pump();
    await tap(option);
    await advance(600);
    await settle(rounds: 10);
  }

  /// Goes where a feature would send him ([AppNavigator.go]), and lets the screen come.
  Future<void> go(AppRoute route) async {
    services.nav.go(route);
    await tester.pump();
    await settle(rounds: 10);
  }

  /// The Town shows: the home tab is on stage, and either the tab bar is shown with its centre selected, or the Town
  /// fills home (a room or the first-run creator, the bar hidden).
  bool get townShown =>
      find.byType(TownHostScreen).evaluate().isNotEmpty &&
      ((tabBarShown && selectedTab == NocheTabs.map) ||
          townInRoom ||
          townOnboarding);

  /// A lesson screen is on (the tab bar is hidden).
  bool get lessonShown => !tabBarShown;
}

/// An [AppShell] on [services] and [modules] as a test drives it by itself: home is a plain text ('home'), the bar is
/// the course language's own, and its centre goes by the map tab's name unless [homeName] says otherwise.
AppShell testShell({
  required Services services,
  required List<FeatureModule> modules,
  required ShellNavigator nav,
  required AppRoute route,
  Widget home = const Center(child: Text('home')),
  String? homeName,
  Widget? languages,
  Object? partsKey,
  bool townInRoom = false,
  bool townOnboarding = false,
}) => AppShell(
  nav: nav,
  route: route,
  home: home,
  tabs: shellTabsOf(
    services.course.language,
    homeName ?? services.course.language.tabNames[NocheTabs.map]!,
  ),
  haptics: services.haptics,
  reduceMotion: services.reduceMotion,
  services: services,
  modules: modules,
  partsKey: partsKey,
  languages: languages,
  townInRoom: townInRoom,
  townOnboarding: townOnboarding,
);

/// The shell's mounted wrapper for tab [id] (visible when active; pass
/// `skipOffstage: false` to check offstage kept-alive tabs).
Finder findShellTab(String id, {bool skipOffstage = true}) =>
    find.byKey(ShellKeys.tab(id), skipOffstage: skipOffstage);

/// The shell's mounted wrapper for a non-tab [route] screen.
Finder findShellRoute(AppRoute route) => find.byKey(ShellKeys.route(route));
