// Pieces shared by the open-air shells: sky, far hills, grass, kerb and road, paving.
// ignore_for_file: non_constant_identifier_names

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_shell_parts.dart';

/// Fills what no geometry reached with the sky of the block and, when [hills], far green hills at [hillBase].
void fillSkyAndHills(
  TownRoomKit k, {
  double hillBase = 92,
  bool hills = true,
  double sunX = -1,
  double sunY = -1,
}) {
  final e = k.e;
  final sx = sunX >= 0
      ? sunX
      : (k.block == TownTimeBlock.afternoon
            ? 170.0
            : (k.block == TownTimeBlock.morning ? 48.0 : 112.0));
  final sy = sunY >= 0 ? sunY : (k.block == TownTimeBlock.midday ? 22.0 : 46.0);
  for (var iy = 0; iy < TownRoomKit.H; iy++) {
    for (var ix = 0; ix < TownRoomKit.W; ix++) {
      final i = iy * TownRoomKit.W + ix;
      if (e.zb[i] > -1e8) continue;
      final hill =
          hillBase + e.noise(ix * .035 + 4, 2) * 22 + e.noise(ix * .12, 9) * 4;
      if (hills && iy > hill) {
        final far = iy < hill + 5;
        final c = far ? const [96, 138, 124] : const [70, 120, 96];
        var col = k.tone(c, 2.3 + e.noise(ix * .3, iy * .5) * .5, ix, iy, .4);
        if (k.block == TownTimeBlock.night) col = k.mul(col, .35);
        if (k.block == TownTimeBlock.evening) col = k.mul(col, .66);
        e.pix[i] = col;
        k.glow[i] = 1;
        continue;
      }
      e.pix[i] = k.skyAt(ix, iy, 0, 120, sunX: sx, sunY: sy);
      k.glow[i] = 1;
    }
  }
}

/// The kerb and the road below [yCurb]: 0 above it.
int curbAndRoad(TownRoomKit k, int ix, int iy, double yCurb) {
  if (iy < yCurb) return 0;
  if (iy < yCurb + 3) return k.tone(const [190, 182, 168], 2.6, ix, iy, .3);
  if (iy < yCurb + 5) return k.tone(const [120, 112, 108], 1.2, ix, iy, .3);
  final dash = iy > yCurb + 12 && iy < yCurb + 15 && ((ix ~/ 14) % 2 == 0);
  return dash
      ? k.tone(const [240, 206, 96], 3.0, ix, iy, .3)
      : k.mottle(const [96, 96, 108], 1.8, ix, iy, cell: 3, amp: .6);
}

/// Grass at a floor pixel, with blades and the odd flower.
int grassAt(TownRoomKit k, int ix, int iy, {double lit = 2.3}) {
  final e = k.e;
  final n = e.noise(ix * .22, iy * .5);
  if (e.hash(ix * 7.0, iy * 1.0) > .985) {
    return k.tone(const [250, 236, 160], 3.4, ix, iy, .3);
  }
  return k.tone(const [88, 150, 70], lit + (n - .5) * 1.4, ix, iy, .5);
}

/// Square paving tiles `tw` px wide at the back, two tones.
int pavingAt(
  TownRoomKit k,
  double xb,
  double d,
  double m,
  int ix,
  int iy,
  List<num> a,
  List<num> b, {
  double tw = 18,
}) {
  final col = (xb + tw * 40) / tw;
  final ci = col.floor();
  final fx = col - ci;
  final rd = k.rowD(tw);
  final row = d / rd;
  final ri = row.floor();
  final fy = row - ri;
  final rowPx = rd * (k.y0 - k.vpY) * m * m;
  if (fx * tw * m < .9 || fy * rowPx < .9) return k.tone(b, 1.4, ix, iy, .3);
  return k.mottle((ci + ri) % 2 == 0 ? a : b, 2.55, ix, iy, cell: 4, amp: .5);
}

/// One fixed cloud over ([cx], [cy]) so a hotspot can sit on a real cloud: white by day, pink at dusk, dim at night.
void paintCloud(TownRoomKit k, double cx, double cy) {
  final e = k.e;
  const blobs = [
    (-12.0, 2.0, 9.0, 5.0),
    (-3.0, -3.0, 10.0, 7.0),
    (8.0, -1.0, 11.0, 6.5),
    (16.0, 3.0, 8.0, 4.5),
    (2.0, 4.0, 14.0, 4.0),
  ];
  final white = switch (k.block) {
    TownTimeBlock.evening => e.rgb(250, 190, 170),
    TownTimeBlock.night => e.rgb(120, 126, 176),
    _ => e.rgb(255, 255, 255),
  };
  for (var iy = (cy - 14).floor(); iy <= (cy + 12).ceil(); iy++) {
    for (var ix = (cx - 26).floor(); ix <= (cx + 30).ceil(); ix++) {
      if (ix < 0 || iy < 0 || ix >= TownRoomKit.W || iy >= TownRoomKit.H) {
        continue;
      }
      final i = iy * TownRoomKit.W + ix;
      if (e.zb[i] > -1e8) continue;
      var best = 9.0;
      for (final b in blobs) {
        final dx = (ix + .5 - (cx + b.$1)) / b.$3,
            dy = (iy + .5 - (cy + b.$2)) / b.$4;
        best = best < dx * dx + dy * dy ? best : dx * dx + dy * dy;
      }
      best += (e.noise(ix * .2, iy * .3) - .5) * .25;
      if (best > 1) continue;
      // the same flat white bands as the sky's own clouds: no outline, softer at the rim, lit on top
      final lit = iy < cy + 2 && best < .55;
      e.pix[i] = k.mix(e.pix[i], white, best > .6 ? .5 : (lit ? .88 : .72));
      k.glow[i] = 1;
    }
  }
}
