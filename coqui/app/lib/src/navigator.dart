/// Moving between the screens: the shell's [AppNavigator].
library;

import 'dart:async';

import 'package:app/src/addresses.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The shell's [AppNavigator], on go_router. The address is where the app is: a tab's (`#/tab/<id>`) or a lesson's
/// (story, Repaso, level check, book, call, voice test; see `addresses.dart`).
///
/// How the old pages move, kept here:
/// - A tab is switched in place (app.html, ver: `history.replaceState`): switching tabs adds no step to the browser's
///   history, so the browser's back on a tab leaves the app, as a web page would.
/// - A lesson opened from a tab is a new step in the history (the old app left for index.html, cual.html or
///   nivel.html), so the browser's back from it comes back to that tab.
/// - A lesson opened from a lesson (Next story) takes the place of the first, and keeps where the first began
///   (juego.js, origen: kept "while he moves from story to story").
/// - [back] from a lesson returns to the tab that opened it ([origin]), as the lesson's X does (juego.js, salir(origen())).
///   On the web it is the browser's own back, so the history stays as it was before the lesson; when the lesson was
///   not opened from a tab (its address was opened or reloaded as it is), it goes to the map, as the old page's
///   origen() does with no page before it.
/// - [go] to a tab from a lesson (the end screen's Map, Repaso's way back to Palabras) leaves the lesson for that tab.
///   On the web that is the browser's back too; the step behind is not always the tab (Plans, an old story, a lesson
///   that took another's place, nothing), so whatever address the browser answers with, the shell ends on the tab
///   asked for, in place of that step.
/// - A place or the Videos page ([isHub]) is a step above its tab, and a screen opened from it (a story, a call, a
///   video) a step above it: [back] from that screen returns to it, and [back] again to the tab.
/// - [back] on a tab leaves the app.
///
/// Android's system back and the browser's back do what [back] does: the shell wraps the screens in a `PopScope`
/// that calls [back] from a lesson, and the browser's back comes in as the tab's address.
/// A screen other screens open over as new steps, and come back to: a place (`#/lugar/<id>`) and the Videos page
/// (`#/videos`). Its own back returns to the tab that opened it.
bool isHub(AppRoute route) => route is PlaceRoute || route is VideosRoute;

class ShellNavigator implements AppNavigator {
  ShellNavigator({this.historyBack});

  /// The browser's `history.back()`; null where there is no browser history (a phone build, a test).
  final void Function()? historyBack;

  /// The router whose address this navigator moves. Set by the shell once it is made.
  late GoRouter router;

  /// Whether some module answers [route] (set by the shell once the services are made).
  bool Function(AppRoute route) answers = (_) => false;

  /// The tab a lesson returns to: the tab it was opened from.
  String get origin => _origin;
  String _origin = startTab;

  /// The place screen a lesson was opened from (null when opened from a tab, from the Videos page, or directly).
  PlaceRoute? get originPlace => switch (_originHub) {
    final PlaceRoute p => p,
    _ => null,
  };

  /// The screen a lesson was opened from when it is not a tab: a place, or the Videos page (`#/videos`), whose
  /// videos open over it and come back to it. Null when opened from a tab or directly.
  AppRoute? get originHub => _originHub;
  AppRoute? _originHub;

  /// The route shown now (null before the first).
  AppRoute? get current => _current;
  AppRoute? _current;

  /// Whether a browser-history back out of a lesson is currently in flight.
  bool get isLeavingLesson => _backGuard?.isActive ?? false;

  // How many browser history steps sit above the origin tab (e.g. 1 for a hub
  // or Lesson over Tab, 2 for Lesson over a hub over Tab).
  int _historyDepth = 0;
  // While the browser's back is in flight: where it is going (a tab, or the
  // place a lesson was opened from). Whatever address the browser answers
  // with, the shell ends there.
  AppRoute? _pending;
  Timer? _backGuard;

  @override
  void go(AppRoute route) {
    final cur = _current;
    if (route is TabRoute) {
      if (!tabIds.contains(route.tab)) return;
      if (cur == null || cur is TabRoute) {
        _replace(route);
      } else {
        _leaveToTab(route.tab);
      }
      return;
    }
    if (!answers(route)) {
      debugPrint(
        'No screen registered for route ${addressOf(route)} ($route).',
      );
      return;
    }
    if (cur == null || cur is TabRoute) {
      _push(route);
    } else if (isHub(cur) && !isHub(route)) {
      _push(route);
    } else {
      _replace(route);
    }
  }

  @override
  void back() {
    final cur = _current;
    if (cur == null || cur is TabRoute) {
      unawaited(SystemNavigator.pop());
      return;
    }
    final hub = _originHub;
    if (hub != null) {
      _leaveToRoute(hub);
    } else {
      _leaveToTab(_origin);
    }
  }

