import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_room_3d.dart';

const double livingHalfW = 3.1;
const double livingHalfD = 2.65;
const double livingWallH = 2.75;
const double livingWallT = 0.18;
const double livingDeskTopZ = 0.78;
const double livingCoffeeTableTopZ = 0.56;
const double livingTvConsoleTopZ = 0.62;

/// Static geometry hook for `family_house_living`.
void drawLivingRoomGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  _drawFloorAndRug(e, b);
  TownRoom3dRenderer.drawSlabSides(
    e,
    b,
    halfW: livingHalfW,
    halfD: livingHalfD,
    wallT: livingWallT,
  );
  _drawWalls(e, b);
  _drawDoorwayFramesAndMats(e, b, block);
  _drawSofaGeometry(e, b);
  _drawPortraitsGeometry(e, b, spec, hitTargets);
  _drawStudyDeskGeometry(e, b);
  _drawCoffeeTableAndPhone(e, b);
  _drawTvConsoleAndScreen(e, b);
}

/// Whether the living-room empty glass should currently be rendered and clickable.
bool isLivingEmptyGlassVisible(Map<String, String> propStates) {
  final state = propStates['living_empty_glass'];
  return state != 'held' && state != 'hidden';
}

/// Dynamic pre-actor hook for `family_house_living` (movable empty glass).
void drawLivingRoomPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (!isLivingEmptyGlassVisible(propStates)) return;
  final onTable = propStates['living_empty_glass'] == 'on_table';
  final wx = onTable ? -0.36 : -1.62;
  final wy = onTable ? 0.06 : -1.90;
  final z0 = onTable ? livingCoffeeTableTopZ : 0.46;
  _drawEmptyGlass(e, b, wx: wx, wy: wy, z0: z0);
}

/// Dynamic post-actor hook for `family_house_living` (desk lamp glow, fan, TV).
void drawLivingRoomPostActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  if (activeFlags.contains('home_item_active_item_lamp')) {
    final lampRect = bake.touchRects['ta_fh_living_lamp'];
    if (lampRect != null) {
      b.drawLightPool(
        lampRect.x + lampRect.w * 0.5,
        lampRect.y + lampRect.h * 0.35,
        64.0,
        const [255, 224, 148],
        strength: 0.58,
      );
    }
  }

  final fanHead = e.project(2.26, 2.06, 0.66);
  final t = e.animTime > 0 ? e.animTime * 14.0 : animTick.toDouble();
  b.drawFanBlades(fanHead.sx, fanHead.sy, 16.0, t * math.pi / 3.5);

  if (activeFlags.contains('family_tv_on')) {
    final tvRect = bake.touchRects['ta_fh_living_television'];
    if (tvRect != null) {
      final cx = tvRect.x + tvRect.w * 0.5;
      final cy = tvRect.y + tvRect.h * 0.45;
      b.drawLightPool(
        cx,
        cy,
        36.0,
        const [132, 204, 246],
        squash: 0.75,
        strength: 0.34 + 0.08 * math.sin(t * 0.6),
      );
    }
  }
}

void _drawEmptyGlass(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required double wx,
  required double wy,
  required double z0,
}) {
  void drum(double a, double c, double r, List<int> rgb) =>
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, a, c, r, rgb);
  drum(z0, z0 + 0.03, 0.095, const [188, 214, 226]);
  drum(z0 + 0.03, z0 + 0.25, 0.105, const [216, 236, 246]);
  drum(z0 + 0.25, z0 + 0.28, 0.110, const [238, 248, 255]);
}

