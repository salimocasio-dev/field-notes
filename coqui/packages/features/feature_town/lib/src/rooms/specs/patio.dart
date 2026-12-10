import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/specs/patio_parts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Canonical-floor <-> 3D-world coordinate mapping for `family_house_patio`.
const Town3dFloorSpace familyHousePatioFloorSpace = Town3dFloorSpace(
  minLx: 20.0,
  maxLx: 196.0,
  minLy: 196.0,
  maxLy: 364.0,
  minWx: -patioHalfW,
  maxWx: patioHalfW,
  minWy: -patioHalfD,
  maxWy: patioHalfD,
);

TownPoint _toLayout(double wx, double wy) {
  final l = familyHousePatioFloorSpace.toLayout(wx, wy);
  return (x: l.x, y: l.y);
}

/// Safe actor & guide spots for `family_house_patio`.
final Map<String, TownPoint> familyHousePatioSafeSpots = Map.unmodifiable({
  'spawn': (x: 108.0, y: 314.0),
  'mama_spot': _toLayout(0.20, -1.45),
  'hermana': _toLayout(-0.05, -0.35),
  'spouse_f': (x: 108.0, y: 228.0),
  'spouse_m': (x: 108.0, y: 228.0),
  'coqui_mascota': (x: 78.0, y: 256.0),
});

List<Town3dHitTarget> _resolvePatioTargets(
  Town3dCornerBake bake,
  Map<String, String> propStates,
  List<Town3dHitTarget> staticTargets,
) {
  final swapped = propStates['patio_balls_swapped'] == 'true';
  final bigBouncing = propStates['patio_ball_big'] == 'bouncing';
  final smallBouncing = propStates['patio_ball_small'] == 'bouncing';
  if (!swapped && !bigBouncing && !smallBouncing) return staticTargets;

  final bigPos = swapped ? patioBallPosB : patioBallPosA;
  final smallPos = swapped ? patioBallPosA : patioBallPosB;
  final bigZ = bigBouncing ? 0.14 : 0.0;
  final smallZ = smallBouncing ? 0.12 : 0.0;
  final standPoint = familyHousePatioFloorSpace.toLayout(-1.45, 0.88);
  final smallThreshold = 22.0 * (bake.engine.S / 46.0);
  const bigR = patioBallBigRadius;
  const smallR = patioBallBigRadius * patioBallSmallScale;

  return [
    for (final t in staticTargets)
      if (t.touchAreaId == 'ta_fh_patio_ball')
        Town3dHitTarget(
          id: t.id,
          touchAreaId: t.touchAreaId,
          itemId: t.itemId,
          box: bake.engine.projectBox(
            (x: bigPos.x - bigR, y: bigPos.y - bigR, z: bigZ),
            (x: bigPos.x + bigR, y: bigPos.y + bigR, z: bigZ + bigR * 2),
          ),
          worldCenter: (x: bigPos.x, y: bigPos.y, z: bigZ + bigR),
          standPoint: (x: standPoint.x, y: standPoint.y),
          smallThreshold: smallThreshold,
        )
      else if (t.touchAreaId == 'ta_fh_patio_ball_small')
        Town3dHitTarget(
          id: t.id,
          touchAreaId: t.touchAreaId,
          itemId: t.itemId,
          box: bake.engine.projectBox(
            (x: smallPos.x - smallR, y: smallPos.y - smallR, z: smallZ),
            (
              x: smallPos.x + smallR,
              y: smallPos.y + smallR,
              z: smallZ + smallR * 2,
            ),
          ),
          worldCenter: (x: smallPos.x, y: smallPos.y, z: smallZ + smallR),
          standPoint: (x: standPoint.x, y: standPoint.y),
          smallThreshold: smallThreshold,
        )
      else
        t,
  ];
}

