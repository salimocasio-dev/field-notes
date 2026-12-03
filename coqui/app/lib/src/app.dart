/// The app: the shared look, the routes, the start (storage, the course), and the welcome around everything.
library;

import 'dart:async';

import 'package:app/src/addresses.dart';
import 'package:app/src/content.dart';
import 'package:app/src/loading.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/previa.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:app/src/shell.dart';
import 'package:app/src/shell_names.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/town_host_screen.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/voice_test_data.dart';
import 'package:app/src/welcome_once.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/feature_profile.dart';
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
        shellLoadingDotsKey,
        shellLoadingKey,
        shellLoadingLineKey,
        tryAgainLabel;
export 'package:app/src/shell.dart' show shellCourseTurnKey;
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

// The app's two layers: the Town, and the parts.
const ValueKey<String> _townLayerKey = ValueKey('town-layer');
const ValueKey<String> _partsLayerKey = ValueKey('parts-layer');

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

/// Where the start stands.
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
  );

  final CourseCatalog course;
  final PalabrasStore progress;
  final ClipPlayer clips;
  final AppStorage storage;
  final CallSession call;
  final VoiceTestData? voiceTest;
}

/// The app on [platform], for the address switches [switches]. [initialLocation]: the address to open when the platform
/// gives none (tests; on the web the page's own address is used).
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

