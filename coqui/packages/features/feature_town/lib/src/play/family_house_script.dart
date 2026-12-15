import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_quests_house.dart';
import 'package:feature_town/src/play/family_house_quests_house_end.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turn_runner.dart';
import 'package:feature_town/src/play/family_house_turns.dart';
import 'package:feature_town/src/play/first_quest_tip.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Orchestrates the 16-quest V4.1 listening-first family house loop
/// (`Q00.1`–`Q15.6`) across all 6 rooms of `family_house`.
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
class FamilyHouseScript extends RoomScript {
  FamilyHouseScript({required this.roomId, required this.pack, Rng? rng})
    : _rng = rng ?? _DartRng();

  @override
  final String roomId;
  final TownPack pack;
  final Rng _rng;
  final FamilyHouseState _s = FamilyHouseState();
  bool _restored = false;

  FirstQuestTip? get tipMoment => FirstQuestTip.at(_s, roomId);
  FamilyHouseStep get currentStep => _s.step;
  bool get laterVisit => _s.firstHouseVisitDone || _s.lap > 1 || _s.lapRunning;

  /// Exposed read-only view of the persistent loop state for tests & diagnostics.
  FamilyHouseState get debugState => _s;

  /// Whether [pack] contains the `house_v4` dialogue rule pool.
  static bool hasHouseV4Rules(TownPack pack) {
    for (final r in pack.dialogueRules) {
      if (r.criteria['quest'] == FamilyHouseBeats.questGroupKey) {
        return true;
      }
    }
    return false;
  }

  /// Returns a [FamilyHouseScript] for any of the 6 `family_house_*` rooms
  /// when running A1 kid mode and `house_v4` rules exist in [pack].
  static FamilyHouseScript? forRoom(
    String roomId,
    TownPack pack, {
    required bool isA1KidMode,
    Rng? rng,
  }) {
    if (!isA1KidMode) return null;
    if (!HouseFloorPlanGraph.isHouseRoom(roomId)) return null;
    if (!hasHouseV4Rules(pack)) return null;
    return FamilyHouseScript(roomId: roomId, pack: pack, rng: rng);
  }

  @override
  String get companionId => FamilyHouseBeats.companionMamaId;

  @override
  String get dialogueRoomId => FamilyHouseBeats.dialogueRoomId;

  @override
  bool get yieldsToFreeRoam =>
      _s.step == FamilyHouseStep.q15Done && !_s.lapRunning;

  @override
  bool get hasChoiceDock => FamilyHouseStage.hasChoiceDock(_s, roomId);

  @override
  bool get mayTriggerSleep =>
      _s.step == FamilyHouseStep.q15SleepBed || _s.pendingSleepFromDay != null;

  @override
  List<QuestCard> get quests => FamilyHouseBeats.buildQuests(_s);

  @override
  Map<String, NpcStageView> get npcs =>
      FamilyHouseStage.npcsForRoom(_s, roomId, pack);

  @override
  HeldItemView? get heldItem {
    final id = _s.heldItemId;
    if (id == null) return null;
    return HeldItemView(
      id: _s.heldPropId ?? id,
      itemId: id,
      liquidId: _s.heldLiquidId,
      canDrink: _s.heldLiquidId != null && _s.heldCanDrink,
      canConsume: _s.heldCanDrink,
    );
  }

  @override
  Set<String> get playerCosmetics => const {};

  @override
  Map<String, String> get propStates =>
      FamilyHouseStage.propStatesForRoom(_s, roomId);

  @override
  Map<String, List<String>> get surfaceProps =>
      roomId == FamilyHouseBeats.frontRoomId
      ? {
          'porch_chair_mama': [
            if (_s.porchUmbrella == 'on_chair') 'porch_umbrella',
            if (_s.porchChairEmptyGlass == 'on_chair')
              'porch_chair_empty_glass',
          ],
        }
      : const {};

  Set<String> get unlockedRoomIds => FamilyHouseStage.unlockedRooms(_s, roomId);

  @override
  Set<String> get hiddenDoorwayIds =>
      FamilyHouseStage.hiddenDoorways(_s, roomId);

  @override
  Map<String, RoomTarget> get targets =>
      FamilyHouseStage.targetsForRoom(_s, roomId);

  @override
  String? get highlightTargetId =>
      FamilyHouseStage.highlightTargetId(_s, roomId);

  @override
  String? get guidedDoorwayId =>
      FamilyHouseStage.guidedDoorwayId(_s, roomId, pack);

