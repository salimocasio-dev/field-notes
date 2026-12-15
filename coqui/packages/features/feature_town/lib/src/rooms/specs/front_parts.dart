import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_room_3d.dart';

const double _halfW = 3.0;
const double _halfD = 2.6;
const double _wallH = 2.75;
const double _wallT = 0.18;
const double _sideTableTopZ = 0.76;

const double _wx0 = -2.42;
const double _wx1 = -1.24;
const double _wz0 = 1.05;
const double _wz1 = 2.20;

/// Whether V3 side-table full drinks replace the water bottle & empty glass.
bool isFrontV3DrinksActive(Map<String, String> propStates) =>
    propStates['porch_v3_drinks'] == 'true' ||
    propStates['porch_water_bottle'] == 'hidden';

/// Whether the umbrella resting on Mami's chair should be visible & clickable.
bool isFrontChairUmbrellaVisible(Map<String, String> propStates) =>
    propStates['porch_umbrella'] == 'on_chair';

/// Whether the empty glass resting on Mami's chair should be visible & clickable.
bool isFrontChairEmptyGlassVisible(Map<String, String> propStates) =>
    propStates['porch_chair_empty_glass'] == 'on_chair';

/// Static geometry hook for `family_house_front` (floor, facade, porch rails, table, pots).
void drawFrontPorchGeometry(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
) {
  _drawFloor(e, b);
  TownRoom3dRenderer.drawSlabSides(
    e,
    b,
    halfW: _halfW,
    halfD: _halfD,
    wallT: _wallT,
    frontColor: const [128, 92, 68],
    sideColor: const [114, 82, 60],
    marginTone: const [96, 86, 68],
  );
  _drawArchitecture(e, b);
  _drawStaticFurniture(e, b);
}

