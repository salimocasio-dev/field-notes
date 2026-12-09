import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_fx.dart';

const double bathroomHalfW = 2.9;
const double bathroomHalfD = 2.55;
const double bathroomWallH = 2.75;
const double bathroomWallT = 0.18;
const double bathroomVanityTopZ = 0.86;
const double bathroomCaddyTopZ = 0.76;

/// Static geometry hook for `family_house_bathroom`.
void drawBathroomRoomGeometry(
  PpEngine e,
  PpBuild b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  _drawFloorAndMat(e);
  TownRoom3dRenderer.drawSlabSides(
    e,
    b,
    halfW: bathroomHalfW,
    halfD: bathroomHalfD,
    wallT: bathroomWallT,
    frontColor: const [148, 174, 174],
    sideColor: const [132, 158, 158],
    marginTone: const [110, 146, 148],
  );
  _drawWalls(e, b);
  _drawSouthDoorway(e, b, block);
  _drawFixturesAndTargets(e, b, corner, spec, hitTargets);
}

/// Dynamic pre-actor hook for `family_house_bathroom` (sink water & soap suds).
void drawBathroomRoomPreActors(
  PpEngine e,
  PpBuild b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  // Animated water stream & soap suds when washing hands at sink (drawn before
  // actors so the kid in SE/SW always sorts in front of the basin).
  if (propStates['bathroom_sink'] == 'washing') {
    for (var i = 0; i < 6; i++) {
      final t = (i / 5.0 + ((animTick % 4) * 0.08)).clamp(0.0, 1.0);
      final p = e.project(0.32, -2.08 + t * 0.06, 1.04 - t * 0.17);
      final px = p.sx.round();
      final py = p.sy.round();
      if (px >= 2 && px < e.W - 2 && py >= 2 && py < e.H - 2) {
        for (var dx = -1; dx <= 1; dx++) {
          final idx = py * e.W + px + dx;
          if (p.d >= e.zb[idx] - 0.04) {
            e.pix[idx] = dx == 0 ? e.rgb(214, 246, 255) : e.rgb(122, 206, 242);
          }
        }
      }
    }
    const suds = [
      (dx: -0.10, dy: -0.04, dz: 0.04),
      (dx: 0.02, dy: 0.04, dz: 0.05),
      (dx: 0.10, dy: -0.02, dz: 0.04),
      (dx: -0.04, dy: 0.02, dz: 0.07),
    ];
    for (var i = 0; i < suds.length; i++) {
      final s = suds[i];
      final bob = 0.03 * math.sin((animTick + i) * 0.8);
      final p = e.project(
        0.32 + s.dx,
        -2.00 + s.dy,
        bathroomVanityTopZ + s.dz + bob,
      );
      final px = p.sx.round();
      final py = p.sy.round();
      if (px >= 2 && px < e.W - 2 && py >= 2 && py < e.H - 2) {
        final idx = py * e.W + px;
        if (p.d >= e.zb[idx] - 0.04) {
          e.pix[idx] = e.rgb(250, 254, 255);
          e.pix[idx + 1] = e.rgb(220, 244, 252);
          e.pix[idx - e.W] = e.rgb(232, 248, 255);
        }
      }
    }
  }
}

/// Dynamic post-actor hook for `family_house_bathroom` (mirror shimmer, shower drops).
void drawBathroomRoomPostActors(
  PpEngine e,
  PpBuild b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('family_bathroom_light_on') ||
      activeFlags.contains('home_item_active_item_lamp')) {
    final mirrorRect = bake.touchRects['ta_fh_bathroom_mirror'];
    if (mirrorRect != null) {
      TownRoomFx.pool(
        e,
        mirrorRect.x + mirrorRect.w * 0.5,
        mirrorRect.y + mirrorRect.h * 0.18,
        68.0,
        const [255, 232, 168],
        squash: 0.55,
        strength: 0.48,
      );
    }
  }

  // Subtle animated water droplets inside the shower stall.
  const dropXOffsets = [-0.14, -0.04, 0.06, 0.14];
  for (var i = 0; i < dropXOffsets.length; i++) {
    final phase = ((animTick + i * 2) % 8) / 8.0;
    final p = e.project(
      -2.26 + dropXOffsets[i],
      -1.94 + (i.isEven ? -0.08 : 0.08),
      1.72 - phase * 1.15,
    );
    final px = p.sx.round();
    final py = p.sy.round();
    if (px >= 1 && px < e.W - 1 && py >= 1 && py < e.H - 1) {
      final idx = py * e.W + px;
      if (p.d >= e.zb[idx] - 0.12) {
        e.pix[idx] = e.rgb(228, 248, 255);
        e.pix[idx + e.W] = e.rgb(174, 228, 246);
      }
    }
  }
}

