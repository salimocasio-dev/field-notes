import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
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

/// Static geometry hook for `family_house_front` (floor, facade, porch rails, table, pots).
void drawFrontPorchGeometry(
  PpEngine e,
  PpBuild b,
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
  PpEngine e,
  PpBuild b,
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
  if (doorOpen) {
    if (northVisible) {
      b.planeFace([-0.54, -2.50, 0.04], [1.08, 0.0, 0.0], [0.0, 0.0, 1.96], (
        u,
        v,
        _,
        _,
      ) {
        final glow = 0.86 + 0.14 * (1.0 - v);
        return e.rgb(252 * glow, 214 * glow, 134 * glow);
      });
      b.fastBlock(-0.60, -2.52, 0.04, -0.50, -2.04, 1.98, const [124, 68, 42]);
    } else {
      b.planeFace([-0.56, -2.54, 0.03], [1.12, 0.0, 0.0], [0.0, 0.40, 0.0], (
        u,
        v,
        _,
        _,
      ) {
        final f = 1.0 - v * 0.4;
        return e.rgb(248 * f, 206 * f, 122 * f);
      });
    }
  }

  if (northVisible) {
    final shuttersClosed = propStates.containsKey('porch_shutters')
        ? propStates['porch_shutters'] == 'closed'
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
    wx: 2.52,
    wy: -2.18,
    drooping: isDrooping('plant_small_pot_2'),
  );

  final glassState = propStates['porch_water_glass'];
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
      wx: 1.54,
      wy: -1.12,
      z0: _sideTableTopZ,
      liquidRgb: hasWater ? const [64, 166, 236] : null,
    );
  }

  final juiceState = propStates['porch_mama_juice'];
  final juiceHeld = juiceState != null
      ? juiceState == 'held'
      : activeFlags.contains('porch_thing_held_porch_mama_juice');
  if (!juiceHeld) {
    final List<int>? juiceRgb;
    if (juiceState != null) {
      juiceRgb = switch (juiceState) {
        'water' => const [64, 166, 236],
        'empty' => null,
        _ => const [246, 152, 34],
      };
    } else if (activeFlags.contains('porch_mama_juice_water')) {
      juiceRgb = const [64, 166, 236];
    } else if (activeFlags.contains('porch_mama_juice_empty')) {
      juiceRgb = null;
    } else {
      juiceRgb = const [246, 152, 34];
    }
    _drawDynamicGlass(
      e,
      b,
      wx: 1.85,
      wy: -0.64,
      z0: _sideTableTopZ,
      liquidRgb: juiceRgb,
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
      wx: 2.16,
      wy: -1.12,
      z0: _sideTableTopZ,
      poursLeft: poursLeft,
    );
  }
}

void _drawDynamicWindowAndShutters(
  PpEngine e,
  PpBuild b,
  Town3dCornerBake bake, {
  required bool shuttersClosed,
  required Sprite? windowGuestSprite,
}) {
  const cream = [242, 232, 212];
  const teal = [56, 144, 138];
  const tealDark = [38, 104, 98];
  const tealLight = [84, 174, 168];
  const seamDark = [28, 62, 60];
  final wcx = (_wx0 + _wx1) * 0.5;
  final wcz = (_wz0 + _wz1) * 0.5;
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
  );

  if (windowGuestSprite != null &&
      (bake.corner == TownRoomCorner.se || bake.corner == TownRoomCorner.sw)) {
    final box = bake.engine.projectBox(
      const (x: _wx0 + 0.04, y: -_halfD - 0.08, z: _wz0 + 0.04),
      const (x: _wx1 - 0.04, y: -_halfD, z: _wz1 - 0.04),
    );
    final winRect = (
      x: box.minX.clamp(0.0, bake.engine.W - 1.0),
      y: box.minY.clamp(0.0, bake.engine.H - 1.0),
      w: math.max(1.0, box.maxX - box.minX),
      h: math.max(1.0, box.maxY - box.minY),
    );
    Town3dSpecRoomScene.blitWindowGuestSprite(e, windowGuestSprite, winRect);
  }

  b.fastBlock(
    wcx - 0.02,
    -_halfD - 0.04,
    _wz0,
    wcx + 0.02,
    -_halfD + 0.03,
    _wz1,
    cream,
  );
  b.fastBlock(
    _wx0,
    -_halfD - 0.04,
    wcz - 0.02,
    _wx1,
    -_halfD + 0.03,
    wcz + 0.02,
    cream,
  );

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

void _drawDynamicPlantWindowBox(PpEngine e, {required bool drooping}) {
  final soil = drooping ? const [166, 146, 114] : const [72, 48, 34];
  PpBuild(e).fastBlock(-2.36, -2.52, 0.34, -1.30, -2.38, 0.40, soil);
  for (var i = 0; i < 4; i++) {
    final fx = -2.22 + i * 0.26;
    if (drooping) {
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.38, 0.10, (nx, ny, nz) {
        final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(142 * l, 144 * l, 66 * l);
      });
    } else {
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.44, 0.45, 0.12, (nx, ny, nz) {
        final l = 0.65 + 0.35 * (-0.4 * nx - 0.5 * ny + 0.7 * nz);
        return e.rgb(54 * l, 158 * l, 58 * l);
      });
      final petal = i.isEven ? const [244, 88, 124] : const [250, 202, 58];
      TownRoom3dRenderer.drawFastSphere(e, fx, -2.42, 0.56, 0.065, (_, _, nz) {
        final l = 0.72 + 0.28 * nz;
        return e.rgb(petal[0] * l, petal[1] * l, petal[2] * l);
      });
    }
  }
}

