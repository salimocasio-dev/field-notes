import 'dart:math' as math;
import 'dart:typed_data';

import 'package:feature_town/src/town_sprite.dart' show Sprite;

/// A tiny drawing surface for the hand-made item sprites: shaded ellipses and rectangles, then a 1 px dark outline.
class _Cv {
  _Cv(this.w, this.h) : px = Uint32List(w * h);

  final int w, h;
  final Uint32List px;

  static int rgb(int r, int g, int b) => 0xFF000000 | (b << 16) | (g << 8) | r;

  /// Five tones of [c], dark to light, cooler in the shade and warmer in the light.
  static List<int> ramp(List<int> c) {
    int f(double m, int cool, int warm, double k) => rgb(
      (c[0] * m + (cool - c[0] * m) * k).round().clamp(0, 255),
      (c[1] * m + (cool - c[1] * m) * k * .8).round().clamp(0, 255),
      (c[2] * m + (warm - c[2] * m) * k).round().clamp(0, 255),
    );
    return [
      f(.5, 60, 100, .22),
      f(.72, 60, 100, .1),
      rgb(c[0], c[1], c[2]),
      rgb(
        (c[0] * 1.14 + 12).round().clamp(0, 255),
        (c[1] * 1.12 + 10).round().clamp(0, 255),
        (c[2] * 1.06 + 4).round().clamp(0, 255),
      ),
      rgb(
        (c[0] * 1.25 + 40).round().clamp(0, 255),
        (c[1] * 1.22 + 36).round().clamp(0, 255),
        (c[2] * 1.15 + 24).round().clamp(0, 255),
      ),
    ];
  }

  void dot(int x, int y, int c) {
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    px[y * w + x] = c;
  }

  void rect(int x0, int y0, int x1, int y1, int c) {
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        dot(x, y, c);
      }
    }
  }

  /// A rectangle shaded left (light) to right (dark).
  void shRect(int x0, int y0, int x1, int y1, List<int> base) {
    final r = ramp(base);
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final t = (x - x0) / math.max(1, x1 - x0);
        dot(x, y, r[t < .25 ? 3 : (t < .7 ? 2 : 1)]);
      }
    }
  }

  void shEll(double cx, double cy, double rx, double ry, List<int> base) {
    final r = ramp(base);
    for (var y = (cy - ry - 1).floor(); y <= (cy + ry + 1).ceil(); y++) {
      for (var x = (cx - rx - 1).floor(); x <= (cx + rx + 1).ceil(); x++) {
        final dx = (x + .5 - cx) / rx, dy = (y + .5 - cy) / ry;
        final n = dx * dx + dy * dy;
        if (n > 1) continue;
        final nz = math.sqrt(1 - n);
        final l = (-.5 * dx - .6 * dy + .6 * nz).clamp(0.0, 1.0);
        dot(x, y, r[(l * 4.2).floor().clamp(0, 4)]);
      }
    }
  }

  void outline() {
    final out = Uint32List.fromList(px);
    bool opaque(int x, int y) =>
        x >= 0 && y >= 0 && x < w && y < h && (px[y * w + x] >> 24) != 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (opaque(x, y)) continue;
        if (opaque(x - 1, y) ||
            opaque(x + 1, y) ||
            opaque(x, y - 1) ||
            opaque(x, y + 1)) {
          out[y * w + x] = rgb(38, 28, 34);
        }
      }
    }
    px.setAll(0, out);
  }

  /// The cropped sprite (bottom row is the ground).
  Sprite crop() {
    var x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if ((px[y * w + x] >> 24) == 0) continue;
        x0 = math.min(x0, x);
        x1 = math.max(x1, x);
        y0 = math.min(y0, y);
        y1 = math.max(y1, y);
      }
    }
    final cw = x1 - x0 + 1, ch = y1 - y0 + 1;
    final out = Uint32List(cw * ch);
    for (var y = 0; y < ch; y++) {
      for (var x = 0; x < cw; x++) {
        out[y * cw + x] = px[(y0 + y) * w + x0 + x];
      }
    }
    return Sprite(cw, ch, out);
  }
}

