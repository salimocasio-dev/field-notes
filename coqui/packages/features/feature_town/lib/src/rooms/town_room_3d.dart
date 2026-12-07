import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:flutter/foundation.dart' show protected, visibleForTesting;

/// The four orthogonal isometric diorama corners a 3D room can be viewed from.
enum TownRoomCorner {
  /// Camera at +X, +Y looking into the North (-Y) and West (-X) walls.
  se(0.0),

  /// Camera at -X, +Y looking into the North (-Y) and East (+X) walls.
  sw(math.pi / 2),

  /// Camera at -X, -Y looking into the South (+Y) and East (+X) walls.
  nw(math.pi),

  /// Camera at +X, -Y looking into the South (+Y) and West (-X) walls.
  ne(3 * math.pi / 2);

  const TownRoomCorner(this.yaw);

  /// Camera rotation in radians passed to [PpEngine].
  final double yaw;

  /// Returns the corner rotated by [delta] quarter-turns.
  TownRoomCorner rotated(int delta) =>
      TownRoomCorner.values[((index + delta) % 4 + 4) % 4];
}

/// Bidirectional mapping between canonical 2D floor layout coordinates and 3D world meters.
final class Town3dFloorSpace {
  const Town3dFloorSpace({
    required this.minLx,
    required this.maxLx,
    required this.minLy,
    required this.maxLy,
    required this.minWx,
    required this.maxWx,
    required this.minWy,
    required this.maxWy,
  });

  final double minLx, maxLx, minLy, maxLy;
  final double minWx, maxWx, minWy, maxWy;

  /// Converts canonical layout floor coordinates `(lx, ly)` to world meters `(x, y)`.
  ({double x, double y}) toWorld(double lx, double ly) {
    final tx = (lx - minLx) / (maxLx - minLx);
    final ty = (ly - minLy) / (maxLy - minLy);
    return (x: minWx + tx * (maxWx - minWx), y: minWy + ty * (maxWy - minWy));
  }

  /// Converts world meters `(wx, wy)` back to canonical layout floor coordinates `(x, y)`.
  ({double x, double y}) toLayout(double wx, double wy) {
    final tx = (wx - minWx) / (maxWx - minWx);
    final ty = (wy - minWy) / (maxWy - minWy);
    return (x: minLx + tx * (maxLx - minLx), y: minLy + ty * (maxLy - minLy));
  }

  /// Builds a canonical-floor [TownObstacleRect] from 3D world-space bounds.
  TownObstacleRect obstacleRect(
    double minX,
    double minY,
    double maxX,
    double maxY,
    String id,
  ) {
    final tl = toLayout(minX, minY);
    final br = toLayout(maxX, maxY);
    return TownObstacleRect(
      left: math.min(tl.x, br.x),
      top: math.min(tl.y, br.y),
      right: math.max(tl.x, br.x),
      bottom: math.max(tl.y, br.y),
      id: id,
    );
  }
}

/// Interactive 3D bounding-box hit target in a baked corner view.
final class Town3dHitTarget {
  Town3dHitTarget({
    required this.id,
    required this.box,
    required this.worldCenter,
    this.touchAreaId,
    this.itemId,
    this.doorwayId,
    this.standPoint,
    double smallThreshold = 22.0,
  }) : isSmall =
           math.max(box.maxX - box.minX, box.maxY - box.minY) < smallThreshold;

  final String id;
  final String? touchAreaId;
  final String? itemId;
  final String? doorwayId;
  final PpProjectedBox box;
  final PpWorldPoint worldCenter;
  final TownPoint? standPoint;
  final bool isSmall;

  /// Clamped picture-space bounding rectangle covering [box] inside `[picW] x [picH]`.
  TownPicRect screenRect(int picW, int picH) {
    final maxW = math.max(1.0, picW.toDouble());
    final maxH = math.max(1.0, picH.toDouble());
    final x0 = box.minX.clamp(0.0, math.max(0.0, maxW - 1.0)).toDouble();
    final y0 = box.minY.clamp(0.0, math.max(0.0, maxH - 1.0)).toDouble();
    final x1 = box.maxX.clamp(x0 + 1.0, maxW).toDouble();
    final y1 = box.maxY.clamp(y0 + 1.0, maxH).toDouble();
    return (x: x0, y: y0, w: math.max(1.0, x1 - x0), h: math.max(1.0, y1 - y0));
  }
}

/// Pre-baked 3D room state, engine, and projected hit targets for one corner and time block.
final class Town3dCornerBake {
  const Town3dCornerBake({
    required this.corner,
    required this.block,
    required this.baked,
    required this.engine,
    required this.floorSpace,
    required this.hitTargets,
    required this.doorwayRects,
    required this.touchRects,
    required this.itemRects,
    required this.light,
  });

  final TownRoomCorner corner;
  final TownTimeBlock block;
  final BakedSet baked;
  final PpEngine engine;
  final Town3dFloorSpace floorSpace;
  final List<Town3dHitTarget> hitTargets;
  final Map<String, TownPicRect> doorwayRects;
  final Map<String, TownPicRect> touchRects;
  final Map<String, TownPicRect> itemRects;
  final TownLight light;

  /// Resolves front-to-back 3D bounding-box hit-testing at picture coordinates `([px], [py])`.
  Town3dHitTarget? hitTest(
    double px,
    double py, {
    Set<String>? allowedItemIds,
    bool includeDoorways = true,
  }) {
    Town3dHitTarget? bestExact;
    var bestDepth = double.negativeInfinity;

    for (final t in hitTargets) {
      if (!includeDoorways && t.doorwayId != null) continue;
      if (allowedItemIds != null &&
          (t.itemId == null || !allowedItemIds.contains(t.itemId))) {
        continue;
      }
      final d = t.box.frontDepthAt(px, py);
      if (d == null) continue;
      if (d > bestDepth) {
        bestDepth = d;
        bestExact = t;
      }
    }
    if (bestExact != null) return bestExact;

    // Soft pad around small props (tableware, shelf jars, fruits) so taps stay forgiving.
    final pad = 4.0 * (engine.S / 46.0);
    Town3dHitTarget? bestSmall;
    var bestSmallDepth = double.negativeInfinity;
    var bestDistSq = double.infinity;
    for (final t in hitTargets) {
      if (!t.isSmall) continue;
      if (!includeDoorways && t.doorwayId != null) continue;
      if (allowedItemIds != null &&
          (t.itemId == null || !allowedItemIds.contains(t.itemId))) {
        continue;
      }
      final r = t.screenRect(engine.W, engine.H);
      if (px < r.x - pad ||
          px > r.x + r.w + pad ||
          py < r.y - pad ||
          py > r.y + r.h + pad) {
        continue;
      }
      final cx = r.x + r.w * 0.5;
      final cy = r.y + r.h * 0.5;
      final distSq = (px - cx) * (px - cx) + (py - cy) * (py - cy);
      final depth = t.box.maxDepth;
      if (depth > bestSmallDepth + 1e-6 ||
          ((depth - bestSmallDepth).abs() <= 1e-6 && distSq < bestDistSq)) {
        bestSmallDepth = depth;
        bestDistSq = distSq;
        bestSmall = t;
      }
    }
    return bestSmall;
  }

  /// Projects a canonical layout floor position `(lx, ly)` into picture coordinates and depth.
  ({double x, double y, double d}) projectFloor(double lx, double ly) {
    final w = floorSpace.toWorld(lx, ly);
    final p = engine.project(w.x, w.y, 0);
    return (x: p.sx, y: p.sy, d: p.d);
  }

  /// Unprojects a picture point `(px, py)` onto `z = 0` and maps back to canonical layout coordinates.
  TownPoint unprojectFloor(double px, double py) {
    final u = engine.unproject(px, py);
    final l = floorSpace.toLayout(u.x, u.y);
    return (x: l.x, y: l.y);
  }
}

