import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_light.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/rooms/town_3d_frame_cache.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_need_icons.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Projected 3D actor record ready for GPU shadow casting, depth-sort, and drawing.
final class Town3dStageActor {
  const Town3dStageActor({
    required this.sprite,
    required this.lx,
    required this.ly,
    required this.sx,
    required this.sy,
    required this.d,
    required this.shadowR,
    this.seated = false,
    this.sortAtFoot = false,
    this.anchorY,
    this.cacheKey = '',
    this.worldX,
    this.worldY,
    this.worldZ = 0.0,
    this.dstW,
    this.dstH,
    this.slotKey,
  });

  factory Town3dStageActor.fromPlacement(
    Sprite sprite,
    TownPoint floor,
    Town3dActorPlacement p, {
    double syOffset = 0.0,
    double sxOffset = 0.0,
    double? d,
    double? shadowR,
    bool? seated,
    int? anchorY,
    String cacheKey = '',
    double? dstW,
    double? dstH,
    String? slotKey,
  }) => Town3dStageActor(
    sprite: sprite,
    lx: floor.x,
    ly: floor.y,
    sx: p.sx + sxOffset,
    sy: p.sy + syOffset,
    d: d ?? p.d,
    shadowR: shadowR ?? p.shadowR,
    seated: seated ?? p.seated,
    sortAtFoot: !p.seated,
    anchorY: anchorY,
    cacheKey: cacheKey,
    worldX: p.worldX,
    worldY: p.worldY,
    worldZ: p.worldZ,
    dstW: dstW,
    dstH: dstH,
    slotKey: slotKey,
  );

  final Sprite sprite;
  final double lx;
  final double ly;
  final double sx;
  final double sy;
  final double d;
  final double shadowR;
  final bool seated;
  final bool sortAtFoot;
  final int? anchorY;
  final String cacheKey;
  final double? worldX, worldY;
  final double worldZ;
  final double? dstW, dstH;
  final String? slotKey;
}

/// Polymorphic 3D stage painter, seat/spot resolver, and window-guest compositor.
abstract final class Town3dStagePainter {
  static final Town3dSortedInteriorCache _sortedInteriorCache =
      Town3dSortedInteriorCache();

  /// Resolves an NPC's spot, preferring [scene3d.roomSafeSpots] over [layout.spots].
  static TownPoint? resolveNpcSpot({
    required TownNpc npc,
    required TownRoomLayout layout,
    Town3dRoomScene? scene3d,
    NpcStageView? guest,
    String? effectiveCompanionId,
  }) {
    final keys = <String>[
      if (guest != null) ...[
        if (guest.location == 'holding_door') ...[
          '${npc.id}_door_spot',
          'abuela_door_spot',
        ],
        if (guest.location == 'at_window') '${npc.id}_window_spot',
        if (guest.spotId != null) guest.spotId!,
        'guest_${npc.id}_spot',
      ],
      '${npc.id}_spot',
      if (npc.id == effectiveCompanionId) 'companion_spot',
      npc.id,
      'npc_${npc.id}',
      npc.role,
      if (npc.role == 'clerk') 'clerk',
    ];
    for (final k in keys) {
      final p = scene3d?.roomSafeSpots[k] ?? layout.spots[k];
      if (p != null) return p;
    }
    return null;
  }

  static bool _isNearSeat(
    Town3dRoomScene scene3d,
    Town3dSeatSpec seat,
    TownPoint pos,
  ) {
    const maxDistSq = 24.0 * 24.0;
    final sdx = pos.x - seat.standPoint.x;
    final sdy = pos.y - seat.standPoint.y;
    if (sdx * sdx + sdy * sdy <= maxDistSq) return true;
    final seatLayout = scene3d.roomFloorSpace.toLayout(seat.wx, seat.wy);
    final cdx = pos.x - seatLayout.x;
    final cdy = pos.y - seatLayout.y;
    return cdx * cdx + cdy * cdy <= maxDistSq;
  }

