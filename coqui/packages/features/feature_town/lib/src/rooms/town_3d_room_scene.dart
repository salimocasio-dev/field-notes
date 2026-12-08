import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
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
  void setWindowGuestSprite(Sprite? sprite) => _windowGuestSprite = sprite;

  @override
  TownPicRect? windowOpeningScreenRect(Town3dCornerBake bake) {
    final w = spec.windowOpening;
    if (w == null || !w.visibleCorners.contains(bake.corner)) return null;
    final box = bake.engine.projectBox(
      (x: w.minX + w.glassInset, y: w.minY, z: w.minZ + w.glassInset),
      (x: w.maxX - w.glassInset, y: w.maxY, z: w.maxZ - w.glassInset),
    );
    return (
      x: box.minX.clamp(0.0, bake.engine.W - 1.0),
      y: box.minY.clamp(0.0, bake.engine.H - 1.0),
      w: math.max(1.0, box.maxX - box.minX),
      h: math.max(1.0, box.maxY - box.minY),
    );
  }

  /// Blits [guest]'s upper torso and head (~65%) centered and clipped to [winRect].
  static void blitWindowGuestSprite(
    PpEngine e,
    Sprite guest,
    TownPicRect winRect,
  ) {
    final cropH = math.max(1, (guest.h * 0.65).round());
    final scale = math.min(
      (winRect.w * 0.88) / math.max(1, guest.w),
      (winRect.h * 0.94) / cropH,
    );
    final dstW = math.max(1, (guest.w * scale).round());
    final dstH = math.max(1, (cropH * scale).round());
    final left = (winRect.x + (winRect.w - dstW) * 0.5).round();
    final top = (winRect.y + winRect.h - dstH).round();
    final minX = math.max(0, winRect.x.floor());
    final maxX = math.min(e.W - 1, (winRect.x + winRect.w).ceil());
    final minY = math.max(0, winRect.y.floor());
    final maxY = math.min(e.H - 1, (winRect.y + winRect.h).ceil());

    for (var dy = 0; dy < dstH; dy++) {
      final iy = top + dy;
      if (iy < minY || iy > maxY) continue;
      final srcRow = math.min(cropH - 1, (dy / scale).floor()) * guest.w;
      final dstRow = iy * e.W;
      for (var dx = 0; dx < dstW; dx++) {
        final ix = left + dx;
        if (ix < minX || ix > maxX) continue;
        final px =
            guest.px[srcRow + math.min(guest.w - 1, (dx / scale).floor())];
        if (((px >> 24) & 0xFF) < 128) continue;
        e.pix[dstRow + ix] = (0xFF000000 | (px & 0x00FFFFFF)) & 0xFFFFFFFF;
      }
    }
  }

  /// Resolves an actor's 3D stage placement, bypassing floor clamping when seated.
  static Town3dActorPlacement resolveActorPlacement({
    required Town3dCornerBake bake,
    required TownPoint floorPos,
    Town3dSeatSpec? seat,
    double fallbackYaw = math.pi / 2,
    double shadowR = 0.42,
  }) {
    if (seat != null) {
      final p = bake.projectWorld(seat.wx, seat.wy, seat.seatZ);
      return Town3dActorPlacement(
        sx: p.x,
        sy: p.y,
        d: p.d + 0.08,
        facingYaw: seat.facingYaw,
        shadowR: 0.0,
        seated: true,
        worldX: seat.wx,
        worldY: seat.wy,
        worldZ: seat.seatZ,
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
  }) => Town3dBubbles.paintThoughtBubbles(
    engine,
    wantItemByActor: wantItemByActor,
    actorRects: actorRects,
    itemSprites: itemSprites,
    animTick: animTick,
    scale: scale,
  );

  @override
  void buildRoomGeometry(
    PpEngine e,
    PpBuild b,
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
    PpEngine e,
    List<Town3dHitTarget> out, {
    required String id,
    required Town3dWorldBox box,
    String? touchAreaId,
    String? itemId,
    String? doorwayId,
    PpWorldPoint? worldCenter,
    TownPoint? standWorld,
  }) => out.add(
    Town3dHitTarget(
      id: id,
      touchAreaId: touchAreaId,
      itemId: itemId,
      doorwayId: doorwayId,
      box: box.project(e),
      worldCenter: worldCenter ?? box.center,
      standPoint: standWorld != null
          ? standAtWorld(standWorld.x, standWorld.y)
          : null,
      smallThreshold: smallHitThreshold,
    ),
  );

  void _emitDoorways(PpEngine e, List<Town3dHitTarget> out) {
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
    PpEngine e,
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
    } else if (w.cutawayBox != null) {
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
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out,
  ) {
    for (final p in spec.props) {
      if (p.propId != null) {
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
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) {
    final w = spec.windowOpening;
    final guest = _windowGuestSprite;
    if (w != null && !w.customRendered && guest != null) {
      final winRect = windowOpeningScreenRect(bake);
      if (winRect != null) blitWindowGuestSprite(e, guest, winRect);
    }
    spec.customPreActors?.call(
      e,
      PpBuild(e),
      bake,
      activeFlags,
      propStates,
      animTick,
      guest,
    );
  }

  @override
  void renderDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) => spec.customPostActors?.call(
    e,
    PpBuild(e),
    bake,
    activeFlags,
    propStates,
    animTick,
    _windowGuestSprite,
  );

  @override
  void drawDynamicPreActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) => renderDynamicPreActors(e, bake, activeFlags, animTick);

  @override
  void drawDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) => renderDynamicPostActors(e, bake, activeFlags, animTick);
}
