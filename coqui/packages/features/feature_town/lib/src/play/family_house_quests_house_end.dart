import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turn_runner.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';

/// Quest handlers for Q12–Q15 (`patio`, `bathroom`, `kitchen`, `front`, `living`, `bedroom`)
/// plus bedtime sleep completion.
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
abstract final class FamilyHouseQuestsHouseEnd {
  static const _mama = FamilyHouseBeats.companionMamaId;
  static const _papa = FamilyHouseBeats.guestPapaId;
  static const _abuela = FamilyHouseBeats.guestAbuelaId;
  static const _hermana = FamilyHouseBeats.guestHermanaId;

  static const List<String> _q12DrawOptions = ['GG', 'GP', 'PG', 'PP'];
  static const Set<String> _porchWrongPropsQ14Casa = {
    'porch_chair_kid',
    'porch_chair_mama',
    'porch_chair_1',
    'porch_chair_2',
    'porch_side_table',
    'porch_table_water',
    'porch_table_juice',
    'porch_umbrella',
    'porch_chair_empty_glass',
    'plant_big_planter',
    'plant_small_pot_1',
    'plant_small_pot_2',
    'plant_window_box',
  };

  /// Called when entering a room during Q12–Q15.
  static void onEnterRoom(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId, {
    Rng? rng,
  }) {
    if (roomId != FamilyHouseBeats.bathroomRoomId &&
        s.bathroomSink == 'washing') {
      s.bathroomSink = 'idle';
    }
    if (roomId != FamilyHouseBeats.frontRoomId &&
        roomId != FamilyHouseBeats.livingRoomId &&
        s.mamaSeatRoomId != null) {
      s.mamaSeatRoomId = null;
      s.mamaSeatId = null;
    }

    if (s.step == FamilyHouseStep.q12GoPatio &&
        roomId == FamilyHouseBeats.patioRoomId) {
      s.hermanaBackTurned = false;
      if (s.q12Draw == null) {
        final roll = (rng?.next() ?? 0.0).clamp(0.0, 0.999999);
        s.q12Draw = _q12DrawOptions[(roll * _q12DrawOptions.length).floor()];
        s.patioBallsSwapped = (rng?.next() ?? 0.0) < 0.5;
      }
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12MeetSofia);
      FamilyHouseQuestHelpers.say(c, 'q12_3_u1', _hermana, asksForAction: true);
      return;
    }

