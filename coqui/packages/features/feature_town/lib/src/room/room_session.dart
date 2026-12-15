import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/house_prop_mechanics.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart' show QuestCard, RoomLine;
import 'package:feature_town/src/room/first_quest_tips.dart';

/// Per-visit UI state of the room screen that more than one part of it reads
/// and writes. A plain holder: whoever changes a field redraws the screen.
final class RoomSession {
  /// Noche mic state of the speaking turn.
  NocheMicState micState = NocheMicState.ready;

  /// Line shown after a speaking turn.
  String? speechFeedbackText;

  /// Whether Quiet mode is on.
  bool quietMode = false;

  /// Item put on the counter by a speaking wrong-valid-item turn.
  String? counterPlacedItemId;

  /// Quiet reply bubble armed by the first tap.
  String? previewedQuietOptionId;

  /// The recognizer turn that is listening now.
  SpeechTurn? activeSpeechTurn;

  /// Raised to drop the results of an older speaking turn.
  int speechGeneration = 0;

  /// Remaining ticks of the sparkle reaction.
  int get sparkleTicks => _sparkle.ticks;
  set sparkleTicks(int ticks) => _sparkle.restart(ticks);
  final _sparkle = _RoomFeedbackCountdown();

  /// Whether the companion is showing a warm reaction.
  bool companionWarmActive = false;

  /// Remaining ticks of the companion's warm reaction.
  int companionWarmTicks = 0;

  /// The companion's warm line.
  String? companionPokeText;

  /// Who spoke the last line.
  String? lastDialogueSpeakerId;

  /// Item the NPC holds up after a wrong listening tap.
  String? heldCorrectionItemId;

  /// Hint shown after a tap on something locked.
  String? lockedInteractionHint;

  /// Line of the NPC being talked to.
  String? dialogueText;

  /// Word echoed by a free tap.
  String? freeTapLabel;

  /// Touch area or item last reacted to.
  String? lastReactedTouchAreaId;

  /// The last read or written save.
  TownSave? cachedSave;

  /// The host running the current room's script, if it has one.
  RoomScriptHost? roomHost;
  FirstQuestTips? tips;

  /// Whether [roomHost] is attached and its script is not yielding to free roam.
  bool get hasActiveScript =>
      roomHost != null && !roomHost!.script.yieldsToFreeRoam;

  /// The active [RoomScript], or `null` when absent or yielding to free roam.
  RoomScript? get activeScript => hasActiveScript ? roomHost!.script : null;

  /// True while an async replay-start persistence write is in flight.
  bool replayStarting = false;

  /// True once speech recognition fails fatally during this session.
  bool speechUnavailableThisSession = false;

  /// Latest live result from [RoomSpeechTurn.probeAvailability].
  bool speechProbedAvailable = true;

  /// Home items switched on.
  final Set<String> activeHomeItemToggles = <String>{};

  /// Last clip the room began to say.
  String? lastSpokenClipId;
  ({RoomLine line, String? clipId})? replayLine;
  bool get capturing =>
      activeSpeechTurn != null ||
      micState == NocheMicState.listening ||
      micState == NocheMicState.thinking;

  void clearCaption() {
    companionPokeText = null;
    companionWarmActive = false;
    dialogueText = null;
    freeTapLabel = null;
    lockedInteractionHint = null;
    speechFeedbackText = null;
    lastDialogueSpeakerId = null;
    lastSpokenClipId = null;
    replayLine = null;
    captionAsksForAction = false;
    captionTargetWordIds = const {};
  }

  /// Whether the line on screen asks the learner to do something, so its card
  /// stays open until the learner acts.
  bool captionAsksForAction = false;

  /// The words the line on screen is about; the caption colours them.
  Set<String> captionTargetWordIds = const <String>{};

  /// The quest just finished, while the goal ring flashes for it.
  QuestCard? questJustDone;

  /// Whether the last tap was on the closet.
  bool lastTappedClosetProp = false;

  /// Bed tapped last, so a second tap sleeps.
  String? lastTappedBedTouchAreaId;

  /// Whether the items drawer is open.
  bool itemsDrawerOpen = false;

  /// Line shown in the shop after a purchase fails.
  String? shopFeedbackText;

  /// How far the learner has dragged the picture sideways.
  double manualPanX = 0.0;

  /// Whether the learner's drag is in force.
  bool hasManualPan = false;

  /// Plan that brought the learner to this room.
  TownPlan? activeArrivalPlan;

  /// Whether the sleep transition is on screen.
  bool sleepTransitionActive = false;

  /// Current calm idle escalation stage (`0`..`3`).
  int idleEscalationStage = 0;

