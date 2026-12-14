// ignore_for_file: non_constant_identifier_names, constant_identifier_names

import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Offset, Rect;

import 'package:feature_town/src/town_point_pack.dart'
    show TownPointBounds, TownPointProp;
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_3d_canvas_ops.dart';
import 'package:feature_town/src/rooms/town_3d_projection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Returns `1` if [a] must draw before [b], `-1` if [b] before [a], else `0`.
int _isometricOrderRelation(Town3dDrawOp a, Town3dDrawOp b) {
  if (a.maxSx <= b.minSx ||
      b.maxSx <= a.minSx ||
      a.maxSy <= b.minSy ||
      b.maxSy <= a.minSy) {
    return 0;
  }
  if (a.layer == Town3dDrawLayer.backWall &&
      b.layer != Town3dDrawLayer.backWall) {
    return 1;
  }
  if (b.layer == Town3dDrawLayer.backWall &&
      a.layer != Town3dDrawLayer.backWall) {
    return -1;
  }
  final aStanding = a is Town3dSpriteOp && a.sortAtFoot;
  final bStanding = b is Town3dSpriteOp && b.sortAtFoot;
  if (aStanding && bStanding) {
    return b.sortDepth.compareTo(a.sortDepth);
  }
  if (aStanding) return _footOrder(a, b);
  if (bStanding) return -_footOrder(b, a);
  const eps = 1e-4;
  final aBeforeB =
      a.maxCx <= b.minCx + eps ||
      a.maxCy <= b.minCy + eps ||
      a.maxZ <= b.minZ + eps;
  final bBeforeA =
      b.maxCx <= a.minCx + eps ||
      b.maxCy <= a.minCy + eps ||
      b.maxZ <= a.minZ + eps;
  if (aBeforeB && !bBeforeA) return 1;
  if (bBeforeA && !aBeforeB) return -1;
  return 0;
}

// Compare the actor's contact point with the object's footprint. Along the
// actor's screen column, each step toward the camera increases both axes by
// the same amount. Clamp the column to the footprint when only the sides of
// the silhouette overlap. Height alone cannot put a rear wall in front.
int _footOrder(Town3dSpriteOp actor, Town3dDrawOp object) {
  const eps = 1e-4;
  final x = actor.minCx;
  final y = actor.minCy;
  if (object.minZ > actor.maxZ + eps) return 1;
  final behind = x < object.minCx - eps || y < object.minCy - eps;
  final ahead = x > object.maxCx + eps || y > object.maxCy + eps;
  if (behind && !ahead) return 1;
  if (ahead && !behind) return -1;

  final column = (x - y).clamp(
    object.minCx - object.maxCy,
    object.maxCx - object.minCy,
  );
  final farX = math.max(object.minCx, object.minCy + column);
  final nearX = math.min(object.maxCx, object.maxCy + column);
  final actorCenter = x + y;
  final objectCenter = farX + nearX - column;
  if ((actorCenter - objectCenter).abs() <= eps) return 0;
  return actorCenter < objectCenter ? 1 : -1;
}

/// Deterministic Kahn topological sort for isometric 3D draw ops, prioritizing
/// `(sortDepth, order)` and breaking rare cycles cleanly without looping.
List<Town3dDrawOp> sortIsometricOps(List<Town3dDrawOp> ops) {
  final n = ops.length;
  if (n <= 1) return List<Town3dDrawOp>.of(ops);

  final adj = List<List<int>>.generate(n, (_) => <int>[]);
  final inDegree = Int32List(n);

  for (var i = 0; i < n; i++) {
    final a = ops[i];
    for (var j = i + 1; j < n; j++) {
      final rel = _isometricOrderRelation(a, ops[j]);
      if (rel > 0) {
        adj[i].add(j);
        inDegree[j]++;
      } else if (rel < 0) {
        adj[j].add(i);
        inDegree[i]++;
      }
    }
  }

  int compareIndices(int i, int j) {
    final cmp = ops[i].sortDepth.compareTo(ops[j].sortDepth);
    if (cmp != 0) return cmp;
    final order = ops[i].order.compareTo(ops[j].order);
    return order != 0 ? order : i.compareTo(j);
  }

  final ready = <int>[];
  void pushReady(int idx) {
    ready.add(idx);
    var k = ready.length - 1;
    while (k > 0) {
      final p = (k - 1) >> 1;
      if (compareIndices(ready[k], ready[p]) >= 0) break;
      final tmp = ready[k];
      ready[k] = ready[p];
      ready[p] = tmp;
      k = p;
    }
  }

  int popReady() {
    final res = ready[0];
    final last = ready.removeLast();
    if (ready.isNotEmpty) {
      ready[0] = last;
      var k = 0;
      final len = ready.length;
      while (true) {
        final l = k * 2 + 1;
        final r = l + 1;
        var best = k;
        if (l < len && compareIndices(ready[l], ready[best]) < 0) best = l;
        if (r < len && compareIndices(ready[r], ready[best]) < 0) best = r;
        if (best == k) break;
        final tmp = ready[k];
        ready[k] = ready[best];
        ready[best] = tmp;
        k = best;
      }
    }
    return res;
  }

  for (var i = 0; i < n; i++) {
    if (inDegree[i] == 0) pushReady(i);
  }

  final done = Uint8List(n);
  final out = <Town3dDrawOp>[];

  while (out.length < n) {
    if (ready.isEmpty) {
      var bestIdx = -1;
      for (var i = 0; i < n; i++) {
        if (done[i] != 0) continue;
        if (bestIdx < 0 || compareIndices(i, bestIdx) < 0) {
          bestIdx = i;
        }
      }
      if (bestIdx < 0) break;
      inDegree[bestIdx] = 0;
      pushReady(bestIdx);
    }

    final cur = popReady();
    if (done[cur] != 0) continue;
    done[cur] = 1;
    out.add(ops[cur]);
    for (final nxt in adj[cur]) {
      if (done[nxt] != 0) continue;
      inDegree[nxt]--;
      if (inDegree[nxt] == 0) {
        pushReady(nxt);
      }
    }
  }

  return out;
}

