// A configurable interior: three walls with bands, openings and decor, and a floor. The room shells are configs of this.
// ignore_for_file: non_constant_identifier_names

import 'dart:math' as math;

import 'package:feature_town/src/rooms/shell_common.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

/// How the lower part of a wall is dressed.
enum DadoKind { wood, tile, painted, none }

/// The dress of the walls of a room.
final class WallStyle {
  const WallStyle({
    this.plaster = sand,
    this.dado = walnutHi,
    this.dadoKind = DadoKind.wood,
    this.dadoH = 40,
    this.skirting = walnut,
    this.crown = trim,
    this.tileCap = const [236, 232, 214],
    this.litBack = 2.5,
    this.litLeft = 1.55,
    this.litRight = 2.2,
    this.stripe = false,
    this.upperTile = false,
  });

  final TownRgb plaster, dado, skirting, crown, tileCap;
  final DadoKind dadoKind;
  final double dadoH, litBack, litLeft, litRight;
  final bool stripe, upperTile;
}

/// A hole in a wall and what is seen through it. [paint] gets the position inside the hole.
final class Opening {
  const Opening({
    required this.wall,
    required this.shape,
    required this.paint,
    this.id,
    this.frameColour = trim,
    this.chevron = true,
  });

  /// 'back', 'left' or 'right'.
  final String wall;
  final WallOpening shape;
  final int Function(double a, double hb, int ix, int iy) paint;
  final String? id;
  final TownRgb frameColour;
  final bool chevron;
}

/// A decoration on a wall, painted in the wall's own perspective: a picture, poster, shelf or sconce.
enum DecorKind { picture, poster, shelf, sconce, clock }

final class Decor {
  const Decor(
    this.wall,
    this.kind,
    this.a0,
    this.a1,
    this.h0,
    this.h1, {
    this.colour = const [200, 120, 100],
  });

  final String wall;
  final DecorKind kind;
  final double a0, a1, h0, h1;
  final TownRgb colour;
}

/// Everything a home-like interior needs.
final class InteriorConfig {
  const InteriorConfig({
    required this.style,
    required this.floor,
    this.openings = const [],
    this.decor = const [],
    this.backHook,
    this.sideHook,
    this.sign,
    this.exit = true,
    this.exitId = 'door_exit',
    this.extra,
    this.void_ = const [26, 20, 34],
  });

  final WallStyle style;
  final int Function(double xb, double d, double m, int ix, int iy) floor;
  final List<Opening> openings;
  final List<Decor> decor;

  /// Room-specific painting on the back wall (returns 0 to carry on) and on a side wall (left flag first).
  final int Function(double x, double hb, int ix, int iy)? backHook;
  final int Function(bool left, double a, double hb, double m, int ix, int iy)?
  sideHook;
  final ({double x, double y, double w, double h})? sign;
  final bool exit;
  final String exitId;

  /// 3D furniture and extra painting, after the floor is down and before the shell's shadows.
  final void Function(TownRoomKit k)? extra;
  final TownRgb void_;
}