void _drawFloorAndMat(PpEngine e) {
  final b = PpBuild(e);
  b.planeFace(
    [-bathroomHalfW, -bathroomHalfD, 0.0],
    [bathroomHalfW * 2, 0.0, 0.0],
    [0.0, bathroomHalfD * 2, 0.0],
    (u, v, _, _) {
      final wx = -bathroomHalfW + u * (bathroomHalfW * 2);
      final wy = -bathroomHalfD + v * (bathroomHalfD * 2);

      if (wx >= -0.72 && wx <= 0.72 && wy >= 0.22 && wy <= 1.12) {
        final mu = (wx + 0.72) / 1.44;
        final mv = (wy - 0.22) / 0.90;
        if (mu < 0.06 || mu > 0.94 || mv < 0.08 || mv > 0.92) {
          return e.rgb(212, 108, 92);
        }
        if (mu < 0.14 || mu > 0.86 || mv < 0.18 || mv > 0.82) {
          return e.rgb(246, 236, 214);
        }
        final rib = ((mv * 12.0).floor() & 1) == 0 ? 1.0 : 0.94;
        return e.rgb(232 * rib, 134 * rib, 108 * rib);
      }

      const tile = 0.42;
      final tx = ((wx + bathroomHalfW) / tile).floor();
      final ty = ((wy + bathroomHalfD) / tile).floor();
      final fx = ((wx + bathroomHalfW) / tile) - tx;
      final fy = ((wy + bathroomHalfD) / tile) - ty;
      if (fx < 0.05 || fy < 0.05) {
        return e.rgb(132, 182, 178);
      }
      final isAqua = ((tx + ty) & 1) == 0;
      final base = isAqua ? const [168, 222, 214] : const [238, 246, 244];
      final n = (e.noise(wx * 3.0, wy * 3.0) - 0.5) * 6.0;
      return e.rgb(base[0] + n, base[1] + n, base[2] + n);
    },
    markGround: true,
  );
}

int _wallSurfaceColor(
  PpEngine e,
  PpBuild b,
  double along,
  double z,
  double shadeBias,
) {
  if (z <= 0.16) {
    return TownRoom3dRenderer.shade(
      e,
      const [232, 240, 240],
      2.5 + shadeBias,
      along,
      z,
      0.04,
    );
  }
  if (z <= 1.24) {
    final row = ((z - 0.16) / 0.14).floor();
    final fz = ((z - 0.16) / 0.14) - row;
    final offset = row.isEven ? 0.0 : 0.13;
    final fx = ((along + offset) / 0.26) - ((along + offset) / 0.26).floor();
    if (fx < 0.06 || fz < 0.08) {
      return e.rgb(212, 232, 228);
    }
    return TownRoom3dRenderer.shade(
      e,
      const [84, 174, 168],
      2.6 + shadeBias,
      along,
      z,
      0.06,
    );
  }
  if (z <= 2.60) {
    final fx = (along / 0.34) - (along / 0.34).floor();
    final fz = ((z - 1.24) / 0.22) - ((z - 1.24) / 0.22).floor();
    if (fx < 0.035 || fz < 0.045) {
      return e.rgb(218, 228, 228);
    }
    return TownRoom3dRenderer.shade(
      e,
      const [238, 245, 244],
      2.5 + shadeBias,
      along,
      z,
      0.04,
    );
  }
  return TownRoom3dRenderer.shade(
    e,
    const [222, 232, 232],
    2.4 + shadeBias,
    along,
    z,
    0.05,
  );
}