/// Shared 3D room rendering, ground-masking, lighting, and depth-tested sprite blitting helpers.
abstract final class TownRoom3dRenderer {
  /// Marks every drawn pixel (`zb > -50`) as ground (`ground = 1`, `groundZ = zb`).
  /// Call right after drawing the 3D floor quad and before drawing walls or furniture.
  static void markFloorGround(PpEngine engine) {
    engine.invalidateBakedState();
    for (var i = 0; i < engine.zb.length; i++) {
      if (engine.zb[i] > -50.0) {
        engine.ground[i] = 1;
        engine.groundZ[i] = engine.zb[i];
      }
    }
  }

  /// Blits [sprite] with its anchor at `([sx], [sy])` against [engine.zb] using vertical depth elevation.
  static void blitDepthTested(
    PpEngine engine,
    Sprite sprite,
    double sx,
    double sy,
    double footDepth, {
    int? anchorX,
    int? anchorY,
    int alpha = 255,
    bool flipX = false,
    double depthBias = 0.08,
  }) {
    if (alpha <= 0) return;
    final ax = anchorX ?? (sprite.w >> 1);
    final ay = anchorY ?? sprite.h;
    final left = (sx + 0.5).floor() - ax;
    final top = (sy + 0.5).floor() - ay;
    final zDenom = engine.S * engine.COS;
    final fwdDenom = engine.S * engine.SIN;

    for (var y = 0; y < sprite.h; y++) {
      final destY = top + y;
      if (destY < 0 || destY >= engine.H) continue;
      final pixelD = y <= ay
          ? footDepth + ((ay - y) / zDenom) * engine.SIN + depthBias
          : footDepth + ((y - ay) / fwdDenom) * engine.COS + depthBias;
      final srcRow = y * sprite.w;
      final dstRow = destY * engine.W;
      for (var x = 0; x < sprite.w; x++) {
        final destX = left + x;
        if (destX < 0 || destX >= engine.W) continue;
        final c = sprite.px[srcRow + (flipX ? sprite.w - 1 - x : x)];
        final a = ((c >>> 24) & 255) * alpha ~/ 255;
        if (a == 0) continue;
        final idx = dstRow + destX;
        if (pixelD < engine.zb[idx]) continue;
        if (a >= 250) {
          engine.pix[idx] = 0xFF000000 | (c & 0xFFFFFF);
        } else {
          final d = engine.pix[idx];
          engine.pix[idx] = engine.rgb(
            (c & 255) * a / 255 + (d & 255) * (255 - a) / 255,
            (c >> 8 & 255) * a / 255 + (d >> 8 & 255) * (255 - a) / 255,
            (c >> 16 & 255) * a / 255 + (d >> 16 & 255) * (255 - a) / 255,
          );
        }
        if (a >= 128) {
          engine.zb[idx] = pixelD;
        }
      }
    }
  }

  /// Draws a high-res angled prop sprite at world `([wx], [wy], [floorZ])`
  /// with optional floor or surface contact shadow and depth-tested blitting.
  static void drawAngledProp(
    PpEngine engine,
    TownAngledPropSprite prop,
    double wx,
    double wy,
    double floorZ, {
    bool castShadow = true,
    double shadowRadius = 0.16,
    double depthBias = 0.08,
  }) {
    final p = engine.project(wx, wy, floorZ);
    if (castShadow) {
      if (floorZ <= 0.01) {
        engine.castShadow(wx, wy, 0.0, shadowRadius);
      } else {
        final rx = math.max(8.0, prop.sprite.w * 0.42);
        final ry = math.max(4.0, rx * 0.44);
        final cx = p.sx;
        final cy = p.sy;
        final x0 = math.max(0, (cx - rx).floor());
        final x1 = math.min(engine.W - 1, (cx + rx).ceil());
        final y0 = math.max(0, (cy - ry).floor());
        final y1 = math.min(engine.H - 1, (cy + ry).ceil());
        final minD = p.d - 0.35;
        final maxD = p.d + 0.18;
        for (var iy = y0; iy <= y1; iy++) {
          final dy = (iy + 0.5 - cy) / ry;
          final dy2 = dy * dy;
          if (dy2 >= 1.0) continue;
          final rowOff = iy * engine.W;
          for (var ix = x0; ix <= x1; ix++) {
            final idx = rowOff + ix;
            final zb = engine.zb[idx];
            if (zb < minD || zb > maxD) continue;
            final dx = (ix + 0.5 - cx) / rx;
            final q = dx * dx + dy2;
            if (q >= 1.0) continue;
            final falloff = (1.0 - q) * (1.0 - q);
            final shade = 1.0 - 0.22 * falloff;
            final c = engine.pix[idx];
            engine.pix[idx] = engine.rgb(
              (c & 0xFF) * shade,
              ((c >> 8) & 0xFF) * shade,
              ((c >> 16) & 0xFF) * shade,
            );
          }
        }
      }
    }
    blitDepthTested(
      engine,
      prop.sprite,
      p.sx,
      p.sy,
      p.d,
      anchorX: prop.anchorX,
      anchorY: prop.anchorY,
      depthBias: depthBias,
    );
  }

  static final Map<TownTimeBlock, ({Uint8List r, Uint8List g, Uint8List b})>
  _timeGradeLuts = {};

  /// Evaluates [PpBuild.shade] for a pre-resolved color [ramp], skipping noise/hash
  /// work when the entire `[base - maxDelta, base + maxDelta]` interval falls within one ramp index.
  static int shadeRamp(
    PpEngine e,
    List<int> ramp,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) {
    final maxDelta = 0.5 * grain.abs() + 0.125;
    final lo = (base - maxDelta - 1e-9).floor();
    final hi = (base + maxDelta + 1e-9).floor();
    if (lo == hi) {
      return ramp[lo < 0 ? 0 : (lo > 4 ? 4 : lo)];
    }
    final raw =
        (base +
                (e.noise(a * 3, b * 3) - 0.5) * grain +
                (e.hash((a * 40).truncate(), (b * 40).truncate()) - 0.5) * 0.25)
            .floor();
    return ramp[raw < 0 ? 0 : (raw > 4 ? 4 : raw)];
  }

  /// Evaluates [PpBuild.shade] with the same constant-interval fast path as [shadeRamp].
  static int shade(
    PpEngine e,
    List<num> c,
    double base, [
    double a = 0.0,
    double b = 0.0,
    double grain = 0.35,
  ]) => shadeRamp(e, e.rampOf(c), base, a, b, grain);

  /// Applies [TownLight] color grading for [block] across all drawn scene pixels (`zb > -50`).
  static void applyTimeGrading(PpEngine engine, TownTimeBlock block) {
    final luts = _timeGradeLuts.putIfAbsent(block, () {
      final light = TownLight.of(block);
      final r = Uint8List(256);
      final g = Uint8List(256);
      final b = Uint8List(256);
      for (var v = 0; v < 256; v++) {
        r[v] = (v * light.m[0] + light.a[0]).round().clamp(0, 255);
        g[v] = (v * light.m[1] + light.a[1]).round().clamp(0, 255);
        b[v] = (v * light.m[2] + light.a[2]).round().clamp(0, 255);
      }
      return (r: r, g: g, b: b);
    });
    final lutR = luts.r;
    final lutG = luts.g;
    final lutB = luts.b;
    final pix = engine.pix;
    final zb = engine.zb;
    for (var i = 0; i < pix.length; i++) {
      if (zb[i] <= -50.0) continue;
      final c = pix[i];
      pix[i] =
          (0xFF000000 |
              (lutB[(c >> 16) & 255] << 16) |
              (lutG[(c >> 8) & 255] << 8) |
              lutR[c & 255]) &
          0xFFFFFFFF;
    }
  }