void _drawFloorAndRug(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  b.planeFace(
    [-livingHalfW, -livingHalfD, 0.0],
    [livingHalfW * 2, 0.0, 0.0],
    [0.0, livingHalfD * 2, 0.0],
    (u, v, _, _) {
      final wx = -livingHalfW + u * (livingHalfW * 2);
      final wy = -livingHalfD + v * (livingHalfD * 2);

      if (wx >= -1.48 && wx <= 1.38 && wy >= -1.18 && wy <= 1.08) {
        final ru = (wx + 1.48) / 2.86;
        final rv = (wy + 1.18) / 2.26;
        if (ru < 0.03 || ru > 0.97 || rv < 0.04 || rv > 0.96) {
          return e.rgb(172, 108, 72);
        }
        if (ru < 0.09 || ru > 0.91 || rv < 0.11 || rv > 0.89) {
          return e.rgb(242, 232, 206);
        }
        final gx = ((wx * 3.2) - (wx * 3.2).floor() - 0.5).abs();
        final gy = ((wy * 3.2) - (wy * 3.2).floor() - 0.5).abs();
        final diamond = gx + gy;
        if (diamond < 0.34) return e.rgb(58, 146, 140);
        if (diamond < 0.44) return e.rgb(236, 198, 118);
        final n = (e.noise(wx * 5.0, wy * 5.0) - 0.5) * 10.0;
        return e.rgb(198 + n, 108 + n, 76 + n);
      }

      const plankW = 0.26;
      final col = ((wx + livingHalfW) / plankW).floor();
      final fx = ((wx + livingHalfW) / plankW) - col;
      final stagger = (col.isEven ? 0.0 : 0.72);
      final fy =
          (((wy + livingHalfD + stagger) / 1.44) -
          ((wy + livingHalfD + stagger) / 1.44).floor());
      if (fx < 0.04 || fy < 0.025) return e.rgb(148, 106, 68);
      final toneShift = (col % 3 - 1) * 7.0;
      final grain = (e.noise(wx * 2.0, wy * 9.0) - 0.5) * 14.0;
      return e.rgb(
        204 + toneShift + grain,
        158 + toneShift * 0.8 + grain * 0.8,
        110 + toneShift * 0.6 + grain * 0.6,
      );
    },
    markGround: true,
  );
}

int _wallSurfaceColor(
  Town3dCanvasEngine e,
  double along,
  double z,
  double shadeBias,
) {
  if (z <= 0.18) {
    return TownRoom3dRenderer.shade(
      e,
      const [242, 236, 222],
      2.5 + shadeBias,
      along,
      z,
      0.04,
    );
  }
  if (z <= 2.60) {
    return TownRoom3dRenderer.shade(
      e,
      const [246, 236, 208],
      2.5 + shadeBias,
      along,
      z,
      0.08,
    );
  }
  return TownRoom3dRenderer.shade(
    e,
    const [174, 128, 86],
    2.4 + shadeBias,
    along,
    z,
    0.08,
  );
}