  /// Whether the learner has tapped anywhere in this room visit.
  bool hasEverTapped = false;

  /// Whether the companion is waving for an idle beckon.
  bool companionIdleWaveActive = false;

  /// Picture-space position of the active touch-down ring, if any.
  TownPoint? tapRingPicPos;

  /// Whether the active touch-down ring is for an interactive target vs floor.
  bool tapRingIsInteractive = false;

  /// Remaining ticks for the touch-down ring.
  int get tapRingTicks => _tapRing.ticks;
  set tapRingTicks(int ticks) => _tapRing.restart(ticks);
  final _tapRing = _RoomFeedbackCountdown();

  // Start with the same visible ring as the legacy 8- or 6-tick effect.
  double get tapRingProgress {
    final start = ((9 - _tapRing.duration) / 8.0).clamp(0.05, 1.0);
    return start + (1.0 - start) * _tapRing.progress;
  }

  /// Touch-area or prop id currently bouncing from a free tap.
  String? tapBounceTargetId;

  /// Remaining ticks for the free-tap bounce animation.
  int get tapBounceTicks => _tapBounce.ticks;
  set tapBounceTicks(int ticks) => _tapBounce.restart(ticks);
  final _tapBounce = _RoomFeedbackCountdown();

  double get tapBounceProgress => _tapBounce.progress;

  /// Advances the feedback in legacy tick units and reports any change,
  /// including the tick that expires the last effect.
  bool advanceFeedback(double ticks) {
    final sparkle = _sparkle.advance(ticks);
    final ring = _tapRing.advance(ticks);
    final bounce = _tapBounce.advance(ticks);
    if (bounce && tapBounceTicks == 0) tapBounceTargetId = null;
    return sparkle || ring || bounce;
  }

  /// Target key kept highlighted while walking toward an interactive tap.
  String? tappedTargetHighlightId;

  /// Whether touch-down ack tone already played on pointer down.
  bool tapAckPlayedOnDown = false;

  /// Multi-hop destination room queue queued from the 1-tap house floor plan.
  List<String> plannedRoomQueue = <String>[];

  /// Last room ID processed for [plannedRoomQueue] so repeated renders in the
  /// same room never re-advance or re-trigger doorway walks.
  String? lastPlannedQueueRoomId;

  /// Set synchronously when `enterDoorway` dispatches a room transition.
  bool didTriggerRoomTransition = false;

  /// Whether the 6-tile `family_house` floor plan overlay is open.
  bool floorPlanOpen = false;

  /// Whether the 5s in-room check delay has elapsed for soft destination outlines.
  bool checkSoftOutlineVisible = false;

  /// Live V3 interactive prop state for house rooms without a dedicated script.
  final HousePropMechanics houseProps = HousePropMechanics();

  /// Active 3D seat ID when the kid sits or lies down outside a room script.
  String? activePlayerSeatId;

  /// Doorway tag tapped by the learner so its name stays open while walking.
  String? tappedDoorwayId;

  /// Locked doorway ID showing a temporary padlock tag for [NocheMotion.lockHold].
  String? lockedDoorwayId;
  Timer? _lockedDoorwayTimer;

  /// Doorways near the kid's spawn on room entry that stay `rest` until the
  /// kid leaves their 1.5 m threshold circle once.
  final Set<String> entrySuppressedDoorwayIds = <String>{};

  /// Shows a temporary lock tag on [doorwayId] for [NocheMotion.lockHold].
  void showLockedDoorway(String doorwayId, VoidCallback onExpire) {
    _lockedDoorwayTimer?.cancel();
    lockedDoorwayId = doorwayId;
    _lockedDoorwayTimer = Timer(NocheMotion.lockHold, () {
      if (lockedDoorwayId == doorwayId) {
        lockedDoorwayId = null;
        onExpire();
      }
    });
  }

  /// Clears any active locked-doorway tag timer and state.
  void clearLockedDoorway() {
    _lockedDoorwayTimer?.cancel();
    _lockedDoorwayTimer = null;
    lockedDoorwayId = null;
  }

  /// Releases timers held by session-owned prop controllers.
  void dispose() {
    _lockedDoorwayTimer?.cancel();
    houseProps.dispose();
  }
}

final class _RoomFeedbackCountdown {
  int duration = 0;
  double _remaining = 0;

  int get ticks => _remaining.ceil();
  double get progress => duration == 0 ? 0.0 : 1.0 - _remaining / duration;

  void restart(int ticks) {
    duration = math.max(0, ticks);
    _remaining = duration.toDouble();
  }

  bool advance(double ticks) {
    if (_remaining == 0 || ticks <= 0) return false;
    _remaining = math.max(0.0, _remaining - ticks);
    return true;
  }
}