/// Incrementally merges [dynamicOps] into [preSortedStatic] in `O(N * K + K^2)`
/// without re-checking the `O(N^2)` static-vs-static occlusion pairs.
List<Town3dDrawOp> mergeDynamicOpsIntoSorted(
  List<Town3dDrawOp> preSortedStatic,
  List<Town3dDrawOp> dynamicOps,
) {
  final n = preSortedStatic.length;
  final k = dynamicOps.length;
  if (k == 0) return preSortedStatic;
  if (n == 0) return sortIsometricOps(dynamicOps);

  final total = n + k;
  final adj = List<List<int>>.generate(total, (_) => <int>[]);
  final inDegree = Int32List(total);

  for (var i = 0; i < n; i++) {
    final s = preSortedStatic[i];
    for (var j = 0; j < k; j++) {
      final rel = _isometricOrderRelation(s, dynamicOps[j]);
      if (rel > 0) {
        adj[i].add(n + j);
        inDegree[n + j]++;
      } else if (rel < 0) {
        adj[n + j].add(i);
        inDegree[i]++;
      }
    }
  }
  for (var i = 0; i < k; i++) {
    final a = dynamicOps[i];
    for (var j = i + 1; j < k; j++) {
      final rel = _isometricOrderRelation(a, dynamicOps[j]);
      if (rel > 0) {
        adj[n + i].add(n + j);
        inDegree[n + j]++;
      } else if (rel < 0) {
        adj[n + j].add(n + i);
        inDegree[n + i]++;
      }
    }
  }

  Town3dDrawOp opAt(int idx) =>
      idx < n ? preSortedStatic[idx] : dynamicOps[idx - n];

  int compareIndices(int i, int j) {
    final a = opAt(i);
    final b = opAt(j);
    final cmp = a.sortDepth.compareTo(b.sortDepth);
    if (cmp != 0) return cmp;
    final oCmp = a.order.compareTo(b.order);
    return oCmp != 0 ? oCmp : i.compareTo(j);
  }

  final ready = <int>[];
  final inReady = Uint8List(total);
  void pushReady(int idx) {
    if (inReady[idx] != 0) return;
    inReady[idx] = 1;
    ready.add(idx);
    var pos = ready.length - 1;
    while (pos > 0) {
      final p = (pos - 1) >> 1;
      if (compareIndices(ready[pos], ready[p]) >= 0) break;
      final tmp = ready[pos];
      ready[pos] = ready[p];
      ready[p] = tmp;
      pos = p;
    }
  }

  int popReady() {
    final res = ready[0];
    final last = ready.removeLast();
    if (ready.isNotEmpty) {
      ready[0] = last;
      var pos = 0;
      final len = ready.length;
      while (true) {
        final l = pos * 2 + 1;
        final r = l + 1;
        var best = pos;
        if (l < len && compareIndices(ready[l], ready[best]) < 0) best = l;
        if (r < len && compareIndices(ready[r], ready[best]) < 0) best = r;
        if (best == pos) break;
        final tmp = ready[pos];
        ready[pos] = ready[best];
        ready[best] = tmp;
        pos = best;
      }
    }
    return res;
  }

  var staticHead = 0;
  if (inDegree[0] == 0) pushReady(0);
  for (var j = 0; j < k; j++) {
    if (inDegree[n + j] == 0) pushReady(n + j);
  }

  final done = Uint8List(total);
  final out = <Town3dDrawOp>[];

  while (out.length < total) {
    if (ready.isEmpty) {
      // Static operations already have a baked order. Only release incoming
      // transient edges, even if they form a cycle through several static ops.
      var bestIdx = -1;
      for (var i = n; i < total; i++) {
        if (done[i] != 0) continue;
        if (bestIdx < 0 ||
            inDegree[i] < inDegree[bestIdx] ||
            (inDegree[i] == inDegree[bestIdx] &&
                compareIndices(i, bestIdx) < 0)) {
          bestIdx = i;
        }
      }
      assert(bestIdx >= n);
      inDegree[bestIdx] = 0;
      pushReady(bestIdx);
    }

    final cur = popReady();
    if (done[cur] != 0) continue;
    done[cur] = 1;
    out.add(opAt(cur));
    for (final nxt in adj[cur]) {
      if (done[nxt] != 0) continue;
      inDegree[nxt]--;
      if (inDegree[nxt] == 0 && (nxt >= n || nxt == staticHead)) {
        pushReady(nxt);
      }
    }
    if (cur < n) {
      while (staticHead < n && done[staticHead] != 0) {
        staticHead++;
      }
      if (staticHead < n && inDegree[staticHead] == 0) {
        pushReady(staticHead);
      }
    }
  }

  return out;
}

/// Immutable layer-separated scene geometry for a 3D room corner bake.
final class Town3dCanvasScene {
  const Town3dCanvasScene({
    required this.slab,
    required this.floor,
    required this.shadow,
    required this.interior,
    required this.overlay,
    required this.floorBounds,
  });

  final List<Town3dDrawOp> slab;
  final List<Town3dDrawOp> floor;
  final List<Town3dDrawOp> shadow;
  final List<Town3dDrawOp> interior;
  final List<Town3dDrawOp> overlay;
  final Rect? floorBounds;

  /// All ops across all layers in draw order.
  Iterable<Town3dDrawOp> get allOps sync* {
    yield* slab;
    yield* floor;
    yield* shadow;
    yield* interior;
    yield* overlay;
  }

  /// All UV textures referenced by static scene ops.
  Iterable<Town3dUvTexture> get textures sync* {
    for (final op in allOps) {
      if (op is Town3dTexturedQuadOp) yield op.texture;
    }
  }

  /// All sprite ops referenced by static scene ops.
  Iterable<Town3dSpriteOp> get sprites sync* {
    for (final op in allOps) {
      if (op is Town3dSpriteOp) yield op;
    }
  }
}

/// GPU draw-op collector wrapping [Town3dProjection] (zero pixel buffers).
final class Town3dCanvasEngine {
  Town3dCanvasEngine(this.projection, {this.rawAnimTime = 0.0});

  final Town3dProjection projection;
  final double rawAnimTime;
  bool _usedAnimTime = false;
  final List<Town3dDrawOp> _ops = [];
  int _order = 0;

  double get animTime {
    _usedAnimTime = true;
    return rawAnimTime;
  }

  bool get usedAnimTime => _usedAnimTime;

  int get W => projection.W;
  int get H => projection.H;
  double get S => projection.S;
  double get SIN => projection.SIN;
  double get COS => projection.COS;
  double get R2 => projection.R2;
  double get OX => projection.OX;
  double get OY => projection.OY;
  double get SHADOW_X => projection.SHADOW_X;
  double get SHADOW_Y => projection.SHADOW_Y;
  double get yaw => projection.yaw;