  @override
  RoomNeedCue? get activeNeedCue => FamilyHouseStage.activeNeedCue(_s, roomId);

  @override
  Duration? get checkTimeout => FamilyHouseStage.checkTimeout(_s, roomId);

  @override
  bool get isCheckStepActive => FamilyHouseStage.isCheckStepActive(_s, roomId);

  @override
  HouseDoorMode get doorMode => _s.doorMode;

  @override
  String? get expectedTargetRoomId => _s.doorTargetRoomId;

  @override
  Set<String> get softOutlineTargetIds =>
      FamilyHouseStage.softOutlineTargetIds(_s, roomId);

  @override
  bool get showMicUnavailable => _s.micNotice;

  @override
  bool get routesAllDoors => true;

  @override
  RoomSpeechPromptView? get speechPrompt {
    if (yieldsToFreeRoam) return null;
    return FamilyHouseSpeech.promptFor(_s, roomId, pack);
  }

  /// Dynamically resolved prompt view inside a live turn context.
  RoomSpeechPromptView? promptForContext(RoomCtx c) {
    return FamilyHouseSpeech.promptFor(_s, roomId, pack);
  }

  @override
  bool get suppressIdleBeckonSpeech => !yieldsToFreeRoam;

  @override
  bool get isEveningLight => !yieldsToFreeRoam && _s.eveningLight;

  @override
  bool get isDimmed => false;

  @override
  String? get playerSeatId =>
      (!yieldsToFreeRoam && _s.playerSeatRoomId == roomId)
      ? _s.playerSeatId
      : null;

  @override
  Map<String, String> propStateOverridesForBeat(String? playingLineKey) {
    if (playingLineKey == null) {
      if (roomId == FamilyHouseBeats.frontRoomId &&
          _s.step == FamilyHouseStep.q2CloseDoor &&
          _s.abuelaArrivalPending) {
        return const {
          'walking': 'abuela',
          'from': 'abuela_threshold',
          'to': 'abuela_threshold',
        };
      }
      return const {};
    }
    final base = _stripGenderSuffix(playingLineKey);
    if (roomId == FamilyHouseBeats.patioRoomId &&
        base == FamilyHouseBeats.patioFarewell) {
      return const {
        'walking': 'hermana',
        'from': 'hermana',
        'to': 'patio_exit',
      };
    }
    if (roomId == FamilyHouseBeats.livingRoomId) {
      return switch (base) {
        'q10_2_u2' => const {'receiving': 'papa', 'received': 'item_banana'},
        'q10_4_u2' => const {'receiving': 'papa', 'received': 'item_juice'},
        _ => const {},
      };
    }
    if (roomId != FamilyHouseBeats.frontRoomId) return const {};
    if (_s.step == FamilyHouseStep.q2CloseDoor) {
      if (base == FamilyHouseBeats.porchArrival) {
        return const {
          'walking': 'abuela',
          'arriving': 'abuela',
          'from': 'abuela_threshold',
          'to': 'guest_abuela_spot',
        };
      }
      if (_s.abuelaArrivalPending && base.isEmpty) {
        return const {
          'walking': 'abuela',
          'from': 'abuela_threshold',
          'to': 'abuela_threshold',
        };
      }
    }
    if (base == FamilyHouseBeats.porchFarewell) {
      return const {
        'walking': 'abuela',
        'from': 'guest_abuela_spot',
        'to': 'abuela_threshold',
        'porch_door': 'open',
      };
    }
    final handoff = switch (base) {
      'q03_2_u2' || 'q03_4_u1' => const {
        'receiving': 'abuela',
        'received': 'item_water',
        'porch_table_water': 'hidden',
      },
      'q04_2_u1' || 'q04_2_u2' || 'q14_6_u2' => const {
        'receiving': 'abuela',
        'received': 'item_juice',
        'porch_table_juice': 'hidden',
      },
      'q04_4_u1' || 'q04_4_u2' => const {
        'receiving': 'mama',
        'received': 'item_juice',
        'porch_table_juice': 'hidden',
      },
      'q04_6_u1' => const {
        'receiving': 'mama',
        'received': 'item_water',
        'porch_table_water': 'hidden',
      },
      _ => null,
    };
    if (handoff != null) return handoff;
    if (base == FamilyHouseBeats.abuelaWindowRevealBeatKey ||
        base == FamilyHouseBeats.abuelaWindowGoodbyeBeatKey) {
      return const {'porch_shutters': 'open'};
    }
    return const {};
  }

