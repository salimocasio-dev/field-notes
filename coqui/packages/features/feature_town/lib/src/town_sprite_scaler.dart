import 'dart:math' as math;
import 'dart:typed_data';

/// A pixel buffer of `0xAABBGGRR` values, row by row.
final class TownPixels {
  const TownPixels(this.w, this.h, this.px);

  final int w;
  final int h;
  final Uint32List px;
}

/// Pixel-art scaler for the world sprites. Every baked cell fills 44 px whatever the object is, so props must be put on
/// one world scale. No blur and no half-transparent pixels: a result pixel is fully opaque or clear.
abstract final class TownSpriteScaler {
  /// Opaque when at least this much of the source footprint is opaque.
  static const double coverage = .5;

  /// The colour factor of the restored outline.
  static const double outlineFactor = .52;

  /// Scales [src] to [tw] x [th].
  ///
  /// Down: area average over the opaque source pixels (alpha threshold .5), then a 1 px dark outline is restored on the
  /// edge pixels. Up: Scale2x/EPX once (twice when more than 2x), then the same area step down to the target.
  static TownPixels scale(TownPixels src, int tw, int th) {
    if (tw < 1 || th < 1) {
      throw ArgumentError('Target size must be positive: ${tw}x$th');
    }
    if (src.w == tw && src.h == th) return src;
    var cur = src;
    var steps = 0;
    while ((cur.w < tw || cur.h < th) && steps < 2) {
      cur = epx(cur);
      steps++;
    }
    if (cur.w == tw && cur.h == th) return cur;
    final down = areaDown(cur, tw, th);
    // The outline is restored only for a real reduction of the source, never for a scale-up that EPX overshot.
    return tw * th < src.w * src.h ? restoreOutline(down) : down;
  }