  Town3dProjected project(num x, num y, num z) => projection.project(x, y, z);
  Town3dUnprojected unproject(num sx, num sy) => projection.unproject(sx, sy);
  double cameraFacing(num nx, num ny) => projection.cameraFacing(nx, ny);
  Town3dProjectedBox projectBox(
    Town3dWorldPoint min,
    Town3dWorldPoint max, {
    double yaw = 0.0,
  }) => projection.projectBox(min, max, yaw: yaw);

  int rgb(num r, num g, num b) => projection.rgb(r, g, b);
  Color colorFromRgb(num r, num g, num b, [int a = 255]) =>
      projection.colorFromRgb(r, g, b, a);
  double lerp(num a, num b, num t) => projection.lerp(a, b, t);
  double ease(num t) => projection.ease(t);
  double hash(num x, num y) => projection.hash(x, y);
  double noise(num x, num y) => projection.noise(x, y);

  int nextOrder() => _order++;

  void addOp(Town3dDrawOp op) {
    _ops.add(op);
  }

  /// Emits a soft floor shadow oval cast from `(wx, wy, wz)` with radius `r`.
  void castShadow(
    num wx,
    num wy,
    num wz,
    num r, [
    double strength = 0.28,
    Town3dSpriteOp? sprite,
  ]) {
    final sx = wx.toDouble() + SHADOW_X * wz.toDouble();
    final sy = wy.toDouble() + SHADOW_Y * wz.toDouble();
    final p = project(sx, sy, 0.0);
    final rx = math.max(1.5, r.toDouble() * S * 1.05);
    final ry = math.max(1.0, rx * SIN + 1.0);
    final c = projection.toCameraSpace(sx, sy, 0.0);
    addOp(
      Town3dShadowOvalOp(
        layer: Town3dDrawLayer.shadow,
        minCx: c.cx - r.toDouble(),
        maxCx: c.cx + r.toDouble(),
        minCy: c.cy - r.toDouble(),
        maxCy: c.cy + r.toDouble(),
        minZ: 0.0,
        maxZ: 0.0,
        minSx: p.sx - rx,
        maxSx: p.sx + rx,
        minSy: p.sy - ry,
        maxSy: p.sy + ry,
        sortDepth: p.d,
        order: nextOrder(),
        center: Offset(p.sx, p.sy),
        rx: rx,
        ry: ry,
        strength: strength.clamp(0.05, 0.55),
        sprite: sprite,
      ),
    );
  }

  /// Snapshot of collected ops without draining them.
  List<Town3dDrawOp> get ops => List<Town3dDrawOp>.unmodifiable(_ops);

  /// Drains and clears collected ops without building a full scene.
  List<Town3dDrawOp> takeOps() {
    final copy = List<Town3dDrawOp>.of(_ops);
    _ops.clear();
    return copy;
  }

  /// Partitions collected ops into sorted layers and computes [floorBounds].
  Town3dCanvasScene buildScene() {
    final slab = <Town3dDrawOp>[];
    final floor = <Town3dDrawOp>[];
    final shadow = <Town3dDrawOp>[];
    final interior = <Town3dDrawOp>[];
    final overlay = <Town3dDrawOp>[];

    Rect? floorBounds;
    for (final op in _ops) {
      switch (op.layer) {
        case Town3dDrawLayer.slab:
          slab.add(op);
        case Town3dDrawLayer.floor:
          floor.add(op);
          final r = Rect.fromLTRB(op.minSx, op.minSy, op.maxSx, op.maxSy);
          floorBounds = floorBounds == null
              ? r
              : floorBounds.expandToInclude(r);
        case Town3dDrawLayer.shadow:
          shadow.add(op);
        case Town3dDrawLayer.backWall:
        case Town3dDrawLayer.interior:
          interior.add(op);
        case Town3dDrawLayer.overlay:
          overlay.add(op);
      }
    }
    _ops.clear();

    floor.sort((a, b) {
      final zCmp = a.minZ.compareTo(b.minZ);
      return zCmp != 0 ? zCmp : a.order.compareTo(b.order);
    });

    return Town3dCanvasScene(
      slab: List.unmodifiable(slab),
      floor: List.unmodifiable(floor),
      shadow: List.unmodifiable(shadow),
      interior: List.unmodifiable(sortIsometricOps(interior)),
      overlay: List.unmodifiable(overlay),
      floorBounds: floorBounds,
    );
  }
}

/// Smooth GPU geometry builder replacing `PpBuild` in all 3D room specs.
final class Town3dCanvasBuilder {
  Town3dCanvasBuilder(this.e);

  static const int uvCacheMaxEntries = 128;
  static final LinkedHashMap<String, Town3dUvTexture?> _uvTextureCache =
      LinkedHashMap<String, Town3dUvTexture?>();

  /// Total CPU UV texel rasterizations performed across `planeFace` calls.
  @visibleForTesting
  static int uvRasterizeCount = 0;

  /// Clears the static UV texture LRU cache and resets [uvRasterizeCount].
  @visibleForTesting
  static void resetUvCacheForTest() {
    _uvTextureCache.clear();
    uvRasterizeCount = 0;
  }

  final Town3dCanvasEngine e;

  Town3dProjection get _p => e.projection;

  ({
    double minCx,
    double maxCx,
    double minCy,
    double maxCy,
    double minZ,
    double maxZ,
  })
  _aabbOfPoints(List<Town3dWorldPoint> pts) {
    var minCx = double.infinity;
    var maxCx = double.negativeInfinity;
    var minCy = double.infinity;
    var maxCy = double.negativeInfinity;
    var minZ = double.infinity;
    var maxZ = double.negativeInfinity;
    for (final pt in pts) {
      final c = _p.toCameraSpace(pt.x, pt.y, pt.z);
      if (c.cx < minCx) minCx = c.cx;
      if (c.cx > maxCx) maxCx = c.cx;
      if (c.cy < minCy) minCy = c.cy;
      if (c.cy > maxCy) maxCy = c.cy;
      if (c.cz < minZ) minZ = c.cz;
      if (c.cz > maxZ) maxZ = c.cz;
    }
    return (
      minCx: minCx,
      maxCx: maxCx,
      minCy: minCy,
      maxCy: maxCy,
      minZ: minZ,
      maxZ: maxZ,
    );
  }