int _sideDecor(TownRoomKit k, Decor d, double a, double hb, int ix, int iy) {
  if (a < d.a0 || a > d.a1 || hb < d.h0 || hb > d.h1) return 0;
  final ea = math.min(a - d.a0, d.a1 - a), eh = math.min(hb - d.h0, d.h1 - hb);
  final e = k.e;
  switch (d.kind) {
    case DecorKind.picture:
      final edge = math.min(ea * .35, eh);
      if (edge < 1.3) return k.tone(const [88, 56, 38], 1.3, ix, iy, .3);
      if (edge < 3.4) return k.tone(const [232, 212, 168], 3.0, ix, iy, .3);
      final t = (hb - d.h0) / (d.h1 - d.h0);
      if (t > .6) {
        return k.tone(const [150, 200, 232], 2.8 + t * .5, ix, iy, .4);
      }
      if (t > .42) return k.tone(const [74, 150, 190], 2.4, ix, iy, .4);
      if (t > .25) return k.tone(const [236, 214, 160], 2.8, ix, iy, .4);
      return k.tone(
        const [86, 150, 90],
        2.2 + (a % 22 < 9 ? .6 : 0),
        ix,
        iy,
        .4,
      );
    case DecorKind.poster:
      final edge = math.min(ea * .35, eh);
      if (edge < 1.2) return k.tone(const [240, 236, 226], 2.9, ix, iy, .3);
      final band = (((hb - d.h0) / (d.h1 - d.h0)) * 5).floor();
      return k.tone(d.colour, band.isEven ? 2.8 : 1.9, ix, iy, .4);
    case DecorKind.shelf:
      if (eh < 2.6) {
        return k.tone(
          const [176, 124, 76],
          hb > (d.h0 + d.h1) / 2 ? 3.4 : 1.3,
          ix,
          iy,
          .3,
        );
      }
      // things on the shelf: book spines and a jar
      final n = (a / 12).floor();
      final spine = [
        const [196, 70, 60],
        const [70, 120, 170],
        const [226, 188, 80],
        const [90, 150, 100],
      ][n % 4];
      final tall = 5 + (e.hash(n * 1.0, 3) * (d.h1 - d.h0 - 6)).floor();
      if (hb - d.h0 < tall && (a % 12) < 9) {
        return k.tone(spine, 2.4 + ((a % 12) < 2 ? .6 : 0), ix, iy, .3);
      }
      return 0;
    case DecorKind.sconce:
      final cx = (d.a0 + d.a1) / 2, cy = (d.h0 + d.h1) / 2;
      final dx = (a - cx) / ((d.a1 - d.a0) / 2),
          dy = (hb - cy) / ((d.h1 - d.h0) / 2);
      if (dx * dx + dy * dy > 1) return 0;
      if (hb < cy - (d.h1 - d.h0) * .25) {
        return k.tone(const [96, 70, 50], 1.8, ix, iy, .3);
      }
      k.markGlow(ix, iy);
      return k.isDay
          ? k.tone(const [250, 232, 176], 3.0, ix, iy, .3)
          : k.rgb(const [255, 226, 150]);
    case DecorKind.clock:
      final cx = (d.a0 + d.a1) / 2, cy = (d.h0 + d.h1) / 2;
      final dx = (a - cx) / ((d.a1 - d.a0) / 2),
          dy = (hb - cy) / ((d.h1 - d.h0) / 2);
      final q = dx * dx + dy * dy;
      if (q > 1) return 0;
      if (q > .78) return k.tone(const [96, 62, 40], 1.6, ix, iy, .3);
      if ((dx.abs() < .09 && dy < 0 && dy > -.6) ||
          (dy.abs() < .09 && dx > 0 && dx < .45)) {
        return k.tone(const [40, 32, 30], 1.0, ix, iy, .3);
      }
      return k.tone(const [246, 240, 224], 3.2, ix, iy, .3);
  }
}

int _band(
  TownRoomKit k,
  WallStyle s,
  double a,
  double hb,
  int ix,
  int iy,
  double lit,
  double m,
) {
  if (hb < 9 && s.dadoKind != DadoKind.none) {
    return k.tone(
      s.skirting,
      lit - .2 + (hb > 7 ? 1.5 : 0) - (hb < 1.2 ? .6 : 0),
      ix,
      iy,
      .4,
    );
  }
  if (hb < s.dadoH) {
    switch (s.dadoKind) {
      case DadoKind.wood:
        return k.wainscot(s.dado, lit - .1, a, hb, s.dadoH, ix, iy, m);
      case DadoKind.tile:
        if (hb > s.dadoH - 3) {
          return k.tone(
            s.tileCap,
            lit + 1.0 + (hb > s.dadoH - 1.5 ? .3 : -.2),
            ix,
            iy,
            .3,
          );
        }
        final gx = (a / 10) - (a / 10).floor();
        final gy = (hb / 10) - (hb / 10).floor();
        var t = lit + .1;
        if (gx * 10 * m < .9 || gy * 10 < .9) t -= .7;
        return k.mottle(s.dado, t, ix, iy, cell: 5, amp: .35);
      case DadoKind.painted:
        if (hb > s.dadoH - 4) {
          return k.tone(
            s.crown,
            lit + (hb > s.dadoH - 2 ? .9 : .1),
            ix,
            iy,
            .3,
          );
        }
        final fa = (a / 22) - (a / 22).floor();
        var t = lit + .1;
        if (fa * 22 * m < 1.0) t -= .8;
        return k.plaster(s.dado, t, ix, iy);
      case DadoKind.none:
        break;
    }
  }
  if (hb > 117) {
    final t = hb - 117;
    return k.tone(
      s.crown,
      lit + (t < 2 ? 1.0 : (t < 4.5 ? .2 : -.8)),
      ix,
      iy,
      .3,
    );
  }
  if (s.upperTile) {
    final gx = (a / 12) - (a / 12).floor();
    final gy = (hb / 12) - (hb / 12).floor();
    // crisp white tiles: flat tones, a one-step darker grout that converges like the dado's
    final grout = gx * 12 * m < .9 || gy * 12 < .9;
    return k.tone(s.plaster, lit + (grout ? -.5 : .6), ix, iy, 0);
  }
  final st = s.stripe && ((a / 18).floor() % 2 == 0) ? 0.0 : .1;
  return k.plaster(s.plaster, lit + st, ix, iy);
}