void _drawWalls(PpEngine e, PpBuild b) {
  const outerW = bathroomHalfW + bathroomWallT;
  const outerD = bathroomHalfD + bathroomWallT;
  const capColor = [152, 184, 186];
  const curbH = 0.10;

  final northVisible = e.cameraFacing(0, 1) > 0;
  final southVisible = e.cameraFacing(0, -1) > 0;
  final westVisible = e.cameraFacing(1, 0) > 0;
  final eastVisible = e.cameraFacing(-1, 0) > 0;

  if (northVisible) {
    b.planeFace(
      [-bathroomHalfW, -bathroomHalfD, 0.0],
      [bathroomHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, bathroomWallH],
      (u, v, _, _) => _wallSurfaceColor(
        e,
        b,
        -bathroomHalfW + u * (bathroomHalfW * 2),
        v * bathroomWallH,
        0.05,
      ),
    );
    b.planeFace([-outerW, -outerD, bathroomWallH], [outerW * 2, 0.0, 0.0], [
      0.0,
      bathroomWallT,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, outerW, -bathroomHalfD, curbH, capColor);
  }

  if (southVisible) {
    b.planeFace(
      [-bathroomHalfW, bathroomHalfD, 0.0],
      [bathroomHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, bathroomWallH],
      (u, v, _, _) {
        final wx = -bathroomHalfW + u * (bathroomHalfW * 2);
        final z = v * bathroomWallH;
        if (wx >= -0.72 && wx <= 0.72 && z <= 2.12) return 0;
        return _wallSurfaceColor(e, b, wx, z, -0.10);
      },
    );
    b.planeFace(
      [-outerW, bathroomHalfD, bathroomWallH],
      [outerW * 2, 0.0, 0.0],
      [0.0, bathroomWallT, 0.0],
      (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v),
    );
  } else {
    b.fastBlock(-outerW, bathroomHalfD, 0.0, -0.72, outerD, curbH, capColor);
    b.fastBlock(0.72, bathroomHalfD, 0.0, outerW, outerD, curbH, capColor);
  }

  if (westVisible) {
    b.planeFace(
      [-bathroomHalfW, -bathroomHalfD, 0.0],
      [0.0, bathroomHalfD * 2, 0.0],
      [0.0, 0.0, bathroomWallH],
      (u, v, _, _) => _wallSurfaceColor(
        e,
        b,
        -bathroomHalfD + u * (bathroomHalfD * 2),
        v * bathroomWallH,
        -0.25,
      ),
    );
    b.planeFace([-outerW, -outerD, bathroomWallH], [bathroomWallT, 0.0, 0.0], [
      0.0,
      outerD * 2,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, -bathroomHalfW, outerD, curbH, capColor);
  }

  if (eastVisible) {
    b.planeFace(
      [bathroomHalfW, -bathroomHalfD, 0.0],
      [0.0, bathroomHalfD * 2, 0.0],
      [0.0, 0.0, bathroomWallH],
      (u, v, _, _) => _wallSurfaceColor(
        e,
        b,
        -bathroomHalfD + u * (bathroomHalfD * 2),
        v * bathroomWallH,
        -0.30,
      ),
    );
    b.planeFace(
      [bathroomHalfW, -outerD, bathroomWallH],
      [bathroomWallT, 0.0, 0.0],
      [0.0, outerD * 2, 0.0],
      (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v),
    );
  } else {
    b.fastBlock(bathroomHalfW, -outerD, 0.0, outerW, outerD, curbH, capColor);
  }
}

void _drawSouthDoorway(PpEngine e, PpBuild b, TownTimeBlock block) {
  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: -0.72,
    y0: 2.15,
    x1: 0.72,
    y1: 2.55,
    borderRgb: const [74, 146, 142],
    stripeA: const [128, 206, 198],
    stripeB: const [242, 248, 246],
  );

  if (e.cameraFacing(0, -1) > 0) {
    final isNight = block == TownTimeBlock.night;
    b.planeFace(
      [-0.72, bathroomHalfD + 0.14, 0.0],
      [1.44, 0.0, 0.0],
      [0.0, 0.0, 2.12],
      (u, v, _, _) {
        if (v < 0.18) {
          return isNight ? e.rgb(66, 54, 52) : e.rgb(196, 152, 104);
        }
        return isNight ? e.rgb(48, 52, 74) : e.rgb(228, 208, 176);
      },
    );
    const jamb = [148, 100, 62];
    b.fastBlock(
      -0.78,
      bathroomHalfD - 0.04,
      0.0,
      -0.68,
      bathroomHalfD + 0.16,
      2.16,
      jamb,
    );
    b.fastBlock(
      0.68,
      bathroomHalfD - 0.04,
      0.0,
      0.78,
      bathroomHalfD + 0.16,
      2.16,
      jamb,
    );
    b.fastBlock(
      -0.78,
      bathroomHalfD - 0.04,
      2.08,
      0.78,
      bathroomHalfD + 0.16,
      2.18,
      jamb,
    );
  }
}

void _drawFixturesAndTargets(
  PpEngine e,
  PpBuild b,
  TownRoomCorner corner,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
) {
  final smallThreshold = 22.0 * (e.S / 46.0);
  _drawShowerStall(e, b, spec, out, smallThreshold);
  _drawVanityAndAccessories(e, b, corner, spec, out, smallThreshold);
  _drawTowelRack(e, b, spec, out, smallThreshold);

  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_bathroom',
      touchAreaId: 'ta_fh_bathroom_bathroom',
      itemId: 'item_bathroom',
      box: e.projectBox(
        const (x: -0.72, y: 0.22, z: 0.0),
        const (x: 0.72, y: 1.12, z: 0.06),
      ),
      worldCenter: const (x: 0.0, y: 0.67, z: 0.02),
      standPoint: spec.floorSpace.toLayout(0.0, 0.72),
      smallThreshold: smallThreshold,
    ),
  );

  _drawToilet(e, b);
  _drawBathCaddy(e, b);
}

