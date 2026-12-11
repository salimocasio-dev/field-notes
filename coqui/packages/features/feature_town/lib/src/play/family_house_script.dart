import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_quests_house.dart';
import 'package:feature_town/src/play/family_house_quests_house_end.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Unified 16-quest V3 house loop script running across all 6 `family_house_*`
/// rooms.
class FamilyHouseScript extends RoomScript {
  FamilyHouseScript({required this.roomId, required this.pack});

  /// Whether [pack] carries the `house_v3` dialogue rule pool.
  static bool hasHouseV3Rules(TownPack pack) {
    for (final rule in pack.dialogueRules) {
      if (rule.criteria['quest'] == FamilyHouseBeats.questGroupKey) {
        return true;
      }
    }
    return false;
  }

  /// Returns a [FamilyHouseScript] for any of the 6 `family_house_*` rooms
  /// when [isA1KidMode] is true and [pack] carries `house_v3` rules.
  static FamilyHouseScript? forRoom(
    String roomId,
    TownPack pack, {
    required bool isA1KidMode,
  }) {
    if (!isA1KidMode) return null;
    if (!HouseFloorPlanGraph.isHouseRoom(roomId)) return null;
    if (!hasHouseV3Rules(pack)) return null;
    return FamilyHouseScript(roomId: roomId, pack: pack);
  }

  @override
  final String roomId;

  final TownPack pack;
  final FamilyHouseState _s = FamilyHouseState();
  WordPhase Function(String itemId)? _phaseLookup;

  @override
  String get companionId => FamilyHouseBeats.companionMamaId;

  @override
  String? get dialogueRoomId => FamilyHouseBeats.dialogueRoomId;

  @override
  List<QuestCard> get quests => FamilyHouseBeats.buildQuests(
    quest: _s.quest,
    stepIndex: FamilyHouseBeats.stepsDoneFor(
      quest: _s.quest,
      step: _s.step.name,
    ),
    completedQuests: _s.completedQuests,
  );

  @override
  Map<String, NpcStageView> get npcs =>
      FamilyHouseStage.npcsForRoom(_s, roomId, pack);

  @override
  HeldItemView? get heldItem => _s.heldItemId == null
      ? null
      : HeldItemView(
          id: _s.heldPropId ?? _s.heldItemId!,
          itemId: _s.heldItemId!,
          liquidId: _s.heldLiquidId,
          canDrink:
              _s.heldCanDrink && _s.step == FamilyHouseStep.q6NeedThirstWater,
        );

  @override
  Set<String> get playerCosmetics => const {};

  @override
  Map<String, String> get propStates =>
      FamilyHouseStage.propStatesForRoom(_s, roomId);

  @override
  Set<String> get hiddenDoorwayIds =>
      FamilyHouseStage.hiddenDoorways(_s, roomId);

  @override
  Map<String, RoomTarget> get targets =>
      FamilyHouseStage.targetsForRoom(roomId);

  @override
  String? get highlightTargetId =>
      FamilyHouseStage.highlightTargetId(_s, roomId);

  @override
  String? get guidedDoorwayId =>
      FamilyHouseStage.guidedDoorwayId(_s, roomId, pack);

  @override
  RoomNeedCue? get activeNeedCue => FamilyHouseStage.activeNeedCue(_s, roomId);

  @override
  Duration? get checkTimeout =>
      FamilyHouseStage.checkTimeout(_s, roomId, phaseLookup: _phaseLookup);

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
  String? get playerSeatId =>
      _s.playerSeatRoomId == roomId ? _s.playerSeatId : null;

  @override
  bool get isEveningLight => _s.eveningLight;

  @override
  bool get isDimmed => _s.dimmed;

  @override
  RoomSpeechPromptView? get speechPrompt => FamilyHouseSpeech.promptFor(
    _s,
    roomId,
    _phaseLookup ?? (_) => WordPhase.fresh,
  );

  void _syncSave(RoomCtx c) {
    _phaseLookup = c.wordPhase;
    _s.pointedTargetId = null;
    if (_s.quest > c.houseSave.questNumber) {
      c.houseSave.setQuestNumber(_s.quest);
    }
  }

  ({String lineKey, String speakerId})? _activePromptLine() {
    final isSilentUnhelpedNeed =
        !_s.helpShown &&
        (_s.step == FamilyHouseStep.q6NeedThirstWater ||
            _s.step == FamilyHouseStep.q11NeedMessy ||
            _s.step == FamilyHouseStep.q14NeedTired ||
            _s.step == FamilyHouseStep.q14NeedThirstJuice ||
            (_s.step == FamilyHouseStep.q15NeedMessySelf && !_s.doorWasHelped));
    if (isSilentUnhelpedNeed) return null;
    final storedKey = _s.lastPromptLineKey;
    final stepFallback = FamilyHouseBeats.promptLineForStep(_s, roomId);
    if (storedKey != null && storedKey.isNotEmpty && stepFallback != null) {
      return (
        lineKey: storedKey,
        speakerId: _s.lastPromptSpeakerId ?? stepFallback.speakerId,
      );
    }
    return stepFallback;
  }

