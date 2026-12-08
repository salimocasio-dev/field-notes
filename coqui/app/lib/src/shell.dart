/// The tabs, the tab bar and the lesson screens.
library;

import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:app/src/addresses.dart';
import 'package:app/src/motion.dart';
import 'package:app/src/navigator.dart';
import 'package:app/src/orientation.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// Stable shell-owned keys for mounted tabs, route screens, and shell chrome.
abstract final class ShellKeys {
  /// Mounted tab wrapper for [tabId] (inside `Offstage` and the tab's own
  /// `KeyedSubtree`, so `find.byKey(ShellKeys.tab(id))` matches the visible
  /// tab across language switches without affecting epoch-based state reset).
  static ValueKey<String> tab(String tabId) => ValueKey('shell-tab:$tabId');

  /// Mounted non-tab route wrapper for [route] (inside `Directionality` and
  /// the epoch `KeyedSubtree`, so `Directionality.of` reflects the reading
  /// direction given to the route screen). Because the outer `KeyedSubtree`
  /// already keys on `lesson:$_epoch:${addressOf(route)}`, keying this inner
  /// wrapper on `addressOf(route)` preserves identical remount behavior.
  static ValueKey<String> route(AppRoute route) =>
      ValueKey('shell-route:${addressOf(route)}');

  /// Floating bottom tab bar wrapper.
  static const ValueKey<String> tabBar = ValueKey('tab-bar');

  /// Root ground `ColoredBox` behind the shell stack.
  static const ValueKey<String> ground = ValueKey('shell-ground');

  /// `Transform.translate` wrapping the floating [NocheTabBar].
  static const ValueKey<String> tabBarMotion = ValueKey('shell-tab-bar-motion');

  /// `Transform.translate` wrapping the kept-alive tab [tabId].
  static ValueKey<String> tabMotion(String tabId) =>
      ValueKey('shell-tab-motion:$tabId');

  /// `Opacity` wrapping the kept-alive tab [tabId].
  static ValueKey<String> tabOpacity(String tabId) =>
      ValueKey('shell-tab-opacity:$tabId');
}

enum _TabBarPhase { hidden, loadArrival, shown, sinking, rising }

bool _isNochePageRoute(AppRoute route) =>
    route is PlaceRoute || route is StoryRoute || route is CallRoute;

