import 'dart:math' as math;
import 'dart:typed_data';

/// An RGBA sprite buffer (`w` × `h` pixels in `0xAABBGGRR` byte order).
class Sprite {
  Sprite(this.w, this.h, this.px);

  final int w;
  final int h;
  final Uint32List px;
}

/// Converts packed `0xAABBGGRR` straight-alpha pixels into premultiplied
/// RGBA8888 bytes suitable for `ui.decodeImageFromPixels(..., ui.PixelFormat.rgba8888, ...)`.
Uint8List premultiplyRgbaBytes(Uint32List pixels, int width, int height) {
  if (width <= 0 || height <= 0) return Uint8List(0);
  final count = math.min<int>(pixels.length, width * height);
  final out = Uint8List(count * 4);
  for (var i = 0; i < count; i++) {
    final c = pixels[i];
    final a = (c >> 24) & 0xFF;
    if (a == 0) continue;
    final r = c & 0xFF;
    final g = (c >> 8) & 0xFF;
    final b = (c >> 16) & 0xFF;
    final off = i * 4;
    if (a == 255) {
      out[off] = r;
      out[off + 1] = g;
      out[off + 2] = b;
      out[off + 3] = 255;
    } else {
      out[off] = (r * a + 127) ~/ 255;
      out[off + 1] = (g * a + 127) ~/ 255;
      out[off + 2] = (b * a + 127) ~/ 255;
      out[off + 3] = a;
    }
  }
  return out;
}

/// Converts `"#RRGGBB"` to packed `0xFFBBGGRR` little-endian RGBA integer.
int hexColour(String h) {
  final r = int.parse(h.substring(1, 3), radix: 16);
  final g = int.parse(h.substring(3, 5), radix: 16);
  final b = int.parse(h.substring(5, 7), radix: 16);
  return 0xFF000000 | (b << 16) | (g << 8) | r;
}

int _toInt32(num x) {
  if (x.isNaN || x.isInfinite) return 0;
  final int u;
  if (x is int) {
    u = x & 0xFFFFFFFF;
  } else if (x.abs() >= 9007199254740992.0) {
    u = x.remainder(4294967296.0).truncate() & 0xFFFFFFFF;
  } else {
    u = x.truncate() & 0xFFFFFFFF;
  }
  return u >= 0x80000000 ? u - 0x100000000 : u;
}

/// Web-safe 32-bit multiply via 16-bit halves (`Math.imul` semantics).
int imul32(int a, int b) {
  final x = _toInt32(a);
  final y = _toInt32(b);
  final ah = (x >> 16) & 0xFFFF;
  final al = x & 0xFFFF;
  final bh = (y >> 16) & 0xFFFF;
  final bl = y & 0xFFFF;
  final mid = ((ah * bl + al * bh) & 0xFFFF) * 65536;
  return _toInt32(al * bl + mid);
}

/// Lightweight smooth-shaded RGBA pixel helper for small procedural icons and
/// fallback sprites (no Bayer dithering or discrete 5-step ramps).
class TownSpriteDrawer {
  TownSpriteDrawer(this.w, this.h) : _d = Uint32List(w * h);

  static const int _defaultOutline = 0xFF10182A;

  final int w;
  final int h;
  final Uint32List _d;

  /// Sets the pixel at `(x, y)` to opaque [c].
  void px(num x, num y, int c) {
    final xi = x.floor();
    final yi = y.floor();
    if (xi < 0 || yi < 0 || xi >= w || yi >= h) return;
    _d[yi * w + xi] = c | 0xFF000000;
  }

  bool _has(int x, int y) =>
      x >= 0 && y >= 0 && x < w && y < h && (_d[y * w + x] >> 24) > 0;

  /// Fills an axis-aligned rectangle of [rw] × [rh] pixels with [c].
  void rect(num x, num y, num rw, num rh, int c) {
    final xr = (x + 0.5).floor();
    final yr = (y + 0.5).floor();
    for (var j = 0; j < rh; j++) {
      for (var i = 0; i < rw; i++) {
        px(xr + i, yr + j, c);
      }
    }
  }

  /// Fills a smooth-shaded ellipse centered at `(cx, cy)` with radii `(rx, ry)`.
  void ell(num cx, num cy, num rx, num ry, List<int> colors) {
    if (colors.isEmpty || rx <= 0 || ry <= 0) return;
    final n = colors.length;
    for (var y = (cy - ry).floor(); y <= (cy + ry).ceil(); y++) {
      for (var x = (cx - rx).floor(); x <= (cx + rx).ceil(); x++) {
        final nx = (x + 0.5 - cx) / rx;
        final ny = (y + 0.5 - cy) / ry;
        final dd = nx * nx + ny * ny;
        if (dd > 1.0) continue;
        if (n == 1) {
          px(x, y, colors[0]);
          continue;
        }
        final v =
            ((-nx * 0.5 - ny * 0.62 + math.sqrt(1.0 - dd) * 0.6) * 0.8 + 0.22)
                .clamp(0.0, 1.0);
        final scaled = v * (n - 1);
        final idx0 = scaled.floor().clamp(0, n - 1);
        final idx1 = (idx0 + 1).clamp(0, n - 1);
        final t = scaled - idx0;
        px(x, y, _lerpAbgr(colors[idx0], colors[idx1], t));
      }
    }
  }

  static int _lerpAbgr(int a, int b, double t) {
    if (t <= 0.0 || a == b) return a;
    if (t >= 1.0) return b;
    final r0 = a & 0xFF;
    final g0 = (a >> 8) & 0xFF;
    final b0 = (a >> 16) & 0xFF;
    final r1 = b & 0xFF;
    final g1 = (b >> 8) & 0xFF;
    final b1 = (b >> 16) & 0xFF;
    final r = (r0 + (r1 - r0) * t).round().clamp(0, 255);
    final g = (g0 + (g1 - g0) * t).round().clamp(0, 255);
    final bl = (b0 + (b1 - b0) * t).round().clamp(0, 255);
    return 0xFF000000 | (bl << 16) | (g << 8) | r;
  }

  /// Draws a line segment from `(x0, y0)` to `(x1, y1)` with [c].
  void line(num x0, num y0, num x1, num y1, int c) {
    final n = math.max(1, math.max((x1 - x0).abs(), (y1 - y0).abs()).ceil());
    for (var i = 0; i <= n; i++) {
      px(
        (x0 + (x1 - x0) * i / n + 0.5).floor(),
        (y0 + (y1 - y0) * i / n + 0.5).floor(),
        c,
      );
    }
  }

  /// Adds a 1px 4-connected outline around opaque pixels and returns `this`.
  TownSpriteDrawer outline([int? c]) {
    final a = <int>[];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (!_has(x, y) &&
            (_has(x - 1, y) ||
                _has(x + 1, y) ||
                _has(x, y - 1) ||
                _has(x, y + 1))) {
          a.add(x);
          a.add(y);
        }
      }
    }
    final col = c ?? _defaultOutline;
    for (var i = 0; i < a.length; i += 2) {
      px(a[i], a[i + 1], col);
    }
    return this;
  }

  /// Returns the completed [Sprite].
  Sprite done() => Sprite(w, h, _d);
}
