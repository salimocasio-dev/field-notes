import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/room/room_frame_renderer.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_actor_sprite_cache.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_art.dart' show TownNpcPose;

/// Collects the GPU sprite entries needed immediately upon entering a 3D room
/// so the first animation frames render without cache misses or flicker.
Iterable<Town3dGpuPrewarmEntry> collectTown3dRoomPrewarmEntries(
  RoomFrameRenderer renderer,
  Town3dFrameState live,
) sync* {
  yield* live.requiredGpuImageEntries;

  final host = renderer.host;
  final session = renderer.session;
  final actors = renderer.actors;
  final companion = renderer.companion;
  final rawSpritePack = renderer.spritePack();
  final rawAngledPack = renderer.angledSpritePack();
  final npcSpots = renderer.npcSpots;
  final npcHitRects = renderer.npcHitRects;
  final playerHitRect = renderer.playerHitRect;
  final snapshot = host.snapshot;
  final pack = host.services.townPack;
  final bundle = host.currentVisualBundle;
  final effectiveAngledPack = (rawAngledPack != null && rawAngledPack.isAngled)
      ? rawAngledPack
      : (rawSpritePack != null && rawSpritePack.isAngled
            ? rawSpritePack
            : null);
  final useAngled3d = effectiveAngledPack != null;
  final activePack = useAngled3d ? effectiveAngledPack : rawSpritePack;
  if (snapshot == null || activePack == null) return;

  final corner = live.bake.corner;
  final roomScript = session.activeScript;
  final playerSeat = Town3dStagePainter.resolvePlayerSeat(
    scene3d: live.scene3d,
    playerPose: actors.playerPose,
    explicitSeatId: session.activePlayerSeatId,
    roomScript: roomScript,
    playerPos: actors.playerPos,
  );
  final effectivePlayerYaw = playerSeat?.facingYaw ?? actors.playerWorldYaw;
  final playerDir8 = useAngled3d
      ? (playerSeat?.isLying == true
            ? CharacterDirection8.front
            : CharacterDirection8.fromWorldYaw(
                characterFacingYaw: effectivePlayerYaw,
                cameraCornerYaw: corner.yaw,
              ))
      : null;
  final canDrawMoustache =
      (roomScript?.playerCosmetics.contains('juice_moustache') ?? false) &&
      (useAngled3d
          ? !playerDir8!.isRearFacing
          : actors.playerDirection != CreatorDirection.back);
  final tuckedIn = live.propStates['bedroom_bed'] == 'tucked_in';
  final bodyAsset =
      activePack.bodies[snapshot.appearance.bodyId] ??
      (activePack.bodies.isEmpty ? null : activePack.bodies.values.first);
  final playerIdleCount =
      bodyAsset?.frameCountFor(CreatorPose.idle) ??
      CreatorAnimationTiming.idleFrameCount(activePack);
  final playerWalkCount =
      bodyAsset?.frameCountFor(CreatorPose.walk) ??
      CreatorAnimationTiming.walkFrameCount(activePack);

  for (final pose in const [CreatorPose.idle, CreatorPose.walk]) {
    final count = pose == CreatorPose.walk ? playerWalkCount : playerIdleCount;
    for (var i = 0; i < count; i++) {
      final resolved = TownActorSpriteCache.composeAndResolvePlayerSprite(
        appearance: snapshot.appearance,
        spritePack: rawSpritePack,
        angledSpritePack: effectiveAngledPack,
        useAngled3d: useAngled3d,
        playerDir8: playerDir8,
        playerDirection: actors.playerDirection,
        playerPose: pose,
        frameIndex: i,
        canDrawMoustache: canDrawMoustache,
        bake3d: live.bake,
        playerSeat: playerSeat,
        slumpTier: snapshot.slumpTier,
        tuckedIn: tuckedIn,
      );
      yield (
        key: resolved.cacheKey,
        width: resolved.sprite.w,
        height: resolved.sprite.h,
        pixels: resolved.sprite.px,
        slotKey: 'actor:player',
      );
    }
  }

  if (pack == null || bundle == null) return;
  final companionId = host.activeCompanionId;
  for (final npcId in npcHitRects.keys) {
    final townNpc = pack.npcs[npcId];
    if (townNpc == null) continue;
    if ((townNpc.spriteId?.isNotEmpty == true) ||
        townNpc.appearance.bodyId.startsWith('ani_')) {
      continue;
    }
    final npcBody =
        activePack.bodies[townNpc.appearance.bodyId] ??
        (activePack.bodies.isEmpty ? null : activePack.bodies.values.first);
    final idleCount =
        npcBody?.frameCountFor(CreatorPose.idle) ??
        CreatorAnimationTiming.idleFrameCount(activePack);
    final walkCount =
        npcBody?.frameCountFor(CreatorPose.walk) ??
        CreatorAnimationTiming.walkFrameCount(activePack);
    final isCompanion = npcId == companionId;
    final spot = npcSpots[npcId] ?? actors.playerPos;
    final stageView = roomScript?.npcs[npcId];
    final npcSeat = Town3dStagePainter.resolveNpcSeat(
      scene3d: live.scene3d,
      npcId: npcId,
      isWalking: false,
      roomScript: roomScript,
      npcPos: spot,
    );
    final inHouse =
        useAngled3d && HouseFloorPlanGraph.isHouseRoom(bundle.layout.id);
    for (final pose in const [TownNpcPose.idle, TownNpcPose.walk]) {
      if (!isCompanion && pose == TownNpcPose.walk && stageView == null) {
        continue;
      }
      final count = pose == TownNpcPose.walk ? walkCount : idleCount;
      for (var i = 0; i < count; i++) {
        final composed = TownNpcPoses.composeRoomNpcSpriteWithKey(
          measuring: true,
          walkingGuest: false,
          actorSpots: npcSpots,
          actorBodies: const {},
          inHouse: inHouse,
          npc: townNpc,
          npcStageView: stageView,
          isCompanion: isCompanion,
          isGuest: false,
          companionPose: pose,
          companionWarmReaction: companion.isWarmReactionActive,
          companionDirection: renderer.npc.direction,
          companionWorldYaw: renderer.npc.worldYaw,
          npcWorldYaws: const {},
          isBackTurned: !isCompanion && (stageView?.backTurned ?? false),
          npcSeat: npcSeat,
          npcFrameIdx: i,
          useAngled3d: useAngled3d,
          scene3d: live.scene3d,
          bake3d: live.bake,
          corner: corner,
          clampedPlayer: actors.playerPos,
          initialSpot: spot,
          spritePack: rawSpritePack,
          angledSpritePack: effectiveAngledPack,
          guidedTargetItemId: companion.guidedTargetItemId,
          guidedDoorwayId: companion.guidedDoorwayId,
          playerRect3d: playerHitRect,
          npcHitRects: npcHitRects,
          rect2d: (_) => null,
          propStates: live.propStates,
        );
        yield (
          key: composed.cacheKey,
          width: composed.sprite.w,
          height: composed.sprite.h,
          pixels: composed.sprite.px,
          slotKey: 'actor:$npcId',
        );
      }
    }
  }
}