/// Per-frame dynamic pre-actor hook for `family_house_front` (door, window, plants, drinks).
void drawFrontPorchPreActors(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
) {
  final northVisible = e.cameraFacing(0, 1) > 0;

  final doorOpen = propStates.containsKey('porch_door')
      ? propStates['porch_door'] == 'open'
      : activeFlags.contains('family_front_door_open');
  if (northVisible) {
    if (!doorOpen) {
      b.planeFace(
        [-0.62, -_halfD - 0.02, 0.0],
        [1.24, 0.0, 0.0],
        [0.0, 0.0, 2.13],
        (u, v, _, _) {
          if (v > 0.82) {
            final mullion = (u - 0.5).abs() < 0.04 || v > 0.96 || v < 0.85;
            return mullion ? e.rgb(240, 232, 214) : e.rgb(198, 224, 238);
          }
          final panel =
              ((u > 0.14 && u < 0.44) || (u > 0.56 && u < 0.86)) &&
              ((v > 0.10 && v < 0.36) || (v > 0.44 && v < 0.74));
          final c = panel ? const [116, 60, 36] : const [140, 74, 44];
          return TownRoom3dRenderer.shade(e, c, 2.3, u * 4, v * 4, 0.08);
        },
        cacheKey: 'fh_front_door_closed|${bake.corner.name}',
      );
      b.fastBlock(
        0.42,
        -_halfD - 0.01,
        0.96,
        0.49,
        -_halfD + 0.05,
        1.04,
        const [226, 188, 82],
      );
    } else {
      b.planeFace(
        [-0.80, -_halfD - 0.16, 0.0],
        [1.60, 0.0, 0.0],
        [0.0, 0.0, 2.13],
        (u, v, _, _) {
          if (v < 0.08) return e.rgb(196, 154, 102);
          final glow = 0.86 + 0.14 * (1.0 - v);
          return e.rgb(252 * glow, 214 * glow, 134 * glow);
        },
        cacheKey: 'fh_front_door_open|${bake.corner.name}',
      );
      b.fastBlock(
        -0.62,
        -_halfD - 0.50,
        0.02,
        -0.54,
        -_halfD - 0.02,
        2.10,
        const [124, 68, 42],
      );
      b.fastBlock(
        -0.54,
        -_halfD - 0.44,
        0.96,
        -0.51,
        -_halfD - 0.38,
        1.04,
        const [226, 188, 82],
      );
    }
  } else if (doorOpen) {
    b.planeFace([-0.56, -2.54, 0.03], [1.12, 0.0, 0.0], [0.0, 0.40, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final f = 1.0 - v * 0.4;
      return e.rgb(248 * f, 206 * f, 122 * f);
    }, cacheKey: 'fh_front_door_floor_glow|${bake.corner.name}');
  }

  if (northVisible) {
    final shutterState = propStates['porch_shutters'];
    final shuttersClosed = shutterState != null
        ? (shutterState == 'closed' || shutterState == 'wrong_reset')
        : activeFlags.contains('porch_shutters_closed');
    _drawDynamicWindowAndShutters(
      e,
      b,
      bake,
      shuttersClosed: shuttersClosed,
      windowGuestSprite: windowGuestSprite,
    );
  }

  bool isDrooping(String id) => propStates.containsKey(id)
      ? propStates[id] == 'drooping'
      : activeFlags.contains('porch_plant_${id}_drooping');

  _drawDynamicPlantWindowBox(e, drooping: isDrooping('plant_window_box'));
  _drawDynamicPlantBigPlanter(e, drooping: isDrooping('plant_big_planter'));
  _drawDynamicPottedPlant(
    e,
    wx: -2.64,
    wy: -1.98,
    drooping: isDrooping('plant_small_pot_1'),
  );
  _drawDynamicPottedPlant(
    e,
    wx: 1.48,
    wy: 0.55,
    drooping: isDrooping('plant_small_pot_2'),
  );

  final v3Drinks = isFrontV3DrinksActive(propStates);
  final glassState = v3Drinks
      ? (propStates['porch_chair_empty_glass'] == 'on_table' ? 'empty' : 'held')
      : propStates['porch_water_glass'];
  final glassHeld = glassState != null
      ? glassState == 'held'
      : activeFlags.contains('porch_thing_held_porch_water_glass');
  if (!glassHeld) {
    final hasWater = glassState != null
        ? glassState == 'water'
        : activeFlags.contains('porch_water_glass_water');
    _drawDynamicGlass(
      e,
      b,
      wx: 1.56,
      wy: -1.12,
      z0: _sideTableTopZ,
      liquidRgb: hasWater ? const [46, 158, 242] : null,
    );
  }
  if (v3Drinks) {
    // V3 side table holds a full blue water glass and a full orange juice glass
    // (zero bottle), each hidden individually via `porch_table_water` /
    // `porch_table_juice`.
    if (propStates['porch_table_water'] != 'hidden') {
      _drawDynamicGlass(
        e,
        b,
        wx: 2.06,
        wy: -1.18,
        z0: _sideTableTopZ,
        liquidRgb: const [46, 158, 242],
      );
    }
    if (propStates['porch_table_juice'] != 'hidden') {
      _drawDynamicGlass(
        e,
        b,
        wx: 1.80,
        wy: -0.60,
        z0: _sideTableTopZ,
        liquidRgb: const [255, 148, 18],
        meniscusRgb: const [255, 206, 86],
      );
    }
  } else {
    final juiceState = propStates['porch_mama_juice'];
    final juiceHeld = juiceState != null
        ? juiceState == 'held'
        : activeFlags.contains('porch_thing_held_porch_mama_juice');
    if (!juiceHeld) {
      final List<int>? juiceRgb;
      if (juiceState != null) {
        juiceRgb = switch (juiceState) {
          'water' => const [46, 158, 242],
          'empty' => null,
          _ => const [255, 148, 18],
        };
      } else if (activeFlags.contains('porch_mama_juice_water')) {
        juiceRgb = const [46, 158, 242];
      } else if (activeFlags.contains('porch_mama_juice_empty')) {
        juiceRgb = null;
      } else {
        juiceRgb = const [255, 148, 18];
      }
      final isOrangeJuice = juiceRgb != null && juiceRgb[0] == 255;
      _drawDynamicGlass(
        e,
        b,
        wx: 1.80,
        wy: -0.60,
        z0: _sideTableTopZ,
        liquidRgb: juiceRgb,
        meniscusRgb: isOrangeJuice ? const [255, 206, 86] : null,
      );
    }

    final bottleState = propStates['porch_water_bottle'];
    final bottleHeld = bottleState != null
        ? bottleState == 'held'
        : activeFlags.contains('porch_thing_held_porch_water_bottle');
    if (!bottleHeld) {
      final int poursLeft;
      if (bottleState != null && bottleState.startsWith('pours:')) {
        poursLeft = (int.tryParse(bottleState.substring(6)) ?? 3).clamp(0, 3);
      } else if (activeFlags.contains('porch_water_pours_0')) {
        poursLeft = 0;
      } else if (activeFlags.contains('porch_water_pours_1')) {
        poursLeft = 1;
      } else if (activeFlags.contains('porch_water_pours_2')) {
        poursLeft = 2;
      } else {
        poursLeft = 3;
      }
      _drawDynamicWaterBottle(
        e,
        b,
        wx: 2.06,
        wy: -1.18,
        z0: _sideTableTopZ,
        poursLeft: poursLeft,
      );
    }
  }

  // Quest 14 chair props on Mami's chair (umbrella / empty glass).
  if (isFrontChairUmbrellaVisible(propStates)) {
    _drawChairUmbrella(e, b, wx: 0.90, wy: -0.96, z0: 0.44);
  }
  if (isFrontChairEmptyGlassVisible(propStates)) {
    _drawDynamicGlass(e, b, wx: 0.90, wy: -0.74, z0: 0.44, liquidRgb: null);
  }
}