class _ShellNavigatorHost extends StatefulWidget {
  const _ShellNavigatorHost({
    super.key,
    required this.navigatorKey,
    required this.pages,
    required this.onDidRemovePage,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final List<Page<Object?>> pages;
  final void Function(Page<Object?> page) onDidRemovePage;

  @override
  State<_ShellNavigatorHost> createState() => _ShellNavigatorHostState();
}

class _ShellNavigatorHostState extends State<_ShellNavigatorHost> {
  late final HeroController _heroController = HeroController();

  @override
  void dispose() {
    _heroController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: widget.navigatorKey,
    pages: widget.pages,
    observers: [_heroController],
    onDidRemovePage: widget.onDidRemovePage,
  );
}

/// What the tab bar writes, and how it is written: the tabs' names by [NocheTabs.order] (the centre is home's), their
/// script and language, and the direction the language is read in.
typedef ShellTabs = ({
  Map<String, String> names,
  String script,
  String languageCode,
  TextDirection direction,
});

/// The bar of [language], whose centre goes by [homeName].
ShellTabs shellTabsOf(Language language, String homeName) => (
  names: {...language.tabNames, NocheTabs.map: homeName},
  script: language.script,
  languageCode: language.code,
  direction: language.uiTextDirection,
);

// The tab of the bar that shows [tabId]: home is the centre one.
String _slotOf(String tabId) => tabId == homeTab ? NocheTabs.map : tabId;

/// The app's screens for the address [route]: the five tabs over one floating tab bar, each kept alive once it has been
/// shown; or a lesson (story, Repaso, level check, book, call, voice test) over everything, full screen, the tab bar
/// hidden. There is one for the app's whole life.
///
/// The centre tab is [home]; the other four, and every screen, are the parts' ([modules], on [services]). The parts may
/// not be there: before they are loaded, after they failed, and while a language changes, none of their tabs or screens
/// is made and [cover] shows in their place. Home and the languages sheet ([languages]) need no part.
///
/// A tab is built the first time it is shown, so that nothing a tab does at its start happens before it is opened
/// (Hablar's open call card loads the call's voice library, as the old page's `precarga` does when Hablar shows it).
/// The tabs that are not shown are offstage, their tickers stopped. New [services] or [modules] drop the parts' tabs
/// and screens; home stays as it is.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.nav,
    required this.route,
    required this.home,
    required this.tabs,
    required this.haptics,
    this.reduceMotion = false,
    this.services,
    this.modules = const [],
    this.languages,
    this.cover,
    this.animateLoadArrival = false,
  });

  final ShellNavigator nav;

  /// What the address says to show.
  final AppRoute route;

  /// The centre tab. No module's tab fills its place.
  final Widget home;

  /// What the tab bar writes.
  final ShellTabs tabs;

  final Haptics haptics;
  final bool reduceMotion;

  /// What the parts run on: null until their course is loaded.
  final Services? services;

  /// The parts.
  final List<FeatureModule> modules;

  /// The languages sheet, for [LanguagesRoute].
  final Widget? languages;

  /// What the parts show while they load or after they failed: over the tabs and any screen of theirs, under the tab
  /// bar. Never over home.
  final Widget? cover;

  /// Whether the initial mount animates load arrival (tab fade + tab bar rise).
  final bool animateLoadArrival;

  @override
  State<AppShell> createState() => _AppShellState();
}

/// Whether [route] is a lesson screen that follows the course language's
/// reading direction (e.g. RTL for Arabic), rather than the English shell
/// chrome (tabs, tab bar, sheets, and place overview) which stays LTR.
bool isLessonRoute(AppRoute route) => switch (route) {
  StoryRoute() ||
  ReviewRoute() ||
  LevelCheckRoute() ||
  StageExamRoute() ||
  BookRoute() ||
  CallRoute() ||
  VideoRoute() ||
  VoiceTestRoute() => true,
  TabRoute() ||
  PlaceRoute() ||
  LanguagesRoute() ||
  PlansRoute() ||
  ImportRoute() ||
  AddWordRoute() ||
  PlaylistRoute() ||
  VideosRoute() => false,
};

/// Whether [route] is a sheet drawn over a tab that stays on screen behind
/// it: the languages sheet (over the tab it was opened from) and the
/// add-word sheet (over Palabras).
bool keepsTabBehind(AppRoute route) =>
    route is LanguagesRoute || route is AddWordRoute;

class _AppShellState extends State<AppShell> with TickerProviderStateMixin {
  final Map<String, WidgetBuilder> _tabs = {};
  final Map<AppRoute, Widget> _pageWidgets = {};
  int _epoch = 0;

  late AppRoute _resolvedRoute;
  List<AppRoute> _navStack = const [];
  AppRoute? _overlayRoute;
  late String _activeTab;
  String? _outgoingTab;
  bool _homeMade = false;
  // whether a screen in the navigator below answers the phone's back itself
  bool _innerHandlesPop = false;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  NocheFollowSide _tabFollowSide = NocheFollowSide.end;
  NocheMotionData _tabFollowMotion = NocheMotion.normal;