  /// Scale2x / EPX: each source pixel becomes a 2x2 block; a corner takes a neighbour's colour when two neighbouring
  /// edges agree and the opposite two differ. Clear pixels stay clear.
  static TownPixels epx(TownPixels s) {
    final w = s.w, h = s.h;
    final out = Uint32List(w * h * 4);
    final ow = w * 2;
    int at(int x, int y) {
      final cx = x < 0 ? 0 : (x >= w ? w - 1 : x);
      final cy = y < 0 ? 0 : (y >= h ? h - 1 : y);
      return s.px[cy * w + cx];
    }

    int norm(int c) => (c >> 24) & 0xFF < 128 ? 0 : c;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = norm(at(x, y));
        final a = norm(at(x, y - 1));
        final b = norm(at(x + 1, y));
        final c = norm(at(x - 1, y));
        final d = norm(at(x, y + 1));
        var p1 = p, p2 = p, p3 = p, p4 = p;
        if (c == a && c != d && a != b) p1 = a;
        if (a == b && a != c && b != d) p2 = b;
        if (d == c && d != b && c != a) p3 = c;
        if (b == d && b != a && d != c) p4 = d;
        final o = y * 2 * ow + x * 2;
        out[o] = p1;
        out[o + 1] = p2;
        out[o + ow] = p3;
        out[o + ow + 1] = p4;
      }
    }
    return TownPixels(ow, h * 2, out);
  }

  /// Area average over opaque source pixels. A result pixel is opaque when at least [coverage] of its footprint is.
  static TownPixels areaDown(TownPixels s, int tw, int th) {
    final out = Uint32List(tw * th);
    final sx = s.w / tw, sy = s.h / th;
    for (var y = 0; y < th; y++) {
      final y0 = y * sy, y1 = (y + 1) * sy;
      for (var x = 0; x < tw; x++) {
        final x0 = x * sx, x1 = (x + 1) * sx;
        var wr = 0.0, wg = 0.0, wb = 0.0, wo = 0.0, wt = 0.0;
        for (var iy = y0.floor(); iy < y1.ceil() && iy < s.h; iy++) {
          final fy = math.min(y1, iy + 1) - math.max(y0, iy);
          if (fy <= 0) continue;
          for (var ix = x0.floor(); ix < x1.ceil() && ix < s.w; ix++) {
            final fx = math.min(x1, ix + 1) - math.max(x0, ix);
            if (fx <= 0) continue;
            final f = fx * fy;
            wt += f;
            final c = s.px[iy * s.w + ix];
            if (((c >> 24) & 0xFF) < 128) continue;
            wo += f;
            wr += (c & 0xFF) * f;
            wg += ((c >> 8) & 0xFF) * f;
            wb += ((c >> 16) & 0xFF) * f;
          }
        }
        if (wt <= 0 || wo / wt < coverage) continue;
        out[y * tw + x] =
            0xFF000000 |
            ((wb / wo).round().clamp(0, 255) << 16) |
            ((wg / wo).round().clamp(0, 255) << 8) |
            (wr / wo).round().clamp(0, 255);
      }
    }
    return TownPixels(tw, th, out);
  }

  /// Darkens the edge pixels (a clear 4-neighbour) so the sprite keeps a 1 px dark outline.
  static TownPixels restoreOutline(TownPixels s) {
    final w = s.w, h = s.h;
    final out = Uint32List.fromList(s.px);
    bool clear(int x, int y) =>
        x < 0 ||
        y < 0 ||
        x >= w ||
        y >= h ||
        ((s.px[y * w + x] >> 24) & 0xFF) == 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final c = s.px[y * w + x];
        if ((c >> 24) == 0) continue;
        if (!(clear(x - 1, y) ||
            clear(x + 1, y) ||
            clear(x, y - 1) ||
            clear(x, y + 1))) {
          continue;
        }
        final r = ((c & 0xFF) * outlineFactor).round();
        final g = (((c >> 8) & 0xFF) * outlineFactor).round();
        final b = (((c >> 16) & 0xFF) * outlineFactor).round();
        out[y * w + x] = 0xFF000000 | (b << 16) | (g << 8) | r;
      }
    }
    return TownPixels(w, h, out);
  }

  /// Smooth premultiplied-alpha resampling of [src] to [tw] x [th] preserving
  /// full 8-bit edge alpha (no EPX and no dark pixel-art outline).
  ///
  /// Uses area averaging when downscaling (`tw <= src.w && th <= src.h`) and
  /// bilinear interpolation when upscaling (`tw > src.w || th > src.h`).
  static TownPixels smoothScale(TownPixels src, int tw, int th) {
    if (tw < 1 || th < 1) {
      throw ArgumentError('Target size must be positive: ${tw}x$th');
    }
    if (src.w == tw && src.h == th) return src;
    if (tw <= src.w && th <= src.h) {
      return _premulAreaDown(src, tw, th);
    }
    return _premulBilinearUp(src, tw, th);
  }

  static TownPixels _premulAreaDown(TownPixels s, int tw, int th) {
    final out = Uint32List(tw * th);
    final sx = s.w / tw;
    final sy = s.h / th;
    for (var y = 0; y < th; y++) {
      final y0 = y * sy;
      final y1 = (y + 1) * sy;
      final iy0 = y0.floor();
      final iy1 = math.min(s.h, y1.ceil());
      for (var x = 0; x < tw; x++) {
        final x0 = x * sx;
        final x1 = (x + 1) * sx;
        final ix0 = x0.floor();
        final ix1 = math.min(s.w, x1.ceil());
        var wr = 0.0;
        var wg = 0.0;
        var wb = 0.0;
        var wa = 0.0;
        var wt = 0.0;
        for (var iy = iy0; iy < iy1; iy++) {
          final fy = math.min(y1, iy + 1) - math.max(y0, iy);
          if (fy <= 0) continue;
          final rowOff = iy * s.w;
          for (var ix = ix0; ix < ix1; ix++) {
            final fx = math.min(x1, ix + 1) - math.max(x0, ix);
            if (fx <= 0) continue;
            final w = fx * fy;
            wt += w;
            final c = s.px[rowOff + ix];
            final a = (c >>> 24) & 0xFF;
            if (a == 0) continue;
            final aw = a * w;
            wa += aw;
            wr += (c & 0xFF) * aw;
            wg += ((c >>> 8) & 0xFF) * aw;
            wb += ((c >>> 16) & 0xFF) * aw;
          }
        }
        if (wt <= 0 || wa <= 0) continue;
        final outA = (wa / wt).round().clamp(0, 255);
        if (outA == 0) continue;
        final outR = (wr / wa).round().clamp(0, 255);
        final outG = (wg / wa).round().clamp(0, 255);
        final outB = (wb / wa).round().clamp(0, 255);
        out[y * tw + x] =
            ((outA << 24) | (outB << 16) | (outG << 8) | outR) & 0xFFFFFFFF;
      }
    }
    return TownPixels(tw, th, out);
  }

  static TownPixels _premulBilinearUp(TownPixels s, int tw, int th) {
    final out = Uint32List(tw * th);
    final sxScale = s.w / tw;
    final syScale = s.h / th;
    for (var y = 0; y < th; y++) {
      final sy = ((y + 0.5) * syScale - 0.5).clamp(0.0, (s.h - 1).toDouble());
      final y0 = sy.floor();
      final y1 = math.min(s.h - 1, y0 + 1);
      final fy = sy - y0;
      final invFy = 1.0 - fy;
      final row0 = y0 * s.w;
      final row1 = y1 * s.w;
      for (var x = 0; x < tw; x++) {
        final sx = ((x + 0.5) * sxScale - 0.5).clamp(0.0, (s.w - 1).toDouble());
        final x0 = sx.floor();
        final x1 = math.min(s.w - 1, x0 + 1);
        final fx = sx - x0;
        final invFx = 1.0 - fx;

        var wr = 0.0;
        var wg = 0.0;
        var wb = 0.0;
        var wa = 0.0;

        void sample(int c, double weight) {
          final a = (c >>> 24) & 0xFF;
          if (a == 0) return;
          final aw = a * weight;
          wa += aw;
          wr += (c & 0xFF) * aw;
          wg += ((c >>> 8) & 0xFF) * aw;
          wb += ((c >>> 16) & 0xFF) * aw;
        }

        sample(s.px[row0 + x0], invFx * invFy);
        sample(s.px[row0 + x1], fx * invFy);
        sample(s.px[row1 + x0], invFx * fy);
        sample(s.px[row1 + x1], fx * fy);

        if (wa <= 1e-6) continue;
        final outA = wa.round().clamp(0, 255);
        if (outA == 0) continue;
        final outR = (wr / wa).round().clamp(0, 255);
        final outG = (wg / wa).round().clamp(0, 255);
        final outB = (wb / wa).round().clamp(0, 255);
        out[y * tw + x] =
            ((outA << 24) | (outB << 16) | (outG << 8) | outR) & 0xFFFFFFFF;
      }
    }
    return TownPixels(tw, th, out);
  }
}
