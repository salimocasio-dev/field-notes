import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_floor_navigation.dart'
    show TownObstacleRect;
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/rooms/town_room_3d.dart';

export 'package:feature_town/src/rooms/town_3d_shell.dart'
    show Town3dShell, Town3dShellKind;

/// Axis-aligned 3D world-space bounding box in meters.
final class Town3dWorldBox {
  const Town3dWorldBox({
    required this.minX,
    required this.minY,
    required this.minZ,
    required this.maxX,
    required this.maxY,
    required this.maxZ,
  });

  final double minX, minY, minZ, maxX, maxY, maxZ;

  Town3dWorldPoint get center =>
      (x: (minX + maxX) * 0.5, y: (minY + maxY) * 0.5, z: (minZ + maxZ) * 0.5);

  Town3dProjectedBox project(Town3dProjection p) =>
      p.projectBox((x: minX, y: minY, z: minZ), (x: maxX, y: maxY, z: maxZ));
}

/// Walkability obstacle specified in 3D world meters.
final class Town3dObstacleSpec {
  const Town3dObstacleSpec({
    required this.id,
    required this.minWx,
    required this.minWy,
    required this.maxWx,
    required this.maxWy,
  });

  final String id;
  final double minWx, minWy, maxWx, maxWy;

  TownObstacleRect toObstacleRect(Town3dFloorSpace space) =>
      space.obstacleRect(minWx, minWy, maxWx, maxWy, id);
}

/// Declarative doorway hit target & optional co-located door touch area / mat.
final class Town3dDoorwaySpec {
  const Town3dDoorwaySpec({
    required this.id,
    required this.thresholdWorld,
    required this.standWorld,
    this.arrivalWorld,
    required this.hitBox,
    this.cutawayHitBox,
    this.visibleNormal,
    this.worldCenter,
    this.touchAreaId,
    this.itemId,
    this.touchStandWorld,
    this.drawMat = false,
    this.matRect,
  });

  final String id;
  final TownPoint thresholdWorld;
  final TownPoint standWorld;

  /// Optional 1-step-inside arrival spot in world meters when entering via this doorway.
  final TownPoint? arrivalWorld;
  final Town3dWorldBox hitBox;
  final Town3dWorldBox? cutawayHitBox;
  final TownPoint? visibleNormal;
  final Town3dWorldPoint? worldCenter;
  final String? touchAreaId;
  final String? itemId;
  final TownPoint? touchStandWorld;
  final bool drawMat;
  final ({double x0, double y0, double x1, double y1})? matRect;
}

/// Declarative 3D prop placement & optional interactive hit target.
///
/// When both [touchAreaId] and [itemId] are `null`, the prop is non-interactive
/// decor and registers zero [Town3dHitTarget] entries.
final class Town3dPropSpec {
  const Town3dPropSpec({
    required this.id,
    this.touchAreaId,
    this.itemId,
    this.propId,
    required this.wx,
    required this.wy,
    this.floorZ = 0.0,
    this.propScale = 1.0,
    this.angledHeightPx = 110,
    this.yaw = 0.0,
    this.facingYaw = math.pi / 2,
    this.castShadow = true,
    this.surfaceContactShadow = true,
    this.standWorld,
    this.fallbackSize,
    this.fallbackColor = const [184, 154, 122],
    this.xSlice,
    this.hitBox,
    this.cutawayHitBox,
    this.omitHitBoxWhenCutaway = false,
    this.visibleNormal,
    this.worldCenter,
    this.cutawayWorldCenter,
  });

  final String id;
  final String? touchAreaId;
  final String? itemId;
  final String? propId;
  final double wx, wy, floorZ, propScale, yaw, facingYaw;
  final int angledHeightPx;
  final bool castShadow, surfaceContactShadow;
  final TownPoint? standWorld;
  final ({double w, double d, double h})? fallbackSize;
  final List<num> fallbackColor;
  final (double, double)? xSlice;
  final Town3dWorldBox? hitBox;
  final Town3dWorldBox? cutawayHitBox;
  final bool omitHitBoxWhenCutaway;
  final TownPoint? visibleNormal;
  final Town3dWorldPoint? worldCenter;
  final Town3dWorldPoint? cutawayWorldCenter;
}

/// Declarative elevated seat inside a 3D room (bypasses walkable clamping).
final class Town3dSeatSpec {
  const Town3dSeatSpec({
    required this.id,
    this.touchAreaId,
    required this.wx,
    required this.wy,
    required this.seatZ,
    required this.facingYaw,
    required this.standPoint,
    this.occupantActorId,
    this.isLying = false,
  });

