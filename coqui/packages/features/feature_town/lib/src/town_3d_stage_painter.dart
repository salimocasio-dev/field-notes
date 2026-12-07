import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_item_icons.dart';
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
  });

  final Sprite sprite;
  final double lx;
  final double ly;
  final double sx;
  final double sy;
  final double d;
  final double shadowR;
  final bool seated;
}

/// Polymorphic 3D stage painter, seat/spot resolver, and window-guest compositor.
abstract final class Town3dStagePainter {
  /// Resolves an NPC's spot, preferring [scene3d.roomSafeSpots] over [layout.spots].
  static TownPoint? resolveNpcSpot({
    required TownNpc npc,
    required TownRoomLayout layout,
    Town3dRoomScene? scene3d,
    TownRoomGuestState? guest,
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

  static Town3dSeatSpec? _resolveSeat({
    required Town3dRoomScene scene3d,
    required String actorId,
    required bool isWalking,
    String? explicitSeatId,
    TownRoomPlaySnapshot? roomPlaySnapshot,
    TownPoint? actorPos,
  }) {
    if (explicitSeatId != null) return scene3d.seatById(explicitSeatId);
    if (isWalking || roomPlaySnapshot == null) return null;
    for (final seat in scene3d.seats) {
      if (seat.occupantActorId == actorId &&
          roomPlaySnapshot.fixtures[seat.id]?.state == 'occupied' &&
          (actorPos == null || _isNearSeat(scene3d, seat, actorPos))) {
        return seat;
      }
    }
    return null;
  }

  /// Resolves the player's active [Town3dSeatSpec], if seated.
  static Town3dSeatSpec? resolvePlayerSeat({
    required Town3dRoomScene scene3d,
    required CreatorPose playerPose,
    String? explicitSeatId,
    TownRoomPlaySnapshot? roomPlaySnapshot,
    TownPoint? playerPos,
  }) => _resolveSeat(
    scene3d: scene3d,
    actorId: 'player',
    isWalking: playerPose == CreatorPose.walk,
    explicitSeatId: explicitSeatId,
    roomPlaySnapshot: roomPlaySnapshot,
    actorPos: playerPos,
  );

  /// Resolves an NPC's active [Town3dSeatSpec], if seated.
  static Town3dSeatSpec? resolveNpcSeat({
    required Town3dRoomScene scene3d,
    required String npcId,
    required bool isWalking,
    Map<String, String> explicitNpcSeatIds = const {},
    TownRoomPlaySnapshot? roomPlaySnapshot,
    TownPoint? npcPos,
  }) => _resolveSeat(
    scene3d: scene3d,
    actorId: npcId,
    isWalking: isWalking,
    explicitSeatId: explicitNpcSeatIds[npcId],
    roomPlaySnapshot: roomPlaySnapshot,
    actorPos: npcPos,
  );

  /// Syncs legacy porch/fixture/thing overlay flags from [roomPlaySnapshot].
  static void applyRoomPlayFlags(
    Set<String> flags,
    TownRoomPlaySnapshot? snap,
  ) {
    if (snap == null) return;
    void set(String k, bool on) => on ? flags.add(k) : flags.remove(k);
    set('family_front_door_open', snap.fixtures['porch_door']?.state == 'open');
    set(
      'porch_shutters_closed',
      snap.fixtures['porch_shutters']?.state == 'closed',
    );
    for (final e in snap.fixtures.entries) {
      if (e.value.kind == TownFixtureKind.plant &&
          e.value.state == 'drooping') {
        flags.add('porch_plant_${e.key}_drooping');
      }
    }
    for (final e in snap.things.entries) {
      if (e.value.isHeld) flags.add('porch_thing_held_${e.key}');
    }
    final b = snap.things['porch_water_bottle'];
    if (b != null) flags.add('porch_water_pours_${b.poursLeft.clamp(0, 3)}');
    if (snap.things['porch_water_glass']?.liquidId == 'water') {
      flags.add('porch_water_glass_water');
    }
    final j = snap.things['porch_mama_juice'];
    if (j?.liquidId == 'water') {
      flags.add('porch_mama_juice_water');
    } else if (j != null && j.liquidId == null) {
      flags.add('porch_mama_juice_empty');
    }
  }

  /// Extracts fixture and thing state tokens for dynamic 3D scene hooks.
  static Map<String, String> buildPropStates(TownRoomPlaySnapshot? snapshot) =>
      snapshot == null
      ? const {}
      : {
          for (final f in snapshot.fixtures.values) f.id: f.state,
          for (final t in snapshot.things.values)
            t.id: t.isHeld
                ? 'held'
                : (t.maxPours != null && t.maxPours! > 0)
                ? 'pours:${t.poursLeft.clamp(0, t.maxPours!)}'
                : (t.liquidId ?? 'empty'),
        };

  /// Composes the guest sprite inside [scene3d.windowOpening] when visible & open.
  static Sprite? composeWindowGuest({
    required Town3dRoomScene scene3d,
    required Town3dCornerBake bake,
    required TownPack pack,
    required TownRoomPlaySnapshot? roomPlaySnapshot,
    required Set<String> activeFlags,
    required TownRoomCorner corner,
    required int animTick,
    required TownLight light,
    required bool useAngled3d,
    required CreatorSpritePack? spritePack,
    required CreatorSpritePack? angledSpritePack,
    required Map<String, TownPicRect> npcHitRects,
    Map<String, TownDrawnFigure>? npcDrawnOut,
  }) {
    final w = scene3d.windowOpening;
    final snap = roomPlaySnapshot;
    if (w == null || snap == null) return null;
    final winRect = scene3d.windowOpeningScreenRect(bake);
    if (winRect == null) return null;

    final sf = w.shuttersFixtureId != null
        ? snap.fixtures[w.shuttersFixtureId!]
        : null;
    final shuttersOpen = sf != null
        ? sf.state == 'open'
        : (w.shuttersFlag == null || !activeFlags.contains(w.shuttersFlag!));
    if (!shuttersOpen) return null;

    var guest = w.guestNpcId != null ? snap.guests[w.guestNpcId!] : null;
    if (guest == null && w.guestNpcId == null) {
      for (final g in snap.guests.values) {
        if (g.visible && g.location == 'at_window') {
          guest = g;
          break;
        }
      }
    }
    if (guest == null || !guest.visible || guest.location != 'at_window') {
      return null;
    }
    final guestNpc = pack.npcs[guest.npcId];
    if (guestNpc == null) return null;

    final frame = (animTick ~/ 5) % 2;
    final raw = useAngled3d
        ? TownRoomArt.composeNpcSprite8(
            spritePack: angledSpritePack,
            appearance: guestNpc.appearance,
            frameIndex: frame,
            direction: CharacterDirection8.fromWorldYaw(
              characterFacingYaw: math.pi / 2,
              cameraCornerYaw: corner.yaw,
            ),
            pose: TownNpcPose.idle,
          )
        : TownRoomArt.composeNpcSprite(
            spritePack: spritePack,
            appearance: guestNpc.appearance,
            frameIndex: frame,
            direction: CreatorDirection.front,
            pose: TownNpcPose.idle,
          );
    final lit = TownRoomFx.lit(
      TownRoomFx.cropAndSmoothScale(
        raw,
        'win|${guest.npcId}|${corner.name}|$frame',
        factor: 1.0,
      ),
      light,
    );
    npcHitRects[guest.npcId] = winRect;
    npcDrawnOut?[guest.npcId] = (
      sprite: lit,
      x: winRect.x + winRect.w * 0.5,
      y: winRect.y + winRect.h,
    );
    return lit;
  }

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
    required TownPicRect? primaryNpcRect,
    required String? highlightTouchAreaId,
    required int sparkleTicks,
    Map<String, TownPicRect> npcHitRects = const {},
    TownPicRect? playerRect,
    Map<String, String> actorWantItemIds = const {},
    Sprite? windowGuestSprite,
    TownPicRect? musicNoteRect,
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
      TownRoom3dRenderer.blitDepthTested(e, a.sprite, a.sx, a.sy, a.d);
    }

    scene3d.renderDynamicPostActors(
      e,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );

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

    TownPicRect? rect3d(String key) {
      final mapped = scene3d.highlightTargetAliases[key] ?? key;
      return bake.touchRects[mapped] ??
          bake.itemRects[mapped] ??
          bake.doorwayRects[mapped] ??
          npcHitRects[mapped];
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
      );
    }