  /// Adds a warm dithered sunlit patch onto floor pixels (`ground == 1 && zb == groundZ`).
  static void applyFloorSunPatch(
    PpEngine engine, {
    required double centerX,
    required double centerY,
    required double radiusX,
    required double radiusY,
    required TownTimeBlock block,
  }) {
    if (block == TownTimeBlock.evening || block == TownTimeBlock.night) return;
    final p = engine.project(centerX, centerY, 0);
    final strength = switch (block) {
      TownTimeBlock.morning => 0.16,
      TownTimeBlock.midday => 0.14,
      TownTimeBlock.afternoon => 0.20,
      TownTimeBlock.evening || TownTimeBlock.night => 0.0,
    };
    final rx = radiusX * engine.S;
    final ry = radiusY * engine.S * engine.SIN;
    final x0 = math.max(0, (p.sx - rx).floor());
    final x1 = math.min(engine.W - 1, (p.sx + rx).ceil());
    final y0 = math.max(0, (p.sy - ry).floor());
    final y1 = math.min(engine.H - 1, (p.sy + ry).ceil());
    for (var iy = y0; iy <= y1; iy++) {
      for (var ix = x0; ix <= x1; ix++) {
        final i = iy * engine.W + ix;
        if (engine.ground[i] == 0 || engine.zb[i] != engine.groundZ[i]) {
          continue;
        }
        final dx = (ix + 0.5 - p.sx) / rx;
        final dy = (iy + 0.5 - p.sy) / ry;
        final q = dx * dx + dy * dy;
        if (q >= 1.0) continue;
        final k = (1.0 - q) * strength;
        if (k < engine.bayerAt(ix, iy) * 0.25) continue;
        final c = engine.pix[i];
        engine.pix[i] = engine.rgb(
          (c & 255) + 255 * k * 0.75,
          ((c >> 8) & 255) + 236 * k * 0.65,
          ((c >> 16) & 255) + 172 * k * 0.35,
        );
      }
    }
  }

  /// Adds a warm evening/night ceiling lamp pool centered over world `(wx, wy, 0)`.
  static void applyCeilingLampPool(
    PpEngine engine, {
    required double wx,
    required double wy,
    required TownTimeBlock block,
  }) {
    if (block != TownTimeBlock.evening && block != TownTimeBlock.night) return;
    final p = engine.project(wx, wy, 0);
    final strength = block == TownTimeBlock.night ? 0.36 : 0.24;
    final radius = engine.S * 2.88;
    final ry = radius * 0.65;
    final x0 = math.max(0, (p.sx - radius).floor());
    final x1 = math.min(engine.W - 1, (p.sx + radius).ceil());
    final y0 = math.max(0, (p.sy - ry).floor());
    final y1 = math.min(engine.H - 1, (p.sy + ry).ceil());
    for (var iy = y0; iy <= y1; iy++) {
      for (var ix = x0; ix <= x1; ix++) {
        final i = iy * engine.W + ix;
        if (engine.zb[i] <= -50.0) continue;
        final dx = (ix + 0.5 - p.sx) / radius;
        final dy = (iy + 0.5 - p.sy) / ry;
        final q = dx * dx + dy * dy;
        if (q >= 1.0) continue;
        final k = (1.0 - q) * strength;
        if (k < engine.bayerAt(ix, iy) * 0.35) continue;
        final c = engine.pix[i];
        engine.pix[i] = engine.rgb(
          (c & 255) * (1.0 + k * 0.62) + 255 * k * 0.14,
          ((c >> 8) & 255) * (1.0 + k * 0.50) + 216 * k * 0.10,
          ((c >> 16) & 255) * (1.0 + k * 0.24) + 140 * k * 0.04,
        );
      }
    }
  }