  /// Emits a smooth 3-face isometric solid block.
  void fastBlock(
    num x0,
    num y0,
    num z0,
    num x1,
    num y1,
    num z1,
    List<num> c, [
    List<num>? top,
  ]) {
    final dx0 = math.min(x0.toDouble(), x1.toDouble());
    final dx1 = math.max(x0.toDouble(), x1.toDouble());
    final dy0 = math.min(y0.toDouble(), y1.toDouble());
    final dy1 = math.max(y0.toDouble(), y1.toDouble());
    final dz0 = math.min(z0.toDouble(), z1.toDouble());
    final dz1 = math.max(z0.toDouble(), z1.toDouble());

    final topC = top ?? c;
    final topColor = _p.shadeColor(topC, 3.4, 0, 0, 0.0);
    final sideAColor = _p.shadeColor(c, 2.4, 0, 0, 0.0);
    final sideBColor = _p.shadeColor(c, 1.3, 0, 0, 0.0);

    final frontY = e.cameraFacing(0, 1) >= 0 ? dy1 : dy0;
    final frontX = e.cameraFacing(1, 0) >= 0 ? dx1 : dx0;

    Offset proj(double x, double y, double z) {
      final pr = e.project(x, y, z);
      return Offset(pr.sx, pr.sy);
    }

    final hasXY = (dx1 - dx0) > 1e-6 && (dy1 - dy0) > 1e-6;
    final hasZ = (dz1 - dz0) > 1e-6;

    final topQuad = hasXY
        ? [
            proj(dx0, dy0, dz1),
            proj(dx1, dy0, dz1),
            proj(dx1, dy1, dz1),
            proj(dx0, dy1, dz1),
          ]
        : null;
    final sideAQuad = (hasZ && (dx1 - dx0) > 1e-6)
        ? [
            proj(dx0, frontY, dz0),
            proj(dx1, frontY, dz0),
            proj(dx1, frontY, dz1),
            proj(dx0, frontY, dz1),
          ]
        : null;
    final sideBQuad = (hasZ && (dy1 - dy0) > 1e-6)
        ? [
            proj(frontX, dy0, dz0),
            proj(frontX, dy1, dz0),
            proj(frontX, dy1, dz1),
            proj(frontX, dy0, dz1),
          ]
        : null;
    if (topQuad == null && sideAQuad == null && sideBQuad == null) return;

    var minSx = double.infinity;
    var maxSx = double.negativeInfinity;
    var minSy = double.infinity;
    var maxSy = double.negativeInfinity;
    for (final q in [?topQuad, ?sideAQuad, ?sideBQuad]) {
      for (final p in q) {
        if (p.dx < minSx) minSx = p.dx;
        if (p.dx > maxSx) maxSx = p.dx;
        if (p.dy < minSy) minSy = p.dy;
        if (p.dy > maxSy) maxSy = p.dy;
      }
    }

    final aabb = _aabbOfPoints([
      (x: dx0, y: dy0, z: dz0),
      (x: dx1, y: dy0, z: dz0),
      (x: dx1, y: dy1, z: dz0),
      (x: dx0, y: dy1, z: dz0),
      (x: dx0, y: dy0, z: dz1),
      (x: dx1, y: dy0, z: dz1),
      (x: dx1, y: dy1, z: dz1),
      (x: dx0, y: dy1, z: dz1),
    ]);
    final center = e.project(
      (dx0 + dx1) * 0.5,
      (dy0 + dy1) * 0.5,
      (dz0 + dz1) * 0.5,
    );

    final isFloorDecal = dz0 >= 0.0 && dz1 <= 0.025;
    final layer = dz1 <= 0.0
        ? Town3dDrawLayer.slab
        : isFloorDecal
        ? Town3dDrawLayer.floor
        : Town3dDrawLayer.interior;

    e.addOp(
      Town3dBoxOp(
        layer: layer,
        minCx: aabb.minCx,
        maxCx: aabb.maxCx,
        minCy: aabb.minCy,
        maxCy: aabb.maxCy,
        minZ: aabb.minZ,
        maxZ: aabb.maxZ,
        minSx: minSx,
        maxSx: maxSx,
        minSy: minSy,
        maxSy: maxSy,
        sortDepth: center.d,
        order: e.nextOrder(),
        topQuad: topQuad,
        sideAQuad: sideAQuad,
        sideBQuad: sideBQuad,
        topColor: topColor,
        sideAColor: sideAColor,
        sideBColor: sideBColor,
      ),
    );
  }

  double _faceBase(num nx, num ny) =>
      (1.3 + 1.1 * math.atan2(ny, nx) / (math.pi / 2)).clamp(1.0, 2.9);

