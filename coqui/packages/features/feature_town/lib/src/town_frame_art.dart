import 'dart:math' as math;
import 'dart:typed_data';

import 'package:feature_town/src/town_sprite.dart' show Sprite;

/// What a small framed picture on the wall shows.
enum TownFrameKind { person, sky, night, rain, landscape }

/// Small framed wall pictures for the words that have no object: portraits for people, little skies for the times of
/// day and the weather, a landscape for the rest. 18 x 22 px with a wood frame and a cream mat.
abstract final class TownFrameArt {
  static const int w = 18, h = 22;
  static final Map<String, Sprite> _cache = {};

  static const Set<String> _people = {
    'mom',
    'dad',
    'brother',
    'sister',
    'baby',
    'family',
    'grandparent',
    'boy',
    'girl',
    'man',
    'woman',
    'friend',
    'people',
    'madam_lady',
    'sir_gentleman',
    'server',
    'neighbor',
    'teacher',
    'doctor',
    'police',
    'child',
    'person',
  };
  static const Set<String> _sky = {
    'morning',
    'afternoon',
    'sun',
    'sky',
    'cloud',
    'wind',
    'week',
    'month',
    'year',
    'today',
    'day',
  };
  static const Set<String> _night = {'night', 'moon', 'star', 'evening'};
  static const Set<String> _rain = {'rain', 'storm', 'water_drop'};

  /// The kind of picture for [itemId].
  static TownFrameKind kindOf(String itemId) {
    final n = itemId.startsWith('item_') ? itemId.substring(5) : itemId;
    if (_people.contains(n)) return TownFrameKind.person;
    if (_sky.contains(n)) return TownFrameKind.sky;
    if (_night.contains(n)) return TownFrameKind.night;
    if (_rain.contains(n)) return TownFrameKind.rain;
    return TownFrameKind.landscape;
  }

  static int _rgb(int r, int g, int b) => 0xFF000000 | (b << 16) | (g << 8) | r;

  static int _hash(String s) {
    var v = 17;
    for (final c in s.codeUnits) {
      v = (v * 31 + c) & 0x7fffffff;
    }
    return v;
  }

  /// The framed picture for [itemId] (cached).
  static Sprite forItem(String itemId) =>
      _cache.putIfAbsent(itemId, () => _paint(itemId, kindOf(itemId)));

  static Sprite _paint(String id, TownFrameKind kind) {
    final px = Uint32List(w * h);
    final hv = _hash(id);
    int pick(List<List<int>> l, int salt, double m) {
      final c = l[(hv >> salt) % l.length];
      return _rgb(
        (c[0] * m).round().clamp(0, 255),
        (c[1] * m).round().clamp(0, 255),
        (c[2] * m).round().clamp(0, 255),
      );
    }

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final edge = math.min(math.min(x, w - 1 - x), math.min(y, h - 1 - y));
        int c;
        if (edge < 1) {
          c = _rgb(70, 46, 34);
        } else if (edge < 2) {
          c = (x + y) % 2 == 0 ? _rgb(200, 150, 86) : _rgb(176, 128, 72);
        } else if (edge < 3) {
          c = _rgb(238, 228, 202);
        } else {
          final fx = x - 3, fy = y - 3; // picture is 12 x 16
          c = _inner(kind, fx, fy, pick, hv);
        }
        px[y * w + x] = c;
      }
    }
    return Sprite(w, h, px);
  }

  static const List<List<int>> _skins = [
    [236, 190, 150],
    [210, 150, 110],
    [244, 204, 170],
    [168, 110, 78],
  ];
  static const List<List<int>> _hairs = [
    [60, 40, 30],
    [30, 24, 24],
    [170, 110, 60],
    [200, 190, 180],
  ];
  static const List<List<int>> _shirts = [
    [90, 130, 190],
    [220, 120, 110],
    [90, 160, 110],
    [226, 188, 80],
  ];
  static const List<List<int>> _bgs = [
    [170, 200, 170],
    [236, 220, 170],
    [150, 180, 214],
    [226, 190, 200],
  ];

  static int _inner(
    TownFrameKind kind,
    int fx,
    int fy,
    int Function(List<List<int>>, int, double) pick,
    int hv,
  ) {
    switch (kind) {
      case TownFrameKind.person:
        final dx = fx + .5 - 6, dy = fy + .5 - 6.5;
        if (dx * dx / 12 + dy * dy / 17 < 1) {
          return dy < -2.6
              ? pick(_hairs, 3, 1)
              : pick(_skins, 1, dx < 0 ? 1.05 : .92);
        }
        if (fy > 11 && dx.abs() < 5.2 - (fy - 11) * .2) {
          return pick(_shirts, 5, fx < 6 ? 1.05 : .9);
        }
        if (dy < -3.6 && dx * dx + (dy + 1.5) * (dy + 1.5) < 18) {
          return pick(_hairs, 3, 1);
        }
        return pick(_bgs, 7, 1);
      case TownFrameKind.sky:
        final t = fy / 16;
        final sun =
            (fx - 8) * (fx - 8) +
                (fy - (3 + (hv % 4) * 2)) * (fy - (3 + (hv % 4) * 2)) <
            5;
        if (sun) return _rgb(255, 232, 120);
        if (fy > 12) return _rgb(86, 150, 90 + (fx % 3) * 4);
        if (fy > 5 && fy < 8 && (fx + hv % 5) % 7 < 4) {
          return _rgb(250, 250, 250);
        }
        return _rgb(
          (120 + t * 90).round(),
          (180 + t * 40).round(),
          (232 - t * 20).round(),
        );
      case TownFrameKind.night:
        final moon =
            (fx - 8) * (fx - 8) + (fy - 4) * (fy - 4) < 6 &&
            (fx - 6) * (fx - 6) + (fy - 3) * (fy - 3) > 4;
        if (moon) return _rgb(246, 242, 214);
        if ((fx * 7 + fy * 13 + hv) % 17 == 0) return _rgb(255, 255, 230);
        if (fy > 12) return _rgb(30, 50, 60);
        return _rgb(20 + fy, 24 + fy, 70 + fy * 3);
      case TownFrameKind.rain:
        if ((fx * 5 + fy * 3) % 9 == 0) return _rgb(190, 220, 244);
        return _rgb(110 + fy * 2, 128 + fy * 2, 150 + fy * 2);
      case TownFrameKind.landscape:
        if (fy < 7) return _rgb(150 + fy * 8, 200 + fy * 3, 236);
        final hill = 8 + math.sin(fx * .6 + hv % 7) * 1.6;
        if (fy < hill) return _rgb(98, 164, 96);
        if (fy > 12) return _rgb(226, 206, 150);
        return _rgb(70, 140, 80);
    }
  }
}