void _drawChairUmbrella(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required double wx,
  required double wy,
  required double z0,
}) {
  const canopy = [214, 78, 76];
  const canopyStripe = [244, 230, 198];
  const handle = [126, 82, 48];
  b.fastBlock(
    wx - 0.14,
    wy - 0.06,
    z0,
    wx + 0.10,
    wy + 0.06,
    z0 + 0.08,
    canopy,
  );
  b.fastBlock(
    wx - 0.08,
    wy - 0.05,
    z0 + 0.04,
    wx + 0.04,
    wy + 0.05,
    z0 + 0.10,
    canopyStripe,
  );
  b.fastBlock(
    wx + 0.10,
    wy - 0.03,
    z0 + 0.02,
    wx + 0.18,
    wy + 0.03,
    z0 + 0.08,
    handle,
  );
}

void _drawDynamicWindowAndShutters(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake, {
  required bool shuttersClosed,
  required Sprite? windowGuestSprite,
}) {
  const teal = [56, 144, 138];
  const tealDark = [38, 104, 98];
  const tealLight = [84, 174, 168];
  const seamDark = [28, 62, 60];
  final wcx = (_wx0 + _wx1) * 0.5;

  final isNight = bake.block == TownTimeBlock.night;
  final isEvening = bake.block == TownTimeBlock.evening;

  if (shuttersClosed) {
    b.fastBlock(
      _wx0,
      -_halfD - 0.04,
      _wz0,
      wcx - 0.015,
      -_halfD + 0.05,
      _wz1,
      teal,
    );
    b.fastBlock(
      wcx + 0.015,
      -_halfD - 0.04,
      _wz0,
      _wx1,
      -_halfD + 0.05,
      _wz1,
      teal,
    );
    b.fastBlock(
      wcx - 0.015,
      -_halfD - 0.03,
      _wz0,
      wcx + 0.015,
      -_halfD + 0.06,
      _wz1,
      seamDark,
    );
    for (var sz = _wz0 + 0.12; sz <= _wz1 - 0.10; sz += 0.14) {
      b.fastBlock(
        _wx0 + 0.06,
        -_halfD - 0.02,
        sz,
        wcx - 0.06,
        -_halfD + 0.06,
        sz + 0.03,
        tealDark,
      );
      b.fastBlock(
        _wx0 + 0.06,
        -_halfD - 0.02,
        sz + 0.03,
        wcx - 0.06,
        -_halfD + 0.06,
        sz + 0.05,
        tealLight,
      );
      b.fastBlock(
        wcx + 0.06,
        -_halfD - 0.02,
        sz,
        _wx1 - 0.06,
        -_halfD + 0.06,
        sz + 0.03,
        tealDark,
      );
      b.fastBlock(
        wcx + 0.06,
        -_halfD - 0.02,
        sz + 0.03,
        _wx1 - 0.06,
        -_halfD + 0.06,
        sz + 0.05,
        tealLight,
      );
    }
    return;
  }

  b.planeFace(
    [_wx0, -_halfD - 0.10, _wz0],
    [_wx1 - _wx0, 0.0, 0.0],
    [0.0, 0.0, _wz1 - _wz0],
    (u, v, _, _) {
      if (isNight) return e.rgb(198, 154, 96);
      if (isEvening) return e.rgb(232, 184, 128);
      final warm = 0.84 + 0.16 * (1.0 - v);
      return e.rgb(238 * warm, 212 * warm, 166 * warm);
    },
    cacheKey: 'fh_front_win_open|${bake.corner.name}|${bake.block.name}',
  );

  if (windowGuestSprite != null &&
      (bake.corner == TownRoomCorner.se || bake.corner == TownRoomCorner.sw)) {
    Town3dSpecRoomScene.blitWindowGuestInQuad(
      e,
      windowGuestSprite,
      minX: _wx0 + 0.04,
      maxX: _wx1 - 0.04,
      y: -_halfD - 0.07,
      minZ: _wz0 + 0.04,
      maxZ: _wz1 - 0.04,
    );
  }

  // Two teal shutters swung open on the left & right flanks, aligned with hit boxes.
  for (final sx0 in [_wx0 - 0.34, _wx1 + 0.04]) {
    b.fastBlock(
      sx0,
      -_halfD - 0.02,
      _wz0,
      sx0 + 0.30,
      -_halfD + 0.05,
      _wz1,
      teal,
    );
    for (var sz = _wz0 + 0.14; sz <= _wz1 - 0.12; sz += 0.16) {
      b.fastBlock(
        sx0 + 0.04,
        -_halfD - 0.01,
        sz,
        sx0 + 0.26,
        -_halfD + 0.06,
        sz + 0.03,
        tealDark,
      );
    }
  }
}