void _drawShowerStall(
  PpEngine e,
  PpBuild b,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
  double smallThreshold,
) {
  const curbWhite = [242, 248, 248];
  const chrome = [204, 214, 222];
  const chromeDark = [146, 158, 168];

  b.planeFace([-2.84, -2.48, 0.04], [1.58, 0.0, 0.0], [0.0, 1.44, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final tx = (u * 8.0).floor();
    final ty = (v * 8.0).floor();
    final fx = (u * 8.0) - tx;
    final fy = (v * 8.0) - ty;
    if (fx < 0.08 || fy < 0.08) return e.rgb(168, 206, 204);
    return ((tx + ty) & 1) == 0 ? e.rgb(198, 236, 232) : e.rgb(236, 246, 246);
  });

  b.fastBlock(-2.84, -1.16, 0.0, -1.26, -1.04, 0.16, curbWhite);
  b.fastBlock(-1.38, -2.48, 0.0, -1.26, -1.04, 0.16, curbWhite);

  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    -2.06,
    -1.76,
    0.04,
    0.055,
    0.11,
    chromeDark,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    -2.06,
    -1.76,
    0.05,
    0.06,
    0.065,
    chrome,
  );

  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    -2.56,
    -2.22,
    0.85,
    2.12,
    0.032,
    chrome,
  );
  b.fastBlock(-2.59, -2.25, 2.08, -2.28, -2.19, 2.14, chrome);
  TownRoom3dRenderer.drawFastDrum(e, b, -2.28, -2.22, 1.96, 2.08, 0.09, chrome);
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    -2.56,
    -2.22,
    0.98,
    1.12,
    0.065,
    chromeDark,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    -2.46,
    -2.22,
    1.02,
    1.08,
    0.035,
    chrome,
  );

  b.fastBlock(-2.86, -1.12, 2.04, -1.26, -1.07, 2.09, chrome);
  for (var fold = 0; fold < 4; fold++) {
    final fx0 = -2.82 + fold * 0.085;
    final fx1 = fx0 + 0.065;
    final fy1 = fold.isEven ? -1.08 : -1.12;
    final shadeC = fold.isEven ? const [246, 240, 226] : const [230, 222, 206];
    b.fastBlock(fx0, -1.28, 0.16, fx1, fy1, 2.04, shadeC);
  }

  b.fastBlock(-1.32, -2.46, 0.16, -1.26, -1.36, 0.21, chrome);
  b.fastBlock(-1.32, -2.46, 2.01, -1.26, -1.36, 2.06, chrome);
  b.fastBlock(-1.32, -2.46, 0.16, -1.26, -2.41, 2.06, chrome);
  b.fastBlock(-1.32, -1.41, 0.16, -1.26, -1.36, 2.06, chrome);
  b.planeFace([-1.29, -2.41, 0.21], [0.0, 1.00, 0.0], [0.0, 0.0, 1.80], (
    u,
    v,
    _,
    _,
  ) {
    final glint =
        ((u - v * 0.72).abs() < 0.05) || ((u - v * 0.72 - 0.35).abs() < 0.03);
    if (glint) return e.rgb(232, 248, 252);
    final frost = u < 0.04 || u > 0.96 || v < 0.03 || v > 0.97;
    if (frost) return e.rgb(186, 228, 234);
    final sheer = (((u * 26).floor() + (v * 38).floor()) % 3) == 0;
    return sheer ? e.rgb(174, 224, 230) : 0;
  });

  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_shower',
      touchAreaId: 'ta_fh_bathroom_shower',
      itemId: 'item_shower',
      box: e.projectBox(
        const (x: -2.84, y: -2.48, z: 0.0),
        const (x: -1.30, y: -1.18, z: 1.44),
      ),
      worldCenter: const (x: -2.05, y: -1.76, z: 0.85),
      standPoint: spec.floorSpace.toLayout(-0.92, -0.78),
      smallThreshold: smallThreshold,
    ),
  );
}