  /// The seat [actorId] takes: [explicitSeatId] once stopped and standing near
  /// it (for the player), else the one the room script names while standing near
  /// it, else an assigned `occupantActorId` seat for NPCs when no script
  /// overrides it.
  static Town3dSeatSpec? _resolveSeat({
    required Town3dRoomScene scene3d,
    required String actorId,
    required bool isWalking,
    String? explicitSeatId,
    String? scriptSeatId,
    TownPoint? actorPos,
  }) {
    if (isWalking) return null;
    if (explicitSeatId != null) {
      final seat = scene3d.seatById(explicitSeatId);
      if (seat == null) return null;
      if (actorId == 'player' &&
          actorPos != null &&
          !_isNearSeat(scene3d, seat, actorPos)) {
        return null;
      }
      return seat;
    }
    if (scriptSeatId != null) {
      final seat = scene3d.seatById(scriptSeatId);
      if (seat == null) return null;
      if (actorPos != null && !_isNearSeat(scene3d, seat, actorPos)) {
        return null;
      }
      return seat;
    }
    if (actorId != 'player') {
      for (final seat in scene3d.seats) {
        if (seat.occupantActorId == actorId &&
            (actorPos == null || _isNearSeat(scene3d, seat, actorPos))) {
          return seat;
        }
      }
    }
    return null;
  }

  /// Resolves the player's active [Town3dSeatSpec], if seated.
  static Town3dSeatSpec? resolvePlayerSeat({
    required Town3dRoomScene scene3d,
    required CreatorPose playerPose,
    String? explicitSeatId,
    RoomScript? roomScript,
    TownPoint? playerPos,
  }) => _resolveSeat(
    scene3d: scene3d,
    actorId: 'player',
    isWalking: playerPose == CreatorPose.walk,
    explicitSeatId: explicitSeatId,
    scriptSeatId: roomScript?.playerSeatId,
    actorPos: playerPos,
  );

  /// Resolves an NPC's active [Town3dSeatSpec], if seated.
  static Town3dSeatSpec? resolveNpcSeat({
    required Town3dRoomScene scene3d,
    required String npcId,
    required bool isWalking,
    Map<String, String> explicitNpcSeatIds = const {},
    RoomScript? roomScript,
    TownPoint? npcPos,
  }) => _resolveSeat(
    scene3d: scene3d,
    actorId: npcId,
    isWalking: isWalking,
    explicitSeatId: explicitNpcSeatIds[npcId],
    scriptSeatId: roomScript?.npcs[npcId]?.seatId,
    actorPos: npcPos,
  );

  /// Syncs the legacy porch overlay flags from the room script's views.
  static void applyRoomPlayFlags(
    Set<String> flags,
    RoomScript? script, {
    Map<String, String> propStates = const {},
  }) {
    if (script == null && propStates.isEmpty) return;
    void set(String k, bool on) => on ? flags.add(k) : flags.remove(k);
    final states = propStates.isNotEmpty ? propStates : script!.propStates;
    final held = script?.heldItem;
    set('family_front_door_open', states['porch_door'] == 'open');
    set('porch_shutters_closed', states['porch_shutters'] == 'closed');
    for (final e in states.entries) {
      if (e.value == 'drooping') flags.add('porch_plant_${e.key}_drooping');
      if (e.value == 'held') flags.add('porch_thing_held_${e.key}');
    }
    String? liquid(String id) =>
        held?.id == id ? held!.liquidId ?? 'empty' : states[id];
    const bottle = 'porch_water_bottle';
    final pours = held?.id == bottle
        ? held!.poursLeft
        : int.tryParse(states[bottle]?.split(':').last ?? '');
    if (pours != null) flags.add('porch_water_pours_${pours.clamp(0, 3)}');
    if (liquid('porch_water_glass') == 'water') {
      flags.add('porch_water_glass_water');
    }
    final juice = liquid('porch_mama_juice');
    if (juice == 'water') {
      flags.add('porch_mama_juice_water');
    } else if (juice == 'empty') {
      flags.add('porch_mama_juice_empty');
    }
  }

  /// Fixture and thing state tokens for dynamic 3D scene hooks.
  static Map<String, String> buildPropStates(RoomScript? script) =>
      script?.propStates ?? const {};