  late final AnimationController _tabFollowController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_handleTabFollowStatus);

  late final AnimationController _tabBarController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_handleTabBarStatus);

  late final AnimationController _groundController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  );

  late final AnimationController _loadArrivalController = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  );

  _TabBarPhase _tabBarPhase = _TabBarPhase.shown;
  NocheMotionData _tabBarMotion = NocheMotion.normal;
  double _sinkFromDy = 0.0;
  double _sinkFromOpacity = 1.0;
  double _riseFromDy = ShellMotion.tabBarSinkDistance;
  double _riseFromOpacity = 0.0;

  Color _fromGround = NocheColors.ground;
  Color _toGround = NocheColors.ground;
  NocheMotionData _groundMotion = NocheMotion.normal;

  NocheMotionData _loadArrivalMotion = NocheMotion.normal;

  bool _initialized = false;
  bool _lastHasScreen = false;
  bool _lastShowsTabBar = true;

  @override
  void initState() {
    super.initState();
    _resolvedRoute = widget.nav.arrive(widget.route);
    _activeTab = _slot;
  }

  // The tab shown, or the one under the screen shown.
  String get _slot {
    final route = _resolvedRoute;
    return _slotOf(route is TabRoute ? route.tab : widget.nav.origin);
  }

  // Whether home is what is seen, by itself or under the languages sheet.
  bool get _homeSeen =>
      (_resolvedRoute is TabRoute || _resolvedRoute is LanguagesRoute) &&
      _slot == NocheTabs.map;

  bool get _hasScreen => _navStack.isNotEmpty || _overlayRoute != null;

  bool get _showsTabBar {
    final route = _resolvedRoute;
    // without the parts no screen of theirs is made: a tab or a place keeps
    // the bar over the cover, a lesson takes the whole screen
    if (widget.services == null) {
      return route is TabRoute || route is PlaceRoute;
    }
    return !_hasScreen || (route is PlaceRoute && _overlayRoute == null);
  }

  NocheMotionData _motionOf(BuildContext context) =>
      resolveShellMotion(context, serviceReduceMotion: widget.reduceMotion);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    final motion = _motionOf(context);
    _syncRouteLayout();
    final showsTabBar = _showsTabBar;
    _lastHasScreen = _hasScreen;
    _lastShowsTabBar = showsTabBar;

    _fromGround = _toGround = isLessonRoute(_resolvedRoute)
        ? NocheColors.lessonGround
        : NocheColors.ground;
    _groundMotion = motion;
    _groundController.value = 1.0;

    if (!showsTabBar) {
      _tabBarPhase = _TabBarPhase.hidden;
      _tabBarMotion = motion;
      _tabBarController.value = 1.0;
    } else if (widget.animateLoadArrival) {
      _tabBarPhase = _TabBarPhase.loadArrival;
      _tabBarMotion = motion;
      _tabBarController.duration = ShellMotion.loadTabBarDelay + motion.pageIn;
      _tabBarController.forward(from: 0.0);
    } else {
      _tabBarPhase = _TabBarPhase.shown;
      _tabBarMotion = motion;
      _tabBarController.value = 1.0;
    }

    if (widget.animateLoadArrival) {
      _loadArrivalMotion = motion;
      _loadArrivalController.duration = motion.pageIn;
      _loadArrivalController.forward(from: 0.0);
    } else {
      _loadArrivalMotion = motion;
      _loadArrivalController.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final partsChanged =
        !identical(oldWidget.services, widget.services) ||
        oldWidget.modules != widget.modules;
    if (partsChanged) {
      _tabs.clear();
      _pageWidgets.clear();
      _epoch++;
    }

    if (widget.route != oldWidget.route || partsChanged) {
      _resolvedRoute = widget.nav.arrive(widget.route);
    }
    _syncRouteLayout();

    final oldHasScreen = _lastHasScreen;
    final oldShowsTabBar = _lastShowsTabBar;
    final oldTab = _activeTab;

    final newHasScreen = _hasScreen;
    final newShowsTabBar = _showsTabBar;
    final newTab = _slot;

    _lastHasScreen = newHasScreen;
    _lastShowsTabBar = newShowsTabBar;

    final motion = _motionOf(context);
    final nextGround = isLessonRoute(_resolvedRoute)
        ? NocheColors.lessonGround
        : NocheColors.ground;

    if (!oldHasScreen && !newHasScreen && newTab != oldTab) {
      final oldIdx = tabIds.indexOf(oldTab);
      final newIdx = tabIds.indexOf(newTab);
      _outgoingTab = oldTab;
      _tabFollowSide = newIdx > oldIdx
          ? NocheFollowSide.end
          : NocheFollowSide.start;
      _tabFollowMotion = motion;
      _tabFollowController.duration = motion.followAfter + motion.move;
      _tabFollowController.forward(from: 0.0);
      _activeTab = newTab;
    } else if (newTab != oldTab) {
      _outgoingTab = null;
      _tabFollowController.value = 1.0;
      _activeTab = newTab;
    } else if (newHasScreen && !keepsTabBehind(_resolvedRoute)) {
      _outgoingTab = null;
      _tabFollowController.value = 1.0;
    }

    if (nextGround != _toGround) {
      _fromGround = _currentGroundColor();
      _toGround = nextGround;
      _groundMotion = motion;
      _groundController.duration = nextGround == NocheColors.lessonGround
          ? motion.pageIn
          : motion.pageOut;
      _groundController.forward(from: 0.0);
    }

    if (newShowsTabBar != oldShowsTabBar) {
      if (!newShowsTabBar) {
        _sinkFromDy = _currentTabBarDy();
        _sinkFromOpacity = _currentTabBarOpacity();
        _tabBarPhase = _TabBarPhase.sinking;
        _tabBarMotion = motion;
        _tabBarController.duration = motion.pageOut;
        _tabBarController.forward(from: 0.0);
      } else {
        final sinkDistance = motion.reduced
            ? 0.0
            : ShellMotion.tabBarSinkDistance;
        _riseFromDy = _tabBarPhase == _TabBarPhase.hidden
            ? sinkDistance
            : _currentTabBarDy();
        _riseFromOpacity = _tabBarPhase == _TabBarPhase.hidden
            ? 0.0
            : _currentTabBarOpacity();
        _tabBarPhase = _TabBarPhase.rising;
        _tabBarMotion = motion;
        _tabBarController.duration = motion.followAfter + motion.move;
        _tabBarController.forward(from: 0.0);
      }
    }
  }

  void _handleTabFollowStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _outgoingTab != null &&
        mounted) {
      setState(() {
        _outgoingTab = null;
      });
    }
  }

  void _handleTabBarStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    if (_tabBarPhase == _TabBarPhase.sinking) {
      setState(() {
        _tabBarPhase = _TabBarPhase.hidden;
      });
    } else if (_tabBarPhase == _TabBarPhase.rising ||
        _tabBarPhase == _TabBarPhase.loadArrival) {
      setState(() {
        _tabBarPhase = _TabBarPhase.shown;
      });
    }
  }

  @override
  void dispose() {
    _tabFollowController
      ..removeStatusListener(_handleTabFollowStatus)
      ..dispose();
    _tabBarController
      ..removeStatusListener(_handleTabBarStatus)
      ..dispose();
    _groundController.dispose();
    _loadArrivalController.dispose();
    super.dispose();
  }

  Color _currentGroundColor() =>
      Color.lerp(
        _fromGround,
        _toGround,
        _groundMotion.enter.transform(_groundController.value),
      ) ??
      _toGround;

  double _currentTabBarDy() {
    switch (_tabBarPhase) {
      case _TabBarPhase.hidden:
        return _tabBarMotion.reduced ? 0.0 : ShellMotion.tabBarSinkDistance;
      case _TabBarPhase.shown:
        return 0.0;
      case _TabBarPhase.loadArrival:
        if (_tabBarMotion.reduced) return 0.0;
        final totalUs = (ShellMotion.loadTabBarDelay + _tabBarMotion.pageIn)
            .inMicroseconds
            .toDouble();
        final elapsedUs = _tabBarController.value * totalUs;
        final delayUs = ShellMotion.loadTabBarDelay.inMicroseconds.toDouble();
        if (elapsedUs <= delayUs) return ShellMotion.tabBarSinkDistance;
        final posUs = _tabBarMotion.pageIn.inMicroseconds.toDouble();
        final raw = posUs <= 0
            ? 1.0
            : ((elapsedUs - delayUs) / posUs).clamp(0.0, 1.0);
        final p = _tabBarMotion.enter.transform(raw);
        return ShellMotion.tabBarSinkDistance * (1.0 - p);
      case _TabBarPhase.sinking:
        if (_tabBarMotion.reduced) return 0.0;
        final p = _tabBarMotion.exit.transform(_tabBarController.value);
        return lerpDouble(_sinkFromDy, ShellMotion.tabBarSinkDistance, p) ??
            ShellMotion.tabBarSinkDistance;
      case _TabBarPhase.rising:
        if (_tabBarMotion.reduced) return 0.0;
        final totalUs = (_tabBarMotion.followAfter + _tabBarMotion.move)
            .inMicroseconds
            .toDouble();
        final elapsedUs = _tabBarController.value * totalUs;
        final delayUs = _tabBarMotion.followAfter.inMicroseconds.toDouble();
        if (elapsedUs <= delayUs) return _riseFromDy;
        final moveUs = _tabBarMotion.move.inMicroseconds.toDouble();
        final raw = moveUs <= 0
            ? 1.0
            : ((elapsedUs - delayUs) / moveUs).clamp(0.0, 1.0);
        final p = _tabBarMotion.enter.transform(raw);
        return lerpDouble(_riseFromDy, 0.0, p) ?? 0.0;
    }
  }

  double _currentTabBarOpacity() {
    switch (_tabBarPhase) {
      case _TabBarPhase.hidden:
        return 0.0;
      case _TabBarPhase.shown:
        return 1.0;
      case _TabBarPhase.loadArrival:
        final totalUs = (ShellMotion.loadTabBarDelay + _tabBarMotion.pageIn)
            .inMicroseconds
            .toDouble();
        final elapsedUs = _tabBarController.value * totalUs;
        final delayUs = ShellMotion.loadTabBarDelay.inMicroseconds.toDouble();
        if (elapsedUs <= delayUs) return 0.0;
        final opUs = _tabBarMotion.move.inMicroseconds.toDouble();
        final raw = opUs <= 0
            ? 1.0
            : ((elapsedUs - delayUs) / opUs).clamp(0.0, 1.0);
        return _tabBarMotion.enter.transform(raw).clamp(0.0, 1.0);
      case _TabBarPhase.sinking:
        final p = _tabBarMotion.exit.transform(_tabBarController.value);
        return (lerpDouble(_sinkFromOpacity, 0.0, p) ?? 0.0).clamp(0.0, 1.0);
      case _TabBarPhase.rising:
        final totalUs = (_tabBarMotion.followAfter + _tabBarMotion.move)
            .inMicroseconds
            .toDouble();
        final elapsedUs = _tabBarController.value * totalUs;
        final delayUs = _tabBarMotion.followAfter.inMicroseconds.toDouble();
        if (elapsedUs <= delayUs) return _riseFromOpacity;
        final quickUs = _tabBarMotion.quick.inMicroseconds.toDouble();
        final raw = quickUs <= 0
            ? 1.0
            : ((elapsedUs - delayUs) / quickUs).clamp(0.0, 1.0);
        final p = _tabBarMotion.enter.transform(raw);
        return (lerpDouble(_riseFromOpacity, 1.0, p) ?? 1.0).clamp(0.0, 1.0);
    }
  }

  // The parts' tab [slot]; the centre is home's, whatever the modules have.
  WidgetBuilder? _tab(String slot) {
    final services = widget.services;
    if (services == null || slot == NocheTabs.map) return null;
    final had = _tabs[slot];
    if (had != null) return had;
    for (final m in widget.modules) {
      final t = m.tab(services);
      if (t != null && t.id == slot) return _tabs[slot] = t.builder;
    }
    return null;
  }

  Widget? _screenFor(AppRoute route) {
    final services = widget.services;
    if (services == null) return null;
    for (final m in widget.modules) {
      final w = m.screenFor(route, services);
      if (w != null) return w;
    }
    return null;
  }

  Widget? _pageWidget(AppRoute route) {
    if (_pageWidgets.containsKey(route)) return _pageWidgets[route];
    final built = _screenFor(route);
    if (built != null) _pageWidgets[route] = built;
    return built;
  }

  // The place a screen was opened from, when it can be made.
  PlaceRoute? _parentPlace() {
    final place = widget.nav.originPlace;
    return place != null && _pageWidget(place) != null ? place : null;
  }

  void _syncRouteLayout() {
    final route = _resolvedRoute;
    if (_homeSeen) _homeMade = true;
    if (route is TabRoute) {
      _navStack = const [];
      _overlayRoute = null;
    } else if (route is LanguagesRoute) {
      _navStack = [?_parentPlace()];
      _overlayRoute = widget.languages == null ? null : route;
    } else if (_isNochePageRoute(route) && _pageWidget(route) != null) {
      final parent = route is PlaceRoute ? null : _parentPlace();
      _navStack = [?parent, route];
      _overlayRoute = null;
    } else if (_screenFor(route) != null) {
      _navStack = [?_parentPlace()];
      _overlayRoute = route;
    } else {
      _navStack = const [];
      _overlayRoute = null;
    }
    _pageWidgets.removeWhere((r, _) => !_navStack.contains(r));
  }

  void _handleDidRemovePage(Page<Object?> page) {
    if (_navStack.isEmpty) return;
    final topKey = ValueKey<String>(
      'page:$_epoch:${addressOf(_navStack.last)}',
    );
    if (page.key == topKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _navStack.isNotEmpty &&
            ValueKey<String>('page:$_epoch:${addressOf(_navStack.last)}') ==
                page.key) {
          widget.nav.back();
        }
      });
    }
  }

  void _onTab(String id) {
    widget.haptics.tick(); // app.html, ver: tick()
    widget.nav.go(TabRoute(id));
  }

  bool _onNavigation(NavigationNotification notification) {
    if (notification.canHandlePop != _innerHandlesPop) {
      setState(() => _innerHandlesPop = notification.canHandlePop);
    }
    return false;
  }

  // [cover] over the tab area, told of the bar so that its buttons stay above it.
  Widget _covering(BuildContext context, Widget cover) {
    final media = MediaQuery.of(context);
    final under = _showsTabBar ? NocheSize.aboveTabBar : 0.0;
    return KeyedSubtree(
      key: const ValueKey('shell-cover'),
      child: MediaQuery(
        data: media.copyWith(
          padding: media.padding.copyWith(bottom: media.padding.bottom + under),
        ),
        child: cover,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final route = _resolvedRoute;
    final navStack = _navStack;
    final overlayRoute = _overlayRoute;
    final hasScreen = _hasScreen;
    final tab = _slot;
    final isSheet = overlayRoute is LanguagesRoute;
    final selectedTab = route is PlaceRoute && overlayRoute == null
        ? NocheTabs.map
        : tab;
    _tab(tab);
    final isHome = route == homeRoute;
    final tabs = widget.tabs;
    final lessonDirection =
        widget.services?.course.language.uiTextDirection ?? tabs.direction;
    final baseSign = _tabFollowSide == NocheFollowSide.end ? 1.0 : -1.0;
    final sign = tabs.direction == TextDirection.rtl ? -baseSign : baseSign;
    final isSinkingTabBar = _tabBarPhase == _TabBarPhase.sinking;
    final cover = _homeSeen ? null : widget.cover;
    // home has nothing to show under a screen whose parts are not there
    final waiting = widget.services == null && !_homeSeen;

    final tabsLayer = AnimatedBuilder(
      animation: _loadArrivalController,
      builder: (context, child) => Opacity(
        opacity: _loadArrivalController.value >= 1.0
            ? 1.0
            : _loadArrivalMotion.enter
                  .transform(_loadArrivalController.value)
                  .clamp(0.0, 1.0),
        child: child,
      ),
      child: AnimatedBuilder(
        animation: _tabFollowController,
        builder: (context, _) {
          final totalUs = (_tabFollowMotion.followAfter + _tabFollowMotion.move)
              .inMicroseconds
              .toDouble();
          final elapsedUs = _tabFollowController.value * totalUs;
          final isFollowing =
              _outgoingTab != null &&
              _tabFollowController.value < 1.0 &&
              !hasScreen;

          return Stack(
            fit: StackFit.expand,
            children: [
              for (final id in tabIds)
                if (id == NocheTabs.map ? _homeMade : _tabs[id] != null)
                  () {
                    final bool isOffstage;
                    final bool isPassive;
                    final bool isTicking;
                    final double dx;
                    final double opacity;

                    if (isFollowing && id == _outgoingTab) {
                      final pressUs = _tabFollowMotion.press.inMicroseconds
                          .toDouble();
                      final tOut = pressUs <= 0
                          ? 1.0
                          : (elapsedUs / pressUs).clamp(0.0, 1.0);
                      if (tOut < 1.0) {
                        isOffstage = false;
                        isPassive = true;
                        isTicking = false;
                        dx = 0.0;
                        opacity = (1.0 - _tabFollowMotion.exit.transform(tOut))
                            .clamp(0.0, 1.0);
                      } else {
                        isOffstage = true;
                        isPassive = true;
                        isTicking = false;
                        dx = 0.0;
                        opacity = 0.0;
                      }
                    } else if (id == tab) {
                      isOffstage =
                          waiting ||
                          (overlayRoute != null &&
                              !keepsTabBehind(overlayRoute));
                      isPassive = false;
                      isTicking = !waiting && overlayRoute == null;
                      if (!isFollowing) {
                        dx = 0.0;
                        opacity = 1.0;
                      } else {
                        final followAfterUs = _tabFollowMotion
                            .followAfter
                            .inMicroseconds
                            .toDouble();
                        final moveUs = _tabFollowMotion.move.inMicroseconds
                            .toDouble();
                        final double pIn;
                        if (elapsedUs <= followAfterUs) {
                          pIn = 0.0;
                        } else if (moveUs <= 0) {
                          pIn = 1.0;
                        } else {
                          final rawIn = ((elapsedUs - followAfterUs) / moveUs)
                              .clamp(0.0, 1.0);
                          pIn = _tabFollowMotion.enter.transform(rawIn);
                        }
                        final effectiveDist = _tabFollowMotion.reduced
                            ? 0.0
                            : _tabFollowMotion.tab;
                        dx = sign * effectiveDist * (1.0 - pIn);
                        opacity = pIn.clamp(0.0, 1.0);
                      }
                    } else {
                      isOffstage = true;
                      isPassive = true;
                      isTicking = false;
                      dx = 0.0;
                      opacity = 1.0;
                    }

                    return KeyedSubtree(
                      // home's key keeps no epoch: new parts do not remount it
                      key: ValueKey(
                        id == NocheTabs.map ? 'tab:home' : 'tab:$_epoch:$id',
                      ),
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Offstage(
                          offstage: isOffstage,
                          child: IgnorePointer(
                            ignoring: isPassive,
                            child: ExcludeSemantics(
                              excluding: isPassive,
                              child: ExcludeFocus(
                                excluding: isPassive || isOffstage,
                                child: TickerMode(
                                  enabled: isTicking,
                                  child: Transform.translate(
                                    key: ShellKeys.tabMotion(id),
                                    offset: Offset(dx, 0),
                                    child: Opacity(
                                      key: ShellKeys.tabOpacity(id),
                                      opacity: opacity,
                                      child: KeyedSubtree(
                                        key: ShellKeys.tab(id),
                                        child: id == NocheTabs.map
                                            ? widget.home
                                            : Builder(builder: _tabs[id]!),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
            ],
          );
        },
      ),
    );

    final routeMotion = _motionOf(context);
    final pages = <Page<Object?>>[
      // one page for the app's life: its key keeps no epoch, so home stays
      NocheShellPage<void>(
        key: const ValueKey('shell-tabs'),
        name: 'tabs',
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        child: tabsLayer,
      ),
      for (final r in navStack)
        NocheShellPage<void>(
          key: ValueKey('page:$_epoch:${addressOf(r)}'),
          name: addressOf(r),
          transitionDuration: routeMotion.pageIn,
          reverseTransitionDuration: routeMotion.pageOut,
          child: Directionality(
            textDirection: isLessonRoute(r)
                ? lessonDirection
                : TextDirection.ltr,
            child: KeyedSubtree(
              key: ShellKeys.route(r),
              child: _pageWidget(r)!,
            ),
          ),
        ),
    ];

    final navigatorHost = NotificationListener<NavigationNotification>(
      onNotification: _onNavigation,
      child: _ShellNavigatorHost(
        key: const ValueKey('shell-nav'),
        navigatorKey: _navigatorKey,
        pages: pages,
        onDidRemovePage: _handleDidRemovePage,
      ),
    );

    final overlayWidget = overlayRoute == null
        ? null
        : isSheet
        ? widget.languages
        : _screenFor(overlayRoute);
    final Widget? screenOverlay = overlayRoute == null || overlayWidget == null
        ? null
        : KeyedSubtree(
            // the sheet stays as it is when the parts change under it
            key: ValueKey(
              isSheet
                  ? 'lesson:languages'
                  : 'lesson:$_epoch:${addressOf(overlayRoute)}',
            ),
            child: Directionality(
              textDirection: isLessonRoute(overlayRoute)
                  ? lessonDirection
                  : TextDirection.ltr,
              child: KeyedSubtree(
                key: ShellKeys.route(overlayRoute),
                child: overlayWidget,
              ),
            ),
          );

    // The one place that answers the phone's back. Home's own screens (the
    // character creator) register with the navigator below, as in Flutter's
    // NavigatorPopHandler; when none of them takes it, home lets it leave.
    return RouteOrientation(
      route: route,
      child: PopScope(
        canPop: isHome && !_innerHandlesPop,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_resolvedRoute == homeRoute) {
            unawaited(_navigatorKey.currentState?.maybePop());
          } else {
            widget.nav.back();
          }
        },
        child: AnimatedBuilder(
          animation: _groundController,
          builder: (context, child) => ColoredBox(
            key: ShellKeys.ground,
            color: _currentGroundColor(),
            child: child,
          ),
          child: AnimatedBuilder(
            animation: _tabBarController,
            child: navigatorHost,
            builder: (context, navHost) {
              final mountTabBar =
                  _tabBarPhase != _TabBarPhase.hidden &&
                  !(_tabBarPhase == _TabBarPhase.sinking &&
                      _tabBarController.value >= 1.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  navHost!,
                  if (!isSheet) ?screenOverlay,
                  if (cover != null) _covering(context, cover),
                  if (isSheet) ?screenOverlay,
                  if (mountTabBar)
                    PositionedDirectional(
                      key: ShellKeys.tabBar,
                      start: 0,
                      end: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        ignoring: isSinkingTabBar,
                        child: ExcludeSemantics(
                          excluding: isSinkingTabBar,
                          child: Transform.translate(
                            key: ShellKeys.tabBarMotion,
                            offset: Offset(0, _currentTabBarDy()),
                            child: Opacity(
                              opacity: _currentTabBarOpacity(),
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: NocheTabBar(
                                  selectedId: selectedTab,
                                  tabNames: tabs.names,
                                  script: tabs.script,
                                  languageCode: tabs.languageCode,
                                  onTap: _onTab,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