  @override
  bool forceWindowGuestForBeat(String? playingLineKey) {
    if (roomId != FamilyHouseBeats.frontRoomId || playingLineKey == null) {
      return false;
    }
    final base = _stripGenderSuffix(playingLineKey);
    return base == FamilyHouseBeats.abuelaWindowRevealBeatKey ||
        base == FamilyHouseBeats.abuelaWindowGoodbyeBeatKey ||
        base == FamilyHouseBeats.abuelaDuskGoodbyeBeatKey;
  }

  @override
  void onEnter(RoomCtx c) {
    final unfinished = _restored
        ? _s.queuedExposures
              .where(FamilyHouseBeats.taughtByBeat.containsKey)
              .toSet()
        : const <String>{};
    _s.clearPlayback();
    _s.queuedExposures.addAll(unfinished);
    // 1) Bedtime crash recovery (3-point guard).
    if (_s.pendingSleepFromDay != null) {
      if (c.world.townDay > _s.pendingSleepFromDay!) {
        FamilyHouseQuestsHouseEnd.onSleepLanded(c, _s);
        _syncSave(c);
      } else {
        c.sleepAtHome();
      }
      return;
    }
    if (_s.step == FamilyHouseStep.q15SleepBed &&
        (_s.dimmed || _s.bedroomBed == 'tucked_in')) {
      _s.dimmed = false;
      _s.pendingSleepFromDay = c.world.townDay;
      FamilyHouseQuestHelpers.say(
        c,
        FamilyHouseBeats.bedtimeGoodnightBeatKey,
        FamilyHouseBeats.companionMamaId,
      );
      return;
    }

    // 2) Pending replay / migration redirect guard across cold restarts.
    final pendingReplay = _s.pendingReplayRoomId;
    if (pendingReplay != null) {
      if (roomId == pendingReplay) {
        _s.pendingReplayRoomId = null;
      } else {
        final doorId = FamilyHouseStage.nextDoorwayForRoom(
          roomId,
          pendingReplay,
        );
        if (doorId != null) {
          c.enterDoor(doorId);
          return;
        }
      }
    }
    final pendingMigration = _s.pendingMigrationRoomId;
    if (pendingMigration != null) {
      if (roomId == pendingMigration) {
        _s.pendingMigrationRoomId = null;
      } else {
        final doorId = FamilyHouseStage.nextDoorwayForRoom(
          roomId,
          pendingMigration,
        );
        if (doorId != null) {
          c.enterDoor(doorId);
          return;
        }
      }
    }

    // 3) Free roam after bedtime: do nothing.
    if (yieldsToFreeRoam) return;

    final tracked = _TrackingRoomCtx(c, _s);
    _s.lastEnteredRoomId = roomId;
    if (HouseFloorPlanGraph.isHouseRoom(roomId)) {
      _s.visitedRooms.add(roomId);
    }
    _syncSave(tracked);

    // 4) Q14.9 missing-held recovery if save dropped heldItemId mid-step.
    if (_s.step == FamilyHouseStep.q14CheckToma && _s.heldItemId == null) {
      FamilyHouseQuestHelpers.holdPorchWater(_s, canDrink: true);
    }

    if (_s.quest <= 7 && roomId == FamilyHouseBeats.frontRoomId) {
      FamilyHouseQuestsFront.onEnterFront(tracked, _s, pack);
    } else if (_s.quest >= 8 && _s.quest <= 11) {
      FamilyHouseQuestsHouse.onEnterRoom(tracked, _s, pack, roomId);
    } else if (_s.quest >= 12) {
      FamilyHouseQuestsHouseEnd.onEnterRoom(
        tracked,
        _s,
        pack,
        roomId,
        rng: _rng,
      );
    }
    if (_restored && !tracked.queued && !_s.turnActive) {
      _repeatRequest(tracked);
    }
    _restored = false;
    _syncSave(tracked);
  }

  bool _repeatRequest(RoomCtx c) {
    final line = FamilyHouseBeats.promptLineForStep(_s, roomId);
    if (line == null || !c.hasLine(FamilyHouseStage.lineKey(c, line.lineKey))) {
      return false;
    }
    FamilyHouseQuestHelpers.say(
      c,
      line.lineKey,
      line.speakerId,
      asksForAction: true,
      // A resumed, unfinished teaching prompt still owns its original credit.
      recordOnComplete:
          _restored &&
          _s.queuedExposures.contains(_stripGenderSuffix(line.lineKey)) &&
          FamilyHouseBeats.taughtByBeat.containsKey(
            _stripGenderSuffix(line.lineKey),
          ),
    );
    return true;
  }

