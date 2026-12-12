import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turn_runner.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';

/// Quest handlers for Q08–Q11 (`family_house_front` -> `living` -> `kitchen`).
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
abstract final class FamilyHouseQuestsHouse {
  static const _mama = FamilyHouseBeats.companionMamaId;
  static const _papa = FamilyHouseBeats.guestPapaId;
  static const _abuela = FamilyHouseBeats.guestAbuelaId;

  /// Called when entering a room during Q08–Q11.
  static void onEnterRoom(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId,
  ) {
    if (s.step == FamilyHouseStep.q8EnterLiving &&
        roomId == FamilyHouseBeats.livingRoomId) {
      c.houseSave.markNeedProven(HouseNeedFlag.hungry);
      FamilyHouseQuestHelpers.completeQuest(c, s, 8);
      s.porchDoor = 'closed';
      s.abuelaAt = 'kitchen';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9EnterKitchen);
      FamilyHouseQuestHelpers.say(c, 'q09_1_u1', _mama, asksForAction: true);
      return;
    }

    if (s.step == FamilyHouseStep.q9EnterKitchen &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      s.abuelaAt = 'kitchen';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9CheckAbuela);
      FamilyHouseQuestHelpers.say(c, 'q09_2_u1', _mama, asksForAction: true);
      return;
    }

    if (s.step == FamilyHouseStep.q9HungryChoice &&
        roomId == FamilyHouseBeats.kitchenRoomId &&
        !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startEligeSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q9HungryChoice,
        promptBeatKey: 'q09_3_u1',
      );
      return;
    }

    if (s.step == FamilyHouseStep.q9AnotherGuineo &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      s.abuelaHeldItemId ??= 'item_banana';
      if (!s.introSpokenForStep) {
        s.introSpokenForStep = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q09_6_u1',
          _abuela,
          asksForAction: true,
        );
      }
      return;
    }

    if (s.step == FamilyHouseStep.q10GivePapaGuineo &&
        roomId == FamilyHouseBeats.livingRoomId &&
        s.kitchenGuineo == 'given' &&
        !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q10GivePapaGuineo,
        playLeadIn: false,
      );
      return;
    }

    if (s.step == FamilyHouseStep.q10GoFrontJuice &&
        roomId == FamilyHouseBeats.frontRoomId &&
        s.heldItemId != 'item_juice') {
      s.porchTableJuice = 'shown';
    }
  }

  /// Handles prop taps during Q08–Q11.
  static bool onTapProp(
    RoomCtx c,
    FamilyHouseState s,
    String roomId,
    String propId,
  ) {
    switch (s.step) {
      case FamilyHouseStep.q8TapHouse:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            propId == 'ta_fh_front_house') {
          c.taught('item_house');
          c.heardInLine('adv_yes');
          FamilyHouseQuestHelpers.say(c, 'q08_1_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8CheckPuerta);
          FamilyHouseQuestHelpers.say(
            c,
            'q08_2_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q8CheckPuerta:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            propId == FamilyHouseBeats.shutterPropId) {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q08_2_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q8OpenDoorPapi:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            propId == FamilyHouseBeats.shutterPropId) {
          if (s.porchShutters == 'closed') {
            FamilyHouseQuestHelpers.say(
              c,
              'q08_4_u1',
              _mama,
              asksForAction: true,
              recordOnComplete: false,
            );
            return true;
          }
          s.porchShutters = 'closed';
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q08_4_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q9TakeGuineo:
        if (roomId == FamilyHouseBeats.kitchenRoomId &&
            propId == 'kitchen_guineo') {
          return _pickupOfferedGuineo(c, s);
        }
        return false;
      case FamilyHouseStep.q9AnotherGuineo:
        if (roomId == FamilyHouseBeats.kitchenRoomId &&
            propId == 'kitchen_guineo' &&
            s.acceptingChoice) {
          return applyQ09Choice(c, s, 'yes', spokenModelSuppressed: false);
        }
        return false;
      case FamilyHouseStep.q10PickGuineo:
        if (roomId == FamilyHouseBeats.kitchenRoomId &&
            propId == 'kitchen_guineo' &&
            s.heldItemId == null) {
          if (s.guineoBunch > 0) s.guineoBunch -= 1;
          s.kitchenGuineo = 'held';
          s.heldItemId = 'item_banana';
          s.heldPropId = 'item_banana';
          s.heldCanDrink = false;
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q10GivePapaGuineo,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q10GoFrontJuice:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_table_juice') {
            c.checked('item_juice', passed: !s.helpShown);
            FamilyHouseQuestHelpers.holdPorchJuice(s, canDrink: false);
            FamilyHouseQuestHelpers.advanceStep(
              s,
              FamilyHouseStep.q10GivePapaJuice,
            );
            return true;
          }
          if (propId == 'porch_table_water') {
            return FamilyHouseQuestHelpers.sayHelp(c, s, 'q10_3_h1', _mama);
          }
        }
        return false;
      case FamilyHouseStep.q11NeedMessy:
        if (roomId != FamilyHouseBeats.livingRoomId) return false;
        if (propId == 'living_empty_glass' && s.heldItemId == null) {
          s.livingEmptyGlass = 'held';
          s.heldItemId = 'item_drinking_glass';
          s.heldPropId = 'item_drinking_glass';
          s.heldCanDrink = false;
          return true;
        }
        if (propId == 'living_table' && s.heldItemId == 'item_drinking_glass') {
          c.houseSave.markNeedProven(HouseNeedFlag.messyThing);
          FamilyHouseQuestHelpers.clearHeld(s);
          s.livingEmptyGlass = 'on_table';
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q11_1_u2', _papa);
          s.papaLivingSpot = 'papa_sofa_spot';
          s.papaLivingSeatId = null;
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q11SitKidChair,
          );
          FamilyHouseQuestHelpers.say(
            c,
            'q11_2_u1',
            _papa,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q11SitKidChair:
        if (roomId == FamilyHouseBeats.livingRoomId &&
            propId == 'living_chair') {
          c.houseSave.markNeedProven(HouseNeedFlag.tired);
          s.playerSeatId = 'living_chair_seat';
          s.playerSeatRoomId = FamilyHouseBeats.livingRoomId;
          c.taught('item_chair');
          FamilyHouseQuestHelpers.say(c, 'q11_2_u2', _papa);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q11MamaChair);
          c.heardInLine('verb_want_1sg');
          FamilyHouseQuestHelpers.say(
            c,
            'q11_3_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q11MamaChair:
        if (roomId == FamilyHouseBeats.livingRoomId &&
            propId == 'living_chair') {
          s.playerSeatId = null;
          s.playerSeatRoomId = null;
          s.mamaSeatId = 'living_chair_seat';
          s.mamaSeatRoomId = FamilyHouseBeats.livingRoomId;
          c.taught('verb_sit_down');
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q11_3_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q11KidSofa);
          FamilyHouseQuestHelpers.say(
            c,
            'q11_4_u1',
            _papa,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q11KidSofa:
        if (roomId == FamilyHouseBeats.livingRoomId &&
            propId == 'living_sofa') {
          s.playerSeatId = 'living_sofa_seat';
          s.playerSeatRoomId = FamilyHouseBeats.livingRoomId;
          s.papaLivingSeatId = 'living_papa_sofa_seat';
          s.papaLivingSpot = 'papa_sofa_spot';
          c.taught('verb_sit_down');
          FamilyHouseQuestHelpers.say(c, 'q11_4_u2', _papa);
          FamilyHouseQuestHelpers.completeQuest(c, s, 11);

          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q12GoFrontWater,
          );
          FamilyHouseQuestHelpers.say(
            c,
            'q12_1_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  /// Handles doorway taps during Q08–Q11.
  static bool onTapDoor(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId,
    String doorwayId,
  ) {
    if (roomId == FamilyHouseBeats.frontRoomId &&
        doorwayId == 'door_to_living') {
      if (s.step == FamilyHouseStep.q8TapHouse) {
        return onTapProp(c, s, roomId, 'ta_fh_front_house');
      }
      if (s.step == FamilyHouseStep.q8CheckPuerta) {
        c.checked('item_door', passed: !s.helpShown);
        c.heardInLine('verb_knock');
        s.porchShutters = 'open';
        s.papaAt = 'at_window';
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8GreetPapi);
        FamilyHouseQuestHelpers.say(c, 'q08_3_u1', _papa, asksForAction: true);
        return true;
      }
      if (s.step == FamilyHouseStep.q8OpenDoorPapi) {
        s.porchDoor = 'open';
        s.papaAt = 'inside';
        FamilyHouseQuestHelpers.say(c, 'q08_4_u2', _papa);
        FamilyHouseQuestHelpers.say(c, 'q08_4_u3', _mama);
        FamilyHouseQuestHelpers.say(c, 'q08_4_u4', _papa);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8EnterLiving);
        FamilyHouseQuestHelpers.say(c, 'q08_5_u1', _mama, asksForAction: true);
        return true;
      }
      if (s.step == FamilyHouseStep.q8EnterLiving ||
          s.step == FamilyHouseStep.q10GivePapaJuice) {
        c.enterDoor(doorwayId);
        return true;
      }
    }

    final expectedRoom = switch (s.step) {
      FamilyHouseStep.q8EnterLiving => FamilyHouseBeats.livingRoomId,
      FamilyHouseStep.q9EnterKitchen => FamilyHouseBeats.kitchenRoomId,
      FamilyHouseStep.q10GivePapaGuineo ||
      FamilyHouseStep.q10GivePapaJuice => FamilyHouseBeats.livingRoomId,
      FamilyHouseStep.q10GoFrontJuice =>
        s.heldItemId == 'item_juice'
            ? FamilyHouseBeats.livingRoomId
            : FamilyHouseBeats.frontRoomId,
      _ => null,
    };
    if (expectedRoom == null) return false;
    final outcome = FamilyHouseQuestHelpers.evaluateDoorTap(
      s,
      roomId,
      doorwayId,
      expectedRoom,
    );
    if (outcome.wasHelped) s.doorWasHelped = true;
    if (outcome.allowed) {
      c.enterDoor(doorwayId);
      return true;
    }
    if (s.step == FamilyHouseStep.q10GoFrontJuice) {
      return FamilyHouseQuestHelpers.sayHelp(c, s, 'q10_3_h2', _mama);
    }
    return true;
  }

  /// Handles NPC taps during Q08–Q11.
  static bool onTapNpc(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId,
    String npcId,
  ) {
    switch (s.step) {
      case FamilyHouseStep.q8GreetPapi:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            npcId == _papa &&
            !s.introSpokenForStep) {
          s.introSpokenForStep = true;
          c.houseSave.markNeedProven(HouseNeedFlag.talk);
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q8GreetPapi,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q9CheckAbuela:
        if (roomId == FamilyHouseBeats.kitchenRoomId && npcId == _abuela) {
          c.checked('item_grandmother', passed: !s.helpShown);
          FamilyHouseQuestHelpers.say(c, 'q09_2_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q9HungryChoice,
          );
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startEligeSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q9HungryChoice,
            promptBeatKey: 'q09_3_u1',
          );
          return true;
        }
        if (roomId == FamilyHouseBeats.kitchenRoomId && npcId == _mama) {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q09_2_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q9TakeGuineo:
        if (roomId == FamilyHouseBeats.kitchenRoomId && npcId == _abuela) {
          return _pickupOfferedGuineo(c, s);
        }
        return false;
      case FamilyHouseStep.q9AnotherGuineo:
        if (roomId == FamilyHouseBeats.kitchenRoomId &&
            npcId == _abuela &&
            s.acceptingChoice) {
          return applyQ09Choice(c, s, 'yes', spokenModelSuppressed: false);
        }
        return false;
      case FamilyHouseStep.q10GivePapaGuineo:
        if (roomId == FamilyHouseBeats.livingRoomId &&
            npcId == _papa &&
            !s.introSpokenForStep &&
            s.heldItemId == 'item_banana') {
          s.introSpokenForStep = true;
          FamilyHouseQuestHelpers.clearHeld(s);
          s.kitchenGuineo = 'given';
          FamilyHouseQuestHelpers.say(c, 'q10_2_u1', _mama);
          FamilyHouseQuestHelpers.say(c, 'q10_2_u2', _papa);
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q10GivePapaGuineo,
            playLeadIn: false,
            afterLineKey: 'q10_2_u2',
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q10GivePapaJuice:
        if (roomId == FamilyHouseBeats.livingRoomId &&
            npcId == _papa &&
            s.heldItemId == 'item_juice') {
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableJuice = 'shown';
          s.livingEmptyGlass = 'on_sofa';
          FamilyHouseQuestHelpers.say(c, 'q10_4_u2', _papa);
          FamilyHouseQuestHelpers.say(c, 'q10_4_u3', _mama);
          FamilyHouseQuestHelpers.completeQuest(c, s, 10);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q11NeedMessy);
          FamilyHouseQuestHelpers.say(
            c,
            'q11_1_u1',
            _papa,
            asksForAction: true,
          );
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  /// Consumes held guineo on `q9EatGuineo` or `q9EatSecondGuineo`.
  static bool useHeldItem(RoomCtx c, FamilyHouseState s, TownPack pack) {
    if (s.step == FamilyHouseStep.q9EatGuineo &&
        s.heldItemId == 'item_banana') {
      FamilyHouseQuestHelpers.clearHeld(s);
      s.kitchenGuineo = 'eaten';
      c.heardInLine('phrase_thank_you');
      c.heardInLine('phrase_youre_welcome');
      FamilyHouseQuestHelpers.say(c, 'q09_5_u1', _abuela);
      FamilyHouseQuestHelpers.say(c, 'q09_5_u2', _mama);
      FamilyHouseQuestHelpers.say(c, 'q09_5_u3', _abuela);
      s.kitchenGuineo = 'offered';
      if (s.guineoBunch > 0) s.guineoBunch -= 1;
      s.abuelaHeldItemId = 'item_banana';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9AnotherGuineo);
      s.introSpokenForStep = true;
      FamilyHouseQuestHelpers.say(c, 'q09_6_u1', _abuela, asksForAction: true);
      return true;
    }
    if (s.step == FamilyHouseStep.q9EatSecondGuineo &&
        s.heldItemId == 'item_banana') {
      FamilyHouseQuestHelpers.clearHeld(s);
      s.kitchenGuineo = 'eaten';
      FamilyHouseQuestHelpers.say(c, 'q09_7_u1', _mama);
      FamilyHouseQuestHelpers.completeQuest(c, s, 9);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q10PickGuineo);
      FamilyHouseQuestHelpers.say(c, 'q10_1_u1', _abuela);
      FamilyHouseQuestHelpers.say(c, 'q10_1_u2', _mama, asksForAction: true);
      return true;
    }
    return false;
  }

  /// Applies `yes`/`no` choices on `q9HungryChoice` (`S08`) and `q9AnotherGuineo`.
  static bool applyQ09Choice(
    RoomCtx c,
    FamilyHouseState s,
    String optionId, {
    required bool spokenModelSuppressed,
  }) {
    if (s.step == FamilyHouseStep.q9HungryChoice) {
      FamilyHouseStage.clearTurnFlags(s);
      if (optionId == 'yes') {
        s.q09ChoseYes = true;
        s.guineoBunch = 4;
        if (!spokenModelSuppressed) {
          FamilyHouseQuestHelpers.say(c, 'q09_3_u2', _mama);
        }
        FamilyHouseQuestHelpers.say(c, 'q09_3_u3', _abuela);
        s.kitchenGuineo = 'offered';
        s.guineoBunch = 3;
        s.abuelaHeldItemId = 'item_banana';
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9TakeGuineo);
        FamilyHouseQuestHelpers.say(
          c,
          'q09_4_u1',
          _abuela,
          asksForAction: true,
        );
        return true;
      }
      if (optionId == 'no') {
        s.q09ChoseYes = false;
        s.guineoBunch = 4;
        s.kitchenGuineo = 'on_table';
        s.abuelaHeldItemId = null;
        if (!spokenModelSuppressed) {
          FamilyHouseQuestHelpers.say(c, 'q09_3_u4', _mama);
        }
        FamilyHouseQuestHelpers.say(c, 'q09_3_u5', _abuela);
        FamilyHouseQuestHelpers.completeQuest(c, s, 9);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q10PickGuineo);
        FamilyHouseQuestHelpers.say(c, 'q10_1_u2', _mama, asksForAction: true);
        return true;
      }
      return false;
    }

    if (s.step == FamilyHouseStep.q9AnotherGuineo) {
      FamilyHouseStage.clearTurnFlags(s);
      if (optionId == 'yes') {
        s.q09ChoseAnother = true;
        c.metContext('adv_yes');
        c.heardInLine('phrase_please');
        FamilyHouseQuestHelpers.say(c, 'q09_6_u2', _mama);
        FamilyHouseQuestHelpers.say(c, 'q09_6_u3', _abuela);
        s.abuelaHeldItemId = null;
        s.kitchenGuineo = 'held';
        s.heldItemId = 'item_banana';
        s.heldPropId = 'item_banana';
        s.heldCanDrink = true;
        FamilyHouseQuestHelpers.advanceStep(
          s,
          FamilyHouseStep.q9EatSecondGuineo,
        );
        return true;
      }
      if (optionId == 'no') {
        s.q09ChoseAnother = false;
        c.metContext('adv_no');
        c.heardInLine('phrase_thank_you');
        FamilyHouseQuestHelpers.say(c, 'q09_6_u4', _mama);
        FamilyHouseQuestHelpers.say(c, 'q09_6_u5', _abuela);
        s.abuelaHeldItemId = null;
        s.kitchenGuineo = 'on_table';
        s.guineoBunch = s.guineoBunch + 1;
        FamilyHouseQuestHelpers.completeQuest(c, s, 9);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q10PickGuineo);
        FamilyHouseQuestHelpers.say(c, 'q10_1_u2', _mama, asksForAction: true);
        return true;
      }
      return false;
    }

    return false;
  }

  /// Handles idle/check timeouts during Q08–Q11.
  static bool onCheckTimeout(RoomCtx c, FamilyHouseState s, String roomId) {
    switch (s.step) {
      case FamilyHouseStep.q8CheckPuerta:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q08_2_h2', _mama);
      case FamilyHouseStep.q8GreetPapi:
        c.houseSave.markNeedProven(HouseNeedFlag.talk);
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q08_3_h1', _mama);
      case FamilyHouseStep.q8OpenDoorPapi:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q08_4_h1', _mama);
      case FamilyHouseStep.q9CheckAbuela:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q09_2_h1', _mama);
      case FamilyHouseStep.q9TakeGuineo:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q09_4_h1', _abuela);
      case FamilyHouseStep.q9EatGuineo:
      case FamilyHouseStep.q9EatSecondGuineo:
        if (!s.badgePulseShown) {
          s.badgePulseShown = true;
          return true;
        }
        return false;
      case FamilyHouseStep.q10GoFrontJuice:
        if (roomId != FamilyHouseBeats.frontRoomId) {
          s.doorMode = HouseDoorMode.guided;
          s.doorWasHelped = true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q10_3_h2', _mama);
      case FamilyHouseStep.q11NeedMessy:
        if (!s.helpShown) {
          c.taught('item_drinking_glass');
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q11_1_h1', _papa);
      default:
        return false;
    }
  }

  /// Beat-start hooks for Papá sofa seat (`q11_4_u1`).
  static void onBeatStart(RoomCtx c, FamilyHouseState s, String lineKey) {
    if (lineKey == FamilyHouseBeats.papaSofaSitBeatKey &&
        s.step == FamilyHouseStep.q11KidSofa) {
      s.papaLivingSeatId = 'living_papa_sofa_seat';
      s.papaLivingSpot = 'papa_sofa_spot';
    }
  }

  /// Beat-complete sequencing for Q08–Q11 (`q08_3_u3`, `q10_2_u4`).
  static bool onBeatComplete(RoomCtx c, FamilyHouseState s, String lineKey) {
    if (lineKey == 'q08_3_u3' &&
        s.step == FamilyHouseStep.q8GreetPapi &&
        !s.turnActive) {
      s.papaAt = 'inside';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8OpenDoorPapi);
      FamilyHouseQuestHelpers.say(c, 'q08_4_u1', _papa, asksForAction: true);
      return true;
    }
    if (lineKey == 'q10_2_u4' &&
        s.step == FamilyHouseStep.q10GivePapaGuineo &&
        !s.turnActive) {
      s.porchDoor = 'open';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q10GoFrontJuice);
      FamilyHouseQuestHelpers.say(c, 'q10_3_u1', _mama, asksForAction: true);
      return true;
    }
    return false;
  }

  static bool _pickupOfferedGuineo(RoomCtx c, FamilyHouseState s) {
    s.abuelaHeldItemId = null;
    s.kitchenGuineo = 'held';
    s.heldItemId = 'item_banana';
    s.heldPropId = 'item_banana';
    s.heldCanDrink = true;
    c.taught('verb_drink_take');
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9EatGuineo);
    return true;
  }
}
