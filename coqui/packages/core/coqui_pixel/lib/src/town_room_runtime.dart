import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/src/baked_set.dart';
import 'package:coqui_pixel/src/camera.dart';
import 'package:coqui_pixel/src/dynamic_overlay.dart';
import 'package:coqui_pixel/src/frame.dart';
import 'package:coqui_pixel/src/pp_engine.dart';
import 'package:coqui_pixel/src/sprite.dart';
import 'package:coqui_pixel/src/sprite_blit.dart';

part 'town_floor_navigation.dart';

/// Display-space rectangle for an in-world [TownSignAnchor].
final class TownDisplayRect {
  const TownDisplayRect({
    required this.id,
    required this.textKey,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.visible,
  });

  final String id;
  final String textKey;
  final double x;
  final double y;
  final double w;
  final double h;
  final bool visible;

  /// Returns a copy whose coordinates and size are multiplied by [factor].
  TownDisplayRect scaled(double factor) => TownDisplayRect(
    id: id,
    textKey: textKey,
    x: x * factor,
    y: y * factor,
    w: w * factor,
    h: h * factor,
    visible: visible,
  );

  @override
  bool operator ==(Object other) =>
      other is TownDisplayRect &&
      other.id == id &&
      other.textKey == textKey &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.visible == visible;

  @override
  int get hashCode =>
      Object.hash(TownDisplayRect, id, textKey, x, y, w, h, visible);

  @override
  String toString() =>
      'TownDisplayRect($id, key: $textKey, $x,$y ${w}x$h, visible: $visible)';
}

/// A sprite-backed actor positioned by its foot anchor `(x, y)` in picture coordinates.
final class TownSpriteActor {
  const TownSpriteActor({
    required this.id,
    required this.sprite,
    required this.x,
    required this.y,
    this.anchorX,
    this.anchorY,
    this.flipX = false,
    this.alpha = 255,
    this.depth,
    this.shadow,
  });

  final String id;
  final Sprite sprite;
  final num x;
  final num y;
  final int? anchorX;
  final int? anchorY;
  final bool flipX;
  final int alpha;
  final double? depth;
  final ShadowCast? shadow;
}

/// Pure-Dart runtime helper driving a data-driven [TownRoomLayout].
///
/// Handles camera views, picture/display/scaled hit-testing, sign screen-rect mapping,
/// walkable-floor clamping and pathfinding around solid footprints, and fast per-tick
/// rendering via [renderTick].
class TownRoomRuntime {
  TownRoomRuntime({
    required this.layout,
    this.overlays,
    List<TownObstacleRect> obstacles = const [],
  }) : obstacles = List.unmodifiable(obstacles);

  final TownRoomLayout layout;
  final DynamicOverlaySet? overlays;
  final List<TownObstacleRect> obstacles;

  late final _TownFloorNavigation _navigation = _TownFloorNavigation(
    _walkablePoly,
    obstacles,
  );
  _TownRoute? _recentRoute;
  _TownRoute? _previousRoute;

  List<TownPoint>? _cachedWalkablePoly;

  List<TownPoint> get _walkablePoly =>
      _cachedWalkablePoly ??= layout.walkablePolygon.length >= 3
      ? layout.walkablePolygon
      : <TownPoint>[
          const (x: 0.0, y: 0.0),
          (x: layout.sizeW.toDouble(), y: 0.0),
          (x: layout.sizeW.toDouble(), y: layout.sizeH.toDouble()),
          (x: 0.0, y: layout.sizeH.toDouble()),
        ];

  /// Looks up a named spot in [TownRoomLayout.spots].
  TownPoint? spot(String name) => layout.spots[name];

  /// Computes a clamped camera view `[x, y, w, h]` centered on `([cx], [cy])` for [frame] at [zoom].
  List<int> cameraAt(
    num cx,
    num cy, {
    int zoom = 1,
    required StoryFrame frame,
  }) => viewAt(
    cx,
    cy,
    zoom,
    picW: layout.sizeW,
    picH: layout.sizeH,
    frameW: frame.w,
    frameH: frame.h,
  );

  /// Returns the topmost (last-declared) [TownTouchArea] containing picture point `([px], [py])`, or null.
  TownTouchArea? hitTestPicture(num px, num py) {
    final areas = layout.touchAreas;
    for (var i = areas.length - 1; i >= 0; i--) {
      final a = areas[i];
      if (px >= a.x && px < a.x + a.w && py >= a.y && py < a.y + a.h) {
        return a;
      }
    }
    return null;
  }

  /// Returns all [TownTouchArea]s containing picture point `([px], [py])` in topmost-first order.
  List<TownTouchArea> hitTestAllPicture(num px, num py) {
    final areas = layout.touchAreas;
    final hits = <TownTouchArea>[];
    for (var i = areas.length - 1; i >= 0; i--) {
      final a = areas[i];
      if (px >= a.x && px < a.x + a.w && py >= a.y && py < a.y + a.h) {
        hits.add(a);
      }
    }
    return hits;
  }