void _drawWalls(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const outerW = livingHalfW + livingWallT;
  const outerD = livingHalfD + livingWallT;
  const capColor = [164, 126, 94];
  const curbH = 0.10;

  if (e.cameraFacing(0, 1) > 0) {
    b.planeFace(
      [-livingHalfW, -livingHalfD, 0.0],
      [livingHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, livingWallH],
      (u, v, _, _) {
        final wx = -livingHalfW + u * (livingHalfW * 2);
        final z = v * livingWallH;
        if (wx >= 0.86 && wx <= 2.10 && z <= 2.18) return 0;
        return _wallSurfaceColor(e, wx, z, 0.05);
      },
    );
    b.planeFace([-outerW, -outerD, livingWallH], [outerW * 2, 0.0, 0.0], [
      0.0,
      livingWallT,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, 0.86, -livingHalfD, curbH, capColor);
    b.fastBlock(2.10, -outerD, 0.0, outerW, -livingHalfD, curbH, capColor);
  }

  if (e.cameraFacing(0, -1) > 0) {
    b.planeFace(
      [-livingHalfW, livingHalfD, 0.0],
      [livingHalfW * 2, 0.0, 0.0],
      [0.0, 0.0, livingWallH],
      (u, v, _, _) {
        final wx = -livingHalfW + u * (livingHalfW * 2);
        final z = v * livingWallH;
        if (wx >= -0.72 && wx <= 0.72 && z <= 2.12) return 0;
        return _wallSurfaceColor(e, wx, z, -0.10);
      },
    );
    b.planeFace([-outerW, livingHalfD, livingWallH], [outerW * 2, 0.0, 0.0], [
      0.0,
      livingWallT,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 3.0, u, v));
  } else {
    b.fastBlock(-outerW, livingHalfD, 0.0, -0.72, outerD, curbH, capColor);
    b.fastBlock(0.72, livingHalfD, 0.0, outerW, outerD, curbH, capColor);
  }

  if (e.cameraFacing(1, 0) > 0) {
    b.planeFace(
      [-livingHalfW, -livingHalfD, 0.0],
      [0.0, livingHalfD * 2, 0.0],
      [0.0, 0.0, livingWallH],
      (u, v, _, _) {
        final wy = -livingHalfD + u * (livingHalfD * 2);
        final z = v * livingWallH;
        if (wy >= -0.58 && wy <= 0.58 && z <= 2.12) return 0;
        return _wallSurfaceColor(e, wy, z, -0.25);
      },
    );
    b.planeFace([-outerW, -outerD, livingWallH], [livingWallT, 0.0, 0.0], [
      0.0,
      outerD * 2,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, -livingHalfW, -0.58, curbH, capColor);
    b.fastBlock(-outerW, 0.58, 0.0, -livingHalfW, outerD, curbH, capColor);
  }

  if (e.cameraFacing(-1, 0) > 0) {
    b.planeFace(
      [livingHalfW, -livingHalfD, 0.0],
      [0.0, livingHalfD * 2, 0.0],
      [0.0, 0.0, livingWallH],
      (u, v, _, _) {
        final wy = -livingHalfD + u * (livingHalfD * 2);
        final z = v * livingWallH;
        if ((wy >= -1.78 && wy <= -0.70 || wy >= 0.34 && wy <= 1.42) &&
            z <= 2.12) {
          return 0;
        }
        return _wallSurfaceColor(e, wy, z, -0.30);
      },
    );
    b.planeFace([livingHalfW, -outerD, livingWallH], [livingWallT, 0.0, 0.0], [
      0.0,
      outerD * 2,
      0.0,
    ], (u, v, _, _) => TownRoom3dRenderer.shade(e, capColor, 2.9, u, v));
  } else {
    b.fastBlock(livingHalfW, -outerD, 0.0, outerW, -1.78, curbH, capColor);
    b.fastBlock(livingHalfW, -0.70, 0.0, outerW, 0.34, curbH, capColor);
    b.fastBlock(livingHalfW, 1.42, 0.0, outerW, outerD, curbH, capColor);
  }
}

void _drawDoorwayFramesAndMats(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownTimeBlock block,
) {
  final northVisible = e.cameraFacing(0, 1) > 0;
  final southVisible = e.cameraFacing(0, -1) > 0;
  final westVisible = e.cameraFacing(1, 0) > 0;
  final eastVisible = e.cameraFacing(-1, 0) > 0;
  final isNight = block == TownTimeBlock.night;
  final isEvening = block == TownTimeBlock.evening;
  const jamb = [148, 100, 62];
  const cream = [242, 234, 218];

  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: 0.86,
    y0: -2.65,
    x1: 2.10,
    y1: -2.26,
    borderRgb: const [128, 108, 86],
    stripeA: const [184, 166, 128],
    stripeB: const [212, 194, 152],
  );
  if (northVisible) {
    b.planeFace(
      [0.86, -livingHalfD - 0.12, 0.0],
      [1.24, 0.0, 0.0],
      [0.0, 0.0, 2.18],
      (u, v, _, _) {
        if (v < 0.24) return e.rgb(186, 120, 86);
        if (v < 0.44) {
          return isNight ? e.rgb(34, 58, 44) : e.rgb(86, 152, 74);
        }
        if (isNight) return e.rgb(24, 38, 72);
        if (isEvening) return e.rgb(212, 146, 126);
        return e.rgb(e.lerp(178, 122, v), e.lerp(228, 196, v), 246);
      },
    );
    b.fastBlock(
      0.84,
      -livingHalfD - 0.04,
      0.0,
      0.92,
      -livingHalfD + 0.04,
      2.20,
      cream,
    );
    b.fastBlock(
      2.04,
      -livingHalfD - 0.04,
      0.0,
      2.12,
      -livingHalfD + 0.04,
      2.20,
      cream,
    );
    b.fastBlock(
      1.45,
      -livingHalfD - 0.04,
      0.0,
      1.51,
      -livingHalfD + 0.02,
      2.18,
      cream,
    );
    b.fastBlock(
      0.84,
      -livingHalfD - 0.04,
      2.12,
      2.12,
      -livingHalfD + 0.04,
      2.22,
      cream,
    );
    b.fastBlock(
      0.74,
      -livingHalfD + 0.02,
      0.28,
      0.94,
      -livingHalfD + 0.12,
      2.26,
      const [236, 222, 196],
    );
    b.fastBlock(
      2.02,
      -livingHalfD + 0.02,
      0.28,
      2.22,
      -livingHalfD + 0.12,
      2.26,
      const [236, 222, 196],
    );
  }

  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: -3.10,
    y0: -0.58,
    x1: -2.72,
    y1: 0.58,
  );
  if (westVisible) {
    b.planeFace(
      [-livingHalfW - 0.14, -0.58, 0.0],
      [0.0, 1.16, 0.0],
      [0.0, 0.0, 2.12],
      (u, v, _, _) {
        final light = .66 + .28 * math.sin(math.pi * u) * (1 - .35 * v);
        if (v < .19) return e.rgb(180 * light, 122 * light, 85 * light);
        if (v < .48 && u > .22) {
          return e.rgb(150 * light, 97 * light, 66 * light);
        }
        if (v < .52 && u > .19) {
          return e.rgb(242 * light, 215 * light, 180 * light);
        }
        return e.rgb(223 * light, 187 * light, 141 * light);
      },
    );
    b.fastBlock(
      -livingHalfW - 0.16,
      -0.64,
      0.0,
      -livingHalfW + 0.04,
      -0.54,
      2.16,
      jamb,
    );
    b.fastBlock(
      -livingHalfW - 0.16,
      0.54,
      0.0,
      -livingHalfW + 0.04,
      0.64,
      2.16,
      jamb,
    );
    b.fastBlock(
      -livingHalfW - 0.16,
      -0.64,
      2.08,
      -livingHalfW + 0.04,
      0.64,
      2.18,
      jamb,
    );
  }

  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: 2.72,
    y0: -1.78,
    x1: 3.10,
    y1: -0.70,
    borderRgb: const [128, 92, 66],
    stripeA: const [184, 138, 102],
    stripeB: const [214, 176, 136],
  );
  if (eastVisible) {
    b.planeFace(
      [livingHalfW + 0.14, -1.78, 0.0],
      [0.0, 1.08, 0.0],
      [0.0, 0.0, 2.12],
      (u, v, _, _) {
        if (v < 0.20) return e.rgb(166, 124, 84);
        return isNight ? e.rgb(66, 58, 76) : e.rgb(228, 206, 178);
      },
    );
    b.fastBlock(
      livingHalfW - 0.04,
      -1.84,
      0.0,
      livingHalfW + 0.16,
      -1.74,
      2.16,
      jamb,
    );
    b.fastBlock(
      livingHalfW - 0.04,
      -0.74,
      0.0,
      livingHalfW + 0.16,
      -0.64,
      2.16,
      jamb,
    );
    b.fastBlock(
      livingHalfW - 0.04,
      -1.84,
      2.08,
      livingHalfW + 0.16,
      -0.64,
      2.18,
      jamb,
    );
  }

  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: 2.72,
    y0: 0.34,
    x1: 3.10,
    y1: 1.42,
    borderRgb: const [78, 128, 126],
    stripeA: const [134, 194, 188],
    stripeB: const [176, 222, 214],
  );
  if (eastVisible) {
    b.planeFace(
      [livingHalfW + 0.14, 0.34, 0.0],
      [0.0, 1.08, 0.0],
      [0.0, 0.0, 2.12],
      (u, v, _, _) {
        if (v < 0.22) return e.rgb(168, 214, 206);
        final tile = ((u * 5).floor() + (v * 8).floor()).isEven;
        return tile ? e.rgb(196, 232, 226) : e.rgb(174, 218, 212);
      },
    );
    b.fastBlock(
      livingHalfW - 0.04,
      0.28,
      0.0,
      livingHalfW + 0.16,
      0.38,
      2.16,
      jamb,
    );
    b.fastBlock(
      livingHalfW - 0.04,
      1.38,
      0.0,
      livingHalfW + 0.16,
      1.48,
      2.16,
      jamb,
    );
    b.fastBlock(
      livingHalfW - 0.04,
      0.28,
      2.08,
      livingHalfW + 0.16,
      1.48,
      2.18,
      jamb,
    );
  }

  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: -0.72,
    y0: 2.26,
    x1: 0.72,
    y1: 2.65,
  );
  if (southVisible) {
    b.planeFace(
      [-0.72, livingHalfD + 0.14, 0.0],
      [1.44, 0.0, 0.0],
      [0.0, 0.0, 2.12],
      (u, v, _, _) {
        if (v < 0.20) return e.rgb(206, 134, 92);
        return isNight ? e.rgb(44, 52, 76) : e.rgb(236, 208, 168);
      },
    );
    const mahogany = [126, 66, 40];
    b.fastBlock(
      -0.78,
      livingHalfD - 0.04,
      0.0,
      -0.68,
      livingHalfD + 0.16,
      2.16,
      mahogany,
    );
    b.fastBlock(
      0.68,
      livingHalfD - 0.04,
      0.0,
      0.78,
      livingHalfD + 0.16,
      2.16,
      mahogany,
    );
    b.fastBlock(
      -0.78,
      livingHalfD - 0.04,
      2.08,
      0.78,
      livingHalfD + 0.16,
      2.18,
      mahogany,
    );
  }
}

