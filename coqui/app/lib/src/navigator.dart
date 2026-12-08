/// Moving between the screens: the shell's [AppNavigator].
library;

import 'dart:async';
import 'dart:math' show max;

import 'package:app/src/addresses.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show NocheTabs;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// A screen other screens open over as new steps, and come back to: a place (`#/lugar/<id>`), the Videos page
/// (`#/videos`) and a playlist (`#/playlist/<id>`). Its own back returns to what opened it: the tab, or for a playlist
/// the Videos page.
bool isHub(AppRoute route) =>
    route is PlaceRoute || route is VideosRoute || route is PlaylistRoute;

/// Whether [route], asked for from [below], is a new step above it: a screen opened from a hub is. The only hub that
/// opens over another hub is a playlist over the Videos page.
bool opensOver(AppRoute below, AppRoute route) =>
    isHub(below) &&
    (!isHub(route) || (below is VideosRoute && route is PlaylistRoute));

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
/// - A playlist (`#/playlist/<id>`) opened from the Videos page is a step above it, and a video opened from the playlist
///   a step above that: back steps Video -> Playlist -> Videos -> the tab ([opensOver]). A playlist opened by its address
///   goes back to the Videos page then home, in place; a video with a playlist opened by its address goes back to that
///   playlist, the Videos page, then home, in place.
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

  /// The place screen a lesson was opened from (null when opened from a tab, from the Videos page or a playlist, or
  /// directly).
  PlaceRoute? get originPlace => switch (originHub) {
    final PlaceRoute p => p,
    _ => null,
  };

  /// The screen the one shown was opened from when it is not a tab: a place, the Videos page (`#/videos`) or a
  /// playlist, whose screens open over it and come back to it. Null when opened from a tab, or from nothing.
  AppRoute? get originHub => _hubs.lastOrNull;

  /// The hubs under the screen shown, nearest last (e.g. the Videos page, then a playlist).
  List<AppRoute> get hubs => List.unmodifiable(_hubs);
  final List<AppRoute> _hubs = [];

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
  // a hub under the screen). Whatever address the browser answers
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
    if (_hubs.contains(route)) {
      // going to a hub under the screen is going back to it
      _leaveTo(route);
      return;
    }
    if (cur == null || cur is TabRoute) {
      _push(route);
    } else if (opensOver(cur, route)) {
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
    _leaveTo(_hubs.lastOrNull ?? TabRoute(_origin));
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
      _hubs.clear();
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
        // opened by its address: a playlist goes back to the Videos page
        _origin = homeTab;
        _historyDepth = 0;
        _hubs.clear();
        if (route is PlaylistRoute && answers(const VideosRoute())) {
          _hubs.add(const VideosRoute());
        }
      } else if (prev is TabRoute) {
        _origin = prev.tab;
        _hubs.clear();
        _historyDepth = 1;
      } else if (_hubs.contains(route)) {
        // back to a hub under the screen
        final i = _hubs.indexOf(route);
        final removed = _hubs.length - i;
        _hubs.removeRange(i, _hubs.length);
        _historyDepth = max(0, _historyDepth - removed);
      } else if (opensOver(prev, route)) {
        // a playlist opened from the Videos page
        _hubs.add(prev);
        _historyDepth += 1;
      } else {
        // in place of the screen: only what it opens over stays under it
        while (_hubs.isNotEmpty && !opensOver(_hubs.last, route)) {
          _hubs.removeLast();
        }
      }
      _current = route;
      return;
    }
    if (prev == null) {
      _origin = homeTab;
      _historyDepth = 0;
      _hubs.clear();
      // a playlist's video opened by its address goes back to the playlist
      if (route case VideoRoute(:final playlistId?)) {
        final playlist = PlaylistRoute(playlistId);
        if (answers(playlist)) {
          if (answers(const VideosRoute())) _hubs.add(const VideosRoute());
          _hubs.add(playlist);
        }
      }
    } else if (prev is TabRoute) {
      _origin = prev.tab;
      _hubs.clear();
      _historyDepth = 1;
    } else if (isHub(prev)) {
      _hubs.add(prev);
      _historyDepth += 1;
    }
    if (route is AddWordRoute) {
      _behindSheet = _historyDepth > 0
          ? (_hubs.lastOrNull ?? TabRoute(_origin))
          : null;
      // over Palabras, whatever opened it
      _origin = NocheTabs.words;
      _hubs.clear();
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
    _hubs.clear();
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
    _historyDepth = max(0, _historyDepth - 1);
    final hubIndex = _hubs.indexOf(route);
    if (route == target) {
      _pending = null;
      _current = route;
      if (route is TabRoute) {
        _origin = route.tab;
        _historyDepth = 0;
        if (route == homeRoute) _aboveHome = false;
        _hubs.clear();
      } else if (hubIndex >= 0) {
        _hubs.removeRange(hubIndex, _hubs.length);
      } else {
        _hubs.clear();
      }
      return;
    }
    final hb = historyBack;
    if (hb != null) {
      // a hub on the way: what is behind it holds the target (a tab, or a hub
      // further down), so one step more
      if (hubIndex >= 0 &&
          _historyDepth > 0 &&
          (target is TabRoute ||
              (_hubs.contains(target) && _hubs.indexOf(target) < hubIndex))) {
        _hubs.removeRange(hubIndex, _hubs.length);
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
    // what stays under the target
    final targetIndex = _hubs.indexOf(target);
    if (targetIndex >= 0) {
      _hubs.removeRange(targetIndex, _hubs.length);
    } else {
      _hubs.clear();
    }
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
      // a hub stays listed until its address comes in ([_arrive] drops it)
      if (target is TabRoute) {
        _hubs.clear();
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
            _hubs.clear();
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