  /// Hit-tests a display-pixel point `([dx], [dy])` through [cam] for a [frameW] × [frameH] display.
  TownTouchArea? hitTestDisplay(
    List<num> cam,
    num dx,
    num dy, {
    required int frameW,
    required int frameH,
  }) {
    final p = displayToPicture(cam, dx, dy, frameW: frameW, frameH: frameH);
    return hitTestPicture(p.x, p.y);
  }

  /// Hit-tests a widget-local point `([localX], [localY])` scaled by [scale] relative to the display buffer.
  TownTouchArea? hitTestScaled(
    List<num> cam,
    num localX,
    num localY, {
    required double scale,
    required int frameW,
    required int frameH,
  }) {
    if (scale <= 0 || scale.isNaN || scale.isInfinite) {
      throw ArgumentError.value(scale, 'scale', 'scale must be > 0');
    }
    return hitTestDisplay(
      cam,
      localX / scale,
      localY / scale,
      frameW: frameW,
      frameH: frameH,
    );
  }

  /// Maps a [TownSignAnchor] into display coordinates for [cam] on a [frameW] × [frameH] frame.
  TownDisplayRect signRect(
    TownSignAnchor anchor,
    List<num> cam, {
    required int frameW,
    required int frameH,
  }) {
    final tl = pictureToDisplay(
      cam,
      anchor.x,
      anchor.y,
      frameW: frameW,
      frameH: frameH,
    );
    final br = pictureToDisplay(
      cam,
      anchor.x + anchor.w,
      anchor.y + anchor.h,
      frameW: frameW,
      frameH: frameH,
    );
    final w = br.x - tl.x;
    final h = br.y - tl.y;
    final visible =
        w > 0 &&
        h > 0 &&
        br.x > 0 &&
        tl.x < frameW &&
        br.y > 0 &&
        tl.y < frameH;
    return TownDisplayRect(
      id: anchor.id,
      textKey: anchor.textKey,
      x: tl.x,
      y: tl.y,
      w: w,
      h: h,
      visible: visible,
    );
  }

  /// Maps all [TownRoomLayout.signAnchors] into display coordinates, optionally filtering to visible ones.
  List<TownDisplayRect> signRects(
    List<num> cam, {
    required int frameW,
    required int frameH,
    bool onlyVisible = false,
  }) {
    final out = <TownDisplayRect>[];
    for (final anchor in layout.signAnchors) {
      final rect = signRect(anchor, cam, frameW: frameW, frameH: frameH);
      if (!onlyVisible || rect.visible) {
        out.add(rect);
      }
    }
    return out;
  }