class _CoquiAppState extends State<CoquiApp> with TickerProviderStateMixin {
  /// Mulberry32, seeded once from the clock at the start.
  late final Rng _rng = Mulberry32(widget.platform.clock.nowMs());
  late final ShellNavigator _nav = ShellNavigator(
    historyBack: widget.platform.historyBack,
  );
  late final GoRouter _router;
  final ValueNotifier<({_Start state, int generation})> _start = ValueNotifier((
    state: _Start.loading,
    generation: 0,
  ));
  late final AnimationController _courseTurnController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  );
  final ValueNotifier<bool> _courseTurnBlocking = ValueNotifier<bool>(false);
  NocheMotionData? _cachedMotion;
  Future<AppStorage>? _storage;
  ProgressStores? _stores;
  Future<({AppStorage storage, ProgressStores stores, ShellNames names})>?
  _storageAndStores;
  // read once, with the storage, before either layer shows a name
  late final Future<ShellNames> _namesRead = ShellNames.load(
    widget.platform.bundle ?? rootBundle,
  );
  ShellNames _names = ShellNames.none;
  StreamSubscription<void>? _storesChanges;
  CallSession? _call;
  Future<CallSession>? _callFuture;
  ClipPlayer? _activeTownClips;
  _Loaded? _loaded;
  Services? _services;
  List<FeatureModule>? _modules;
  bool _unlocked = false;
  bool _legacyStarted = false;
  bool _animateInitialLoadArrival = false;
  int _generation = 0;
  int _loadTicket = 0;
  String? _requestedLanguageCode;
  Object? _activeStoreLanguageSetting;
  // The `palabras` map of the profile whose `db.extra` words were last migrated: a profile import gives the store a
  // new one, every other save keeps it.
  Object? _migratedProfile;
  bool _syncingLanguageSetting = false;
  bool _pendingGoHome = false;
  // the welcome is asked once per app, whatever language is shown
  final WelcomeOnce _welcome = WelcomeOnce();

  static const _page = ValueKey('coqui');

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(nocheSystemUiStyle);
    _router = GoRouter(
      initialLocation: widget.initialLocation ?? townPath,
      redirect: (context, state) =>
          routeOf(state.uri) == null ? townPath : null,
      routes: [
        // Every address, the Town's too, is one page with one key: one
        // `_Screens` for the whole app, so the Town and the parts both stay.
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
  }

  Future<({AppStorage storage, ProgressStores stores, ShellNames names})>
  _ensureStorageAndStores() async {
    final existingStorage = _storage;
    final existingStores = _stores;
    if (existingStorage != null && existingStores != null) {
      final storage = await existingStorage;
      final names = _names = await _namesRead;
      return (storage: storage, stores: existingStores, names: names);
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
      final names = _names = await _namesRead;
      return (storage: storage, stores: stores, names: names);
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

  // `/town?pack=fr` has been applied: the address is `/town` again, in place.
  void _dropPackQuery() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        final uri = _router.routeInformationProvider.value.uri;
        if (uri.path != townPath || !uri.queryParameters.containsKey('pack')) {
          return;
        }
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
    _courseTurnController.dispose();
    _courseTurnBlocking.dispose();
    _nav.dispose();
    _router.dispose();
    _start.dispose();
    super.dispose();
  }

  NocheMotionData _currentMotion() =>
      _cachedMotion ??
      (WidgetsBinding
              .instance
              .platformDispatcher
              .accessibilityFeatures
              .disableAnimations
          ? NocheMotion.reduced
          : NocheMotion.normal);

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
      return TownCourseCatalogAdapter(await widget.platform.loadPack(packCode));
    }
    // the site's files, with the preview content merged in (previa.dart)
    final course = ContentCatalog(
      previaFetch(widget.platform.fetch, widget.platform.previa ?? noPrevia),
    );
    await course.load();
    return course;
  }

  // The start (and language switch): the storage, ProgressStores on it, the chosen course (before the first screen,
  // which needs it), the voice test's lines, the call, and the language's own progress store and clip player.
  Future<void> _load({bool goHome = false}) async {
    _legacyStarted = true;
    final ticket = ++_loadTicket;
    _pendingGoHome = _pendingGoHome || goHome;
    final isCourseTurn =
        goHome && _loaded != null && _start.value.state == _Start.ready;
    Future<void>? fadeOutFuture;
    if (isCourseTurn) {
      _courseTurnBlocking.value = true;
      final motion = _currentMotion();
      fadeOutFuture = _courseTurnController
          .animateTo(0.0, duration: motion.quick, curve: motion.exit)
          .orCancel
          .catchError((_) {});
    } else {
      _courseTurnBlocking.value = false;
      _courseTurnController.value = 1.0;
      _start.value = (state: _Start.loading, generation: _generation);
    }
    try {
      final (:storage, :stores, names: _) = await _ensureStorageAndStores();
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
      VoiceTestData? voiceTest;
      try {
        voiceTest = VoiceTestData.parse(
          await widget.platform.fetch('datos/prueba-voz.json'),
        );
      } catch (_) {
        voiceTest =
            null; // the voice test only: everything else works without it
      }
      if (!mounted || ticket != _loadTicket) return;
      // CallSession is language-agnostic: each start(CallBrief) takes its agentId from the course.
      final call = await _ensureCallSession();
      if (!mounted || ticket != _loadTicket) return;
      if (fadeOutFuture != null) {
        await fadeOutFuture;
        if (!mounted || ticket != _loadTicket) return;
      }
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
      final prevClips = _loaded?.clips;
      if (prevClips != null) unawaited(prevClips.stop());
      final clips = ScopedClipPlayer(
        scope: course.language.code,
        clipInfo: course.clip,
        create: widget.platform.clipPlayer,
      );
      if (_unlocked) unawaited(clips.unlock());
      _animateInitialLoadArrival = _loaded == null;
      _loaded = _Loaded(course, progress, clips, storage, call, voiceTest);
      _services = null;
      _modules = null;
      _generation++;
      final shouldGoHome = _pendingGoHome;
      _pendingGoHome = false;
      final shown = routeOf(_router.routeInformationProvider.value.uri);
      // the old map, opened by its address, stays where it is
      if (shouldGoHome &&
          !_nav.isLeavingLesson &&
          shown != homeRoute &&
          shown != const TabRoute(NocheTabs.map)) {
        _nav.go(homeRoute);
      }
      _courseTurnBlocking.value = false;
      _start.value = (state: _Start.ready, generation: _generation);
      if (isCourseTurn) {
        final motion = _currentMotion();
        unawaited(
          _courseTurnController
              .animateTo(1.0, duration: motion.move, curve: motion.enter)
              .orCancel
              .catchError((_) {}),
        );
      }
    } catch (_) {
      if (mounted && ticket == _loadTicket) {
        _courseTurnBlocking.value = false;
        _courseTurnController.value = 1.0;
        _start.value = (state: _Start.failed, generation: _generation);
      }
    }
  }

  // Course words in `db.extra` become added words, so Repaso serves them.
  void _migrateLegacyExtra(CourseCatalog course, PalabrasStore progress) {
    progress.migrateLegacyExtra(_courseWords(course));
    _migratedProfile = progress.raw['palabras'];
  }

  void _onProgressChanged(void _) {
    if (!mounted || _syncingLanguageSetting) return;
    // parts never started have nothing to reload
    if (!_legacyStarted) return;
    final stores = _stores;
    if (stores == null) return;
    final loaded = _loaded;
    // Only a replaced profile (an import) is migrated again, not every save: a goal he saves goes through
    // `progress.add` into the same list and must stay there while he looks at it.
    if (loaded != null &&
        !identical(loaded.progress.raw['palabras'], _migratedProfile)) {
      _migrateLegacyExtra(loaded.course, loaded.progress);
    }
    // On the Town the parts change behind it; elsewhere the app goes home.
    final onTown = _router.routeInformationProvider.value.uri.path == townPath;
    void reload(String code) {
      _requestedLanguageCode = code;
      if (onTown) _pendingGoHome = false;
      unawaited(_load(goHome: !onTown));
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
    if (had != null) return had;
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
      pictures: ScenePictures(
        pairs: l.course.pairs,
        bundle: p.bundle,
        still: reduce,
      ),
      storage: l.storage.space,
      reduceMotion: reduce,
      entitlements: p.entitlements,
      filePicker: p.filePicker,
      bookFiles: p.bookFiles,
      webPages: p.webPages,
    );
    final modules = coquiModules(
      switches: widget.switches,
      bookImageUrl: (path) => bookImageUrl(p.contentBase, path),
      entitlements: p.entitlements,
      voiceTest: l.voiceTest,
      mapOverlayOpacity: _courseTurnController,
      animateMapColdLoad: _animateInitialLoadArrival,
    );
    _modules = modules;
    _nav.answers = (route) {
      // a story the course does not have is not an address of the app
      if (route is StoryRoute && l.course.meta(route.id) == null) return false;
      return modules.any((m) => m.screenFor(route, s) != null);
    };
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
    builder: (context, child) {
      _cachedMotion = NocheMotion.of(context);
      return AnnotatedRegion<SystemUiOverlayStyle>(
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
      );
    },
  );
}