  @override
  void onEnter(RoomCtx c) {
    final tracked = _TrackingRoomCtx(c, _s);
    _phaseLookup = tracked.wordPhase;
    if (tracked.houseSave.scriptState.isNotEmpty) {
      _s.restoreFrom(tracked.houseSave.scriptState);
    }
    final prevRoom = _s.lastEnteredRoomId;
    final isReloadRestore =
        tracked.houseSave.scriptState.isNotEmpty &&
        (prevRoom == null || prevRoom == roomId);
    if (prevRoom != null && prevRoom != roomId) {
      _s.lastPromptLineKey = null;
      _s.lastPromptSpeakerId = null;
    }
    if (_s.quest == 14 && _s.q14ChairHelped) {
      tracked.cancelCheckForQuest('item_chair');
      tracked.cancelCheckForQuest('verb_sit_down');
    }
    if (_s.quest == 12) {
      if (_s.q12SiMissed) tracked.cancelCheckForQuest('adv_no');
      if (_s.q12FirstBallMissed) {
        tracked.cancelCheckForQuest(
          _s.q12SwapSmallFirst ? 'adj_big' : 'adj_small',
        );
      }
    }
    FamilyHouseQuestsHouseEnd.prepareRoomEntry(tracked, _s, roomId);
    if (roomId == FamilyHouseBeats.frontRoomId && _s.quest == 0) {
      FamilyHouseQuestsFront.onEnterFront(tracked, _s);
    } else if (_s.quest >= 12) {
      FamilyHouseQuestsHouseEnd.onEnterRoom(tracked, _s, roomId);
    } else if (_s.quest >= 8) {
      FamilyHouseQuestsHouse.onEnterRoom(tracked, _s, roomId);
    }
    if (isReloadRestore && !tracked.saidAny) {
      final prompt = _activePromptLine();
      if (prompt != null) {
        tracked.say(
          prompt.lineKey,
          speakerId: prompt.speakerId,
          asksForAction: true,
        );
      }
    }
    _syncSave(tracked);
  }