  // Help and wrong taps can also return true. Only an action that advances
  // the step proves the learner understood the current teaching line.
  void _finishAction(_TrackingRoomCtx c) {
    if (_s.step != c.initialStep) _creditExposure(c, completed: false);
    _syncSave(c);
  }

  void _creditExposure(RoomCtx c, {required bool completed}) {
    final beat = _s.activeExposure;
    if (beat == null) return;
    _s.activeExposure = null;
    final taught = FamilyHouseBeats.taughtByBeat[beat];
    if (taught != null) c.taught(taught);
    if (!completed) return;
    for (final word in FamilyHouseBeats.exposures[beat] ?? const <String>[]) {
      c.heardInLine(word);
    }
  }

  @override
  bool onTapProp(RoomCtx c, String propId) {
    if (yieldsToFreeRoam ||
        FamilyHouseStage.isNarrationProgressionInFlight(_s)) {
      return false;
    }
    final tracked = _TrackingRoomCtx(c, _s);
    final emptyHand = _s.heldItemId == null;
    final changed = switch (_s.quest) {
      <= 7 =>
        roomId == FamilyHouseBeats.frontRoomId
            ? FamilyHouseQuestsFront.onTapProp(tracked, _s, pack, propId)
            : false,
      <= 11 => FamilyHouseQuestsHouse.onTapProp(tracked, _s, roomId, propId),
      _ => FamilyHouseQuestsHouseEnd.onTapProp(
        tracked,
        _s,
        pack,
        roomId,
        propId,
        rng: _rng,
      ),
    };
    if (changed && emptyHand && _s.heldItemId != null && !tracked.queued) {
      _repeatRequest(tracked);
    }
    if (changed) _finishAction(tracked);
    return changed;
  }

  @override
  bool onTapChair(RoomCtx c, String chairId) => onTapProp(c, chairId);

  @override
  bool onTapNpc(RoomCtx c, String npcId) {
    if (yieldsToFreeRoam ||
        FamilyHouseStage.isNarrationProgressionInFlight(_s)) {
      return false;
    }
    if (_s.turnActive && !_s.turnModelPlaying) {
      if (_s.step == FamilyHouseStep.q0SayMami &&
          npcId == FamilyHouseBeats.companionMamaId &&
          _s.q00MicTutorialStarted) {
        return false;
      }
      final isEligeAbuelaTap =
          npcId == FamilyHouseBeats.guestAbuelaId &&
          (_s.step == FamilyHouseStep.q6JuiceOffer ||
              _s.step == FamilyHouseStep.q9AnotherGuineo);
      if (!isEligeAbuelaTap) {
        if (npcId == FamilyHouseTurnRunner.listenerSpeakerIdForStep(_s.step)) {
          return false;
        }
        return _abortActiveTurn(c);
      }
    }
    final tracked = _TrackingRoomCtx(c, _s);
    final emptyHand = _s.heldItemId == null;
    final changed = switch (_s.quest) {
      <= 7 =>
        roomId == FamilyHouseBeats.frontRoomId
            ? FamilyHouseQuestsFront.onTapNpc(tracked, _s, pack, npcId)
            : false,
      <= 11 => FamilyHouseQuestsHouse.onTapNpc(
        tracked,
        _s,
        pack,
        roomId,
        npcId,
      ),
      _ => FamilyHouseQuestsHouseEnd.onTapNpc(
        tracked,
        _s,
        pack,
        roomId,
        npcId,
        rng: _rng,
      ),
    };
    if (changed && emptyHand && _s.kitchenGuineo == 'held' && !tracked.queued) {
      _repeatRequest(tracked);
    }
    if (changed) _finishAction(tracked);
    return changed;
  }

  @override
  bool onTapDoor(RoomCtx c, String doorwayId) {
    if (yieldsToFreeRoam ||
        !HouseFloorPlanGraph.houseRoomIds.any(
          (dest) =>
              HouseFloorPlanGraph.doorwayBetween(roomId, dest) == doorwayId,
        )) {
      return false;
    }
    final home = FamilyHouseStage.taskRoom(_s);
    if (home != null && home != roomId) {
      if (doorwayId != FamilyHouseStage.nextDoorwayForRoom(roomId, home)) {
        return false;
      }
      c.enterDoor(doorwayId);
      return true;
    }
    if (FamilyHouseStage.isNarrationProgressionInFlight(_s)) return false;
    if (_s.turnActive && !_s.turnModelPlaying) {
      return _abortActiveTurn(c);
    }
    final tracked = _TrackingRoomCtx(c, _s);
    final changed = switch (_s.quest) {
      <= 7 =>
        roomId == FamilyHouseBeats.frontRoomId
            ? FamilyHouseQuestsFront.onTapDoor(tracked, _s, doorwayId)
            : false,
      <= 11 => FamilyHouseQuestsHouse.onTapDoor(
        tracked,
        _s,
        pack,
        roomId,
        doorwayId,
      ),
      _ => FamilyHouseQuestsHouseEnd.onTapDoor(
        tracked,
        _s,
        pack,
        roomId,
        doorwayId,
      ),
    };
    if (changed) _finishAction(tracked);
    return changed;
  }