void _drawDynamicPlantWindowBox(
  Town3dCanvasEngine e, {
  required bool drooping,
}) {
  final soil = drooping ? const [166, 146, 114] : const [72, 48, 34];
  Town3dCanvasBuilder(e)
      .fastBlock(-2.36, -2.52, 0.34, -1.30, -2.38, 0.40, soil);
  for (var i = 0; i < 4; i++) {
    final fx = -2.22 + i * 0.26;
    if (drooping) {
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.47, 0.09, (nx, ny, nz) {
        final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(142 * l, 144 * l, 66 * l);
      });
    } else {
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.44, 0.52, 0.12, (nx, ny, nz) {
        final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(54 * l, 158 * l, 58 * l);
      });
      final petal = i.isEven ? const [244, 88, 124] : const [250, 202, 58];
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.63, 0.065, (_, _, nz) {
        final l = 0.72 + 0.28 * nz;
        return e.rgb(petal[0] * l, petal[1] * l, petal[2] * l);
      });
    }
  }
}

void _drawDynamicPlantBigPlanter(
  Town3dCanvasEngine e, {
  required bool drooping,
}) {
  final soil = drooping ? const [168, 148, 116] : const [70, 46, 32];
  Town3dCanvasBuilder(e).fastBlock(-2.76, 0.46, 0.36, -2.20, 1.54, 0.42, soil);
  for (final gy in const [0.64, 0.98, 1.34]) {
    if (drooping) {
      TownRoom3dRenderer.drawFastSphere(e, -2.48, gy, 0.44, 0.18, (nx, ny, nz) {
        final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(138 * l, 140 * l, 64 * l);
      });
    } else {
      TownRoom3dRenderer.drawFastSphere(e, -2.48, gy, 0.58, 0.22, (nx, ny, nz) {
        final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(52 * l, 156 * l, 58 * l);
      });
      TownRoom3dRenderer.drawFastSphere(e, -2.42, gy - 0.06, 0.76, 0.095, (
        _,
        _,
        nz,
      ) {
        final l = 0.72 + 0.28 * nz;
        return e.rgb(246 * l, 82 * l, 112 * l);
      });
      TownRoom3dRenderer.drawFastSphere(e, -2.56, gy + 0.08, 0.72, 0.085, (
        _,
        _,
        nz,
      ) {
        final l = 0.72 + 0.28 * nz;
        return e.rgb(252 * l, 202 * l, 58 * l);
      });
    }
  }
}