void _drawVanityAndAccessories(
  PpEngine e,
  PpBuild b,
  TownRoomCorner corner,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
  double smallThreshold,
) {
  const cabBody = [242, 242, 236];
  const marbleTop = [246, 248, 248];
  const brass = [214, 176, 82];
  const chrome = [204, 214, 222];

  b.fastBlock(-0.86, -2.48, 0.0, 1.52, -1.595, 0.78, cabBody);
  b.planeFace([-0.86, -1.564, 0.0], [2.38, 0.0, 0.0], [0.0, 0.0, 0.78], (
    u,
    v,
    _,
    _,
  ) {
    if (v < 0.12) return e.rgb(198, 206, 206);
    final door = (u * 4.0) - (u * 4.0).floor();
    if (door < 0.04 || door > 0.96 || v > 0.94) {
      return e.rgb(206, 212, 212);
    }
    if ((door - 0.5).abs() < 0.06 && v > 0.62 && v < 0.72) {
      return e.rgb(brass[0], brass[1], brass[2]);
    }
    return b.shade(cabBody, 2.35 + v * 0.15, u, v);
  });

  b.fastBlock(-0.88, -2.48, 0.78, 1.54, -1.56, bathroomVanityTopZ, marbleTop);
  b.planeFace(
    [-0.88, -2.48, bathroomVanityTopZ + 0.004],
    [2.42, 0.0, 0.0],
    [0.0, 0.92, 0.0],
    (u, v, _, _) {
      final vein = (e.noise(u * 6.0, v * 4.0) - 0.5).abs() < 0.04;
      return vein ? e.rgb(218, 226, 228) : e.rgb(246, 248, 248);
    },
  );
  b.shadowBox(-0.88, -2.48, 1.54, -1.56, bathroomVanityTopZ, 0.24);

  // Recessed oval porcelain basin (wx: 0.32, wy: -2.00) + faucet.
  b.planeFace(
    [0.04, -2.22, bathroomVanityTopZ + 0.008],
    [0.56, 0.0, 0.0],
    [0.0, 0.44, 0.0],
    (u, v, _, _) {
      final dx = (u - 0.5) * 2.0;
      final dy = (v - 0.5) * 2.0;
      final q = dx * dx + dy * dy;
      if (q > 1.0) return 0;
      if (q > 0.80) return e.rgb(230, 238, 238);
      if (dx * dx + dy * dy < 0.04) return e.rgb(138, 152, 160);
      return e.rgb(186 - q * 20, 212 - q * 16, 218 - q * 14);
    },
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    0.32,
    -2.26,
    bathroomVanityTopZ,
    1.14,
    0.032,
    chrome,
  );
  b.fastBlock(0.29, -2.28, 1.10, 0.35, -2.06, 1.15, chrome);
  TownRoom3dRenderer.drawFastDrum(e, b, 0.32, -2.08, 1.04, 1.12, 0.022, chrome);

  // Interactive basin sink hit target for handwashing (kept clear of soap & mirror).
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_sink',
      touchAreaId: 'ta_fh_bathroom_sink',
      itemId: 'item_sink',
      box: e.projectBox(
        const (x: 0.08, y: -2.20, z: bathroomVanityTopZ),
        const (x: 0.56, y: -1.78, z: 1.04),
      ),
      worldCenter: const (x: 0.32, y: -1.99, z: 0.92),
      standPoint: spec.floorSpace.toLayout(0.32, -1.16),
      smallThreshold: smallThreshold,
    ),
  );

  // Toothbrush & tumbler.
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    -0.46,
    -1.84,
    bathroomVanityTopZ,
    bathroomVanityTopZ + 0.18,
    0.085,
    const [96, 194, 192],
  );
  b.fastBlock(
    -0.49,
    -1.87,
    bathroomVanityTopZ + 0.16,
    -0.43,
    -1.81,
    bathroomVanityTopZ + 0.40,
    const [232, 140, 68],
  );
  b.fastBlock(
    -0.49,
    -1.82,
    bathroomVanityTopZ + 0.32,
    -0.43,
    -1.76,
    bathroomVanityTopZ + 0.40,
    const [248, 248, 246],
  );
  b.fastBlock(
    -0.375,
    -1.865,
    bathroomVanityTopZ,
    -0.285,
    -1.715,
    bathroomVanityTopZ + 0.06,
    const [242, 246, 250],
  );
  b.fastBlock(
    -0.365,
    -1.835,
    bathroomVanityTopZ + 0.05,
    -0.295,
    -1.745,
    bathroomVanityTopZ + 0.07,
    const [68, 148, 214],
  );
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_tooth',
      touchAreaId: 'ta_fh_bathroom_tooth',
      itemId: 'item_tooth',
      box: e.projectBox(
        const (x: -0.55, y: -1.93, z: bathroomVanityTopZ),
        const (x: -0.28, y: -1.70, z: 1.28),
      ),
      worldCenter: const (x: -0.415, y: -1.815, z: 1.07),
      standPoint: spec.floorSpace.toLayout(-0.42, -1.16),
      smallThreshold: smallThreshold,
    ),
  );

  // Soap dish, rose-pink soap bar, & bubbles.
  b.fastBlock(
    -0.33,
    -2.42,
    bathroomVanityTopZ,
    -0.09,
    -2.22,
    bathroomVanityTopZ + 0.04,
    const [246, 248, 248],
  );
  b.fastBlock(
    -0.31,
    -2.40,
    bathroomVanityTopZ + 0.04,
    -0.11,
    -2.24,
    bathroomVanityTopZ + 0.16,
    const [242, 158, 174],
  );
  for (final (bx, by, bz, br) in const [
    (-0.29, -2.20, bathroomVanityTopZ + 0.12, 0.040),
    (-0.21, -2.19, bathroomVanityTopZ + 0.16, 0.048),
    (-0.11, -2.22, bathroomVanityTopZ + 0.11, 0.035),
  ]) {
    TownRoom3dRenderer.drawFastSphere(e, bx, by, bz, br, (nx, ny, nz) {
      final specGlow = (nx + 0.3).abs() < 0.28 && (ny + 0.3).abs() < 0.28;
      if (specGlow) return e.rgb(252, 254, 255);
      return e.rgb(218 + nz * 26, 236 + nz * 16, 248);
    });
  }
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_soap',
      touchAreaId: 'ta_fh_bathroom_soap',
      itemId: 'item_soap',
      box: e.projectBox(
        const (x: -0.35, y: -2.46, z: bathroomVanityTopZ),
        const (x: -0.07, y: -2.18, z: 1.12),
      ),
      worldCenter: const (x: -0.21, y: -2.32, z: 0.99),
      standPoint: spec.floorSpace.toLayout(-0.08, -1.16),
      smallThreshold: smallThreshold,
    ),
  );

  // Mirror (Wall mirror when northVisible, table mirror otherwise via props list).
  final northVisible = e.cameraFacing(0, 1) > 0;
  final mirrorStand = spec.floorSpace.toLayout(0.32, -1.16);
  if (northVisible) {
    const frameOak = [148, 98, 60];
    b.fastBlock(
      -0.24,
      -bathroomHalfD,
      1.30,
      0.88,
      -bathroomHalfD + 0.05,
      2.26,
      frameOak,
    );
    b.planeFace(
      [-0.16, -bathroomHalfD + 0.056, 1.38],
      [0.96, 0.0, 0.0],
      [0.0, 0.0, 0.80],
      (u, v, _, _) {
        final shine =
            (u - v * 0.7 - 0.1).abs() < 0.08 ||
            (u - v * 0.7 - 0.28).abs() < 0.03;
        if (shine) return e.rgb(236, 248, 252);
        return e.rgb(
          e.lerp(174, 206, v),
          e.lerp(218, 238, v),
          e.lerp(228, 244, v),
        );
      },
    );
    b.fastBlock(
      0.02,
      -bathroomHalfD,
      2.31,
      0.62,
      -bathroomHalfD + 0.08,
      2.38,
      brass,
    );
    for (final lx in const [0.12, 0.32, 0.52]) {
      TownRoom3dRenderer.drawFastSphere(
        e,
        lx,
        -bathroomHalfD + 0.08,
        2.34,
        0.045,
        (_, _, nz) => e.rgb(252, 238, 176 + nz * 40),
      );
    }
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_mirror',
        touchAreaId: 'ta_fh_bathroom_mirror',
        itemId: 'item_mirror',
        box: e.projectBox(
          const (x: -0.24, y: -bathroomHalfD, z: 1.30),
          const (x: 0.88, y: -bathroomHalfD + 0.08, z: 2.28),
        ),
        worldCenter: const (x: 0.32, y: -bathroomHalfD + 0.04, z: 1.78),
        standPoint: mirrorStand,
        smallThreshold: smallThreshold,
      ),
    );
  } else {
    // Keep table-mirror hit box above the sink basin so NW/NE taps on the
    // sink never resolve to the mirror behind/in front of it.
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_bathroom_mirror',
        touchAreaId: 'ta_fh_bathroom_mirror',
        itemId: 'item_mirror',
        box: e.projectBox(
          const (x: 0.16, y: -2.38, z: 1.12),
          const (x: 0.44, y: -2.24, z: 1.54),
        ),
        worldCenter: const (x: 0.30, y: -2.31, z: 1.32),
        standPoint: mirrorStand,
        smallThreshold: smallThreshold,
      ),
    );
  }

  // Wide-tooth comb on tray.
  b.fastBlock(
    0.68,
    -2.26,
    bathroomVanityTopZ,
    1.00,
    -2.00,
    bathroomVanityTopZ + 0.025,
    const [246, 248, 248],
  );
  const combTeal = [48, 150, 188];
  b.fastBlock(
    0.71,
    -2.22,
    bathroomVanityTopZ + 0.025,
    0.97,
    -2.16,
    bathroomVanityTopZ + 0.12,
    combTeal,
  );
  for (var i = 0; i < 7; i++) {
    final tx = 0.72 + i * 0.036;
    b.fastBlock(
      tx,
      -2.16,
      bathroomVanityTopZ + 0.025,
      tx + 0.020,
      -2.03,
      bathroomVanityTopZ + 0.11,
      combTeal,
    );
  }
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_comb',
      touchAreaId: 'ta_fh_bathroom_comb',
      itemId: 'item_comb',
      box: e.projectBox(
        const (x: 0.68, y: -2.28, z: bathroomVanityTopZ),
        const (x: 1.00, y: -2.00, z: 1.06),
      ),
      worldCenter: const (x: 0.84, y: -2.14, z: 0.96),
      standPoint: spec.floorSpace.toLayout(0.78, -1.16),
      smallThreshold: smallThreshold,
    ),
  );

  // Oval paddle hairbrush.
  const walnut = [126, 76, 44];
  const cushion = [52, 54, 62];
  const bristle = [242, 236, 218];
  b.fastBlock(
    1.31,
    -2.00,
    bathroomVanityTopZ,
    1.37,
    -1.88,
    bathroomVanityTopZ + 0.14,
    walnut,
  );
  b.fastBlock(
    1.23,
    -2.18,
    bathroomVanityTopZ + 0.08,
    1.45,
    -1.98,
    bathroomVanityTopZ + 0.25,
    walnut,
  );
  b.fastBlock(
    1.25,
    -2.16,
    bathroomVanityTopZ + 0.10,
    1.43,
    -1.96,
    bathroomVanityTopZ + 0.26,
    cushion,
  );
  for (var ix = 0; ix < 3; ix++) {
    for (var iy = 0; iy < 3; iy++) {
      final bx = 1.27 + ix * 0.06;
      final by = -2.13 + iy * 0.06;
      b.fastBlock(
        bx,
        by,
        bathroomVanityTopZ + 0.26,
        bx + 0.025,
        by + 0.025,
        bathroomVanityTopZ + 0.30,
        bristle,
      );
    }
  }
  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_brush',
      touchAreaId: 'ta_fh_bathroom_brush',
      itemId: 'item_brush',
      box: e.projectBox(
        const (x: 1.18, y: -2.20, z: bathroomVanityTopZ),
        const (x: 1.50, y: -1.88, z: 1.18),
      ),
      worldCenter: const (x: 1.34, y: -2.04, z: 1.02),
      standPoint: spec.floorSpace.toLayout(1.26, -1.16),
      smallThreshold: smallThreshold,
    ),
  );
}