    if (s.step == FamilyHouseStep.q12WantPlay &&
        roomId == FamilyHouseBeats.patioRoomId &&
        !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startEligeSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q12WantPlay,
        promptBeatKey: 'q12_5_u1',
      );
      return;
    }

    if (s.step == FamilyHouseStep.q12SofiaPlays &&
        roomId == FamilyHouseBeats.patioRoomId &&
        !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      s.patioBallBig = 'bouncing';
      FamilyHouseQuestHelpers.say(c, 'q12_9_u1', _hermana);
      return;
    }

    if (s.step == FamilyHouseStep.q13GoBath) {
      if (roomId == FamilyHouseBeats.livingRoomId && !s.introSpokenForStep) {
        s.introSpokenForStep = true;
        FamilyHouseQuestHelpers.say(c, 'q13_1_u2', _mama, asksForAction: true);
        return;
      }
      if (roomId == FamilyHouseBeats.bathroomRoomId) {
        c.houseSave.markNeedProven(HouseNeedFlag.messySelf);
        c.heardInLine('adv_no');
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13WashHands);
        FamilyHouseQuestHelpers.say(c, 'q13_2_u1', _mama, asksForAction: true);
        return;
      }
    }

    if (s.step == FamilyHouseStep.q13NeedHungry &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      c.houseSave.markNeedProven(HouseNeedFlag.hungry);
      s.abuelaAt = 'kitchen';
      s.abuelaKitchenSeated = false;
      if (s.kitchenGuineo == 'eaten') {
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13TakeEat);
        _runQ13PostEat(c, s, pack);
        return;
      }
      if (s.kitchenGuineo != 'offered') {
        s.kitchenGuineo = 'offered';
        if (s.guineoBunch > 0) s.guineoBunch -= 1;
      }
      s.abuelaHeldItemId = 'item_banana';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13TakeEat);
      FamilyHouseQuestHelpers.say(c, 'q13_3_u1', _abuela, asksForAction: true);
      return;
    }

    if (s.step == FamilyHouseStep.q13TakeEat &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      if (s.kitchenGuineo == 'eaten' && !s.introSpokenForStep) {
        s.abuelaKitchenSeated = false;
        _runQ13PostEat(c, s, pack);
      } else if (s.kitchenGuineo == 'offered') {
        s.abuelaHeldItemId = 'item_banana';
      }
      return;
    }

    if (s.step == FamilyHouseStep.q14GoFront &&
        roomId == FamilyHouseBeats.frontRoomId) {
      s.porchDoor = 'open';
      s.porchShutters = 'closed';
      s.abuelaAt = 'inside';
      s.porchTableWater = 'shown';
      s.porchTableJuice = 'shown';
      s.porchChairEmptyGlass = 'off';
      s.porchUmbrella = 'off';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14NeedTired);
      s.mamaFrontSpot = 'mama_door_spot';
      return;
    }

    if (s.step == FamilyHouseStep.q14CheckVaso &&
        s.porchChairEmptyGlass == 'on_table' &&
        roomId == FamilyHouseBeats.frontRoomId) {
      FamilyHouseQuestHelpers.say(c, 'q14_8_u2', _mama);
      return;
    }
    if (s.step == FamilyHouseStep.q14HelloAbuela &&
        roomId == FamilyHouseBeats.frontRoomId &&
        !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      FamilyHouseTurnRunner.startPlainSlot(
        c,
        s,
        pack,
        FamilyHouseStep.q14HelloAbuela,
      );
      return;
    }

    if (s.q14DuskPausePending && roomId == FamilyHouseBeats.frontRoomId) {
      _finishQ14DuskPause(c, s);
      return;
    }

    if (s.step == FamilyHouseStep.q15CheckAbre &&
        roomId == FamilyHouseBeats.livingRoomId) {
      s.porchDoor = 'open';
      s.papaAt = 'inside';
      s.papaLivingSeatId = null;
      s.papaLivingSpot = 'mama_guide_bedroom';
      s.mamaSeatId = null;
      s.mamaSeatRoomId = null;
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15CheckSeSienta);
      FamilyHouseQuestHelpers.say(c, 'q15_2_u1', _mama, asksForAction: true);
      return;
    }

    if (s.step == FamilyHouseStep.q15NeedMessySelf &&
        roomId == FamilyHouseBeats.bathroomRoomId) {
      s.mamaSeatId = null;
      s.mamaSeatRoomId = null;
      return;
    }

    if (s.step == FamilyHouseStep.q15GoBedroom &&
        roomId == FamilyHouseBeats.bedroomRoomId) {
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15SleepBed);
      FamilyHouseQuestHelpers.say(c, 'q15_5_u1', _mama, asksForAction: true);
    }
  }

  /// Handles prop taps during Q12–Q15.
  static bool onTapProp(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId,
    String propId, {
    Rng? rng,
  }) {
    switch (s.step) {
      case FamilyHouseStep.q12GoFrontWater:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_table_water') {
            c.checked('item_water', passed: !s.helpShown);
            FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: false);
            FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12GoPatio);
            FamilyHouseQuestHelpers.say(
              c,
              'q12_2_u1',
              _mama,
              asksForAction: true,
            );
            return true;
          }
          if (propId == 'porch_table_juice') {
            return FamilyHouseQuestHelpers.sayHelp(c, s, 'q12_1_h1', _mama);
          }
        }
        return false;
      case FamilyHouseStep.q12WaterFlowers:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            propId == 'patio_flowers' &&
            s.heldItemId == 'item_water') {
          FamilyHouseQuestHelpers.clearHeld(s);
          s.porchTableWater = 'shown';
          s.patioFlowers = 'watered';
          c.heardInLine('phrase_thank_you');
          FamilyHouseQuestHelpers.say(c, 'q12_4_u1', _hermana);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12WantPlay);
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startEligeSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q12WantPlay,
            promptBeatKey: 'q12_5_u1',
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q12WantPlay:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            (propId == 'patio_ball_big' || propId == 'patio_ball_small') &&
            s.acceptingChoice) {
          return applyQ12Choice(
            c,
            s,
            'yes',
            spokenModelSuppressed: false,
            rng: rng,
          );
        }
        return false;
      case FamilyHouseStep.q12Ball1:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            (propId == 'patio_ball_big' || propId == 'patio_ball_small')) {
          return _tapBall1(c, s, propId);
        }
        return false;
      case FamilyHouseStep.q12Ball2:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            (propId == 'patio_ball_big' || propId == 'patio_ball_small')) {
          return _tapBall2(c, s, propId);
        }
        return false;
      case FamilyHouseStep.q12Ball3:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            (propId == 'patio_ball_big' || propId == 'patio_ball_small')) {
          return _tapBall3(c, s, propId);
        }
        return false;
      case FamilyHouseStep.q13WashHands:
        if (roomId == FamilyHouseBeats.bathroomRoomId &&
            propId == 'bathroom_sink') {
          s.bathroomSink = 'washing';
          FamilyHouseQuestHelpers.say(c, 'q13_2_u2', _mama);
          if (s.kitchenGuineo != 'offered') s.kitchenGuineo = 'on_table';
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13NeedHungry);
          return true;
        }
        return false;
      case FamilyHouseStep.q13TakeEat:
        if (roomId == FamilyHouseBeats.kitchenRoomId &&
            propId == 'kitchen_guineo' &&
            s.heldItemId == null &&
            s.kitchenGuineo == 'offered') {
          return _pickupKitchenGuineo(s);
        }
        return false;
      case FamilyHouseStep.q14NeedTired:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            (propId == 'porch_chair_kid' ||
                propId == 'porch_chair_mama' ||
                propId == 'porch_chair_1' ||
                propId == 'porch_chair_2')) {
          c.houseSave.markNeedProven(HouseNeedFlag.tired);
          s.playerSeatRoomId = roomId;
          s.playerSeatId =
              propId == 'porch_chair_mama' || propId == 'porch_chair_2'
              ? 'porch_chair_mama'
              : 'porch_chair_kid';
          FamilyHouseQuestHelpers.say(c, 'q14_2_u1', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckCasa);
          FamilyHouseQuestHelpers.say(
            c,
            'q14_3_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q14CheckCasa:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'ta_fh_front_house' ||
              propId == FamilyHouseBeats.shutterPropId) {
            return _passQ14CheckCasa(c, s);
          }
          if (_porchWrongPropsQ14Casa.contains(propId)) {
            return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_3_h1', _mama);
          }
        }
        return false;
      case FamilyHouseStep.q14CheckCierra:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            propId == FamilyHouseBeats.shutterPropId) {
          if (s.porchShutters == 'open') {
            FamilyHouseQuestHelpers.say(
              c,
              'q14_4_u1',
              _mama,
              asksForAction: true,
              recordOnComplete: false,
            );
            return true;
          }
          s.porchShutters = 'open';
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_4_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q14NeedThirstJuice:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_table_juice') {
            c.houseSave.markNeedProven(HouseNeedFlag.thirstJuice);
            s.porchTableJuice = 'hidden';
            c.heardInLine('phrase_thank_you');
            c.heardInLine('phrase_youre_welcome');
            FamilyHouseQuestHelpers.say(c, 'q14_6_u2', _abuela);
            FamilyHouseQuestHelpers.say(c, 'q14_6_u3', _mama);
            FamilyHouseQuestHelpers.advanceStep(
              s,
              FamilyHouseStep.q14CheckSilla,
            );
            FamilyHouseQuestHelpers.say(
              c,
              'q14_7_u1',
              _mama,
              asksForAction: true,
            );
            return true;
          }
          if (propId == 'porch_table_water') {
            return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_6_h1', _mama);
          }
        }
        return false;
      case FamilyHouseStep.q14CheckSilla:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_chair_kid' ||
              propId == 'porch_chair_mama' ||
              propId == 'porch_chair_1' ||
              propId == 'porch_chair_2') {
            c.checked('item_chair', passed: !s.helpShown);
            c.heardInLine('adv_yes');
            s.porchChairEmptyGlass = 'on_chair';
            s.porchUmbrella = 'on_chair';
            FamilyHouseQuestHelpers.say(c, 'q14_7_u2', _mama);
            FamilyHouseQuestHelpers.advanceStep(
              s,
              FamilyHouseStep.q14CheckVaso,
            );
            FamilyHouseQuestHelpers.say(
              c,
              'q14_8_u1',
              _mama,
              asksForAction: true,
            );
            return true;
          }
          if (propId == 'porch_side_table') {
            return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_7_h1', _mama);
          }
        }
        return false;
      case FamilyHouseStep.q14CheckVaso:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_chair_empty_glass') {
            s.porchChairEmptyGlass = 'on_table';
            s.porchUmbrella = 'off';
            s.mamaSeatRoomId = FamilyHouseBeats.frontRoomId;
            s.mamaSeatId = 'porch_chair_mama';
            c.checked('item_drinking_glass', passed: !s.helpShown);
            FamilyHouseQuestHelpers.say(c, 'q14_8_u2', _mama);
            return true;
          }
          if (propId == 'porch_umbrella') {
            return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_8_h1', _mama);
          }
        }
        return false;
      case FamilyHouseStep.q14CheckToma:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            propId == 'porch_side_table') {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_9_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q15CheckAbre:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            propId == FamilyHouseBeats.shutterPropId) {
          if (s.porchShutters == 'closed') {
            FamilyHouseQuestHelpers.say(
              c,
              'q15_1_u1',
              _papa,
              asksForAction: true,
              recordOnComplete: false,
            );
            return true;
          }
          s.porchShutters = 'closed';
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_1_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q15CheckSeSienta:
        if (roomId == FamilyHouseBeats.livingRoomId) {
          if (propId == 'living_chair' || propId == 'living_sofa') {
            final satOnSofa = propId == 'living_sofa';
            s.playerSeatId = satOnSofa
                ? 'living_sofa_seat'
                : 'living_chair_seat';
            s.playerSeatRoomId = FamilyHouseBeats.livingRoomId;
            c.checked('verb_sit_down', passed: !s.helpShown);
            FamilyHouseQuestHelpers.say(c, 'q15_2_u2', _mama);

            s.mamaSeatRoomId = FamilyHouseBeats.livingRoomId;
            s.mamaSeatId = satOnSofa
                ? 'living_papa_sofa_seat'
                : 'living_sofa_seat';
            FamilyHouseQuestHelpers.advanceStep(
              s,
              FamilyHouseStep.q15NeedMessySelf,
            );
            FamilyHouseQuestHelpers.say(
              c,
              'q15_3_u1',
              _mama,
              asksForAction: true,
            );
            return true;
          }
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_2_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q15NeedMessySelf:
        if (roomId == FamilyHouseBeats.bathroomRoomId &&
            propId == 'bathroom_sink') {
          c.houseSave.markNeedProven(HouseNeedFlag.messySelf);
          s.bathroomSink = 'washing';
          FamilyHouseQuestHelpers.say(c, 'q15_3_u2', _mama);
          s.papaLivingSpot = 'papa_spot';
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15GoBedroom);
          FamilyHouseQuestHelpers.say(
            c,
            'q15_4_u1',
            _mama,
            asksForAction: true,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q15SleepBed:
        if (roomId == FamilyHouseBeats.bedroomRoomId &&
            propId == 'bedroom_bed') {
          s.bedroomBed = 'tucked_in';
          s.playerSeatId = 'bedroom_bed_seat';
          s.playerSeatRoomId = FamilyHouseBeats.bedroomRoomId;
          s.pendingSleepFromDay = c.world.townDay;
          FamilyHouseQuestHelpers.say(
            c,
            FamilyHouseBeats.bedtimeGoodnightBeatKey,
            _mama,
          );
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  /// Handles doorway taps during Q12–Q15.
  static bool onTapDoor(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId,
    String doorwayId,
  ) {
    if (roomId == FamilyHouseBeats.frontRoomId &&
        doorwayId == 'door_to_living') {
      if (s.step == FamilyHouseStep.q14CheckCasa) {
        return _passQ14CheckCasa(c, s);
      }
      if (s.step == FamilyHouseStep.q14CheckCierra) {
        s.porchDoor = 'closed';
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        c.checked('verb_close', passed: !s.helpShown);
        FamilyHouseQuestHelpers.say(c, 'q14_4_u2', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14HelloAbuela);
        s.introSpokenForStep = true;
        FamilyHouseTurnRunner.startPlainSlot(
          c,
          s,
          pack,
          FamilyHouseStep.q14HelloAbuela,
        );
        return true;
      }
      if (s.step == FamilyHouseStep.q15CheckAbre) {
        if (s.porchDoor != 'open') {
          c.checked('verb_open', passed: !s.helpShown);
          s.waitingForOpenPraise = true;
          s.porchDoor = 'open';
          s.papaAt = 'inside';
          s.doorMode = HouseDoorMode.guided;
          s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
          FamilyHouseQuestHelpers.say(c, 'q15_1_u2', _papa);
          return true;
        }
        c.enterDoor(doorwayId);
        return true;
      }
      if (s.step == FamilyHouseStep.q12GoPatio ||
          s.step == FamilyHouseStep.q12GoFrontWater) {
        c.enterDoor(doorwayId);
        return true;
      }
    }

    final expectedRoom = switch (s.step) {
      FamilyHouseStep.q12GoFrontWater => FamilyHouseBeats.frontRoomId,
      FamilyHouseStep.q12GoPatio => FamilyHouseBeats.patioRoomId,
      FamilyHouseStep.q13GoBath ||
      FamilyHouseStep.q15NeedMessySelf => FamilyHouseBeats.bathroomRoomId,
      FamilyHouseStep.q13NeedHungry => FamilyHouseBeats.kitchenRoomId,
      FamilyHouseStep.q14GoFront => FamilyHouseBeats.frontRoomId,
      FamilyHouseStep.q15GoBedroom => FamilyHouseBeats.bedroomRoomId,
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
    if (s.step == FamilyHouseStep.q12GoFrontWater) {
      return FamilyHouseQuestHelpers.sayHelp(c, s, 'q12_1_h2', _mama);
    }
    if (s.step == FamilyHouseStep.q13NeedHungry) {
      return FamilyHouseQuestHelpers.sayHelp(c, s, 'q13_3_h1', _mama);
    }
    if (s.step == FamilyHouseStep.q15NeedMessySelf) {
      return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_3_h1', _mama);
    }
    return true;
  }

  /// Handles NPC taps during Q12–Q15.
  static bool onTapNpc(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String roomId,
    String npcId, {
    Rng? rng,
  }) {
    switch (s.step) {
      case FamilyHouseStep.q12MeetSofia:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            npcId == _hermana &&
            !s.introSpokenForStep) {
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q12MeetSofia,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q12Goodbye:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            npcId == _hermana &&
            !s.introSpokenForStep) {
          s.introSpokenForStep = true;
          FamilyHouseTurnRunner.startPlainSlot(
            c,
            s,
            pack,
            FamilyHouseStep.q12Goodbye,
          );
          return true;
        }
        return false;
      case FamilyHouseStep.q13TakeEat:
        if (roomId == FamilyHouseBeats.kitchenRoomId &&
            npcId == _abuela &&
            s.heldItemId == null &&
            s.kitchenGuineo == 'offered') {
          return _pickupKitchenGuineo(s);
        }
        return false;
      case FamilyHouseStep.q14CheckToma:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            (npcId == _mama || npcId == _abuela)) {
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_9_h1', _mama);
        }
        return false;
      case FamilyHouseStep.q14AbuelaRests:
        if (roomId == FamilyHouseBeats.frontRoomId &&
            npcId == _abuela &&
            !s.introSpokenForStep) {
          s.introSpokenForStep = true;
          c.heardInLine('phrase_goodbye');
          FamilyHouseQuestHelpers.say(
            c,
            FamilyHouseBeats.abuelaDuskGoodbyeBeatKey,
            _abuela,
          );
          return true;
        }
        return false;
      default:
        return false;
    }
  }

  /// Consumes held guineo (`q13TakeEat`) or water (`q14CheckToma`).
  static bool useHeldItem(RoomCtx c, FamilyHouseState s, TownPack pack) {
    if (s.step == FamilyHouseStep.q13TakeEat && s.heldItemId == 'item_banana') {
      FamilyHouseQuestHelpers.clearHeld(s);
      s.kitchenGuineo = 'eaten';
      s.q13PostEatLinesPending = true;
      _runQ13PostEat(c, s, pack);
      return true;
    }
    if (s.step == FamilyHouseStep.q14CheckToma &&
        s.heldItemId == 'item_water') {
      FamilyHouseQuestHelpers.clearHeld(s);
      s.porchTableWater = 'shown';
      c.checked('verb_drink_take', passed: !s.helpShown);
      FamilyHouseQuestHelpers.say(c, 'q14_9_u2', _mama);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14AbuelaRests);
      FamilyHouseQuestHelpers.say(c, 'q14_10_u1', _mama, asksForAction: true);
      return true;
    }
    return false;
  }

  /// Applies `yes`/`no` outcome on `q12WantPlay` (`S11`).
  static bool applyQ12Choice(
    RoomCtx c,
    FamilyHouseState s,
    String optionId, {
    required bool spokenModelSuppressed,
    Rng? rng,
  }) {
    if (s.step != FamilyHouseStep.q12WantPlay) return false;
    FamilyHouseStage.clearTurnFlags(s);
    if (optionId == 'yes') {
      s.q12ChosePlay = true;
      if (s.q12Draw == null) {
        final roll = (rng?.next() ?? 0.0).clamp(0.0, 0.999999);
        s.q12Draw = _q12DrawOptions[(roll * _q12DrawOptions.length).floor()];
        s.patioBallsSwapped = (rng?.next() ?? 0.0) < 0.5;
      }
      if (!spokenModelSuppressed) {
        FamilyHouseQuestHelpers.say(c, 'q12_5_u2', _mama);
      }
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12Ball1);
      final askBig = s.q12Draw!.startsWith('G');
      FamilyHouseQuestHelpers.say(
        c,
        askBig ? 'q12_6_u1' : 'q12_6_u2',
        _hermana,
        asksForAction: true,
      );
      return true;
    }
    if (optionId == 'no') {
      s.q12ChosePlay = false;
      if (!spokenModelSuppressed) {
        FamilyHouseQuestHelpers.say(c, 'q12_5_u3', _mama);
      }
      FamilyHouseQuestHelpers.say(c, 'q12_5_u4', _hermana);
      s.patioBallBig = 'bouncing';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12SofiaPlays);
      s.introSpokenForStep = true;
      FamilyHouseQuestHelpers.say(c, 'q12_9_u1', _hermana);
      return true;
    }
    return false;
  }

  /// Handles idle/check timeouts during Q12–Q15.
  static bool onCheckTimeout(RoomCtx c, FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q12SofiaPlays && s.q12PlayPausePending) {
      s.q12PlayPausePending = false;
      s.patioBallBig = 'idle';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12Goodbye);
      return true;
    }
    if (s.step == FamilyHouseStep.q14AbuelaRests && s.q14DuskPausePending) {
      _finishQ14DuskPause(c, s);
      return true;
    }
    switch (s.step) {
      case FamilyHouseStep.q12GoFrontWater:
        if (roomId != FamilyHouseBeats.frontRoomId) {
          s.doorMode = HouseDoorMode.guided;
          s.doorWasHelped = true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q12_1_h2', _mama);
      case FamilyHouseStep.q13NeedHungry:
        if (roomId != FamilyHouseBeats.kitchenRoomId) {
          s.doorMode = HouseDoorMode.guided;
          s.doorWasHelped = true;
        }
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q13_3_h1', _mama);
      case FamilyHouseStep.q14NeedTired:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_2_h1', _mama);
      case FamilyHouseStep.q14CheckCasa:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_3_h1', _mama);
      case FamilyHouseStep.q14CheckCierra:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_4_h2', _mama);
      case FamilyHouseStep.q14NeedThirstJuice:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_6_h1', _mama);
      case FamilyHouseStep.q14CheckSilla:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_7_h1', _mama);
      case FamilyHouseStep.q14CheckVaso:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_8_h1', _mama);
      case FamilyHouseStep.q14CheckToma:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q14_9_h2', _mama);
      case FamilyHouseStep.q15CheckAbre:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_1_h1', _mama);
      case FamilyHouseStep.q15CheckSeSienta:
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_2_h1', _mama);
      case FamilyHouseStep.q15NeedMessySelf:
        if (roomId == FamilyHouseBeats.bathroomRoomId) {
          s.q15SinkHelpShown = true;
          return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_3_h2', _mama);
        }
        s.doorMode = HouseDoorMode.guided;
        s.doorWasHelped = true;
        return FamilyHouseQuestHelpers.sayHelp(c, s, 'q15_3_h1', _mama);
      default:
        return false;
    }
  }

  /// Beat-start hooks for `q13_4_u4` (N62 Abuela seated, bunch 0).
  static void onBeatStart(FamilyHouseState s, String lineKey) {
    if (lineKey == FamilyHouseBeats.abuelaKitchenSitBeatKey &&
        s.step == FamilyHouseStep.q13TakeEat) {
      s.abuelaKitchenSeated = true;
      s.guineoBunch = 0;
    }
  }

  /// Beat-complete sequencing for Q12–Q15.
  static bool onBeatComplete(RoomCtx c, FamilyHouseState s, String lineKey) {
    if (lineKey == 'q14_8_u2' &&
        s.step == FamilyHouseStep.q14CheckVaso &&
        s.porchChairEmptyGlass == 'on_table') {
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckToma);
      FamilyHouseQuestHelpers.holdPorchWater(s, canDrink: true);
      s.badgePulseShown = true;
      FamilyHouseQuestHelpers.say(c, 'q14_9_u1', _mama, asksForAction: true);
      return true;
    }
    if (lineKey == 'q15_1_u2' &&
        s.step == FamilyHouseStep.q15CheckAbre &&
        s.porchDoor == 'open' &&
        s.waitingForOpenPraise) {
      s.waitingForOpenPraise = false;
      c.enterDoor('door_to_living');
      return true;
    }
    if (lineKey == 'q12_3_u3' &&
        s.step == FamilyHouseStep.q12MeetSofia &&
        !s.turnActive) {
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12WaterFlowers);
      return true;
    }
    if (lineKey == 'q12_9_u1' && s.step == FamilyHouseStep.q12SofiaPlays) {
      s.q12PlayPausePending = true;
      return true;
    }
    if (lineKey == 'q12_10_u3' &&
        s.step == FamilyHouseStep.q12Goodbye &&
        !s.turnActive) {
      FamilyHouseQuestHelpers.completeQuest(c, s, 12);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13GoBath);
      FamilyHouseQuestHelpers.say(c, 'q13_1_u1', _mama, asksForAction: true);
      return true;
    }
    if (lineKey == 'q13_2_u2') {
      s.bathroomSink = 'idle';
      return true;
    }
    if (lineKey == 'q15_3_u2') {
      s.bathroomSink = 'idle';
      return true;
    }
    if (lineKey == FamilyHouseBeats.abuelaKitchenSitBeatKey &&
        s.step == FamilyHouseStep.q13TakeEat &&
        !s.turnActive) {
      s.q13PostEatLinesPending = false;
      s.abuelaKitchenSeated = true;
      s.guineoBunch = 0;
      FamilyHouseQuestHelpers.completeQuest(c, s, 13);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14GoFront);
      FamilyHouseQuestHelpers.say(c, 'q14_1_u1', _mama, asksForAction: true);
      return true;
    }
    if (lineKey == 'q14_5_u4' &&
        s.step == FamilyHouseStep.q14HelloAbuela &&
        !s.turnActive) {
      FamilyHouseQuestHelpers.advanceStep(
        s,
        FamilyHouseStep.q14NeedThirstJuice,
      );
      FamilyHouseQuestHelpers.say(c, 'q14_6_u1', _abuela, asksForAction: true);
      return true;
    }
    if (lineKey == FamilyHouseBeats.abuelaDuskGoodbyeBeatKey &&
        s.step == FamilyHouseStep.q14AbuelaRests) {
      s.abuelaAt = 'inside';
      s.eveningLight = true;
      s.q14DuskPausePending = true;
      return true;
    }
    if (lineKey == FamilyHouseBeats.bedtimeGoodnightBeatKey &&
        s.step == FamilyHouseStep.q15SleepBed) {
      s.pendingSleepFromDay ??= c.world.townDay;
      c.sleepAtHome();
      return true;
    }
    return false;
  }

  /// Finalizes `q15SleepBed` -> `q15Done` once sleep advances the day.
  static bool onSleepLanded(RoomCtx c, FamilyHouseState s) {
    if (s.pendingSleepFromDay == null &&
        s.step != FamilyHouseStep.q15SleepBed) {
      return false;
    }
    if (s.pendingSleepFromDay != null &&
        c.world.townDay <= s.pendingSleepFromDay!) {
      return false;
    }
    s.pendingSleepFromDay = null;
    s.dimmed = false;
    s.eveningLight = false;
    s.bedroomBed = 'made';
    s.playerSeatId = null;
    s.playerSeatRoomId = null;
    s.mamaSeatId = null;
    s.mamaSeatRoomId = null;
    s.papaLivingSeatId = null;
    s.lapRunning = false;
    s.firstHouseVisitDone = true;
    FamilyHouseQuestHelpers.completeQuest(c, s, 15);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15Done);
    return true;
  }

  static bool _passQ14CheckCasa(RoomCtx c, FamilyHouseState s) {
    c.checked('item_house', passed: !s.helpShown);
    c.heardInLine('adv_yes');
    FamilyHouseQuestHelpers.say(c, 'q14_3_u2', _mama);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckCierra);
    FamilyHouseQuestHelpers.say(c, 'q14_4_u1', _mama, asksForAction: true);
    return true;
  }

  static void _runQ13PostEat(RoomCtx c, FamilyHouseState s, TownPack pack) {
    FamilyHouseQuestHelpers.say(c, 'q13_4_u1', _abuela);
    s.introSpokenForStep = true;
    FamilyHouseTurnRunner.startPlainSlot(
      c,
      s,
      pack,
      FamilyHouseStep.q13TakeEat,
      playLeadIn: false,
      afterLineKey: 'q13_4_u1',
    );
  }

  static bool _pickupKitchenGuineo(FamilyHouseState s) {
    s.abuelaHeldItemId = null;
    s.kitchenGuineo = 'held';
    s.heldItemId = 'item_banana';
    s.heldPropId = 'item_banana';
    s.heldCanDrink = true;
    s.badgePulseShown = true;
    return true;
  }

  static void _finishQ14DuskPause(RoomCtx c, FamilyHouseState s) {
    s.q14DuskPausePending = false;
    s.abuelaAt = 'inside';
    s.porchShutters = 'open';
    s.eveningLight = true;
    s.papaAt = 'inside';
    FamilyHouseQuestHelpers.completeQuest(c, s, 14);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15CheckAbre);
    FamilyHouseQuestHelpers.say(c, 'q15_1_u1', _papa, asksForAction: true);
  }

  static bool _bothRecorded(RoomCtx c, String round) {
    final pack = c.world.pack;
    final recorded = pack.recordedClipIds;
    return recorded != null &&
        ['u1', 'u2'].every(
          (suffix) => pack.dialogueRules.any(
            (rule) =>
                rule.criteria['quest'] == FamilyHouseBeats.questGroupKey &&
                rule.criteria['beat'] == '${round}_$suffix' &&
                recorded.contains(rule.clipId),
          ),
        );
  }

  static bool _tapBall1(RoomCtx c, FamilyHouseState s, String propId) {
    final draw = s.q12Draw ?? 'GP';
    final askBig = draw.startsWith('G');
    final expectedProp = askBig ? 'patio_ball_big' : 'patio_ball_small';
    final expectedItem = askBig ? 'adj_big' : 'adj_small';
    if (propId == expectedProp) {
      if (!s.q12Ball1WrongCancelled && _bothRecorded(c, 'q12_6')) {
        c.checked(expectedItem, passed: !s.helpShown);
      }
      c.heardInLine('verb_knock');
      FamilyHouseQuestHelpers.say(
        c,
        askBig ? 'q12_6_u3' : 'q12_6_u4',
        _hermana,
      );
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12Ball2);
      final askBig2 = draw.length > 1 && draw[1] == 'G';
      FamilyHouseQuestHelpers.say(
        c,
        askBig2 ? 'q12_7_u1' : 'q12_7_u2',
        _hermana,
        asksForAction: true,
      );
      return true;
    }
    s.q12Ball1WrongCancelled = true;
    s.q12Ball2WrongCancelled = true;
    c.cancelCheckForQuest('adj_big');
    c.cancelCheckForQuest('adj_small');
    return FamilyHouseQuestHelpers.sayHelp(
      c,
      s,
      askBig ? 'q12_6_h1' : 'q12_6_h2',
      _hermana,
    );
  }

  static bool _tapBall2(RoomCtx c, FamilyHouseState s, String propId) {
    final draw = s.q12Draw ?? 'GP';
    final askBig = draw.length > 1 && draw[1] == 'G';
    final expectedProp = askBig ? 'patio_ball_big' : 'patio_ball_small';
    final expectedItem = askBig ? 'adj_big' : 'adj_small';
    final sameSizeAsRound1 = draw.length > 1 && draw[0] == draw[1];
    if (propId == expectedProp) {
      if (!sameSizeAsRound1 &&
          !s.q12Ball2WrongCancelled &&
          _bothRecorded(c, 'q12_7')) {
        c.checked(expectedItem, passed: !s.helpShown);
      }
      FamilyHouseQuestHelpers.say(
        c,
        askBig ? 'q12_7_u3' : 'q12_7_u4',
        _hermana,
      );
      if (sameSizeAsRound1) {
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12Ball3);
        final askSmall3 = draw == 'GG';
        FamilyHouseQuestHelpers.say(
          c,
          askSmall3 ? 'q12_8_u1' : 'q12_8_u2',
          _hermana,
          asksForAction: true,
        );
      } else {
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12Goodbye);
      }
      return true;
    }
    s.q12Ball2WrongCancelled = true;
    c.cancelCheckForQuest(expectedItem);
    return FamilyHouseQuestHelpers.sayHelp(
      c,
      s,
      askBig ? 'q12_7_h1' : 'q12_7_h2',
      _hermana,
    );
  }

  static bool _tapBall3(RoomCtx c, FamilyHouseState s, String propId) {
    final askSmall3 = s.q12Draw == 'GG';
    final expectedProp = askSmall3 ? 'patio_ball_small' : 'patio_ball_big';
    if (propId == expectedProp) {
      FamilyHouseQuestHelpers.say(
        c,
        askSmall3 ? 'q12_8_u3' : 'q12_8_u4',
        _hermana,
      );
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12Goodbye);
      return true;
    }
    return FamilyHouseQuestHelpers.sayHelp(
      c,
      s,
      askSmall3 ? 'q12_8_h1' : 'q12_8_h2',
      _hermana,
    );
  }
}