/// Small hand-drawn pixel sprites for the concrete things the Meshy set has no art for (beans, chicken, salt ...), each
/// about 14 to 18 px, shaded, with a dark outline. [forItem] returns null for an item with no drawing.
abstract final class TownDrawnItems {
  static final Map<String, Sprite?> _cache = {};

  static const Map<String, String> _alias = {
    'item_dinner': 'food',
    'item_baseball': 'ball',
    'item_cloud_nine': 'ball',
  };

  /// The ids that have a drawing.
  static const List<String> names = [
    'beans',
    'chicken',
    'salt',
    'sugar',
    'bun',
    'pineapple',
    'lime',
    'potato',
    'hot_sauce',
    'beer',
    'food',
    'fruit',
    'ice_cream',
    'guitar',
    'ball',
    'television',
    'comb',
    'towel',
    'brush',
    'plantain',
    'flan',
    'meat',
    'ice',
    'lemonade',
    'drinking_glass',
  ];

  /// Every item id that has a drawing, the aliases included.
  static List<String> get itemIds => [
    for (final n in names) 'item_$n',
    ..._alias.keys,
  ];

  static bool has(String itemId) => _name(itemId) != null;

  static String? _name(String itemId) {
    final a = _alias[itemId];
    if (a != null) return a;
    if (!itemId.startsWith('item_')) return null;
    final n = itemId.substring(5);
    return names.contains(n) ? n : null;
  }

  /// The sprite for [itemId] or null.
  static Sprite? forItem(String itemId) {
    final n = _name(itemId);
    if (n == null) return null;
    return _cache.putIfAbsent(n, () => _paint(n));
  }

