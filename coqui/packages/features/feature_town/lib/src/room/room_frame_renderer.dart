import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_companion_sync.dart';
import 'package:feature_town/src/room/room_doorway_layout.dart';
import 'package:feature_town/src/room/room_frame_inputs.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_stage_motion.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

class _RoomFrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// The room picture: its camera view, 3D frame state, what was drawn last, and
/// the animation tick. The screen owns the ticker that calls [onTick].
final class RoomFrameRenderer {
  RoomFrameRenderer(
    this.host,
    this.session, {
    required this.camera,
    required this.actors,
    required this.npc,
    required this.companion,
    required this.spritePack,
    required this.angledSpritePack,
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

  final CreatorSpritePack? Function() spritePack;
  final CreatorSpritePack? Function() angledSpritePack;

  final _RoomFrameNotifier _repaint = _RoomFrameNotifier();

  StoryFrame frame = const StoryFrame(frameMaxW, frameMaxH, 1);
  Uint32List playerPixels = Uint32List(_spritePixelCount);
  List<int> cam = const [0, 0, frameMaxW, frameMaxH];
  Town3dFrameState? frame3d;

  TownPicRect? get needBadge {
    final live = frame3d;
    if (live == null) return null;
    final rect = Town3dCanvasFeedback.activeNeedCueRect(live);
    return rect == null
        ? null
        : (x: rect.left, y: rect.top, w: rect.width, h: rect.height);
  }

  Map<String, TownPicRect> npcHitRects = const {};
  TownPicRect? playerHitRect;
  final Map<String, TownDrawnFigure> npcDrawn = {};
  final Map<String, TownPoint> npcSpots = {};
  Set<String> activeVisualFlags = const {};
  NeedArea? displayedTopNeed;

  int _animTick = 0;
  double _animTimeSeconds = 0.0;
  int _lastElapsedMicros = -1;
  final _motion = RoomStageMotion();
  int _lastTickBucket = -1;
  double _lastAvailW = 390.0;
  double _lastAvailH = 844.0;
  double _lastDpr = 1.0;
  double _topHudClearY = 0.0;

  Object? _lastFrameInputs;
  Set<String> _lastHomeItemToggles = const {};

  final RoomRenderStateCache _stateCache = RoomRenderStateCache();

  /// Repaints the picture when it changes.
  Listenable get repaint => _repaint;

  void dispose() => _repaint.dispose();

  void sync3dFrameForZoom(int zoom) {
    final bundle = host.currentVisualBundle;
    if (bundle == null) return;
    frame = Town3dRoomScene.stageFrameForViewport(
      availW: _lastAvailW,
      availH: _lastAvailH,
      dpr: _lastDpr,
      pictureW: bundle.pictureW,
      pictureH: bundle.pictureH,
      cameraZoom: zoom,
    );
  }

  void render({
    required bool notifyPaint,
    bool deferFrameCallback = false,
    double stepScale = 1.0,
  }) {
    final snapshot = host.snapshot;
    final pack = host.services.townPack;
    final bundle = host.currentVisualBundle;
    if (snapshot == null || pack == null || bundle == null) return;

    final roomScript = session.activeScript;
    final effectiveSnapshot = RoomStageMotion.effectiveSnapshot(
      snapshot,
      roomScript,
    );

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

    camera.applyPromptZoom(
      listening: host.effectiveActivePrompt?.kind == TownPromptKind.listening,
    );
    sync3dFrameForZoom(camera.zoom);

    final view = Town3dRoomScene.cameraViewForViewport(
      availW: _lastAvailW,
      availH: _lastAvailH,
      pictureW: bundle.pictureW,
      pictureH: bundle.pictureH,
      cameraZoom: camera.zoom,
    );
    final focusRects = _focusRects(bundle);
    _lastFrameInputs = _frameInputs(bundle, focusRects);
    _lastHomeItemToggles = Set.of(session.activeHomeItemToggles);
    cam = camera.computeCam(
      bundle: bundle,
      frame: frame,
      playerX: actors.playerX,
      playerY: actors.playerY,
      block: effectiveSnapshot.timeBlock,
      reduceMotion: host.services.reduceMotion,
      walking: actors.walkTarget != null,
      viewW: view.w,
      viewH: view.h,
      portrait: _lastAvailH >= _lastAvailW,
      focusTargetPic: _motion.focus(
        bundle,
        camera.corner,
        effectiveSnapshot.timeBlock,
        focusRects,
        roomScript?.routesAllDoors == true
            ? host.audio.current?.speakerId
            : null,
        companion.guidedTargetItemId ?? companion.guidedDoorwayId,
        roomScript?.propStates ?? const {},
      ),
      stepScale: stepScale,
    );

    final angled = angledSpritePack();
    final charPack = (angled != null && angled.isAngled)
        ? angled
        : spritePack();
    final expectedLen = charPack != null
        ? charPack.cellWidth * charPack.cellHeight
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
    final activePropStates = _motion.overrides(
      cachedState.propStates,
      roomScript?.propStateOverridesForBeat(playingLineKey) ?? const {},
      pack,
      roomScript?.heldItem == null ? null : actors.facePropKey,
    );
    final forceWindowGuest =
        roomScript?.forceWindowGuestForBeat(playingLineKey) ?? false;
    npcDrawn.clear();
    npcSpots.clear();
    playerHitRect = null;
    RoomDoorwayLayout.updateEntrySuppression(session, bundle, actors.playerPos);
    npcHitRects = bundle.renderFrame(
      walkingGuests: _motion.walk(
        bundle,
        activePropStates,
        host.audio.current,
        _animTick,
        host.services.reduceMotion,
        player: actors.playerPos,
        animTickFloat: _animTimeSeconds * 14.0,
      ),
      playerRectOut: (r) => playerHitRect = r,
      npcDrawnOut: npcDrawn,
      npcSpotsOut: npcSpots,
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
      animTimeSeconds: _animTimeSeconds,
      on3dFrame: (f) => frame3d = f,
      spritePack: spritePack(),
      angledSpritePack: angled,
      playerSpriteOut: playerPixels,
      highlightTouchAreaId: session.lastReactedTouchAreaId,
      sparkleTicks: session.sparkleTicks,
      listeningOptionItemIds: listeningIds,
      heldCorrectionItemId: session.heldCorrectionItemId,
      counterPlacedItemId: session.counterPlacedItemId,
      companionNpcId: host.activeCompanionId,
      companionPosition: npc.standClear(bundle, actors.standingAt),
      companionDrawnAt: npc.drawnAt,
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
      tapRingProgress: session.tapRingProgress,
      tapBounceProgress: session.tapBounceProgress,
      tappedTargetHighlightId: session.tappedTargetHighlightId,
      softOutlineTargetIds: activeSoftOutlineTargetIds,
      propStates: activePropStates,
      forceWindowGuest: forceWindowGuest,
      topClearPicY:
          cam[1] +
          math.max(
                0.0,
                _topHudClearY -
                    (_lastAvailH - frame.h * frame.scale / _lastDpr) / 2,
              ) *
              cam[3] /
              (frame.h * frame.scale / _lastDpr),
    );

    if (notifyPaint) _repaint.notify();
  }

  Map<String, TownPicRect> _focusRects(TownRoomVisualBundle bundle) =>
      frame3d?.bake.corner == camera.corner &&
          identical(frame3d?.scene3d, bundle.scene3d)
      ? npcHitRects
      : const {};

  Object _frameInputs(
    TownRoomVisualBundle bundle,
    Map<String, TownPicRect> focusRects,
  ) => roomFrameInputs(
    host: host,
    session: session,
    camera: camera,
    actors: actors,
    npc: npc,
    companion: companion,
    bundle: bundle,
    focusRects: focusRects,
  );

  bool _spritePhaseChanged(Town3dFrameState live) {
    final prev = live.feedback.animTick;
    final p = angledSpritePack() ?? spritePack();
    int pf(int t) => CreatorAnimationTiming.playerFrameIndex(
      p,
      pose: actors.playerPose,
      animTick: t,
    );
    int nf(int t) =>
        CreatorAnimationTiming.npcFrameIndex(p, walking: false, animTick: t);
    return pf(prev) != pf(_animTick) ||
        (live.hasIdleNpcFrames && nf(prev) != nf(_animTick)) ||
        (live.hasAnimalHops && (prev % 12 < 2) != (_animTick % 12 < 2));
  }

  /// A restarted ticker reports elapsed time from a new origin.
  void resetTickerClock() {
    _lastElapsedMicros = -1;
    _lastTickBucket = -1;
  }

  void onTick(Duration elapsed) {
    if (!host.mounted || host.services.reduceMotion) return;
    final nowMicros = elapsed.inMicroseconds;
    final dtMicros = _lastElapsedMicros < 0
        ? nowMicros
        : math.max(0, nowMicros - _lastElapsedMicros);
    _lastElapsedMicros = nowMicros;
    final dtSec = dtMicros / 1000000.0;
    _animTimeSeconds += dtSec;
    final stepScale = (dtSec * 14.0).clamp(0.0, 2.0);
    final bundle = host.currentVisualBundle;
    if (bundle == null) return;

    final bucket = nowMicros ~/ _frameIntervalMicros;
    if (bucket != _lastTickBucket) {
      _lastTickBucket = bucket;
      _animTick = bucket;
      if (session.companionWarmTicks > 0) session.companionWarmTicks--;
    }
    final feedbackChanged = session.advanceFeedback(dtSec * 14.0);
    final playerWasWalking = actors.walkTarget != null;
    final npcWasWalking = npc.target != null;
    final hadPendingAction =
        actors.hasPendingAction || actors.pendingDoorway != null;
    actors.tick(bundle, stepScale: stepScale);
    npc.step(
      bundle,
      faceItemId: host.prompts.guidedFaceItemId,
      stepScale: stepScale,
    );
    if (npcWasWalking && npc.target == null) host.notifyActivitySettled();
    if (actors.walkTarget == null &&
        !actors.hasPendingAction &&
        session.tapRingTicks == 0) {
      session.tappedTargetHighlightId = null;
    }

    final live = frame3d;
    final needsFrame =
        live == null ||
        playerWasWalking ||
        npcWasWalking ||
        actors.walkTarget != null ||
        npc.target != null ||
        hadPendingAction ||
        camera.isSettling ||
        _motion.isWalking ||
        feedbackChanged ||
        live.dynamicOpsDependOnTime ||
        live.feedback.needsAnimation ||
        _spritePhaseChanged(live) ||
        _lastFrameInputs != _frameInputs(bundle, _focusRects(bundle)) ||
        _lastHomeItemToggles.length != session.activeHomeItemToggles.length ||
        !_lastHomeItemToggles.containsAll(session.activeHomeItemToggles);
    if (needsFrame) render(notifyPaint: true, stepScale: stepScale);
  }

  /// Sizes the picture for the stage and triggers an initial draw when resized.
  void ensureFrameForStage({
    required double availW,
    required double availH,
    required double dpr,
    required double topHudClearY,
    required TownRoomVisualBundle bundle,
  }) {
    final viewportChanged =
        _lastAvailW != availW ||
        _lastAvailH != availH ||
        _lastDpr != dpr ||
        _topHudClearY != topHudClearY;
    _topHudClearY = topHudClearY;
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
    if (viewportChanged ||
        nextFrame != frame ||
        !identical(frame3d?.scene3d, bundle.scene3d)) {
      frame = nextFrame;
      render(notifyPaint: false, deferFrameCallback: true);
    }
  }
}
