import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_3d_portraits.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';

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
        if (a >= 128) engine.zb[idx] = pixelD;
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
        final rx = math.max(8.0, prop.sprite.w * 0.42),
            ry = math.max(4.0, rx * 0.44);
        final cx = p.sx, cy = p.sy;
        final x0 = math.max(0, (cx - rx).floor()),
            x1 = math.min(engine.W - 1, (cx + rx).ceil());
        final y0 = math.max(0, (cy - ry).floor()),
            y1 = math.min(engine.H - 1, (cy + ry).ceil());
        final minD = p.d - 0.35, maxD = p.d + 0.18;
        for (var iy = y0; iy <= y1; iy++) {
          final dy = (iy + 0.5 - cy) / ry, dy2 = dy * dy;
          if (dy2 >= 1.0) continue;
          final rowOff = iy * engine.W;
          for (var ix = x0; ix <= x1; ix++) {
            final idx = rowOff + ix, zb = engine.zb[idx];
            if (zb < minD || zb > maxD) continue;
            final dx = (ix + 0.5 - cx) / rx, q = dx * dx + dy2;
            if (q >= 1.0) continue;
            final shade = 1.0 - 0.22 * (1.0 - q) * (1.0 - q);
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
    if (lo == hi) return ramp[lo < 0 ? 0 : (lo > 4 ? 4 : lo)];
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
    final lutR = luts.r, lutG = luts.g, lutB = luts.b;
    final pix = engine.pix, zb = engine.zb;
    for (var i = 0; i < pix.length; i++) {
      if (zb[i] <= -50.0) continue;
      final c = pix[i];
      final b = lutB[(c >> 16) & 255] << 16;
      final g = lutG[(c >> 8) & 255] << 8;
      pix[i] = (0xFF000000 | b | g | lutR[c & 255]) & 0xFFFFFFFF;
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
    final rx = radiusX * engine.S, ry = radiusY * engine.S * engine.SIN;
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
        final dx = (ix + 0.5 - p.sx) / rx, dy = (iy + 0.5 - p.sy) / ry;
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
    final radius = engine.S * 2.88, ry = radius * 0.65;
    final x0 = math.max(0, (p.sx - radius).floor()),
        x1 = math.min(engine.W - 1, (p.sx + radius).ceil());
    final y0 = math.max(0, (p.sy - ry).floor()),
        y1 = math.min(engine.H - 1, (p.sy + ry).ceil());
    for (var iy = y0; iy <= y1; iy++) {
      for (var ix = x0; ix <= x1; ix++) {
        final i = iy * engine.W + ix;
        if (engine.zb[i] <= -50.0) continue;
        final dx = (ix + 0.5 - p.sx) / radius, dy = (iy + 0.5 - p.sy) / ry;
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
    return found
        ? (
            minX: minX,
            minY: minY,
            minZ: minZ,
            maxX: maxX,
            maxY: maxY,
            maxZ: maxZ,
          )
        : b;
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
    void forEachBox(void Function(int k, int idx) fn) {
      for (var ly = 0; ly < rh; ly++) {
        final rowOff = (y0 + ly) * e.W + x0;
        final dstOff = ly * rw;
        for (var lx = 0; lx < rw; lx++) {
          fn(dstOff + lx, rowOff + lx);
        }
      }
    }

    final preZb = Float32List(count);
    forEachBox((k, idx) => preZb[k] = e.zb[idx]);
    drawBase();
    final drawn = Uint8List(count);
    forEachBox((k, idx) => drawn[k] = e.zb[idx] > preZb[k] ? 1 : 0);

    final snapPix = Uint32List(count);
    final snapZb = Float32List(count);
    final snapDrawn = Uint8List(count);

    for (var pass = 0; pass < passes; pass++) {
      forEachBox((k, idx) {
        snapPix[k] = e.pix[idx];
        snapZb[k] = e.zb[idx];
        snapDrawn[k] = drawn[k];
      });

      for (var ly = 1; ly < rh - 1; ly++) {
        final rowOff = (y0 + ly) * e.W + x0;
        final kRow = ly * rw;
        for (var lx = 1; lx < rw - 1; lx++) {
          final k = kRow + lx;
          final curD = snapDrawn[k] != 0 ? snapZb[k] : -100.0;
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
            if (snapDrawn[nk] == 0) continue;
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
              e.lerp(c0 & 0xFF, c1 & 0xFF, frac),
              e.lerp((c0 >> 8) & 0xFF, (c1 >> 8) & 0xFF, frac),
              e.lerp((c0 >> 16) & 0xFF, (c1 >> 16) & 0xFF, frac),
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
    final ow = halfW + wallT, od = halfD + wallT, sz = -slabH;
    final fr = e.rampOf(frontColor), sr = e.rampOf(sideColor);
    final mr = e.rampOf(marginTone);
    final szV = [0.0, 0.0, slabH];

    void side(
      double nx,
      double ny,
      List<double> o,
      List<double> u,
      List<int> r,
      double b0,
    ) {
      if (e.cameraFacing(nx, ny) > 0) {
        b.planeFace(
          o,
          u,
          szV,
          (su, sv, _, _) => shadeRamp(e, r, b0, su * 6, sv),
        );
      }
    }

    void margin(List<double> o, List<double> u, List<double> v) =>
        b.planeFace(o, u, v, (su, sv, _, _) => shadeRamp(e, mr, 2.2, su, sv));

    side(0, 1, [-ow, od, sz], [ow * 2, 0.0, 0.0], fr, 1.8);
    side(0, -1, [-ow, -od, sz], [ow * 2, 0.0, 0.0], fr, 1.4);
    side(1, 0, [ow, -od, sz], [0.0, od * 2, 0.0], sr, 1.3);
    side(-1, 0, [-ow, -od, sz], [0.0, od * 2, 0.0], sr, 1.5);

    margin([-ow, -od, -0.004], [ow * 2, 0.0, 0.0], [0.0, wallT, 0.0]);
    margin([-ow, halfD, -0.004], [ow * 2, 0.0, 0.0], [0.0, wallT, 0.0]);
    margin([-ow, -halfD, -0.004], [wallT, 0.0, 0.0], [0.0, halfD * 2, 0.0]);
    margin([halfW, -halfD, -0.004], [wallT, 0.0, 0.0], [0.0, halfD * 2, 0.0]);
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

  /// Forwarding helper to [Town3dPortraits.drawFramedPortrait].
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
  }) => Town3dPortraits.drawFramedPortrait(
    e,
    b,
    itemId: itemId,
    cx: cx,
    cy: cy,
    z0: z0,
    width: width,
    height: height,
    depth: depth,
    freestanding: freestanding,
    frameColor: frameColor,
  );
}