void _drawDynamicPlantBigPlanter(PpEngine e, {required bool drooping}) {
  final soil = drooping ? const [168, 148, 116] : const [70, 46, 32];
  PpBuild(e).fastBlock(-2.76, 0.46, 0.36, -2.20, 1.54, 0.42, soil);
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
  PpEngine e, {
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
  PpEngine e,
  PpBuild b, {
  required double wx,
  required double wy,
  required double z0,
  required List<int>? liquidRgb,
}) {
  const glassShell = [208, 230, 240];
  const glassBase = [174, 204, 218];
  TownRoom3dRenderer.drawFastDrum(e, b, wx, wy, z0, z0 + 0.04, 0.08, glassBase);
  if (liquidRgb != null) {
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0 + 0.03,
      z0 + 0.21,
      0.075,
      liquidRgb,
    );
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0 + 0.21,
      z0 + 0.24,
      0.082,
      glassShell,
    );
  } else {
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0 + 0.04,
      z0 + 0.24,
      0.08,
      glassShell,
    );
  }
}

void _drawDynamicWaterBottle(
  PpEngine e,
  PpBuild b, {
  required double wx,
  required double wy,
  required double z0,
  required int poursLeft,
}) {
  const glassShell = [204, 228, 240];
  const waterBody = [58, 158, 232];
  const capBlue = [48, 126, 206];
  const bodyH = 0.24;
  final fillRatio = (poursLeft / 3.0).clamp(0.0, 1.0);
  final fillTop = z0 + 0.02 + bodyH * fillRatio;

  if (fillRatio > 0) {
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      z0,
      fillTop,
      0.088,
      waterBody,
    );
  }
  if (fillRatio < 1.0) {
    TownRoom3dRenderer.drawFastDrum(
      e,
      b,
      wx,
      wy,
      fillRatio > 0 ? fillTop : z0,
      z0 + bodyH,
      0.086,
      glassShell,
    );
  }
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    wx,
    wy,
    z0 + bodyH,
    z0 + bodyH + 0.07,
    0.042,
    glassShell,
  );
  TownRoom3dRenderer.drawFastDrum(
    e,
    b,
    wx,
    wy,
    z0 + bodyH + 0.07,
    z0 + bodyH + 0.11,
    0.046,
    capBlue,
  );
}

void _drawFloor(PpEngine e, PpBuild b) {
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
  b.fastBlock(-_halfW, -0.40, 0.0, _halfW, -0.34, 0.04, const [204, 188, 162]);
}

void _drawArchitecture(PpEngine e, PpBuild b) {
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
      [-outerW, -outerD - 0.14, 2.42],
      [outerW * 2, 0.0, 0.0],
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
    b.fastBlock(-outerW, -outerD, 2.42, outerW, -_halfD, 2.52, const [
      228,
      214,
      190,
    ]);

    b.fastBlock(-0.72, -_halfD - 0.04, 0.0, -0.62, -_halfD + 0.04, 2.22, cream);
    b.fastBlock(0.62, -_halfD - 0.04, 0.0, 0.72, -_halfD + 0.04, 2.22, cream);
    b.fastBlock(-0.72, -_halfD - 0.04, 2.13, 0.72, -_halfD + 0.04, 2.24, cream);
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
    );
    b.fastBlock(0.42, -_halfD - 0.01, 0.96, 0.49, -_halfD + 0.05, 1.04, const [
      226,
      188,
      82,
    ]);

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

  b.fastBlock(-outerW, -0.35, 0.0, -_halfW, outerD, 0.16, const [
    212,
    198,
    174,
  ]);
  b.fastBlock(_halfW, -0.35, 0.0, outerW, outerD, 0.16, const [212, 198, 174]);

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

void _drawStaticFurniture(PpEngine e, PpBuild b) {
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
  b.shadowBox(1.40, -1.36, 2.30, -0.46, _sideTableTopZ, 0.22);

  b.fastBlock(-2.82, 0.40, 0.0, -2.14, 1.60, 0.36, const [184, 98, 66]);
  b.shadowBox(-2.82, 0.40, -2.14, 1.60, 0.42, 0.22);

  const potBody = [176, 92, 60];
  const potRim = [196, 108, 72];
  for (final p in const [(-2.64, -1.98), (2.52, -2.18)]) {
    TownRoom3dRenderer.drawFastDrum(e, b, p.$1, p.$2, 0.0, 0.30, 0.21, potBody);
    TownRoom3dRenderer.drawFastDrum(e, b, p.$1, p.$2, 0.28, 0.35, 0.24, potRim);
    b.shadowBox(p.$1 - 0.24, p.$2 - 0.24, p.$1 + 0.24, p.$2 + 0.24, 0.35, 0.16);
  }
}
