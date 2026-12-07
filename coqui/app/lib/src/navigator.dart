/// Moving between the screens: the shell's [AppNavigator].
library;

import 'dart:async';

import 'package:app/src/addresses.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show NocheTabs;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// A screen other screens open over as new steps, and come back to: a place (`#/lugar/<id>`) and the Videos page
/// (`#/videos`). Its own back returns to the tab that opened it.
bool isHub(AppRoute route) => route is PlaceRoute || route is VideosRoute;

/// The shell's [AppNavigator], on go_router. The address is where the app is: home's (`#/town`), a part's
/// (`#/tab/<id>`) or a lesson's (story, Repaso, level check, book, call, voice test; see `addresses.dart`).
///
/// How the app moves:
/// - The Town is home, the tab bar's centre tab. A part opened from the Town is a new step in the history above it, so the browser's back and
///   Android's back from a part show the Town.
/// - From a part to another part, the part is switched in place (`history.replaceState`): it adds no step, so back from
///   any part is the Town.
/// - Going home from a part is the browser's own back when the Town is the step behind, and takes the part's place when
///   it is not (the part's address was opened as it is).
/// - `TabRoute('map')` means home (features, the level check, the languages sheet and a story's end send it): it is the
///   name of the bar's centre tab.
/// - A lesson opened from home or a part is a new step. A lesson opened from a lesson (Next story) takes the place of
///   the first, and keeps where the first began (juego.js, origen: kept "while he moves from story to story").
/// - [back] from a lesson returns to what opened it ([origin]): home or a part. On the web it is the browser's own
///   back, so the history stays as it was before the lesson; a lesson whose address was opened as it is returns home.
/// - [go] to home or a part from a lesson (a story's end, Repaso's way back to Palabras) leaves the lesson for it.
///   On the web that is the browser's back too; the step behind is not always where it is going (Plans, an old story, a
///   lesson that took another's place, nothing), so whatever address the browser answers with, the shell ends where it
///   was asked to. Leaving a lesson for home steps back past the part under it; leaving a lesson that the Town opened
///   for a part puts the part on top of the Town.
/// - A place or the Videos page ([isHub]) is a step above its part, and a screen opened from it (a story, a call, a
///   video) a step above it: [back] from that screen returns to it, and [back] again to the part.
/// - The add-word sheet (`#/agregar`) is over Palabras wherever it was opened from, so [back] from it, and the browser's own back,
///   return to Palabras.
/// - [back] at home does nothing: an in-app back button has nowhere to go there. The phone's own back is the shell's:
///   a screen of the Town's own takes it, else it leaves the app.
///
/// Android's system back and the browser's back do what [back] does: the shell wraps the screens in a `PopScope`
/// that calls [back], and the browser's back comes in as the address behind.
class ShellNavigator implements AppNavigator {
  ShellNavigator({this.historyBack});

  /// The browser's `history.back()`; null where there is no browser history (a phone build, a test).
  final void Function()? historyBack;

  /// The router whose address this navigator moves. Set by the shell once it is made.
  late GoRouter router;

  /// Whether some module answers [route]. Until the services are made every route is accepted; the shell asks again
  /// when they are ([arrive]).
  bool Function(AppRoute route) answers = (_) => true;

  /// Where a lesson returns to: home, or the part it was opened from.
  String get origin => _origin;
  String _origin = homeTab;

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

  // The address route handled last: the shell asks about one address more than once.
  AppRoute? _arrived;
  // The part shown (or under the lesson shown) is a browser step above home.
  bool _aboveHome = false;
  // How many browser history steps sit above the origin (e.g. 1 for a hub
  // or Lesson over a part, 2 for Lesson over a hub over a part).
  int _historyDepth = 0;
  // While the browser's back is in flight: where it is going (home, a part, or
  // the place a lesson was opened from). Whatever address the browser answers
  // with, the shell ends there.
  AppRoute? _pending;
  // While the add-word sheet shows: the step behind it in the browser's
  // history (null when there is none, e.g. its address was opened as it
  // is). The browser's back landing there leaves the sheet for Palabras.
  AppRoute? _behindSheet;
  Timer? _backGuard;

