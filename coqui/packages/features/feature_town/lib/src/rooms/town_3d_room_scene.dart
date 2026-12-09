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

  /// Blits [guest]'s upright head-and-shoulders bust clipped strictly to the
  /// 3D window quad (`[minX..maxX] x [minZ..maxZ]` at depth plane [y]).
  static void blitWindowGuestInQuad(
    PpEngine e,
    Sprite guest, {
    required double minX,
    required double maxX,
    required double y,
    required double minZ,
    required double maxZ,
  }) {
    final s0 = e.project(minX, y, minZ);
    final s1 = e.project(maxX, y, minZ);
    final s2 = e.project(minX, y, maxZ);
    final dsxU = s1.sx - s0.sx;
    final dsyU = s1.sy - s0.sy;
    final ddU = s1.d - s0.d;
    final dsxV = s2.sx - s0.sx;
    final dsyV = s2.sy - s0.sy;
    final ddV = s2.d - s0.d;
    final det = dsxU * dsyV - dsyU * dsxV;
    if (det.abs() < 1e-9) return;
    final invDet = 1.0 / det;
    final dudx = dsyV * invDet;
    final dudy = -dsxV * invDet;
    final dvdx = -dsyU * invDet;
    final dvdy = dsxU * invDet;

    final cx = (minX + maxX) * 0.5;
    final pBot = e.project(cx, y, minZ);
    final pTop = e.project(cx, y, maxZ);
    final winScreenW = (s1.sx - s0.sx).abs();
    final winScreenH = (pBot.sy - pTop.sy).abs();
    final cropH = math.max(1, (guest.h * 0.52).round());
    final scale = math.min(
      (winScreenW * 0.78) / math.max(1, guest.w),
      (winScreenH * 0.90) / cropH,
    );
    final dstW = math.max(1, (guest.w * scale).round());
    final dstH = math.max(1, (cropH * scale).round());
    final left = (pBot.sx - dstW * 0.5).round();
    final top = (pBot.sy - dstH + winScreenH * 0.06).round();

    for (var dy = 0; dy < dstH; dy++) {
      final iy = top + dy;
      if (iy < 0 || iy >= e.H) continue;
      final srcRow = math.min(cropH - 1, (dy / scale).floor()) * guest.w;
      final dstRow = iy * e.W;
      for (var dx = 0; dx < dstW; dx++) {
        final ix = left + dx;
        if (ix < 0 || ix >= e.W) continue;
        final rx = ix + 0.5 - s0.sx;
        final ry = iy + 0.5 - s0.sy;
        final u = rx * dudx + ry * dudy;
        final v = rx * dvdx + ry * dvdy;
        if (u < 0.0 || u > 1.0 || v < 0.0 || v > 1.0) continue;
        final pixelD = s0.d + u * ddU + v * ddV;
        final idx = dstRow + ix;
        if (pixelD < e.zb[idx]) continue;
        final srcX = math.min(guest.w - 1, (dx / scale).floor());
        final px = guest.px[srcRow + srcX];
        final a = (px >>> 24) & 0xFF;
        if (a == 0) continue;
        if (a >= 250) {
          e.pix[idx] = (0xFF000000 | (px & 0xFFFFFF)) & 0xFFFFFFFF;
        } else {
          final bg = e.pix[idx];
          e.pix[idx] = e.rgb(
            (px & 255) * a / 255 + (bg & 255) * (255 - a) / 255,
            ((px >> 8) & 255) * a / 255 + ((bg >> 8) & 255) * (255 - a) / 255,
            ((px >> 16) & 255) * a / 255 + ((bg >> 16) & 255) * (255 - a) / 255,
          );
        }
        if (a >= 128) e.zb[idx] = pixelD;
      }
    }
  }

  /// Blits [guest] inside the glass opening of [w].
  static void blitWindowGuestInOpening(
    PpEngine e,
    Sprite guest,
    Town3dWindowOpeningSpec w,
  ) => blitWindowGuestInQuad(
    e,
    guest,
    minX: w.minX + w.glassInset,
    maxX: w.maxX - w.glassInset,
    y: w.minY + 0.01,
    minZ: w.minZ + w.glassInset,
    maxZ: w.maxZ - w.glassInset,
  );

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
    if (w != null &&
        !w.customRendered &&
        guest != null &&
        w.visibleCorners.contains(bake.corner)) {
      blitWindowGuestInOpening(e, guest, w);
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
