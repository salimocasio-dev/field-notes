import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_companion_sync.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

class _RoomFrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// The room picture: its buffers, camera view, what was drawn last, and the
/// animation tick. The screen owns the ticker that calls [onTick].
final class RoomFrameRenderer {
  RoomFrameRenderer(
    this.host,
    this.session, {
    required this.camera,
    required this.actors,
    required this.npc,
    required this.companion,
    required this.ppEngine,
    required this.spritePack,
    required this.angledSpritePack,
    required this.onFrameRendered,
  });

  static const int _frameIntervalMicros = 1000000 ~/ 14;
  static const int _spritePixelCount = 48 * 64;

  final RoomScreenHost host;
  final RoomSession session;
  final RoomCameraController camera;
  final RoomActorsController actors;
  final RoomNpcRoutine npc;
  final RoomCompanionSync companion;

  /// Target IDs currently showing the calm soft destination outline.
  Set<String> activeSoftOutlineTargetIds = const <String>{};

  /// What the room is drawn with. The parts wire these to the bundle loader.
  final PpEngine? Function() ppEngine;
  final CreatorSpritePack? Function() spritePack;
  final CreatorSpritePack? Function() angledSpritePack;

  /// Who the screen tells about each picture, if anyone.
  final ValueChanged<Uint32List>? Function() onFrameRendered;

  final _RoomFrameNotifier _repaint = _RoomFrameNotifier();

  StoryFrame frame = const StoryFrame(frameMaxW, frameMaxH, 1);
  Uint32List displayPixels = Uint32List(frameMaxW * frameMaxH);
  Uint32List playerPixels = Uint32List(_spritePixelCount);
  List<int> cam = const [0, 0, frameMaxW, frameMaxH];

  /// Where the people of the room can be tapped, in picture px.
  TownPicRect? needBadge;
  Map<String, TownPicRect> npcHitRects = const {};

  /// Where the kid is drawn in a 3D room, in picture px.
  TownPicRect? playerHitRect;

  /// The people as drawn last frame.
  final Map<String, TownDrawnFigure> npcDrawn = {};
  final Map<String, TownPoint> npcSpots = {};

  /// Visual overlay flags applied in the last picture.
  Set<String> activeVisualFlags = const {};

  /// Top need shown over the player in the last picture.
  NeedArea? displayedTopNeed;

  /// Where a tap on a person's overlay went down.
  Offset? pendingNpcOverlayTap;

  int _animTick = 0;
  Object? _walkingBeat;
  int _walkStart = 0;

  Map<String, TownPoint> _guestWalk(
    TownRoomVisualBundle bundle,
    Map<String, String> state,
  ) {
    final id = state['walking'];
    if (id == null) return const {};
    final spots = bundle.scene3d?.roomSafeSpots;
    final from = spots?[state['from']], to = spots?[state['to']];
    if (from == null || to == null) return const {};
    if (!identical(host.audio.current, _walkingBeat)) {
      _walkingBeat = host.audio.current;
      _walkStart = _animTick;
    }
    final t = host.services.reduceMotion
        ? 1.0
        : ((_animTick - _walkStart) / 10).clamp(0.0, 1.0);
    if (t >= 1 && state['to'] == 'guest_abuela_spot') return const {};
    return {
      id: (x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t),
    };
  }

  int _lastTickBucket = -1;
  bool _frameCallbackScheduled = false;
  double _lastAvailW = 390.0;
  double _lastAvailH = 844.0;
  double _lastDpr = 1.0;

  final RoomRenderStateCache _stateCache = RoomRenderStateCache();

  /// Repaints the picture when it changes.
  Listenable get repaint => _repaint;

  void dispose() => _repaint.dispose();

  void sync3dFrameForZoom(int zoom) {
    final bundle = host.currentVisualBundle;
    if (bundle == null || !bundle.is3dRoom) return;
    final nextFrame = Town3dRoomScene.stageFrameForViewport(
      availW: _lastAvailW,
      availH: _lastAvailH,
      dpr: _lastDpr,
      pictureW: bundle.pictureW,
      pictureH: bundle.pictureH,
      cameraZoom: zoom,
    );
    if (nextFrame != frame) {
      frame = nextFrame;
      displayPixels = Uint32List(nextFrame.w * nextFrame.h);
    }
  }

