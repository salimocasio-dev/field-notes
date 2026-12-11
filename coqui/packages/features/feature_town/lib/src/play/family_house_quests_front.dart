import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turn_runner.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';

/// Shared state-transition & audio helpers across Q00–Q15 quest handlers.
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
abstract final class FamilyHouseQuestHelpers {
  /// Advances [s] to [nextStep] and clears per-step flags.
  static void advanceStep(FamilyHouseState s, FamilyHouseStep nextStep) {
    s.step = nextStep;
    s.quest = nextStep.questNumber;
    s.resetStepLocals();
    FamilyHouseStage.clearTurnFlags(s);
    s.doorWasHelped = false;
    switch (nextStep) {
      case FamilyHouseStep.q8EnterLiving:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
      case FamilyHouseStep.q9EnterKitchen:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
      case FamilyHouseStep.q10GivePapaGuineo:
      case FamilyHouseStep.q10GivePapaJuice:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
      case FamilyHouseStep.q12GoPatio:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.patioRoomId;
      case FamilyHouseStep.q13GoBath:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
      case FamilyHouseStep.q14GoFront:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
      case FamilyHouseStep.q15GoBedroom:
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.bedroomRoomId;
      case FamilyHouseStep.q10GoFrontJuice:
      case FamilyHouseStep.q12GoFrontWater:
        s.doorMode = HouseDoorMode.unhelped;
        s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
      case FamilyHouseStep.q13NeedHungry:
        s.doorMode = HouseDoorMode.unhelped;
        s.doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
      case FamilyHouseStep.q15NeedMessySelf:
        s.doorMode = HouseDoorMode.unhelped;
        s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
      default:
        s.doorMode = HouseDoorMode.quiet;
        s.doorTargetRoomId = null;
    }
  }

  /// Marks quest index [questNumber] (`0`..`15`) completed in both the
  /// persistent quest set and current lap set, notifying [c.done].
  static void completeQuest(RoomCtx c, FamilyHouseState s, int questNumber) {
    if (questNumber < 0 || questNumber >= FamilyHouseBeats.questDefs.length) {
      return;
    }
    final id = FamilyHouseBeats.questDefs[questNumber].id;
    s.completedQuests.add(id);
    if (s.lapCompletedQuests.add(id)) {
      c.done(id);
    }
  }

  /// Resolves gendered line and calls [c.say].
  static void say(
    RoomCtx c,
    String baseKey,
    String speakerId, {
    bool asksForAction = false,
    bool recordOnComplete = true,
  }) => FamilyHouseTurnRunner.sayLine(
    c,
    baseKey,
    speakerId,
    asksForAction: asksForAction,
    recordOnComplete: recordOnComplete,
  );

  /// Plays an idle/wrong-tap help line and marks `helpShown = true`.
  static bool sayHelp(
    RoomCtx c,
    FamilyHouseState s,
    String baseKey,
    String speakerId, {
    bool asksForAction = true,
    bool recordOnComplete = true,
  }) {
    s.helpShown = true;
    say(
      c,
      baseKey,
      speakerId,
      asksForAction: asksForAction,
      recordOnComplete: recordOnComplete,
    );
    return true;
  }

  /// Clears held item fields cleanly.
  static void clearHeld(FamilyHouseState s) {
    s.heldItemId = null;
    s.heldPropId = null;
    s.heldLiquidId = null;
    s.heldCanDrink = false;
  }

  /// Picks up water onto the kid's hand from the porch table.
  static void holdPorchWater(FamilyHouseState s, {required bool canDrink}) {
    s.heldItemId = 'item_water';
    s.heldPropId = 'porch_water_glass_full';
    s.heldLiquidId = 'water';
    s.heldCanDrink = canDrink;
    s.porchTableWater = 'hidden';
  }

  /// Picks up juice onto the kid's hand from the porch table.
  static void holdPorchJuice(FamilyHouseState s, {required bool canDrink}) {
    s.heldItemId = 'item_juice';
    s.heldPropId = 'porch_juice_glass_full';
    s.heldLiquidId = 'juice';
    s.heldCanDrink = canDrink;
    s.porchTableJuice = 'hidden';
  }