  static TownPointBounds _sliceBounds(
    TownPointProp prop,
    (double, double) xSlice,
  ) {
    final b = prop.bounds;
    final spanX = b.maxX - b.minX;
    if (spanX <= 0) return b;
    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = double.negativeInfinity,
        maxY = double.negativeInfinity,
        maxZ = double.negativeInfinity;
    var found = false;
    for (var i = 0; i < prop.pointCount; i++) {
      final p = prop.pointAt(i);
      final frac = (p.x - b.minX) / spanX;
      if (frac < xSlice.$1 || frac > xSlice.$2) continue;
      found = true;
      if (p.x < minX) minX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.z < minZ) minZ = p.z;
      if (p.x > maxX) maxX = p.x;
      if (p.y > maxY) maxY = p.y;
      if (p.z > maxZ) maxZ = p.z;
    }
    if (!found) return b;
    return (
      minX: minX,
      minY: minY,
      minZ: minZ,
      maxX: maxX,
      maxY: maxY,
      maxZ: maxZ,
    );
  }

  static void _drawPointPropSliced(
    PpEngine e,
    TownPointProp prop,
    TownPointBounds subB,
    (double, double) xSlice,
    double x,
    double y,
    double floorZ, {
    required double yaw,
    required double scale,
    required bool castShadow,
  }) {
    final fullB = prop.bounds;
    final spanX = fullB.maxX - fullB.minX;
    final pivotX = (subB.minX + subB.maxX) / 2;
    final pivotZ = (subB.minZ + subB.maxZ) / 2;
    final cos = math.cos(yaw);
    final sin = math.sin(yaw);

    final lightLength = math.sqrt(
      e.SHADOW_X * e.SHADOW_X + e.SHADOW_Y * e.SHADOW_Y + 1,
    );
    double light(double nx, double ny, double nz) {
      final wx = nx * cos - ny * sin;
      final wy = nx * sin + ny * cos;
      final diffuse = (-e.SHADOW_X * wx - e.SHADOW_Y * wy + nz) / lightLength;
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
      if (spanX > 0) {
        final frac = (point.x - fullB.minX) / spanX;
        if (frac < xSlice.$1 || frac > xSlice.$2) continue;
      }
      final lx = point.x - pivotX;
      final ly = pivotZ - point.z;
      final px = x + (lx * cos - ly * sin) * scale;
      final py = y + (lx * sin + ly * cos) * scale;
      final z = floorZ + (point.y - subB.minY) * scale;
      final p = e.project(px, py, z);
      if (p.sx > -1 && p.sx < e.W && p.sy > -1 && p.sy < e.H) {
        final pixel = p.sy.truncate() * e.W + p.sx.truncate();
        if (p.d > e.zb[pixel]) {
          final normal = point.normal.index;
          final key = point.paletteIndex * lighting.length + normal;
          var color = colors[key];
          if (color == 0) {
            final base = prop.palette[point.paletteIndex];
            final l = lighting[normal];
            color = colors[key] = e.rgb(
              (base & 255) * l,
              ((base >> 8) & 255) * l,
              ((base >> 16) & 255) * l,
            );
          }
          e.zb[pixel] = p.d;
          e.pix[pixel] = color;
        }
      }
    }
    if (castShadow) {
      final r = math.max(
        0.06,
        math.max(subB.maxX - subB.minX, subB.maxZ - subB.minZ) * scale * 0.45,
      );
      e.castShadow(x, y, floorZ, r);
    }
  }

  /// Computes a projected 3D bounding box matching [prop]'s glTF bounds (or [fallbackSize] when null).
  static PpProjectedBox propBox(
    PpEngine engine,
    TownPointProp? prop,
    double wx,
    double wy,
    double floorZ, {
    required double scale,
    double yaw = 0,
    ({double w, double d, double h})? fallbackSize,
    (double, double)? xSlice,
  }) {
    final double halfW;
    final double halfD;
    final double h;
    if (prop != null) {
      final b = xSlice != null ? _sliceBounds(prop, xSlice) : prop.bounds;
      halfW = math.max(0.03, (b.maxX - b.minX) * scale * 0.5);
      halfD = math.max(0.03, (b.maxZ - b.minZ) * scale * 0.5);
      h = math.max(0.04, (b.maxY - b.minY) * scale);
    } else {
      final fb = fallbackSize ?? (w: 0.35, d: 0.35, h: 0.35);
      halfW = fb.w * 0.5;
      halfD = fb.d * 0.5;
      h = fb.h;
    }
    return engine.projectBox(
      (x: wx - halfW, y: wy - halfD, z: floorZ),
      (x: wx + halfW, y: wy + halfD, z: floorZ + h),
      yaw: yaw,
    );
  }

  /// Draws [prop] via [PpEngine.drawPointProp] and fills interior front-surface pinholes
  /// using a depth-discontinuity neighborhood check inside the prop's screen bounds.
  static void drawPointPropSolid(
    PpEngine e,
    TownPointProp prop,
    double wx,
    double wy,
    double floorZ, {
    required double scale,
    double yaw = 0,
    bool castShadow = true,
    (double, double)? xSlice,
  }) {
    final subB = xSlice != null ? _sliceBounds(prop, xSlice) : prop.bounds;
    void drawBase() {
      if (xSlice != null) {
        _drawPointPropSliced(
          e,
          prop,
          subB,
          xSlice,
          wx,
          wy,
          floorZ,
          yaw: yaw,
          scale: scale,
          castShadow: castShadow,
        );
      } else {
        e.drawPointProp(
          prop,
          wx,
          wy,
          floorZ,
          yaw: yaw,
          scale: scale,
          castShadow: castShadow,
        );
      }
    }

    final passes = scale >= 0.85 ? 2 : (scale >= 0.40 ? 1 : 0);
    if (passes == 0) {
      drawBase();
      return;
    }

    final box = propBox(
      e,
      prop,
      wx,
      wy,
      floorZ,
      scale: scale,
      yaw: yaw,
      xSlice: xSlice,
    );
    final x0 = math.max(0, box.minX.floor() - 1);
    final x1 = math.min(e.W - 1, box.maxX.ceil() + 1);
    final y0 = math.max(0, box.minY.floor() - 1);
    final y1 = math.min(e.H - 1, box.maxY.ceil() + 1);
    final rw = x1 - x0 + 1;
    final rh = y1 - y0 + 1;
    if (rw <= 2 || rh <= 2) {
      drawBase();
      return;
    }

    final count = rw * rh;
    final preZb = Float32List(count);
    for (var ly = 0; ly < rh; ly++) {
      final rowOff = (y0 + ly) * e.W + x0;
      final dstOff = ly * rw;
      for (var lx = 0; lx < rw; lx++) {
        preZb[dstOff + lx] = e.zb[rowOff + lx];
      }
    }

    drawBase();

    final drawn = Uint8List(count);
    for (var ly = 0; ly < rh; ly++) {
      final rowOff = (y0 + ly) * e.W + x0;
      final dstOff = ly * rw;
      for (var lx = 0; lx < rw; lx++) {
        final k = dstOff + lx;
        drawn[k] = e.zb[rowOff + lx] > preZb[k] ? 1 : 0;
      }
    }

    final snapPix = Uint32List(count);
    final snapZb = Float32List(count);
    final snapDrawn = Uint8List(count);

    for (var pass = 0; pass < passes; pass++) {
      for (var ly = 0; ly < rh; ly++) {
        final rowOff = (y0 + ly) * e.W + x0;
        final dstOff = ly * rw;
        for (var lx = 0; lx < rw; lx++) {
          final k = dstOff + lx;
          snapPix[k] = e.pix[rowOff + lx];
          snapZb[k] = e.zb[rowOff + lx];
          snapDrawn[k] = drawn[k];
        }
      }

      for (var ly = 1; ly < rh - 1; ly++) {
        final rowOff = (y0 + ly) * e.W + x0;
        final kRow = ly * rw;
        for (var lx = 1; lx < rw - 1; lx++) {
          final k = kRow + lx;
          final curD = snapDrawn[k] != 0 ? snapZb[k] : -100.0;
          final threshold = curD + 0.14;

          var closerCardinal = 0;
          var closerAll8 = 0;
          var rSum = 0.0;
          var gSum = 0.0;
          var bSum = 0.0;
          var zSum = 0.0;

          void sampleNeighbor(int nk, bool cardinal) {
            if (snapDrawn[nk] == 0) return;
            final nd = snapZb[nk];
            if (nd <= threshold) return;
            if (cardinal) closerCardinal++;
            closerAll8++;
            final c = snapPix[nk];
            rSum += c & 0xFF;
            gSum += (c >> 8) & 0xFF;
            bSum += (c >> 16) & 0xFF;
            zSum += nd;
          }

          sampleNeighbor(k - rw, true);
          sampleNeighbor(k + rw, true);
          sampleNeighbor(k - 1, true);
          sampleNeighbor(k + 1, true);
          sampleNeighbor(k - rw - 1, false);
          sampleNeighbor(k - rw + 1, false);
          sampleNeighbor(k + rw - 1, false);
          sampleNeighbor(k + rw + 1, false);

          if (closerCardinal >= 3 || closerAll8 >= 5) {
            final idx = rowOff + lx;
            e.pix[idx] = e.rgb(
              rSum / closerAll8,
              gSum / closerAll8,
              bSum / closerAll8,
            );
            e.zb[idx] = zSum / closerAll8;
            drawn[k] = 1;
          }
        }
      }
    }
  }

  /// Fast scanline cylinder renderer with shaded top ellipse and curved side wall.
  static void drawFastDrum(
    PpEngine e,
    PpBuild b,
    double cx,
    double cy,
    double z0,
    double z1,
    double r,
    List<num> color,
  ) {
    final top = e.project(cx, cy, z1);
    final bot = e.project(cx, cy, z0);
    final rx = r * e.S;
    final ry = r * e.S * e.SIN;
    if (rx < 0.25) return;

    final ramp = e.rampOf(color);
    final topColor = ramp[3];
    final xStart = math.max(0, (top.sx - rx).floor());
    final xEnd = math.min(e.W - 1, (top.sx + rx).ceil());

    final topY0 = math.max(0, (top.sy - ry).floor());
    final topY1 = math.min(e.H - 1, (top.sy + ry).ceil());
    for (var iy = topY0; iy <= topY1; iy++) {
      final ny = (iy + 0.5 - top.sy) / ry;
      final ny2 = ny * ny;
      if (ny2 > 1.0) continue;
      final rowOff = iy * e.W;
      final d = top.d + ny * r * e.COS;
      for (var ix = xStart; ix <= xEnd; ix++) {
        final nx = (ix + 0.5 - top.sx) / rx;
        if (nx * nx + ny2 > 1.0) continue;
        final idx = rowOff + ix;
        if (d > e.zb[idx]) {
          e.zb[idx] = d;
          e.pix[idx] = topColor;
        }
      }
    }

    final zDenom = e.S * e.COS;
    for (var ix = xStart; ix <= xEnd; ix++) {
      final nx = (ix + 0.5 - top.sx) / rx;
      final nx2 = nx * nx;
      if (nx2 > 1.0) continue;
      final ny = math.sqrt(1.0 - nx2);
      final yTop = top.sy + ny * ry;
      final yBot = bot.sy + ny * ry;
      final iyStart = math.max(0, (yTop - 0.5).ceil());
      final iyEnd = math.min(e.H - 1, (yBot - 0.5).floor());
      if (iyStart > iyEnd) continue;

      final t = (2.15 - 0.95 * nx + 0.25 * ny).clamp(0.0, 4.0);
      final idx0 = t.floor();
      final idx1 = math.min(4, idx0 + 1);
      final frac = t - idx0;
      final c0 = ramp[idx0];
      final c1 = ramp[idx1];
      final sideColor = frac <= 1e-4
          ? c0
          : e.rgb(
              (c0 & 0xFF) + ((c1 & 0xFF) - (c0 & 0xFF)) * frac,
              ((c0 >> 8) & 0xFF) +
                  (((c1 >> 8) & 0xFF) - ((c0 >> 8) & 0xFF)) * frac,
              ((c0 >> 16) & 0xFF) +
                  (((c1 >> 16) & 0xFF) - ((c0 >> 16) & 0xFF)) * frac,
            );

      final dFrontBase = bot.d + ny * r * e.COS;
      for (var iy = iyStart; iy <= iyEnd; iy++) {
        final z = z1 - (iy + 0.5 - yTop) / zDenom;
        final d = dFrontBase + (z - z0) * e.SIN;
        final idx = iy * e.W + ix;
        if (d > e.zb[idx]) {
          e.zb[idx] = d;
          e.pix[idx] = sideColor;
        }
      }
    }
  }

  /// Crisp z-buffered shaded 3D sphere centered at `([cx], [cy], [cz])`.
  static void drawFastSphere(
    PpEngine e,
    double cx,
    double cy,
    double cz,
    double r,
    int Function(double nx, double ny, double nz) colorFn,
  ) {
    final p = e.project(cx, cy, cz);
    final rp = math.max(r * e.S, 0.75);
    final y0 = math.max(0, (p.sy - rp).floor());
    final y1 = math.min(e.H - 1, (p.sy + rp).ceil());
    final x0 = math.max(0, (p.sx - rp).floor());
    final x1 = math.min(e.W - 1, (p.sx + rp).ceil());
    for (var iy = y0; iy <= y1; iy++) {
      final dy = (iy + 0.5 - p.sy) / rp;
      final dy2 = dy * dy;
      if (dy2 > 1.0) continue;
      final rowOff = iy * e.W;
      for (var ix = x0; ix <= x1; ix++) {
        final dx = (ix + 0.5 - p.sx) / rp;
        final nn = dx * dx + dy2;
        if (nn > 1.0) continue;
        final nz = math.sqrt(1.0 - nn);
        final d = p.d + r * nz;
        final idx = rowOff + ix;
        if (d <= e.zb[idx]) continue;
        final c = colorFn(dx, dy, nz);
        if (c == 0) continue;
        e.zb[idx] = d;
        e.pix[idx] = c;
      }
    }
  }

  /// Architectural cutaway floor slab sides and outer margin perimeter ring.
  static void drawSlabSides(
    PpEngine e,
    PpBuild b, {
    required double halfW,
    required double halfD,
    required double wallT,
    List<num> frontColor = const [118, 72, 54],
    List<num> sideColor = const [104, 64, 48],
    List<num> marginTone = const [92, 62, 48],
    double slabH = 0.22,
  }) {
    final outerW = halfW + wallT;
    final outerD = halfD + wallT;
    final slabZ = -slabH;
    final frontRamp = e.rampOf(frontColor);
    final sideRamp = e.rampOf(sideColor);
    final marginRamp = e.rampOf(marginTone);

    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace([-outerW, outerD, slabZ], [outerW * 2, 0.0, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => shadeRamp(e, frontRamp, 1.8, u * 6, v));
    }
    if (e.cameraFacing(0, -1) > 0) {
      b.planeFace([-outerW, -outerD, slabZ], [outerW * 2, 0.0, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => shadeRamp(e, frontRamp, 1.4, u * 6, v));
    }
    if (e.cameraFacing(1, 0) > 0) {
      b.planeFace([outerW, -outerD, slabZ], [0.0, outerD * 2, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => shadeRamp(e, sideRamp, 1.3, u * 6, v));
    }
    if (e.cameraFacing(-1, 0) > 0) {
      b.planeFace([-outerW, -outerD, slabZ], [0.0, outerD * 2, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => shadeRamp(e, sideRamp, 1.5, u * 6, v));
    }

    b.planeFace([-outerW, -outerD, -0.004], [outerW * 2, 0.0, 0.0], [
      0.0,
      wallT,
      0.0,
    ], (u, v, _, _) => shadeRamp(e, marginRamp, 2.2, u, v));
    b.planeFace([-outerW, halfD, -0.004], [outerW * 2, 0.0, 0.0], [
      0.0,
      wallT,
      0.0,
    ], (u, v, _, _) => shadeRamp(e, marginRamp, 2.2, u, v));
    b.planeFace([-outerW, -halfD, -0.004], [wallT, 0.0, 0.0], [
      0.0,
      halfD * 2,
      0.0,
    ], (u, v, _, _) => shadeRamp(e, marginRamp, 2.2, u, v));
    b.planeFace([halfW, -halfD, -0.004], [wallT, 0.0, 0.0], [
      0.0,
      halfD * 2,
      0.0,
    ], (u, v, _, _) => shadeRamp(e, marginRamp, 2.2, u, v));
  }

  /// Woven 3D floor threshold mat inside a doorway opening.
  static void drawDoorwayMat(
    PpEngine e,
    PpBuild b, {
    required double x0,
    required double y0,
    required double x1,
    required double y1,
    List<num> borderRgb = const [142, 88, 56],
    List<num> stripeA = const [198, 120, 78],
    List<num> stripeB = const [218, 152, 98],
  }) {
    final dx = x1 - x0;
    final dy = y1 - y0;
    final uBins = math.max(3, (dx * 8.0).round());
    final vBins = math.max(3, (dy * 8.0).round());
    final uBorder = dx >= dy ? 0.06 : 0.14;
    final vBorder = dy >= dx ? 0.06 : 0.12;
    b.planeFace([x0, y0, 0.02], [dx, 0.0, 0.0], [0.0, dy, 0.0], (u, v, _, _) {
      final border =
          u < uBorder || u > 1.0 - uBorder || v < vBorder || v > 1.0 - vBorder;
      if (border) return e.rgb(borderRgb[0], borderRgb[1], borderRgb[2]);
      final stripe = ((u * uBins).floor() + (v * vBins).floor()).isEven;
      final rgb = stripe ? stripeA : stripeB;
      return e.rgb(rgb[0], rgb[1], rgb[2]);
    });
    b.fastBlock(x0, y0, 0.0, x1, y1, 0.02, [
      (borderRgb[0] * 0.94).round(),
      (borderRgb[1] * 0.94).round(),
      (borderRgb[2] * 0.94).round(),
    ]);
  }

  /// Draws a crisp 3D wooden picture frame (wall-mounted or freestanding) with
  /// a recognizable stylized portrait inside for [itemId].
  static void drawFramedPortrait(
    PpEngine e,
    PpBuild b, {
    required String itemId,
    required double cx,
    required double cy,
    required double z0,
    double width = 0.42,
    double height = 0.48,
    double depth = 0.05,
    bool freestanding = false,
    List<num> frameColor = const [122, 82, 48],
  }) {
    final hw = width * 0.5;
    final hd = depth * 0.5;
    b.fastBlock(
      cx - hw,
      cy - hd,
      z0,
      cx + hw,
      cy + hd,
      z0 + height,
      frameColor,
    );
    if (freestanding) {
      b.fastBlock(
        cx - hw * 0.88,
        cy - hd * 1.9,
        z0,
        cx + hw * 0.88,
        cy + hd * 1.9,
        z0 + 0.032,
        [
          (frameColor[0] * 0.72).round(),
          (frameColor[1] * 0.72).round(),
          (frameColor[2] * 0.72).round(),
        ],
      );
    }

    int paintPixel(double u, double v) =>
        _portraitPixel(e, itemId, u, v, frameColor);

    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace([cx - hw, cy + hd + 0.006, z0], [width, 0.0, 0.0], [
        0.0,
        0.0,
        height,
      ], (u, v, _, _) => paintPixel(u, v));
    }
    if (freestanding && e.cameraFacing(0, -1) > 0) {
      b.planeFace([cx + hw, cy - hd - 0.006, z0], [-width, 0.0, 0.0], [
        0.0,
        0.0,
        height,
      ], (u, v, _, _) => paintPixel(u, v));
    }
  }

  static int _portraitPixel(
    PpEngine e,
    String itemId,
    double u,
    double v,
    List<num> frameColor,
  ) {
    if (u < 0.11 || u > 0.89 || v < 0.10 || v > 0.90) {
      final innerEdge = u > 0.09 && u < 0.91 && v > 0.08 && v < 0.92;
      final k = innerEdge ? 0.78 : (0.94 + 0.12 * v);
      return e.rgb(frameColor[0] * k, frameColor[1] * k, frameColor[2] * k);
    }
    if (u < 0.18 || u > 0.82 || v < 0.17 || v > 0.83) {
      return e.rgb(246, 238, 220);
    }
    final mx = (u - 0.18) / 0.64;
    final my = (v - 0.17) / 0.66;

    int paintSingle({
      required List<int> bgTop,
      required List<int> bgBot,
      required List<int> skin,
      required List<int> hair,
      required List<int> shirt,
      double cx = 0.50,
      double headY = 0.62,
      double headR = 0.20,
      double torsoW = 0.34,
      bool glasses = false,
      bool longHair = false,
      bool curly = false,
      bool bun = false,
      bool cap = false,
      bool bow = false,
      bool beard = false,
      bool baby = false,
    }) {
      var r = e.lerp(bgBot[0], bgTop[0], my);
      var g = e.lerp(bgBot[1], bgTop[1], my);
      var b = e.lerp(bgBot[2], bgTop[2], my);

      // Shoulders & torso
      final shoulderTop = headY - headR * 0.88;
      if (my <= shoulderTop) {
        final ty = (shoulderTop - my) / math.max(0.1, shoulderTop);
        final halfSpan = torsoW * (0.58 + 0.42 * math.sqrt(ty.clamp(0.0, 1.0)));
        if ((mx - cx).abs() <= halfSpan) {
          r = shirt[0].toDouble();
          g = shirt[1].toDouble();
          b = shirt[2].toDouble();
          // Neck / collar V
          if (my > shoulderTop - 0.10 && (mx - cx).abs() < headR * 0.38) {
            r = skin[0] * 0.92;
            g = skin[1] * 0.92;
            b = skin[2] * 0.92;
          } else if (baby && my < shoulderTop - 0.08) {
            // Cute pastel blanket stripe
            if (((mx * 10).floor() + (my * 10).floor()).isEven) {
              r = 248;
              g = 246;
              b = 236;
            }
          }
        }
      }

      // Back hair (bun or long hair falling past shoulders)
      if (longHair) {
        final inLong =
            (mx - cx).abs() <= headR * 1.18 &&
            my <= headY + headR * 0.55 &&
            my >= shoulderTop - 0.14;
        if (inLong) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }
      }
      if (bun) {
        final bx = (mx - cx) / (headR * 0.55);
        final by = (my - (headY + headR * 1.08)) / (headR * 0.45);
        if (bx * bx + by * by <= 1.0) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }
      }

      // Head
      final hx = (mx - cx) / (headR * 0.92);
      final hy = (my - headY) / headR;
      final hq = hx * hx + hy * hy;
      if (hq <= 1.0) {
        r = skin[0].toDouble();
        g = skin[1].toDouble();
        b = skin[2].toDouble();

        // Beard / mustache accent
        if (beard && hy < -0.18 && hx.abs() < 0.72) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }

        // Crown hair inside head silhouette
        final hairLine = baby ? 0.58 : 0.34;
        if (hy > hairLine ||
            (curly && hy > 0.18 && hx.abs() > 0.55) ||
            (hy > 0.15 && hx.abs() > 0.78)) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }

        // Rosy cheeks
        if ((baby || bow) &&
            (hy + 0.14).abs() < 0.18 &&
            (hx.abs() - 0.52).abs() < 0.18) {
          r = 236;
          g = 148;
          b = 142;
        }

        // Eyes
        final eyeY = headY + headR * 0.08;
        final eyeDx = (mx - cx).abs() - headR * 0.34;
        final eyeDy = my - eyeY;
        if (eyeDx * eyeDx + eyeDy * eyeDy <= (headR * 0.13) * (headR * 0.13)) {
          r = 34;
          g = 28;
          b = 26;
        }

        // Glasses rim & bridge
        if (glasses) {
          final gx = ((mx - cx).abs() - headR * 0.34) / (headR * 0.25);
          final gy = (my - eyeY) / (headR * 0.22);
          final gq = gx * gx + gy * gy;
          if (gq >= 0.52 && gq <= 1.05 ||
              ((mx - cx).abs() <= headR * 0.12 &&
                  (my - eyeY).abs() <= headR * 0.05)) {
            r = 56;
            g = 48;
            b = 44;
          }
        }

        // Smile
        final smileY = headY - headR * 0.36;
        if ((my - smileY).abs() < headR * 0.09 &&
            (mx - cx).abs() < headR * 0.30) {
          r = 166;
          g = 72;
          b = 68;
        }
      }

      // Curly puff halo
      if (curly) {
        final cxp = (mx - cx) / (headR * 1.18);
        final cyp = (my - (headY + headR * 0.38)) / (headR * 0.92);
        if (cxp * cxp + cyp * cyp <= 1.0 && my > headY + headR * 0.26) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }
      }

      // Cap
      if (cap &&
          my >= headY + headR * 0.42 &&
          my <= headY + headR * 1.18 &&
          (mx - cx).abs() <= headR * 1.05) {
        r = 216;
        g = 74;
        b = 64;
      }

      // Bow / flower clip
      if (bow &&
          (mx - (cx + headR * 0.65)).abs() < headR * 0.28 &&
          (my - (headY + headR * 0.72)).abs() < headR * 0.22) {
        r = 242;
        g = 104;
        b = 148;
      }

      return e.rgb(r, g, b);
    }

    switch (itemId) {
      case 'item_grandparent':
        const bgTop = [250, 224, 174];
        const bgBot = [226, 186, 128];
        if (mx < 0.50) {
          return paintSingle(
            bgTop: bgTop,
            bgBot: bgBot,
            skin: const [198, 146, 108],
            hair: const [226, 226, 230],
            shirt: const [212, 162, 68],
            cx: 0.29,
            headY: 0.60,
            headR: 0.16,
            torsoW: 0.24,
            glasses: true,
          );
        }
        return paintSingle(
          bgTop: bgTop,
          bgBot: bgBot,
          skin: const [204, 152, 114],
          hair: const [232, 232, 236],
          shirt: const [66, 148, 152],
          cx: 0.71,
          headY: 0.59,
          headR: 0.16,
          torsoW: 0.24,
          glasses: true,
          bun: true,
        );
      case 'item_mom':
        return paintSingle(
          bgTop: const [252, 214, 186],
          bgBot: const [236, 172, 142],
          skin: const [204, 150, 112],
          hair: const [74, 46, 32],
          shirt: const [228, 106, 92],
          longHair: true,
        );
      case 'item_dad':
        return paintSingle(
          bgTop: const [196, 226, 246],
          bgBot: const [148, 188, 222],
          skin: const [192, 138, 100],
          hair: const [52, 36, 28],
          shirt: const [54, 96, 136],
          beard: true,
        );
      case 'item_brother':
        return paintSingle(
          bgTop: const [192, 234, 218],
          bgBot: const [142, 202, 182],
          skin: const [200, 146, 108],
          hair: const [48, 34, 26],
          shirt: const [56, 136, 214],
          curly: true,
        );
      case 'item_sister':
        return paintSingle(
          bgTop: const [246, 212, 232],
          bgBot: const [222, 172, 204],
          skin: const [206, 152, 114],
          hair: const [64, 40, 28],
          shirt: const [238, 186, 68],
          longHair: true,
          bow: true,
        );
      case 'item_baby':
        return paintSingle(
          bgTop: const [252, 242, 198],
          bgBot: const [236, 218, 156],
          skin: const [214, 164, 128],
          hair: const [82, 54, 38],
          shirt: const [128, 196, 236],
          headY: 0.64,
          headR: 0.22,
          torsoW: 0.30,
          baby: true,
        );
      case 'item_family':
        const bgTop = [252, 224, 176];
        const bgBot = [228, 184, 128];
        if (my > 0.44) {
          if (mx < 0.50) {
            return paintSingle(
              bgTop: bgTop,
              bgBot: bgBot,
              skin: const [192, 138, 100],
              hair: const [52, 36, 28],
              shirt: const [54, 96, 136],
              cx: 0.30,
              headY: 0.72,
              headR: 0.14,
              torsoW: 0.22,
              beard: true,
            );
          }
          return paintSingle(
            bgTop: bgTop,
            bgBot: bgBot,
            skin: const [204, 150, 112],
            hair: const [74, 46, 32],
            shirt: const [228, 106, 92],
            cx: 0.70,
            headY: 0.72,
            headR: 0.14,
            torsoW: 0.22,
            longHair: true,
          );
        }
        if (mx < 0.50) {
          return paintSingle(
            bgTop: bgTop,
            bgBot: bgBot,
            skin: const [202, 148, 110],
            hair: const [52, 36, 28],
            shirt: const [66, 156, 216],
            cx: 0.33,
            headY: 0.42,
            headR: 0.12,
            torsoW: 0.18,
          );
        }
        return paintSingle(
          bgTop: bgTop,
          bgBot: bgBot,
          skin: const [206, 152, 114],
          hair: const [64, 40, 28],
          shirt: const [238, 186, 68],
          cx: 0.67,
          headY: 0.42,
          headR: 0.12,
          torsoW: 0.18,
          bow: true,
        );
      case 'item_boy':
        return paintSingle(
          bgTop: const [184, 230, 244],
          bgBot: const [132, 194, 216],
          skin: const [198, 144, 106],
          hair: const [48, 34, 26],
          shirt: const [72, 168, 98],
          cap: true,
        );
      case 'item_girl':
        return paintSingle(
          bgTop: const [252, 224, 206],
          bgBot: const [236, 186, 162],
          skin: const [204, 152, 114],
          hair: const [58, 36, 26],
          shirt: const [226, 102, 134],
          longHair: true,
          bow: true,
        );
      case 'item_friend':
      default:
        return paintSingle(
          bgTop: const [212, 238, 202],
          bgBot: const [162, 206, 152],
          skin: const [172, 118, 82],
          hair: const [40, 28, 22],
          shirt: const [242, 198, 66],
          curly: true,
        );
    }
  }
}