  /// Emits a smooth rotated 3-face isometric box, plus optional patterned top face.
  void turnedBox(
    num cx,
    num cy,
    num z0,
    num z1,
    num hw,
    num hd,
    num ang,
    List<num> c, [
    int Function(num s, num t, num z, String face)? fn,
  ]) {
    final dcx = cx.toDouble();
    final dcy = cy.toDouble();
    final dz0 = z0.toDouble();
    final dz1 = z1.toDouble();
    final dhw = hw.toDouble();
    final dhd = hd.toDouble();
    final ax = math.cos(ang);
    final ay = math.sin(ang);
    final bx = -ay;
    final by = ax;

    Town3dWorldPoint worldAt(double s, double t, double z) =>
        (x: dcx + ax * s + bx * t, y: dcy + ay * s + by * t, z: z);

    Offset proj(double s, double t, double z) {
      final w = worldAt(s, t, z);
      final p = e.project(w.x, w.y, w.z);
      return Offset(p.sx, p.sy);
    }

    final topQuad = [
      proj(-dhw, -dhd, dz1),
      proj(dhw, -dhd, dz1),
      proj(dhw, dhd, dz1),
      proj(-dhw, dhd, dz1),
    ];

    final sides =
        <(double nx, double ny, (double, double) p0, (double, double) p1)>[
          (bx, by, (-dhw, dhd), (dhw, dhd)),
          (-bx, -by, (-dhw, -dhd), (dhw, -dhd)),
          (ax, ay, (dhw, -dhd), (dhw, dhd)),
          (-ax, -ay, (-dhw, -dhd), (-dhw, dhd)),
        ];

    final visSides = <({List<Offset> quad, Color color})>[];
    for (final (nx, ny, p0, p1) in sides) {
      if (e.cameraFacing(nx, ny) < -1e-6) continue;
      final base = _faceBase(nx, ny);
      visSides.add((
        quad: [
          proj(p0.$1, p0.$2, dz0),
          proj(p1.$1, p1.$2, dz0),
          proj(p1.$1, p1.$2, dz1),
          proj(p0.$1, p0.$2, dz1),
        ],
        color: _p.shadeColor(c, base, 0, 0, 0.0),
      ));
    }

    final pts = <Town3dWorldPoint>[
      worldAt(-dhw, -dhd, dz0),
      worldAt(dhw, -dhd, dz0),
      worldAt(dhw, dhd, dz0),
      worldAt(-dhw, dhd, dz0),
      worldAt(-dhw, -dhd, dz1),
      worldAt(dhw, -dhd, dz1),
      worldAt(dhw, dhd, dz1),
      worldAt(-dhw, dhd, dz1),
    ];
    final aabb = _aabbOfPoints(pts);

    var minSx = double.infinity;
    var maxSx = double.negativeInfinity;
    var minSy = double.infinity;
    var maxSy = double.negativeInfinity;
    for (final q in [topQuad, for (final s in visSides) s.quad]) {
      for (final p in q) {
        if (p.dx < minSx) minSx = p.dx;
        if (p.dx > maxSx) maxSx = p.dx;
        if (p.dy < minSy) minSy = p.dy;
        if (p.dy > maxSy) maxSy = p.dy;
      }
    }

    final center = e.project(dcx, dcy, (dz0 + dz1) * 0.5);
    e.addOp(
      Town3dBoxOp(
        layer: Town3dDrawLayer.interior,
        minCx: aabb.minCx,
        maxCx: aabb.maxCx,
        minCy: aabb.minCy,
        maxCy: aabb.maxCy,
        minZ: aabb.minZ,
        maxZ: aabb.maxZ,
        minSx: minSx,
        maxSx: maxSx,
        minSy: minSy,
        maxSy: maxSy,
        sortDepth: center.d,
        order: e.nextOrder(),
        topQuad: topQuad,
        sideAQuad: visSides.isNotEmpty ? visSides[0].quad : null,
        sideBQuad: visSides.length > 1 ? visSides[1].quad : null,
        topColor: _p.shadeColor(c, 3.4, 0, 0, 0.0),
        sideAColor: visSides.isNotEmpty
            ? visSides[0].color
            : _p.shadeColor(c, 2.4, 0, 0, 0.0),
        sideBColor: visSides.length > 1
            ? visSides[1].color
            : _p.shadeColor(c, 1.3, 0, 0, 0.0),
      ),
    );

    if (fn != null) {
      final o = worldAt(-dhw, -dhd, dz1 + 0.001);
      final uEnd = worldAt(dhw, -dhd, dz1 + 0.001);
      final vEnd = worldAt(-dhw, dhd, dz1 + 0.001);
      final fallbackTop = _p.shadeRgb(c, 3.4, 0, 0, 0.0);
      planeFace(
        [o.x, o.y, o.z],
        [uEnd.x - o.x, uEnd.y - o.y, 0.0],
        [vEnd.x - o.x, vEnd.y - o.y, 0.0],
        (u, v, _, _) {
          final s = -dhw + u * (2 * dhw);
          final t = -dhd + v * (2 * dhd);
          final col = fn(s, t, dz1, 'top');
          return col != 0 ? col : fallbackTop;
        },
      );
    }
  }

  /// Emits a soft directional projected polygon shadow beneath a bounding volume.
  void shadowBox(num x0, num y0, num x1, num y1, num z1, [num r = 0.5]) {
    final dx0 = math.min(x0.toDouble(), x1.toDouble());
    final dx1 = math.max(x0.toDouble(), x1.toDouble());
    final dy0 = math.min(y0.toDouble(), y1.toDouble());
    final dy1 = math.max(y0.toDouble(), y1.toDouble());
    final dz = z1.toDouble();
    final pad = math.min(0.05, math.max(0.0, r.toDouble()) * 0.16);
    final effDz = math.max(0.0, dz).clamp(0.0, 1.9);
    final shX = e.SHADOW_X * effDz * 0.42;
    final shY = e.SHADOW_Y * effDz * 0.42;
    final bx0 = dx0 - pad;
    final bx1 = dx1 + pad;
    final by0 = dy0 - pad;
    final by1 = dy1 + pad;
    final hull = _convexHull2d([
      (x: bx0, y: by0),
      (x: bx1, y: by0),
      (x: bx1, y: by1),
      (x: bx0, y: by1),
      (x: bx0 + shX, y: by0 + shY),
      (x: bx1 + shX, y: by0 + shY),
      (x: bx1 + shX, y: by1 + shY),
      (x: bx0 + shX, y: by1 + shY),
    ]);
    if (hull.length < 3) return;
    final corners = <Offset>[];
    var minCx = double.infinity, maxCx = double.negativeInfinity;
    var minCy = double.infinity, maxCy = double.negativeInfinity;
    var minSx = double.infinity, maxSx = double.negativeInfinity;
    var minSy = double.infinity, maxSy = double.negativeInfinity;
    for (final pt in hull) {
      final p = e.project(pt.x, pt.y, 0.0);
      final c = _p.toCameraSpace(pt.x, pt.y, 0.0);
      corners.add(Offset(p.sx, p.sy));
      if (c.cx < minCx) minCx = c.cx;
      if (c.cx > maxCx) maxCx = c.cx;
      if (c.cy < minCy) minCy = c.cy;
      if (c.cy > maxCy) maxCy = c.cy;
      if (p.sx < minSx) minSx = p.sx;
      if (p.sx > maxSx) maxSx = p.sx;
      if (p.sy < minSy) minSy = p.sy;
      if (p.sy > maxSy) maxSy = p.sy;
    }
    final cx = (dx0 + dx1) * 0.5;
    final cy = (dy0 + dy1) * 0.5;
    final baseCenter = e.project(cx, cy, 0.0);
    final tipCenter = e.project(cx + shX * 1.15, cy + shY * 1.15, 0.0);
    final hasDir = effDz > 1e-4;
    final blurSigma = (math.max(0.15, r.toDouble()) * e.S * 0.11).clamp(
      2.5,
      10.0,
    );
    e.addOp(
      Town3dShadowPolyOp(
        minCx: minCx,
        maxCx: maxCx,
        minCy: minCy,
        maxCy: maxCy,
        minZ: 0.0,
        maxZ: 0.0,
        minSx: minSx,
        maxSx: maxSx,
        minSy: minSy,
        maxSy: maxSy,
        sortDepth: baseCenter.d,
        order: e.nextOrder(),
        corners: corners,
        strength: 0.24,
        blurSigma: blurSigma,
        gradStart: hasDir ? Offset(baseCenter.sx, baseCenter.sy) : null,
        gradEnd: hasDir ? Offset(tipCenter.sx, tipCenter.sy) : null,
      ),
    );
  }