void _drawTowelRack(
  PpEngine e,
  PpBuild b,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
  double smallThreshold,
) {
  const oak = [156, 108, 66];
  const chrome = [204, 214, 222];

  b.fastBlock(2.22, -0.58, 0.0, 2.70, -0.52, 1.26, oak);
  b.fastBlock(2.22, 0.36, 0.0, 2.70, 0.42, 1.26, oak);
  b.fastBlock(2.22, -0.58, 0.18, 2.70, 0.42, 0.24, oak);
  b.fastBlock(2.42, -0.56, 1.20, 2.50, 0.40, 1.28, chrome);
  b.fastBlock(2.30, -0.44, 0.24, 2.62, 0.28, 0.38, const [246, 236, 214]);
  b.fastBlock(2.36, -0.42, 0.56, 2.56, 0.26, 1.30, const [226, 118, 92]);

  b.planeFace([2.356, -0.42, 0.56], [0.0, 0.68, 0.0], [0.0, 0.0, 0.72], (
    u,
    v,
    _,
    _,
  ) {
    if (v > 0.14 && v < 0.24 || v > 0.74 && v < 0.84) {
      return e.rgb(246, 236, 214);
    }
    return e.rgb(226, 118, 92);
  });
  b.planeFace([2.564, 0.26, 0.56], [0.0, -0.68, 0.0], [0.0, 0.0, 0.72], (
    u,
    v,
    _,
    _,
  ) {
    if (v > 0.14 && v < 0.24 || v > 0.74 && v < 0.84) {
      return e.rgb(246, 236, 214);
    }
    return e.rgb(226, 118, 92);
  });
  b.shadowBox(2.18, -0.60, 2.74, 0.44, 1.26, 0.22);

  out.add(
    Town3dHitTarget(
      id: 'ta_fh_bathroom_towel',
      touchAreaId: 'ta_fh_bathroom_towel',
      itemId: 'item_towel',
      box: e.projectBox(
        const (x: 2.14, y: -0.62, z: 0.0),
        const (x: 2.78, y: 0.46, z: 1.32),
      ),
      worldCenter: const (x: 2.46, y: -0.08, z: 0.66),
      standPoint: spec.floorSpace.toLayout(1.72, -0.08),
      smallThreshold: smallThreshold,
    ),
  );
}

