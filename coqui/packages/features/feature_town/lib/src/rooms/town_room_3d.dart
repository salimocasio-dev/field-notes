import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_room_art.dart';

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
  }) : isSmall = math.max(box.maxX - box.minX, box.maxY - box.minY) < 22.0;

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

    // Soft 4px pad around small props (tableware, shelf jars, fruits) so taps stay forgiving.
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
      if (px < r.x - 4.0 ||
          px > r.x + r.w + 4.0 ||
          py < r.y - 4.0 ||
          py > r.y + r.h + 4.0) {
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
  }) {
    if (alpha <= 0) return;
    final left = (sx + 0.5).floor() - (anchorX ?? (sprite.w >> 1));
    final top = (sy + 0.5).floor() - (anchorY ?? sprite.h);
    final zDenom = engine.S * engine.COS;

    for (var y = 0; y < sprite.h; y++) {
      final destY = top + y;
      if (destY < 0 || destY >= engine.H) continue;
      final z = (sprite.h - 1 - y) / zDenom;
      final pixelD = footDepth + z * engine.SIN + 0.08;
      for (var x = 0; x < sprite.w; x++) {
        final destX = left + x;
        if (destX < 0 || destX >= engine.W) continue;
        final c = sprite.px[y * sprite.w + (flipX ? sprite.w - 1 - x : x)];
        final a = ((c >> 24) & 255) * alpha ~/ 255;
        if (a == 0) continue;
        final idx = destY * engine.W + destX;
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
        engine.zb[idx] = pixelD;
      }
    }
  }

  /// Applies [TownLight] color grading for [block] across all drawn scene pixels (`zb > -50`).
  static void applyTimeGrading(PpEngine engine, TownTimeBlock block) {
    final light = TownLight.of(block);
    for (var i = 0; i < engine.pix.length; i++) {
      if (engine.zb[i] <= -50.0) continue;
      engine.pix[i] = light.apply(engine.pix[i]);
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
    final radius = 92.0;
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
  }) {
    final double halfW;
    final double halfD;
    final double h;
    if (prop != null) {
      final b = prop.bounds;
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
  }) {
    final passes = scale >= 0.85 ? 2 : (scale >= 0.40 ? 1 : 0);
    if (passes == 0) {
      e.drawPointProp(
        prop,
        wx,
        wy,
        floorZ,
        yaw: yaw,
        scale: scale,
        castShadow: castShadow,
      );
      return;
    }

    final box = propBox(e, prop, wx, wy, floorZ, scale: scale, yaw: yaw);
    final x0 = math.max(0, box.minX.floor() - 1);
    final x1 = math.min(e.W - 1, box.maxX.ceil() + 1);
    final y0 = math.max(0, box.minY.floor() - 1);
    final y1 = math.min(e.H - 1, box.maxY.ceil() + 1);
    final rw = x1 - x0 + 1;
    final rh = y1 - y0 + 1;
    if (rw <= 2 || rh <= 2) {
      e.drawPointProp(
        prop,
        wx,
        wy,
        floorZ,
        yaw: yaw,
        scale: scale,
        castShadow: castShadow,
      );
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

    e.drawPointProp(
      prop,
      wx,
      wy,
      floorZ,
      yaw: yaw,
      scale: scale,
      castShadow: castShadow,
    );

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
}
