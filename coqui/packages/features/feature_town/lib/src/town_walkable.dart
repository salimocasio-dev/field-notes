import 'package:coqui_contracts/coqui_contracts.dart' show TownPoint;

double _area(List<TownPoint> p) {
  var a = 0.0;
  for (var i = 0, j = p.length - 1; i < p.length; j = i++) {
    a += (p[j].x * p[i].y) - (p[i].x * p[j].y);
  }
  return a / 2;
}

bool townPolygonContains(List<TownPoint> poly, double x, double y) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.y > y) != (b.y > y) &&
        x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) {
      inside = !inside;
    }
  }
  return inside;
}

/// [subject] cut by the convex polygon [clip] (Sutherland-Hodgman). Empty when they do not overlap.
List<TownPoint> townClipPolygon(List<TownPoint> subject, List<TownPoint> clip) {
  if (subject.length < 3 || clip.length < 3) return const [];
  final sign = _area(clip) >= 0 ? 1.0 : -1.0;
  var out = List<TownPoint>.of(subject);
  for (var i = 0; i < clip.length; i++) {
    final a = clip[i], b = clip[(i + 1) % clip.length];
    double side(TownPoint p) =>
        sign * ((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x));
    final input = out;
    out = [];
    if (input.isEmpty) break;
    for (var k = 0; k < input.length; k++) {
      final cur = input[k], prev = input[(k + input.length - 1) % input.length];
      final sc = side(cur), sp = side(prev);
      if (sc >= 0) {
        if (sp < 0) out.add(_cross(prev, cur, sp, sc));
        out.add(cur);
      } else if (sp >= 0) {
        out.add(_cross(prev, cur, sp, sc));
      }
    }
  }
  return out.length < 3 ? const [] : out;
}

TownPoint _cross(TownPoint p, TownPoint q, double sp, double sq) {
  final t = sp / (sp - sq);
  return (x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t);
}

/// The walkable polygon of a room: the layout's own cut to the real [floor], never empty and always holding [spawn].
List<TownPoint> townWalkableFor(
  List<TownPoint> given,
  List<TownPoint> floor,
  TownPoint? spawn,
  int w,
  int h,
) {
  final base = given.length >= 3
      ? given
      : <TownPoint>[
          (x: 0.0, y: 0.0),
          (x: w.toDouble(), y: 0.0),
          (x: w.toDouble(), y: h.toDouble()),
          (x: 0.0, y: h.toDouble()),
        ];
  bool ok(List<TownPoint> p) =>
      p.length >= 3 &&
      (spawn == null || townPolygonContains(p, spawn.x, spawn.y));
  final cut = townClipPolygon(base, floor);
  if (ok(cut)) return cut;
  if (ok(floor)) return floor;
  if (ok(base)) return base;
  final s = spawn ?? (x: w / 2, y: h * .8);
  return [
    (x: s.x - 20, y: s.y - 12),
    (x: s.x + 20, y: s.y - 12),
    (x: s.x + 20, y: s.y + 12),
    (x: s.x - 20, y: s.y + 12),
  ];
}
