import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// What can be read from, and asked of, a room screen from outside.
extension TownRoomScreenProbe on TownRoomScreenState {
  /// The people as drawn last frame.
  Map<String, TownDrawnFigure> get npcDrawn => parts.host.npcDrawn;

  /// Where the people of the room can be tapped, in picture px.
  Map<String, TownPicRect> get npcHitRects => parts.host.npcHitRects;

  /// Pending doorway the player is currently walking toward before entering.
  TownRoomDoorway? get pendingDoorway => parts.actors.pendingDoorway;

  /// Doorway IDs temporarily disarmed until the player leaves their threshold.
  Set<String> get disarmedDoorwayIds =>
      Set.unmodifiable(parts.actors.disarmedDoorwayIds);

  /// The host running the current room's script (e.g. the porch in A1 Kid
  /// mode), else `null`.
  RoomScriptHost? get roomHost => parts.host.roomHost;
  bool get hasActiveScript => parts.host.hasActiveScript;
  RoomScript? get activeScript => parts.host.activeScript;

  Services get services => parts.host.services;
  Duration get speechTimeout => parts.host.speechTimeout;
  TownSnapshot? get snapshot => parts.host.snapshot;
  set snapshot(TownSnapshot? next) => parts.host.snapshot = next;
  RoomPromptController get prompts => parts.host.prompts;
  RoomAudioChannel get audio => parts.host.audio;
  List<TownTouchArea> get roomTouchAreas => parts.host.roomTouchAreas;
  void update(void Function() change) => parts.host.update(change);
  void render({bool notifyPaint = true}) =>
      parts.host.render(notifyPaint: notifyPaint);
  void showCaption({bool scheduleFadeNow = false}) =>
      parts.host.showCaption(scheduleFadeNow: scheduleFadeNow);
  void sayClip(
    String? id, {
    String? fallbackClipId,
    String? fallbackText,
    bool replay = false,
  }) => parts.host.sayClip(
    id,
    fallbackClipId: fallbackClipId,
    fallbackText: fallbackText,
    replay: replay,
  );
  Duration get idleNudgeDelay => parts.host.idleNudgeDelay;
  bool get isItemsDrawerOpen => parts.host.isItemsDrawerOpen;
  String? get loadedRoomKey => parts.host.loadedRoomKey;
  Set<String> get unlockedStages => parts.host.unlockedStages;
  Map<String, Object?> get worldFlags => parts.host.worldFlags;
  TownLifeStage resolvedLifeStage() => parts.host.resolvedLifeStage();
  TownNpc? activeCompanionNpc(TownPack pack) =>
      parts.host.activeCompanionNpc(pack);
  void refreshA1UnlockCache() => parts.host.refreshA1UnlockCache();
  void syncCompanionToRoomPlay(TownRoomVisualBundle bundle) =>
      parts.host.syncCompanionToRoomPlay(bundle);
  void leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  }) => parts.host.leadCompanionToTarget(
    bundle: bundle,
    targetItemId: targetItemId,
    targetDoorwayId: targetDoorwayId,
  );
  void scheduleCaptionAutoFade() => parts.host.scheduleCaptionAutoFade();
  void cancelCaptionFade() => parts.host.cancelCaptionFade();
  void syncRoomAndRender({required bool notifyPaint}) =>
      parts.host.syncRoomAndRender(notifyPaint: notifyPaint);
  TownRoomLayout? resolveRoomLayout(TownSnapshot? snapshot, TownPack? pack) =>
      parts.host.resolveRoomLayout(snapshot, pack);
  bool isHomeBuilding(TownSnapshot snapshot, TownPack pack) =>
      parts.host.isHomeBuilding(snapshot, pack);
  void Function()? get onOpenMap => parts.host.onOpenMap;
  void Function()? get onOpenCloset => parts.host.onOpenCloset;
  Future<void> showQuestSheet(RoomScriptHost roomHost, TownPack pack) =>
      parts.host.showQuestSheet(roomHost, pack);

  /// Whether A1 Kid + Companion mode is currently active.
  bool get isA1KidMode => parts.host.isA1KidMode;

  /// Active A1 companion NPC ID when [isA1KidMode] is true, else `null`.
  String? get activeCompanionId => parts.host.activeCompanionId;

  /// Active per-visit session state, for tests.
  @visibleForTesting
  RoomSession get activeSession => parts.session;

  /// Current picture-space position of the active A1 companion, if present.
  TownPoint? get companionPosition => parts.npc.position;

  /// Current walk target for the active A1 companion, if moving.
  TownPoint? get companionTarget => parts.npc.target;

  /// Shuffled-deck dialogue memory used by the A1 companion teacher.
  TownA1LineDeck get a1LineDeck => parts.prompts.lineDeck;

  /// Current pose of the active A1 companion.
  TownNpcPose get companionPose => parts.companion.pose;

  /// Active non-blocking A1 teacher beat, if any.
  TownA1GuidanceBeat? get activeGuidanceBeat => parts.prompts.guidanceBeat;

  /// Whether the companion is currently displaying a warm poke reaction.
  bool get isCompanionWarmReactionActive =>
      parts.companion.isWarmReactionActive;

  /// Current warm poke line shown for the companion, if any.
  String? get companionPokeText => parts.session.companionPokeText;

  /// Currently active prompt (engine-owned or local A1 rhythm prompt).
  TownActivePrompt? get effectiveActivePrompt =>
      parts.host.effectiveActivePrompt;

  /// Touch area IDs in the current room locked above the learner's current
  /// CEFR level or A1 stage.
  Set<String> get lockedTouchAreaIds => parts.host.lockedTouchAreaIds;

  /// Active visual bundle for the current room, if loaded.
  TownRoomVisualBundle? get currentVisualBundle =>
      parts.host.currentVisualBundle;

  /// Whether the calm sleep transition overlay is currently visible.
  bool get isSleepTransitionActive => parts.host.isSleepTransitionActive;

  /// Scheduled visit plan that triggered an arrival encounter in this room.
  TownPlan? get activeArrivalPlan => parts.host.activeArrivalPlan;

  /// Current `frame: 2` rendered display pixel buffer (`0xAABBGGRR`).
  Uint32List get currentPixels => parts.renderer.displayPixels;

  /// Current GPU Canvas 3D frame state for 3D rooms, or `null` in 2D rooms.
  Town3dFrameState? get currentFrame3d => parts.renderer.frame3d;

  /// Current 48 × 64 composited player sprite buffer (`0xAABBGGRR`).
  Uint32List get currentPlayerPixels => parts.renderer.playerPixels;

  /// Current [StoryFrame] dimensions and scale.
  StoryFrame get currentFrame => parts.host.currentFrame;

  /// Current camera view `[x, y, w, h]` in picture coordinates.
  List<int> get currentCamera => parts.host.currentCamera;

  /// Active visual overlay flags applied in the last rendered frame.
  Set<String> get activeVisualFlags =>
      Set.unmodifiable(parts.renderer.activeVisualFlags);

  /// Clip IDs detected as unrecorded or failing to play in the active pack.
  Set<String> get unrecordedClipIds =>
      Set.unmodifiable(parts.prompts.unrecordedClipIds);

  /// Top active need icon displayed over the player, or `null` if none.
  NeedArea? get displayedTopNeed => parts.renderer.displayedTopNeed;

  /// Player slump tier currently displayed.
  SlumpTier get displayedSlumpTier =>
      parts.visit.snapshot?.slumpTier ?? SlumpTier.none;

  /// Whether Quiet mode is currently active.
  bool get isQuietMode => parts.session.quietMode;

  /// Current Noche mic state for speaking turns.
  NocheMicState get micState => parts.session.micState;

  /// Item ID held up by the NPC during a listening wrong-tap correction.
  String? get heldCorrectionItemId => parts.session.heldCorrectionItemId;

  /// Item ID placed on the counter during a speaking wrong-valid-item turn.
  String? get counterPlacedItemId => parts.session.counterPlacedItemId;

  /// Most recent touch area or item ID reacted to by a free tap.
  String? get lastReactedTouchAreaId => parts.session.lastReactedTouchAreaId;

  /// Set of currently toggled active home item IDs.
  Set<String> get activeHomeItemToggles =>
      Set.unmodifiable(parts.session.activeHomeItemToggles);

  /// Current player position in picture coordinates.
  TownPoint get playerPosition =>
      (x: parts.actors.playerX, y: parts.actors.playerY);

  /// Remaining sparkle reaction animation ticks.
  int get sparkleTicksRemaining => parts.session.sparkleTicks;

  /// Active 3D diorama camera corner (`se`, `sw`, `nw`, `ne`).
  TownRoomCorner get activeRoomCorner => parts.host.activeRoomCorner;

  /// Active whole-number camera zoom multiplier (`1` or `2`).
  int get cameraZoom => parts.camera.zoom;

  /// Whether the user chose the zoom.
  bool get zoomPinnedByUser => parts.camera.zoomPinnedByUser;

  /// Whether the player is on the way somewhere.
  @visibleForTesting
  bool get isWalking => parts.actors.walkTarget != null;

  /// Current drag offset of the follow-cam, in picture px.
  @visibleForTesting
  ({double x, double y}) get cameraPan =>
      (x: parts.camera.panPicX, y: parts.camera.panPicY);

  /// Whether a short corner-switch fade transition is currently in flight.
  bool get isCornerTransitioning => parts.corner.isTransitioning;

  /// Switches the active 3D room corner view (pinning it by default so auto-orbit stops overriding).
  void setRoomCorner(TownRoomCorner corner, {bool pin = true}) =>
      parts.corner.setRoomCorner(corner, pin: pin);

  /// Cycles the active 3D room corner view by [step] quarter-turns.
  void cycleRoomCorner({int step = 1}) =>
      parts.corner.cycleRoomCorner(step: step);

  /// Sets the whole-number 3D room zoom (`1` or `2`).
  void setCameraZoom(int zoom, {bool pin = true}) =>
      parts.corner.setCameraZoom(zoom, pin: pin);

  /// Toggles the 3D room camera zoom between `1×` and `2×`.
  void toggleCameraZoom() => parts.corner.toggleCameraZoom();
}