void _drawDynamicPottedPlant(
  Town3dCanvasEngine e, {
  required double wx,
  required double wy,
  required bool drooping,
}) {
  if (drooping) {
    TownRoom3dRenderer.drawFastSphere(e, wx, wy, 0.42, 0.15, (nx, ny, nz) {
      final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
      return e.rgb(140 * l, 142 * l, 66 * l);
    });
    return;
  }
  TownRoom3dRenderer.drawFastSphere(e, wx, wy, 0.52, 0.19, (nx, ny, nz) {
    final l = 0.62 + 0.38 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
    return e.rgb(50 * l, 158 * l, 60 * l);
  });
  TownRoom3dRenderer.drawFastSphere(e, wx - 0.05, wy - 0.04, 0.68, 0.075, (
    _,
    _,
    nz,
  ) {
    final l = 0.72 + 0.28 * nz;
    return e.rgb(232 * l, 84 * l, 176 * l);
  });
  TownRoom3dRenderer.drawFastSphere(e, wx + 0.06, wy + 0.05, 0.66, 0.07, (
    _,
    _,
    nz,
  ) {
    final l = 0.72 + 0.28 * nz;
    return e.rgb(252 * l, 204 * l, 60 * l);
  });
}

void _drawDynamicGlass(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required double wx,
  required double wy,
  required double z0,
  required List<int>? liquidRgb,
  List<int>? meniscusRgb,
}) {
  void drum(double a, double c, double r, List<int> rgb) =>
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, z0 + a, z0 + c, r, rgb);
  drum(0.0, 0.05, 0.11, const [136, 178, 200]);
  final bodyRgb = liquidRgb ?? const [196, 230, 246];
  if (meniscusRgb != null) {
    drum(0.04, 0.26, 0.115, bodyRgb);
    drum(0.26, 0.29, 0.115, meniscusRgb);
    drum(0.29, 0.33, 0.12, const [238, 248, 255]);
  } else {
    drum(0.04, 0.28, 0.115, bodyRgb);
    drum(0.28, 0.33, 0.12, const [236, 248, 255]);
  }
}

void _drawDynamicWaterBottle(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b, {
  required double wx,
  required double wy,
  required double z0,
  required int poursLeft,
}) {
  const glassShell = [206, 232, 246];
  const bodyH = 0.34;
  final fillRatio = (poursLeft / 3.0).clamp(0.0, 1.0);
  final fillTop = z0 + 0.02 + (bodyH - 0.02) * fillRatio;
  void drum(double a, double c, double r, List<int> rgb) =>
      TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, a, c, r, rgb);

  if (fillRatio > 0) drum(z0, fillTop, 0.12, const [40, 148, 238]);
  if (fillRatio < 1.0) {
    drum(fillRatio > 0 ? fillTop : z0, z0 + bodyH, 0.118, glassShell);
  }
  drum(z0 + 0.34, z0 + 0.40, 0.092, glassShell);
  drum(z0 + 0.40, z0 + 0.48, 0.056, const [218, 238, 250]);
  drum(z0 + 0.48, z0 + 0.56, 0.062, const [26, 98, 204]);
}

