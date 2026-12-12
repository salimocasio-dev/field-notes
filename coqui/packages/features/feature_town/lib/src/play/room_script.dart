import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_views.dart';

/// What the SRS engine knows about one word right now.
enum WordPhase { fresh, taught, check, known, parked }

/// What kind of thing a touch area stands for.
enum RoomTargetKind { prop, chair, door }

/// Highlight ids that name a screen part rather than a touch area.
abstract final class RoomHighlight {
  /// The hand badge: the thing the kid holds.
  static const String heldItem = 'held_item';
}

/// What a touch area means to a room script.
final class RoomTarget {
  const RoomTarget(this.kind, this.id, {this.standSpotId});

  final RoomTargetKind kind;

  /// Prop id, chair (seat) id, or doorway id.
  final String id;

  /// Safe-spot id the kid walks to, when the touch area's own point will not do.
  final String? standSpotId;
}

/// Read-only world the script may look at.
final class RoomWorld {
  const RoomWorld({
    required this.pack,
    this.flags = const {},
    this.townDay = 0,
  });

  final TownPack pack;

  /// `TownSave.worldFlags`, read-only.
  final Map<String, Object?> flags;

  /// Current simulated town day.
  final int townDay;
}

/// What a room script may ask its host to do.
abstract interface class RoomCtx {
  /// Queues the dialogue line named [lineKey]. [asksForAction] marks a line
  /// that asks the learner to do something, so the caption stays open.
  void say(
    String lineKey, {
    String? speakerId,
    bool asksForAction = false,
    bool recordOnComplete = true,
  });

  /// Whether the pack has a quest line for [lineKey] in this room.
  bool hasLine(String lineKey);

  /// Reports that quest [questId] was just completed.
  void done(String questId);

  /// Walks the kid through doorway [doorwayId].
  void enterDoor(String doorwayId);

  /// Asks a prompt through the room's prompt controller. Until that controller
  /// exists the host answers null.
  Future<bool?> ask(String promptKey);

  /// What the engine knows about this word right now.
  WordPhase wordPhase(String itemId);

  /// Whether [itemId] is open for speaking in the learner's progress store.
  bool openForSpeaking(String itemId);

  /// Total `Skill.mouth` attempts recorded for [itemId].
  int mouthAttempts(String itemId);

  /// Total `Skill.mouth` correct answers recorded for [itemId].
  int mouthCorrect(String itemId);

  /// Whether "Speak in stories" (`habla` setting) is enabled.
  bool get speaksInStories;

  /// Whether Quiet mode is currently enabled.
  bool get isQuietMode;

  /// Whether speech recognition is available for the current room session.
  bool get isSpeechAvailable;

  /// Grades `Skill.mouth` directly for [itemId] without writing `Skill.ear`.
  void gradeMouth(String itemId, {required bool ok});

  /// Queues the A1 unrecognized-speech apology line for [speakerId] with
  /// `recordOnComplete: false`.
  void sayUnrecognized(String speakerId);

  /// Plays a gentle neutral tone (e.g. on a 2-miss exit).
  void playNeutralTone();

  /// Plays a gentle right/chime tone (e.g. on a valid spoken reply or pass).
  void playRightTone();

  /// Clears previously reported quest IDs so a replay lap reports all quests.
  void resetReportedQuests();

  /// The kid just did the helped step for this word.
  void taught(String itemId);

  /// Records that [itemId] was met in context; when [hear] is true, also stamps
  /// `heard` before flushing.
  void metContext(String itemId, {bool hear = true});

  /// Records `heard` for [itemId] during a spoken line, flushed at step end.
  void heardInLine(String itemId);

  /// Requests sleeping at home (advancing the town day and resetting morning).
  void sleepAtHome();

  /// The kid answered a check. [spoken] is true when the mic heard it.
  void checked(String itemId, {required bool passed, bool spoken = false});

  /// Cancels grading for [itemId] for the remainder of the current quest
  /// (used for opposite pairs like grande/pequeña or sí/no after a miss,
  /// or when a help beat reveals a word).
  void cancelCheckForQuest(String itemId);

  /// House-wide loop save persisted under `quest.family_house`.
  HouseLoopSave get houseSave;

  /// Learner character sex used for gendered Spanish address (`papá`/`mamá`).
  CharacterSex get learnerSex;

  RoomWorld get world;
}

enum ScriptSpeechOutcome {
  correct,
  retry,
  unusable,
  redirect,
  assisted,
  touchChoice,
  cancelled,
}

/// The rules of one room, in plain Dart.
///
/// Handlers return true only for a real, successful change (pick up, put down,
/// pour, drink, open or close, sit, accepted give, refill, enter). Hints, word
/// taps, refusals, catches and no-ops return false. The getters are pure views.
abstract class RoomScript {
  String get roomId;
  String get companionId;

  void onEnter(RoomCtx c);
  bool onTapProp(RoomCtx c, String propId);
  bool onTapChair(RoomCtx c, String chairId);
  bool onTapNpc(RoomCtx c, String npcId);
  bool onTapDoor(RoomCtx c, String doorwayId);
  bool onTapSelf(RoomCtx c);
  bool onDrinkHeld(RoomCtx c);
  bool onPutDownHeld(RoomCtx c);
  void onIdle(RoomCtx c);

  /// The learner tapped the picture [itemId] on the quest sheet: the companion
  /// walks to its place and points. Returns true when it was handled.
  bool onPointAt(RoomCtx c, String itemId) => false;

  /// Revealed quests, in declared order.
  List<QuestCard> get quests;
  Map<String, NpcStageView> get npcs;
  HeldItemView? get heldItem;
  Set<String> get playerCosmetics;
  Map<String, String> get propStates;
  Set<String> get hiddenDoorwayIds;