  @override
  bool onTapProp(RoomCtx c, String propId) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onTapProp(tracked, _s, propId);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapProp(tracked, _s, roomId, propId);
    }
    return FamilyHouseQuestsHouseEnd.onTapProp(tracked, _s, roomId, propId);
  }

  @override
  bool onTapChair(RoomCtx c, String chairId) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.quest <= 7) return false;
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapChair(tracked, _s, roomId, chairId);
    }
    return FamilyHouseQuestsHouseEnd.onTapChair(tracked, _s, roomId, chairId);
  }

  @override
  bool onTapNpc(RoomCtx c, String npcId) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    final bool handled;
    if (_s.quest <= 7) {
      handled = FamilyHouseQuestsFront.onTapNpc(tracked, _s, npcId);
    } else if (_s.quest <= 11) {
      handled = FamilyHouseQuestsHouse.onTapNpc(tracked, _s, npcId);
    } else {
      handled = FamilyHouseQuestsHouseEnd.onTapNpc(tracked, _s, npcId);
    }
    if (!handled &&
        !tracked.saidAny &&
        npcId == FamilyHouseBeats.companionMamaId) {
      final prompt = _activePromptLine();
      if (prompt != null) {
        tracked.say(
          prompt.lineKey,
          speakerId: prompt.speakerId,
          asksForAction: true,
        );
      }
    }
    return handled;
  }

  @override
  bool onTapDoor(RoomCtx c, String doorwayId) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.quest <= 7) {
      if (roomId != FamilyHouseBeats.frontRoomId) return false;
      return FamilyHouseQuestsFront.onTapDoor(tracked, _s, doorwayId);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapDoor(tracked, _s, roomId, doorwayId);
    }
    return FamilyHouseQuestsHouseEnd.onTapDoor(tracked, _s, roomId, doorwayId);
  }

  @override
  bool onTapSelf(RoomCtx c) => onDrinkHeld(c);

  @override
  bool onDrinkHeld(RoomCtx c) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onDrinkOrTapSelf(tracked, _s);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onDrinkOrTapSelf(tracked, _s);
    }
    return FamilyHouseQuestsHouseEnd.onDrinkOrTapSelf(tracked, _s);
  }

  @override
  bool onPutDownHeld(RoomCtx c) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.step == FamilyHouseStep.q7PutGlass &&
        _s.heldItemId == 'item_drinking_glass') {
      return FamilyHouseQuestsFront.onTapProp(tracked, _s, 'porch_side_table');
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onPutDownHeld(tracked, _s, roomId);
    }
    return FamilyHouseQuestsHouseEnd.onPutDownHeld(tracked, _s, roomId);
  }

  @override
  void onIdle(RoomCtx c) {
    _phaseLookup = c.wordPhase;
  }

  @override
  void onCheckTimeout(RoomCtx c) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.quest <= 7) {
      FamilyHouseQuestsFront.onCheckTimeout(tracked, _s, roomId);
    } else if (_s.quest <= 11) {
      FamilyHouseQuestsHouse.onCheckTimeout(tracked, _s, roomId);
    } else {
      FamilyHouseQuestsHouseEnd.onCheckTimeout(tracked, _s, roomId);
    }
  }

  @override
  void onWrongRoomEntered(RoomCtx c, String enteredRoomId) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    FamilyHouseQuestsHouseEnd.onWrongRoomEntered(tracked, _s, enteredRoomId);
  }

  @override
  bool onSpeechReply(
    RoomCtx c, {
    required String transcript,
    required bool recognized,
  }) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onSpeech(
        tracked,
        _s,
        transcript: transcript,
        recognized: recognized,
        spokenByMic: true,
      );
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onSpeech(
        tracked,
        _s,
        transcript: transcript,
        recognized: recognized,
        spokenByMic: true,
      );
    }
    return FamilyHouseQuestsHouseEnd.onSpeech(
      tracked,
      _s,
      transcript: transcript,
      recognized: recognized,
      spokenByMic: true,
    );
  }

  @override
  void onSpeechUnavailable(RoomCtx c) {
    _syncSave(c);
    if (speechPrompt != null) {
      _s.bubblesForced = true;
    }
  }

  @override
  bool get suppressIdleBeckonSpeech => true;

  @override
  Map<String, String> propStateOverridesForBeat(String? playingLineKey) =>
      playingLineKey == FamilyHouseBeats.abuelaWindowRevealBeatKey
      ? const {FamilyHouseBeats.shutterPropId: 'open'}
      : const {};

  @override
  bool forceWindowGuestForBeat(String? playingLineKey) =>
      playingLineKey == FamilyHouseBeats.abuelaWindowRevealBeatKey;

  @override
  bool onQuietBubblePick(RoomCtx c, String optionId) {
    final tracked = _TrackingRoomCtx(c, _s);
    _syncSave(tracked);
    final prompt = speechPrompt;
    if (prompt == null) return false;
    RoomSpeechBubbleOption? chosen;
    for (final opt in prompt.bubbleChoices) {
      if (opt.id == optionId) {
        chosen = opt;
        break;
      }
    }
    if (chosen == null) return false;
    final String syntheticTranscript;
    if (chosen.npcId != null) {
      syntheticTranscript =
          pack.npcs[chosen.npcId!]?.name.split(' (').first.trim() ?? '';
    } else {
      syntheticTranscript = pack.items[chosen.itemId]?.lemma ?? '';
    }
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onSpeech(
        tracked,
        _s,
        transcript: syntheticTranscript,
        recognized: true,
        spokenByMic: false,
      );
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onSpeech(
        tracked,
        _s,
        transcript: syntheticTranscript,
        recognized: true,
        spokenByMic: false,
      );
    }
    return FamilyHouseQuestsHouseEnd.onSpeech(
      tracked,
      _s,
      transcript: syntheticTranscript,
      recognized: true,
      spokenByMic: false,
    );
  }

  @override
  bool onPointAt(RoomCtx c, String itemId) {
    _phaseLookup = c.wordPhase;
    if (isCheckStepActive && !_s.helpShown) return false;
    final targetId = switch (itemId) {
      'item_door' => 'ta_fh_front_door',
      'item_window' => 'ta_fh_front_window',
      'item_water' => 'ta_fh_front_water',
      'item_juice' => 'ta_fh_front_juice',
      'item_house' => 'ta_fh_front_house',
      'item_chair' =>
        roomId == FamilyHouseBeats.livingRoomId
            ? 'ta_fh_living_chair'
            : 'ta_fh_front_chair',
      _ => null,
    };
    if (targetId == null) return false;
    _s.pointedTargetId = targetId;
    return true;
  }

  @override
  Map<String, Object?> save() => _s.toJson();

  @override
  void restore(Map<String, Object?> data) => _s.restoreFrom(data);
}

final class _TrackingRoomCtx implements RoomCtx {
  _TrackingRoomCtx(this._inner, this._state);

  final RoomCtx _inner;
  final FamilyHouseState _state;
  bool saidAny = false;

  @override
  void say(String lineKey, {String? speakerId, bool asksForAction = false}) {
    saidAny = true;
    if (asksForAction && _inner.hasLine(lineKey) && !lineKey.contains('_if_')) {
      _state.lastPromptLineKey = lineKey;
      _state.lastPromptSpeakerId = speakerId;
    }
    _inner.say(lineKey, speakerId: speakerId, asksForAction: asksForAction);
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
  HouseLoopSave get houseSave => _inner.houseSave;
  @override
  CharacterSex get learnerSex => _inner.learnerSex;
  @override
  RoomWorld get world => _inner.world;
}