void _drawSofaGeometry(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const oakLeg = [118, 78, 46];
  const fabric = [92, 138, 126];
  const cushion = [108, 156, 142];
  const armC = [84, 126, 116];
  for (final lx in const [-2.58, -1.14]) {
    for (final ly in const [-2.34, -1.70]) {
      TownRoom3dRenderer.drawFastDrum(e, b, lx, ly, 0.0, 0.14, 0.04, oakLeg);
    }
  }
  b.fastBlock(-2.68, -2.42, 0.14, -1.04, -1.62, 0.26, oakLeg);
  b.fastBlock(-2.68, -2.42, 0.26, -1.04, -2.18, 0.92, fabric);
  for (var i = 0; i < 3; i++) {
    final cx0 = -2.48 + i * 0.42;
    b.fastBlock(cx0 + 0.01, -2.18, 0.26, cx0 + 0.41, -1.62, 0.46, cushion);
  }
  b.fastBlock(-2.68, -2.40, 0.26, -2.48, -1.62, 0.68, armC);
  b.fastBlock(-1.24, -2.40, 0.26, -1.04, -1.62, 0.68, armC);
  b.turnedBox(-2.29, -2.07, 0.46, 0.63, 0.18, 0.075, 0.26, const [
    242,
    224,
    188,
  ]);
  b.turnedBox(-1.43, -2.07, 0.46, 0.63, 0.18, 0.075, -0.26, const [
    228,
    172,
    78,
  ]);
  b.shadowBox(-2.68, -2.42, -1.04, -1.62, 0.92, 0.26);
}