/// Shared native-resolution (1260x1080) 4-corner 3D diorama room builder & LRU cache.
abstract class Town3dRoomScene {
  Town3dRoomScene({this.pointPack, this.angledPropPack});

  static const int defaultWidth = 1260;
  static const int defaultHeight = 1080;
  static const double defaultScale = 138.0;
  static const double defaultOriginX = 0.0;
  static const double defaultOriginY = 150.0;
  static const int defaultRoomMarginX = 48;
  static const int defaultRoomMarginY = 72;
  static const int maxCachedCorners = 4;

  final TownPointPack? pointPack;
  final TownAngledPropPack? angledPropPack;

  int get width => defaultWidth;
  int get height => defaultHeight;
  double get scale => defaultScale;
  double get originX => defaultOriginX;
  double get originY => defaultOriginY;
  int get marginX => defaultRoomMarginX;
  int get marginY => defaultRoomMarginY;

  String get roomId;
  Town3dFloorSpace get roomFloorSpace;
  Map<String, TownPoint> get roomSafeSpots;
  List<TownObstacleRect> get obstacles;

  /// Builds floor, walls, architectural fixtures, props, and hit targets for [corner] and [block].
  void buildRoomGeometry(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  );

  /// Optional 3D-aligned threshold override in canonical floor coordinates for [doorwayId].
  TownPoint? doorwayThresholdPoint(String doorwayId) => null;

