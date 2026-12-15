/// The app: the shared look, the routes, the start (storage and names, then the one shell), the parts' course, and
/// the welcome over everything.
library;

import 'dart:async';

import 'package:app/src/addresses.dart';
import 'package:app/src/check_content.dart';
import 'package:app/src/content.dart';
import 'package:app/src/home_chips.dart';
import 'package:app/src/loading.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/no_pictures.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/progress_backup.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/shell_names.dart';
import 'package:app/src/started_languages.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/town_host_screen.dart';
import 'package:app/src/town_pack_cache.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/voice_test_data.dart';
import 'package:app/src/welcome_once.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:feature_video/feature_video.dart' show createVideoShelfSource;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiOverlayStyle, rootBundle;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:app/src/loading.dart'
    show
        LoadFailed,
        ShellLoading,
        backToTownLabel,
        loadFailedLine,
        loadingCourseLine,
        loadingPartLabel,
        shellLoadingDotsKey,
        shellLoadingKey,
        shellLoadingLineKey,
        shellPartLoadingKey,
        tryAgainLabel;
export 'package:app/src/town_host_screen.dart'
    show TownHostKeys, TownHostScreen;

/// System bar styling for Noche: `NocheColors.ground` bars with light icons.
const SystemUiOverlayStyle nocheSystemUiStyle = SystemUiOverlayStyle(
  statusBarColor: NocheColors.ground,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemStatusBarContrastEnforced: false,
  systemNavigationBarColor: NocheColors.ground,
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

/// Setting key used by language pickers to store the active language code.
const String _languageSettingKey = 'idioma';

final RegExp _whitespace = RegExp(r'\s');

/// Every word the course knows, Repaso's tracked words first, then the picture pairs' (the first spelling wins).
List<String> _courseWords(CourseCatalog course) => [
  if (course case RepasoCatalog(:final repaso?))
    for (final w in repaso.words) w.word,
  for (final p in course.pairs) p.word,
];

bool _isValidLanguageCode(String code) =>
    code.isNotEmpty && !code.contains('.') && !_whitespace.hasMatch(code);

/// Where a start stands: the shell's (storage and names), or the parts'.
enum _Start { loading, failed, ready }

/// What the start made, once the course is loaded.
class _Loaded {
  _Loaded(
    this.course,
    this.progress,
    this.clips,
    this.storage,
    this.call,
    this.voiceTest,
    this.check,
  );

  final CourseCatalog course;
  final PalabrasStore progress;
  final ClipPlayer clips;
  final AppStorage storage;
  final CallSession call;
  final VoiceTestData? voiceTest;
  final CheckContent check;
}

/// The app on [platform], for the address switches [switches]. [initialLocation]: the address to open when the platform
/// gives none (tests; on the web the page's own address is used).
///
/// It holds one run of the whole app at a time. Restoring a backup or starting over ends the run and begins another, a
/// cold start: new stores read from storage, a new router, a new Town, and the Town as the first address.
class CoquiApp extends StatefulWidget {
  const CoquiApp({
    super.key,
    required this.platform,
    this.switches = const AppSwitches(),
    this.initialLocation,
  });

  final AppPlatform platform;
  final AppSwitches switches;
  final String? initialLocation;

  @override
  State<CoquiApp> createState() => _CoquiAppState();
}

class _CoquiAppState extends State<CoquiApp> {
  // counts the cold starts; the run is keyed by it
  int _run = 0;

  void _restart() {
    if (mounted) setState(() => _run++);
  }

  @override
  Widget build(BuildContext context) => _CoquiRun(
    key: ValueKey(_run),
    platform: widget.platform,
    switches: widget.switches,
    initialLocation: _run == 0 ? widget.initialLocation : townPath,
    restarted: _run > 0,
    restart: _restart,
  );
}

/// One run of the app: its stores, router and Town, from the storage opening to the app's end or its restart.
class _CoquiRun extends StatefulWidget {
  const _CoquiRun({
    super.key,
    required this.platform,
    required this.switches,
    required this.initialLocation,
    required this.restarted,
    required this.restart,
  });

  final AppPlatform platform;
  final AppSwitches switches;
  final String? initialLocation;

  /// This run began as a restart: it opens on the Town.
  final bool restarted;

  /// Ends this run and begins another.
  final VoidCallback restart;

  @override
  State<_CoquiRun> createState() => _CoquiRunState();
}

class _CoquiRunState extends State<_CoquiRun> {
  /// Mulberry32, seeded once from the clock at the start.
  late final Rng _rng = Mulberry32(widget.platform.clock.nowMs());
  late final ShellNavigator _nav = ShellNavigator(
    historyBack: widget.platform.historyBack,
  );
  late final GoRouter _router;
  // the shell's own start, then the parts'
  final ValueNotifier<_Start> _boot = ValueNotifier(_Start.loading);
  final ValueNotifier<_Start> _start = ValueNotifier(_Start.loading);
  // counts the changes of the shell's own language
  final ValueNotifier<int> _languageChanges = ValueNotifier(0);
  // counts the changes of the active Town engine, which the parts' and the shell's Services carry
  final ValueNotifier<int> _townChanges = ValueNotifier(0);
  bool _townChangePending = false;
  Future<AppStorage>? _storage;
  AppStorage? _openStorage;
  ProgressStores? _stores;
  // what the shell's screens and the parts see of the stores: [_stores] and the languages whose Town character is made
  ProgressStoreCollection? _startedStores;
  // one load of each Town pack per run, shared by the Town and the parts
  late final TownPackCache _packs = TownPackCache(widget.platform.loadPack);
  Future<({AppStorage storage, ProgressStores stores})>? _storageAndStores;
  // read once, with the storage, before the shell shows a name
  late final Future<ShellNames> _namesRead = ShellNames.load(
    widget.platform.bundle ?? rootBundle,
  );
  ShellNames _names = ShellNames.none;
  StreamSubscription<void>? _storesChanges;
  CallSession? _call;
  Future<CallSession>? _callFuture;
  ClipPlayer? _activeTownClips;
  AppTownEngine? _activeTownEngine;
  // null where the progress space or the book store cannot list what they hold: Yo then hides its backup rows
  AppProgressBackup? _backup;
  _Loaded? _loaded;
  Services? _services;
  AppTownEngine? _servicesTown;
  List<FeatureModule>? _modules;
  Services? _chrome;
  ({Language language, CourseCatalog? course, bool still, AppTownEngine? town})?
  _chromeOf;
  Language? _shownLanguage;
  bool _unlocked = false;
  bool _legacyStarted = false;
  int _loadTicket = 0;
  String? _requestedLanguageCode;
  Object? _activeStoreLanguageSetting;
  // The `palabras` map of the profile whose `db.extra` words were last migrated: a profile import gives the store a
  // new one, every other save keeps it.
  Object? _migratedProfile;
  bool _syncingLanguageSetting = false;
  // the welcome is asked once per app, whatever language is shown
  final WelcomeOnce _welcome = WelcomeOnce();

  static const _page = ValueKey('coqui');

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(nocheSystemUiStyle);
    // the dictionary loads in the background once the first frame is up; nothing waits for it
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final dictionary = widget.platform.dictionary;
      if (dictionary is OfflineDictionary) unawaited(dictionary.warm());
    });
    _router = GoRouter(
      initialLocation: widget.initialLocation ?? townPath,
      // what names no screen, and the centre tab's other name, are the Town's
      redirect: (context, state) {
        final route = routeOf(state.uri);
        return route == null ||
                (route == homeRoute && state.uri.path != townPath)
            ? townPath
            : null;
      },
      routes: [
        // Every address, the Town's too, is one page with one key: one
        // `_Screens` for the whole app, so one shell for it.
        for (final path in addressPatterns)
          GoRoute(
            path: path,
            pageBuilder: (context, state) => NoTransitionPage(
              key: _page,
              child: _Screens(app: this, address: state.uri),
            ),
          ),
      ],
    );
    _nav.router = _router;
    if (widget.restarted) {
      _townInPlaceAfterFrame((uri) => uri.path != townPath);
    }
    unawaited(_bootShell());
  }

  Future<({AppStorage storage, ProgressStores stores})>
  _ensureStorageAndStores() async {
    final existingStorage = _openStorage;
    final existingStores = _stores;
    if (existingStorage != null && existingStores != null) {
      return (storage: existingStorage, stores: existingStores);
    }
    final pending = _storageAndStores;
    if (pending != null) return pending;
    final future = () async {
      final storage = await (_storage ??= widget.platform.storage());
      final stores = _stores ??= ProgressStores(
        storage.progress,
        widget.platform.clock,
      );
      _storesChanges ??= stores.changes.listen(_onProgressChanged);
      _names = await _namesRead;
      _openStorage = storage;
      _backup ??= _makeBackup(storage);
      return (storage: storage, stores: stores);
    }();
    _storageAndStores = future;
    try {
      return await future;
    } catch (_) {
      _storageAndStores = null;
      _storage = null;
      rethrow;
    }
  }

  AppProgressBackup? _makeBackup(AppStorage storage) {
    final keys = storage.progress;
    final books = widget.platform.bookFiles;
    if (books == null ||
        !keys.supportsKeyListing ||
        keys is! DeletableKeyValueStore ||
        !books.supportsBookIdListing) {
      return null;
    }
    return AppProgressBackup(
      keys: keys,
      books: books,
      build: widget.platform.info.build,
      clock: widget.platform.clock,
      flush: _flushAll,
      onRestored: _restart,
      onErased: _restart,
    );
  }

  // Everything that holds a write back: the language's store, the parts' store, the Town's save queue.
  Future<void> _flushAll() async {
    if (_boot.value == _Start.ready) _stores?.forLanguage(_language).flush();
    _loaded?.progress.flush();
    await _activeTownEngine?.flushWrites();
  }

  // A cold start: the browser's history is back on the Town, then, after the frame, the whole run begins again.
  void _restart() {
    _nav.go(homeRoute);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) widget.restart();
      })
      ..ensureVisualUpdate();
  }

  // What the shell needs before it can show: the storage and the names.
  Future<void> _bootShell() async {
    _boot.value = _Start.loading;
    try {
      await _ensureStorageAndStores();
      if (!mounted) return;
      _showLanguage();
      _boot.value = _Start.ready;
    } catch (_) {
      if (mounted) _boot.value = _Start.failed;
    }
  }

  // The loaded course, once the parts are ready.
  CourseCatalog? get _course =>
      _start.value == _Start.ready ? _loaded?.course : null;

  // The language of the bar, the chips, the languages sheet and the welcome:
  // the loaded course's own when it is the chosen one, else the shell's for
  // the chosen code. So a choice shows before anything of it has loaded.
  Language get _language {
    final code = _stores!.currentLanguageCode;
    final course = _course;
    if (course != null && course.language.code == code) return course.language;
    return _names.language(code);
  }

  // Never in a build: the welcome is told of the language's store before it
  // looks at it, and may write to it.
  void _showLanguage() {
    final language = _language;
    _welcome.loaded(_stores!.forLanguage(language));
    if (language == _shownLanguage) return;
    _shownLanguage = language;
    _languageChanges.value++;
  }

  // The languages sheet's view of the stores: a language counts as started with a saved word or a made Town character.
  ProgressStoreCollection _startedLanguageStores(ProgressStores stores) =>
      _startedStores ??= StartedLanguageStores(
        stores,
        _openStorage!.space,
        () => [for (final l in _names.languages) l.code],
      );

  // One catalog for each language the app offers: the loaded course for its
  // own, the language alone for the others.
  List<CourseCatalog> _courses(CourseCatalog? loaded) => [
    for (final language in _names.languages)
      loaded != null && loaded.language.code == language.code
          ? loaded
          : LanguageOnlyCatalog(language),
  ];

  // The services of the shell's own screens (the languages sheet, the welcome,
  // the home chips): from storage alone, so they work before a course is
  // loaded, with no network, and after a failed load.
  Services _chromeServices({required bool still}) {
    final of = (
      language: _language,
      course: _course,
      still: still,
      town: _activeTownEngine,
    );
    final had = _chrome;
    if (had != null && of == _chromeOf) return had;
    _chromeOf = of;
    final p = widget.platform;
    final stores = _stores!;
    final loaded = of.course;
    return _chrome = Services(
      progress: stores.forLanguage(of.language),
      progressStores: _startedLanguageStores(stores),
      course: loaded != null && loaded.language == of.language
          ? loaded
          : LanguageOnlyCatalog(of.language),
      availableCourses: _courses(loaded),
      clips: NoOpClipPlayer(),
      speech: p.speech,
      call: const TownNoOpCallSession(),
      nav: _nav,
      clock: p.clock,
      rng: _rng,
      haptics: p.haptics,
      info: p.info,
      pictures: const NoPictures(),
      storage: _openStorage!.space,
      reduceMotion: still,
      entitlements: p.entitlements,
      dictionary: p.dictionary,
      progressBackup: _backup,
      backupFileSaver: p.backupFileSaver,
      townEngine: of.town,
      townPack: of.town?.pack,
    );
  }

  Future<CallSession> _ensureCallSession() async {
    final existing = _call;
    if (existing != null) return existing;
    final pending = _callFuture;
    if (pending != null) return pending;
    final future = widget.platform.call(widget.platform.info);
    _callFuture = future;
    try {
      final call = await future;
      _call = call;
      return call;
    } catch (_) {
      _callFuture = null;
      rethrow;
    }
  }

  void _ensureLegacyLoaded() {
    if (_legacyStarted) return;
    _legacyStarted = true;
    unawaited(_load());
  }

  void _onActiveTownClipsChanged(ClipPlayer? clips) {
    _activeTownClips = clips;
    if (_unlocked && clips != null) {
      unawaited(clips.unlock());
    }
  }

  // May be called while the Town host initialises, builds or disposes: the notice goes after the frame then.
  void _onActiveTownEngineChanged(AppTownEngine? engine) {
    if (identical(engine, _activeTownEngine)) return;
    _activeTownEngine = engine;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (!_townChangePending) {
        _townChangePending = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _townChangePending = false;
          if (mounted) _townChanges.value++;
        });
      }
      SchedulerBinding.instance.ensureVisualUpdate();
    } else if (mounted) {
      _townChanges.value++;
    }
  }

  // `/town?pack=fr` has been applied: the address is `/town` again, in place.
  void _dropPackQuery() => _townInPlaceAfterFrame(
    (uri) => uri.path == townPath && uri.queryParameters.containsKey('pack'),
  );

  // After the frame, when [needed] says of the current address that it must change: the address is `/town`, in place
  // (no new history step).
  void _townInPlaceAfterFrame(bool Function(Uri uri) needed) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        if (!needed(_router.routeInformationProvider.value.uri)) return;
        final ctx = _router.routerDelegate.navigatorKey.currentContext;
        if (ctx == null) {
          _router.go(townPath);
        } else {
          Router.neglect(ctx, () => _router.go(townPath));
        }
      })
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    unawaited(_storesChanges?.cancel());
    _stores?.dispose();
    final clips = _loaded?.clips;
    if (clips != null) unawaited(clips.stop());
    _nav.dispose();
    _router.dispose();
    _boot.dispose();
    _start.dispose();
    _languageChanges.dispose();
    _townChanges.dispose();
    super.dispose();
  }

  Future<CourseCatalog> _loadCourse(String languageCode) async {
    final loader = widget.platform.loadCourse;
    if (loader != null) {
      final course = await loader(languageCode);
      await course.load();
      return course;
    }
    // French and Arabic have no course on the old site: the parts run on that
    // language's Town pack (and its own store).
    final packCode = tryNormalizeTownPackCode(languageCode);
    if (packCode != null && packCode != Language.spanish.code) {
      return TownCourseCatalogAdapter(await _packs.load(packCode));
    }
    // the site's files and the split content/ tree
    final course = ContentCatalog(
      widget.platform.fetch,
      fetchSplit: widget.platform.fetchSplit,
    );
    await course.load();
    return course;
  }

  // The parts are not there until a load has made them again.
  void _dropParts() {
    final clips = _loaded?.clips;
    if (clips != null) unawaited(clips.stop());
    _services = null;
    _modules = null;
    _nav.answers = (_) => true;
  }

  // The level check's and stage exam's files; a failure gives no check content (the module then shows "not ready").
  Future<CheckContent> _loadCheck(String languageCode) async {
    try {
      return await loadCheckContent(widget.platform.fetchSplit, languageCode);
    } catch (_) {
      return const CheckContent.none();
    }
  }

  // The parts' start (and language switch): the storage, ProgressStores on it, the chosen course (before their first
  // screen, which needs it), the voice test's lines, the call, and the language's own progress store and clip player.
  Future<void> _load() async {
    _legacyStarted = true;
    final ticket = ++_loadTicket;
    _dropParts();
    _start.value = _Start.loading;
    try {
      final (:storage, :stores) = await _ensureStorageAndStores();
      if (!mounted || ticket != _loadTicket) return;
      final requestedCode = stores.currentLanguageCode;
      _requestedLanguageCode = requestedCode;
      CourseCatalog course;
      try {
        course = await _loadCourse(requestedCode);
      } on UnsupportedError {
        if (requestedCode == Language.spanish.code) rethrow;
        course = await _loadCourse(Language.spanish.code);
      } on ArgumentError {
        if (requestedCode == Language.spanish.code) rethrow;
        course = await _loadCourse(Language.spanish.code);
      }
      if (!mounted || ticket != _loadTicket) return;
      // The level check and stage exam files are read while the voice test is.
      final checkFuture = _loadCheck(course.language.code);
      VoiceTestData? voiceTest;
      try {
        voiceTest = VoiceTestData.parse(
          await widget.platform.fetch('datos/prueba-voz.json'),
        );
      } catch (_) {
        voiceTest =
            null; // the voice test only: everything else works without it
      }
      final check = await checkFuture;
      if (!mounted || ticket != _loadTicket) return;
      // CallSession is language-agnostic: each start(CallBrief) takes its agentId from the course.
      final call = await _ensureCallSession();
      if (!mounted || ticket != _loadTicket) return;
      if (course.language.code != requestedCode) {
        _requestedLanguageCode = course.language.code;
        _syncingLanguageSetting = true;
        try {
          stores.currentLanguageCode = course.language.code;
        } finally {
          _syncingLanguageSetting = false;
        }
      }
      final progress = stores.forLanguage(course.language);
      final existingSetting = progress.setting(_languageSettingKey);
      if (existingSetting is String &&
          existingSetting != course.language.code) {
        _syncingLanguageSetting = true;
        try {
          progress.setSetting(_languageSettingKey, course.language.code);
        } finally {
          _syncingLanguageSetting = false;
        }
      }
      _activeStoreLanguageSetting = progress.setting(_languageSettingKey);
      _welcome.loaded(progress);
      _migrateLegacyExtra(course, progress);
      final clips = ScopedClipPlayer(
        scope: course.language.code,
        clipInfo: courseThenCheckClips(course.clip, check),
        create: widget.platform.clipPlayer,
      );
      if (_unlocked) unawaited(clips.unlock());
      _loaded = _Loaded(
        course,
        progress,
        clips,
        storage,
        call,
        voiceTest,
        check,
      );
      _start.value = _Start.ready;
      _showLanguage();
    } catch (_) {
      if (mounted && ticket == _loadTicket) _start.value = _Start.failed;
    }
  }

  // Course words in `db.extra` become added words, so Repaso serves them.
  void _migrateLegacyExtra(CourseCatalog course, PalabrasStore progress) {
    progress.migrateLegacyExtra(_courseWords(course));
    _migratedProfile = progress.raw['palabras'];
  }

  void _onProgressChanged(void _) {
    if (!mounted || _syncingLanguageSetting) return;
    final stores = _stores;
    if (stores == null) return;
    // the shell's own language changes at once, whatever the parts do
    if (_boot.value == _Start.ready) _showLanguage();
    // parts never started have nothing to reload
    if (!_legacyStarted) return;
    final loaded = _loaded;
    // Only a replaced profile (an import) is migrated again, not every save: a goal he saves goes through
    // `progress.add` into the same list and must stay there while he looks at it.
    if (loaded != null &&
        !identical(loaded.progress.raw['palabras'], _migratedProfile)) {
      _migrateLegacyExtra(loaded.course, loaded.progress);
    }
    // The parts load again behind whatever shows; a screen of theirs was in
    // the old language, so the app goes home at once.
    void reload(String code) {
      _requestedLanguageCode = code;
      final shown = routeOf(_router.routeInformationProvider.value.uri);
      if (shown != homeRoute && !_nav.isLeavingLesson) _nav.go(homeRoute);
      unawaited(_load());
    }

    final sharedCode = stores.currentLanguageCode;
    if (_requestedLanguageCode != null &&
        sharedCode != _requestedLanguageCode) {
      reload(sharedCode);
      return;
    }
    if (loaded == null) return;
    final storeSetting = loaded.progress.setting(_languageSettingKey);
    if (storeSetting != _activeStoreLanguageSetting) {
      _activeStoreLanguageSetting = storeSetting;
      if (storeSetting is String &&
          _isValidLanguageCode(storeSetting) &&
          storeSetting != _requestedLanguageCode &&
          storeSetting != loaded.course.language.code) {
        _syncingLanguageSetting = true;
        try {
          stores.currentLanguageCode = storeSetting;
        } finally {
          _syncingLanguageSetting = false;
        }
        reload(storeSetting);
      }
    }
  }

  // The services, once per loaded course: `reduceMotion` is the platform's (MediaQuery.disableAnimations) when the app shows.
  Services _servicesFor(BuildContext context) {
    final had = _services;
    if (had != null && identical(_servicesTown, _activeTownEngine)) return had;
    final town = _activeTownEngine;
    final l = _loaded!;
    final p = widget.platform;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final s = Services(
      progress: l.progress,
      course: l.course,
      clips: l.clips,
      speech: p.speech,
      call: l.call,
      nav: _nav,
      clock: p.clock,
      rng: _rng,
      haptics: p.haptics,
      info: p.info,
      pictures: const NoPictures(),
      storage: l.storage.space,
      reduceMotion: reduce,
      entitlements: p.entitlements,
      filePicker: p.filePicker,
      bookFiles: p.bookFiles,
      webPages: p.webPages,
      phoneVoice: p.phoneVoice,
      dictionary: p.dictionary,
      videoShelf: createVideoShelfSource(
        storage: l.storage.space,
        progress: l.progress,
        languageCode: () => l.course.language.code,
      ),
      openExternalUrl: p.openExternalUrl,
      progressStores: _startedLanguageStores(_stores!),
      availableCourses: _courses(l.course),
      progressBackup: _backup,
      backupFileSaver: p.backupFileSaver,
      townEngine: town,
      townPack: town?.pack,
    );
    // a Town-only refresh keeps the modules, so the shell keeps the parts' tabs and screens
    final modules =
        (had != null ? _modules : null) ??
        coquiModules(
          bookImageUrl: (path) => bookImageUrl(p.contentBase, path),
          voiceTest: l.voiceTest,
          check: l.check,
          phoneVoice: p.phoneVoice,
        );
    _modules = modules;
    _nav.answers = (route) {
      // a story the course does not have is not an address of the app
      if (route is StoryRoute && l.course.meta(route.id) == null) return false;
      return modules.any((m) => m.screenFor(route, s) != null);
    };
    _servicesTown = town;
    return _services = s;
  }

  // The first tap anywhere once a player exists opens the sound (the browser lets a page play sound only inside a touch).
  void _firstTap(PointerDownEvent _) {
    if (_unlocked) return;
    final legacyClips = _loaded?.clips;
    final townClips = _activeTownClips;
    if (legacyClips == null && townClips == null) return;
    _unlocked = true;
    if (legacyClips != null) unawaited(legacyClips.unlock());
    if (townClips != null && !identical(townClips, legacyClips)) {
      unawaited(townClips.unlock());
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: CoquiLabels.appName,
    debugShowCheckedModeBanner: false,
    theme: coquiTheme().copyWith(
      scaffoldBackgroundColor: NocheColors.ground,
      canvasColor: NocheColors.ground,
    ),
    routerConfig: _router,
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: nocheSystemUiStyle,
      // Android 16 enforces transparent system bars. Paint their background
      // ourselves and keep legacy screens inside the system insets.
      child: ColoredBox(
        color: NocheColors.ground,
        child: SafeArea(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _firstTap,
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// The app's one page: the loading surface until the storage and the names are read, then the one [AppShell], with
/// the Town as its centre tab, and the welcome over all of it.
class _Screens extends StatefulWidget {
  const _Screens({required this.app, required this.address});

  final _CoquiRunState app;
  final Uri address;

  @override
  State<_Screens> createState() => _ScreensState();
}

class _ScreensState extends State<_Screens>
    with SingleTickerProviderStateMixin {
  final GlobalKey _loadingKey = GlobalKey();
  final GlobalKey _failedKey = GlobalKey();

  late _Start _phase = widget.app._start.value;
  // the parts' surface that is fading out, over what replaced it
  _Start? _outgoingState;
  NocheMotionData _motion = NocheMotion.normal;
  NocheMotionData _outgoingMotion = NocheMotion.normal;

  late final AnimationController _outgoingController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_handleOutgoingStatus);

  AppRoute get _route => routeOf(widget.address) ?? homeRoute;
  bool get _onTown => _route == homeRoute;

  // Whether the welcome is still to be finished, as the Town was last built: while it is, it is over the Town, so the
  // Town's loading shows the ground alone.
  bool _quietLoading = true;
  StreamSubscription<void>? _storesChanges;

  @override
  void initState() {
    super.initState();
    _arrive();
    _listen(widget.app);
  }

  void _listen(_CoquiRunState app) {
    app._boot.addListener(_onBootChanged);
    app._start.addListener(_onStartChanged);
    app._languageChanges.addListener(_redraw);
    app._townChanges.addListener(_redraw);
    _listenStores(app);
  }

  void _unlisten(_CoquiRunState app) {
    app._boot.removeListener(_onBootChanged);
    app._start.removeListener(_onStartChanged);
    app._languageChanges.removeListener(_redraw);
    app._townChanges.removeListener(_redraw);
    unawaited(_storesChanges?.cancel());
    _storesChanges = null;
  }

  bool _welcomeToFinish(_CoquiRunState app) {
    final stores = app._stores;
    return stores == null ||
        !WelcomeOnce.isFinished(stores.forLanguage(app._language));
  }

  // Once the storage is open: the welcome finishing changes what the Town's loading shows, and no other part of this
  // page changes with it.
  void _listenStores(_CoquiRunState app) {
    final stores = app._stores;
    if (_storesChanges != null || app._boot.value != _Start.ready) return;
    if (stores == null) return;
    _storesChanges = stores.changes.listen((_) {
      if (mounted && _welcomeToFinish(widget.app) != _quietLoading) {
        setState(() {});
      }
    });
  }

  // The navigator hears of every address, in every phase.
  void _arrive() {
    widget.app._nav.arrive(_route);
    _startParts();
  }

  // The parts are loaded when an address of theirs first shows, so a launch on
  // the Town fetches nothing of theirs; the languages sheet needs none of them.
  void _startParts() {
    if (widget.app._boot.value != _Start.ready) return;
    if (_onTown || _route is LanguagesRoute) return;
    widget.app._ensureLegacyLoaded();
  }

  void _onBootChanged() {
    if (!mounted) return;
    _listenStores(widget.app);
    _startParts();
    _redraw();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = NocheMotion.of(context);
  }

  @override
  void didUpdateWidget(_Screens oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app != widget.app) {
      _unlisten(oldWidget.app);
      _listen(widget.app);
      _phase = widget.app._start.value;
    }
    final before = routeOf(oldWidget.address) ?? homeRoute;
    if (before == _route) return;
    // the Town is shown over the parts: what they were saying stops, and no
    // sheet of theirs stays
    if (_onTown) {
      final clips = widget.app._loaded?.clips;
      if (clips != null) unawaited(clips.stop());
      _closeSheetsAfterFrame();
    }
    _arrive();
  }

  // A sheet is a route of the root navigator, over this page: the browser's
  // back changes the page under it and would leave it over the Town. After the
  // frame, so that one a feature closes itself right after `nav.go` is not
  // popped twice. A page's route, the app's own, is never popped.
  void _closeSheetsAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_onTown) return;
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.settings is Page || route.isFirst);
    });
  }

  @override
  void dispose() {
    _unlisten(widget.app);
    _outgoingController
      ..removeStatusListener(_handleOutgoingStatus)
      ..dispose();
    super.dispose();
  }

  void _handleOutgoingStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _outgoingState != null &&
        mounted) {
      setState(() {
        _outgoingState = null;
      });
    }
  }

  void _onStartChanged() {
    if (!mounted) return;
    final next = widget.app._start.value;
    if (next == _phase) return;
    setState(() {
      if (_phase == _Start.loading || _phase == _Start.failed) {
        _outgoingState = _phase;
        _outgoingMotion = _motion;
        _outgoingController.duration = _outgoingMotion.quick;
        _outgoingController.forward(from: 0.0);
      }
      if (next == _outgoingState) {
        _outgoingState = null;
        _outgoingController.value = 1.0;
      }
      _phase = next;
    });
  }

  void _goHome() => widget.app._nav.go(homeRoute);

  bool _townInRoom = false;

  void _onTownRoomModeChanged(bool inRoom) {
    if (!mounted || inRoom == _townInRoom) return;
    setState(() => _townInRoom = inRoom);
  }

  bool _townCreatingCharacter = false;

  void _onTownCreatingCharacterChanged(bool creating) {
    if (!mounted || creating == _townCreatingCharacter) return;
    setState(() => _townCreatingCharacter = creating);
  }

  Widget? _surface(_Start state) => switch (state) {
    _Start.loading => ShellLoading.part(key: _loadingKey),
    _Start.failed => LoadFailed(
      key: _failedKey,
      onRetry: () => unawaited(widget.app._load()),
      onHome: _goHome,
    ),
    _Start.ready => null,
  };

  // What the parts' tabs and screens show while they are not there, and the
  // fade of what showed before.
  Widget? _cover() {
    final surface = _surface(_phase);
    final fading = _outgoingState;
    if (surface == null && fading == null) return null;
    return AnimatedBuilder(
      animation: _outgoingController,
      child: surface,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          ?child,
          if (fading != null && _outgoingController.value < 1.0)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(
                    opacity:
                        (1.0 -
                                _outgoingMotion.exit.transform(
                                  _outgoingController.value,
                                ))
                            .clamp(0.0, 1.0),
                    child: _surface(fading),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _home(Services chrome) {
    final app = widget.app;
    return TownHostScreen(
      platform: app.widget.platform,
      switches: app.widget.switches,
      nav: app._nav,
      rng: app._rng,
      welcome: app._welcome,
      ensureStorageAndStores: app._ensureStorageAndStores,
      loadPack: app._packs.load,
      // the welcome is over the Town until it is finished: its loading shows the ground alone under the sheet
      quietLoading: _quietLoading,
      chips: HomeChips(services: chrome),
      active: _onTown,
      requestedPackCode: _onTown
          ? widget.address.queryParameters['pack']
          : null,
      onPackRequestApplied: app._dropPackQuery,
      onActiveClipsChanged: app._onActiveTownClipsChanged,
      onActiveEngineChanged: app._onActiveTownEngineChanged,
      onRoomModeChanged: _onTownRoomModeChanged,
      onCreatingCharacterChanged: _onTownCreatingCharacterChanged,
    );
  }

  Widget _buildShell(BuildContext context) {
    final app = widget.app;
    final still = MediaQuery.disableAnimationsOf(context);
    final chrome = app._chromeServices(still: still);
    final language = chrome.course.language;
    _quietLoading = _welcomeToFinish(app);
    final parts = _phase == _Start.ready ? app._servicesFor(context) : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        AppShell(
          nav: app._nav,
          // home while the Town shows, so no lesson goes on under it
          route: _route,
          home: _home(chrome),
          tabs: shellTabsOf(language, app._names.town(language)),
          haptics: chrome.haptics,
          reduceMotion: still,
          services: parts,
          modules: parts == null ? const [] : app._modules!,
          partsKey: parts == null ? null : app._loaded,
          languages: const ProfileModule().screenFor(
            const LanguagesRoute(),
            chrome,
          ),
          cover: _cover(),
          animateLoadArrival: true,
          townInRoom: _townInRoom,
          townOnboarding: _townCreatingCharacter,
        ),
        // over the whole app, the tab bar too; closed, it lets every tap by
        WelcomeGate(
          key: const ValueKey('welcome'),
          services: chrome,
          child: const SizedBox.expand(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: switch (widget.app._boot.value) {
      _Start.loading => const ShellLoading(),
      _Start.failed => LoadFailed(
        onRetry: () => unawaited(widget.app._bootShell()),
      ),
      _Start.ready => _buildShell(context),
    },
  );
}