  @override
  bool onTapSelf(RoomCtx c) => onDrinkHeld(c);

  @override
  bool onDrinkHeld(RoomCtx c) {
    if (yieldsToFreeRoam ||
        _s.heldItemId == null ||
        _s.pendingRequest != null) {
      return false;
    }
    final tracked = _TrackingRoomCtx(c, _s);
    final changed = switch (_s.quest) {
      <= 7 => FamilyHouseQuestsFront.useHeldItem(tracked, _s, pack),
      <= 11 => FamilyHouseQuestsHouse.useHeldItem(tracked, _s, pack),
      _ => FamilyHouseQuestsHouseEnd.useHeldItem(tracked, _s, pack),
    };
    if (changed) _finishAction(tracked);
    return changed;
  }

  @override
  bool onPutDownHeld(RoomCtx c) => false;

  @override
  void onIdle(RoomCtx c) {
    if (yieldsToFreeRoam || _s.turnActive) return;
    if (FamilyHouseTurnRunner.isAutoPlainSlot(_s.step) &&
        !_s.turnModelPlaying) {
      final tracked = _TrackingRoomCtx(c, _s);
      _s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(tracked, _s, pack, _s.step);
      _syncSave(tracked);
      return;
    }
    _repeatRequest(c);
  }

  @override
  void onCheckTimeout(RoomCtx c) {
    if (yieldsToFreeRoam) return;
    final tracked = _TrackingRoomCtx(c, _s);
    // The idle clock only runs once audio settles. Resume mandatory lines
    // after interruption without granting the water or a choice early.
    if (_s.step == FamilyHouseStep.q14CheckVaso &&
        _s.porchChairEmptyGlass == 'on_table') {
      FamilyHouseQuestHelpers.say(tracked, 'q14_8_u2', companionId);
      return;
    }
    if (FamilyHouseStage.awaitingChoiceQuestion(_s)) {
      _repeatRequest(tracked);
      return;
    }
    if (_s.turnActive &&
        _s.turnModelPlaying &&
        _s.pendingMicOpenLineKey != null) {
      _s.turnModelPlaying = false;
      _s.turnAwaitingAutoReply = false;
      _s.pendingMicOpenLineKey = null;
      _syncSave(tracked);
      return;
    }
    if (_s.turnActive && !_s.turnModelPlaying) {
      final keptAlive = FamilyHouseTurnRunner.handleTurnIdleTimeout(
        tracked,
        _s,
        pack,
      );
      if (!keptAlive && _s.step == FamilyHouseStep.q0SayMami) {
        _onPlainFinished(tracked, FamilyHouseStep.q0SayMami);
      }
      _syncSave(tracked);
      return;
    }
    if (!_s.turnActive &&
        !_s.turnModelPlaying &&
        FamilyHouseStage.hasChoiceDock(_s, roomId)) {
      FamilyHouseTurnRunner.handleTurnIdleTimeout(tracked, _s, pack);
      _syncSave(tracked);
      return;
    }
    if (const {
          FamilyHouseStep.q8OpenDoorPapi,
          FamilyHouseStep.q9CheckAbuela,
          FamilyHouseStep.q14CheckCasa,
          FamilyHouseStep.q14CheckSilla,
          FamilyHouseStep.q14CheckVaso,
          FamilyHouseStep.q15CheckAbre,
        }.contains(_s.step) ||
        (_s.step == FamilyHouseStep.q13TakeEat && _s.kitchenGuineo == 'held')) {
      _repeatRequest(c);
      return;
    }
    var changed = switch (_s.quest) {
      <= 7 => FamilyHouseQuestsFront.onCheckTimeout(tracked, _s),
      <= 11 => FamilyHouseQuestsHouse.onCheckTimeout(tracked, _s, roomId),
      _ => FamilyHouseQuestsHouseEnd.onCheckTimeout(tracked, _s, roomId),
    };
    if (!changed &&
        !_s.turnActive &&
        !FamilyHouseStage.isNarrationProgressionInFlight(_s)) {
      changed = _repeatRequest(c);
    }
    if (changed) _syncSave(tracked);
  }

