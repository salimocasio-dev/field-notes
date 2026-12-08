import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/specs/authored_3d_parts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Canonical-floor <-> 3D-world mapping for `home_living`.
const Town3dFloorSpace homeLivingFloorSpace = Town3dFloorSpace(
  minLx: 20.0,
  maxLx: 196.0,
  minLy: 194.0,
  maxLy: 364.0,
  minWx: -3.05,
  maxWx: 3.05,
  minWy: -2.65,
  maxWy: 2.65,
);

TownPoint _toLayout(double wx, double wy) {
  final l = homeLivingFloorSpace.toLayout(wx, wy);
  return (x: l.x, y: l.y);
}

/// Safe actor & guest stand spots for `home_living`.
final Map<String, TownPoint> homeLivingSafeSpots = Map.unmodifiable({
  'spawn': (x: 108.0, y: 290.0),
  'sofa': _toLayout(-1.45, -1.25),
  'bed': _toLayout(1.15, -1.25),
  'table': _toLayout(0.60, 0.45),
  'fan': _toLayout(1.65, 1.35),
  'door_kitchen': _toLayout(-2.55, 0.75),
  'door_out': (x: 108.0, y: 356.0),
});

/// Declarative 3D room specification for `home_living` (ES, AR, and FR layouts).
Town3dRoomSpec homeLiving3dSpec({TownRoomLayout? layout}) {
  final ids = {
    for (final a in layout?.touchAreas ?? const <TownTouchArea>[]) a.id,
  };
  final isAlt = ids.contains('ta_home_bed') || ids.contains('ta_home_table');

  final bedTouch = ids.contains('ta_home_bed')
      ? 'ta_home_bed'
      : 'ta_living_bed';
  final winTouch = ids.contains('ta_home_window')
      ? 'ta_home_window'
      : 'ta_living_window';
  final tableTouch = ids.contains('ta_home_table')
      ? 'ta_home_table'
      : 'ta_living_table';
  final keyTouch = ids.contains('ta_home_key')
      ? 'ta_home_key'
      : 'ta_living_key';

  return Town3dRoomSpec(
    roomId: 'home_living',
    floorSpace: homeLivingFloorSpace,
    safeSpots: homeLivingSafeSpots,
    shell: const Town3dShell.home(
      halfW: 3.05,
      halfD: 2.65,
      floorColorA: [184, 134, 88],
      floorColorB: [170, 122, 78],
      wallColor: [242, 224, 194],
      wallBaseColor: [212, 186, 152],
      capColor: [168, 124, 84],
    ),
    obstacles: const [
      Town3dObstacleSpec(
        id: 'prop_sofa',
        minWx: -2.42,
        minWy: -2.52,
        maxWx: -0.68,
        maxWy: -1.68,
      ),
      Town3dObstacleSpec(
        id: 'prop_bed',
        minWx: 0.48,
        minWy: -2.52,
        maxWx: 2.18,
        maxWy: -1.64,
      ),
      Town3dObstacleSpec(
        id: 'prop_dining_table',
        minWx: -0.60,
        minWy: -0.95,
        maxWx: 0.52,
        maxWy: -0.05,
      ),
      Town3dObstacleSpec(
        id: 'prop_bistro_chair',
        minWx: 0.68,
        minWy: -0.78,
        maxWx: 1.24,
        maxWy: -0.22,
      ),
      Town3dObstacleSpec(
        id: 'prop_fan',
        minWx: 2.02,
        minWy: 1.55,
        maxWx: 2.74,
        maxWy: 2.25,
      ),
      Town3dObstacleSpec(
        id: 'prop_moving_box',
        minWx: -2.78,
        minWy: 1.55,
        maxWx: -2.08,
        maxWy: 2.25,
      ),
    ],
    doorways: [
      const Town3dDoorwaySpec(
        id: 'door_to_kitchen',
        thresholdWorld: (x: -2.85, y: 0.75),
        standWorld: (x: -2.55, y: 0.75),
        hitBox: Town3dWorldBox(
          minX: -3.14,
          minY: 0.17,
          minZ: 0.0,
          maxX: -2.92,
          maxY: 1.33,
          maxZ: 2.15,
        ),
        cutawayHitBox: Town3dWorldBox(
          minX: -3.05,
          minY: 0.17,
          minZ: 0.0,
          maxX: -2.72,
          maxY: 1.33,
          maxZ: 0.30,
        ),
        visibleNormal: (x: 1.0, y: 0.0),
        worldCenter: (x: -2.95, y: 0.75, z: 0.0),
        drawMat: true,
        matRect: (x0: -3.04, y0: 0.17, x1: -2.72, y1: 1.33),
      ),
      Town3dDoorwaySpec(
        id: 'door_to_doorstep',
        thresholdWorld: const (x: 0.0, y: 2.40),
        standWorld: const (x: 0.0, y: 2.26),
        hitBox: const Town3dWorldBox(
          minX: -0.62,
          minY: 2.48,
          minZ: 0.0,
          maxX: 0.62,
          maxY: 2.74,
          maxZ: 2.15,
        ),
        cutawayHitBox: const Town3dWorldBox(
          minX: -0.62,
          minY: 2.34,
          minZ: 0.0,
          maxX: 0.62,
          maxY: 2.66,
          maxZ: 0.30,
        ),
        visibleNormal: const (x: 0.0, y: -1.0),
        worldCenter: const (x: 0.0, y: 2.58, z: 0.0),
        touchAreaId: isAlt ? null : 'ta_living_door',
        itemId: isAlt ? null : 'item_door',
        touchStandWorld: const (x: 0.0, y: 2.05),
        drawMat: true,
        matRect: const (x0: -0.62, y0: 2.34, x1: 0.62, y1: 2.66),
      ),
    ],
    props: [
      Town3dPropSpec(
        id: 'ta_living_sofa',
        touchAreaId: isAlt ? null : 'ta_living_sofa',
        itemId: isAlt ? null : 'item_sofa',
        propId: 'prop_sofa',
        wx: -1.55,
        wy: -2.10,
        propScale: 0.90,
        angledHeightPx: 156,
        standWorld: const (x: -1.45, y: -1.25),
      ),
      Town3dPropSpec(
        id: bedTouch,
        touchAreaId: bedTouch,
        itemId: 'item_bed',
        propId: 'prop_bed',
        wx: 1.33,
        wy: -2.08,
        facingYaw: math.pi,
        propScale: 0.88,
        angledHeightPx: 168,
        standWorld: const (x: 1.15, y: -1.25),
      ),
      Town3dPropSpec(
        id: winTouch,
        touchAreaId: winTouch,
        itemId: 'item_window',
        wx: 0.0,
        wy: -2.65,
        hitBox: const Town3dWorldBox(
          minX: -0.52,
          minY: -2.72,
          minZ: 1.12,
          maxX: 0.52,
          maxY: -2.52,
          maxZ: 2.24,
        ),
        cutawayHitBox: const Town3dWorldBox(
          minX: -0.52,
          minY: -2.68,
          minZ: 0.0,
          maxX: 0.52,
          maxY: -2.30,
          maxZ: 0.24,
        ),
        visibleNormal: const (x: 0.0, y: 1.0),
        worldCenter: const (x: 0.0, y: -2.60, z: 1.65),
        cutawayWorldCenter: const (x: 0.0, y: -2.48, z: 0.12),
        standWorld: const (x: 0.0, y: -1.65),
      ),
      Town3dPropSpec(
        id: tableTouch,
        touchAreaId: tableTouch,
        itemId: 'item_table',
        propId: 'prop_dining_table',
        wx: -0.04,
        wy: -0.50,
        propScale: 0.84,
        angledHeightPx: 116,
        standWorld: const (x: 0.0, y: 0.35),
      ),
      Town3dPropSpec(
        id: 'ta_living_chair',
        touchAreaId: isAlt ? null : 'ta_living_chair',
        itemId: isAlt ? null : 'item_chair',
        propId: 'prop_bistro_chair',
        wx: 0.96,
        wy: -0.50,
        facingYaw: math.pi,
        propScale: 0.76,
        angledHeightPx: 124,
        standWorld: const (x: 1.45, y: -0.50),
      ),
      Town3dPropSpec(
        id: 'ta_living_lamp',
        touchAreaId: isAlt ? null : 'ta_living_lamp',
        itemId: isAlt ? null : 'item_lamp',
        propId: 'prop_desk_lamp',
        wx: -0.34,
        wy: -0.68,
        floorZ: 0.78,
        propScale: 0.38,
        angledHeightPx: 54,
        castShadow: false,
        standWorld: const (x: -0.34, y: 0.35),
      ),
      Town3dPropSpec(
        id: keyTouch,
        touchAreaId: keyTouch,
        itemId: 'item_key',
        propId: 'prop_keys',
        wx: 0.28,
        wy: -0.26,
        floorZ: 0.78,
        propScale: 0.36,
        angledHeightPx: 40,
        castShadow: false,
        standWorld: const (x: 0.28, y: 0.35),
      ),
      if (ids.contains('ta_home_tea'))
        const Town3dPropSpec(
          id: 'ta_home_tea',
          touchAreaId: 'ta_home_tea',
          itemId: 'item_tea',
          propId: 'prop_mug',
          wx: -0.28,
          wy: -0.24,
          floorZ: 0.78,
          propScale: 0.36,
          angledHeightPx: 42,
          castShadow: false,
          standWorld: (x: -0.28, y: 0.35),
        ),
      if (ids.contains('ta_home_coffee'))
        const Town3dPropSpec(
          id: 'ta_home_coffee',
          touchAreaId: 'ta_home_coffee',
          itemId: 'item_coffee',
          propId: 'prop_coffee_bag',
          wx: -0.28,
          wy: -0.24,
          floorZ: 0.78,
          propScale: 0.36,
          angledHeightPx: 46,
          castShadow: false,
          standWorld: (x: -0.28, y: 0.35),
        ),
      if (ids.contains('ta_home_clock'))
        const Town3dPropSpec(
          id: 'ta_home_clock',
          touchAreaId: 'ta_home_clock',
          itemId: 'item_clock',
          propId: 'prop_alarm_clock',
          wx: 0.30,
          wy: -0.72,
          floorZ: 0.78,
          propScale: 0.36,
          angledHeightPx: 44,
          castShadow: false,
          standWorld: (x: 0.30, y: 0.35),
        ),
      Town3dPropSpec(
        id: 'ta_living_fan',
        touchAreaId: isAlt ? null : 'ta_living_fan',
        itemId: isAlt ? null : 'item_fan',
        propId: 'prop_fan',
        wx: 2.38,
        wy: 1.90,
        propScale: 0.56,
        angledHeightPx: 92,
        standWorld: const (x: 1.65, y: 1.35),
      ),
      const Town3dPropSpec(
        id: 'decor_moving_box',
        propId: 'prop_moving_box',
        wx: -2.42,
        wy: 1.90,
        propScale: 0.56,
        angledHeightPx: 78,
      ),
    ],
    floorSunPatch: const (
      centerX: 0.1,
      centerY: 0.3,
      radiusX: 1.6,
      radiusY: 1.3,
    ),
    ceilingLampPool: const (wx: 0.0, wy: -0.1),
    customGeometry: drawHomeLivingGeometry,
    customPreActors: drawHomeLivingPreActors,
    customPostActors: drawHomeLivingPostActors,
  );
}
