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
    // A scale-up with a small leftover down step keeps its own outline; a real reduction gets the outline restored.
    return cur.w > tw * 1.15 || cur.h > th * 1.15 ? restoreOutline(down) : down;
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
}