  @override
  ScriptSpeechOutcome onSpeechReply(
    RoomCtx c, {
    required String transcript,
    required bool recognized,
  }) {
    if (yieldsToFreeRoam ||
        _s.turnModelPlaying ||
        (!_s.acceptingChoice && FamilyHouseTurnRunner.isChoice(_s.step))) {
      return ScriptSpeechOutcome.cancelled;
    }
    final tracked = _TrackingRoomCtx(c, _s);
    final handled = FamilyHouseTurnRunner.handleSpeechReply(
      tracked,
      _s,
      pack,
      transcript,
      recognized: recognized,
      onEligePicked: (optionId, {required spokenModelSuppressed}) =>
          _applyEligeOutcome(
            tracked,
            optionId,
            spokenModelSuppressed: spokenModelSuppressed,
          ),
      onPlainFinished: (st) => _onPlainFinished(tracked, st),
    );
    if (handled != ScriptSpeechOutcome.cancelled) _syncSave(tracked);
    return handled;
  }

  @override
  bool onPickChoice(RoomCtx c, String optionId) {
    if (!hasChoiceDock) return false;
    final tracked = _TrackingRoomCtx(c, _s);
    final handled = _applyEligeOutcome(
      tracked,
      optionId,
      spokenModelSuppressed: false,
    );
    if (handled) _syncSave(tracked);
    return handled;
  }

  @override
  bool onWalkAway(RoomCtx c) {
    return _abortActiveTurn(c);
  }

  @override
  void onQuietModeEnabled(RoomCtx c) {
    _abortActiveTurn(c);
  }

  @override
  void onSpeechUnavailable(RoomCtx c) {
    final tutorial = _s.step == FamilyHouseStep.q0SayMami;
    _abortActiveTurn(c);
    if (tutorial) _s.micNotice = true;
  }

  void _presented(String lineKey, String base) {
    if (_s.pendingRequest == lineKey) _s.pendingRequest = null;
    if (FamilyHouseTurnRunner.isQuestion(_s.step, base) &&
        (_s.step != FamilyHouseStep.q6JuiceOffer || _s.q06ChoseYes == null)) {
      _s.acceptingChoice = true;
    }
  }

  @override
  void onBeatStart(RoomCtx c, String lineKey) {
    if (yieldsToFreeRoam) return;
    final base = _stripGenderSuffix(lineKey);
    _s.activeExposure = _s.queuedExposures.remove(base) ? base : null;
    _presented(lineKey, base);
    if (base == 'q10_2_u4') _s.papaAskedForJuice = true;
    FamilyHouseQuestsFront.onBeatStart(c, _s, base);
    FamilyHouseQuestsHouse.onBeatStart(c, _s, base);
    FamilyHouseQuestsHouseEnd.onBeatStart(_s, base);
  }

  @override
  void onBeatsInterrupted(Set<String> lineKeys) {
    if (lineKeys.contains(_s.pendingRequest)) _s.pendingRequest = null;
    if (lineKeys.contains('q15_1_u2')) _s.waitingForOpenPraise = false;
    for (final key in lineKeys) {
      final base = _stripGenderSuffix(key);
      _s.queuedExposures.remove(base);
      if (_s.activeExposure == base) _s.activeExposure = null;
      if (FamilyHouseTurnRunner.isQuestion(_s.step, base)) {
        _s.turnModelPlaying = false;
      }
    }
    if (_s.step == FamilyHouseStep.q6JuiceOffer &&
        _s.q06ChoseYes == false &&
        lineKeys.contains('q06_4_u7')) {
      _s.q06DeclineWalkPending = true;
    }
  }

  @override
  void onBeatComplete(RoomCtx c, String lineKey, {bool recordWrites = true}) {
    if (yieldsToFreeRoam) return;
    final tracked = _TrackingRoomCtx(c, _s);
    final base = _stripGenderSuffix(lineKey);
    if (recordWrites && _s.activeExposure == base) {
      _creditExposure(c, completed: true);
    }
    if (const {'q11_4_u2', 'q14_2_u1', 'q15_2_u2'}.contains(base)) {
      _s.playerSeatId = null;
      _s.playerSeatRoomId = null;
    }
    _presented(lineKey, base);
    FamilyHouseTurnRunner.handleModelBeatCompleted(
      tracked,
      _s,
      pack,
      lineKey,
      recordWrites: recordWrites,
      onPlainFinished: (st) => _onPlainFinished(tracked, st),
    );
    var progressed = FamilyHouseQuestsFront.onBeatComplete(
      tracked,
      _s,
      pack,
      base,
    );
    progressed =
        FamilyHouseQuestsHouse.onBeatComplete(tracked, _s, base) || progressed;
    progressed =
        FamilyHouseQuestsHouseEnd.onBeatComplete(tracked, _s, base) ||
        progressed;
    if (progressed || recordWrites) _syncSave(tracked);
  }