  /// Resolves a cross-room doorway tap against the expected [targetRoomId].
  static ({bool allowed, bool wasHelped}) evaluateDoorTap(
    FamilyHouseState s,
    String roomId,
    String doorwayId,
    String targetRoomId,
  ) {
    final nextDoor = FamilyHouseStage.nextDoorwayForRoom(roomId, targetRoomId);
    if (doorwayId == nextDoor || s.doorMode != HouseDoorMode.unhelped) {
      return (allowed: true, wasHelped: false);
    }
    s.doorMode = HouseDoorMode.guided;
    return (allowed: false, wasHelped: true);
  }
}

/// Quest handlers for Q00–Q07 (`family_house_front`).
abstract final class FamilyHouseQuestsFront {
  static const _mama = FamilyHouseBeats.companionMamaId;
  static const _abuela = FamilyHouseBeats.guestAbuelaId;

  /// Called when entering `family_house_front` during Q00–Q07.
  static void onEnterFront(RoomCtx c, FamilyHouseState s, TownPack pack) {
    if (s.step == FamilyHouseStep.q0SayMami && !s.introSpokenForStep) {
      s.mamaFrontSpot = 'mama_spot';
      return;
    }

    if (s.q06DeclineWalkPending) {
      _finishQ06Decline(c, s);
      return;
    }

    if (s.step == FamilyHouseStep.q1TapDoor && !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      s.mamaFrontSpot = 'mama_door_spot';
      s.q01HouseOutlineActive = true;
      FamilyHouseQuestHelpers.say(c, 'q01_1_u1', _mama);
      FamilyHouseQuestHelpers.say(c, 'q01_1_u2', _mama, asksForAction: true);
      return;
    }

    if (s.step == FamilyHouseStep.q2HowAreYou && !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q2HowAreYou,
      );
      return;
    }