  /// Composes the guest sprite inside [scene3d.windowOpening] when visible & open.
  static Sprite? composeWindowGuest({
    required Town3dRoomScene scene3d,
    required Town3dCornerBake bake,
    required TownPack pack,
    required RoomScript? roomScript,
    required Set<String> activeFlags,
    required TownRoomCorner corner,
    required int animTick,
    required TownLight light,
    required bool useAngled3d,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required Map<String, TownPicRect> npcHitRects,
    Map<String, TownDrawnFigure>? npcDrawnOut,
    Map<String, String> propStates = const {},
    bool forceWindowGuest = false,
    bool applyLight = true,
  }) => TownNpcPoses.composeWindowGuest(
    scene3d: scene3d,
    bake: bake,
    pack: pack,
    roomScript: roomScript,
    activeFlags: activeFlags,
    corner: corner,
    animTick: animTick,
    light: light,
    useAngled3d: useAngled3d,
    spritePack: spritePack,
    angledSpritePack: angledSpritePack,
    npcHitRects: npcHitRects,
    npcDrawnOut: npcDrawnOut,
    propStates: propStates,
    forceWindowGuest: forceWindowGuest,
    applyLight: applyLight,
  );

  /// Builds an immutable GPU [Town3dFrameState] for one 3D room frame:
  /// dynamic pre/post ops, standing shadows, depth-sorted actor sprite ops,
  /// coaching feedback geometry, and thought bubbles.
  static Town3dFrameState build3dFrame({
    required Town3dRoomScene scene3d,
    required TownRoomLayout layout,
    required TownPoint Function(TownRoomDoorway) doorwayThresholdPoint,
    required Map<NeedArea, Sprite> needSprites,
    required TownItemIcons itemSprites,
    required Town3dCornerBake bake,
    required List<num> cam,
    double topClearPicY = 0.0,
    required Set<String> activeFlags,
    required Map<String, String> propStates,
    required int animTick,
    double animTimeSeconds = 0.0,
    required List<Town3dStageActor> actors3d,
    required double playerProjX,
    required double playerProjY,
    required Sprite playerRoomSprite,
    required int slumpOffsetY,
    required NeedArea? topNeed,
    required Set<String> lockedTouchAreaIds,
    required List<String> listeningOptionItemIds,
    required String? guidedTargetItemId,
    required String? guidedDoorwayId,
    required String? heldCorrectionItemId,
    String? counterPlacedItemId,
    required TownPicRect? primaryNpcRect,
    required String? highlightTouchAreaId,
    required int sparkleTicks,
    Map<String, TownPicRect> npcHitRects = const {},
    TownPicRect? playerRect,
    Map<String, String> actorWantItemIds = const {},
    Set<String> goldActorIds = const {},
    Sprite? windowGuestSprite,
    String? windowGuestCacheKey,
    String? windowGuestNpcId,
    TownPicRect? musicNoteRect,
    bool reduceMotion = false,
    int idleEscalationStage = 0,
    TownPoint? tapRingPicPos,
    bool tapRingIsInteractive = false,
    int tapRingTicks = 0,
    String? tapBounceTargetId,
    int tapBounceTicks = 0,
    double? smoothTapRingProgress,
    double? smoothTapBounceProgress,
    bool hasIdleNpcFrames = false,
    bool hasAnimalHops = false,
    String? tappedTargetHighlightId,
    RoomNeedCue? activeNeedCue,
    void Function(TownPicRect)? needBounds,
    bool showEmptyKidMicBubble = false,
    Set<String> softOutlineTargetIds = const {},
    List<({String itemId, TownPropKind kind, TownPicRect rect})>
        activePlacedItems =
        const [],
  }) {
    final pw = bake.width.toDouble();
    final ph = bake.height.toDouble();

    scene3d.setWindowGuestSprite(
      windowGuestSprite,
      cacheKey: windowGuestCacheKey,
    );
    final scenePreOps = scene3d.resolveDynamicPreOps(
      bake,
      activeFlags,
      animTick,
      animTimeSeconds: animTimeSeconds,
      propStates: propStates,
    );
    scene3d.setWindowGuestSprite(null);

    Town3dCanvasEngine? shadowEngine;
    final actorOps = <Town3dSpriteOp>[];
    for (var i = 0; i < actors3d.length; i++) {
      final a = actors3d[i];
      final w = bake.floorSpace.toWorld(a.lx, a.ly);
      final wx = a.worldX ?? w.x;
      final wy = a.worldY ?? w.y;
      final wz = a.worldZ;
      final c = bake.projection.toCameraSpace(wx, wy, wz);
      final dw = a.dstW ?? a.sprite.w.toDouble();
      final dh = a.dstH ?? a.sprite.h.toDouble();
      final ay = (a.anchorY ?? (dh - 1.0)).toDouble();
      final ax = dw * 0.5;
      final halfSpan = a.sortAtFoot ? 0.0 : 0.24;
      final cacheKey = a.cacheKey.isNotEmpty
          ? a.cacheKey
          : 'actor|${spritePixelHash(a.sprite)}';
      final actorOp = Town3dSpriteOp(
        layer: Town3dDrawLayer.interior,
        minCx: c.cx - halfSpan,
        maxCx: c.cx + halfSpan,
        minCy: c.cy - halfSpan,
        maxCy: c.cy + halfSpan,
        minZ: wz,
        maxZ: wz + math.max(0.45, dh / bake.scale),
        minSx: a.sx - ax,
        maxSx: a.sx - ax + dw,
        minSy: a.sy - ay,
        maxSy: a.sy - ay + dh,
        sortDepth: a.d,
        order: i,
        cacheKey: cacheKey,
        sprite: a.sprite,
        sx: a.sx,
        sy: a.sy,
        anchorX: ax,
        anchorY: ay,
        dstW: dw,
        dstH: dh,
        sortAtFoot: a.sortAtFoot,
        slotKey: a.slotKey,
      );
      actorOps.add(actorOp);
      if (!a.seated && a.shadowR > 0.0) {
        shadowEngine ??= Town3dCanvasEngine(bake.projection);
        shadowEngine.castShadow(wx, wy, 0.0, a.shadowR, 0.28, actorOp);
      }
    }
    final dynamicPreOps = shadowEngine == null
        ? scenePreOps
        : List<Town3dDrawOp>.unmodifiable([
            ...scenePreOps,
            ...shadowEngine.ops,
          ]);

    final dynamicPostOps = scene3d.resolveDynamicPostOps(
      bake,
      activeFlags,
      animTick,
      animTimeSeconds: animTimeSeconds,
      propStates: propStates,
    );

    final sortedInteriorOps = _sortedInteriorCache.resolve(
      bake: bake,
      scenePreOps: scenePreOps,
      actorOps: actorOps,
      dynamicPostOps: dynamicPostOps,
    );

    TownPicRect? rect3d(String key) => TownNpcPoses.rect3d(
      scene3d,
      bake,
      key,
      npcHitRects: npcHitRects,
      playerRect: playerRect,
      propStates: propStates,
    );

    final neededItemSprites = <String, Sprite>{};
    void collectItemSprite(String id) {
      final s = itemSprites[id];
      if (s != null) neededItemSprites[id] = s;
    }

    final actorWants =
        <({String actorId, String itemId, TownPicRect rect, bool gold})>[];
    final allActorRects = {...npcHitRects, 'player': ?playerRect};
    for (final entry in actorWantItemIds.entries) {
      final r = allActorRects[entry.key];
      collectItemSprite(entry.value);
      if (r != null && neededItemSprites.containsKey(entry.value)) {
        actorWants.add((
          actorId: entry.key,
          itemId: entry.value,
          rect: r,
          gold: goldActorIds.contains(entry.key),
        ));
      }
    }

    ({RoomNeedCue cue, TownPicRect bounds})? activeNeedCueBubble;
    TownPicRect? kidMicBubbleBounds;
    final avoid = [...npcHitRects.values, ?playerRect];
    TownPicRect placeBubbleAbove(TownPicRect targetRect) {
      const bw = 78.0;
      const bh = 84.0;
      final bx = TownRoomArt.clampDouble(
        targetRect.x + targetRect.w * 0.5 - bw * 0.5,
        2.0,
        math.max(2.0, pw - bw - 2.0),
      );
      final by = TownRoomArt.clampDouble(
        targetRect.y - bh - 14.0,
        2.0,
        math.max(2.0, ph - bh - 2.0),
      );
      return TownNeedIcons.placeBadge(bx, by, bw, bh, pw, ph, avoid);
    }

    if (activeNeedCue != null) {
      final tr = rect3d(activeNeedCue.targetId);
      if (tr != null) {
        final bounds = placeBubbleAbove(tr);
        needBounds?.call(bounds);
        activeNeedCueBubble = (cue: activeNeedCue, bounds: bounds);
      }
    } else if (showEmptyKidMicBubble) {
      final tr = rect3d('player');
      if (tr != null) {
        kidMicBubbleBounds = placeBubbleAbove(tr);
      }
    }

    final activeTargetKey =
        (guidedTargetItemId != null &&
            !listeningOptionItemIds.contains(guidedTargetItemId))
        ? guidedTargetItemId
        : guidedDoorwayId;
    var guidedIsGable = false;
    var guidedIsDoorway = false;
    TownPicRect? guidedRect;
    Offset? guidedPoolCenter;
    var guidedPoolRadius = 0.0;

    if (activeTargetKey == 'ta_fh_front_house') {
      guidedIsGable = true;
    } else if (activeTargetKey != null &&
        propStates['bedroom_bed'] != 'tucked_in') {
      final isDoorwayGuide =
          (guidedTargetItemId == null ||
              listeningOptionItemIds.contains(guidedTargetItemId)) &&
          guidedDoorwayId != null;
      var r = rect3d(activeTargetKey);
      if (isDoorwayGuide && (r == null || r.w <= 0 || r.h <= 0)) {
        final d = layout.doorways
            .where((e) => e.id == guidedDoorwayId)
            .firstOrNull;
        if (d != null) {
          final tp = doorwayThresholdPoint(d);
          final p = bake.projectFloor(tp.x, tp.y);
          final x = (p.x - 28.0)
              .clamp(2.0, math.max(2.0, pw - 58.0))
              .toDouble();
          final y = (p.y - 10.0)
              .clamp(2.0, math.max(2.0, ph - 22.0))
              .toDouble();
          r = (x: x, y: y, w: 56.0, h: 20.0);
        }
      }
      if (r != null) {
        guidedRect = r;
        guidedIsDoorway = isDoorwayGuide;
        if (!isDoorwayGuide) {
          final ht = TownNpcPoses.find3dHitTarget(
            scene3d,
            bake,
            activeTargetKey,
            propStates: propStates,
          );
          final pp = ht != null
              ? bake.projectWorld(ht.worldCenter.x, ht.worldCenter.y, 0.0)
              : (x: r.x + r.w * 0.5, y: r.y + r.h, d: 0.0);
          guidedPoolCenter = Offset(pp.x, pp.y);
          guidedPoolRadius = math.max(36.0, r.w * 0.65);
        }
      }
    }

    var tappedIsGable = false;
    TownPicRect? tappedRect;
    if (tappedTargetHighlightId == 'ta_fh_front_house') {
      tappedIsGable = true;
    } else if (tappedTargetHighlightId != null &&
        propStates['bedroom_bed'] != 'tucked_in') {
      tappedRect = rect3d(tappedTargetHighlightId);
    }

    ({String itemId, Offset pos, TownPicRect? highlightRect})? heldCorrection;
    if (heldCorrectionItemId != null) {
      collectItemSprite(heldCorrectionItemId);
      if (neededItemSprites.containsKey(heldCorrectionItemId)) {
        final hx = primaryNpcRect != null
            ? primaryNpcRect.x + primaryNpcRect.w + 6.0
            : pw * 0.56;
        final hy = primaryNpcRect != null ? primaryNpcRect.y + 54.0 : ph * 0.42;
        heldCorrection = (
          itemId: heldCorrectionItemId,
          pos: Offset(hx, hy),
          highlightRect: rect3d(heldCorrectionItemId),
        );
      }
    }

    ({String itemId, Offset pos})? counterPlaced;
    if (counterPlacedItemId != null) {
      collectItemSprite(counterPlacedItemId);
      if (neededItemSprites.containsKey(counterPlacedItemId)) {
        final spot = layout.spots['counter'];
        final double cx;
        final double cy;
        if (spot != null) {
          final p = bake.projectFloor(spot.x, spot.y);
          cx = p.x - 30.0;
          cy = p.y - 108.0;
        } else if (primaryNpcRect != null) {
          cx = primaryNpcRect.x + primaryNpcRect.w * 0.5 - 30.0;
          cy = primaryNpcRect.y + 42.0;
        } else {
          cx = pw * 0.5 - 30.0;
          cy = ph * 0.55 - 108.0;
        }
        counterPlaced = (itemId: counterPlacedItemId, pos: Offset(cx, cy));
      }
    }

    var softOutlineGable = false;
    final softOutlineRects = <TownPicRect>[];
    for (final softId in softOutlineTargetIds) {
      if (softId == 'ta_fh_front_house') {
        softOutlineGable = true;
        continue;
      }
      if (propStates['bedroom_bed'] == 'tucked_in' &&
          (softId == 'ta_fh_bedroom_bed' || softId == 'bedroom_bed')) {
        continue;
      }
      final sr = rect3d(softId) ?? npcHitRects[softId];
      if (sr != null) softOutlineRects.add(sr);
    }

    final sparkleRect = (highlightTouchAreaId != null && sparkleTicks > 0)
        ? rect3d(highlightTouchAreaId)
        : null;
    final tapBounceRect = (tapBounceTargetId != null && tapBounceTicks > 0)
        ? rect3d(tapBounceTargetId)
        : null;
    final tapBounceProgress = tapBounceRect != null
        ? (smoothTapBounceProgress ??
              ((7 - tapBounceTicks) / 6.0).clamp(0.05, 1.0))
        : 0.0;
    final tapRingPos = (tapRingPicPos != null && tapRingTicks > 0)
        ? Offset(tapRingPicPos.x, tapRingPicPos.y)
        : null;
    final tapRingProgress = tapRingPos != null
        ? (smoothTapRingProgress ?? ((9 - tapRingTicks) / 8.0).clamp(0.05, 1.0))
        : 0.0;

    return Town3dFrameState(
      bake: bake,
      scene3d: scene3d,
      windowGuestNpcId: windowGuestNpcId,
      windowShuttersClosed:
          scene3d.windowOpening?.areShuttersClosed(propStates, activeFlags) ??
          false,
      cam: List<num>.unmodifiable(cam),
      propStates: Map<String, String>.unmodifiable(propStates),
      dynamicPreOps: dynamicPreOps,
      dynamicOpsDependOnTime: scene3d.dynamicOpsDependOnTime,
      hasIdleNpcFrames: hasIdleNpcFrames,
      hasAnimalHops: hasAnimalHops,
      actorOps: actorOps,
      dynamicPostOps: dynamicPostOps,
      sortedInteriorOps: sortedInteriorOps,
      dimLonely: activeFlags.contains(TownVisualFlags.needLonely),
      feedback: Town3dFeedbackState(
        itemSprites: neededItemSprites,
        needSprites: needSprites,
        topNeed: topNeed,
        playerProjX: playerProjX,
        playerProjY: playerProjY,
        playerSpriteH: playerRoomSprite.h.toDouble(),
        slumpOffsetY: slumpOffsetY,
        lockedRects: [
          for (final id in lockedTouchAreaIds) ?bake.touchRects[id],
        ],
        listeningRects: [for (final id in listeningOptionItemIds) ?rect3d(id)],
        guidedRect: guidedRect,
        guidedPoolCenter: guidedPoolCenter,
        guidedPoolRadius: guidedPoolRadius,
        guidedIsDoorway: guidedIsDoorway,
        guidedIsGable: guidedIsGable,
        tappedRect: tappedRect,
        tappedIsGable: tappedIsGable,
        softOutlineRects: softOutlineRects,
        softOutlineGable: softOutlineGable,
        sparkleRect: sparkleRect,
        tapBounceRect: tapBounceRect,
        tapBounceProgress: tapBounceProgress,
        tapRingPos: tapRingPos,
        tapRingIsInteractive: tapRingIsInteractive,
        tapRingProgress: tapRingProgress,
        musicNoteRect: musicNoteRect,
        actorWants: actorWants,
        activeNeedCueBubble: activeNeedCueBubble,
        topClearPicY: topClearPicY,
        kidMicBubbleBounds: kidMicBubbleBounds,
        heldCorrection: heldCorrection,
        counterPlaced: counterPlaced,
        reduceMotion: reduceMotion,
        idleEscalationStage: idleEscalationStage,
        animTick: animTick,
        animTimeSeconds: animTimeSeconds,
        activePlacedItems: activePlacedItems,
      ),
    );
  }
}