  @override
  bool onTapQuestCard(RoomCtx c, String questId) {
    if (questId != FamilyHouseBeats.replayQuestId || !yieldsToFreeRoam) {
      return false;
    }
    final nextPlan = FamilyHouseTurns.planLap(
      pack: pack,
      openForSpeaking: c.openForSpeaking,
      mouthAttempts: c.mouthAttempts,
      mouthCorrect: c.mouthCorrect,
      roundServed: _s.roundServed,
    );
    final next = FamilyHouseState.forReplayLap(_s, nextLapPlan: nextPlan);
    next.q01HouseOutlineActive = true;
    if (roomId == FamilyHouseBeats.frontRoomId) {
      next.pendingReplayRoomId = null;
    }
    _s.copyFrom(next);
    c.houseSave.setQuestNumber(1);
    c.houseSave.clearHeld();
    c.resetReportedQuests();
    return true;
  }

  @override
  void onSleepWriteFailed(RoomCtx c) {
    if (_s.step != FamilyHouseStep.q15SleepBed) return;
    _s.pendingSleepFromDay = null;
    _s.bedroomBed = 'made';
    _s.playerSeatId = null;
    _s.playerSeatRoomId = null;
    _s.dimmed = false;
    _repeatRequest(c);
  }

  @override
  bool onSleepLanded(RoomCtx c) {
    final tracked = _TrackingRoomCtx(c, _s);
    final landed = FamilyHouseQuestsHouseEnd.onSleepLanded(tracked, _s);
    if (landed) _syncSave(tracked);
    return landed;
  }

  @override
  Map<String, Object?> save() => _s.toJson();

  @override
  void restore(Map<String, Object?> data) {
    _restored = true;
    _s.restoreFrom(data);
  }

  bool _abortActiveTurn(RoomCtx c) {
    if (!_s.turnActive) return false;
    final tracked = _TrackingRoomCtx(c, _s);
    final aborted = FamilyHouseTurnRunner.abortLiveTurn(
      tracked,
      _s,
      pack,
      onPlainFinished: (st) => _onPlainFinished(tracked, st),
    );
    if (aborted) _syncSave(tracked);
    return aborted;
  }

  bool _applyEligeOutcome(
    RoomCtx c,
    String optionId, {
    required bool spokenModelSuppressed,
  }) {
    if (!hasChoiceDock || (optionId != 'yes' && optionId != 'no')) return false;
    _s.acceptingChoice = false;
    final step = _s.step;
    final applied = switch (step) {
      FamilyHouseStep.q6JuiceOffer => FamilyHouseQuestsFront.applyQ06Choice(
        c,
        _s,
        optionId,
        spokenModelSuppressed: spokenModelSuppressed,
      ),
      FamilyHouseStep.q9HungryChoice ||
      FamilyHouseStep.q9AnotherGuineo => FamilyHouseQuestsHouse.applyQ09Choice(
        c,
        _s,
        optionId,
        spokenModelSuppressed: spokenModelSuppressed,
      ),
      FamilyHouseStep.q12WantPlay => FamilyHouseQuestsHouseEnd.applyQ12Choice(
        c,
        _s,
        optionId,
        spokenModelSuppressed: spokenModelSuppressed,
        rng: _rng,
      ),
      _ => false,
    };
    if (applied && !spokenModelSuppressed) {
      FamilyHouseTurnRunner.recordEligeOptionUsed(pack, _s, step, optionId);
    }
    return applied;
  }

  void _onPlainFinished(RoomCtx c, FamilyHouseStep step) {
    if (step == FamilyHouseStep.q0SayMami) {
      FamilyHouseQuestsFront.finishQ00ToQ01(c, _s);
    } else if (step == FamilyHouseStep.q5WaterSmall) {
      FamilyHouseQuestsFront.enterQ06NeedThirst(c, _s);
    }
  }