void _drawPortraitsGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> out,
) {
  final l = spec.floorSpace.toLayout(-1.85, -1.24);
  final stand = (x: l.x, y: l.y);
  final northVisible = e.cameraFacing(0, 1) > 0;
  if (northVisible) {
    const upper = [
      (id: 'ta_fh_living_brother', item: 'item_brother', wx: -2.38),
      (id: 'ta_fh_living_sister', item: 'item_sister', wx: -1.86),
      (id: 'ta_fh_living_baby', item: 'item_baby', wx: -1.34),
    ];
    const lower = [
      (id: 'ta_fh_living_mom', item: 'item_mom', wx: -2.38),
      (id: 'ta_fh_living_dad', item: 'item_dad', wx: -1.86),
      (id: 'ta_fh_living_family', item: 'item_family', wx: -1.34),
    ];
    for (final p in upper) {
      TownRoom3dRenderer.drawFramedPortrait(
        e,
        b,
        itemId: p.item,
        cx: p.wx,
        cy: -livingHalfD + 0.03,
        z0: 2.02,
        width: 0.40,
        height: 0.46,
        depth: 0.04,
      );
      out.add(
        Town3dHitTarget(
          id: p.id,
          touchAreaId: p.id,
          itemId: p.item,
          box: e.projectBox(
            (x: p.wx - 0.20, y: -livingHalfD, z: 2.02),
            (x: p.wx + 0.20, y: -livingHalfD + 0.06, z: 2.48),
          ),
          worldCenter: (x: p.wx, y: -livingHalfD + 0.03, z: 2.24),
          standPoint: stand,
          smallThreshold: 22.0 * (spec.scale / 46.0),
        ),
      );
    }
    for (final p in lower) {
      TownRoom3dRenderer.drawFramedPortrait(
        e,
        b,
        itemId: p.item,
        cx: p.wx,
        cy: -livingHalfD + 0.03,
        z0: 1.40,
        width: 0.40,
        height: 0.48,
        depth: 0.04,
      );
      out.add(
        Town3dHitTarget(
          id: p.id,
          touchAreaId: p.id,
          itemId: p.item,
          box: e.projectBox(
            (x: p.wx - 0.20, y: -livingHalfD, z: 1.40),
            (x: p.wx + 0.20, y: -livingHalfD + 0.06, z: 1.88),
          ),
          worldCenter: (x: p.wx, y: -livingHalfD + 0.03, z: 1.64),
          standPoint: stand,
          smallThreshold: 22.0 * (spec.scale / 46.0),
        ),
      );
    }
    return;
  }

  b.fastBlock(-2.82, -2.60, 0.0, -1.12, -2.38, 0.94, const [148, 102, 62]);
  b.fastBlock(-2.84, -2.62, 0.90, -1.10, -2.36, 0.94, const [178, 126, 78]);
  const ledgeItems = [
    (id: 'ta_fh_living_brother', item: 'item_brother', wx: -2.68),
    (id: 'ta_fh_living_sister', item: 'item_sister', wx: -2.40),
    (id: 'ta_fh_living_baby', item: 'item_baby', wx: -2.12),
    (id: 'ta_fh_living_mom', item: 'item_mom', wx: -1.84),
    (id: 'ta_fh_living_dad', item: 'item_dad', wx: -1.56),
    (id: 'ta_fh_living_family', item: 'item_family', wx: -1.28),
  ];
  for (final p in ledgeItems) {
    TownRoom3dRenderer.drawFramedPortrait(
      e,
      b,
      itemId: p.item,
      cx: p.wx,
      cy: -2.50,
      z0: 0.94,
      width: 0.24,
      height: 0.34,
      depth: 0.04,
      freestanding: true,
    );
    out.add(
      Town3dHitTarget(
        id: p.id,
        touchAreaId: p.id,
        itemId: p.item,
        box: e.projectBox(
          (x: p.wx - 0.12, y: -2.54, z: 0.94),
          (x: p.wx + 0.12, y: -2.46, z: 1.28),
        ),
        worldCenter: (x: p.wx, y: -2.50, z: 1.10),
        standPoint: stand,
        smallThreshold: 22.0 * (spec.scale / 46.0),
      ),
    );
  }
}

