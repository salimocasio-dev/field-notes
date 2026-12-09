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
          canDrink: _s.heldCanDrink,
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

  @override
  void onEnter(RoomCtx c) {
    _phaseLookup = c.wordPhase;
    if (c.houseSave.scriptState.isNotEmpty) {
      _s.restoreFrom(c.houseSave.scriptState);
    }
    if (_s.quest == 14 && _s.q14ChairHelped) {
      c.cancelCheckForQuest('item_chair');
      c.cancelCheckForQuest('verb_sit_down');
    }
    if (_s.quest == 12) {
      if (_s.q12SiMissed) c.cancelCheckForQuest('adv_no');
      if (_s.q12FirstBallMissed) {
        c.cancelCheckForQuest(_s.q12SwapSmallFirst ? 'adj_big' : 'adj_small');
      }
    }
    FamilyHouseQuestsHouseEnd.prepareRoomEntry(c, _s, roomId);
    if (roomId == FamilyHouseBeats.frontRoomId && _s.quest == 0) {
      FamilyHouseQuestsFront.onEnterFront(c, _s);
    } else if (_s.quest >= 12) {
      FamilyHouseQuestsHouseEnd.onEnterRoom(c, _s, roomId);
    } else if (_s.quest >= 8) {
      FamilyHouseQuestsHouse.onEnterRoom(c, _s, roomId);
    }
    _syncSave(c);
  }

  @override
  bool onTapProp(RoomCtx c, String propId) {
    _syncSave(c);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onTapProp(c, _s, propId);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapProp(c, _s, roomId, propId);
    }
    return FamilyHouseQuestsHouseEnd.onTapProp(c, _s, roomId, propId);
  }

  @override
  bool onTapChair(RoomCtx c, String chairId) {
    _syncSave(c);
    if (_s.quest <= 7) return false;
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapChair(c, _s, roomId, chairId);
    }
    return FamilyHouseQuestsHouseEnd.onTapChair(c, _s, roomId, chairId);
  }

  @override
  bool onTapNpc(RoomCtx c, String npcId) {
    _syncSave(c);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onTapNpc(c, _s, npcId);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapNpc(c, _s, npcId);
    }
    return FamilyHouseQuestsHouseEnd.onTapNpc(c, _s, npcId);
  }

  @override
  bool onTapDoor(RoomCtx c, String doorwayId) {
    _syncSave(c);
    if (_s.quest <= 7) {
      if (roomId != FamilyHouseBeats.frontRoomId) return false;
      return FamilyHouseQuestsFront.onTapDoor(c, _s, doorwayId);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onTapDoor(c, _s, roomId, doorwayId);
    }
    return FamilyHouseQuestsHouseEnd.onTapDoor(c, _s, roomId, doorwayId);
  }

  @override
  bool onTapSelf(RoomCtx c) => onDrinkHeld(c);

  @override
  bool onDrinkHeld(RoomCtx c) {
    _syncSave(c);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onDrinkOrTapSelf(c, _s);
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onDrinkOrTapSelf(c, _s);
    }
    return FamilyHouseQuestsHouseEnd.onDrinkOrTapSelf(c, _s);
  }

  @override
  bool onPutDownHeld(RoomCtx c) {
    _syncSave(c);
    if (_s.step == FamilyHouseStep.q7PutGlass &&
        _s.heldItemId == 'item_drinking_glass') {
      return FamilyHouseQuestsFront.onTapProp(c, _s, 'porch_side_table');
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onPutDownHeld(c, _s, roomId);
    }
    return FamilyHouseQuestsHouseEnd.onPutDownHeld(c, _s, roomId);
  }

  @override
  void onIdle(RoomCtx c) {
    _phaseLookup = c.wordPhase;
  }

  @override
  void onCheckTimeout(RoomCtx c) {
    _syncSave(c);
    if (_s.quest <= 7) {
      FamilyHouseQuestsFront.onCheckTimeout(c, _s);
    } else if (_s.quest <= 11) {
      FamilyHouseQuestsHouse.onCheckTimeout(c, _s, roomId);
    } else {
      FamilyHouseQuestsHouseEnd.onCheckTimeout(c, _s, roomId);
    }
  }

  @override
  void onWrongRoomEntered(RoomCtx c, String enteredRoomId) {
    _syncSave(c);
    FamilyHouseQuestsHouseEnd.onWrongRoomEntered(c, _s, enteredRoomId);
  }

  @override
  bool onSpeechReply(
    RoomCtx c, {
    required String transcript,
    required bool recognized,
  }) {
    _syncSave(c);
    if (_s.quest <= 7) {
      return FamilyHouseQuestsFront.onSpeech(
        c,
        _s,
        transcript: transcript,
        recognized: recognized,
        spokenByMic: true,
      );
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onSpeech(
        c,
        _s,
        transcript: transcript,
        recognized: recognized,
        spokenByMic: true,
      );
    }
    return FamilyHouseQuestsHouseEnd.onSpeech(
      c,
      _s,
      transcript: transcript,
      recognized: recognized,
      spokenByMic: true,
    );
  }

  @override
  bool onQuietBubblePick(RoomCtx c, String optionId) {
    _syncSave(c);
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
        c,
        _s,
        transcript: syntheticTranscript,
        recognized: true,
        spokenByMic: false,
      );
    }
    if (_s.quest <= 11) {
      return FamilyHouseQuestsHouse.onSpeech(
        c,
        _s,
        transcript: syntheticTranscript,
        recognized: true,
        spokenByMic: false,
      );
    }
    return FamilyHouseQuestsHouseEnd.onSpeech(
      c,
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