  /// Dynamic pre-actor overlays rendered before shadows & character sprites.
  void drawDynamicPreActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {}

  /// Dynamic post-actor overlays rendered after character sprites.
  void drawDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {}

  /// Optional floor sunlight patch during daytime blocks.
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch => null;

  /// Optional ceiling lamp pool during evening/night blocks.
  ({double wx, double wy})? get ceilingLampPool => const (wx: 0.0, wy: -0.1);

  /// Computes the integer-scaled [StoryFrame] for a 3D room viewport.
  static StoryFrame stageFrameForViewport({
    required double availW,
    required double availH,
    required double dpr,
    required int pictureW,
    required int pictureH,
    required int cameraZoom,
    int roomMarginY = defaultRoomMarginY,
  }) {
    final devW = math.max(1.0, availW * dpr);
    final devH = math.max(1.0, availH * dpr);
    int roundUp6(int v) => ((v + 5) ~/ 6) * 6;
    int roundDown6(int v) => math.max(6, (v ~/ 6) * 6);
    final maxPicW = roundDown6(pictureW);
    final maxPicH = roundDown6(pictureH);
    if (cameraZoom > 1) {
      final maxPlayH = math.max(306.0, (pictureH - 2 * roomMarginY).toDouble());
      final k = math.max(1, (devH / maxPlayH).ceil());
      final w = math.min(maxPicW, math.max(12, roundUp6((devW / k).ceil())));
      final h = math.min(maxPicH, math.max(12, roundUp6((devH / k).ceil())));
      return StoryFrame(w, h, k);
    }
    final fit = math.min(devW / pictureW, devH / pictureH);
    if (fit >= 1.0) {
      final k = math.max(1, fit.floor());
      return StoryFrame(maxPicW, maxPicH, k);
    }
    final w = math.min(
      maxPicW,
      math.max(12, roundDown6((pictureW * fit).floor())),
    );
    final h = math.min(
      maxPicH,
      math.max(12, roundDown6((pictureH * fit).floor())),
    );
    return StoryFrame(w, h, 1);
  }

