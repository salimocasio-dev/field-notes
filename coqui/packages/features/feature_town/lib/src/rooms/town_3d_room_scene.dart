import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_3d_shell.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_room_art.dart';

/// Resolved 3D picture-space placement and orientation for a stage actor.
final class Town3dActorPlacement {
  const Town3dActorPlacement({
    required this.sx,
    required this.sy,
    required this.d,
    required this.facingYaw,
    required this.shadowR,
    required this.seated,
    required this.worldX,
    required this.worldY,
    required this.worldZ,
  });

  final double sx, sy, d, facingYaw, shadowR, worldX, worldY, worldZ;
  final bool seated;
}

/// Data-driven 4-corner 3D room scene powered by a [Town3dRoomSpec].
final class Town3dSpecRoomScene extends Town3dRoomScene {
  Town3dSpecRoomScene({
    required this.spec,
    super.pointPack,
    super.angledPropPack,
  });

  final Town3dRoomSpec spec;
  Sprite? _windowGuestSprite;
  String? _windowGuestCacheKey;

  @override
  String get roomId => spec.roomId;
  @override
  bool get supportsCornerTurn => spec.supportsCornerTurn;
  @override
  int get width => spec.width;
  @override
  int get height => spec.height;
  @override
  double get scale => spec.scale;
  @override
  double get originX => spec.originX;
  @override
  double get originY => spec.originY;
  @override
  Town3dFloorSpace get roomFloorSpace => spec.floorSpace;
  @override
  Map<String, TownPoint> get roomSafeSpots => spec.safeSpots;

