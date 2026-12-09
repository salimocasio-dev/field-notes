import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/specs/bathroom_parts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Canonical-floor <-> 3D-world coordinate mapping for `family_house_bathroom`.
const Town3dFloorSpace familyHouseBathroomFloorSpace = Town3dFloorSpace(
  minLx: 20.0,
  maxLx: 196.0,
  minLy: 196.0,
  maxLy: 364.0,
  minWx: -bathroomHalfW,
  maxWx: bathroomHalfW,
  minWy: -bathroomHalfD,
  maxWy: bathroomHalfD,
);

TownPoint _toLayout(double wx, double wy) {
  final l = familyHouseBathroomFloorSpace.toLayout(wx, wy);
  return (x: l.x, y: l.y);
}

/// Safe actor & guide spots for `family_house_bathroom`.
final Map<String, TownPoint> familyHouseBathroomSafeSpots = Map.unmodifiable({
  'spawn': (x: 108.0, y: 314.0),
  'mama_spot': _toLayout(1.15, -0.95),
  'sink': (x: 118.0, y: 245.0),
});

/// Declarative 3D room specification for `family_house_bathroom`.
final Town3dRoomSpec familyHouseBathroom3dSpec = Town3dRoomSpec(
  roomId: 'family_house_bathroom',
  floorSpace: familyHouseBathroomFloorSpace,
  safeSpots: familyHouseBathroomSafeSpots,
  obstacles: const [
    Town3dObstacleSpec(
      id: 'shower_stall',
      minWx: -2.86,
      minWy: -2.50,
      maxWx: -1.22,
      maxWy: -1.00,
    ),
    Town3dObstacleSpec(
      id: 'vanity',
      minWx: -0.92,
      minWy: -2.50,
      maxWx: 1.58,
      maxWy: -1.52,
    ),
    Town3dObstacleSpec(
      id: 'toilet',
      minWx: 1.88,
      minWy: -2.50,
      maxWx: 2.78,
      maxWy: -1.48,
    ),
    Town3dObstacleSpec(
      id: 'towel_rack',
      minWx: 2.10,
      minWy: -0.66,
      maxWx: 2.82,
      maxWy: 0.50,
    ),
    Town3dObstacleSpec(
      id: 'bath_caddy_w',
      minWx: -2.80,
      minWy: -0.32,
      maxWx: -2.10,
      maxWy: 0.76,
    ),
    Town3dObstacleSpec(
      id: 'prop_trash_bin_sw',
      minWx: -2.70,
      minWy: 1.24,
      maxWx: -2.04,
      maxWy: 1.90,
    ),
    Town3dObstacleSpec(
      id: 'prop_houseplant_se',
      minWx: 1.98,
      minWy: 1.18,
      maxWx: 2.70,
      maxWy: 1.90,
    ),
  ],
  doorways: const [
    Town3dDoorwaySpec(
      id: 'door_to_living',
      thresholdWorld: (x: 0.0, y: 2.24),
      standWorld: (x: 0.0, y: 2.24),
      arrivalWorld: (x: 0.0, y: 1.28),
      hitBox: Town3dWorldBox(
        minX: -0.72,
        minY: bathroomHalfD - 0.08,
        minZ: 0.0,
        maxX: 0.72,
        maxY: bathroomHalfD + 0.14,
        maxZ: 2.12,
      ),
      cutawayHitBox: Town3dWorldBox(
        minX: -0.72,
        minY: 2.15,
        minZ: 0.0,
        maxX: 0.72,
        maxY: 2.55,
        maxZ: 0.28,
      ),
      visibleNormal: (x: 0.0, y: -1.0),
      worldCenter: (x: 0.0, y: 2.35, z: 0.0),
    ),
  ],
  props: const [
    // Table mirror shown only when North wall mirror is cut away (NW/NE).
    Town3dPropSpec(
      id: 'decor_mirror_stand_unused',
      propId: 'prop_mirror_stand',
      wx: 0.32,
      wy: -2.30,
      floorZ: bathroomVanityTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.48,
      angledHeightPx: 74,
      castShadow: false,
      visibleNormal: (x: 0.0, y: -1.0),
    ),
    Town3dPropSpec(
      id: 'decor_tissue_toilet',
      propId: 'prop_tissue_box',
      wx: 2.34,
      wy: -2.26,
      floorZ: 1.04,
      facingYaw: math.pi / 2,
      propScale: 0.30,
      angledHeightPx: 36,
      castShadow: false,
    ),
    Town3dPropSpec(
      id: 'decor_medicine_bottle',
      propId: 'prop_medicine_bottle',
      wx: -2.44,
      wy: -0.04,
      floorZ: bathroomCaddyTopZ,
      facingYaw: 0.0,
      propScale: 0.36,
      angledHeightPx: 44,
      castShadow: false,
    ),
    Town3dPropSpec(
      id: 'decor_toothbrush_soap',
      propId: 'prop_toothbrush_soap',
      wx: -2.44,
      wy: 0.24,
      floorZ: bathroomCaddyTopZ,
      facingYaw: 0.0,
      propScale: 0.32,
      angledHeightPx: 38,
      castShadow: false,
    ),
    Town3dPropSpec(
      id: 'decor_tissue_caddy',
      propId: 'prop_tissue_box',
      wx: -2.44,
      wy: 0.52,
      floorZ: bathroomCaddyTopZ,
      facingYaw: 0.0,
      propScale: 0.32,
      angledHeightPx: 38,
      castShadow: false,
    ),
    Town3dPropSpec(
      id: 'decor_trash_bin',
      propId: 'prop_trash_bin',
      wx: -2.38,
      wy: 1.56,
      floorZ: 0.0,
      facingYaw: 0.0,
      propScale: 0.64,
      angledHeightPx: 82,
    ),
    Town3dPropSpec(
      id: 'decor_houseplant',
      propId: 'prop_houseplant',
      wx: 2.34,
      wy: 1.54,
      floorZ: 0.0,
      facingYaw: math.pi,
      propScale: 0.74,
      angledHeightPx: 98,
    ),
  ],
  targetAliases: const {'bathroom_sink': 'ta_fh_bathroom_sink'},
  floorSunPatch: const (
    centerX: -0.20,
    centerY: -0.35,
    radiusX: 1.40,
    radiusY: 1.15,
  ),
  ceilingLampPool: const (wx: 0.20, wy: -0.40),
  customGeometry: drawBathroomRoomGeometry,
  customPreActors: drawBathroomRoomPreActors,
  customPostActors: drawBathroomRoomPostActors,
);