  @override
  void go(AppRoute route) {
    final cur = _current;
    if (route is TabRoute) {
      // the bar's centre tab is home
      final target = route.tab == NocheTabs.map ? homeRoute : route;
      if (target is! TabRoute) return;
      if (target.tab != homeTab && !tabIds.contains(target.tab)) return;
      if (_pending != null) {
        // a back already in flight: it ends on the newest target
        _pending = target;
        return;
      }
      if (cur == null) {
        _replace(target);
      } else if (cur is TabRoute) {
        if (cur == target) return;
        final hb = historyBack;
        if (cur == homeRoute) {
          _push(target);
        } else if (target == homeRoute && hb != null && _aboveHome) {
          _stepBack(hb, homeRoute);
        } else {
          _replace(target);
        }
      } else {
        _leaveTo(target);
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
    if (cur == null || cur == homeRoute) return;
    if (cur is TabRoute) {
      go(homeRoute);
      return;
    }
    final hub = _originHub;
    _leaveTo(hub ?? TabRoute(_origin));
  }

  /// The shell shows the address [route]: what it means for where a lesson returns to. Returns the route to show: a
  /// lesson no module answers shows what it was opened from (home, for an address opened as it is), and its address is
  /// replaced by that one.
  ///
  /// The shell asks about one address more than once: only the first time moves anything. A later time, once the
  /// services are made, a lesson no module answers is turned away.
  AppRoute arrive(AppRoute route) {
    if (route != _arrived) {
      _arrived = route;
      if (route != _current) _arrive(route);
    } else if (route is! TabRoute && route == _current && !answers(route)) {
      _unanswered(route);
    }
    return _current!;
  }

  void _arrive(AppRoute route) {
    final target = _pending;
    if (target != null) {
      _arriveLeaving(route, target);
      return;
    }
    final prev = _current;
    final behind = _behindSheet;
    _behindSheet = null;
    if (prev is AddWordRoute && behind != null && route == behind) {
      // the browser's own back from the add-word sheet: it ends on Palabras,
      // as the sheet's close does
      _arriveLeaving(route, const TabRoute(NocheTabs.words));
      return;
    }
    if (route is TabRoute) {
      _backGuard?.cancel();
      if (route == homeRoute) {
        _aboveHome = false;
      } else if (prev == homeRoute) {
        _aboveHome = true;
      } else if (prev == null) {
        _aboveHome = false;
      }
      _current = route;
      _originHub = null;
      _historyDepth = 0;
      _origin = route.tab;
      return;
    }
    if (!answers(route)) {
      _unanswered(route);
      return;
    }
    _backGuard?.cancel();
    if (isHub(route)) {
      if (prev == null) {
        _origin = homeTab;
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
      _origin = homeTab;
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
    if (route is AddWordRoute) {
      _behindSheet = _historyDepth > 0
          ? (_originHub ?? TabRoute(_origin))
          : null;
      // over Palabras, whatever opened it
      _origin = NocheTabs.words;
      _originHub = null;
    }
    _current = route;
  }

  // An address no screen answers: where it was asked from, in its place.
  void _unanswered(AppRoute route) {
    debugPrint('No screen registered for route ${addressOf(route)} ($route).');
    _behindSheet = null;
    final prev = _current;
    final tab = TabRoute(prev is TabRoute ? prev.tab : _origin);
    _current = tab;
    _origin = tab.tab;
    _originHub = null;
    _historyDepth = 0;
    if (tab == homeRoute) _aboveHome = false;
    _later(() => _replace(tab));
  }

  // The browser's back, on its way to [target], came in at [route]: one step
  // back in the history. The step behind is not always the one the screen was
  // opened from (Plans, an old story, a lesson, nothing at all), so whatever it
  // is, the shell ends on [target].
  void _arriveLeaving(AppRoute route, AppRoute target) {
    _behindSheet = null;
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
        if (route == homeRoute) _aboveHome = false;
      }
      return;
    }
    final hb = historyBack;
    if (target is TabRoute && hb != null) {
      // a lesson opened from a hub: the hub, then what is behind it
      if (route == fromHub && _historyDepth > 0) {
        _current = route;
        _stepBack(hb, target);
        return;
      }
      // going home, and the browser shows the part above it: one step more
      // (once, whatever is behind)
      if (target == homeRoute && route is TabRoute && _aboveHome) {
        _aboveHome = false;
        _current = route;
        _stepBack(hb, target);
        return;
      }
    }
    _pending = null;
    if (target is TabRoute) {
      _origin = target.tab;
      _historyDepth = 0;
      _current = target;
      if (target == homeRoute) {
        _aboveHome = false;
      } else if (route == homeRoute) {
        // the browser shows the Town (a lesson it opened): the part goes on
        // top of it, so back from the part is the Town
        _aboveHome = true;
        _later(() => _push(target));
        return;
      }
    } else {
      if (route is TabRoute) {
        _origin = route.tab;
        _historyDepth = 0;
      }
      _current = target;
    }
    // anywhere else: the target, in place of the step the browser shows
    _later(() => _replace(target));
  }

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
            if (to == homeRoute) _aboveHome = false;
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