  /// The shell shows the address [route]: what it means for where a lesson returns to. Returns the route to show: a
  /// lesson no module answers shows the map instead, and its address is replaced by the map's.
  AppRoute arrive(AppRoute route) {
    if (route != _current) _arrive(route);
    final cur = _current!;
    return cur;
  }

  void _arrive(AppRoute route) {
    final target = _pending;
    if (target != null) {
      _arriveLeaving(route, target);
      return;
    }
    final prev = _current;
    if (route is TabRoute) {
      _backGuard?.cancel();
      _current = route;
      _originHub = null;
      _historyDepth = 0;
      _origin = route.tab;
      return;
    }
    if (!answers(route)) {
      debugPrint(
        'No screen registered for route ${addressOf(route)} ($route).',
      );
      // an address no screen answers: the map, in its place
      final tab = TabRoute(prev is TabRoute ? prev.tab : startTab);
      _current = tab;
      _origin = tab.tab;
      _originHub = null;
      _historyDepth = 0;
      _later(() => _replace(tab));
      return;
    }
    _backGuard?.cancel();
    if (isHub(route)) {
      if (prev == null) {
        _origin = startTab;
        _originHub = null;
        _historyDepth = 0;
      } else if (prev is TabRoute) {
        _origin = prev.tab;
        _originHub = null;
        _historyDepth = 1;
      } else if (route == _originHub) {
        _originHub = null;
        _historyDepth = _historyDepth > 0 ? _historyDepth - 1 : 0;
      } else {
        _originHub = null;
      }
      _current = route;
      return;
    }
    if (prev == null) {
      _origin = startTab;
      _originHub = null;
      _historyDepth = 0;
    } else if (prev is TabRoute) {
      _origin = prev.tab;
      _originHub = null;
      _historyDepth = 1;
    } else if (isHub(prev)) {
      _originHub = prev;
      _historyDepth += 1;
    }
    _current = route;
  }

  // The browser's back, on its way to [target], came in at [route]: one step
  // back in the history. The step behind is not always the one the screen was
  // opened from (Plans, an old story, a lesson, nothing at all), so whatever it
  // is, the shell ends on [target].
  void _arriveLeaving(AppRoute route, AppRoute target) {
    _backGuard?.cancel();
    final fromHub = _originHub;
    _historyDepth = _historyDepth > 0 ? _historyDepth - 1 : 0;
    _originHub = null;
    if (route == target) {
      _pending = null;
      _current = route;
      if (route is TabRoute) {
        _origin = route.tab;
        _historyDepth = 0;
      }
      return;
    }
    final hb = historyBack;
    if (target is TabRoute &&
        route == fromHub &&
        hb != null &&
        _historyDepth > 0) {
      // a lesson opened from a hub: the hub, then the tab behind it
      _current = route;
      _stepBack(hb, target);
      return;
    }
    // anywhere else: the target, in place of the step the browser shows
    _pending = null;
    if (target is TabRoute) {
      _origin = target.tab;
      _historyDepth = 0;
    } else if (route is TabRoute) {
      _origin = route.tab;
      _historyDepth = 0;
    }
    _current = target;
    _later(() => _replace(target));
  }

  void _leaveToTab(String tab) => _leaveTo(TabRoute(tab));

  void _leaveToRoute(AppRoute target) => _leaveTo(target);

  // Leaves the screen shown for [target]: the browser's back when the screen
  // is a step in the history above where it was opened from, so the history
  // stays as it was; in place of the screen otherwise.
  void _leaveTo(AppRoute target) {
    final hb = historyBack;
    if (_pending != null) {
      // a back already in flight: it ends on the newest target
      _pending = target;
      return;
    }
    if (hb != null && _historyDepth > 0) {
      _stepBack(hb, target);
    } else {
      if (target is TabRoute) {
        _originHub = null;
        _historyDepth = 0;
      }
      _replace(target);
    }
  }

  // The browser's `history.back()` on the way to [target]. Should the browser
  // not answer (nothing behind), the target is shown anyway.
  void _stepBack(void Function() hb, AppRoute target) {
    _pending = target;
    final step = _current;
    hb();
    _backGuard?.cancel();
    _backGuard = Timer(
      const Duration(milliseconds: 800), // non-motion
      () {
        if (_pending != null && _current == step) {
          final to = _pending!;
          _pending = null;
          if (to is TabRoute) {
            _originHub = null;
            _historyDepth = 0;
          }
          _replace(to);
        }
      },
    );
  }

  // a new step in the browser's history
  void _push(AppRoute route) => router.go(addressOf(route));

  // in place of the step shown now
  void _replace(AppRoute route) {
    final ctx = router.routerDelegate.navigatorKey.currentContext;
    if (ctx == null) {
      router.go(addressOf(route));
    } else {
      Router.neglect(ctx, () => router.go(addressOf(route)));
    }
  }

  void _later(VoidCallback f) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => f());

  /// Stops the timer of a back that has not come in yet.
  void dispose() => _backGuard?.cancel();
}
