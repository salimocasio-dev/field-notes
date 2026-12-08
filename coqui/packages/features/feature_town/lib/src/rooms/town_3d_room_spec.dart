import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';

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

  PpWorldPoint get center =>
      (x: (minX + maxX) * 0.5, y: (minY + maxY) * 0.5, z: (minZ + maxZ) * 0.5);

  PpProjectedBox project(PpEngine e) =>
      e.projectBox((x: minX, y: minY, z: minZ), (x: maxX, y: maxY, z: maxZ));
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
  final Town3dWorldBox hitBox;
  final Town3dWorldBox? cutawayHitBox;
  final TownPoint? visibleNormal;
  final PpWorldPoint? worldCenter;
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
  final TownPoint? visibleNormal;
  final PpWorldPoint? worldCenter;
  final PpWorldPoint? cutawayWorldCenter;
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
    );
  }

  final String id;
  final String? touchAreaId;
  final double wx, wy, seatZ, facingYaw;
  final TownPoint standPoint;
  final String? occupantActorId;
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
}

/// Visual preset archetype for a declarative [Town3dShell].
enum Town3dShellKind { home, shop, outdoor }

/// Declarative architectural floor, slab, and cutaway wall preset.
final class Town3dShell {
  const Town3dShell({
    required this.kind,
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.75,
    this.wallT = 0.18,
    required this.floorColorA,
    required this.floorColorB,
    required this.wallColor,
    required this.wallBaseColor,
    required this.capColor,
    required this.slabFrontColor,
    required this.slabSideColor,
    required this.slabMarginColor,
    this.tileSize = 0.65,
    this.northWall = true,
    this.southWall = true,
    this.westWall = true,
    this.eastWall = true,
  });

  const Town3dShell.home({
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.75,
    this.wallT = 0.18,
    this.floorColorA = const [168, 118, 78],
    this.floorColorB = const [154, 106, 68],
    this.wallColor = const [234, 218, 194],
    this.wallBaseColor = const [212, 192, 166],
    this.capColor = const [174, 134, 98],
    this.slabFrontColor = const [118, 72, 54],
    this.slabSideColor = const [104, 64, 48],
    this.slabMarginColor = const [92, 62, 48],
    this.tileSize = 0.60,
    this.northWall = true,
    this.southWall = true,
    this.westWall = true,
    this.eastWall = true,
  }) : kind = Town3dShellKind.home;

  const Town3dShell.shop({
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.75,
    this.wallT = 0.18,
    this.floorColorA = const [216, 202, 176],
    this.floorColorB = const [196, 182, 156],
    this.wallColor = const [222, 232, 220],
    this.wallBaseColor = const [178, 198, 182],
    this.capColor = const [96, 128, 112],
    this.slabFrontColor = const [104, 96, 86],
    this.slabSideColor = const [90, 84, 76],
    this.slabMarginColor = const [78, 74, 68],
    this.tileSize = 0.56,
    this.northWall = true,
    this.southWall = true,
    this.westWall = true,
    this.eastWall = true,
  }) : kind = Town3dShellKind.shop;

  const Town3dShell.outdoor({
    this.halfW = 3.0,
    this.halfD = 2.6,
    this.wallH = 2.40,
    this.wallT = 0.18,
    this.floorColorA = const [104, 168, 78],
    this.floorColorB = const [184, 172, 148],
    this.wallColor = const [228, 214, 192],
    this.wallBaseColor = const [198, 184, 162],
    this.capColor = const [166, 144, 118],
    this.slabFrontColor = const [122, 92, 66],
    this.slabSideColor = const [108, 82, 58],
    this.slabMarginColor = const [92, 82, 64],
    this.tileSize = 0.65,
    this.northWall = false,
    this.southWall = false,
    this.westWall = false,
    this.eastWall = false,
  }) : kind = Town3dShellKind.outdoor;

  final Town3dShellKind kind;
  final double halfW, halfD, wallH, wallT, tileSize;
  final List<num> floorColorA,
      floorColorB,
      wallColor,
      wallBaseColor,
      capColor,
      slabFrontColor,
      slabSideColor,
      slabMarginColor;
  final bool northWall, southWall, westWall, eastWall;