void _drawFloor(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  b.planeFace(
    [-_halfW, -_halfD, 0.0],
    [_halfW * 2, 0.0, 0.0],
    [0.0, _halfD * 2, 0.0],
    (u, v, _, _) {
      final wx = -_halfW + u * (_halfW * 2);
      final wy = -_halfD + v * (_halfD * 2);
      if (wy < -0.35) {
        if (wy >= -0.43) return e.rgb(218, 202, 178);
        const tile = 0.56;
        final tx = ((wx + _halfW) / tile).floor();
        final ty = ((wy + _halfD) / tile).floor();
        final fx = ((wx + _halfW) / tile) - tx;
        final fy = ((wy + _halfD) / tile) - ty;
        if (fx < 0.04 || fy < 0.04) return e.rgb(166, 134, 108);
        final isTerra = ((tx + ty) & 1) == 0;
        final base = isTerra ? const [206, 122, 86] : const [242, 228, 198];
        final n = (e.noise(wx * 2.5, wy * 2.5) - 0.5) * 12.0;
        return e.rgb(base[0] + n, base[1] + n, base[2] + n);
      }
      if (wy >= 2.15) {
        final joint = ((wx + _halfW) % 1.2).abs() < 0.03 || wy < 2.19;
        if (joint) return e.rgb(184, 178, 166);
        final n = (e.noise(wx * 3.0, wy * 3.0) - 0.5) * 10.0;
        return e.rgb(212 + n, 206 + n, 194 + n);
      }
      if (wx.abs() <= 0.88) {
        if (wx.abs() >= 0.82) return e.rgb(186, 172, 148);
        const st = 0.58;
        final sx = ((wx + 0.88) / st).floor();
        final sy = ((wy + 0.35) / st).floor();
        final fx = ((wx + 0.88) / st) - sx;
        final fy = ((wy + 0.35) / st) - sy;
        if (fx < 0.045 || fy < 0.045) return e.rgb(174, 160, 136);
        final n = (e.noise(wx * 2.8, wy * 2.8) - 0.5) * 14.0;
        return e.rgb(226 + n, 214 + n, 192 + n);
      }
      final n = (e.noise(wx * 4.2, wy * 4.2) - 0.5) * 20.0;
      final tuft = ((wx * 5).floor() + (wy * 5).floor()).isEven ? 4.0 : -4.0;
      return e.rgb(98 + n + tuft, 162 + n + tuft, 74 + n * 0.6);
    },
    markGround: true,
  );
  b.fastBlock(
    -_halfW,
    -0.40,
    0.0,
    _halfW,
    -0.34,
    0.04,
    const [204, 188, 162],
    null,
    Town3dDrawLayer.floor,
  );
}

