import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart' show NocheColors;
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_sprite_scaler.dart';

/// Small per-frame effects of a room, drawn straight into the engine's picture: light pools, an outline rim for the
/// highlighted thing, steam, a fan's blades, music notes, water glints, and the derived cue sprites.
abstract final class TownRoomFx {
  /// Children are baked 60 px tall like the adults; in a room they are drawn at this scale.
  static const double kidScale = .8;

  static const Set<String> _kidBodies = {'body_child', 'body_toddler'};

  /// Whether [bodyId] is a child's body.
  static bool isKidBody(String bodyId) =>
      _kidBodies.contains(bodyId) || bodyId.startsWith('body_kid_');

  static final Map<String, Sprite> _kidCache = {};

  static TownPixels? _cropOpaque(Sprite cell) {
    var x0 = cell.w, y0 = cell.h, x1 = -1, y1 = -1;
    for (var y = 0; y < cell.h; y++) {
      final row = y * cell.w;
      for (var x = 0; x < cell.w; x++) {
        if ((cell.px[row + x] >>> 24) == 0) continue;
        x0 = math.min(x0, x);
        x1 = math.max(x1, x);
        y0 = math.min(y0, y);
        y1 = math.max(y1, y);
      }
    }
    if (x1 < 0) return null;
    final w = x1 - x0 + 1;
    final h = y1 - y0 + 1;
    final crop = Uint32List(w * h);
    for (var y = 0; y < h; y++) {
      final srcRow = (y0 + y) * cell.w + x0;
      final dstRow = y * w;
      for (var x = 0; x < w; x++) {
        crop[dstRow + x] = cell.px[srcRow + x];
      }
    }
    return TownPixels(w, h, crop);
  }

  /// Tight-crops the opaque bounding box of [cell] and scales by [factor] with
  /// [TownSpriteScaler.scale], placing feet flush on row `sprite.h - 1`.
  /// Cached by [key] and [cell] pixels, at most 400 figures.
  static Sprite scaleSprite(Sprite cell, String key, {required double factor}) {
    final k = '$key|$factor|${cell.w}x${cell.h}|${Object.hashAll(cell.px)}';
    final hit = _kidCache[k];
    if (hit != null) return hit;
    final cropped = _cropOpaque(cell);
    if (cropped == null) return cell;
    final tw = math.max(1, (cropped.w * factor).round());
    final th = math.max(1, (cropped.h * factor).round());
    final out = TownSpriteScaler.scale(cropped, tw, th);
    final s = Sprite(out.w, out.h, out.px);
    if (_kidCache.length > 400) _kidCache.clear();
    _kidCache[k] = s;
    return s;
  }

  /// Tight-crops the non-transparent bounding box of [cell] (feet flush on
  /// `sprite.h - 1`) and returns it untouched when `factor` is 1.0, or resampled
  /// cleanly with premultiplied-alpha [TownSpriteScaler.smoothScale] (no EPX,
  /// no dark outline). Cached up to 400 figures.
  static Sprite cropAndSmoothScale(
    Sprite cell,
    String key, {
    double factor = 1.0,
  }) {
    final k =
        'smooth|$key|$factor|${cell.w}x${cell.h}|${Object.hashAll(cell.px)}';
    final hit = _kidCache[k];
    if (hit != null) return hit;
    final cropped = _cropOpaque(cell);
    if (cropped == null) return cell;
    final TownPixels out;
    if ((factor - 1.0).abs() < 1e-3) {
      out = cropped;
    } else {
      final tw = math.max(1, (cropped.w * factor).round());
      final th = math.max(1, (cropped.h * factor).round());
      out = TownSpriteScaler.smoothScale(cropped, tw, th);
    }
    final s = Sprite(out.w, out.h, out.px);
    if (_kidCache.length > 400) _kidCache.clear();
    _kidCache[k] = s;
    return s;
  }