  /// Surface prop id to the prop ids that rest on it, in tray order. A prop is
  /// on the surface when its [propStates] value is not `held`.
  Map<String, List<String>> get surfaceProps => const {};

  /// The ids of the surfaces and of the things that lie on them.
  Set<String> get surfacePropIds => {
    for (final e in surfaceProps.entries) ...[e.key, ...e.value],
  };

  /// Touch-area id to what it stands for.
  Map<String, RoomTarget> get targets;

  /// The target the companion is pointing at.
  String? get highlightTargetId;

  /// Doorway id to glow/guide when the script explicitly guides a door,
  /// or `null` when doors stay quiet (e.g. during unhelped checks).
  String? get guidedDoorwayId => null;

  /// The single active need icon shown above an adult, `'player'`, a plant,
  /// or a prop (strictly one icon at a time), or `null`.
  RoomNeedCue? get activeNeedCue => null;

  /// Script-driven check wait duration (e.g. 5 s in-room or 8 s cross-room),
  /// or `null` when no check timer is active.
  Duration? get checkTimeout => null;

  /// Called when [checkTimeout] elapses without a learner answer.
  void onCheckTimeout(RoomCtx c) {}

  /// Current doorway guidance mode (`quiet`, `guided`, or `unhelped`).
  HouseDoorMode get doorMode => HouseDoorMode.quiet;

  /// Whether the companion is actively guiding a house doorway this step.
  bool get isGuidingHouseDoor =>
      guidedDoorwayId != null &&
      doorMode == HouseDoorMode.guided &&
      HouseFloorPlanGraph.isHouseRoom(roomId);

  /// Expected destination room id during cross-room travel, or `null`.
  String? get expectedTargetRoomId => null;

  /// Called when the learner enters [enteredRoomId] while this script is active.
  void onWrongRoomEntered(RoomCtx c, String enteredRoomId) {}

  /// Canonical target or NPC IDs that should show a calm soft destination outline.
  Set<String> get softOutlineTargetIds => const {};

  /// Whether an active comprehension check step is running (controls 5s delay
  /// before revealing [softOutlineTargetIds]).
  bool get isCheckStepActive => checkTimeout != null;

  /// Shared dialogue room tag when multiple rooms share one quest rule pool,
  /// or `null` to match [roomId] only.
  String? get dialogueRoomId => null;

  /// Active scripted speech prompt state, or `null` when no speech turn runs.
  RoomSpeechPromptView? get speechPrompt => null;

  /// Handles a spoken transcript delivered during an active [speechPrompt].
  ScriptSpeechOutcome onSpeechReply(
    RoomCtx c, {
    required String transcript,
    required bool recognized,
  }) => ScriptSpeechOutcome.cancelled;

  bool get showMicUnavailable => false;

  /// All exits require script approval, including walk arrivals.
  bool get routesAllDoors => false;

  /// Handles picking a quiet-mode reply bubble during [speechPrompt].
  bool onQuietBubblePick(RoomCtx c, String optionId) => false;

  /// Called when speech recognition is unavailable or errors on a speech prompt.
  void onSpeechUnavailable(RoomCtx c) {}

  /// Whether this script may call [RoomCtx.sleepAtHome] during a handler run.
  bool get mayTriggerSleep => false;

  /// Restores a playable state if the pending day could not be committed.
  void onSleepWriteFailed(RoomCtx c) {}

  /// Called when the audio channel starts speaking [lineKey].
  void onBeatStart(RoomCtx c, String lineKey) {}

  /// Called when the audio channel finishes speaking [lineKey].
  void onBeatComplete(RoomCtx c, String lineKey, {bool recordWrites = true}) {}

  /// Lines dropped by cancellation or replacement, including any unfinished
  /// current line. Release presentation gates without simulating completion.
  void onBeatsInterrupted(Set<String> lineKeys) {}

  /// Called when the learner walks away during an active speech turn.
  bool onWalkAway(RoomCtx c) => false;

  /// Called when Quiet mode is switched on while a speech prompt is active.
  void onQuietModeEnabled(RoomCtx c) {}

  /// Whether this script currently yields control to free-roam town play.
  bool get yieldsToFreeRoam => false;

  /// Whether the wordless nod/decline choice dock should show in the subtitle bar.
  bool get hasChoiceDock => false;

  /// Handles picking a wordless choice dock option (`'yes'` / `'no'`).
  bool onPickChoice(RoomCtx c, String optionId) => false;

  /// Handles tapping a quest card (such as an `iconOnly` replay card).
  bool onTapQuestCard(RoomCtx c, String questId) => false;

  /// Called after [RoomCtx.sleepAtHome] has landed and incremented the town day.
  bool onSleepLanded(RoomCtx c) => false;

  /// Whether script-level idle beckon lines should stay muted in favor of the
  /// script's own check/timeout prompts.
  bool get suppressIdleBeckonSpeech => false;

  /// Transient prop-state overrides while [playingLineKey] is actively speaking.
  Map<String, String> propStateOverridesForBeat(String? playingLineKey) =>
      const {};

  /// Whether the window guest should stay rendered while [playingLineKey] plays.
  bool forceWindowGuestForBeat(String? playingLineKey) => false;

  /// Whether the stage should render in warm evening lighting (e.g. Quest 15).
  bool get isEveningLight => false;

  /// Whether the room screen should apply the calm bedtime dim overlay.
  bool get isDimmed => false;

  /// Seat id while the kid sits.
  String? get playerSeatId;

  /// A JSON-safe copy of everything the room remembers.
  Map<String, Object?> save();

  /// Replaces the room's memory with [data] from [save].
  void restore(Map<String, Object?> data);
}