  static List<({double x, double y})> _convexHull2d(
    List<({double x, double y})> raw,
  ) {
    final pts = List<({double x, double y})>.of(raw)
      ..sort((a, b) {
        final cmp = a.x.compareTo(b.x);
        return cmp != 0 ? cmp : a.y.compareTo(b.y);
      });
    final unique = <({double x, double y})>[];
    for (final p in pts) {
      if (unique.isEmpty ||
          (p.x - unique.last.x).abs() > 1e-9 ||
          (p.y - unique.last.y).abs() > 1e-9) {
        unique.add(p);
      }
    }
    if (unique.length <= 2) return unique;
    double cross(
      ({double x, double y}) o,
      ({double x, double y}) a,
      ({double x, double y}) b,
    ) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
    final hull = <({double x, double y})>[];
    for (final p in unique) {
      while (hull.length >= 2 &&
          cross(hull[hull.length - 2], hull[hull.length - 1], p) <= 0) {
        hull.removeLast();
      }
      hull.add(p);
    }
    final lowerSize = hull.length + 1;
    for (var i = unique.length - 2; i >= 0; i--) {
      final p = unique[i];
      while (hull.length >= lowerSize &&
          cross(hull[hull.length - 2], hull[hull.length - 1], p) <= 0) {
        hull.removeLast();
      }
      hull.add(p);
    }
    if (hull.length > 1) hull.removeLast();
    return hull;
  }

  /// Emits either a pure vector [Town3dQuadOp] (when uniform opaque) or a
  /// cached RGBA [Town3dTexturedQuadOp] for custom patterned surfaces.
  void planeFace(
    List<num> p0,
    List<num> du,
    List<num> dv,
    int Function(double u, double v, int ix, int iy) fn, {
    bool markGround = false,
    int kind = 0,
    Town3dDrawLayer? layerOverride,
    String? cacheKey,
    bool allowUniformShortcut = true,
  }) {
    final ox = p0[0].toDouble();
    final oy = p0[1].toDouble();
    final oz = p0[2].toDouble();
    final ux = du[0].toDouble();
    final uy = du[1].toDouble();
    final uz = du[2].toDouble();
    final vx = dv[0].toDouble();
    final vy = dv[1].toDouble();
    final vz = dv[2].toDouble();

    final s0 = e.project(ox, oy, oz);
    final s1 = e.project(ox + ux, oy + uy, oz + uz);
    final s2 = e.project(ox + vx, oy + vy, oz + vz);
    final det =
        (s1.sx - s0.sx) * (s2.sy - s0.sy) - (s1.sy - s0.sy) * (s2.sx - s0.sx);
    if (det.abs() < 1e-6) return;

    final s3x = s1.sx + s2.sx - s0.sx;
    final s3y = s1.sy + s2.sy - s0.sy;
    final minSx = math.min(math.min(s0.sx, s1.sx), math.min(s2.sx, s3x));
    final maxSx = math.max(math.max(s0.sx, s1.sx), math.max(s2.sx, s3x));
    final minSy = math.min(math.min(s0.sy, s1.sy), math.min(s2.sy, s3y));
    final maxSy = math.max(math.max(s0.sy, s1.sy), math.max(s2.sy, s3y));

    final aabb = _aabbOfPoints([
      (x: ox, y: oy, z: oz),
      (x: ox + ux, y: oy + uy, z: oz + uz),
      (x: ox + vx, y: oy + vy, z: oz + vz),
      (x: ox + ux + vx, y: oy + uy + vy, z: oz + uz + vz),
    ]);
    final center = e.project(
      ox + (ux + vx) * 0.5,
      oy + (uy + vy) * 0.5,
      oz + (uz + vz) * 0.5,
    );

    final isFlatFloorDecal =
        uz.abs() < 1e-5 && vz.abs() < 1e-5 && oz >= 0.0 && oz <= 0.025;
    final layer =
        layerOverride ??
        ((markGround || isFlatFloorDecal)
            ? Town3dDrawLayer.floor
            : oz < 0.0 && uz.abs() < 1e-5 && vz.abs() < 1e-5
            ? Town3dDrawLayer.slab
            : Town3dDrawLayer.interior);

    final duX = s1.sx - s0.sx;
    final duY = s1.sy - s0.sy;
    final dvX = s2.sx - s0.sx;
    final dvY = s2.sy - s0.sy;
    final projU = math.sqrt(duX * duX + duY * duY);
    final projV = math.sqrt(dvX * dvX + dvY * dvY);
    final texW = projU.ceil().clamp(16, 512).toInt();
    final texH = projV.ceil().clamp(16, 512).toInt();

    final fullCacheKey = cacheKey != null ? '$cacheKey|$texW|$texH' : null;
    if (fullCacheKey != null && _uvTextureCache.containsKey(fullCacheKey)) {
      final cachedTex = _uvTextureCache.remove(fullCacheKey);
      _uvTextureCache[fullCacheKey] = cachedTex;
      if (cachedTex != null) {
        e.addOp(
          Town3dTexturedQuadOp(
            layer: layer,
            minCx: aabb.minCx,
            maxCx: aabb.maxCx,
            minCy: aabb.minCy,
            maxCy: aabb.maxCy,
            minZ: aabb.minZ,
            maxZ: aabb.maxZ,
            minSx: minSx,
            maxSx: maxSx,
            minSy: minSy,
            maxSy: maxSy,
            sortDepth: center.d,
            order: e.nextOrder(),
            texture: cachedTex,
            s0: Offset(s0.sx, s0.sy),
            s1: Offset(s1.sx, s1.sy),
            s2: Offset(s2.sx, s2.sy),
          ),
        );
      }
      return;
    }

    // Probe a dense 11x11 grid (exact channel equality, >= 24 px faces) to
    // emit pure vector quads for genuinely uniform opaque faces.
    var first = 0;
    var uniformOpaque = allowUniformShortcut && projU >= 24.0 && projV >= 24.0;
    if (uniformOpaque) {
      first = fn(0.5, 0.5, 0, 0);
      uniformOpaque = (first >>> 24) == 0xFF;
      if (uniformOpaque) {
        outer:
        for (var gy = 0; gy < 11; gy++) {
          final pv = gy / 10.0;
          for (var gx = 0; gx < 11; gx++) {
            final pu = gx / 10.0;
            final c = fn(pu, pv, 0, 0);
            if ((c >>> 24) != 0xFF || c != first) {
              uniformOpaque = false;
              break outer;
            }
          }
        }
      }
    }

    if (uniformOpaque) {
      e.addOp(
        Town3dQuadOp(
          layer: layer,
          minCx: aabb.minCx,
          maxCx: aabb.maxCx,
          minCy: aabb.minCy,
          maxCy: aabb.maxCy,
          minZ: aabb.minZ,
          maxZ: aabb.maxZ,
          minSx: minSx,
          maxSx: maxSx,
          minSy: minSy,
          maxSy: maxSy,
          sortDepth: center.d,
          order: e.nextOrder(),
          p0: Offset(s0.sx, s0.sy),
          p1: Offset(s1.sx, s1.sy),
          p2: Offset(s3x, s3y),
          p3: Offset(s2.sx, s2.sy),
          color: _p.colorFromAbgr(first),
        ),
      );
      return;
    }

    uvRasterizeCount++;
    final pixels = Uint32List(texW * texH);
    var anyOpaque = false;
    var h = 0x811c9dc5;
    for (var row = 0; row < texH; row++) {
      final v = (row + 0.5) / texH;
      final rowOff = row * texW;
      for (var col = 0; col < texW; col++) {
        final u = (col + 0.5) / texW;
        final c = fn(u, v, 0, 0);
        pixels[rowOff + col] = c;
        if ((c >>> 24) != 0) anyOpaque = true;
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
      }
    }
    if (!anyOpaque) {
      if (fullCacheKey != null) {
        _uvTextureCache.remove(fullCacheKey);
        _uvTextureCache[fullCacheKey] = null;
        while (_uvTextureCache.length > uvCacheMaxEntries) {
          _uvTextureCache.remove(_uvTextureCache.keys.first);
        }
      }
      return;
    }

    final texture = Town3dUvTexture(
      key: 'uv_${texW}x${texH}_${h.toRadixString(16)}',
      width: texW,
      height: texH,
      pixels: pixels,
    );
    if (fullCacheKey != null) {
      _uvTextureCache.remove(fullCacheKey);
      _uvTextureCache[fullCacheKey] = texture;
      while (_uvTextureCache.length > uvCacheMaxEntries) {
        _uvTextureCache.remove(_uvTextureCache.keys.first);
      }
    }
    e.addOp(
      Town3dTexturedQuadOp(
        layer: layer,
        minCx: aabb.minCx,
        maxCx: aabb.maxCx,
        minCy: aabb.minCy,
        maxCy: aabb.maxCy,
        minZ: aabb.minZ,
        maxZ: aabb.maxZ,
        minSx: minSx,
        maxSx: maxSx,
        minSy: minSy,
        maxSy: maxSy,
        sortDepth: center.d,
        order: e.nextOrder(),
        texture: texture,
        s0: Offset(s0.sx, s0.sy),
        s1: Offset(s1.sx, s1.sy),
        s2: Offset(s2.sx, s2.sy),
      ),
    );
  }