/// The app's one page: the Town, and the parts in its place. Each of the two is made the first time its address shows,
/// then kept: the Town stays alive while a part is open, and a part while the Town shows.
class _Screens extends StatefulWidget {
  const _Screens({required this.app, required this.address});

  final _CoquiAppState app;
  final Uri address;

  @override
  State<_Screens> createState() => _ScreensState();
}

class _ScreensState extends State<_Screens>
    with SingleTickerProviderStateMixin {
  final GlobalKey _loadingKey = GlobalKey();
  final GlobalKey _failedKey = GlobalKey();

  late ({_Start state, int generation}) _phase = widget.app._start.value;
  _Start? _lastBuiltState;
  _Start? _outgoingState;
  NocheMotionData _motion = NocheMotion.normal;
  NocheMotionData _outgoingMotion = NocheMotion.normal;
  bool _townMade = false;
  bool _partsMade = false;

  late final AnimationController _outgoingController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_handleOutgoingStatus);

  AppRoute get _route => routeOf(widget.address) ?? homeRoute;
  bool get _onTown => _route == homeRoute;

  @override
  void initState() {
    super.initState();
    _arrive();
    widget.app._start.addListener(_onStartChanged);
  }

  // The navigator hears of every address, in every phase. The parts are loaded
  // when an address of theirs first shows, so a launch on the Town fetches
  // nothing of theirs.
  void _arrive() {
    widget.app._nav.arrive(_route);
    if (_onTown) {
      _townMade = true;
    } else {
      _partsMade = true;
      widget.app._ensureLegacyLoaded();
    }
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
      oldWidget.app._start.removeListener(_onStartChanged);
      widget.app._start.addListener(_onStartChanged);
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
    widget.app._start.removeListener(_onStartChanged);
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
      final fromState = _lastBuiltState ?? _phase.state;
      if (next.state != fromState &&
          (fromState == _Start.loading || fromState == _Start.failed)) {
        _outgoingState = fromState;
        _outgoingMotion = _motion;
        _outgoingController.duration = _outgoingMotion.quick;
        _outgoingController.forward(from: 0.0);
      } else if (next.state == _outgoingState) {
        _outgoingState = null;
        _outgoingController.value = 1.0;
      }
      _phase = next;
    });
  }

  void _goHome() => widget.app._nav.go(homeRoute);

  Widget _buildSurface(_Start state, int generation) => switch (state) {
    _Start.loading => ShellLoading(key: _loadingKey),
    _Start.failed => LoadFailed(
      key: _failedKey,
      onRetry: () => unawaited(widget.app._load()),
      onHome: _goHome,
    ),
    _Start.ready => Builder(
      builder: (context) {
        final s = widget.app._servicesFor(context);
        return AnimatedBuilder(
          animation: widget.app._courseTurnBlocking,
          builder: (context, child) {
            final blocking = widget.app._courseTurnBlocking.value;
            return IgnorePointer(
              ignoring: blocking,
              child: ExcludeSemantics(excluding: blocking, child: child),
            );
          },
          child: Material(
            type: MaterialType.transparency,
            child: WelcomeGate(
              key: ValueKey('course:$generation'),
              services: s,
              child: AppShell(
                key: ValueKey('shell:$generation'),
                services: s,
                modules: widget.app._modules!,
                nav: widget.app._nav,
                // home while the Town shows, so no lesson goes on under it
                route: _route,
                animateLoadArrival: widget.app._animateInitialLoadArrival,
                courseTurnOpacity: widget.app._courseTurnController,
                homeName: widget.app._names.town(s.course.language),
              ),
            ),
          ),
        );
      },
    ),
  };

  Widget _buildParts() {
    _lastBuiltState = _phase.state;
    final active = _buildSurface(_phase.state, _phase.generation);
    final surfaces = AnimatedBuilder(
      animation: _outgoingController,
      child: active,
      builder: (context, activeChild) {
        final outgoingState = _outgoingState;
        final Widget? outgoing =
            outgoingState != null && _outgoingController.value < 1.0
            ? Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Opacity(
                      opacity:
                          (1.0 -
                                  _outgoingMotion.exit.transform(
                                    _outgoingController.value,
                                  ))
                              .clamp(0.0, 1.0),
                      child: _buildSurface(outgoingState, _phase.generation),
                    ),
                  ),
                ),
              )
            : null;
        return Stack(fit: StackFit.expand, children: [activeChild!, ?outgoing]);
      },
    );
    // While the parts load, or have failed, there is no [AppShell]: the
    // phone's back goes to the Town from here. Once they are ready the shell
    // answers it, and this does nothing.
    final guard = !_onTown && _phase.state != _Start.ready;
    return PopScope(
      canPop: !guard,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && guard) _goHome();
      },
      child: surfaces,
    );
  }

  Widget _buildTown() => Material(
    type: MaterialType.transparency,
    child: TownHostScreen(
      platform: widget.app.widget.platform,
      switches: widget.app.widget.switches,
      nav: widget.app._nav,
      rng: widget.app._rng,
      welcome: widget.app._welcome,
      ensureStorageAndStores: widget.app._ensureStorageAndStores,
      active: _onTown,
      requestedPackCode: _onTown
          ? widget.address.queryParameters['pack']
          : null,
      onPackRequestApplied: widget.app._dropPackQuery,
      onActiveClipsChanged: widget.app._onActiveTownClipsChanged,
    ),
  );

  Widget _layer(Key key, {required bool shown, required Widget child}) =>
      KeyedSubtree(
        key: key,
        child: Offstage(
          offstage: !shown,
          child: TickerMode(
            enabled: shown,
            child: ExcludeFocus(excluding: !shown, child: child),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (_townMade) _layer(_townLayerKey, shown: _onTown, child: _buildTown()),
      if (_partsMade)
        _layer(_partsLayerKey, shown: !_onTown, child: _buildParts()),
    ],
  );
}
