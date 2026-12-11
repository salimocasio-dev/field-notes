import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_need_icons.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Projected 3D actor record ready for shadow casting, depth-sort, and blitting.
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
    this.anchorY,
  });

  final Sprite sprite;
  final double lx;
  final double ly;
  final double sx;
  final double sy;
  final double d;
  final double shadowR;
  final bool seated;
  final int? anchorY;
}

/// Polymorphic 3D stage painter, seat/spot resolver, and window-guest compositor.
abstract final class Town3dStagePainter {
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
  );

  /// Renders a full 3D frame: pre-actors, shadows, depth-sorted actors, post-actors,
  /// bubbles, needs, highlights, and copy/scale to [display].
  static void render3dFrame({
    required Town3dRoomScene scene3d,
    required TownRoomLayout layout,
    required TownPoint Function(TownRoomDoorway) doorwayThresholdPoint,
    required Map<NeedArea, Sprite> needSprites,
    required TownItemIcons itemSprites,
    required Town3dCornerBake bake,
    required Uint32List display,
    required StoryFrame frame,
    required List<num> cam,
    required Set<String> activeFlags,
    required Map<String, String> propStates,
    required int animTick,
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
    TownPicRect? musicNoteRect,
    bool reduceMotion = false,
    int idleEscalationStage = 0,
    TownPoint? tapRingPicPos,
    bool tapRingIsInteractive = false,
    int tapRingTicks = 0,
    String? tapBounceTargetId,
    int tapBounceTicks = 0,
    String? tappedTargetHighlightId,
    RoomNeedCue? activeNeedCue,
    bool showEmptyKidMicBubble = false,
    Set<String> softOutlineTargetIds = const {},
  }) {
    final e = bake.engine;
    final pw = e.W, ph = e.H;
    bake.baked.restoreInto(e);

    scene3d.setWindowGuestSprite(windowGuestSprite);
    scene3d.renderDynamicPreActors(
      e,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );
    scene3d.setWindowGuestSprite(null);

    for (final a in actors3d) {
      if (a.seated || a.shadowR <= 0.0) continue;
      final w = bake.floorSpace.toWorld(a.lx, a.ly);
      e.castShadow(w.x, w.y, 0.0, a.shadowR);
    }
    e.applyShadows(e.groundZ);

    final sorted = actors3d.indexed.toList()
      ..sort((a, b) {
        final cmp = a.$2.d.compareTo(b.$2.d);
        return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
      });
    for (final (_, a) in sorted) {
      TownRoom3dRenderer.blitDepthTested(
        e,
        a.sprite,
        a.sx,
        a.sy,
        a.d,
        anchorY: a.anchorY,
      );
    }

    scene3d.renderDynamicPostActors(
      e,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );

    TownPicRect? rect3d(String key) => TownNpcPoses.rect3d(
      scene3d,
      bake,
      key,
      npcHitRects: npcHitRects,
      playerRect: playerRect,
      propStates: propStates,
    );

    if (tapBounceTargetId != null && tapBounceTicks > 0) {
      final bounceRect = rect3d(tapBounceTargetId);
      if (bounceRect != null) {
        TownRoomFx.tapBounce(
          e,
          bounceRect.x,
          bounceRect.y,
          bounceRect.w,
          bounceRect.h,
          tapBounceTicks,
          6,
          scale: 3,
        );
      }
    }

    if (activeFlags.contains(TownVisualFlags.needLonely)) {
      for (var i = 0; i < e.pix.length; i++) {
        if (e.zb[i] <= -50.0) continue;
        final c = e.pix[i];
        e.pix[i] = e.rgb(
          (c & 255) * 0.72,
          ((c >> 8) & 255) * 0.76,
          ((c >> 16) & 255) * 0.88,
        );
      }
    }

    Sprite s3(Sprite s) => TownRoomFx.scaleNearest(s, 3);
    void rim(TownPicRect r, int c) =>
        TownRoomFx.rectRim(e, r.x, r.y, r.w, r.h, c, thickness: 3);
    void blit(Sprite s, double x, double y, {int alpha = 255}) =>
        TownRoomFx.blit(
          e,
          s,
          (x + 0.5).floor(),
          (y + 0.5).floor(),
          alpha: alpha,
        );
    void blitC(Sprite s, double x, double y, {double p = 0.0, int a = 255}) =>
        blit(
          s,
          TownRoomArt.clampDouble(x, p, math.max(p, pw - s.w - p)),
          TownRoomArt.clampDouble(y, p, math.max(p, ph - s.h - p)),
          alpha: a,
        );
    Sprite brk(int w, int h, int c) =>
        TownRoomArt.buildHighlightBracketSprite(w, h, color: c, scale: 3);

    if (musicNoteRect != null) {
      final note = s3(TownRoomArt.buildMusicNoteSprite());
      final bob = animTick == 0 ? 0.0 : ((animTick ~/ 3) % 2 == 0 ? -3.0 : 0.0);
      blitC(
        note,
        musicNoteRect.x + musicNoteRect.w * 0.65,
        musicNoteRect.y - note.h + 6.0 + bob,
        p: 3.0,
      );
    }

    if (actorWantItemIds.isNotEmpty) {
      Town3dBubbles.paintThoughtBubbles(
        e,
        wantItemByActor: actorWantItemIds,
        actorRects: {...npcHitRects, 'player': ?playerRect},
        itemSprites: {
          for (final id in actorWantItemIds.values) id: ?itemSprites[id],
        },
        animTick: animTick,
        goldActorIds: goldActorIds,
      );
    }

    if (activeNeedCue != null) {
      TownNeedIcons.paintActiveNeedCue(
        e,
        cue: activeNeedCue,
        targetRect: rect3d(activeNeedCue.targetId),
        animTick: animTick,
        scale: 3,
      );
    } else if (showEmptyKidMicBubble) {
      TownNeedIcons.paintKidMicBubble(
        e,
        targetRect: rect3d('player'),
        animTick: animTick,
        scale: 3,
      );
    } else if (topNeed != null && needSprites[topNeed] != null) {
      final icon = s3(needSprites[topNeed]!);
      blit(
        icon,
        playerProjX - (icon.w >> 1),
        playerProjY - (playerRoomSprite.h + 9) + slumpOffsetY - icon.h,
      );
    }

    for (final taId in lockedTouchAreaIds) {
      final r = bake.touchRects[taId];
      if (r != null) {
        blit(
          brk(r.w.round() + 6, r.h.round() + 6, TownRoomArt.creamShade),
          r.x - 3,
          r.y - 3,
          alpha: 165,
        );
      }
    }

    final blink = (animTick & 2) == 0;
    if (listeningOptionItemIds.isNotEmpty) {
      final c = blink ? TownRoomArt.skyHighlight : TownRoomArt.amberSoft;
      for (final id in listeningOptionItemIds) {
        final r = rect3d(id);
        if (r != null) rim(r, c);
      }
    }

    final bounce = (animTick == 0 || reduceMotion)
        ? 0
        : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * 3;
    final breath = reduceMotion
        ? 0.72
        : 0.50 + 0.50 * (0.5 + 0.5 * math.sin(animTick * (2 * math.pi / 22.4)));
    final guidedColor = blink ? TownRoomArt.amber : TownRoomArt.amberSoft;

    final activeTargetKey =
        (guidedTargetItemId != null &&
            !listeningOptionItemIds.contains(guidedTargetItemId))
        ? guidedTargetItemId
        : guidedDoorwayId;

    if (activeTargetKey != null) {
      final r = rect3d(activeTargetKey);
      if (r != null) {
        final hitTarget = TownNpcPoses.find3dHitTarget(
          scene3d,
          bake,
          activeTargetKey,
          propStates: propStates,
        );
        final poolPos = hitTarget != null
            ? bake.projectWorld(
                hitTarget.worldCenter.x,
                hitTarget.worldCenter.y,
                0.0,
              )
            : (x: r.x + r.w * 0.5, y: r.y + r.h, d: 0.0);
        TownRoomFx.floorGlowPool(
          e,
          poolPos.x,
          poolPos.y,
          math.max(36.0, r.w * 0.65),
          breath: breath,
        );
        final microDy = (idleEscalationStage >= 1 && !reduceMotion)
            ? -3.0 * (0.5 + 0.5 * math.sin(animTick * 0.45))
            : 0.0;
        TownRoomFx.glowRim(
          e,
          r.x,
          r.y + microDy,
          r.w,
          r.h,
          breath: breath,
          thickness: 4,
        );
        if (guidedTargetItemId != null &&
            !listeningOptionItemIds.contains(guidedTargetItemId)) {
          final pip = s3(_pip(guidedColor));
          blitC(
            pip,
            r.x + r.w / 2 - pip.w / 2,
            r.y - 21.0 + microDy + bounce,
            p: 3.0,
          );
        } else if (guidedDoorwayId != null) {
          final arrow = s3(_arrow(guidedColor));
          final ay = r.y + r.h + 6.0 <= ph - arrow.h - 3.0
              ? r.y + r.h + 6.0 + microDy + bounce
              : math.max(6.0, r.y - arrow.h - 6.0 + microDy + bounce);
          blitC(arrow, r.x + r.w / 2 - arrow.w / 2, ay, p: 3.0);
          for (final d in layout.doorways) {
            if (d.id != guidedDoorwayId) continue;
            final tp = doorwayThresholdPoint(d);
            final tProj = bake.projectFloor(tp.x, tp.y);
            TownRoomFx.chevronPulse(e, tProj.x, tProj.y, 2, animTick, scale: 3);
            break;
          }
        }
        if (idleEscalationStage >= 3) {
          TownRoomFx.tapHintRing(
            e,
            r.x + r.w * 0.5,
            r.y + r.h * 0.5,
            animTick,
            scale: 2.2,
          );
        }
      }
    }

    if (tappedTargetHighlightId != null) {
      final tr = rect3d(tappedTargetHighlightId);
      if (tr != null) {
        TownRoomFx.glowRim(
          e,
          tr.x,
          tr.y,
          tr.w,
          tr.h,
          breath: 1.0,
          thickness: 4,
        );
      }
    }

    if (tapRingPicPos != null && tapRingTicks > 0) {
      TownRoomFx.tapRing(
        e,
        tapRingPicPos.x,
        tapRingPicPos.y,
        tapRingTicks,
        8,
        isInteractive: tapRingIsInteractive,
        scale: 2.2,
      );
    }

    if (heldCorrectionItemId != null) {
      final r = rect3d(heldCorrectionItemId);
      if (r != null) rim(r, TownRoomArt.amber);
      final held = itemSprites[heldCorrectionItemId];
      if (held != null) {
        final badge = s3(TownRoomArt.buildHeldItemBadgeSprite(held));
        final hx = primaryNpcRect != null
            ? primaryNpcRect.x + primaryNpcRect.w + 6
            : pw * 0.56;
        final hy = primaryNpcRect != null ? primaryNpcRect.y + 54 : ph * 0.42;
        blitC(badge, hx, hy, p: 12.0);
      }
    }

    if (counterPlacedItemId != null) {
      final placed = itemSprites[counterPlacedItemId];
      if (placed != null) {
        final badge = s3(TownRoomArt.buildHeldItemBadgeSprite(placed));
        final spot = layout.spots['counter'];
        final double cx;
        final double cy;
        if (spot != null) {
          final p = bake.projectFloor(spot.x, spot.y);
          cx = p.x - badge.w / 2;
          cy = p.y - badge.h - 48.0;
        } else if (primaryNpcRect != null) {
          cx = primaryNpcRect.x + primaryNpcRect.w * 0.5 - badge.w / 2;
          cy = primaryNpcRect.y + 42.0;
        } else {
          cx = pw * 0.5 - badge.w / 2;
          cy = ph * 0.55 - badge.h - 48.0;
        }
        blitC(badge, cx, cy, p: 12.0);
      }
    }

    for (final softId in softOutlineTargetIds) {
      final sr = rect3d(softId) ?? npcHitRects[softId];
      if (sr != null) {
        TownRoomFx.softOutline(e, sr.x, sr.y, sr.w, sr.h);
      }
    }

    if (highlightTouchAreaId != null && sparkleTicks > 0) {
      final r = rect3d(highlightTouchAreaId);
      if (r != null) {
        final sparkle = s3(
          TownRoomArt.buildSparkleBurstSprite(
            math.max(12, (r.w / 3).round() + 8),
            math.max(12, (r.h / 3).round() + 8),
            animTick: animTick,
          ),
        );
        blitC(sparkle, r.x - 12, r.y - 12);
      }
    }

    if (cam[2] == frame.w && cam[3] == frame.h) {
      copyViewToDisplay(e, display, cam, frameW: frame.w, frameH: frame.h);
    } else {
      _copyBilinearToDisplay(e, display, cam, frameW: frame.w, frameH: frame.h);
    }
  }

  static void _copyBilinearToDisplay(
    PpEngine e,
    Uint32List display,
    List<num> cam, {
    required int frameW,
    required int frameH,
  }) {
    final cx = cam[0].toDouble(), cy = cam[1].toDouble();
    final sxScale = cam[2].toDouble() / frameW,
        syScale = cam[3].toDouble() / frameH;
    final sw = e.W, sh = e.H, pix = e.pix;
    for (var dy = 0; dy < frameH; dy++) {
      final sy = (cy + (dy + 0.5) * syScale - 0.5).clamp(0.0, sh - 1.0);
      final y0 = sy.floor(), y1 = math.min(sh - 1, y0 + 1);
      final fy = sy - y0, iy = 1.0 - fy, r0 = y0 * sw, r1 = y1 * sw;
      for (var dx = 0; dx < frameW; dx++) {
        final sx = (cx + (dx + 0.5) * sxScale - 0.5).clamp(0.0, sw - 1.0);
        final x0 = sx.floor(), x1 = math.min(sw - 1, x0 + 1);
        final fx = sx - x0, ix = 1.0 - fx;
        final c00 = pix[r0 + x0], c10 = pix[r0 + x1];
        final c01 = pix[r1 + x0], c11 = pix[r1 + x1];
        int mix(int s) =>
            ((c00 >>> s & 0xFF) * ix * iy +
                    (c10 >>> s & 0xFF) * fx * iy +
                    (c01 >>> s & 0xFF) * ix * fy +
                    (c11 >>> s & 0xFF) * fx * fy)
                .round()
                .clamp(0, 255);
        display[dy * frameW + dx] =
            0xFF000000 | (mix(16) << 16) | (mix(8) << 8) | mix(0);
      }
    }
  }

  static Sprite _pip(int color) =>
      (Buf(7, 5)
            ..rect(2, 0, 3, 2, TownRoomArt.amberSoft)
            ..rect(1, 2, 5, 1, color)
            ..rect(2, 3, 3, 1, color)
            ..px(3, 4, TownRoomArt.outline))
          .done();

  static Sprite _arrow(int color) =>
      (Buf(9, 6)
            ..px(4, 0, color)
            ..rect(3, 1, 3, 1, TownRoomArt.amberSoft)
            ..rect(2, 2, 5, 1, color)
            ..rect(3, 3, 3, 2, color)
            ..rect(3, 5, 3, 1, TownRoomArt.outline))
          .done();
}
