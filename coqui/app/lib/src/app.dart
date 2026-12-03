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
import 'package:app/src/switches.dart';
import 'package:app/src/town_bench_metrics.dart';
import 'package:app/src/town_bench_screen.dart';
import 'package:app/src/town_host_screen.dart';
import 'package:app/src/voice_test_data.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:flutter/services.dart' show SystemChrome, SystemUiOverlayStyle;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:app/src/loading.dart'
    show
        LoadFailed,
        ShellLoading,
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
    this.allowTownBench,
  });

  final AppPlatform platform;
  final AppSwitches switches;
  final String? initialLocation;
  final bool? allowTownBench;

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
  Future<({AppStorage storage, ProgressStores stores})>? _storageAndStores;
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
  // The `palabras` map of the profile whose old "Add a word" words were last migrated: a profile import gives the store a
  // new one, every other save keeps it.
  Object? _migratedProfile;
  bool _syncingLanguageSetting = false;
  bool _pendingGoToMap = false;

  static const _page = ValueKey('coqui');

  bool get _townBenchEnabled =>
      widget.allowTownBench ?? townBenchAllowed(switches: widget.switches);

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(nocheSystemUiStyle);
    _router = GoRouter(
      initialLocation: widget.initialLocation ?? townPath,
      redirect: (context, state) {
        if (state.uri.path == townBenchPath) {
          return _townBenchEnabled ? null : addressOf(const TabRoute(startTab));
        }
        if (state.uri.path == '/' || state.uri.path.isEmpty) {
          return townPath;
        }
        if (state.uri.path == townPath) {
          return null;
        }
        return routeOf(state.uri) == null
            ? addressOf(const TabRoute(startTab))
            : null;
      },
      routes: [
        GoRoute(
          path: townPath,
          pageBuilder: (context, state) => NoTransitionPage(
            key: const ValueKey('town-primary'),
            child: Material(
              type: MaterialType.transparency,
              child: TownHostScreen(
                platform: widget.platform,
                switches: widget.switches,
                nav: _nav,
                rng: _rng,
                ensureStorageAndStores: _ensureStorageAndStores,
                requestedPackCode: state.uri.queryParameters['pack'],
                onOpenLegacyApp: () =>
                    _router.go(addressOf(const TabRoute(startTab))),
                onOpenBench: _townBenchEnabled
                    ? () => _router.go(townBenchPath)
                    : null,
                onActiveClipsChanged: _onActiveTownClipsChanged,
              ),
            ),
          ),
        ),
        GoRoute(
          path: townBenchPath,
          pageBuilder: (context, state) => NoTransitionPage(
            key: const ValueKey('town-bench'),
            child: TownBenchScreen(
              bundle: widget.platform.bundle,
              appInfo: widget.platform.info,
              config: TownBenchConfig.fromQuery(state.uri.queryParameters),
              onClose: () => _router.go(addressOf(const TabRoute(startTab))),
            ),
          ),
        ),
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

  Future<({AppStorage storage, ProgressStores stores})>
  _ensureStorageAndStores() async {
    final existingStorage = _storage;
    final existingStores = _stores;
    if (existingStorage != null && existingStores != null) {
      final storage = await existingStorage;
      return (storage: storage, stores: existingStores);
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
    // the site's files, with the preview content merged in (previa.dart)
    final course = ContentCatalog(
      previaFetch(widget.platform.fetch, widget.platform.previa ?? noPrevia),
    );
    await course.load();
    return course;
  }

  // The start (and language switch): the storage, ProgressStores on it, the chosen course (before the first screen,
  // which needs it), the voice test's lines, the call, and the language's own progress store and clip player.
  Future<void> _load({bool goToMap = false}) async {
    _legacyStarted = true;
    final ticket = ++_loadTicket;
    _pendingGoToMap = _pendingGoToMap || goToMap;
    final isCourseTurn =
        goToMap && _loaded != null && _start.value.state == _Start.ready;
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
      final shouldGoToMap = _pendingGoToMap;
      _pendingGoToMap = false;
      if (shouldGoToMap &&
          !_nav.isLeavingLesson &&
          routeOf(_router.routeInformationProvider.value.uri) !=
              const TabRoute(startTab)) {
        _nav.go(const TabRoute(startTab));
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

  // Course words in the old "Add a word" list (`db.extra`) become added words, so Repaso serves them.
  void _migrateLegacyExtra(CourseCatalog course, PalabrasStore progress) {
    progress.migrateLegacyExtra(_courseWords(course));
    _migratedProfile = progress.raw['palabras'];
  }

  void _onProgressChanged(void _) {
    if (!mounted || _syncingLanguageSetting) return;
    final loaded = _loaded;
    if (!_legacyStarted || loaded == null) return;
    // Only a replaced profile (an import) is migrated again, not every save: a word typed in the add box goes through
    // `progress.add` into the same list and must not vanish from the box while it is open; it moves at the next load.
    if (!identical(loaded.progress.raw['palabras'], _migratedProfile)) {
      _migrateLegacyExtra(loaded.course, loaded.progress);
    }
    final currentPath = _router.routeInformationProvider.value.uri.path;
    if (currentPath == townPath || currentPath == townBenchPath) return;
    final stores = _stores;
    if (stores == null) return;
    final sharedCode = stores.currentLanguageCode;
    if (_requestedLanguageCode != null &&
        sharedCode != _requestedLanguageCode) {
      unawaited(_load(goToMap: true));
      return;
    }
    final storeSetting = loaded.progress.setting(_languageSettingKey);
    if (storeSetting != _activeStoreLanguageSetting) {
      _activeStoreLanguageSetting = storeSetting;
      if (storeSetting is String &&
          _isValidLanguageCode(storeSetting) &&
          storeSetting != _requestedLanguageCode &&
          storeSetting != loaded.course.language.code) {
        _requestedLanguageCode = storeSetting;
        _syncingLanguageSetting = true;
        try {
          stores.currentLanguageCode = storeSetting;
        } finally {
          _syncingLanguageSetting = false;
        }
        unawaited(_load(goToMap: true));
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

/// The page for one address: the start's state, then the app.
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

  late final AnimationController _outgoingController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_handleOutgoingStatus);

  @override
  void initState() {
    super.initState();
    widget.app._ensureLegacyLoaded();
    widget.app._start.addListener(_onStartChanged);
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

  Widget _buildSurface(_Start state, int generation) => switch (state) {
    _Start.loading => ShellLoading(key: _loadingKey),
    _Start.failed => LoadFailed(
      key: _failedKey,
      onRetry: () => unawaited(widget.app._load()),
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
                route: routeOf(widget.address) ?? const TabRoute(startTab),
                animateLoadArrival: widget.app._animateInitialLoadArrival,
                courseTurnOpacity: widget.app._courseTurnController,
              ),
            ),
          ),
        );
      },
    ),
  };

  @override
  Widget build(BuildContext context) {
    _lastBuiltState = _phase.state;
    final active = _buildSurface(_phase.state, _phase.generation);

    return AnimatedBuilder(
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
  }
}
