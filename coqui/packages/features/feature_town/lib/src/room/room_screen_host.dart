import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// How a spoken reply to a local A1 prompt was heard.
typedef RoomSpeechOutcome = ({
  TownSpeechOutcomeKind kind,
  String? matchedItemId,
});

/// What a room controller needs from the screen that holds it.
abstract interface class RoomScreenHost {
  Services get services;

  /// Whether the screen is still in the tree.
  bool get mounted;

  /// How long one speaking turn may listen.
  Duration get speechTimeout;

  /// The engine's state, if there is an engine.
  TownSnapshot? get snapshot;

  RoomPromptController get prompts;

  RoomAudioChannel get audio;

  /// Touch areas of the room on screen.
  List<TownTouchArea> get roomTouchAreas;

  /// Touch areas the learner may not use yet.
  Set<String> get lockedTouchAreaIds;

  /// Changes state and rebuilds the screen.
  void update(void Function() change);

  /// Draws the room picture again.
  void render({bool notifyPaint = true});

  void showCaption({bool scheduleFadeNow});

  void sayClip(
    String? id, {
    String? fallbackClipId,
    String? fallbackText,
    bool replay = false,
  });

  set snapshot(TownSnapshot? next);

  /// How long the room waits before it nudges an idle learner.
  Duration get idleNudgeDelay;

  /// The host running the room's script, if it has one.
  RoomScriptHost? get roomHost;

  /// Whether [roomHost] is attached and not yielding to free roam.
  bool get hasActiveScript;

  /// The active [RoomScript], or `null` when absent or yielding to free roam.
  RoomScript? get activeScript;

  /// The picture and layout of the room on screen.
  TownRoomVisualBundle? get currentVisualBundle;

  bool get isA1KidMode;

  String? get activeCompanionId;

  /// The engine's prompt, or the local A1 one.
  TownActivePrompt? get effectiveActivePrompt;

  bool get isSleepTransitionActive;

  bool get isItemsDrawerOpen;

  TownPlan? get activeArrivalPlan;

  String? get loadedRoomKey;

  /// A1 stages the learner has unlocked.
  Set<String> get unlockedStages;

  Map<String, Object?> get worldFlags;

  TownLifeStage resolvedLifeStage();

  TownNpc? activeCompanionNpc(TownPack pack);

  void refreshA1UnlockCache();

  /// Puts the companion where the room script has them.
  void syncCompanionToRoomPlay(TownRoomVisualBundle bundle);

  /// Walks the companion to a prop or a doorway.
  void leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  });

  /// Hides the caption after its usual wait.
  void scheduleCaptionAutoFade();

  /// Keeps the caption from hiding on its own.
  void cancelCaptionFade();

  /// Brings the room on screen up to the engine's state and draws it.
  void syncRoomAndRender({required bool notifyPaint});

  TownRoomLayout? resolveRoomLayout(TownSnapshot? snapshot, TownPack? pack);

  bool isHomeBuilding(TownSnapshot snapshot, TownPack pack);

  /// Opens the town map, if the screen can.
  void Function()? get onOpenMap;

  /// Opens the closet, if the screen can.
  void Function()? get onOpenCloset;

  /// Shows the quest sheet, and completes when it is closed.
  Future<void> showQuestSheet(RoomScriptHost roomHost, TownPack pack);

  /// Size and scale of the picture on screen.
  StoryFrame get currentFrame;

  /// Camera view `[x, y, w, h]` in picture coordinates.
  List<int> get currentCamera;

  TownRoomCorner get activeRoomCorner;

  /// The people as drawn last frame.
  Map<String, TownDrawnFigure> get npcDrawn;

  /// Where the people can be tapped, in picture px.
  Map<String, TownPicRect> get npcHitRects;

  /// Whether the companion NPC is currently walking to a spot.
  bool get isCompanionWalking;

  /// Called when spoken audio or companion movement finishes so idle timers arm.
  void notifyActivitySettled();

  /// Records learner play activity for the screen's learning-minutes tracker.
  void recordPlayActivity();

  /// Flushes any accrued active Town learning minutes immediately.
  void flushPlayTime();

  /// Re-evaluates whether the room screen is playable and visible for play-time tracking.
  void syncPlayTimeVisibility();
}