  /// First picture size of a flat room, before the stage has been measured.
  void fitFrameForNewRoom(TownRoomLayout layout) {
    final maxLayW = layout.sizeW >= 6
        ? layout.sizeW - (layout.sizeW % 6)
        : layout.sizeW;
    final maxLayH = layout.sizeH >= 6
        ? layout.sizeH - (layout.sizeH % 6)
        : layout.sizeH;
    final initW = (layout.sizeW <= frameMaxW && layout.sizeH <= frameMaxH)
        ? maxLayW
        : math.min(frame.w, maxLayW);
    final initH = (layout.sizeH <= frameMaxH && layout.sizeW <= frameMaxW)
        ? maxLayH
        : math.min(frame.h, maxLayH);
    if (initW > 0 && initH > 0 && (initW != frame.w || initH != frame.h)) {
      frame = StoryFrame(initW, initH, 1);
      displayPixels = Uint32List(initW * initH);
    }
  }

  void render({required bool notifyPaint, bool deferFrameCallback = false}) {
    final snapshot = host.snapshot;
    final pack = host.services.townPack;
    final bundle = host.currentVisualBundle;
    final engine = ppEngine();
    if (snapshot == null || pack == null || bundle == null || engine == null) {
      return;
    }

    final roomScript = session.activeScript;
    final effectiveSnapshot =
        (roomScript?.isEveningLight == true &&
            snapshot.timeBlock != TownTimeBlock.evening)
        ? TownSnapshot(
            currentBuildingId: snapshot.currentBuildingId,
            currentRoomId: snapshot.currentRoomId,
            timeBlock: TownTimeBlock.evening,
            townDay: snapshot.townDay,
            learnerLevel: snapshot.learnerLevel,
            areaNeeds: snapshot.areaNeeds,
            buildingNeeds: snapshot.buildingNeeds,
            slumpTier: snapshot.slumpTier,
            activePrompt: snapshot.activePrompt,
            homeItemStates: snapshot.homeItemStates,
            ownedHomeItems: snapshot.ownedHomeItems,
            activePlans: snapshot.activePlans,
            money: snapshot.money,
            appearance: snapshot.appearance,
            unlockedBuildingIds: snapshot.unlockedBuildingIds,
            quietMode: snapshot.quietMode,
          )
        : snapshot;

    final isHome = host.isHomeBuilding(snapshot, pack);
    final kidMode = host.isA1KidMode;
    final flags = TownVisualFlags.computeFlags(
      layout: bundle.layout,
      snapshot: snapshot,
      isHomeBuilding: isHome,
      activeHomeItemToggles: session.activeHomeItemToggles,
      suppressBillsNeed: kidMode,
    );
    activeVisualFlags = flags;
    displayedTopNeed = session.hasActiveScript
        ? null
        : TownVisualFlags.topNeedFor(
            snapshot.areaNeeds,
            suppressBillsNeed: kidMode,
          );

    if (bundle.is3dRoom) {
      camera.applyPromptZoom(
        listening: host.effectiveActivePrompt?.kind == TownPromptKind.listening,
      );
      sync3dFrameForZoom(camera.zoom);
    }
    final view = bundle.is3dRoom
        ? Town3dRoomScene.cameraViewForViewport(
            availW: _lastAvailW,
            availH: _lastAvailH,
            pictureW: bundle.pictureW,
            pictureH: bundle.pictureH,
            cameraZoom: camera.zoom,
          )
        : null;
    TownPoint? focusTargetPic;
    if (bundle.is3dRoom) {
      final speaker =
          host.audio.current?.speakerId ??
          (companion.guidedTargetItemId == null &&
                  companion.guidedDoorwayId == null
              ? session.lastDialogueSpeakerId
              : null);
      final actor =
          npcHitRects[speaker] ?? npcHitRects[companion.guidedTargetItemId];
      if (actor != null && roomScript != null) {
        focusTargetPic = (x: actor.x + actor.w / 2, y: actor.y + actor.h * .42);
      }
      final rawTarget =
          companion.guidedTargetItemId ?? companion.guidedDoorwayId;
      if (rawTarget != null && focusTargetPic == null) {
        final key =
            bundle.scene3d!.highlightTargetAliases[rawTarget] ?? rawTarget;
        final rect = bundle.projectedRectForItemOrTouchArea(
          key,
          corner: camera.corner,
          block: effectiveSnapshot.timeBlock,
        );
        if (rect != null) {
          focusTargetPic = (x: rect.x + rect.w * 0.5, y: rect.y + rect.h * 0.5);
        }
      }
    }
    cam = camera.computeCam(
      bundle: bundle,
      frame: frame,
      playerX: actors.playerX,
      playerY: actors.playerY,
      block: effectiveSnapshot.timeBlock,
      reduceMotion: host.services.reduceMotion,
      walking: actors.walkTarget != null,
      viewW: view?.w,
      viewH: view?.h,
      focusTargetPic: focusTargetPic,
    );

    final angled = angledSpritePack();
    final expectedLen = (bundle.is3dRoom && angled != null && angled.isAngled)
        ? angled.cellWidth * angled.cellHeight
        : _spritePixelCount;
    if (playerPixels.length != expectedLen) {
      playerPixels = Uint32List(expectedLen);
    }

    final prompt = host.effectiveActivePrompt;
    final listeningIds =
        prompt != null && prompt.kind == TownPromptKind.listening
        ? [
            for (final opt in prompt.options)
              if ((opt.itemId ?? opt.id).isNotEmpty) (opt.itemId ?? opt.id),
          ]
        : const <String>[];

    final lifeStage = host.resolvedLifeStage();
    final worldFlags = host.worldFlags;
    final cachedState = _stateCache.resolve(
      session: session,
      layout: bundle.layout,
      snapshot: snapshot,
      pack: pack,
      isA1KidMode: kidMode,
      lifeStage: lifeStage,
      worldFlags: worldFlags,
    );
    activeSoftOutlineTargetIds = cachedState.softOutlineTargetIds;
    final playingLineKey = host.audio.current?.lineKey;
    final propOverrides =
        roomScript?.propStateOverridesForBeat(playingLineKey) ?? const {};
    final focus = actors.facePropKey;
    final delivering =
        roomScript?.heldItem != null && pack.npcs.containsKey(focus);
    final activePropStates = propOverrides.isEmpty && !delivering
        ? cachedState.propStates
        : {
            ...cachedState.propStates,
            ...propOverrides,
            if (delivering) 'deliveryTarget': focus!,
          };
    final forceWindowGuest =
        roomScript?.forceWindowGuestForBeat(playingLineKey) ?? false;
    npcDrawn.clear();
    npcSpots.clear();
    playerHitRect = null;
    needBadge = null;
    npcHitRects = bundle.renderFrame(
      walkingGuests: _guestWalk(bundle, activePropStates),
      needBounds: (r) => needBadge = r,
      playerRectOut: (r) => playerHitRect = r,
      npcDrawnOut: npcDrawn,
      npcSpotsOut: npcSpots,
      engine: engine,
      display: displayPixels,
      frame: frame,
      cam: cam,
      snapshot: effectiveSnapshot,
      pack: pack,
      isHomeBuilding: isHome,
      activeFlags: flags,
      activeHomeItemToggles: session.activeHomeItemToggles,
      playerX: actors.playerX,
      playerY: actors.playerY,
      playerDirection: actors.playerDirection,
      playerPose: actors.playerPose,
      animTick: _animTick,
      spritePack: spritePack(),
      angledSpritePack: angled,
      playerSpriteOut: playerPixels,
      highlightTouchAreaId: session.lastReactedTouchAreaId,
      sparkleTicks: session.sparkleTicks,
      listeningOptionItemIds: listeningIds,
      heldCorrectionItemId: session.heldCorrectionItemId,
      counterPlacedItemId: session.counterPlacedItemId,
      companionNpcId: host.activeCompanionId,
      companionPosition: npc.position,
      companionDirection: npc.direction,
      companionPose: companion.pose,
      companionWarmReaction: companion.isWarmReactionActive,
      playerWorldYaw: actors.playerWorldYaw,
      companionWorldYaw: npc.worldYaw,
      suppressBillsNeed: kidMode,
      lockedTouchAreaIds: host.lockedTouchAreaIds,
      guidedTargetItemId: companion.guidedTargetItemId,
      guidedDoorwayId: companion.guidedDoorwayId,
      isA1KidMode: kidMode,
      lifeStage: lifeStage,
      worldFlags: worldFlags,
      corner: camera.corner,
      roomScript: roomScript,
      playerSeatId: session.activePlayerSeatId,
      actorWantItemIds: {
        for (final npc in roomScript?.npcs.values ?? const <NpcStageView>[])
          if (npc.visible && npc.wants != null) npc.npcId: npc.wants!,
      },
      goldActorIds: {
        for (final npc in roomScript?.npcs.values ?? const <NpcStageView>[])
          if (npc.visible && npc.wantMet) npc.npcId,
      },
      reduceMotion: host.services.reduceMotion,
      idleEscalationStage: session.idleEscalationStage,
      tapRingPicPos: session.tapRingPicPos,
      tapRingIsInteractive: session.tapRingIsInteractive,
      tapRingTicks: session.tapRingTicks,
      tapBounceTargetId: session.tapBounceTargetId,
      tapBounceTicks: session.tapBounceTicks,
      tappedTargetHighlightId: session.tappedTargetHighlightId,
      softOutlineTargetIds: activeSoftOutlineTargetIds,
      propStates: activePropStates,
      forceWindowGuest: forceWindowGuest,
    );

    if (notifyPaint) {
      _repaint.notify();
    }
    final rendered = onFrameRendered();
    if (rendered != null) {
      if (deferFrameCallback) {
        if (!_frameCallbackScheduled) {
          _frameCallbackScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _frameCallbackScheduled = false;
            if (!host.mounted) return;
            onFrameRendered()?.call(displayPixels);
          });
        }
      } else {
        rendered(displayPixels);
      }
    }
  }

  void onTick(Duration elapsed) {
    if (!host.mounted || host.services.reduceMotion) return;
    final bucket = elapsed.inMicroseconds ~/ _frameIntervalMicros;
    if (bucket == _lastTickBucket) return;
    _lastTickBucket = bucket;
    _animTick = bucket;

    final bundle = host.currentVisualBundle;
    final wasNpcWalking = npc.target != null;
    if (bundle != null) {
      actors.tick(bundle);
      npc.step(bundle, faceItemId: host.prompts.guidedFaceItemId);
    }
    if (wasNpcWalking && npc.target == null) {
      host.notifyActivitySettled();
    }

    if (session.sparkleTicks > 0) {
      session.sparkleTicks--;
    }
    if (session.companionWarmTicks > 0) {
      session.companionWarmTicks--;
    }
    if (session.tapRingTicks > 0) {
      session.tapRingTicks--;
    }
    if (session.tapBounceTicks > 0) {
      session.tapBounceTicks--;
      if (session.tapBounceTicks == 0) {
        session.tapBounceTargetId = null;
      }
    }
    if (actors.walkTarget == null &&
        !actors.hasPendingAction &&
        session.tapRingTicks == 0) {
      session.tappedTargetHighlightId = null;
    }

    render(notifyPaint: true);
  }

  /// Sizes the picture for the stage the screen just measured, and draws it
  /// when the size changed.
  void ensureFrameForStage({
    required double availW,
    required double availH,
    required double dpr,
    required TownRoomVisualBundle bundle,
  }) {
    final layout = bundle.layout;
    if (bundle.is3dRoom) {
      _lastAvailW = availW;
      _lastAvailH = availH;
      _lastDpr = dpr;
      final nextFrame = Town3dRoomScene.stageFrameForViewport(
        availW: availW,
        availH: availH,
        dpr: dpr,
        pictureW: bundle.pictureW,
        pictureH: bundle.pictureH,
        cameraZoom: camera.zoom,
      );
      if (nextFrame != frame) {
        frame = nextFrame;
        displayPixels = Uint32List(nextFrame.w * nextFrame.h);
        render(notifyPaint: false, deferFrameCallback: true);
      }
      return;
    }
    final fitted = StoryFrame.fit(availW * dpr, availH * dpr);
    final maxLayW = layout.sizeW >= 6
        ? layout.sizeW - (layout.sizeW % 6)
        : layout.sizeW;
    final maxLayH = layout.sizeH >= 6
        ? layout.sizeH - (layout.sizeH % 6)
        : layout.sizeH;
    final useFullRoom = layout.sizeW <= frameMaxW && layout.sizeH <= frameMaxH;
    final targetW = useFullRoom ? maxLayW : math.min(fitted.w, maxLayW);
    final targetH = useFullRoom ? maxLayH : math.min(fitted.h, maxLayH);
    if (targetW <= 0 || targetH <= 0) return;
    if (targetW != frame.w || targetH != frame.h) {
      frame = StoryFrame(targetW, targetH, fitted.scale);
      displayPixels = Uint32List(targetW * targetH);
      render(notifyPaint: false, deferFrameCallback: true);
    }
  }
}