  void _syncSave(RoomCtx c) {
    c.houseSave.setQuestNumber(_s.quest);
    if (_s.heldItemId == null) {
      c.houseSave.clearHeld();
    } else {
      c.houseSave.setHeld(
        itemId: _s.heldItemId!,
        propId: _s.heldPropId ?? _s.heldItemId!,
        liquidId: _s.heldLiquidId,
        canDrink: _s.heldCanDrink,
      );
    }
  }

  static String _stripGenderSuffix(String key) {
    if (key.endsWith('_boy')) return key.substring(0, key.length - 4);
    if (key.endsWith('_girl')) return key.substring(0, key.length - 5);
    return key;
  }
}

final class _DartRng implements Rng {
  final math.Random _random = math.Random();

  @override
  double next() => _random.nextDouble();
}

final class _TrackingRoomCtx implements RoomCtx {
  _TrackingRoomCtx(this._inner, this._state) : initialStep = _state.step;

  final RoomCtx _inner;
  final FamilyHouseState _state;
  final FamilyHouseStep initialStep;
  bool queued = false;

  @override
  void say(
    String lineKey, {
    String? speakerId,
    bool asksForAction = false,
    bool recordOnComplete = true,
  }) {
    queued = true;
    final base = FamilyHouseScript._stripGenderSuffix(lineKey);
    if (recordOnComplete &&
        (FamilyHouseBeats.exposures.containsKey(base) ||
            FamilyHouseBeats.taughtByBeat.containsKey(base))) {
      _state.queuedExposures.add(base);
    }
    if (asksForAction &&
        recordOnComplete &&
        _inner.hasLine(lineKey) &&
        const {
          'q03_1_u2',
          'q03_3_u1',
          'q04_1_u2',
          'q04_2_u3',
          'q04_5_u1',
          'q05_1_u1',
          'q05_2_u1',
          'q05_3_u1',
          'q05_4_u1',
          'q08_4_u1',
          'q08_5_u1',
          'q10_3_u1',
          'q11_1_u1',
          'q12_1_u1',
          'q14_3_u1',
          'q15_1_u1',
          'q15_3_u1',
        }.contains(lineKey)) {
      _state.pendingRequest = lineKey;
    }
    _state.lastPromptLineKey = lineKey;
    _state.lastPromptSpeakerId = speakerId;
    _inner.say(
      lineKey,
      speakerId: speakerId,
      asksForAction: asksForAction,
      recordOnComplete: recordOnComplete,
    );
  }

  @override
  bool hasLine(String lineKey) => _inner.hasLine(lineKey);

  @override
  void done(String questId) => _inner.done(questId);

  @override
  void enterDoor(String doorwayId) => _inner.enterDoor(doorwayId);

  @override
  Future<bool?> ask(String promptKey) => _inner.ask(promptKey);

  @override
  WordPhase wordPhase(String itemId) => _inner.wordPhase(itemId);

  @override
  void taught(String itemId) => _inner.taught(itemId);

  @override
  void metContext(String itemId, {bool hear = true}) =>
      _inner.metContext(itemId, hear: hear);

  @override
  void heardInLine(String itemId) => _inner.heardInLine(itemId);

  @override
  void sleepAtHome() => _inner.sleepAtHome();

  @override
  void checked(String itemId, {required bool passed, bool spoken = false}) =>
      _inner.checked(itemId, passed: passed, spoken: spoken);

  @override
  void cancelCheckForQuest(String itemId) => _inner.cancelCheckForQuest(itemId);

  @override
  bool openForSpeaking(String itemId) => _inner.openForSpeaking(itemId);

  @override
  int mouthAttempts(String itemId) => _inner.mouthAttempts(itemId);

  @override
  int mouthCorrect(String itemId) => _inner.mouthCorrect(itemId);

  @override
  bool get speaksInStories => _inner.speaksInStories;

  @override
  bool get isQuietMode => _inner.isQuietMode;

  @override
  bool get isSpeechAvailable => _inner.isSpeechAvailable;

  @override
  void gradeMouth(String itemId, {required bool ok}) =>
      _inner.gradeMouth(itemId, ok: ok);

  @override
  void sayUnrecognized(String speakerId) => _inner.sayUnrecognized(speakerId);

  @override
  void playNeutralTone() => _inner.playNeutralTone();

  @override
  void playRightTone() => _inner.playRightTone();

  @override
  void resetReportedQuests() => _inner.resetReportedQuests();

  @override
  HouseLoopSave get houseSave => _inner.houseSave;

  @override
  CharacterSex get learnerSex => _inner.learnerSex;

  @override
  RoomWorld get world => _inner.world;
}