void _drawArchitecture(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const outerW = _halfW + _wallT;
  const outerD = _halfD + _wallT;
  const capColor = [174, 134, 98];
  const cream = [242, 232, 212];
  const coral = [238, 186, 142];
  final northVisible = e.cameraFacing(0, 1) > 0;
  final westVisible = e.cameraFacing(1, 0) > 0;
  final eastVisible = e.cameraFacing(-1, 0) > 0;

  if (northVisible) {
    b.planeFace(
      [-_halfW, -_halfD, 0.0],
      [_halfW * 2, 0.0, 0.0],
      [0.0, 0.0, _wallH],
      (u, v, _, _) {
        final wx = -_halfW + u * (_halfW * 2);
        final z = v * _wallH;
        if (wx >= -0.64 && wx <= 0.64 && z <= 2.15) return 0;
        if (wx >= _wx0 && wx <= _wx1 && z >= _wz0 && z <= _wz1) return 0;
        if (z <= 0.85) {
          return TownRoom3dRenderer.shade(e, cream, 2.5, wx, z, 0.06);
        }
        if (z <= 0.92) return e.rgb(218, 206, 184);
        return TownRoom3dRenderer.shade(e, coral, 2.6, wx, z, 0.10);
      },
    );
    b.planeFace(
      [-_halfW, -outerD - 0.14, 2.42],
      [_halfW * 2, 0.0, 0.0],
      [0.0, 0.44, 0.40],
      (u, v, _, _) {
        final barrel = ((u * 26).floor() & 1) == 0;
        final tone = barrel ? const [198, 102, 68] : const [174, 84, 54];
        return TownRoom3dRenderer.shade(
          e,
          tone,
          2.6 + v * 0.6,
          u * 10,
          v * 4,
          0.12,
        );
      },
    );
    b.fastBlock(-_halfW, -outerD, 2.42, _halfW, -_halfD, 2.52, const [
      228,
      214,
      190,
    ]);

    b.fastBlock(-0.72, -_halfD - 0.04, 0.0, -0.62, -_halfD + 0.04, 2.22, cream);
    b.fastBlock(0.62, -_halfD - 0.04, 0.0, 0.72, -_halfD + 0.04, 2.22, cream);
    b.fastBlock(-0.72, -_halfD - 0.04, 2.13, 0.72, -_halfD + 0.04, 2.24, cream);

    b.fastBlock(
      _wx0 - 0.04,
      -_halfD - 0.05,
      _wz0 - 0.04,
      _wx1 + 0.04,
      -_halfD + 0.02,
      _wz0 + 0.04,
      cream,
    );
    b.fastBlock(
      _wx0 - 0.04,
      -_halfD - 0.05,
      _wz1 - 0.04,
      _wx1 + 0.04,
      -_halfD + 0.02,
      _wz1 + 0.04,
      cream,
    );
    b.fastBlock(
      _wx0 - 0.04,
      -_halfD - 0.05,
      _wz0,
      _wx0 + 0.04,
      -_halfD + 0.02,
      _wz1,
      cream,
    );
    b.fastBlock(
      _wx1 - 0.04,
      -_halfD - 0.05,
      _wz0,
      _wx1 + 0.04,
      -_halfD + 0.02,
      _wz1,
      cream,
    );
  } else {
    b.fastBlock(-outerW, -outerD, 0.0, -0.64, -_halfD, 0.14, capColor);
    b.fastBlock(0.64, -outerD, 0.0, outerW, -_halfD, 0.14, capColor);
  }

  b.fastBlock(-2.42, -2.56, 0.0, -1.24, -2.34, 0.34, const [184, 96, 64]);
  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: -0.64,
    y0: -2.56,
    x1: 0.64,
    y1: -2.14,
  );

  void drawPorchRail(double x0, double x1, bool tall) {
    final topZ = tall ? 0.72 : 0.22;
    b.fastBlock(x0, -2.50, 0.0, x1, -0.35, 0.12, cream);
    if (!tall) return;
    b.fastBlock(x0, -2.50, 0.64, x1, -0.35, topZ, cream);
    for (var by = -2.30; by <= -0.55; by += 0.30) {
      b.fastBlock(
        x0 + 0.03,
        by - 0.03,
        0.12,
        x1 - 0.03,
        by + 0.03,
        0.64,
        cream,
      );
    }
  }

  drawPorchRail(-outerW, -_halfW, !westVisible);
  drawPorchRail(_halfW, outerW, !eastVisible);

  const postCap = [186, 98, 66];
  b.fastBlock(-2.98, -0.56, 0.0, -2.74, -0.32, 0.88, cream);
  b.fastBlock(-3.00, -0.58, 0.88, -2.72, -0.30, 0.96, postCap);
  b.fastBlock(2.74, -0.56, 0.0, 2.98, -0.32, 0.88, cream);
  b.fastBlock(2.72, -0.58, 0.88, 3.00, -0.30, 0.96, postCap);

  // Make the long edging contact each part of the porch locally.
  for (final (y0, y1) in const [(-0.35, 0.46), (0.46, 1.54), (1.54, outerD)]) {
    const trim = [212, 198, 174];
    b.fastBlock(-outerW, y0, 0.0, -_halfW, y1, 0.16, trim);
    b.fastBlock(_halfW, y0, 0.0, outerW, y1, 0.16, trim);
  }

  for (final gx in const [-1.04, 1.04]) {
    b.fastBlock(gx - 0.12, 2.34, 0.0, gx + 0.12, 2.58, 0.78, cream);
    b.fastBlock(gx - 0.14, 2.32, 0.78, gx + 0.14, 2.60, 0.88, postCap);
  }
  const iron = [54, 58, 66];
  b.fastBlock(-outerW, 2.44, 0.0, -1.16, 2.52, 0.10, const [212, 198, 174]);
  b.fastBlock(1.16, 2.44, 0.0, outerW, 2.52, 0.10, const [212, 198, 174]);
  b.fastBlock(-_halfW + 0.12, 2.46, 0.56, -1.04, 2.50, 0.61, iron);
  b.fastBlock(1.04, 2.46, 0.56, _halfW - 0.12, 2.50, 0.61, iron);
  for (var fx = -_halfW + 0.12; fx <= -1.24; fx += 0.34) {
    b.fastBlock(fx, 2.46, 0.10, fx + 0.04, 2.50, 0.56, iron);
  }
  for (var fx = 1.24; fx <= _halfW - 0.16; fx += 0.34) {
    b.fastBlock(fx, 2.46, 0.10, fx + 0.04, 2.50, 0.56, iron);
  }
  b.fastBlock(_halfW - 0.16, 2.46, 0.10, _halfW - 0.12, 2.50, 0.56, iron);

  TownRoom3dRenderer.drawDoorwayMat(
    e,
    b,
    x0: -0.92,
    y0: 2.20,
    x1: 0.92,
    y1: 2.60,
    borderRgb: const [128, 114, 98],
    stripeA: const [196, 180, 154],
    stripeB: const [218, 204, 178],
  );
}