/// Builds the walls, floor, openings and decor of an interior into [k].
void buildInterior(TownRoomKit k, InteriorConfig c) {
  final s = c.style;
  // door and window frames are solid tones, never a dither
  int openingColour(Opening o, int z, int ix, int iy, double lit) {
    final r = k.e.rampOf(o.frameColour);
    final base = lit > 2.2 ? 3 : (lit > 1.8 ? 2 : 1);
    if (z == WallOpening.frameZone) return r[base];
    if (z == WallOpening.revealZone) return r[math.max(0, base - 2)];
    return r[math.min(4, base + 1)];
  }

  k.backWall((x, hb, ix, iy) {
    for (final o in c.openings) {
      if (o.wall != 'back') continue;
      final z = o.shape.zone(x, hb);
      if (z == WallOpening.outside) continue;
      if (z != WallOpening.inside) {
        return openingColour(o, z, ix, iy, s.litBack);
      }
      return o.paint(x, hb, ix, iy);
    }
    final h = c.backHook?.call(x, hb, ix, iy) ?? 0;
    if (h != 0) return h;
    for (final d in c.decor) {
      if (d.wall != 'back') continue;
      final v = _sideDecor(k, d, x, hb, ix, iy);
      if (v != 0) return v;
    }
    return _band(k, s, x, hb, ix, iy, s.litBack + .1, 1);
  });

  void side(bool left) {
    final name = left ? 'left' : 'right';
    final lit = left ? s.litLeft : s.litRight;
    k.sideWall(left, (d, hb, m, ix, iy) {
      final a = d * k.wallK;
      for (final o in c.openings) {
        if (o.wall != name) continue;
        final z = o.shape.zone(a, hb);
        if (z == WallOpening.outside) continue;
        if (z != WallOpening.inside) return openingColour(o, z, ix, iy, lit);
        return o.paint(a, hb, ix, iy);
      }
      final h = c.sideHook?.call(left, a, hb, m, ix, iy) ?? 0;
      if (h != 0) return h;
      for (final dc in c.decor) {
        if (dc.wall != name) continue;
        final v = _sideDecor(k, dc, a, hb, ix, iy);
        if (v != 0) return v;
      }
      return _band(k, s, a, hb, ix, iy, lit + .1, m);
    });
  }

  side(true);
  side(false);
  k.snapWalls();
  k.floor(c.floor);
  c.extra?.call(k);
  // the chevrons and doorway rectangles
  for (final o in c.openings) {
    final id = o.id;
    if (id == null) continue;
    if (o.wall == 'back') {
      k.doorways.add(
        TownDoorway(
          id,
          o.shape.a0.round(),
          (k.y0 - o.shape.h1).round(),
          (o.shape.a1 - o.shape.a0).round(),
          o.shape.h1.round(),
        ),
      );
      if (o.chevron) {
        k.chevron((o.shape.a0 + o.shape.a1) / 2, k.y0 + 18, 0, doorwayId: id);
      }
    } else {
      final left = o.wall == 'left';
      k.doorways.add(k.sideDoorway(id, left, o.shape));
      if (o.chevron) {
        final dm = (o.shape.a0 + o.shape.a1) / 2 / k.wallK;
        assert(dm < 1, 'a side opening must lie inside the wall');
        final m = 1 / (1 - math.min(dm, .95));
        final bx = left
            ? TownRoomKit.vpX - (TownRoomKit.vpX - k.xl) * m
            : TownRoomKit.vpX + (k.xr - TownRoomKit.vpX) * m;
        final by = k.vpY + (k.y0 - k.vpY) * m;
        k.chevron(bx + (left ? 14 : -14), by + 8, left ? 3 : 1, doorwayId: id);
      }
    }
  }
  if (c.exit) {
    k.doorways.add(TownDoorway(c.exitId, 84, 346, 48, 38));
    k.chevron(108, 336, 2, doorwayId: c.exitId);
    doorMat(k, 108, 372);
  }
  final sg = c.sign;
  k.soffit([if (sg != null) sg else (x: 54.0, y: 24.0, w: 108.0, h: 22.0)]);
  k.voidFill(c.void_);
}