void _drawToilet(PpEngine e, PpBuild b) {
  const porcelain = [244, 248, 248];
  const porcelainShade = [226, 234, 234];
  const chrome = [204, 214, 222];

  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    2.34,
    -1.84,
    0.0,
    0.34,
    0.22,
    porcelainShade,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    2.34,
    -1.82,
    0.30,
    0.46,
    0.28,
    porcelain,
  );
  b.planeFace([2.10, -2.06, 0.465], [0.48, 0.0, 0.0], [0.0, 0.48, 0.0], (
    u,
    v,
    _,
    _,
  ) {
    final dx = (u - 0.5) * 2.0;
    final dy = (v - 0.5) * 2.0;
    final q = dx * dx + dy * dy;
    if (q > 1.0) return 0;
    if (q > 0.55) return e.rgb(252, 254, 254);
    return e.rgb(174, 214, 218);
  });
  b.fastBlock(2.02, -2.44, 0.44, 2.66, -2.10, 1.00, porcelain);
  b.fastBlock(2.00, -2.46, 0.98, 2.68, -2.08, 1.04, porcelainShade);
  b.fastBlock(1.98, -2.26, 0.88, 2.03, -2.16, 0.93, chrome);
  b.shadowBox(1.94, -2.44, 2.74, -1.52, 1.04, 0.22);
}

void _drawBathCaddy(PpEngine e, PpBuild b) {
  const legOak = [122, 78, 46];
  const shelfOak = [164, 114, 70];
  const topOak = [196, 142, 92];

  for (final lx in const [-2.70, -2.20]) {
    for (final ly in const [-0.24, 0.68]) {
      b.fastBlock(
        lx - 0.03,
        ly - 0.03,
        0.0,
        lx + 0.03,
        ly + 0.03,
        bathroomCaddyTopZ - 0.05,
        legOak,
      );
    }
  }
  b.fastBlock(-2.74, -0.26, 0.28, -2.16, 0.70, 0.34, shelfOak);
  b.fastBlock(
    -2.76,
    -0.28,
    bathroomCaddyTopZ - 0.05,
    -2.14,
    0.72,
    bathroomCaddyTopZ,
    topOak,
  );
  b.shadowBox(-2.76, -0.28, -2.14, 0.72, bathroomCaddyTopZ, 0.20);
}