  /// Emits a smooth GPU radial light pool overlay.
  void drawLightPool(
    double cx,
    double cy,
    double r,
    List<int> warm, {
    double squash = 0.6,
    double strength = 1.0,
  }) {
    final ry = r * squash;
    e.addOp(
      Town3dLightPoolOp(
        minCx: 0,
        maxCx: 0,
        minCy: 0,
        maxCy: 0,
        minZ: 0,
        maxZ: 0,
        minSx: cx - r,
        maxSx: cx + r,
        minSy: cy - ry,
        maxSy: cy + ry,
        sortDepth: 0,
        order: e.nextOrder(),
        center: Offset(cx, cy),
        rx: r,
        ry: ry,
        color: _p.colorFromRgb(warm[0], warm[1], warm[2]),
        strength: strength,
      ),
    );
  }

  /// Emits smooth rising steam puffs.
  void drawSteam(
    double cx,
    double topY,
    double animTime, {
    double scale = 1.0,
  }) {
    e.addOp(
      Town3dSteamOp(
        minCx: 0,
        maxCx: 0,
        minCy: 0,
        maxCy: 0,
        minZ: 0,
        maxZ: 0,
        minSx: cx - 16 * scale,
        maxSx: cx + 16 * scale,
        minSy: topY - 24 * scale,
        maxSy: topY + 6 * scale,
        sortDepth: 0,
        order: e.nextOrder(),
        cx: cx,
        topY: topY,
        animTime: animTime,
        scale: scale,
      ),
    );
  }

  /// Emits smooth spinning fan blades.
  void drawFanBlades(double cx, double cy, double len, double angle) {
    e.addOp(
      Town3dFanBladesOp(
        minCx: 0,
        maxCx: 0,
        minCy: 0,
        maxCy: 0,
        minZ: 0,
        maxZ: 0,
        minSx: cx - len,
        maxSx: cx + len,
        minSy: cy - len,
        maxSy: cy + len,
        sortDepth: 0,
        order: e.nextOrder(),
        cx: cx,
        cy: cy,
        len: len,
        angle: angle,
      ),
    );
  }

  /// Emits animated water glints.
  void drawWaterGlints(
    double x,
    double y,
    double w,
    double h,
    double animTime,
  ) {
    e.addOp(
      Town3dWaterGlintsOp(
        minCx: 0,
        maxCx: 0,
        minCy: 0,
        maxCy: 0,
        minZ: 0,
        maxZ: 0,
        minSx: x,
        maxSx: x + w,
        minSy: y,
        maxSy: y + h,
        sortDepth: 0,
        order: e.nextOrder(),
        x: x,
        y: y,
        w: w,
        h: h,
        animTime: animTime,
      ),
    );
  }

  /// Emits a smooth water droplet or soap sud oval in 3D space.
  void drawWaterDrop(
    double wx,
    double wy,
    double wz,
    double rx,
    double ry,
    Color color, {
    Color? highlightColor,
    Town3dDrawLayer layer = Town3dDrawLayer.interior,
  }) {
    final p = e.project(wx, wy, wz);
    final c = _p.toCameraSpace(wx, wy, wz);
    e.addOp(
      Town3dWaterDropOp(
        layer: layer,
        minCx: c.cx - 0.03,
        maxCx: c.cx + 0.03,
        minCy: c.cy - 0.03,
        maxCy: c.cy + 0.03,
        minZ: c.cz - 0.03,
        maxZ: c.cz + 0.03,
        minSx: p.sx - rx,
        maxSx: p.sx + rx,
        minSy: p.sy - ry,
        maxSy: p.sy + ry,
        sortDepth: p.d,
        order: e.nextOrder(),
        center: Offset(p.sx, p.sy),
        rx: rx,
        ry: ry,
        color: color,
        highlightColor: highlightColor,
      ),
    );
  }