  /// Integer-scales a tiny UI cue sprite [s] cleanly by [k] (returns [s] when
  /// `k <= 1`).
  static Sprite scaleNearest(Sprite s, int k) {
    if (k <= 1) return s;
    final nw = s.w * k;
    final nh = s.h * k;
    final out = Uint32List(nw * nh);
    for (var y = 0; y < s.h; y++) {
      final srcRow = y * s.w;
      for (var x = 0; x < s.w; x++) {
        final px = s.px[srcRow + x];
        if (px == 0) continue;
        final bx = x * k;
        final by = y * k;
        for (var oy = 0; oy < k; oy++) {
          final dstRow = (by + oy) * nw + bx;
          for (var ox = 0; ox < k; ox++) {
            out[dstRow + ox] = px;
          }
        }
      }
    }
    return Sprite(nw, nh, out);
  }

  /// A child sprite: the opaque bbox of [cell] scaled by [factor] with the scaler, feet at the bottom row. Cached by [key] and by the pixels of [cell], at most 400 figures.
  static Sprite kidSprite(
    Sprite cell,
    String key, {
    double factor = kidScale,
  }) => scaleSprite(cell, key, factor: factor);

  /// Draws [s] with its top-left at ([left], [top]); [alpha] below 255 blends; [flipX] mirrors it.
  static void blit(
    PpEngine e,
    Sprite s,
    int left,
    int top, {
    int alpha = 255,
    bool flipX = false,
  }) {
    if (alpha <= 0) return;
    for (var y = 0; y < s.h; y++) {
      final iy = top + y;
      if (iy < 0 || iy >= e.H) continue;
      for (var x = 0; x < s.w; x++) {
        final ix = left + x;
        if (ix < 0 || ix >= e.W) continue;
        final c = s.px[y * s.w + (flipX ? s.w - 1 - x : x)];
        final a = ((c >> 24) & 255) * alpha ~/ 255;
        if (a == 0) continue;
        final i = iy * e.W + ix;
        if (a >= 250) {
          e.pix[i] = 0xFF000000 | (c & 0xFFFFFF);
        } else {
          final d = e.pix[i];
          e.pix[i] = e.rgb(
            (c & 255) * a / 255 + (d & 255) * (255 - a) / 255,
            (c >> 8 & 255) * a / 255 + (d >> 8 & 255) * (255 - a) / 255,
            (c >> 16 & 255) * a / 255 + (d >> 16 & 255) * (255 - a) / 255,
          );
        }
      }
    }
  }

  /// [s] with the light of the hour on every pixel.
  static Sprite lit(Sprite s, TownLight light) {
    final out = Uint32List(s.px.length);
    for (var i = 0; i < out.length; i++) {
      final c = s.px[i];
      out[i] = (c >> 24) == 0
          ? 0
          : light.apply(c) & 0x00FFFFFF | (c & 0xFF000000);
    }
    return Sprite(s.w, s.h, out);
  }

  /// A warm pool of light at ([cx], [cy]), radius [r], dithered, added to what the engine holds.
  static void pool(
    PpEngine e,
    double cx,
    double cy,
    double r,
    List<int> warm, {
    double squash = .6,
    double strength = 1,
  }) {
    final ry = r * squash;
    for (
      var iy = math.max(0, (cy - ry).floor());
      iy <= math.min(e.H - 1, (cy + ry).ceil());
      iy++
    ) {
      for (
        var ix = math.max(0, (cx - r).floor());
        ix <= math.min(e.W - 1, (cx + r).ceil());
        ix++
      ) {
        final i = iy * e.W + ix;
        if (e.zb[i] < -1e8) continue;
        final nx = (ix + .5 - cx) / r, ny = (iy + .5 - cy) / ry;
        final q = nx * nx + ny * ny;
        if (q >= 1) continue;
        final f = (1 - q) * strength;
        if (f < e.bayerAt(ix, iy) * .85) continue;
        final k = f.clamp(0.0, 1.0);
        final c = e.pix[i];
        e.pix[i] = e.rgb(
          (c & 255) * (1 + k * warm[0] / 255) + warm[0] * k * .04,
          (c >> 8 & 255) * (1 + k * .8 * warm[1] / 255) + warm[1] * k * .03,
          (c >> 16 & 255) * (1 + k * .5 * warm[2] / 255) + warm[2] * k * .02,
        );
      }
    }
  }