  final Map<TownRoomCorner, PpEngine> _engines = {};
  final Map<(TownTimeBlock, TownRoomCorner), Town3dCornerBake> _cache = {};
  int _bakeCount = 0;

  /// Total number of full corner bakes performed by this scene instance.
  @visibleForTesting
  int get debugBakeCount => _bakeCount;

  /// Number of corner bakes currently retained in the LRU cache.
  int get cachedBakeCount => _cache.length;

  /// Returns the lazily baked 3D corner state for `([block], [corner])`.
  Town3dCornerBake bakeFor(TownTimeBlock block, TownRoomCorner corner) {
    final key = (block, corner);
    final existing = _cache.remove(key);
    if (existing != null) {
      _cache[key] = existing;
      return existing;
    }
    _cache.removeWhere((k, _) => k.$2 == corner);
    final baked = _bake(block, corner);
    _cache[key] = baked;
    while (_cache.length > maxCachedCorners) {
      _cache.remove(_cache.keys.first);
    }
    return baked;
  }

  /// Projects a canonical layout floor position `(lx, ly)` in [corner] view.
  ({double x, double y, double d}) projectFloor(
    double lx,
    double ly,
    TownRoomCorner corner, {
    TownTimeBlock block = TownTimeBlock.morning,
  }) => bakeFor(block, corner).projectFloor(lx, ly);

  /// Hysteresis-guarded corner suggestion from the player's canonical floor position `(lx, ly)`.
  TownRoomCorner suggestCornerForPlayer(
    double lx,
    double ly,
    TownRoomCorner current,
  ) {
    final w = roomFloorSpace.toWorld(lx, ly);
    final wx = w.x;
    final wy = w.y;

    if (wx.abs() < 1.45 && wy > -1.45 && wy < 1.65) {
      return current;
    }

    final keepCurrent = switch (current) {
      TownRoomCorner.se => wx < 1.75 && wy < 1.95,
      TownRoomCorner.sw => wx > -1.75 && wy < 1.95,
      TownRoomCorner.nw => wx > -1.75 && wy > -1.25,
      TownRoomCorner.ne => wx < 1.75 && wy > -1.25,
    };
    if (keepCurrent) return current;

    if (wy >= 1.95) {
      return wx >= 0 ? TownRoomCorner.nw : TownRoomCorner.ne;
    }
    return wx <= 0 ? TownRoomCorner.se : TownRoomCorner.sw;
  }

  /// Converts 3D world meters `(wx, wy)` to canonical floor layout coordinates.
  @protected
  TownPoint standAtWorld(double wx, double wy) {
    final l = roomFloorSpace.toLayout(wx, wy);
    return (x: l.x, y: l.y);
  }

  /// Small-prop threshold scaled for this scene's projection scale.
  @protected
  double get smallHitThreshold => 22.0 * (scale / 46.0);