  static Sprite _paint(String n) {
    final c = _Cv(24, 24);
    switch (n) {
      case 'beans':
        c.shEll(12, 17, 8, 4.4, const [236, 228, 208]);
        for (var i = 0; i < 9; i++) {
          c.shEll(
            7.5 + (i % 5) * 2.2,
            12.5 + (i ~/ 5) * 2.4 - (i % 5 == 2 ? 1 : 0),
            1.7,
            1.4,
            i.isEven ? const [140, 52, 44] : const [104, 58, 46],
          );
        }
      case 'chicken':
        c.shEll(11, 13, 7.5, 5.5, const [214, 140, 60]);
        c.shEll(18, 16, 3, 2.6, const [214, 140, 60]);
        c.rect(20, 15, 22, 16, _Cv.rgb(238, 228, 206));
        c.dot(23, 15, _Cv.rgb(238, 228, 206));
        c.dot(23, 16, _Cv.rgb(238, 228, 206));
        c.dot(9, 10, _Cv.rgb(250, 214, 140));
        c.dot(10, 10, _Cv.rgb(250, 214, 140));
      case 'salt':
        c.shRect(8, 8, 15, 20, const [244, 244, 246]);
        c.shEll(11.5, 7.5, 4.4, 2.6, const [90, 130, 190]);
        c.dot(10, 7, _Cv.rgb(40, 50, 90));
        c.dot(13, 7, _Cv.rgb(40, 50, 90));
        c.rect(9, 13, 14, 16, _Cv.rgb(120, 160, 210));
      case 'sugar':
        c.shRect(6, 9, 17, 21, const [248, 246, 236]);
        c.rect(6, 8, 17, 9, _Cv.rgb(226, 222, 206));
        c.dot(8, 7, _Cv.rgb(226, 222, 206));
        c.dot(15, 7, _Cv.rgb(226, 222, 206));
        c.rect(8, 13, 15, 17, _Cv.rgb(86, 140, 200));
        c.rect(10, 14, 13, 15, _Cv.rgb(240, 244, 250));
      case 'bun':
        c.shEll(12, 14, 8.6, 6.2, const [214, 156, 82]);
        for (final p in const [
          [9, 10],
          [12, 9],
          [15, 11],
          [11, 12],
        ]) {
          c.dot(p[0], p[1], _Cv.rgb(250, 232, 190));
        }
      case 'pineapple':
        c.shEll(12, 16, 5.4, 6.6, const [226, 170, 50]);
        for (var i = 0; i < 6; i++) {
          c.dot(9 + i, 12 + (i % 3) * 2, _Cv.rgb(166, 110, 36));
          c.dot(10 + i, 16 + (i % 3), _Cv.rgb(166, 110, 36));
        }
        for (final p in const [
          [12, 7, 12, 3],
          [10, 8, 8, 4],
          [14, 8, 16, 4],
          [11, 8, 10, 5],
          [13, 8, 14, 5],
        ]) {
          for (var t = 0; t <= 3; t++) {
            c.dot(
              (p[0] + (p[2] - p[0]) * t / 3).round(),
              (p[1] + (p[3] - p[1]) * t / 3).round(),
              _Cv.rgb(66, 140, 66),
            );
          }
        }
      case 'lime':
        c.shEll(12, 14, 6.2, 5.6, const [118, 190, 70]);
        c.dot(10, 11, _Cv.rgb(206, 240, 150));
        c.dot(11, 11, _Cv.rgb(206, 240, 150));
        c.dot(12, 8, _Cv.rgb(80, 120, 50));
      case 'potato':
        c.shEll(12, 15, 8, 5.4, const [182, 136, 86]);
        for (final p in const [
          [9, 13],
          [14, 17],
          [16, 13],
          [11, 17],
        ]) {
          c.dot(p[0], p[1], _Cv.rgb(120, 86, 56));
        }
      case 'hot_sauce':
        c.shRect(8, 11, 15, 21, const [200, 50, 40]);
        c.shRect(10, 6, 13, 10, const [200, 50, 40]);
        c.rect(10, 4, 13, 5, _Cv.rgb(240, 200, 70));
        c.rect(9, 14, 14, 18, _Cv.rgb(246, 232, 190));
        c.dot(11, 16, _Cv.rgb(200, 50, 40));
        c.dot(12, 16, _Cv.rgb(200, 50, 40));
      case 'beer':
        c.shRect(8, 11, 15, 21, const [150, 90, 40]);
        c.shRect(10, 5, 13, 10, const [150, 90, 40]);
        c.rect(10, 3, 13, 4, _Cv.rgb(220, 180, 70));
        c.rect(9, 14, 14, 18, _Cv.rgb(240, 226, 176));
        c.rect(10, 15, 13, 16, _Cv.rgb(120, 70, 40));
      case 'food':
        c.shEll(12, 17, 10, 4, const [246, 244, 238]);
        c.shEll(9, 14, 4.4, 3, const [250, 246, 226]);
        c.shEll(15, 14, 4, 3.2, const [200, 120, 56]);
        c.dot(12, 12, _Cv.rgb(80, 150, 70));
        c.dot(11, 12, _Cv.rgb(80, 150, 70));
      case 'fruit':
        c.shEll(12, 19, 9, 3.4, const [150, 100, 60]);
        c.shEll(8, 14, 3.8, 3.6, const [206, 52, 44]);
        c.shEll(14, 13, 3.8, 3.6, const [240, 140, 40]);
        c.shEll(18, 15, 3, 2.6, const [236, 206, 70]);
      case 'ice_cream':
        for (var i = 0; i < 9; i++) {
          c.rect(
            12 - (8 - i) ~/ 2 - 1 + 1,
            12 + i,
            12 + (8 - i) ~/ 2 + 1 - 1,
            12 + i,
            _Cv.rgb(210 - i * 4, 164 - i * 3, 90),
          );
        }
        c.shEll(12, 9, 5.4, 4.6, const [250, 170, 190]);
        c.dot(12, 4, _Cv.rgb(200, 40, 50));
        c.dot(13, 4, _Cv.rgb(200, 40, 50));
      case 'guitar':
        c.shEll(9, 16, 6, 5.2, const [180, 110, 56]);
        c.shEll(12, 11, 4.4, 4, const [180, 110, 56]);
        c.rect(14, 3, 15, 10, _Cv.rgb(96, 62, 40));
        c.rect(14, 1, 17, 3, _Cv.rgb(60, 40, 30));
        c.shEll(9.5, 14, 1.8, 1.8, const [40, 28, 24]);
      case 'ball':
        c.shEll(12, 13, 6.4, 6.4, const [248, 246, 240]);
        for (var i = -3; i <= 3; i++) {
          c.dot(8 + (i * i) ~/ 3, 10 + i + 3, _Cv.rgb(200, 50, 50));
          c.dot(16 - (i * i) ~/ 3, 10 + i + 3, _Cv.rgb(200, 50, 50));
        }
      case 'television':
        c.shRect(2, 5, 21, 19, const [60, 56, 62]);
        c.rect(4, 7, 19, 16, _Cv.rgb(90, 130, 156));
        c.rect(5, 8, 10, 9, _Cv.rgb(170, 210, 230));
        c.rect(4, 7, 19, 7, _Cv.rgb(58, 86, 108));
        c.rect(5, 20, 7, 21, _Cv.rgb(40, 36, 42));
        c.rect(16, 20, 18, 21, _Cv.rgb(40, 36, 42));
        for (final t in const [
          [8, 5, 5, 1],
          [15, 5, 18, 1],
        ]) {
          for (var s = 0; s <= 4; s++) {
            c.dot(
              (t[0] + (t[2] - t[0]) * s / 4).round(),
              (t[1] + (t[3] - t[1]) * s / 4).round(),
              _Cv.rgb(180, 180, 190),
            );
          }
        }
        c.dot(19, 18, _Cv.rgb(220, 60, 60));
      case 'comb':
        c.rect(5, 9, 19, 12, _Cv.rgb(60, 160, 160));
        c.rect(5, 9, 19, 9, _Cv.rgb(130, 214, 210));
        for (var x = 6; x <= 18; x += 2) {
          c.rect(x, 13, x, 16, _Cv.rgb(40, 120, 124));
        }
      case 'towel':
        c.shRect(4, 9, 19, 19, const [236, 236, 240]);
        for (var y = 11; y <= 17; y += 3) {
          c.rect(4, y, 19, y, _Cv.rgb(80, 150, 200));
        }
        c.rect(4, 19, 19, 20, _Cv.rgb(190, 196, 206));
      case 'brush':
        c.shEll(9, 10, 5.4, 4, const [200, 150, 90]);
        c.rect(13, 12, 21, 14, _Cv.rgb(150, 100, 60));
        for (var x = 6; x <= 11; x += 2) {
          c.dot(x, 8, _Cv.rgb(70, 50, 40));
          c.dot(x, 10, _Cv.rgb(70, 50, 40));
        }
      case 'plantain':
        for (var i = 0; i < 4; i++) {
          c.shEll(
            5 + i * 4.2,
            14 + (i == 1 || i == 2 ? -2 : 0),
            4.4,
            3.2,
            i.isEven ? const [150, 176, 66] : const [190, 190, 60],
          );
        }
      case 'flan':
        c.shEll(12, 18, 8.6, 3, const [250, 238, 210]);
        c.shEll(12, 13, 6.8, 5.4, const [236, 176, 70]);
        c.rect(7, 10, 17, 11, _Cv.rgb(120, 66, 30));
      case 'meat':
        c.shEll(12, 14, 8.4, 5.4, const [200, 70, 70]);
        c.shEll(9, 12, 2.6, 1.8, const [250, 226, 220]);
        c.shEll(15, 16, 2.6, 1.8, const [250, 226, 220]);
      case 'ice':
        c.shRect(5, 9, 18, 20, const [190, 230, 250]);
        c.rect(7, 11, 10, 12, _Cv.rgb(240, 252, 255));
      case 'lemonade':
        c.shRect(7, 6, 16, 20, const [250, 230, 120]);
        c.rect(7, 6, 16, 7, _Cv.rgb(255, 250, 200));
        c.shEll(15, 5, 3, 2.6, const [140, 200, 70]);
      case 'drinking_glass':
        // an empty tumbler: clear glass with a bright rim and a little water at the bottom
        c.shRect(7, 7, 16, 20, const [196, 226, 238]);
        c.rect(7, 7, 16, 8, _Cv.rgb(240, 250, 255));
        c.rect(8, 16, 15, 19, _Cv.rgb(150, 200, 230));
    }
    c.outline();
    return c.crop();
  }
}