  @override
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    for (final o in spec.obstacles) o.toObstacleRect(spec.floorSpace),
  ]);

  @override
  List<Town3dSeatSpec> get seats => spec.seats;
  @override
  Town3dWindowOpeningSpec? get windowOpening => spec.windowOpening;
  @override
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch => spec.floorSunPatch;
  @override
  ({double wx, double wy})? get ceilingLampPool => spec.ceilingLampPool;
  @override
  Map<String, String> get highlightTargetAliases => spec.targetAliases;

  @override
  TownPoint? doorwayThresholdPoint(String doorwayId) {
    for (final d in spec.doorways) {
      if (d.id == doorwayId) {
        return standAtWorld(d.thresholdWorld.x, d.thresholdWorld.y);
      }
    }
    return null;
  }

  @override
  TownPoint? doorwayArrivalPoint(String doorwayId) {
    for (final d in spec.doorways) {
      if (d.id == doorwayId && d.arrivalWorld != null) {
        return standAtWorld(d.arrivalWorld!.x, d.arrivalWorld!.y);
      }
    }
    return null;
  }

  @override
  bool isDisfavoredApproachPoint(TownPoint layoutPoint) {
    final hook = spec.avoidCompanionPocket;
    if (hook == null) return false;
    final w = spec.floorSpace.toWorld(layoutPoint.x, layoutPoint.y);
    return hook(w.x, w.y);
  }

  @override
  List<Town3dHitTarget> resolveHitTargets(
    Town3dCornerBake bake, {
    Map<String, String> propStates = const {},
  }) {
    final hook = spec.customDynamicTargets;
    if (hook == null) return bake.hitTargets;
    return hook(bake, propStates, bake.hitTargets);
  }

  @override
  void setWindowGuestSprite(Sprite? sprite, {String? cacheKey}) {
    _windowGuestSprite = sprite;
    _windowGuestCacheKey = cacheKey;
  }

  @override
  TownPicRect? windowOpeningScreenRect(Town3dCornerBake bake) {
    final w = spec.windowOpening;
    if (w == null || !w.visibleCorners.contains(bake.corner)) return null;
    final box = bake.projection.projectBox(
      (x: w.minX + w.glassInset, y: w.minY, z: w.minZ + w.glassInset),
      (x: w.maxX - w.glassInset, y: w.maxY, z: w.maxZ - w.glassInset),
    );
    return (
      x: box.minX.clamp(0.0, bake.width - 1.0),
      y: box.minY.clamp(0.0, bake.height - 1.0),
      w: math.max(1.0, box.maxX - box.minX),
      h: math.max(1.0, box.maxY - box.minY),
    );
  }

  /// Blits [guest]'s upright head-and-shoulders bust clipped strictly to the
  /// 3D window quad (`[minX..maxX] x [minZ..maxZ]` at depth plane [y]).
  static void blitWindowGuestInQuad(
    Town3dCanvasEngine e,
    Sprite guest, {
    required double minX,
    required double maxX,
    required double y,
    required double minZ,
    required double maxZ,
    String? cacheKey,
  }) => blitWindowGuestInQuad3d(
    e,
    guest,
    minX: minX,
    maxX: maxX,
    y: y,
    minZ: minZ,
    maxZ: maxZ,
    cacheKey: cacheKey,
  );

  /// Blits [guest] inside the glass opening of [w].
  static void blitWindowGuestInOpening(
    Town3dCanvasEngine e,
    Sprite guest,
    Town3dWindowOpeningSpec w, {
    String? cacheKey,
  }) => blitWindowGuestInQuad(
    e,
    guest,
    minX: w.minX + w.glassInset,
    maxX: w.maxX - w.glassInset,
    y: w.minY + 0.01,
    minZ: w.minZ + w.glassInset,
    maxZ: w.maxZ - w.glassInset,
    cacheKey: cacheKey,
  );

  /// Resolves an actor's 3D stage placement, bypassing floor clamping when seated.
  static Town3dActorPlacement resolveActorPlacement({
    required Town3dCornerBake bake,
    required TownPoint floorPos,
    Town3dSeatSpec? seat,
    bool tuckedIn = false,
    double fallbackYaw = math.pi / 2,
    double shadowR = 0.42,
  }) {
    if (seat != null) {
      // The cropped sleeper contains only the part above the quilt. Anchor
      // its centre on the pillow surface, not the middle of the mattress.
      final sleeping = seat.isLying && tuckedIn;
      final y = seat.wy - (sleeping ? .48 : 0);
      final z = seat.seatZ + (sleeping ? .23 : 0);
      final p = bake.projectWorld(seat.wx, y, z);
      return Town3dActorPlacement(
        sx: p.x,
        sy: p.y,
        d: p.d + (seat.isLying ? 0.08 : 0.64),
        facingYaw: seat.facingYaw,
        shadowR: 0.0,
        seated: true,
        worldX: seat.wx,
        worldY: y,
        worldZ: z,
      );
    }
    final w = bake.floorSpace.toWorld(floorPos.x, floorPos.y);
    final p = bake.projectWorld(w.x, w.y, 0.0);
    return Town3dActorPlacement(
      sx: p.x,
      sy: p.y,
      d: p.d,
      facingYaw: fallbackYaw,
      shadowR: shadowR,
      seated: false,
      worldX: w.x,
      worldY: w.y,
      worldZ: 0.0,
    );
  }

  /// Paints actor thought bubbles using [Town3dBubbles.paintThoughtBubbles].
  static void paintThoughtBubbles(
    PpEngine engine, {
    required Map<String, String> wantItemByActor,
    required Map<String, TownPicRect> actorRects,
    required Map<String, Sprite> itemSprites,
    required int animTick,
    int scale = 3,
    Set<String> goldActorIds = const {},
  }) => Town3dBubbles.paintThoughtBubbles(
    engine,
    wantItemByActor: wantItemByActor,
    actorRects: actorRects,
    itemSprites: itemSprites,
    animTick: animTick,
    scale: scale,
    goldActorIds: goldActorIds,
  );

  @override
  void buildRoomGeometry(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  ) {
    final shell = spec.shell;
    if (shell != null) shell.draw(e, b, spec.doorways);
    spec.customGeometry?.call(e, b, corner, block, spec, hitTargets);
    _emitDoorways(e, hitTargets);
    _emitWindowOpening(e, corner, hitTargets);
    _emitProps(e, b, corner, hitTargets);
  }

  void _addBoxTarget(
    Town3dCanvasEngine e,
    List<Town3dHitTarget> out, {
    required String id,
    required Town3dWorldBox box,
    String? touchAreaId,
    String? itemId,
    String? doorwayId,
    Town3dWorldPoint? worldCenter,
    TownPoint? standWorld,
  }) => out.add(
    Town3dHitTarget(
      id: id,
      touchAreaId: touchAreaId,
      itemId: itemId,
      doorwayId: doorwayId,
      box: box.project(e.projection),
      worldCenter: worldCenter ?? box.center,
      standPoint: standWorld != null
          ? standAtWorld(standWorld.x, standWorld.y)
          : null,
      smallThreshold: smallHitThreshold,
    ),
  );

  void _emitDoorways(Town3dCanvasEngine e, List<Town3dHitTarget> out) {
    for (final d in spec.doorways) {
      final vis =
          d.visibleNormal == null ||
          e.cameraFacing(d.visibleNormal!.x, d.visibleNormal!.y) > 0;
      final wb = vis ? d.hitBox : (d.cutawayHitBox ?? d.hitBox);
      _addBoxTarget(
        e,
        out,
        id: d.id,
        doorwayId: d.id,
        box: wb,
        worldCenter: d.worldCenter,
        standWorld: d.standWorld,
      );
      if (d.touchAreaId != null || d.itemId != null) {
        _addBoxTarget(
          e,
          out,
          id: d.touchAreaId ?? '${d.id}_touch',
          touchAreaId: d.touchAreaId,
          itemId: d.itemId,
          box: wb,
          worldCenter: d.worldCenter,
          standWorld: d.touchStandWorld ?? d.standWorld,
        );
      }
    }
  }

  void _emitWindowOpening(
    Town3dCanvasEngine e,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    final w = spec.windowOpening;
    if (w == null) return;
    if (w.visibleCorners.contains(corner)) {
      _addBoxTarget(
        e,
        out,
        id: '${w.id}_shutter_left',
        touchAreaId: w.touchAreaId,
        itemId: w.itemId,
        box: w.leftShutterBox,
        standWorld: w.standWorld,
      );
      _addBoxTarget(
        e,
        out,
        id: '${w.id}_shutter_right',
        touchAreaId: w.touchAreaId,
        itemId: w.itemId,
        box: w.rightShutterBox,
        standWorld: w.standWorld,
      );
      _addBoxTarget(
        e,
        out,
        id: w.touchAreaId,
        touchAreaId: w.touchAreaId,
        itemId: w.itemId,
        box:
            w.hitBox ??
            Town3dWorldBox(
              minX: w.minX,
              minY: w.minY,
              minZ: w.minZ,
              maxX: w.maxX,
              maxY: w.maxY,
              maxZ: w.maxZ,
            ),
        standWorld: w.standWorld,
      );
    } else if (w.cutawayBox != null && e.cameraFacing(0, 1) > 0) {
      _addBoxTarget(
        e,
        out,
        id: w.touchAreaId,
        touchAreaId: w.touchAreaId,
        itemId: w.itemId,
        box: w.cutawayBox!,
        standWorld: w.standWorld,
      );
    }
  }

  void _emitProps(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    for (final p in spec.props) {
      if (p.propId != null) {
        if (p.visibleNormal != null &&
            e.cameraFacing(p.visibleNormal!.x, p.visibleNormal!.y) <= 0) {
          continue;
        }
        placeProp(
          e,
          b,
          corner,
          out,
          id: p.id,
          touchAreaId: p.touchAreaId,
          itemId: p.itemId,
          propId: p.propId!,
          wx: p.wx,
          wy: p.wy,
          floorZ: p.floorZ,
          propScale: p.propScale,
          angledHeightPx: p.angledHeightPx,
          yaw: p.yaw,
          facingYaw: p.facingYaw,
          castShadow: p.castShadow,
          surfaceContactShadow: p.surfaceContactShadow,
          standPoint: p.standWorld != null
              ? standAtWorld(p.standWorld!.x, p.standWorld!.y)
              : null,
          fallbackSize: p.fallbackSize,
          fallbackColor: p.fallbackColor,
          xSlice: p.xSlice,
        );
      } else if (p.hitBox != null &&
          (p.touchAreaId != null || p.itemId != null)) {
        final vis =
            p.visibleNormal == null ||
            e.cameraFacing(p.visibleNormal!.x, p.visibleNormal!.y) > 0;
        if (!vis && p.omitHitBoxWhenCutaway) continue;
        final wb = vis ? p.hitBox! : (p.cutawayHitBox ?? p.hitBox!);
        _addBoxTarget(
          e,
          out,
          id: p.id,
          touchAreaId: p.touchAreaId,
          itemId: p.itemId,
          box: wb,
          worldCenter: vis
              ? p.worldCenter
              : (p.cutawayWorldCenter ?? p.worldCenter),
          standWorld: p.standWorld,
        );
      }
    }
  }

  @override
  void renderDynamicPreActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) {
    final w = spec.windowOpening;
    final guest = _windowGuestSprite;
    if (w != null &&
        !w.customRendered &&
        guest != null &&
        w.visibleCorners.contains(bake.corner)) {
      blitWindowGuestInOpening(e, guest, w, cacheKey: _windowGuestCacheKey);
    }
    spec.customPreActors?.call(
      e,
      Town3dCanvasBuilder(e),
      bake,
      activeFlags,
      propStates,
      animTick,
      guest,
    );
  }

  @override
  void renderDynamicPostActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) => spec.customPostActors?.call(
    e,
    Town3dCanvasBuilder(e),
    bake,
    activeFlags,
    propStates,
    animTick,
    _windowGuestSprite,
  );

  @override
  void drawDynamicPreActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) => renderDynamicPreActors(e, bake, activeFlags, animTick);

  @override
  void drawDynamicPostActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) => renderDynamicPostActors(e, bake, activeFlags, animTick);
}