  /// Places a prop using `angledPropPack` -> `pointPack` -> `turnedBox` fallback
  /// and optionally registers a [Town3dHitTarget] in [out].
  @protected
  void placeProp(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out, {
    required String id,
    String? touchAreaId,
    String? itemId,
    required String propId,
    required double wx,
    required double wy,
    required double floorZ,
    required double propScale,
    required int angledHeightPx,
    double yaw = 0.0,
    double facingYaw = math.pi / 2,
    bool castShadow = true,
    bool surfaceContactShadow = true,
    TownPoint? standPoint,
    ({double w, double d, double h})? fallbackSize,
    List<num> fallbackColor = const [184, 154, 122],
    (double, double)? xSlice,
  }) {
    final pack = pointPack;
    final angled = angledPropPack;
    final prop = pack?[propId];
    if (angled != null && angled.contains(propId)) {
      final propCorner = TownAngledPropCorner.fromWorldYaw(
        propFacingYaw: facingYaw,
        cameraCornerYaw: corner.yaw,
      );
      final angledSprite = angled.sprite(
        propId,
        corner: propCorner,
        height: angledHeightPx,
        xSlice: xSlice,
      );
      if (angledSprite != null) {
        TownRoom3dRenderer.drawAngledProp(
          e,
          angledSprite,
          wx,
          wy,
          floorZ,
          castShadow: floorZ <= 0.01 ? castShadow : surfaceContactShadow,
          shadowRadius: floorZ <= 0.01 ? math.max(0.18, propScale * 0.42) : 0.0,
        );
      }
    } else if (prop != null) {
      TownRoom3dRenderer.drawPointPropSolid(
        e,
        prop,
        wx,
        wy,
        floorZ,
        yaw: yaw,
        scale: propScale,
        castShadow: castShadow,
        xSlice: xSlice,
      );
    } else {
      final fb = fallbackSize ?? (w: 0.35, d: 0.35, h: 0.35);
      b.turnedBox(
        wx,
        wy,
        floorZ,
        floorZ + fb.h,
        fb.w * 0.5,
        fb.d * 0.5,
        yaw,
        fallbackColor,
      );
    }
    if (touchAreaId != null || itemId != null) {
      final box = TownRoom3dRenderer.propBox(
        e,
        prop,
        wx,
        wy,
        floorZ,
        scale: propScale,
        yaw: yaw,
        fallbackSize: fallbackSize,
        xSlice: xSlice,
      );
      out.add(
        Town3dHitTarget(
          id: id,
          touchAreaId: touchAreaId,
          itemId: itemId,
          box: box,
          worldCenter: (x: wx, y: wy, z: floorZ),
          standPoint: standPoint,
          smallThreshold: smallHitThreshold,
        ),
      );
    }
  }

  static (int, int, int)? _cachedBackdropKey;
  static Uint32List? _cachedBackdropPix;

  /// Clears the static ambient backdrop pixel cache (for deterministic unit tests).
  @visibleForTesting
  static void resetBackdropCacheForTest() {
    _cachedBackdropKey = null;
    _cachedBackdropPix = null;
  }

  /// Fills the warm ambient charcoal vignette backdrop around the room stage.
  @protected
  void fillAmbientBackdrop(PpEngine e, TownTimeBlock block) {
    final paletteVariant = switch (block) {
      TownTimeBlock.evening => 1,
      TownTimeBlock.night => 2,
      _ => 0,
    };
    final key = (width, height, paletteVariant);
    final cached = _cachedBackdropPix;
    if (_cachedBackdropKey == key &&
        cached != null &&
        cached.length == e.pix.length) {
      e.pix.setRange(0, e.pix.length, cached);
      return;
    }

    final (centerRgb, edgeRgb) = switch (paletteVariant) {
      1 => (const [26, 23, 30], const [17, 15, 22]),
      2 => (const [18, 20, 30], const [12, 14, 22]),
      _ => (const [38, 33, 36], const [24, 21, 26]),
    };
    final edgeR = edgeRgb[0].toDouble();
    final edgeG = edgeRgb[1].toDouble();
    final edgeB = edgeRgb[2].toDouble();
    final dr = (centerRgb[0] - edgeRgb[0]).toDouble();
    final dg = (centerRgb[1] - edgeRgb[1]).toDouble();
    final db = (centerRgb[2] - edgeRgb[2]).toDouble();

    final cxBg = width * 0.5;
    final cyBg = height * 0.46;
    final invRx = 1.0 / (width * 0.58);
    final invRy = 1.0 / (height * 0.58);
    final invH = 0.25 / math.max(1, height - 1);

    final buf = Uint32List(width * height);
    for (var py = 0; py < height; py++) {
      final dy = (py - cyBg) * invRy;
      final dy2 = dy * dy;
      final vert = 1.0 - py * invH;
      final rowOff = py * width;
      for (var px = 0; px < width; px++) {
        final dx = (px - cxBg) * invRx;
        final rawR2 = dx * dx + dy2;
        final r2 = rawR2 < 0.0 ? 0.0 : (rawR2 > 1.0 ? 1.0 : rawR2);
        final rawT = (1.0 - r2) * vert;
        final t = rawT < 0.0 ? 0.0 : (rawT > 1.0 ? 1.0 : rawT);
        final r = (edgeR + dr * t).truncate();
        final g = (edgeG + dg * t).truncate();
        final b = (edgeB + db * t).truncate();
        buf[rowOff + px] = (0xFF000000 | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
    _cachedBackdropKey = key;
    _cachedBackdropPix = buf;
    e.pix.setRange(0, buf.length, buf);
  }

  Town3dCornerBake _bake(TownTimeBlock block, TownRoomCorner corner) {
    _bakeCount++;
    final e = _engines.putIfAbsent(
      corner,
      () => PpEngine(
        w: width,
        h: height,
        s: scale,
        originX: originX,
        originY: originY,
        yaw: corner.yaw,
      ),
    );
    final b = PpBuild(e);
    fillAmbientBackdrop(e, block);
    e.zb.fillRange(0, e.zb.length, -100.0);
    e.ground.fillRange(0, e.ground.length, 0);
    e.groundZ.fillRange(0, e.groundZ.length, -100.0);
    e.kinds.fillRange(0, e.kinds.length, 0);
    e.staticShadow.fillRange(0, e.staticShadow.length, 0);
    e.shadowMask.fillRange(0, e.shadowMask.length, 0);

    final hitTargets = <Town3dHitTarget>[];
    buildRoomGeometry(e, b, corner, block, hitTargets);

    e.applyShadows(e.groundZ);
    final sunPatch = floorSunPatch;
    if (sunPatch != null) {
      TownRoom3dRenderer.applyFloorSunPatch(
        e,
        centerX: sunPatch.centerX,
        centerY: sunPatch.centerY,
        radiusX: sunPatch.radiusX,
        radiusY: sunPatch.radiusY,
        block: block,
      );
    }
    TownRoom3dRenderer.applyTimeGrading(e, block);
    final lampPool = ceilingLampPool;
    if (lampPool != null) {
      TownRoom3dRenderer.applyCeilingLampPool(
        e,
        wx: lampPool.wx,
        wy: lampPool.wy,
        block: block,
      );
    }

    e.bakedPix.setRange(0, e.pix.length, e.pix);
    e.bakedZ.setRange(0, e.zb.length, e.zb);
    final baked = BakedSet.capture(e);

    final doorwayRects = <String, TownPicRect>{};
    final touchRects = <String, TownPicRect>{};
    final itemRects = <String, TownPicRect>{};
    for (final t in hitTargets) {
      final r = t.screenRect(width, height);
      if (t.doorwayId != null) doorwayRects[t.doorwayId!] = r;
      if (t.touchAreaId != null) touchRects[t.touchAreaId!] = r;
      if (t.itemId != null) itemRects[t.itemId!] = r;
    }

    return Town3dCornerBake(
      corner: corner,
      block: block,
      baked: baked,
      engine: e,
      floorSpace: roomFloorSpace,
      hitTargets: List.unmodifiable(hitTargets),
      doorwayRects: Map.unmodifiable(doorwayRects),
      touchRects: Map.unmodifiable(touchRects),
      itemRects: Map.unmodifiable(itemRects),
      light: TownLight.of(block),
    );
  }
}