  /// Whether `([x], [y])` is on the floor, clear of all solid footprints.
  bool isWalkable(num x, num y) {
    if (obstacles.isNotEmpty) {
      return _navigation.contains((x: x.toDouble(), y: y.toDouble()));
    }

    final px = x.toDouble();
    final py = y.toDouble();
    final poly = _walkablePoly;
    final n = poly.length;
    const eps = 1e-9;
    const epsSq = eps * eps;

    for (var i = 0, j = n - 1; i < n; j = i++) {
      final a = poly[j];
      final b = poly[i];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final lenSq = dx * dx + dy * dy;
      final double cx, cy;
      if (lenSq <= 0.0) {
        cx = a.x;
        cy = a.y;
      } else {
        final t = (((px - a.x) * dx + (py - a.y) * dy) / lenSq).clamp(0.0, 1.0);
        cx = a.x + t * dx;
        cy = a.y + t * dy;
      }
      final ex = px - cx;
      final ey = py - cy;
      if (ex * ex + ey * ey <= epsSq) return true;
    }

    var inside = false;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final xi = poly[i].x;
      final yi = poly[i].y;
      final xj = poly[j].x;
      final yj = poly[j].y;
      if ((yi > py) != (yj > py)) {
        final intersectX = xj + (py - yj) * (xi - xj) / (yi - yj);
        if (px < intersectX) {
          inside = !inside;
        }
      }
    }
    return inside;
  }

  /// Clamps `([x], [y])` to the nearest walkable point.
  ///
  /// Solid footprint edges are excluded. A projection onto a solid edge is
  /// moved a small fraction of a pixel into free space. Throws [StateError]
  /// if the footprints cover the entire floor.
  TownPoint clampToWalkable(num x, num y) {
    final px = x.toDouble();
    final py = y.toDouble();
    if (obstacles.isNotEmpty) {
      return _navigation.clamp((x: px, y: py)) ??
          (throw StateError('The room has no walkable floor.'));
    }
    if (isWalkable(px, py)) return (x: px, y: py);

    final poly = _walkablePoly;
    final n = poly.length;
    var bestDistSq = double.infinity;
    var bestX = poly[0].x;
    var bestY = poly[0].y;

    for (var i = 0, j = n - 1; i < n; j = i++) {
      final a = poly[j];
      final b = poly[i];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final lenSq = dx * dx + dy * dy;
      final double cx, cy;
      if (lenSq <= 0.0) {
        cx = a.x;
        cy = a.y;
      } else {
        final t = (((px - a.x) * dx + (py - a.y) * dy) / lenSq).clamp(0.0, 1.0);
        cx = a.x + t * dx;
        cy = a.y + t * dy;
      }
      final ex = px - cx;
      final ey = py - cy;
      final distSq = ex * ex + ey * ey;
      if (distSq < bestDistSq) {
        bestDistSq = distSq;
        bestX = cx;
        bestY = cy;
      }
    }
    return (x: bestX, y: bestY);
  }

  /// Whether [a] to [b] stays on the floor and clears all solid footprints.
  bool isSegmentWalkable(TownPoint a, TownPoint b) {
    if (obstacles.isNotEmpty) return _navigation.hasSight(a, b);
    if (!isWalkable(a.x, a.y) || !isWalkable(b.x, b.y)) return false;

    final rx = b.x - a.x;
    final ry = b.y - a.y;
    final rr = rx * rx + ry * ry;
    if (rr <= 1e-18) return true;

    final rLen = math.sqrt(rr);
    final poly = _walkablePoly;
    final n = poly.length;
    const eps = 1e-9;
    final touches = <double>[0.0, 1.0];

    for (var i = 0, j = n - 1; i < n; j = i++) {
      final p = poly[j];
      final q = poly[i];
      final sx = q.x - p.x;
      final sy = q.y - p.y;
      final qpx = p.x - a.x;
      final qpy = p.y - a.y;
      final rxs = rx * sy - ry * sx;
      final qpxr = qpx * ry - qpy * rx;

      if (rxs.abs() > 1e-12) {
        final t = (qpx * sy - qpy * sx) / rxs;
        final u = qpxr / rxs;
        if (t > eps && t < 1.0 - eps && u > eps && u < 1.0 - eps) {
          return false;
        }
        if (t > eps && t < 1.0 - eps && u >= -eps && u <= 1.0 + eps) {
          touches.add(t);
        }
      } else if (qpxr.abs() <= eps * rLen) {
        final t0 = (qpx * rx + qpy * ry) / rr;
        final t1 = ((q.x - a.x) * rx + (q.y - a.y) * ry) / rr;
        if (t0 > eps && t0 < 1.0 - eps) touches.add(t0);
        if (t1 > eps && t1 < 1.0 - eps) touches.add(t1);
      }

      // Also record direct vertex proximity in case a vertex grazes (a, b).
      final vProj = ((p.x - a.x) * rx + (p.y - a.y) * ry) / rr;
      if (vProj > eps && vProj < 1.0 - eps) {
        final vx = a.x + vProj * rx - p.x;
        final vy = a.y + vProj * ry - p.y;
        if (vx * vx + vy * vy <= eps * eps) {
          touches.add(vProj);
        }
      }
    }

    touches.sort();
    var prevT = touches[0];
    for (var k = 1; k < touches.length; k++) {
      final nextT = touches[k];
      if (nextT - prevT <= eps) continue;
      final tm = 0.5 * (prevT + nextT);
      if (!isWalkable(a.x + tm * rx, a.y + tm * ry)) return false;
      prevT = nextT;
    }
    return true;
  }

  /// Finds a walkable polyline from [start] to [goal], clamping either endpoint
  /// when necessary. An unreachable goal is approached as closely as possible
  /// from the start's component. An entirely covered floor gives an empty path.
  List<TownPoint> findPath(TownPoint start, TownPoint goal) {
    if (obstacles.isNotEmpty) return _navigation.findPath(start, goal);
    final s = clampToWalkable(start.x, start.y);
    final g = clampToWalkable(goal.x, goal.y);
    if (isSegmentWalkable(s, g)) {
      return [s, g];
    }

    final poly = _walkablePoly;
    final nodes = <TownPoint>[s, g, ...poly];
    final count = nodes.length;
    final dist = List<double>.filled(count, double.infinity);
    final prev = List<int>.filled(count, -1);
    final visited = List<bool>.filled(count, false);
    dist[0] = 0.0;

    for (var step = 0; step < count; step++) {
      var u = -1;
      var best = double.infinity;
      for (var i = 0; i < count; i++) {
        if (!visited[i] && dist[i] < best) {
          best = dist[i];
          u = i;
        }
      }
      if (u == -1 || u == 1) break;
      visited[u] = true;

      final nu = nodes[u];
      for (var v = 0; v < count; v++) {
        if (visited[v]) continue;
        final nv = nodes[v];
        if (!isSegmentWalkable(nu, nv)) continue;
        final dx = nv.x - nu.x;
        final dy = nv.y - nu.y;
        final alt = best + math.sqrt(dx * dx + dy * dy);
        if (alt < dist[v]) {
          dist[v] = alt;
          prev[v] = u;
        }
      }
    }

    if (prev[1] == -1) return [s];
    final reversed = <TownPoint>[];
    var cur = 1;
    while (cur != -1) {
      reversed.add(nodes[cur]);
      cur = prev[cur];
    }
    return reversed.reversed.toList();
  }

  /// Finds a spot alongside [obstacle], preferring its front (larger y).
  /// With [from], only spots reachable from that walkable position qualify.
  /// Returns null when there is no suitable side or [from] is blocked.
  TownPoint? standSpotForObstacle(
    TownObstacleRect obstacle, {
    TownPoint? from,
  }) {
    final navigation = obstacles.any(obstacle._sameBounds)
        ? _navigation
        : _TownFloorNavigation(_walkablePoly, [...obstacles, obstacle]);
    return navigation.standSpot(obstacle, from);
  }

  /// Advances [current] toward [target] by at most [maxStep] pixels.
  ///
  /// In a room with obstacles, repeated calls with the returned position reuse
  /// a route and stop at turns so each individual step is also walkable.
  /// If the floor is entirely covered, returns [current].
  TownPoint moveTowards(TownPoint current, TownPoint target, double maxStep) {
    if (obstacles.isNotEmpty) {
      if (maxStep <= 0) return _navigation.clamp(current) ?? current;
      var route = _recentRoute;
      if (route == null || !route.matches(current, target)) {
        final previous = _previousRoute;
        if (previous != null && previous.matches(current, target)) {
          route = previous;
        } else {
          route = _TownRoute(current, target, findPath(current, target));
        }
        _previousRoute = _recentRoute;
        _recentRoute = route;
      }
      return route.advance(maxStep);
    }

    final clampedCurrent = clampToWalkable(current.x, current.y);
    if (maxStep <= 0.0) return clampedCurrent;

    final path = findPath(clampedCurrent, target);
    var remaining = maxStep;
    var pos = path.first;
    for (var i = 1; i < path.length; i++) {
      final next = path[i];
      final dx = next.x - pos.x;
      final dy = next.y - pos.y;
      final segLen = math.sqrt(dx * dx + dy * dy);
      if (segLen <= 1e-12) continue;
      if (remaining >= segLen) {
        remaining -= segLen;
        pos = next;
      } else {
        final t = remaining / segLen;
        return (x: pos.x + dx * t, y: pos.y + dy * t);
      }
    }
    return pos;
  }

  /// Executes one fast Town room render tick into [display].
  void renderTick({
    required PpEngine engine,
    required BakedSet baked,
    Set<String> activeFlags = const {},
    List<TownSpriteActor> actors = const [],
    required List<num> cam,
    required Uint32List display,
    required int frameW,
    required int frameH,
  }) {
    baked.restoreInto(engine);
    overlays?.composite(
      engine,
      activeFlags: activeFlags,
      pass: OverlayPass.underSprites,
    );

    for (var i = 0; i < actors.length; i++) {
      final s = actors[i].shadow;
      if (s != null) {
        engine.castShadow(s.x, s.y, s.z, s.r);
      }
    }
    engine.applyShadows(engine.groundZ);

    var orderedActors = actors;
    if (actors.length > 1) {
      var sorted = true;
      for (var i = 1; i < actors.length; i++) {
        if (actors[i].y < actors[i - 1].y) {
          sorted = false;
          break;
        }
      }
      if (!sorted) {
        orderedActors = List<TownSpriteActor>.of(actors);
        mergeSort(orderedActors, compare: (a, b) => a.y.compareTo(b.y));
      }
    }

    for (var i = 0; i < orderedActors.length; i++) {
      final actor = orderedActors[i];
      final sprite = actor.sprite;
      final ax = actor.anchorX ?? (sprite.w >> 1);
      final ay = actor.anchorY ?? sprite.h;
      final left = (actor.x + 0.5).floor() - ax;
      final top = (actor.y + 0.5).floor() - ay;
      blitSpriteToEngine(
        engine,
        sprite,
        left,
        top,
        alpha: actor.alpha,
        depth: actor.depth,
        flipX: actor.flipX,
      );
    }

    overlays?.composite(
      engine,
      activeFlags: activeFlags,
      pass: OverlayPass.overSprites,
    );
    copyViewToDisplay(engine, display, cam, frameW: frameW, frameH: frameH);
  }
}
