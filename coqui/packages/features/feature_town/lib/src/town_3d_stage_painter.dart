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
    TownPoint? lookup(String key) =>
        scene3d?.roomSafeSpots[key] ?? layout.spots[key];

    if (guest != null) {
      if (guest.location == 'holding_door') {
        final doorSpot =
            lookup('${npc.id}_door_spot') ?? lookup('abuela_door_spot');
        if (doorSpot != null) return doorSpot;
      }
      if (guest.location == 'at_window') {
        final winSpot = lookup('${npc.id}_window_spot');
        if (winSpot != null) return winSpot;
      }
      if (guest.spotId != null) {
        final sp = lookup(guest.spotId!);
        if (sp != null) return sp;
      }
      final guestSpot = lookup('guest_${npc.id}_spot');
      if (guestSpot != null) return guestSpot;
    }

    return lookup('${npc.id}_spot') ??
        (npc.id == effectiveCompanionId ? lookup('companion_spot') : null) ??
        lookup(npc.id) ??
        lookup('npc_${npc.id}') ??
        lookup(npc.role) ??
        (npc.role == 'clerk' ? lookup('clerk') : null);
  }

  /// Resolves the player's active [Town3dSeatSpec], if seated.
  static Town3dSeatSpec? resolvePlayerSeat({
    required Town3dRoomScene scene3d,
    required CreatorPose playerPose,
    String? explicitSeatId,
    TownRoomPlaySnapshot? roomPlaySnapshot,
  }) {
    if (explicitSeatId != null) return scene3d.seatById(explicitSeatId);
    if (playerPose == CreatorPose.walk || roomPlaySnapshot == null) return null;
    for (final seat in scene3d.seats) {
      if (seat.occupantActorId == 'player' &&
          roomPlaySnapshot.fixtures[seat.id]?.state == 'occupied') {
        return seat;
      }
    }
    return null;
  }

  /// Resolves an NPC's active [Town3dSeatSpec], if seated.
  static Town3dSeatSpec? resolveNpcSeat({
    required Town3dRoomScene scene3d,
    required String npcId,
    required bool isWalking,
    Map<String, String> explicitNpcSeatIds = const {},
    TownRoomPlaySnapshot? roomPlaySnapshot,
  }) {
    final explicitId = explicitNpcSeatIds[npcId];
    if (explicitId != null) return scene3d.seatById(explicitId);
    if (isWalking || roomPlaySnapshot == null) return null;
    for (final seat in scene3d.seats) {
      if (seat.occupantActorId == npcId &&
          roomPlaySnapshot.fixtures[seat.id]?.state == 'occupied') {
        return seat;
      }
    }
    return null;
  }

  /// Syncs legacy porch/fixture/thing overlay flags from [roomPlaySnapshot].
  static void applyRoomPlayFlags(
    Set<String> effectiveFlags,
    TownRoomPlaySnapshot? roomPlaySnapshot,
  ) {
    if (roomPlaySnapshot == null) return;
    if (roomPlaySnapshot.fixtures['porch_door']?.state == 'open') {
      effectiveFlags.add('family_front_door_open');
    } else {
      effectiveFlags.remove('family_front_door_open');
    }
    if (roomPlaySnapshot.fixtures['porch_shutters']?.state == 'closed') {
      effectiveFlags.add('porch_shutters_closed');
    } else {
      effectiveFlags.remove('porch_shutters_closed');
    }
    for (final e in roomPlaySnapshot.fixtures.entries) {
      if (e.value.kind == TownFixtureKind.plant &&
          e.value.state == 'drooping') {
        effectiveFlags.add('porch_plant_${e.key}_drooping');
      }
    }
    for (final e in roomPlaySnapshot.things.entries) {
      if (e.value.isHeld) effectiveFlags.add('porch_thing_held_${e.key}');
    }
    final bottle = roomPlaySnapshot.things['porch_water_bottle'];
    if (bottle != null) {
      effectiveFlags.add('porch_water_pours_${bottle.poursLeft.clamp(0, 3)}');
    }
    final waterGlass = roomPlaySnapshot.things['porch_water_glass'];
    if (waterGlass?.liquidId == 'water') {
      effectiveFlags.add('porch_water_glass_water');
    }
    final juiceGlass = roomPlaySnapshot.things['porch_mama_juice'];
    if (juiceGlass != null) {
      if (juiceGlass.liquidId == 'water') {
        effectiveFlags.add('porch_mama_juice_water');
      } else if (juiceGlass.liquidId == null) {
        effectiveFlags.add('porch_mama_juice_empty');
      }
    }
  }

  /// Extracts fixture and thing state tokens for dynamic 3D scene hooks.
  static Map<String, String> buildPropStates(TownRoomPlaySnapshot? snapshot) {
    if (snapshot == null) return const {};
    final out = <String, String>{};
    for (final f in snapshot.fixtures.values) {
      out[f.id] = f.state;
    }
    for (final t in snapshot.things.values) {
      if (t.isHeld) {
        out[t.id] = 'held';
      } else if (t.maxPours != null && t.maxPours! > 0) {
        out[t.id] = 'pours:${t.poursLeft.clamp(0, t.maxPours!)}';
      } else {
        out[t.id] = t.liquidId ?? 'empty';
      }
    }
    return out;
  }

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
    if (w == null || roomPlaySnapshot == null) return null;
    final winRect = scene3d.windowOpeningScreenRect(bake);
    if (winRect == null) return null;

    final bool shuttersOpen;
    if (w.shuttersFixtureId != null &&
        roomPlaySnapshot.fixtures.containsKey(w.shuttersFixtureId!)) {
      shuttersOpen =
          roomPlaySnapshot.fixtures[w.shuttersFixtureId!]!.state == 'open';
    } else if (w.shuttersFlag != null) {
      shuttersOpen = !activeFlags.contains(w.shuttersFlag!);
    } else {
      shuttersOpen = true;
    }
    if (!shuttersOpen) return null;

    TownRoomGuestState? guest;
    if (w.guestNpcId != null) {
      guest = roomPlaySnapshot.guests[w.guestNpcId!];
    } else {
      for (final g in roomPlaySnapshot.guests.values) {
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
    final rawWindowNpc = useAngled3d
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
    final cropped = TownRoomFx.cropAndSmoothScale(
      rawWindowNpc,
      'win|${guest.npcId}|${corner.name}|$frame',
      factor: 1.0,
    );
    final lit = TownRoomFx.lit(cropped, light);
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
    final e3d = bake.engine;
    final pictureW = e3d.W;
    final pictureH = e3d.H;
    bake.baked.restoreInto(e3d);

    scene3d.setWindowGuestSprite(windowGuestSprite);
    scene3d.renderDynamicPreActors(
      e3d,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );
    scene3d.setWindowGuestSprite(null);

    for (final a in actors3d) {
      if (a.seated || a.shadowR <= 0.0) continue;
      final w = bake.floorSpace.toWorld(a.lx, a.ly);
      e3d.castShadow(w.x, w.y, 0.0, a.shadowR);
    }
    e3d.applyShadows(e3d.groundZ);

    final sorted =
        [for (var i = 0; i < actors3d.length; i++) (idx: i, actor: actors3d[i])]
          ..sort((a, b) {
            final cmp = a.actor.d.compareTo(b.actor.d);
            return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
          });
    for (final item in sorted) {
      final a = item.actor;
      TownRoom3dRenderer.blitDepthTested(e3d, a.sprite, a.sx, a.sy, a.d);
    }

    scene3d.renderDynamicPostActors(
      e3d,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );

    if (activeFlags.contains(TownVisualFlags.needLonely)) {
      for (var i = 0; i < e3d.pix.length; i++) {
        if (e3d.zb[i] <= -50.0) continue;
        final c = e3d.pix[i];
        e3d.pix[i] = e3d.rgb(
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

    void blitFeedback(Sprite s, double x, double y, {int alpha = 255}) {
      TownRoomFx.blit(
        e3d,
        s,
        (x + 0.5).floor(),
        (y + 0.5).floor(),
        alpha: alpha,
      );
    }

    if (musicNoteRect != null) {
      final noteSprite = TownRoomFx.scaleNearest(
        TownRoomArt.buildMusicNoteSprite(),
        3,
      );
      final bob = animTick == 0 ? 0.0 : ((animTick ~/ 3) % 2 == 0 ? -3.0 : 0.0);
      blitFeedback(
        noteSprite,
        TownRoomArt.clampDouble(
          musicNoteRect.x + musicNoteRect.w * 0.65,
          3.0,
          pictureW - noteSprite.w - 3.0,
        ),
        TownRoomArt.clampDouble(
          musicNoteRect.y - noteSprite.h + 6.0 + bob,
          3.0,
          pictureH - noteSprite.h - 3.0,
        ),
      );
    }

    if (actorWantItemIds.isNotEmpty) {
      final wantIcons = <String, Sprite>{};
      for (final itemId in actorWantItemIds.values) {
        final s = itemSprites[itemId];
        if (s != null) wantIcons[itemId] = s;
      }
      final actorRects = <String, TownPicRect>{
        ...npcHitRects,
        'player': ?playerRect,
      };
      Town3dBubbles.paintThoughtBubbles(
        e3d,
        wantItemByActor: actorWantItemIds,
        actorRects: actorRects,
        itemSprites: wantIcons,
        animTick: animTick,
      );
    }

    if (topNeed != null) {
      final rawIcon = needSprites[topNeed];
      if (rawIcon != null) {
        final iconSprite = TownRoomFx.scaleNearest(rawIcon, 3);
        final lift = playerRoomSprite.h + 9;
        blitFeedback(
          iconSprite,
          playerProjX - (iconSprite.w >> 1),
          playerProjY - lift + slumpOffsetY - iconSprite.h,
        );
      }
    }

    if (lockedTouchAreaIds.isNotEmpty) {
      for (final taId in lockedTouchAreaIds) {
        final r = bake.touchRects[taId];
        if (r == null) continue;
        final bracket = TownRoomArt.buildHighlightBracketSprite(
          r.w.round() + 6,
          r.h.round() + 6,
          color: TownRoomArt.creamShade,
          scale: 3,
        );
        blitFeedback(bracket, r.x - 3, r.y - 3, alpha: 165);
      }
    }

    if (listeningOptionItemIds.isNotEmpty) {
      final color = (animTick & 2) == 0
          ? TownRoomArt.skyHighlight
          : TownRoomArt.amberSoft;
      for (final itemId in listeningOptionItemIds) {
        final r = rect3d(itemId);
        if (r == null) continue;
        TownRoomFx.rectRim(e3d, r.x, r.y, r.w, r.h, color, thickness: 3);
      }
    }

    if (guidedTargetItemId != null &&
        !listeningOptionItemIds.contains(guidedTargetItemId)) {
      final r = rect3d(guidedTargetItemId);
      if (r != null) {
        final color = (animTick & 2) == 0
            ? TownRoomArt.amber
            : TownRoomArt.amberSoft;
        TownRoomFx.rectRim(e3d, r.x, r.y, r.w, r.h, color, thickness: 3);
        final bounce = animTick == 0
            ? 0
            : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * 3;
        final pip = TownRoomFx.scaleNearest(buildGuidedPipSprite(color), 3);
        blitFeedback(
          pip,
          TownRoomArt.clampDouble(
            r.x + r.w / 2 - pip.w / 2,
            3.0,
            pictureW - pip.w - 3.0,
          ),
          TownRoomArt.clampDouble(
            r.y - 21.0 + bounce,
            3.0,
            pictureH - pip.h - 3.0,
          ),
        );
      }
    }

    if (guidedDoorwayId != null) {
      final doorRect = bake.doorwayRects[guidedDoorwayId];
      if (doorRect != null) {
        final bw = math.max(24, doorRect.w.round() + 6);
        final bh = math.max(24, doorRect.h.round() + 6);
        final color = (animTick & 2) == 0
            ? TownRoomArt.amber
            : TownRoomArt.amberSoft;
        final bracket = TownRoomArt.buildHighlightBracketSprite(
          bw,
          bh,
          color: color,
          scale: 3,
        );
        blitFeedback(
          bracket,
          TownRoomArt.clampDouble(
            doorRect.x - 3,
            0.0,
            math.max(0.0, pictureW - bw.toDouble()),
          ),
          TownRoomArt.clampDouble(
            doorRect.y - 3,
            0.0,
            math.max(0.0, pictureH - bh.toDouble()),
          ),
        );
        final arrowBounce = animTick == 0
            ? 0
            : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * 3;
        final arrow = TownRoomFx.scaleNearest(buildGuidedArrowSprite(color), 3);
        final arrowY = doorRect.y + doorRect.h + 6.0 <= pictureH - arrow.h - 3.0
            ? doorRect.y + doorRect.h + 6.0 + arrowBounce
            : math.max(6.0, doorRect.y - arrow.h - 6.0 + arrowBounce);
        blitFeedback(
          arrow,
          TownRoomArt.clampDouble(
            doorRect.x + doorRect.w / 2 - arrow.w / 2,
            3.0,
            math.max(3.0, pictureW - arrow.w - 3.0),
          ),
          TownRoomArt.clampDouble(
            arrowY,
            3.0,
            math.max(3.0, pictureH - arrow.h - 3.0),
          ),
        );
        for (final d in layout.doorways) {
          if (d.id != guidedDoorwayId) continue;
          final tp = doorwayThresholdPoint(d);
          final tProj = bake.projectFloor(tp.x, tp.y);
          TownRoomFx.chevronPulse(e3d, tProj.x, tProj.y, 2, animTick, scale: 3);
          break;
        }
      }
    }

    if (heldCorrectionItemId != null) {
      final targetRect = rect3d(heldCorrectionItemId);
      if (targetRect != null) {
        TownRoomFx.rectRim(
          e3d,
          targetRect.x,
          targetRect.y,
          targetRect.w,
          targetRect.h,
          TownRoomArt.amber,
          thickness: 3,
        );
      }
      final heldSprite = itemSprites[heldCorrectionItemId];
      if (heldSprite != null) {
        final badge = TownRoomFx.scaleNearest(
          TownRoomArt.buildHeldItemBadgeSprite(heldSprite),
          3,
        );
        final hx = primaryNpcRect != null
            ? primaryNpcRect.x + primaryNpcRect.w + 6
            : pictureW * 0.56;
        final hy = primaryNpcRect != null
            ? primaryNpcRect.y + 54
            : pictureH * 0.42;
        blitFeedback(
          badge,
          TownRoomArt.clampDouble(hx, 12.0, pictureW - badge.w - 12.0),
          TownRoomArt.clampDouble(hy, 12.0, pictureH - badge.h - 12.0),
        );
      }
    }

    if (highlightTouchAreaId != null && sparkleTicks > 0) {
      final r = rect3d(highlightTouchAreaId);
      if (r != null) {
        final rawSparkle = TownRoomArt.buildSparkleBurstSprite(
          math.max(12, (r.w / 3).round() + 8),
          math.max(12, (r.h / 3).round() + 8),
          animTick: animTick,
        );
        final sparkle = TownRoomFx.scaleNearest(rawSparkle, 3);
        blitFeedback(
          sparkle,
          TownRoomArt.clampDouble(
            r.x - 12,
            0.0,
            math.max(0.0, (pictureW - sparkle.w).toDouble()),
          ),
          TownRoomArt.clampDouble(
            r.y - 12,
            0.0,
            math.max(0.0, (pictureH - sparkle.h).toDouble()),
          ),
        );
      }
    }

    if (cam[2] == frame.w && cam[3] == frame.h) {
      copyViewToDisplay(e3d, display, cam, frameW: frame.w, frameH: frame.h);
    } else {
      _copyBilinearToDisplay(
        e3d,
        display,
        cam,
        frameW: frame.w,
        frameH: frame.h,
      );
    }
  }

  static void _copyBilinearToDisplay(
    PpEngine e,
    Uint32List display,
    List<num> cam, {
    required int frameW,
    required int frameH,
  }) {
    final camX = cam[0].toDouble();
    final camY = cam[1].toDouble();
    final camW = cam[2].toDouble();
    final camH = cam[3].toDouble();
    final srcW = e.W;
    final srcH = e.H;
    final pix = e.pix;
    final scaleX = camW / frameW;
    final scaleY = camH / frameH;
    for (var dy = 0; dy < frameH; dy++) {
      final sy = (camY + (dy + 0.5) * scaleY - 0.5).clamp(
        0.0,
        (srcH - 1).toDouble(),
      );
      final y0 = sy.floor();
      final y1 = math.min(srcH - 1, y0 + 1);
      final fy = sy - y0;
      final invFy = 1.0 - fy;
      final row0 = y0 * srcW;
      final row1 = y1 * srcW;
      final dstRow = dy * frameW;
      for (var dx = 0; dx < frameW; dx++) {
        final sx = (camX + (dx + 0.5) * scaleX - 0.5).clamp(
          0.0,
          (srcW - 1).toDouble(),
        );
        final x0 = sx.floor();
        final x1 = math.min(srcW - 1, x0 + 1);
        final fx = sx - x0;
        final invFx = 1.0 - fx;

        final c00 = pix[row0 + x0];
        final c10 = pix[row0 + x1];
        final c01 = pix[row1 + x0];
        final c11 = pix[row1 + x1];

        final w00 = invFx * invFy;
        final w10 = fx * invFy;
        final w01 = invFx * fy;
        final w11 = fx * fy;

        final r =
            ((c00 & 0xFF) * w00 +
                    (c10 & 0xFF) * w10 +
                    (c01 & 0xFF) * w01 +
                    (c11 & 0xFF) * w11)
                .round()
                .clamp(0, 255);
        final g =
            (((c00 >>> 8) & 0xFF) * w00 +
                    ((c10 >>> 8) & 0xFF) * w10 +
                    ((c01 >>> 8) & 0xFF) * w01 +
                    ((c11 >>> 8) & 0xFF) * w11)
                .round()
                .clamp(0, 255);
        final b =
            (((c00 >>> 16) & 0xFF) * w00 +
                    ((c10 >>> 16) & 0xFF) * w10 +
                    ((c01 >>> 16) & 0xFF) * w01 +
                    ((c11 >>> 16) & 0xFF) * w11)
                .round()
                .clamp(0, 255);
        display[dstRow + dx] =
            (0xFF000000 | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
  }

  /// Builds the 7x5 guided-prop pip sprite in [color].
  static Sprite buildGuidedPipSprite(int color) {
    final pip = Buf(7, 5);
    pip.rect(2, 0, 3, 2, TownRoomArt.amberSoft);
    pip.rect(1, 2, 5, 1, color);
    pip.rect(2, 3, 3, 1, color);
    pip.px(3, 4, TownRoomArt.outline);
    return pip.done();
  }

  /// Builds the 9x6 guided-doorway arrow sprite in [color].
  static Sprite buildGuidedArrowSprite(int color) {
    final arrow = Buf(9, 6);
    arrow.px(4, 0, color);
    arrow.rect(3, 1, 3, 1, TownRoomArt.amberSoft);
    arrow.rect(2, 2, 5, 1, color);
    arrow.rect(3, 3, 3, 2, color);
    arrow.rect(3, 5, 3, 1, TownRoomArt.outline);
    return arrow.done();
  }
}