void _drawStaticFurniture(Town3dCanvasEngine e, Town3dCanvasBuilder b) {
  const legOak = [132, 86, 50];
  const topOak = [184, 130, 82];
  const topSurf = [202, 148, 96];
  for (final lx in const [1.85 - 0.22, 1.85 + 0.22]) {
    for (final ly in const [-0.91 - 0.22, -0.91 + 0.22]) {
      TownRoom3dRenderer.drawFastDrum(
        e,
        b,
        lx,
        ly,
        0.0,
        _sideTableTopZ - 0.06,
        0.04,
        legOak,
      );
    }
  }
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.85,
    -0.91,
    _sideTableTopZ - 0.12,
    _sideTableTopZ - 0.05,
    0.38,
    legOak,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.85,
    -0.91,
    _sideTableTopZ - 0.05,
    _sideTableTopZ,
    0.47,
    topOak,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    1.85,
    -0.91,
    _sideTableTopZ - 0.014,
    _sideTableTopZ,
    0.44,
    topSurf,
  );
  e.castShadow(1.85, -0.91, 0.0, 0.48);

  b.fastBlock(-2.82, 0.40, 0.0, -2.14, 1.60, 0.36, const [184, 98, 66]);
  for (final sy in const [0.62, 1.00, 1.38]) {
    e.castShadow(-2.48, sy, 0.0, 0.34);
  }

  const potBody = [176, 92, 60];
  const potRim = [196, 108, 72];
  for (final p in const [(-2.64, -1.98), (1.48, 0.55)]) {
    TownRoom3dRenderer.drawFastDrum(e, b, p.$1, p.$2, 0.0, 0.30, 0.21, potBody);
    TownRoom3dRenderer.drawFastDrum(e, b, p.$1, p.$2, 0.28, 0.35, 0.24, potRim);
    e.castShadow(p.$1, p.$2, 0.0, 0.26);
  }
}