void _drawStudyDeskGeometry(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const legOak = [128, 84, 48];
  const bodyOak = [156, 108, 66];
  const topOak = [188, 136, 86];
  const brass = [224, 186, 84];
  for (final lx in const [-0.64, 0.64]) {
    for (final ly in const [-2.48, -1.90]) {
      b.fastBlock(
        lx - 0.03,
        ly - 0.03,
        0.0,
        lx + 0.03,
        ly + 0.03,
        0.72,
        legOak,
      );
    }
  }
  b.fastBlock(-0.68, -2.50, 0.54, 0.68, -1.86, 0.72, bodyOak);
  b.fastBlock(-0.62, -1.86, 0.57, -0.02, -1.83, 0.69, const [172, 122, 76]);
  b.fastBlock(0.04, -1.86, 0.57, 0.62, -1.83, 0.69, const [172, 122, 76]);
  b.fastBlock(-0.35, -1.83, 0.62, -0.29, -1.80, 0.65, brass);
  b.fastBlock(0.30, -1.83, 0.62, 0.36, -1.80, 0.65, brass);
  b.fastBlock(-0.70, -2.54, 0.72, 0.70, -1.84, livingDeskTopZ, topOak);
  b.shadowBox(-0.70, -2.54, 0.70, -1.84, livingDeskTopZ, 0.22);
}