  /// Paints this shell's floor, slab sides, cutaway walls, and doorway mats.
  void draw(PpEngine e, PpBuild b, List<Town3dDoorwaySpec> doorways) {
    final hw = halfW, hd = halfD, wt = wallT, wh = wallH;
    final rampA = e.rampOf(floorColorA);
    final rampB = e.rampOf(floorColorB);
    b.planeFace([-hw, -hd, 0.0], [hw * 2, 0.0, 0.0], [0.0, hd * 2, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final wx = -hw + u * hw * 2, wy = -hd + v * hd * 2;
      if (kind == Town3dShellKind.outdoor) {
        final r = wx.abs() <= 0.85 ? rampB : rampA;
        return TownRoom3dRenderer.shadeRamp(e, r, 2.4, wx, wy, 0.18);
      }
      final tx = ((wx + hw) / tileSize).floor();
      final ty = ((wy + hd) / tileSize).floor();
      return TownRoom3dRenderer.shadeRamp(
        e,
        ((tx + ty) & 1) == 0 ? rampA : rampB,
        2.5,
        wx,
        wy,
        0.10,
      );
    }, markGround: true);

    TownRoom3dRenderer.drawSlabSides(
      e,
      b,
      halfW: hw,
      halfD: hd,
      wallT: wt,
      frontColor: slabFrontColor,
      sideColor: slabSideColor,
      marginTone: slabMarginColor,
    );

    final wr = e.rampOf(wallColor), br = e.rampOf(wallBaseColor);
    void wallOrPlinth(
      bool on,
      double nx,
      double ny,
      List<double> o,
      List<double> u,
      double x0,
      double y0,
      double x1,
      double y1,
    ) {
      if (!on) return;
      if (e.cameraFacing(nx, ny) > 0) {
        b.planeFace(o, u, [0.0, 0.0, wh], (su, sv, _, _) {
          final r = sv * wh <= 0.85 ? br : wr;
          return TownRoom3dRenderer.shadeRamp(e, r, 2.5, su * 4, sv * 3, 0.08);
        });
        b.fastBlock(x0, y0, wh, x1, y1, wh + 0.08, capColor);
      } else {
        b.fastBlock(x0, y0, 0.0, x1, y1, 0.14, capColor);
      }
    }

    wallOrPlinth(
      northWall,
      0,
      1,
      [-hw, -hd, 0.0],
      [hw * 2, 0.0, 0.0],
      -hw - wt,
      -hd - wt,
      hw + wt,
      -hd,
    );
    wallOrPlinth(
      southWall,
      0,
      -1,
      [-hw, hd, 0.0],
      [hw * 2, 0.0, 0.0],
      -hw - wt,
      hd,
      hw + wt,
      hd + wt,
    );
    wallOrPlinth(
      westWall,
      1,
      0,
      [-hw, -hd, 0.0],
      [0.0, hd * 2, 0.0],
      -hw - wt,
      -hd,
      -hw,
      hd,
    );
    wallOrPlinth(
      eastWall,
      -1,
      0,
      [hw, -hd, 0.0],
      [0.0, hd * 2, 0.0],
      hw,
      -hd,
      hw + wt,
      hd,
    );

    for (final d in doorways) {
      final m = d.matRect;
      if (d.drawMat && m != null) {
        TownRoom3dRenderer.drawDoorwayMat(
          e,
          b,
          x0: m.x0,
          y0: m.y0,
          x1: m.x1,
          y1: m.y1,
        );
      }
    }
  }
}

typedef Town3dGeometryHook = void Function(
  PpEngine e,
  PpBuild b,
  TownRoomCorner corner,
  TownTimeBlock block,
  Town3dRoomSpec spec,
  List<Town3dHitTarget> hitTargets,
);

typedef Town3dDynamicHook = void Function(
  PpEngine e,
  PpBuild b,
  Town3dCornerBake bake,
  Set<String> activeFlags,
  Map<String, String> propStates,
  int animTick,
  Sprite? windowGuestSprite,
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
}