    if (s.step == FamilyHouseStep.q5WaterSmall &&
        s.plantSmall2 == 'watered' &&
        !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q5WaterSmall,
        playLeadIn: false,
      );
      return;
    }

    if (s.step == FamilyHouseStep.q6NeedThirst) {
      s.abuelaSpot = 'guest_abuela_spot';
      s.abuelaHeldItemId = 'item_water';
      s.porchTableWater = 'hidden';
      s.porchTableJuice = 'shown';
      return;
    }

    if (s.step == FamilyHouseStep.q6AskWater && !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q6AskWater,
      );
      return;
    }

    if (s.step == FamilyHouseStep.q6JuiceOffer && !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      s.abuelaHeldItemId = 'item_juice';
      s.porchTableJuice = 'hidden';
      s.porchTableWater = 'shown';
      FamilyHouseTurnRunner.startEligeSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q6JuiceOffer,
        promptBeatKey: 'q06_4_u1',
      );
    }
  }

  /// Completes Q05 and stages Q06.1 with Abuela holding water.
  static void enterQ06NeedThirst(RoomCtx c, FamilyHouseState s) {
    FamilyHouseQuestHelpers.completeQuest(c, s, 5);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6NeedThirst);
    s.abuelaSpot = 'guest_abuela_spot';
    s.abuelaHeldItemId = 'item_water';
    s.porchTableWater = 'hidden';
    s.porchTableJuice = 'shown';
  }

  static void finishQ00ToQ01(RoomCtx c, FamilyHouseState s) {
    if (s.step != FamilyHouseStep.q0SayMami) return;
    FamilyHouseQuestHelpers.completeQuest(c, s, 0);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q1TapDoor);
    s.mamaFrontSpot = 'mama_door_spot';
    s.introSpokenForStep = true;
    s.q01HouseOutlineActive = true;
    FamilyHouseQuestHelpers.say(c, 'q01_1_u1', _mama);
    FamilyHouseQuestHelpers.say(c, 'q01_1_u2', _mama, asksForAction: true);
  }

  /// Handles prop taps on the front porch for Q00–Q07.
  static bool onTapProp(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String propId,
  ) {
    if (s.q06DeclineWalkPending) return false;
    switch (s.step) {
      case FamilyHouseStep.q0SayMami:
        if (!s.q00MicTutorialStarted) return false;
        return FamilyHouseQuestHelpers.sayHelp(
          c,
          s,
          'q00_1_h1',
          _mama,
          recordOnComplete: false,
        );
      case FamilyHouseStep.q1TapDoor:
        if (propId == 'ta_fh_front_house') {
          s.q01HouseOutlineActive = false;
          FamilyHouseQuestHelpers.say(
            c,
            'q01_1_u2',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_1_h1', _mama);
      case FamilyHouseStep.q1TapWindow:
        if (propId == FamilyHouseBeats.shutterPropId) {
          s.porchShutters = 'open';
          s.abuelaAt = 'at_window';
          c.taught('item_window');
          c.heardInLine('verb_knock');
          FamilyHouseQuestHelpers.say(c, 'q01_2_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q1MeetAbuela);
          return true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_2_h1', _mama);
      case FamilyHouseStep.q1MeetAbuela:
        return false;
      case FamilyHouseStep.q1TapWindowAgain:
        if (propId == FamilyHouseBeats.shutterPropId) {
          s.porchShutters = 'open';
          s.abuelaAt = 'at_window';
          c.taught('item_grandmother');
          c.heardInLine('verb_knock');
          FamilyHouseQuestHelpers.say(c, 'q01_4_u4', _abuela);
          return true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_4_h1', _mama);
      case FamilyHouseStep.q3PickWater1:
        if (propId == 'porch_table_water') {
          FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: false);
          c.taught('item_water');
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3GiveAbuela1);
          return true;
        }
        if (propId == 'porch_table_juice') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q03_1_h1', _abuela);
        }
        return false;
      case FamilyHouseStep.q3PickWater2:
        if (propId == 'porch_table_water') {
          FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: false);
          c.taught('item_water');
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3GiveAbuela2);
          return true;
        }
        if (propId == 'porch_table_juice') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q03_3_h1', _abuela);
        }
        return false;
      case FamilyHouseStep.q4PickJuice:
        if (propId == 'porch_table_juice') {
          FamilyHouseQuestHelpers.holdPorchJuice(s, canDrink: false);
          c.taught('item_juice');
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4GiveAbuela);
          return true;
        }
        if (propId == 'porch_table_water') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q04_1_h1', _abuela);
        }
        return false;
      case FamilyHouseStep.q4PickJuiceMama:
        if (propId == 'porch_table_juice') {
          FamilyHouseQuestHelpers.holdPorchJuice(s, canDrink: false);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q4GiveMamaJuice,
          );
          return true;
        }
        if (propId == 'porch_table_water') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q04_3_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q4PickWaterMama:
        if (propId == 'porch_table_water') {
          FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: false);
          c.taught('item_water');
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q4GiveMamaWater,
          );
          return true;
        }
        if (propId == 'porch_table_juice') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q04_5_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q5PickWater1:
        if (propId == 'porch_table_water') {
          FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: false);
          c.taught('item_water');
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5WaterBig);
          FamilyHouseQuestHelpers.say(
            c,
            'q05_2_u1',
            _abuela,
            asksForAction: true,
          );
          return true;
        }
        if (propId == 'porch_table_juice') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q05_1_h1', _abuela);
        }
        return false;
      case FamilyHouseStep.q5WaterBig:
        if (propId == 'plant_big_planter') {
          s.plantBig = 'watered';
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableWater = 'shown';
          c.taught('adj_big');
          c.heardInLine('verb_knock');
          c.heardInLine('adv_yes');
          FamilyHouseQuestHelpers.say(c, 'q05_2_u2', _abuela);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5TapSmall);
          FamilyHouseQuestHelpers.say(
            c,
            'q05_3_u1',
            _abuela,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q5TapSmall:
        if (propId == 'plant_small_pot_2' || propId == 'plant_small_pot_1') {
          c.taught('adj_small');
          c.heardInLine('verb_knock');
          c.heardInLine('adv_yes');
          FamilyHouseQuestHelpers.say(c, 'q05_3_u2', _abuela);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5PickWater2);
          c.heardInLine('phrase_please');
          FamilyHouseQuestHelpers.say(
            c,
            'q05_4_u1',
            _abuela,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q5PickWater2:
        if (propId == 'porch_table_water') {
          FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: false);
          c.taught('adj_small');
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5WaterSmall);
          return true;
        }
        if (propId == 'porch_table_juice') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q05_4_h1', _abuela);
        }
        return false;
      case FamilyHouseStep.q5WaterSmall:
        if (s.introSpokenForStep) return false;
        if (propId == 'plant_small_pot_2' || propId == 'plant_small_pot_1') {
          s.plantSmall2 = 'watered';
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableWater = 'shown';
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q05_5_u1', _abuela);
          FamilyHouseQuestHelpers.say(c, 'q05_5_u2', _abuela);
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q5WaterSmall,
            playLeadIn: false,
            afterLineKey: 'q05_5_u2',
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q6NeedThirst:
        if (propId == 'porch_table_juice') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q06_1_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q6DrinkJuice:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q06_5_h1', _mama);
      case FamilyHouseStep.q7PickGlass:
        if (propId == 'porch_chair_empty_glass') {
          s.porchChairEmptyGlass = 'off';
          s.heldItemId = 'item_drinking_glass';
          s.heldPropId = 'item_drinking_glass';
          s.heldCanDrink = false;
          c.taught('item_drinking_glass');
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7PutGlass);
          FamilyHouseQuestHelpers.say(
            c,
            'q07_2_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q7PutGlass:
        if (propId == 'porch_side_table' ||
            propId == 'porch_table_water' ||
            propId == 'porch_table_juice') {
          FamilyHouseQuestHelpers.clearHeld(s);
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q07_2_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7Goodbye);
          return true;
        }
        return false;
      case FamilyHouseStep.q7CheckVentana:
        if (propId == FamilyHouseBeats.shutterPropId) {
          c.checked('item_window', passed: !s.helpShown);
          c.heardInLine('phrase_hello');
          s.porchShutters = 'open';
          s.abuelaAt = 'at_window';
          FamilyHouseQuestHelpers.say(c, 'q07_4_u2', _abuela);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7CloseWindow);
          FamilyHouseQuestHelpers.say(
            c,
            'q07_5_u1',
            _abuela,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q7CloseWindow:
        if (propId == FamilyHouseBeats.shutterPropId) {
          s.porchShutters = 'closed';
          s.abuelaAt = 'inside';
          c.taught('verb_close');
          c.heardInLine('adv_no');
          FamilyHouseQuestHelpers.say(c, 'q07_5_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7OpenWindow);
          FamilyHouseQuestHelpers.say(
            c,
            'q07_6_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q7OpenWindow:
        if (propId == FamilyHouseBeats.shutterPropId) {
          s.porchShutters = 'open';
          s.abuelaAt = 'at_window';
          c.taught('verb_open');
          FamilyHouseQuestHelpers.say(c, 'q07_6_u2', _abuela);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q7CloseWindowFinal,
          );
          FamilyHouseQuestHelpers.say(
            c,
            'q07_7_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q7CloseWindowFinal:
        if (propId == FamilyHouseBeats.shutterPropId) {
          s.porchShutters = 'closed';
          s.abuelaAt = 'inside';
          c.taught('verb_close');
          FamilyHouseQuestHelpers.say(c, 'q07_7_u2', _mama);
          FamilyHouseQuestHelpers.completeQuest(c, s, 7);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8TapHouse);
          s.mamaFrontSpot = 'mama_door_spot';
          FamilyHouseQuestHelpers.say(
            c,
            'q08_1_u1',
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

  /// Handles doorway taps (`door_to_living`) during Q00–Q07.
  static bool onTapDoor(RoomCtx c, FamilyHouseState s, String doorwayId) {
    if (s.q06DeclineWalkPending || doorwayId != 'door_to_living') return false;
    switch (s.step) {
      case FamilyHouseStep.q1TapDoor:
        s.q01HouseOutlineActive = false;
        c.taught('item_door');
        c.heardInLine('verb_knock');
        FamilyHouseQuestHelpers.say(c, 'q01_1_u3', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q1TapWindow);
        s.mamaFrontSpot = 'mama_window_chat_spot';
        FamilyHouseQuestHelpers.say(c, 'q01_2_u1', _mama, asksForAction: true);
        return true;
      case FamilyHouseStep.q1TapWindow:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_2_h1', _mama);
      case FamilyHouseStep.q2OpenDoor:
        s.porchDoor = 'open';
        c.taught('verb_open');
        FamilyHouseQuestHelpers.say(c, 'q02_2_u2', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q2CloseDoor);
        c.heardInLine('phrase_please');
        FamilyHouseQuestHelpers.say(c, 'q02_3_u1', _mama, asksForAction: true);
        return true;
      case FamilyHouseStep.q2CloseDoor:
        s.porchDoor = 'closed';
        c.taught('verb_close');
        c.heardInLine('phrase_thank_you');
        FamilyHouseQuestHelpers.say(c, 'q02_3_u2', _mama);
        FamilyHouseQuestHelpers.completeQuest(c, s, 2);
        s.porchShutters = 'closed';
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'guest_abuela_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3PickWater1);
        c.heardInLine('verb_want_1sg');
        FamilyHouseQuestHelpers.say(c, 'q03_1_u1', _abuela);
        FamilyHouseQuestHelpers.say(c, 'q03_1_u2', _mama, asksForAction: true);
        return true;
      case FamilyHouseStep.q7CheckVentana:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q07_4_h1', _mama);
      default:
        return false;
    }
  }

  /// Handles NPC taps during Q00–Q07.
  static bool onTapNpc(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String npcId,
  ) {
    if (s.q06DeclineWalkPending) return false;
    switch (s.step) {
      case FamilyHouseStep.q0SayMami:
        if (npcId == _mama && !s.q00MicTutorialStarted) {
          s.q00MicTutorialStarted = true;
          s.introSpokenForStep = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q00_1_u1',
            _mama,
            asksForAction: true,
            recordOnComplete: false,
          );
          final canMic =
              !c.isQuietMode && c.speaksInStories && c.isSpeechAvailable;
          if (canMic) {
            s.turnActive = true;
            s.q00Strikes = 0;
            s.turnMissCount = 0;
            s.turnModelPlaying = true;
            FamilyHouseQuestHelpers.say(
              c,
              'q00_1_u2',
              _mama,
              asksForAction: true,
              recordOnComplete: false,
            );
          }
          return true;
        }
        return false;
      case FamilyHouseStep.q1MeetAbuela:
        if (npcId == _abuela && !s.introSpokenForStep) {
          s.introSpokenForStep = true;
          c.houseSave.markNeedProven(HouseNeedFlag.talk);
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q1MeetAbuela,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q3GiveAbuela1:
        if (npcId == _abuela && s.heldItemId == 'item_water') {
          c.houseSave.markNeedProven(HouseNeedFlag.thirstWater);
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableWater = 'shown';
          c.taught('verb_drink_take');
          c.heardInLine('phrase_thank_you');
          c.heardInLine('phrase_youre_welcome');
          FamilyHouseQuestHelpers.say(c, 'q03_2_u1', _mama);
          FamilyHouseQuestHelpers.say(c, 'q03_2_u2', _abuela);
          FamilyHouseQuestHelpers.say(c, 'q03_2_u3', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3PickWater2);
          c.heardInLine('phrase_please');
          FamilyHouseQuestHelpers.say(
            c,
            'q03_3_u1',
            _abuela,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q3GiveAbuela2:
        if (npcId == _abuela && s.heldItemId == 'item_water') {
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableWater = 'shown';
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q03_4_u1', _abuela);
          FamilyHouseQuestHelpers.completeQuest(c, s, 3);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4PickJuice);
          c.heardInLine('verb_want_1sg');
          c.heardInLine('phrase_please');
          FamilyHouseQuestHelpers.say(c, 'q04_1_u1', _abuela);
          FamilyHouseQuestHelpers.say(
            c,
            'q04_1_u2',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q4GiveAbuela:
        if (npcId == _abuela && s.heldItemId == 'item_juice') {
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableJuice = 'shown';
          c.taught('item_juice');
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q04_2_u1', _abuela);
          FamilyHouseQuestHelpers.say(c, 'q04_2_u2', _abuela);
          FamilyHouseQuestHelpers.say(
            c,
            'q04_2_u3',
            _mama,
            asksForAction: true,
          );
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q4PickJuiceMama,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q4GiveMamaJuice:
        if (npcId == _mama && s.heldItemId == 'item_juice') {
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableJuice = 'shown';
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q04_4_u1', _mama);
          FamilyHouseQuestHelpers.say(c, 'q04_4_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q4PickWaterMama,
          );
          c.heardInLine('verb_want_1sg');
          FamilyHouseQuestHelpers.say(
            c,
            'q04_5_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q4GiveMamaWater:
        if (npcId == _mama && s.heldItemId == 'item_water') {
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableWater = 'shown';
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q04_6_u1', _mama);
          FamilyHouseQuestHelpers.completeQuest(c, s, 4);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5PickWater1);
          s.abuelaSpot = 'mama_flowers_spot';
          c.heardInLine('phrase_please');
          FamilyHouseQuestHelpers.say(
            c,
            'q05_1_u1',
            _abuela,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q6NeedThirst:
        if (npcId == _abuela) {
          c.houseSave.markNeedProven(HouseNeedFlag.thirstWater);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6AskWater);
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q6AskWater,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q6DrinkWater:
      case FamilyHouseStep.q6DrinkJuice:
        if (npcId == _abuela) {
          s.badgePulseShown = true;
        }
        return false;
      case FamilyHouseStep.q6JuiceOffer:
        if (npcId == _abuela &&
            !s.turnModelPlaying &&
            !s.q06DeclineWalkPending) {
          return applyQ06Choice(c, s, 'yes', spokenModelSuppressed: false);
        }
        return false;
      case FamilyHouseStep.q7Goodbye:
        if (npcId == _abuela && !s.introSpokenForStep) {
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q7Goodbye,
          );
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  /// Consumes held water/juice for Q06.3 / Q06.5.
  static bool useHeldItem(RoomCtx c, FamilyHouseState s, TownPack pack) {
    if (s.q06DeclineWalkPending) return false;
    if (s.step == FamilyHouseStep.q6DrinkWater &&
        s.heldItemId == 'item_water') {
      FamilyHouseQuestHelpers.clearHeld(s);
      s.porchTableWater = 'shown';
      FamilyHouseQuestHelpers.say(c, 'q06_3_u1', _mama);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6JuiceOffer);
      s.abuelaHeldItemId = 'item_juice';
      s.porchTableJuice = 'hidden';
      s.porchTableWater = 'shown';
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startEligeSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q6JuiceOffer,
        promptBeatKey: 'q06_4_u1',
      );
      return true;
    }
    if (s.step == FamilyHouseStep.q6DrinkJuice &&
        s.heldItemId == 'item_juice') {
      FamilyHouseQuestHelpers.clearHeld(s);
      s.porchTableJuice = 'shown';
      s.porchChairEmptyGlass = 'on_chair';
      c.heardInLine('phrase_thank_you');
      c.heardInLine('phrase_youre_welcome');
      FamilyHouseQuestHelpers.say(c, 'q06_5_u1', _mama);
      FamilyHouseQuestHelpers.say(c, 'q06_5_u2', _abuela);
      FamilyHouseQuestHelpers.completeQuest(c, s, 6);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7PickGlass);
      FamilyHouseQuestHelpers.say(c, 'q07_1_u1', _mama, asksForAction: true);
      return true;
    }
    return false;
  }

  /// Applies `yes`/`no` outcome on `q6JuiceOffer` (`S05`).
  static bool applyQ06Choice(
    RoomCtx c,
    FamilyHouseState s,
    String optionId, {
    required bool spokenModelSuppressed,
  }) {
    if (s.step != FamilyHouseStep.q6JuiceOffer || s.q06DeclineWalkPending) {
      return false;
    }
    FamilyHouseStage.clearTurnFlags(s);
    if (optionId == 'yes') {
      s.q06ChoseYes = true;
      s.abuelaHeldItemId = null;
      if (!spokenModelSuppressed) {
        FamilyHouseQuestHelpers.say(c, 'q06_4_u2', _mama);
      }
      FamilyHouseQuestHelpers.say(c, 'q06_4_u3', _abuela);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6DrinkJuice);
      FamilyHouseQuestHelpers.holdPorchJuice(s, canDrink: true);
      return true;
    }
    if (optionId == 'no') {
      s.q06ChoseYes = false;
      s.abuelaSpot = s.mamaFrontSpot == 'chair_mama_spot'
          ? 'mama_spot'
          : 'chair_mama_spot';
      s.q06DeclineWalkPending = true;
      if (!spokenModelSuppressed) {
        FamilyHouseQuestHelpers.say(c, 'q06_4_u4', _mama);
      }
      FamilyHouseQuestHelpers.say(
        c,
        'q06_4_u5',
        _abuela,
        recordOnComplete: false,
      );
      return true;
    }
    return false;
  }

  /// Handles idle/check timeouts for Q00–Q07.
  static bool onCheckTimeout(RoomCtx c, FamilyHouseState s) {
    if (s.q06DeclineWalkPending) {
      s.q06DeclineWalkPending = false;
      s.abuelaHeldItemId = null;
      s.porchTableJuice = 'shown';
      s.abuelaSpot = 'guest_abuela_spot';
      FamilyHouseQuestHelpers.say(
        c,
        'q06_4_u6',
        _mama,
        recordOnComplete: false,
      );
      FamilyHouseQuestHelpers.say(
        c,
        'q06_4_u7',
        _abuela,
        recordOnComplete: false,
      );
      return true;
    }
    switch (s.step) {
      case FamilyHouseStep.q1TapDoor:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_1_h1', _mama);
      case FamilyHouseStep.q1TapWindow:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_2_h1', _mama);
      case FamilyHouseStep.q1MeetAbuela:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_3_h1', _mama);
      case FamilyHouseStep.q1TapWindowAgain:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q01_4_h1', _mama);
      case FamilyHouseStep.q2OpenDoor:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q02_2_h1', _mama);
      case FamilyHouseStep.q6NeedThirst:
        if (!s.helpShown) {
          c.taught('verb_drink_take');
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q06_1_h2', _mama);
      case FamilyHouseStep.q6DrinkWater:
        if (!s.badgePulseShown) {
          s.badgePulseShown = true;
          return true;
        }
        return false;
      case FamilyHouseStep.q6DrinkJuice:
        if (!s.badgePulseShown) {
          s.badgePulseShown = true;
          return true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q06_5_h1', _mama);
      case FamilyHouseStep.q7CheckVentana:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q07_4_h2', _mama);
      default:
        return false;
    }
  }

  /// Beat-start hooks for Q01.4 Abuela window reveal / goodbye.
  static void onBeatStart(RoomCtx c, FamilyHouseState s, String lineKey) {
    if (lineKey == FamilyHouseBeats.abuelaWindowRevealBeatKey) {
      s.porchShutters = 'open';
      s.abuelaAt = 'at_window';
    }
  }

  /// Beat-complete sequencing for Q00–Q07.
  static bool onBeatComplete(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String lineKey,
  ) {
    if (lineKey == 'q00_1_u1' &&
        s.step == FamilyHouseStep.q0SayMami &&
        !s.turnActive &&
        s.q00MicTutorialStarted) {
      s.q00MicTutorialStarted = false;
      finishQ00ToQ01(c, s);
      return true;
    }
    if ((lineKey == 'q00_1_u2' || lineKey == 'q00_1_h1') &&
        s.step == FamilyHouseStep.q0SayMami &&
        s.turnActive) {
      s.turnModelPlaying = false;
      return true;
    }
    if (lineKey == 'q01_3_u4' &&
        s.step == FamilyHouseStep.q1MeetAbuela &&
        !s.turnActive) {
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q1TapWindowAgain);
      c.heardInLine('phrase_goodbye');
      c.heardInLine('adv_no');
      FamilyHouseQuestHelpers.say(c, 'q01_4_u1', _abuela);
      FamilyHouseQuestHelpers.say(c, 'q01_4_u2', _mama);
      FamilyHouseQuestHelpers.say(c, 'q01_4_u3', _mama, asksForAction: true);
      return true;
    }
    if (lineKey == FamilyHouseBeats.abuelaWindowGoodbyeBeatKey &&
        s.step == FamilyHouseStep.q1TapWindowAgain) {
      s.abuelaAt = 'inside';
      s.porchShutters = 'closed';
      return true;
    }
    if (lineKey == FamilyHouseBeats.abuelaWindowRevealBeatKey &&
        s.step == FamilyHouseStep.q1TapWindowAgain) {
      FamilyHouseQuestHelpers.completeQuest(c, s, 1);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q2HowAreYou);
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q2HowAreYou,
      );
      return true;
    }
    if (lineKey == 'q02_1_u3' &&
        s.step == FamilyHouseStep.q2HowAreYou &&
        !s.turnActive) {
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q2OpenDoor);
      s.mamaFrontSpot = 'mama_door_spot';
      FamilyHouseQuestHelpers.say(c, 'q02_2_u1', _abuela, asksForAction: true);
      return true;
    }
    if (lineKey == 'q05_5_u3' &&
        s.step == FamilyHouseStep.q5WaterSmall &&
        !s.turnActive) {
      enterQ06NeedThirst(c, s);
      return true;
    }
    if (lineKey == 'q06_2_u3' &&
        s.step == FamilyHouseStep.q6AskWater &&
        !s.turnActive) {
      s.abuelaHeldItemId = null;
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6DrinkWater);
      FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: true);
      return true;
    }
    if (lineKey == 'q06_4_u7' &&
        (s.step == FamilyHouseStep.q6JuiceOffer || s.q06DeclineWalkPending)) {
      _finishQ06Decline(c, s);
      return true;
    }
    if (lineKey == 'q07_3_u3' &&
        s.step == FamilyHouseStep.q7Goodbye &&
        !s.turnActive) {
      s.abuelaAt = 'inside';
      s.porchShutters = 'closed';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7CheckVentana);
      s.mamaFrontSpot = 'mama_window_chat_spot';
      FamilyHouseQuestHelpers.say(c, 'q07_4_u1', _abuela, asksForAction: true);
      return true;
    }
    return false;
  }

  static void _finishQ06Decline(RoomCtx c, FamilyHouseState s) {
    s.q06DeclineWalkPending = false;
    s.abuelaHeldItemId = null;
    s.abuelaSpot = 'guest_abuela_spot';
    s.porchTableJuice = 'shown';
    s.porchChairEmptyGlass = 'on_chair';
    FamilyHouseQuestHelpers.completeQuest(c, s, 6);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7PickGlass);
    FamilyHouseQuestHelpers.say(c, 'q07_1_u1', _mama, asksForAction: true);
  }
}