/// Declarative 3D room specification for `family_house_patio`.
final Town3dRoomSpec familyHousePatio3dSpec = Town3dRoomSpec(
  roomId: 'family_house_patio',
  floorSpace: familyHousePatioFloorSpace,
  safeSpots: familyHousePatioSafeSpots,
  obstacles: const [
    Town3dObstacleSpec(
      id: 'garden_photo_shelf',
      minWx: -2.22,
      minWy: -2.52,
      maxWx: -0.32,
      maxWy: -2.10,
    ),
    Town3dObstacleSpec(
      id: 'sun_pedestal',
      minWx: 0.34,
      minWy: -2.52,
      maxWx: 0.90,
      maxWy: -2.02,
    ),
    Town3dObstacleSpec(
      id: 'prop_houseplant_nw',
      minWx: -2.84,
      minWy: -2.34,
      maxWx: -2.26,
      maxWy: -1.72,
    ),
    Town3dObstacleSpec(
      id: 'flower_planter',
      minWx: -2.68,
      minWy: -1.56,
      maxWx: -1.70,
      maxWy: -0.80,
    ),
    Town3dObstacleSpec(
      id: 'patio_tree',
      minWx: 1.58,
      minWy: -2.42,
      maxWx: 2.74,
      maxWy: -1.28,
    ),
    Town3dObstacleSpec(
      id: 'patio_table',
      minWx: 0.46,
      minWy: -0.62,
      maxWx: 1.66,
      maxWy: 0.56,
    ),
    Town3dObstacleSpec(
      id: 'prop_bistro_chair',
      minWx: 1.68,
      minWy: -0.22,
      maxWx: 2.26,
      maxWy: 0.44,
    ),
    Town3dObstacleSpec(
      id: 'patio_ball_a',
      minWx: -1.86,
      minWy: 0.32,
      maxWx: -1.38,
      maxWy: 0.80,
    ),
    Town3dObstacleSpec(
      id: 'patio_ball_b',
      minWx: -2.64,
      minWy: 0.26,
      maxWx: -2.32,
      maxWy: 0.58,
    ),
    Town3dObstacleSpec(
      id: 'prop_houseplant_sw',
      minWx: -2.76,
      minWy: 1.40,
      maxWx: -2.08,
      maxWy: 2.06,
    ),
    Town3dObstacleSpec(
      id: 'prop_cleaning_corner',
      minWx: 2.12,
      minWy: 0.98,
      maxWx: 2.84,
      maxWy: 1.96,
    ),
  ],
  doorways: const [
    Town3dDoorwaySpec(
      id: 'door_to_living',
      thresholdWorld: (x: 0.0, y: 2.38),
      standWorld: (x: 0.0, y: 2.28),
      arrivalWorld: (x: 0.0, y: 1.35),
      hitBox: Town3dWorldBox(
        minX: -0.72,
        minY: patioHalfD - 0.08,
        minZ: 0.0,
        maxX: 0.72,
        maxY: patioHalfD + 0.14,
        maxZ: 2.18,
      ),
      cutawayHitBox: Town3dWorldBox(
        minX: -0.72,
        minY: 2.24,
        minZ: 0.0,
        maxX: 0.72,
        maxY: 2.60,
        maxZ: 0.28,
      ),
      visibleNormal: (x: 0.0, y: -1.0),
      worldCenter: (x: 0.0, y: 2.42, z: 0.0),
    ),
  ],
  props: const [
    Town3dPropSpec(
      id: 'decor_plant_nw',
      propId: 'prop_houseplant',
      wx: -2.54,
      wy: -2.04,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.72,
      angledHeightPx: 98,
    ),
    Town3dPropSpec(
      id: 'decor_juice',
      propId: 'prop_glass_juice',
      wx: 0.92,
      wy: -0.14,
      floorZ: patioTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 44,
      castShadow: false,
    ),
    Town3dPropSpec(
      id: 'decor_iced_drink',
      propId: 'prop_iced_drink',
      wx: 1.22,
      wy: 0.06,
      floorZ: patioTableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 44,
      castShadow: false,
    ),
    Town3dPropSpec(
      id: 'decor_chair',
      propId: 'prop_bistro_chair',
      wx: 1.96,
      wy: 0.12,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.76,
      angledHeightPx: 112,
    ),
    Town3dPropSpec(
      id: 'decor_bucket',
      propId: 'prop_bucket',
      wx: 2.38,
      wy: 1.68,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.54,
      angledHeightPx: 66,
    ),
    Town3dPropSpec(
      id: 'decor_broom',
      propId: 'prop_broom',
      wx: 2.58,
      wy: 1.22,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.70,
      angledHeightPx: 104,
    ),
    Town3dPropSpec(
      id: 'decor_plant_sw',
      propId: 'prop_houseplant',
      wx: -2.42,
      wy: 1.72,
      floorZ: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.78,
      angledHeightPx: 108,
    ),
  ],
  targetAliases: const {
    'patio_flowers': 'ta_fh_patio_flower',
    'patio_ball_big': 'ta_fh_patio_ball',
    'patio_ball_small': 'ta_fh_patio_ball_small',
  },
  floorSunPatch: const (
    centerX: -0.25,
    centerY: 0.40,
    radiusX: 1.95,
    radiusY: 1.55,
  ),
  ceilingLampPool: const (wx: 0.0, wy: 0.8),
  customGeometry: drawPatioRoomGeometry,
  customPreActors: drawPatioRoomPreActors,
  customDynamicTargets: _resolvePatioTargets,
);