  factory Town3dSeatSpec.fromWorld({
    required String id,
    String? touchAreaId,
    required double wx,
    required double wy,
    required double seatZ,
    required double facingYaw,
    required double standWx,
    required double standWy,
    required Town3dFloorSpace floorSpace,
    String? occupantActorId,
    bool isLying = false,
  }) {
    final l = floorSpace.toLayout(standWx, standWy);
    return Town3dSeatSpec(
      id: id,
      touchAreaId: touchAreaId,
      wx: wx,
      wy: wy,
      seatZ: seatZ,
      facingYaw: facingYaw,
      standPoint: (x: l.x, y: l.y),
      occupantActorId: occupantActorId,
      isLying: isLying,
    );
  }

  final String id;
  final String? touchAreaId;
  final double wx, wy, seatZ, facingYaw;
  final TownPoint standPoint;
  final String? occupantActorId;
  final bool isLying;
}

/// Declarative window opening with optional guest-in-window & flanking shutters.
final class Town3dWindowOpeningSpec {
  const Town3dWindowOpeningSpec({
    required this.id,
    required this.touchAreaId,
    this.itemId,
    this.shuttersFlag,
    this.shuttersFixtureId,
    this.guestNpcId,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.minZ,
    required this.maxZ,
    this.glassInset = 0.04,
    required this.visibleCorners,
    required this.leftShutterBox,
    required this.rightShutterBox,
    this.hitBox,
    this.cutawayBox,
    required this.standWorld,
    this.customRendered = false,
  });

  final String id;
  final String touchAreaId;
  final String? itemId;
  final String? shuttersFlag;
  final String? shuttersFixtureId;
  final String? guestNpcId;
  final double minX, maxX, minY, maxY, minZ, maxZ, glassInset;
  final Set<TownRoomCorner> visibleCorners;
  final Town3dWorldBox leftShutterBox;
  final Town3dWorldBox rightShutterBox;
  final Town3dWorldBox? hitBox;
  final Town3dWorldBox? cutawayBox;
  final TownPoint standWorld;
  final bool customRendered;

  /// Whether this window's shutters currently block daylight and visibility.
  bool areShuttersClosed(
    Map<String, String> propStates,
    Set<String> activeFlags,
  ) {
    final fixtureId = shuttersFixtureId;
    if (fixtureId != null) {
      final state = propStates[fixtureId];
      if (state != null) {
        return state == 'closed' || state == 'wrong_reset';
      }
    }
    return shuttersFlag != null && activeFlags.contains(shuttersFlag);
  }
}

typedef Town3dGeometryHook = void Function(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
);

typedef Town3dDynamicHook = void Function(
  Town3dCanvasEngine e,
  Town3dCanvasBuilder b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
);

typedef Town3dDynamicTargetsHook = List<Town3dHitTarget> Function(
  Town3dCornerBake bake,
  Map<String, String> propStates,
  List<Town3dHitTarget> staticTargets,
);

/// Declarative data specification for a 4-corner 3D room scene.
final class Town3dRoomSpec {
  const Town3dRoomSpec({
    required this.roomId,
    required this.floorSpace,
    required this.safeSpots,
    this.obstacles = const [],
    this.doorways = const [],
    this.props = const [],
    this.seats = const [],
    this.windowOpening,
    this.shell,
    this.floorSunPatch,
    this.ceilingLampPool = const (wx: 0.0, wy: -0.1),
    this.targetAliases = const {},
    this.width = 1260,
    this.height = 1080,
    this.scale = 138.0,
    this.originX = 0.0,
    this.originY = 150.0,
    this.supportsCornerTurn = true,
    this.customGeometry,
    this.customPreActors,
    this.customPostActors,
    this.customDynamicTargets,
    this.avoidCompanionPocket,
  });

  final String roomId;
  final Town3dFloorSpace floorSpace;
  final Map<String, TownPoint> safeSpots;
  final List<Town3dObstacleSpec> obstacles;
  final List<Town3dDoorwaySpec> doorways;
  final List<Town3dPropSpec> props;
  final List<Town3dSeatSpec> seats;
  final Town3dWindowOpeningSpec? windowOpening;
  final Town3dShell? shell;
  final ({double centerX, double centerY, double radiusX, double radiusY})?
  floorSunPatch;
  final ({double wx, double wy})? ceilingLampPool;
  final Map<String, String> targetAliases;
  final int width, height;
  final double scale, originX, originY;
  final bool supportsCornerTurn;
  final Town3dGeometryHook? customGeometry;
  final Town3dDynamicHook? customPreActors;
  final Town3dDynamicHook? customPostActors;
  final Town3dDynamicTargetsHook? customDynamicTargets;
  final bool Function(double wx, double wy)? avoidCompanionPocket;
}