  /// Emits a room-wide multiplicative RGB dim overlay.
  void drawDim(double r, double g, double b) {
    e.addOp(Town3dDimOp(order: e.nextOrder(), r: r, g: g, b: b));
  }
}

/// Rasterizes a local [TownPointProp] slice into a compact GPU-cacheable sprite
/// when an angled prop sprite pack entry is unavailable.
({Sprite sprite, int anchorX, int anchorY}) rasterizePointPropSprite(
  Town3dProjection proj,
  TownPointProp prop,
  TownPointBounds subB, {
  required (double, double)? xSlice,
  required double yaw,
  required double scale,
}) {
  final fullB = prop.bounds;
  final spanX = fullB.maxX - fullB.minX;
  final pivotX = (subB.minX + subB.maxX) / 2;
  final pivotZ = (subB.minZ + subB.maxZ) / 2;
  final cos = math.cos(yaw);
  final sin = math.sin(yaw);

  final halfW = math.max(0.03, (subB.maxX - subB.minX) * scale * 0.5);
  final halfD = math.max(0.03, (subB.maxZ - subB.minZ) * scale * 0.5);
  final h = math.max(0.04, (subB.maxY - subB.minY) * scale);
  final box = proj.projectBox(
    (x: -halfW, y: -halfD, z: 0.0),
    (x: halfW, y: halfD, z: h),
    yaw: yaw,
  );
  final origin = proj.project(0.0, 0.0, 0.0);
  final minX = box.minX.floor() - 2;
  final maxX = box.maxX.ceil() + 2;
  final minY = box.minY.floor() - 2;
  final maxY = box.maxY.ceil() + 2;
  final rw = math.max(4, maxX - minX + 1);
  final rh = math.max(4, maxY - minY + 1);
  final anchorX = origin.sx.round() - minX;
  final anchorY = origin.sy.round() - minY;

  final pix = Uint32List(rw * rh);
  final zb = Float32List(rw * rh)..fillRange(0, rw * rh, -1e9);

  final lightLen = math.sqrt(
    proj.SHADOW_X * proj.SHADOW_X + proj.SHADOW_Y * proj.SHADOW_Y + 1,
  );
  double light(double nx, double ny, double nz) {
    final wx = nx * cos - ny * sin;
    final wy = nx * sin + ny * cos;
    final diffuse = (-proj.SHADOW_X * wx - proj.SHADOW_Y * wy + nz) / lightLen;
    return 0.6 + 0.4 * math.max(0.0, diffuse);
  }

  final lighting = [
    light(1, 0, 0),
    light(-1, 0, 0),
    light(0, 0, 1),
    light(0, 0, -1),
    light(0, -1, 0),
    light(0, 1, 0),
  ];
  final colors = Uint32List(prop.palette.length * lighting.length);

  for (var i = 0; i < prop.pointCount; i++) {
    final point = prop.pointAt(i);
    if (xSlice != null && spanX > 0) {
      final frac = (point.x - fullB.minX) / spanX;
      if (frac < xSlice.$1 || frac > xSlice.$2) continue;
    }
    final lx = point.x - pivotX;
    final ly = pivotZ - point.z;
    final px = (lx * cos - ly * sin) * scale;
    final py = (lx * sin + ly * cos) * scale;
    final z = (point.y - subB.minY) * scale;
    final pt = proj.project(px, py, z);
    final ix = pt.sx.truncate() - minX;
    final iy = pt.sy.truncate() - minY;
    if (ix < 0 || ix >= rw || iy < 0 || iy >= rh) continue;
    final pixel = iy * rw + ix;
    if (pt.d <= zb[pixel]) continue;
    final normal = point.normal.index;
    final key = point.paletteIndex * lighting.length + normal;
    var color = colors[key];
    if (color == 0) {
      final base = prop.palette[point.paletteIndex];
      final l = lighting[normal];
      color = colors[key] = proj.rgb(
        (base & 255) * l,
        ((base >> 8) & 255) * l,
        ((base >> 16) & 255) * l,
      );
    }
    zb[pixel] = pt.d;
    pix[pixel] = color;
  }

  final passes = scale >= 0.85 ? 2 : (scale >= 0.40 ? 1 : 0);
  if (passes > 0 && rw > 2 && rh > 2) {
    final snapPix = Uint32List(rw * rh);
    final snapZb = Float32List(rw * rh);
    for (var pass = 0; pass < passes; pass++) {
      snapPix.setAll(0, pix);
      snapZb.setAll(0, zb);
      for (var ly = 1; ly < rh - 1; ly++) {
        final kRow = ly * rw;
        for (var lx = 1; lx < rw - 1; lx++) {
          final k = kRow + lx;
          final curD = snapPix[k] != 0 ? snapZb[k] : -100.0;
          final threshold = curD + 0.14;
          var closerCardinal = 0;
          var closerAll8 = 0;
          var rSum = 0.0, gSum = 0.0, bSum = 0.0, zSum = 0.0;
          for (final d in const [
            (-1, 0, true),
            (1, 0, true),
            (0, -1, true),
            (0, 1, true),
            (-1, -1, false),
            (1, -1, false),
            (-1, 1, false),
            (1, 1, false),
          ]) {
            final nk = k + d.$2 * rw + d.$1;
            if (snapPix[nk] == 0) continue;
            final nd = snapZb[nk];
            if (nd <= threshold) continue;
            if (d.$3) closerCardinal++;
            closerAll8++;
            final c = snapPix[nk];
            rSum += c & 0xFF;
            gSum += (c >> 8) & 0xFF;
            bSum += (c >> 16) & 0xFF;
            zSum += nd;
          }
          if (closerCardinal >= 3 || closerAll8 >= 5) {
            pix[k] = proj.rgb(
              rSum / closerAll8,
              gSum / closerAll8,
              bSum / closerAll8,
            );
            zb[k] = zSum / closerAll8;
          }
        }
      }
    }
  }

  return (sprite: Sprite(rw, rh, pix), anchorX: anchorX, anchorY: anchorY);
}