  /// A 1 px rim of [color] round [s]'s outline, [s] drawn with its bottom-centre at ([cx], [baseY]).
  static void rim(PpEngine e, Sprite s, double cx, double baseY, int color) {
    final left = (cx - s.w / 2).round(), top = baseY.round() - s.h;
    bool opaque(int x, int y) =>
        x >= 0 &&
        y >= 0 &&
        x < s.w &&
        y < s.h &&
        (s.px[y * s.w + x] >> 24) != 0;
    for (var y = -1; y <= s.h; y++) {
      for (var x = -1; x <= s.w; x++) {
        if (opaque(x, y)) continue;
        if (!(opaque(x - 1, y) ||
            opaque(x + 1, y) ||
            opaque(x, y - 1) ||
            opaque(x, y + 1))) {
          continue;
        }
        final ix = left + x, iy = top + y;
        if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) continue;
        e.pix[iy * e.W + ix] = color;
      }
    }
  }

  /// A dotted rim round a rectangle (the thing has no sprite: a doorway, a window).
  static void rectRim(
    PpEngine e,
    double x,
    double y,
    double w,
    double h,
    int color, {
    int thickness = 1,
  }) {
    final t = math.max(1, thickness);
    final x0 = x.round(),
        y0 = y.round(),
        x1 = (x + w).round() - 1,
        y1 = (y + h).round() - 1;
    void put(int ix, int iy, int n) {
      if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H || (n ~/ t) % 3 == 2) {
        return;
      }
      e.pix[iy * e.W + ix] = color;
    }

    for (var d = 0; d < t; d++) {
      for (var ix = x0; ix <= x1; ix++) {
        put(ix, y0 + d, ix);
        put(ix, y1 - d, ix);
      }
      for (var iy = y0; iy <= y1; iy++) {
        put(x0 + d, iy, iy);
        put(x1 - d, iy, iy);
      }
    }
  }

  /// Warm golden floor light pool under an active target.
  static void floorGlowPool(
    PpEngine e,
    double cx,
    double cy,
    double radius, {
    required double breath,
  }) {
    final r = math.max(8.0, radius);
    final ry = r * 0.56;
    final minY = math.max(0, (cy - ry).floor());
    final maxY = math.min(e.H - 1, (cy + ry).ceil());
    final minX = math.max(0, (cx - r).floor());
    final maxX = math.min(e.W - 1, (cx + r).ceil());
    final strength = 0.28 + 0.22 * breath.clamp(0.0, 1.0);
    for (var iy = minY; iy <= maxY; iy++) {
      final ny = (iy + 0.5 - cy) / ry;
      final ny2 = ny * ny;
      if (ny2 >= 1.0) continue;
      final row = iy * e.W;
      for (var ix = minX; ix <= maxX; ix++) {
        final i = row + ix;
        if (e.zb[i] < -50.0) continue;
        final nx = (ix + 0.5 - cx) / r;
        final q = nx * nx + ny2;
        if (q >= 1.0) continue;
        final f = (1.0 - q) * strength;
        final c = e.pix[i];
        e.pix[i] = e.rgb(
          (c & 255) * (1.0 - f) + 255.0 * f,
          ((c >> 8) & 255) * (1.0 - f) + 214.0 * f,
          ((c >> 16) & 255) * (1.0 - f) + 108.0 * f,
        );
      }
    }
  }

  /// Smooth warm golden outer halo and glowing inner rim around a target box.
  static void glowRim(
    PpEngine e,
    double x,
    double y,
    double w,
    double h, {
    required double breath,
    int thickness = 4,
    double? frontDepth,
  }) {
    final b = breath.clamp(0.0, 1.0);
    final x0 = x.round();
    final y0 = y.round();
    final x1 = (x + w).round() - 1;
    final y1 = (y + h).round() - 1;
    if (x1 < x0 || y1 < y0) return;

    void blend(int ix, int iy, double alpha, int r, int g, int bl) {
      if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) return;
      final i = iy * e.W + ix;
      if (frontDepth != null && e.zb[i] > frontDepth + .02) return;
      final c = e.pix[i];
      final inv = 1.0 - alpha;
      e.pix[i] = e.rgb(
        (c & 255) * inv + r * alpha,
        ((c >> 8) & 255) * inv + g * alpha,
        ((c >> 16) & 255) * inv + bl * alpha,
      );
    }

    for (var d = 1; d <= 3; d++) {
      final haloA = (0.42 - d * 0.10) * (0.65 + 0.35 * b);
      for (var ix = x0 - d; ix <= x1 + d; ix++) {
        blend(ix, y0 - d, haloA, 255, 198, 86);
        blend(ix, y1 + d, haloA, 255, 198, 86);
      }
      for (var iy = y0 - d + 1; iy <= y1 + d - 1; iy++) {
        blend(x0 - d, iy, haloA, 255, 198, 86);
        blend(x1 + d, iy, haloA, 255, 198, 86);
      }
    }

    final t = math.max(1, thickness);
    final rimA = 0.72 + 0.28 * b;
    for (var d = 0; d < t; d++) {
      if (x0 + d > x1 - d || y0 + d > y1 - d) break;
      final fade = rimA * (1.0 - d * 0.14);
      final g = (212 + (24 * b)).round().clamp(0, 255);
      final bl = (102 + (46 * b)).round().clamp(0, 255);
      for (var ix = x0 + d; ix <= x1 - d; ix++) {
        blend(ix, y0 + d, fade, 255, g, bl);
        blend(ix, y1 - d, fade, 255, g, bl);
      }
      for (var iy = y0 + d + 1; iy <= y1 - d - 1; iy++) {
        blend(x0 + d, iy, fade, 255, g, bl);
        blend(x1 - d, iy, fade, 255, g, bl);
      }
    }
  }

  /// Instant touch-down ring at `([cx], [cy])`: warm gold for interactive
  /// targets, soft cream-sky ground ellipse for floor taps.
  static void tapRing(
    PpEngine e,
    double cx,
    double cy,
    int ticksLeft,
    int maxTicks, {
    required bool isInteractive,
    double scale = 1.0,
  }) {
    if (ticksLeft <= 0) return;
    final progress = 1.0 - (ticksLeft / math.max(1, maxTicks)).clamp(0.0, 1.0);
    final alpha = (0.85 * (1.0 - progress * 0.7)).clamp(0.15, 0.9);
    final rx = (10.0 + progress * 20.0) * scale;
    final ry = isInteractive ? rx : rx * 0.55;
    final r = isInteractive ? 255 : 228;
    final g = isInteractive ? 214 : 242;
    final b = isInteractive ? 102 : 255;
    final band = math.max(1.5, 2.2 * scale);
    final minY = math.max(0, (cy - ry - band).floor());
    final maxY = math.min(e.H - 1, (cy + ry + band).ceil());
    final minX = math.max(0, (cx - rx - band).floor());
    final maxX = math.min(e.W - 1, (cx + rx + band).ceil());
    for (var iy = minY; iy <= maxY; iy++) {
      final dy = (iy + 0.5 - cy) / ry;
      final row = iy * e.W;
      for (var ix = minX; ix <= maxX; ix++) {
        final dx = (ix + 0.5 - cx) / rx;
        final dist = math.sqrt(dx * dx + dy * dy);
        final err = (dist - 1.0).abs() * rx;
        if (err > band) continue;
        final a = alpha * (1.0 - err / band);
        final i = row + ix;
        final c = e.pix[i];
        e.pix[i] = e.rgb(
          (c & 255) * (1.0 - a) + r * a,
          ((c >> 8) & 255) * (1.0 - a) + g * a,
          ((c >> 16) & 255) * (1.0 - a) + b * a,
        );
      }
    }
  }

  /// Subtle concentric tap-hint ring centered on an idle target at stage 3.
  static void tapHintRing(
    PpEngine e,
    double cx,
    double cy,
    int animTick, {
    double scale = 1.0,
  }) {
    final phase = (animTick % 20) / 20.0;
    final r = (12.0 + phase * 16.0) * scale;
    final alpha = 0.65 * (1.0 - phase * 0.6);
    final band = math.max(1.4, 2.0 * scale);
    final minY = math.max(0, (cy - r - band).floor());
    final maxY = math.min(e.H - 1, (cy + r + band).ceil());
    final minX = math.max(0, (cx - r - band).floor());
    final maxX = math.min(e.W - 1, (cx + r + band).ceil());
    for (var iy = minY; iy <= maxY; iy++) {
      final dy = iy + 0.5 - cy;
      final row = iy * e.W;
      for (var ix = minX; ix <= maxX; ix++) {
        final dx = ix + 0.5 - cx;
        final err = (math.sqrt(dx * dx + dy * dy) - r).abs();
        if (err > band) continue;
        final a = alpha * (1.0 - err / band);
        final i = row + ix;
        final c = e.pix[i];
        e.pix[i] = e.rgb(
          (c & 255) * (1.0 - a) + 255.0 * a,
          ((c >> 8) & 255) * (1.0 - a) + 224.0 * a,
          ((c >> 16) & 255) * (1.0 - a) + 128.0 * a,
        );
      }
    }
  }

  /// Steam rising from ([cx], [topY]): three puffs on a loop of [tick].
  static void steam(
    PpEngine e,
    double cx,
    double topY,
    int tick, {
    int scale = 1,
  }) {
    final s = math.max(1, scale);
    for (var n = 0; n < 3; n++) {
      final t = ((tick + n * 5) % 15) / 15.0;
      final x = cx + math.sin((tick + n * 3) * .5) * 1.6 * s + (n - 1) * 3 * s;
      final y = topY - t * 12 * s;
      final a = 1 - t;
      for (final d in const [(0, 0), (1, 0), (0, 1)]) {
        final bx = (x + d.$1 * s).round();
        final by = (y + d.$2 * s).round();
        for (var oy = 0; oy < s; oy++) {
          final iy = by + oy;
          if (iy < 0 || iy >= e.H) continue;
          for (var ox = 0; ox < s; ox++) {
            final ix = bx + ox;
            if (ix < 0 || ix >= e.W) continue;
            if (a < e.bayerAt(ix, iy)) continue;
            e.pix[iy * e.W + ix] = e.rgb(236, 240, 244);
          }
        }
      }
    }
  }

  /// A fan's two blades turning, centred ([cx], [cy]), length [len].
  static void fanBlades(
    PpEngine e,
    double cx,
    double cy,
    double len,
    int tick,
  ) {
    final a = tick * math.pi / 3.5;
    for (var b = 0; b < 2; b++) {
      final ang = a + b * math.pi;
      for (var t = 2.0; t <= len; t += .6) {
        final ix = (cx + math.cos(ang) * t).round(),
            iy = (cy + math.sin(ang) * t * .8).round();
        if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) continue;
        e.pix[iy * e.W + ix] = t > len * .8
            ? e.rgb(250, 252, 250)
            : e.rgb(196, 214, 204);
      }
    }
    final hub = (cy.round()) * e.W + cx.round();
    if (hub >= 0 && hub < e.pix.length) e.pix[hub] = e.rgb(90, 110, 104);
  }

  /// A music note floating above ([cx], [topY]) on a loop of [tick].
  static void notes(PpEngine e, double cx, double topY, int tick) {
    for (var n = 0; n < 2; n++) {
      final t = ((tick + n * 8) % 16) / 16.0;
      final x = (cx + (n == 0 ? -4 : 4) + math.sin(t * 6) * 2).round();
      final y = (topY - t * 14).round();
      final c = e.rgb(255, 214, 102);
      for (final p in const [
        (0, 0),
        (1, 0),
        (1, -1),
        (1, -2),
        (1, -3),
        (2, -3),
      ]) {
        final ix = x + p.$1 - 1, iy = y + p.$2;
        if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) continue;
        e.pix[iy * e.W + ix] = c;
      }
    }
  }

  /// Glints on water: a few pixels that come and go inside ([x], [y], [w], [h]).
  static void glints(
    PpEngine e,
    double x,
    double y,
    double w,
    double h,
    int tick,
  ) {
    for (var n = 0; n < 9; n++) {
      final phase = (tick + n * 7) % 18;
      if (phase > 3) continue;
      final ix = (x + e.hash(n * 3.0, 1) * w).round(),
          iy = (y + e.hash(n * 5.0, 2) * h).round();
      if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) continue;
      e.pix[iy * e.W + ix] = e.rgb(240, 252, 255);
      if (phase == 1 && ix + 1 < e.W) {
        e.pix[iy * e.W + ix + 1] = e.rgb(190, 232, 248);
      }
    }
  }

  /// A soft gold floor chevron pointing [dir] (0 up, 1 right, 2 down, 3 left)
  /// with an animated brightness pulse.
  static void chevronPulse(
    PpEngine e,
    double cx,
    double cy,
    int dir,
    int tick, {
    int scale = 1,
  }) {
    final s = math.max(1, scale);
    final pulse = 0.5 + 0.5 * math.sin(tick * 0.45);
    const gold = [255, 209, 102];
    final halfW = 4 * s;
    for (var k = 0; k < 3; k++) {
      final fade =
          (k == 0 ? 0.78 : (k == 1 ? 0.60 : 0.42)) * (0.65 + 0.35 * pulse);
      for (var j = -halfW; j <= halfW; j++) {
        final along = (j.abs() * 0.62 - k * 2.6 * s).round();
        for (var t = 0; t < s; t++) {
          final (ix, iy) = switch (dir) {
            0 => (cx.round() + j, cy.round() + along + t),
            2 => (cx.round() + j, cy.round() - along - t),
            1 => (cx.round() - along - t, cy.round() + j),
            _ => (cx.round() + along + t, cy.round() + j),
          };
          if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) continue;
          final i = iy * e.W + ix;
          if (e.ground[i] == 0) continue;
          final c = e.pix[i];
          e.pix[i] = e.rgb(
            (c & 255) * (1 - fade) + gold[0] * fade,
            (c >> 8 & 255) * (1 - fade) + gold[1] * fade,
            (c >> 16 & 255) * (1 - fade) + gold[2] * fade,
          );
        }
      }
    }
  }

  /// The fridge standing open and empty, derived from the Meshy fridge's own pixels: its door swings to the right
  /// edge and the inside shows pale, with bare shelves.
  static Sprite openEmptyFridge(Sprite fridge) {
    final w = fridge.w, h = fridge.h;
    final out = Uint32List.fromList(fridge.px);
    // the fridge's main colour: the commonest opaque colour
    final counts = <int, int>{};
    var darkest = 0xFFFFFFFF, darkestL = 1 << 30;
    for (final c in fridge.px) {
      if ((c >> 24) == 0) continue;
      counts[c] = (counts[c] ?? 0) + 1;
      final l = (c & 255) + (c >> 8 & 255) + (c >> 16 & 255);
      if (l < darkestL) {
        darkestL = l;
        darkest = c;
      }
    }
    var main = 0xFFB0C8C0, best = 0;
    counts.forEach((c, n) {
      if (n > best) {
        best = n;
        main = c;
      }
    });
    int mulc(int c, double k, [double add = 0]) {
      int ch(int s) => (((c >> s) & 255) * k + add).round().clamp(0, 255);
      return 0xFF000000 | (ch(16) << 16) | (ch(8) << 8) | ch(0);
    }

    final inside = mulc(main, 1.22, 18);
    final x0 = (w * .14).round(),
        x1 = (w * .66).round(),
        y0 = (h * .1).round(),
        y1 = (h * .93).round();
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        if ((fridge.px[y * w + x] >> 24) == 0) continue;
        final shelf =
            ((y - y0) % math.max(6, ((y1 - y0) / 4).round())) == 0 &&
            y > y0 + 2;
        final shade = x < x0 + 2 ? .78 : 1.0;
        out[y * w + x] = shelf ? mulc(main, .7) : mulc(inside, shade);
      }
    }
    // the open door: a slab of the fridge's colour on the right, seen edge-on, with the dark rim
    for (var y = (h * .06).round(); y < (h * .97).round(); y++) {
      for (var x = x1; x < w; x++) {
        if ((fridge.px[y * w + x] >> 24) == 0) continue;
        out[y * w + x] = x == x1 ? darkest : mulc(main, x > x1 + 2 ? .88 : 1.0);
      }
    }
    return Sprite(w, h, out);
  }

  /// Dims everything the room holds by the given channel factors (a lonely room).
  static void dim(PpEngine e, double r, double g, double b) {
    for (var i = 0; i < e.pix.length; i++) {
      if (e.zb[i] < -1e8) continue;
      final c = e.pix[i];
      e.pix[i] = e.rgb((c & 255) * r, (c >> 8 & 255) * g, (c >> 16 & 255) * b);
    }
  }

  /// A small crescent moon glint for the tired cue.
  static Sprite moonGlint() {
    final px = Uint32List(9 * 9);
    for (var y = 0; y < 9; y++) {
      for (var x = 0; x < 9; x++) {
        final a = (x - 4) * (x - 4) + (y - 4) * (y - 4);
        final b = (x - 6) * (x - 6) + (y - 3) * (y - 3);
        if (a <= 14 && b > 12) px[y * 9 + x] = 0xFF8CE6FF;
      }
    }
    return Sprite(9, 9, px);
  }

  /// Subtle upward bounce on the rendered pixels inside [x, y, w, h] while
  /// [ticksLeft] counts down from [maxTicks].
  static void tapBounce(
    PpEngine e,
    double x,
    double y,
    double w,
    double h,
    int ticksLeft,
    int maxTicks, {
    int scale = 1,
  }) {
    if (ticksLeft <= 0 || maxTicks <= 0 || w <= 0 || h <= 0) return;
    final progress = (maxTicks - ticksLeft + 1) / (maxTicks + 1);
    final dy = (math.sin(progress * math.pi) * 2.5 * scale).round();
    if (dy <= 0) return;
    final x0 = x.floor().clamp(0, e.W - 1);
    final y0 = y.floor().clamp(0, e.H - 1);
    final x1 = (x + w).ceil().clamp(0, e.W);
    final y1 = (y + h).ceil().clamp(0, e.H);
    final rw = x1 - x0;
    final rh = y1 - y0;
    if (rw <= 0 || rh <= 0) return;

    final copy = Uint32List(rw * rh);
    for (var row = 0; row < rh; row++) {
      final srcOffset = (y0 + row) * e.W + x0;
      copy.setRange(row * rw, (row + 1) * rw, e.pix, srcOffset);
    }
    for (var row = 0; row < rh; row++) {
      final srcRow = row + dy;
      final dstOffset = (y0 + row) * e.W + x0;
      if (srcRow < rh) {
        final copyOffset = srcRow * rw;
        for (var col = 0; col < rw; col++) {
          e.pix[dstOffset + col] = copy[copyOffset + col];
        }
      } else {
        final edgeOffset = (rh - 1) * rw;
        for (var col = 0; col < rw; col++) {
          final c = copy[edgeOffset + col];
          e.pix[dstOffset + col] = e.rgb(
            (c & 255) * 0.85,
            ((c >> 8) & 255) * 0.85,
            ((c >> 16) & 255) * 0.85,
          );
        }
      }
    }
    for (var col = 0; col < rw; col++) {
      final idx = y0 * e.W + x0 + col;
      final c = e.pix[idx];
      e.pix[idx] = e.rgb(
        (c & 255) * 0.72 + 255 * 0.28,
        ((c >> 8) & 255) * 0.72 + 248 * 0.28,
        ((c >> 16) & 255) * 0.72 + 225 * 0.28,
      );
    }
  }

  /// Calm neutral-teal soft outline drawn around valid drop/give targets
  /// (distinct from the golden teaching `glowRim`).
  static void softOutline(
    PpEngine e,
    double x,
    double y,
    double w,
    double h, {
    int thickness = 2,
    double alpha = 0.56,
    double? frontDepth,
  }) {
    final x0 = x.round();
    final y0 = y.round();
    final x1 = (x + w).round() - 1;
    final y1 = (y + h).round() - 1;
    if (x1 < x0 || y1 < y0) return;

    void blend(int ix, int iy, double a) {
      if (ix < 0 || iy < 0 || ix >= e.W || iy >= e.H) return;
      final i = iy * e.W + ix;
      if (frontDepth != null && e.zb[i] > frontDepth + .02) return;
      final c = e.pix[i];
      final inv = 1.0 - a;
      e.pix[i] = e.rgb(
        (c & 255) * inv + 164.0 * a,
        ((c >> 8) & 255) * inv + 224.0 * a,
        ((c >> 16) & 255) * inv + 214.0 * a,
      );
    }

    final t = math.max(1, thickness);
    for (var d = 0; d < t; d++) {
      if (x0 + d > x1 - d || y0 + d > y1 - d) break;
      final a = alpha * (1.0 - d * 0.25);
      for (var ix = x0 + d; ix <= x1 - d; ix++) {
        blend(ix, y0 + d, a);
        blend(ix, y1 - d, a);
      }
      for (var iy = y0 + d + 1; iy <= y1 - d - 1; iy++) {
        blend(x0 + d, iy, a);
        blend(x1 - d, iy, a);
      }
    }
  }

  static void copyBilinearToDisplay(
    PpEngine e,
    Uint32List display,
    List<num> cam, {
    required int frameW,
    required int frameH,
  }) {
    final cx = cam[0].toDouble(), cy = cam[1].toDouble();
    final sxScale = cam[2].toDouble() / frameW,
        syScale = cam[3].toDouble() / frameH;
    final sw = e.W, sh = e.H, pix = e.pix;
    for (var dy = 0; dy < frameH; dy++) {
      final sy = (cy + (dy + 0.5) * syScale - 0.5).clamp(0.0, sh - 1.0);
      final y0 = sy.floor(), y1 = math.min(sh - 1, y0 + 1);
      final fy = sy - y0, iy = 1.0 - fy, r0 = y0 * sw, r1 = y1 * sw;
      for (var dx = 0; dx < frameW; dx++) {
        final sx = (cx + (dx + 0.5) * sxScale - 0.5).clamp(0.0, sw - 1.0);
        final x0 = sx.floor(), x1 = math.min(sw - 1, x0 + 1);
        final fx = sx - x0, ix = 1.0 - fx;
        final c00 = pix[r0 + x0], c10 = pix[r0 + x1];
        final c01 = pix[r1 + x0], c11 = pix[r1 + x1];
        int mix(int s) =>
            ((c00 >>> s & 0xFF) * ix * iy +
                    (c10 >>> s & 0xFF) * fx * iy +
                    (c01 >>> s & 0xFF) * ix * fy +
                    (c11 >>> s & 0xFF) * fx * fy)
                .round()
                .clamp(0, 255);
        display[dy * frameW + dx] =
            0xFF000000 | (mix(16) << 16) | (mix(8) << 8) | mix(0);
      }
    }
  }

  /// Fade only the empty outer strip, after grading, into Noche ground.
  static void blendPillarboxEdges(PpEngine e) {
    final ground = NocheColors.ground.toARGB32();
    final r = (ground >> 16) & 255;
    final g = (ground >> 8) & 255;
    final b = ground & 255;
    final width = math.max(1, e.W ~/ 10);
    for (var y = 0; y < e.H; y++) {
      for (var x = 0; x < width; x++) {
        final t = x / width;
        for (var side = 0; side < 2; side++) {
          final i = side == 0 ? y * e.W + x : (y + 1) * e.W - 1 - x;
          if (e.zb[i] > -99) continue;
          final c = e.pix[i];
          e.pix[i] = e.rgb(
            r + ((c & 255) - r) * t,
            g + (((c >> 8) & 255) - g) * t,
            b + (((c >> 16) & 255) - b) * t,
          );
        }
      }
    }
  }

  /// Trace the upper facade in world space so the outline clears both openings.
  static void gable(PpEngine e, int color) {
    for (final z in [2.31, 2.60]) {
      for (int i = 0; i <= 600; i++) {
        final p = e.project(-2.4 + i * .008, -2.49, z);
        for (var dy = -1; dy <= 1; dy++) {
          final x = p.sx.round(), y = p.sy.round() + dy;
          if (x < 0 || y < 0 || x >= e.W || y >= e.H) continue;
          final index = y * e.W + x;
          if (e.zb[index] > p.d - .4 && e.zb[index] < p.d + .12) {
            e.pix[index] = color;
          }
        }
      }
    }
  }
}