void _drawCoffeeTableAndPhone(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const legOak = [128, 84, 48];
  const shelfOak = [156, 108, 66];
  const topOak = [192, 138, 88];
  for (final lx in const [-1.08, 0.26]) {
    for (final ly in const [-0.66, 0.16]) {
      b.fastBlock(
        lx - 0.035,
        ly - 0.035,
        0.0,
        lx + 0.035,
        ly + 0.035,
        livingCoffeeTableTopZ - 0.06,
        legOak,
      );
    }
  }
  b.fastBlock(-1.08, -0.66, 0.16, 0.26, 0.16, 0.21, shelfOak);
  b.fastBlock(
    -1.16,
    -0.74,
    livingCoffeeTableTopZ - 0.06,
    0.34,
    0.24,
    livingCoffeeTableTopZ,
    topOak,
  );
  b.shadowBox(-1.16, -0.74, 0.34, 0.24, livingCoffeeTableTopZ, 0.22);

  const cx = -0.88;
  const cy = -0.28;
  b.turnedBox(
    cx,
    cy,
    livingCoffeeTableTopZ,
    livingCoffeeTableTopZ + 0.036,
    0.105,
    0.17,
    0.35,
    const [44, 50, 62],
    (s, t, z, face) {
      if (face != 'top') return 0;
      if (s.abs() > 0.092 || t.abs() > 0.154) return e.rgb(52, 58, 72);
      if (s.abs() > 0.084 || t.abs() > 0.142) return e.rgb(20, 24, 32);
      if (t < -0.118 && s.abs() < 0.028) return e.rgb(18, 22, 30);
      if (t > 0.118 && t < 0.130 && s.abs() < 0.036) {
        return e.rgb(244, 248, 255);
      }
      if (t > -0.085 && t < -0.025 && s > -0.062 && s < -0.012) {
        return e.rgb(246, 98, 92);
      }
      if (t > -0.085 && t < -0.025 && s > 0.012 && s < 0.062) {
        return e.rgb(250, 206, 68);
      }
      if (t > 0.005 && t < 0.065 && s > -0.062 && s < -0.012) {
        return e.rgb(78, 198, 122);
      }
      if (t > 0.005 && t < 0.065 && s > 0.012 && s < 0.062) {
        return e.rgb(248, 244, 232);
      }
      final v = ((t + 0.142) / 0.284).clamp(0.0, 1.0);
      return e.rgb(
        e.lerp(132, 68, v),
        e.lerp(214, 152, v),
        e.lerp(252, 228, v),
      );
    },
  );
}

void _drawTvConsoleAndScreen(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const walnut = [118, 76, 46];
  const walnutTop = [148, 98, 62];
  const bezel = [42, 46, 54];
  const standMetal = [68, 74, 82];
  b.fastBlock(-2.96, 0.96, 0.0, -2.28, 2.14, 0.10, const [86, 56, 36]);
  b.fastBlock(-2.96, 0.96, 0.10, -2.28, 2.14, 0.56, walnut);
  b.fastBlock(-2.96, 0.96, 0.56, -2.28, 2.14, livingTvConsoleTopZ, walnutTop);
  b.shadowBox(-2.96, 0.96, -2.28, 2.14, livingTvConsoleTopZ, 0.22);
  b.fastBlock(
    -2.72,
    1.44,
    livingTvConsoleTopZ,
    -2.56,
    1.66,
    livingTvConsoleTopZ + 0.08,
    standMetal,
  );
  b.fastBlock(
    -2.82,
    1.12,
    livingTvConsoleTopZ + 0.08,
    -2.46,
    1.98,
    1.38,
    bezel,
  );

  int screenPixel(double u, double v) {
    if (u < 0.05 || u > 0.95 || v < 0.12 || v > 0.93) {
      return e.rgb(46, 50, 58);
    }
    if (v < 0.16) return e.rgb(86, 94, 104);
    final sheen = (u - v).abs() < 0.14;
    return sheen ? e.rgb(58, 92, 114) : e.rgb(30, 44, 58);
  }

  if (e.cameraFacing(1, 0) > 0) {
    b.planeFace([-2.452, 1.12, livingTvConsoleTopZ + 0.08], [0.0, 0.86, 0.0], [
      0.0,
      0.0,
      0.68,
    ], (u, v, _, _) => screenPixel(u, v));
  }
  if (e.cameraFacing(-1, 0) > 0) {
    b.planeFace([-2.828, 1.98, livingTvConsoleTopZ + 0.08], [0.0, -0.86, 0.0], [
      0.0,
      0.0,
      0.68,
    ], (u, v, _, _) => screenPixel(u, v));
  }
}