    if (topNeed != null && needSprites[topNeed] != null) {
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

    final bounce = animTick == 0
        ? 0
        : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * 3;
    final guidedColor = blink ? TownRoomArt.amber : TownRoomArt.amberSoft;

    if (guidedTargetItemId != null &&
        !listeningOptionItemIds.contains(guidedTargetItemId)) {
      final r = rect3d(guidedTargetItemId);
      if (r != null) {
        rim(r, guidedColor);
        final pip = s3(_pip(guidedColor));
        blitC(pip, r.x + r.w / 2 - pip.w / 2, r.y - 21.0 + bounce, p: 3.0);
      }
    }

    if (guidedDoorwayId != null) {
      final dr = bake.doorwayRects[guidedDoorwayId];
      if (dr != null) {
        blitC(
          brk(
            math.max(24, dr.w.round() + 6),
            math.max(24, dr.h.round() + 6),
            guidedColor,
          ),
          dr.x - 3,
          dr.y - 3,
        );
        final arrow = s3(_arrow(guidedColor));
        final ay = dr.y + dr.h + 6.0 <= ph - arrow.h - 3.0
            ? dr.y + dr.h + 6.0 + bounce
            : math.max(6.0, dr.y - arrow.h - 6.0 + bounce);
        blitC(arrow, dr.x + dr.w / 2 - arrow.w / 2, ay, p: 3.0);
        for (final d in layout.doorways) {
          if (d.id != guidedDoorwayId) continue;
          final tp = doorwayThresholdPoint(d);
          final tProj = bake.projectFloor(tp.x, tp.y);
          TownRoomFx.chevronPulse(e, tProj.x, tProj.y, 2, animTick, scale: 3);
          break;
        }
      }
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
