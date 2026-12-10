import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';

/// Quests 12–15 (cross-room patio, bathroom wash, porch return & bedtime).
abstract final class FamilyHouseQuestsHouseEnd {
  static const _mama = FamilyHouseBeats.companionMamaId;
  static const _abuela = FamilyHouseBeats.guestAbuelaId;
  static const _hermana = FamilyHouseBeats.guestHermanaId;

  /// Updates seat tracking and flips unhelped door guidance on wrong rooms.
  static void prepareRoomEntry(RoomCtx c, FamilyHouseState s, String roomId) {
    final prevRoom = s.lastEnteredRoomId;
    s.lastEnteredRoomId = roomId;
    if (s.playerSeatRoomId != roomId) {
      s.playerSeatId = null;
      s.playerSeatRoomId = null;
    }
    if (s.doorMode == HouseDoorMode.unhelped &&
        s.doorTargetRoomId != null &&
        prevRoom != null &&
        prevRoom != roomId &&
        roomId != s.doorTargetRoomId &&
        !HouseFloorPlanGraph.isOnShortestPath(
          prevRoom,
          roomId,
          s.doorTargetRoomId!,
        )) {
      onWrongRoomEntered(c, s, roomId);
    }
  }

  static void onEnterRoom(RoomCtx c, FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q12GoFrontWater &&
        roomId == FamilyHouseBeats.frontRoomId) {
      s.doorMode = HouseDoorMode.quiet;
      s.doorTargetRoomId = null;
      s.helpShown = false;
      return;
    }

    if (s.step == FamilyHouseStep.q12GoPatio) {
      if (roomId == FamilyHouseBeats.livingRoomId) {
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.patioRoomId;
        if (!s.introSpokenForStep) {
          s.introSpokenForStep = true;
          FamilyHouseQuestHelpers.say(c, 'q12_12_2_u1', _mama, asks: true);
        }
      } else if (roomId == FamilyHouseBeats.patioRoomId) {
        s.doorMode = HouseDoorMode.quiet;
        s.doorTargetRoomId = null;
        s.patioFlowers = 'thirsty';
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12SayHolaSofia);
        FamilyHouseQuestHelpers.say(c, 'q12_12_3_u1', _hermana, asks: true);
      }
      return;
    }

    if (s.step == FamilyHouseStep.q13GoBath) {
      if (roomId == FamilyHouseBeats.livingRoomId) {
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
        if (!s.introSpokenForStep) {
          s.introSpokenForStep = true;
          FamilyHouseQuestHelpers.say(c, 'q13_13_2_u1', _mama, asks: true);
        }
      } else if (roomId == FamilyHouseBeats.bathroomRoomId) {
        s.doorMode = HouseDoorMode.quiet;
        s.doorTargetRoomId = null;
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13WashHands);
        FamilyHouseQuestHelpers.say(c, 'q13_13_3_u1', _mama, asks: true);
      }
      return;
    }

    if (s.step == FamilyHouseStep.q13NeedHungry &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      s.doorMode = HouseDoorMode.quiet;
      s.doorTargetRoomId = null;
      s.kitchenGuineo = 'on_table';
      return;
    }

    if (s.step == FamilyHouseStep.q14GoFront &&
        roomId == FamilyHouseBeats.frontRoomId) {
      s.doorMode = HouseDoorMode.quiet;
      s.doorTargetRoomId = null;
      s.porchDoor = 'open';
      s.porchShutters = 'closed';
      s.abuelaAt = 'inside';
      s.porchUmbrella = 'on_chair';
      s.porchChairEmptyGlass = 'on_chair';
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14NeedTired);
      return;
    }

    if (s.step == FamilyHouseStep.q15NeedMessySelf &&
        roomId == FamilyHouseBeats.bathroomRoomId) {
      s.doorMode = HouseDoorMode.quiet;
      s.doorTargetRoomId = null;
      return;
    }

    if (s.step == FamilyHouseStep.q15GoBedroom) {
      if (roomId == FamilyHouseBeats.livingRoomId) {
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.bedroomRoomId;
        if (!s.introSpokenForStep) {
          s.introSpokenForStep = true;
          FamilyHouseQuestHelpers.say(c, 'q15_15_2_u1', _mama, asks: true);
        }
      } else if (roomId == FamilyHouseBeats.bedroomRoomId) {
        s.doorMode = HouseDoorMode.quiet;
        s.doorTargetRoomId = null;
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15SleepBed);
        FamilyHouseQuestHelpers.say(c, 'q15_15_3_u1', _mama, asks: true);
      }
    }
  }

  static void onWrongRoomEntered(
    RoomCtx c,
    FamilyHouseState s,
    String enteredRoomId,
  ) {
    if (s.doorMode != HouseDoorMode.unhelped || s.doorTargetRoomId == null) {
      return;
    }
    s.doorMode = HouseDoorMode.guided;
    s.doorWasHelped = true;
    switch (s.step) {
      case FamilyHouseStep.q12GoFrontWater:
        FamilyHouseQuestHelpers.say(c, 'q12_12_1_u1', _mama, asks: true);
      case FamilyHouseStep.q13NeedHungry:
        FamilyHouseQuestHelpers.say(
          c,
          'q13_13_4_if_8_s_with_no_step_toward_a_door_on_the_way_or_a_wrong_room',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q14GoFront:
        FamilyHouseQuestHelpers.say(c, 'q14_14_1_u1', _mama, asks: true);
      case FamilyHouseStep.q15NeedMessySelf:
        FamilyHouseQuestHelpers.say(
          c,
          'q15_15_1_if_8_s_with_no_step_toward_a_door_on_the_way',
          _mama,
          asks: true,
        );
      default:
        break;
    }
  }

  static bool onSpeech(
    RoomCtx c,
    FamilyHouseState s, {
    required String transcript,
    required bool recognized,
    required bool spokenByMic,
  }) {
    final pack = c.world.pack;
    switch (s.step) {
      case FamilyHouseStep.q12SayHolaSofia:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_hello',
            )) {
          if (c.wordPhase('phrase_hello') == WordPhase.check) {
            c.checked('phrase_hello', passed: false);
          }
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(c, 'q12_12_3_u1', _hermana, asks: true);
          return false;
        }
        if (c.wordPhase('phrase_hello') == WordPhase.check) {
          c.checked('phrase_hello', passed: true, spoken: spokenByMic);
        }
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12CheckSi);
        FamilyHouseQuestHelpers.say(c, 'q12_12_4_u1', _hermana, asks: true);
        return true;

      case FamilyHouseStep.q12CheckSi:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(pack, transcript, 'adv_yes')) {
          c.checked('adv_yes', passed: false);
          s.q12SiMissed = true;
          c.cancelCheckForQuest('adv_no');
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q12_12_4_if_says_no_or_silent_5_s',
            _hermana,
            asks: true,
          );
          return false;
        }
        c.checked('adv_yes', passed: true, spoken: spokenByMic);
        FamilyHouseQuestHelpers.say(c, 'q12_12_4_u2', _hermana);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12WaterFlowers);
        return true;

      case FamilyHouseStep.q12CheckNo:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(pack, transcript, 'adv_no')) {
          if (!s.q12SiMissed) c.checked('adv_no', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q12_12_6_if_says_s_or_silent_5_s',
            _hermana,
            asks: true,
          );
          return false;
        }
        if (!s.q12SiMissed) {
          c.checked('adv_no', passed: true, spoken: spokenByMic);
        }
        FamilyHouseQuestHelpers.say(c, 'q12_12_6_u2', _hermana);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12CheckBall1);
        FamilyHouseQuestHelpers.say(
          c,
          s.q12SwapSmallFirst ? 'q12_12_8_u1' : 'q12_12_7_u1',
          _hermana,
          asks: true,
        );
        return true;

      case FamilyHouseStep.q12CheckAdios:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_goodbye',
            )) {
          c.checked('phrase_goodbye', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q12_12_9_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('phrase_goodbye', passed: true, spoken: spokenByMic);
        s.hermanaBackTurned = false;
        s.q12SwapSmallFirst = !s.q12SwapSmallFirst;
        FamilyHouseQuestHelpers.say(c, 'q12_12_9_u2', _hermana);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          12,
          FamilyHouseStep.q13GoBath,
        );
        s.doorMode = HouseDoorMode.quiet;
        s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
        FamilyHouseQuestHelpers.say(c, 'q13_13_1_u1', _mama, asks: true);
        return true;

      default:
        return false;
    }
  }

  static bool onTapDoor(
    RoomCtx c,
    FamilyHouseState s,
    String roomId,
    String doorwayId,
  ) {
    if (s.step == FamilyHouseStep.q14CheckCierra &&
        roomId == FamilyHouseBeats.frontRoomId &&
        doorwayId == 'door_to_living') {
      s.porchDoor = 'closed';
      c.checked('verb_close', passed: true);
      FamilyHouseQuestHelpers.say(c, 'q14_14_3_u2', _mama);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckCasa);
      FamilyHouseQuestHelpers.say(c, 'q14_14_4_u1', _mama, asks: true);
      return true;
    }
    if (s.step == FamilyHouseStep.q14CheckCasa &&
        roomId == FamilyHouseBeats.frontRoomId &&
        doorwayId == 'door_to_living') {
      FamilyHouseQuestHelpers.say(
        c,
        'q14_14_4_if_door_or_window',
        _mama,
        asks: true,
      );
      return false;
    }
    if (s.step == FamilyHouseStep.q14CheckSeSienta &&
        roomId == FamilyHouseBeats.frontRoomId) {
      return _missSeSienta(c, s);
    }

    if (roomId == FamilyHouseBeats.frontRoomId &&
        doorwayId == 'door_to_living' &&
        s.step == FamilyHouseStep.q15NeedMessySelf) {
      s.porchDoor = 'open';
      c.enterDoor(doorwayId);
      return true;
    }

    if (doorwayId == 'exit_to_town_map') return false;
    c.enterDoor(doorwayId);
    return true;
  }

  static bool onTapProp(
    RoomCtx c,
    FamilyHouseState s,
    String roomId,
    String propId,
  ) {
    if (roomId == FamilyHouseBeats.frontRoomId &&
        propId == 'door_to_living' &&
        (s.step == FamilyHouseStep.q14CheckCierra ||
            s.step == FamilyHouseStep.q14CheckCasa ||
            s.step == FamilyHouseStep.q14CheckSeSienta)) {
      return onTapDoor(c, s, roomId, propId);
    }
    if (s.step == FamilyHouseStep.q14CheckSeSienta &&
        roomId == FamilyHouseBeats.frontRoomId) {
      return _missSeSienta(c, s);
    }
    if (s.step == FamilyHouseStep.q14CheckCasa &&
        roomId == FamilyHouseBeats.frontRoomId) {
      if (propId == 'ta_fh_front_house') {
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.abuelaSpot = 'abuela_window_spot';
        c.checked('item_house', passed: true);
        FamilyHouseQuestHelpers.say(c, 'q14_14_4_u2', _abuela);
        FamilyHouseQuestHelpers.advanceStep(
          s,
          FamilyHouseStep.q14NeedThirstJuice,
        );
        return true;
      }
      if (propId == 'porch_shutters') {
        FamilyHouseQuestHelpers.say(
          c,
          'q14_14_4_if_door_or_window',
          _mama,
          asks: true,
        );
        return false;
      }
      c.checked('item_house', passed: false);
      s.helpShown = true;
      FamilyHouseQuestHelpers.say(
        c,
        'q14_14_4_if_wrong_prop',
        _mama,
        asks: true,
      );
      return false;
    }

    if (s.step == FamilyHouseStep.q14CheckSilla &&
        roomId == FamilyHouseBeats.frontRoomId) {
      if (propId == 'porch_side_table') {
        if (!s.q14ChairHelped) c.checked('item_chair', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q14_14_6_if_taps_the_table',
          _mama,
          asks: true,
        );
        return false;
      }
      if (propId == 'plant_big_planter' ||
          propId == 'plant_small_pot_1' ||
          propId == 'plant_small_pot_2' ||
          propId == 'plant_window_box') {
        if (!s.q14ChairHelped) c.checked('item_chair', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(c, 'q14_14_6_u1', _mama, asks: true);
        return false;
      }
      return false;
    }

    switch (s.step) {
      case FamilyHouseStep.q12GoFrontWater:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_water_glass_full') {
            s.setHeld(
              itemId: 'item_water',
              propId: 'porch_water_glass_full',
              liquidId: 'water',
              canDrink: false,
            );
            c.checked('item_water', passed: true);
            s.doorMode = HouseDoorMode.quiet;
            s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
            FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12GoPatio);
            return true;
          }
          if (propId == 'porch_juice_glass_full') {
            s.clearHeld();
            c.checked('item_water', passed: false);
            s.helpShown = true;
            FamilyHouseQuestHelpers.say(
              c,
              'q12_12_1_if_picks_the_juice',
              _mama,
              asks: true,
            );
            return false;
          }
        }

      case FamilyHouseStep.q12WaterFlowers:
        if (propId == 'patio_flowers' && s.heldItemId == 'item_water') {
          s.clearHeld();
          s.patioFlowers = 'watered';
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12CheckNo);
          FamilyHouseQuestHelpers.say(c, 'q12_12_6_u1', _hermana, asks: true);
          return true;
        }

      case FamilyHouseStep.q12CheckBall1:
        return _tapBall(c, s, propId, isFirst: true);

      case FamilyHouseStep.q12CheckBall2:
        return _tapBall(c, s, propId, isFirst: false);

      case FamilyHouseStep.q13WashHands:
        if (propId == 'bathroom_sink') {
          s.bathroomSink = 'washing';
          s.kitchenGuineo = 'on_table';
          FamilyHouseQuestHelpers.say(c, 'q13_13_3_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q13NeedHungry);
          s.doorMode = HouseDoorMode.unhelped;
          s.doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
          s.doorWasHelped = false;
          return true;
        }

      case FamilyHouseStep.q13NeedHungry:
        if (propId == 'kitchen_guineo' && s.kitchenGuineo == 'on_table') {
          s.kitchenGuineo = 'held';
          s.setHeld(itemId: 'item_banana', propId: 'kitchen_guineo');
          return true;
        }

      case FamilyHouseStep.q14CheckCierra:
        if (propId == 'porch_shutters') {
          c.checked('verb_close', passed: false);
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q14_14_3_if_taps_the_window',
            _mama,
            asks: true,
          );
          return false;
        }

      case FamilyHouseStep.q14NeedThirstJuice:
        if (propId == 'porch_juice_glass_full') {
          s.setHeld(
            itemId: 'item_juice',
            propId: 'porch_juice_glass_full',
            liquidId: 'juice',
            canDrink: false,
          );
          return true;
        }
        if (propId == 'porch_water_glass_full') {
          s.setHeld(
            itemId: 'item_water',
            propId: 'porch_water_glass_full',
            liquidId: 'water',
            canDrink: false,
          );
          return true;
        }

      case FamilyHouseStep.q14CheckVaso:
        if (propId == 'porch_chair_empty_glass' &&
            s.porchChairEmptyGlass == 'on_chair') {
          s.porchChairEmptyGlass = 'picked_up';
          s.setHeld(
            itemId: 'item_drinking_glass',
            propId: 'porch_chair_empty_glass',
          );
          c.checked('item_drinking_glass', passed: true);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q14PutGlassTable,
          );
          return true;
        }
        if (propId == 'porch_umbrella') {
          c.checked('item_drinking_glass', passed: false);
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q14_14_7_if_taps_the_umbrella',
            _mama,
            asks: true,
          );
          return false;
        }

      case FamilyHouseStep.q14PutGlassTable:
        if (propId == 'porch_side_table' &&
            s.heldItemId == 'item_drinking_glass') {
          return _completePutGlassTable(c, s);
        }

      case FamilyHouseStep.q15NeedMessySelf:
        if (propId == 'bathroom_sink' &&
            roomId == FamilyHouseBeats.bathroomRoomId) {
          s.bathroomSink = 'washing';
          if (!s.doorWasHelped) {
            c.houseSave.markNeedProven(HouseNeedFlag.messySelf);
          }
          FamilyHouseQuestHelpers.say(c, 'q15_15_1_u1', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q15GoBedroom);
          s.doorMode = HouseDoorMode.quiet;
          s.doorTargetRoomId = FamilyHouseBeats.bedroomRoomId;
          return true;
        }

      case FamilyHouseStep.q15SleepBed:
        if (propId == 'bedroom_bed') {
          return _completeSleepBed(c, s);
        }

      default:
        break;
    }
    return false;
  }

  static bool _tapBall(
    RoomCtx c,
    FamilyHouseState s,
    String propId, {
    required bool isFirst,
  }) {
    final askBig = isFirst ? !s.q12SwapSmallFirst : s.q12SwapSmallFirst;
    final expectedProp = askBig ? 'patio_ball_big' : 'patio_ball_small';
    final expectedWord = askBig ? 'adj_big' : 'adj_small';
    final otherWord = askBig ? 'adj_small' : 'adj_big';
    if (propId == expectedProp) {
      if (askBig) {
        s.patioBallBig = 'bouncing';
      } else {
        s.patioBallSmall = 'bouncing';
      }
      if (isFirst || !s.q12FirstBallMissed) {
        c.checked(expectedWord, passed: true);
      }
      final confirmLine = askBig ? 'q12_12_7_u2' : 'q12_12_8_u2';
      FamilyHouseQuestHelpers.say(c, confirmLine, _hermana);
      if (isFirst) {
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12CheckBall2);
        final nextPrompt = askBig ? 'q12_12_8_u1' : 'q12_12_7_u1';
        FamilyHouseQuestHelpers.say(c, nextPrompt, _hermana, asks: true);
      } else {
        s.hermanaBackTurned = true;
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q12CheckAdios);
        FamilyHouseQuestHelpers.say(c, 'q12_12_9_u1', _hermana, asks: true);
      }
      return true;
    }
    if (propId == 'patio_ball_big' || propId == 'patio_ball_small') {
      if (isFirst || !s.q12FirstBallMissed) {
        c.checked(expectedWord, passed: false);
      }
      if (isFirst) {
        s.q12FirstBallMissed = true;
        c.cancelCheckForQuest(otherWord);
      }
      s.helpShown = true;
      final redirect = askBig
          ? 'q12_12_7_if_taps_the_small_ball'
          : 'q12_12_8_if_taps_the_big_ball';
      FamilyHouseQuestHelpers.say(c, redirect, _hermana, asks: true);
      return false;
    }
    return false;
  }

  static bool onTapChair(
    RoomCtx c,
    FamilyHouseState s,
    String roomId,
    String chairId,
  ) {
    if (s.step == FamilyHouseStep.q14CheckCasa &&
        roomId == FamilyHouseBeats.frontRoomId) {
      c.checked('item_house', passed: false);
      s.helpShown = true;
      FamilyHouseQuestHelpers.say(
        c,
        'q14_14_4_if_wrong_prop',
        _mama,
        asks: true,
      );
      return false;
    }
    switch (s.step) {
      case FamilyHouseStep.q14NeedTired:
        if (chairId == 'porch_chair_kid' || chairId == 'porch_chair_mama') {
          s.playerSeatId = chairId;
          s.playerSeatRoomId = roomId;
          if (!s.helpShown) {
            c.houseSave.markNeedProven(HouseNeedFlag.tired);
          }
          FamilyHouseQuestHelpers.say(c, 'q14_14_2_u1', _mama);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q14CheckCierra,
          );
          FamilyHouseQuestHelpers.say(c, 'q14_14_3_u1', _mama, asks: true);
          return true;
        }

      case FamilyHouseStep.q14CheckSilla:
        if (chairId == 'porch_chair_kid' || chairId == 'porch_chair_mama') {
          if (!s.q14ChairHelped) c.checked('item_chair', passed: true);
          FamilyHouseQuestHelpers.say(c, 'q14_14_6_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckVaso);
          FamilyHouseQuestHelpers.say(c, 'q14_14_7_u1', _mama, asks: true);
          return true;
        }

      case FamilyHouseStep.q14CheckSeSienta:
        if (chairId == 'porch_chair_kid') {
          s.playerSeatId = chairId;
          s.playerSeatRoomId = roomId;
          if (!s.q14ChairHelped) c.checked('verb_sit_down', passed: true);
          FamilyHouseQuestHelpers.say(c, 'q14_14_8_u2', _mama);
          FamilyHouseQuestHelpers.completeQuest(
            c,
            s,
            14,
            FamilyHouseStep.q15NeedMessySelf,
          );
          s.eveningLight = true;
          s.porchDoor = 'closed';
          s.porchShutters = 'closed';
          s.abuelaAt = 'inside';
          s.mamaSeatId = null;
          s.mamaSeatRoomId = null;
          s.doorMode = HouseDoorMode.unhelped;
          s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
          s.doorWasHelped = false;
          return true;
        }
        return _missSeSienta(c, s);

      case FamilyHouseStep.q15SleepBed:
        if (chairId == 'bedroom_bed_seat') {
          return _completeSleepBed(c, s);
        }

      default:
        break;
    }
    return false;
  }

  static bool onTapNpc(RoomCtx c, FamilyHouseState s, String npcId) {
    if (s.step == FamilyHouseStep.q14CheckSeSienta) {
      return _missSeSienta(c, s);
    }
    if (s.step == FamilyHouseStep.q14NeedThirstJuice && npcId == _abuela) {
      if (s.heldItemId == 'item_juice') {
        s.clearHeld();
        if (!s.helpShown) {
          c.houseSave.markNeedProven(HouseNeedFlag.thirstJuice);
        }
        s.mamaFrontSpot = 'mama_serving_spot';
        FamilyHouseQuestHelpers.say(c, 'q14_14_5_u1', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckSilla);
        FamilyHouseQuestHelpers.say(c, 'q14_14_6_u1', _mama, asks: true);
        return true;
      }
      if (s.heldItemId == 'item_water') {
        s.clearHeld();
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q14_14_5_if_nothing_for_5_s_or_brings_water',
          _mama,
          asks: true,
        );
        return false;
      }
    }
    return false;
  }

  static bool onDrinkOrTapSelf(RoomCtx c, FamilyHouseState s) {
    if (s.step == FamilyHouseStep.q13NeedHungry &&
        s.heldItemId == 'item_banana') {
      s.clearHeld();
      s.kitchenGuineo = 'eaten';
      if (!s.doorWasHelped) {
        c.houseSave.markNeedProven(HouseNeedFlag.hungry);
      }
      FamilyHouseQuestHelpers.say(c, 'q13_13_4_u1', _abuela);
      FamilyHouseQuestHelpers.completeQuest(
        c,
        s,
        13,
        FamilyHouseStep.q14GoFront,
      );
      s.doorMode = HouseDoorMode.unhelped;
      s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
      s.doorWasHelped = false;
      FamilyHouseQuestHelpers.say(c, 'q14_14_1_u1', _mama, asks: true);
      return true;
    }
    if (s.heldItemId == null &&
        c.houseSave.heldItemId != null &&
        c.houseSave.heldCanDrink) {
      c.houseSave.clearHeld();
      return true;
    }
    return false;
  }

  static bool onPutDownHeld(RoomCtx c, FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q14PutGlassTable &&
        roomId == FamilyHouseBeats.frontRoomId &&
        s.heldItemId == 'item_drinking_glass') {
      return _completePutGlassTable(c, s);
    }
    return false;
  }

  static bool _completePutGlassTable(RoomCtx c, FamilyHouseState s) {
    s.clearHeld();
    s.porchChairEmptyGlass = 'off';
    s.mamaSeatId = 'porch_chair_mama';
    s.mamaSeatRoomId = FamilyHouseBeats.frontRoomId;
    FamilyHouseQuestHelpers.say(c, 'q14_14_7_u2', _mama);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q14CheckSeSienta);
    FamilyHouseQuestHelpers.say(c, 'q14_14_8_u1', _mama, asks: true);
    return true;
  }

  static bool _completeSleepBed(RoomCtx c, FamilyHouseState s) {
    s.bedroomBed = 'tucked_in';
    s.playerSeatId = 'bedroom_bed_seat';
    s.playerSeatRoomId = FamilyHouseBeats.bedroomRoomId;
    s.dimmed = true;
    FamilyHouseQuestHelpers.say(c, 'q15_15_3_u2', _mama);
    FamilyHouseQuestHelpers.completeQuest(c, s, 15, FamilyHouseStep.q15Done);
    c.houseSave.setQuestNumber(15);
    return true;
  }

  static bool _missSeSienta(RoomCtx c, FamilyHouseState s) {
    if (!s.q14ChairHelped) c.checked('verb_sit_down', passed: false);
    s.helpShown = true;
    s.mamaSeatId = null;
    s.mamaSeatRoomId = null;
    FamilyHouseQuestHelpers.say(
      c,
      'q14_14_8_if_anything_else_or_5_s',
      _mama,
      asks: true,
    );
    return false;
  }

  static void onCheckTimeout(RoomCtx c, FamilyHouseState s, String roomId) {
    if (s.doorMode == HouseDoorMode.unhelped &&
        s.doorTargetRoomId != null &&
        roomId != s.doorTargetRoomId) {
      s.doorMode = HouseDoorMode.guided;
      s.doorWasHelped = true;
      switch (s.step) {
        case FamilyHouseStep.q12GoFrontWater:
          FamilyHouseQuestHelpers.say(c, 'q12_12_1_u1', _mama, asks: true);
        case FamilyHouseStep.q13NeedHungry:
          FamilyHouseQuestHelpers.say(
            c,
            'q13_13_4_if_8_s_with_no_step_toward_a_door_on_the_way_or_a_wrong_room',
            _mama,
            asks: true,
          );
        case FamilyHouseStep.q14GoFront:
          FamilyHouseQuestHelpers.say(c, 'q14_14_1_u1', _mama, asks: true);
        case FamilyHouseStep.q15NeedMessySelf:
          FamilyHouseQuestHelpers.say(
            c,
            'q15_15_1_if_8_s_with_no_step_toward_a_door_on_the_way',
            _mama,
            asks: true,
          );
        default:
          break;
      }
      return;
    }

    switch (s.step) {
      case FamilyHouseStep.q12GoFrontWater:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          c.checked('item_water', passed: false);
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q12_12_1_if_nothing_for_5_s_at_the_table',
            _mama,
            asks: true,
          );
        }
      case FamilyHouseStep.q12SayHolaSofia:
        if (roomId != FamilyHouseBeats.patioRoomId) return;
        if (c.wordPhase('phrase_hello') == WordPhase.check) {
          c.checked('phrase_hello', passed: false);
        }
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q01_1_5_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q12CheckSi:
        if (roomId != FamilyHouseBeats.patioRoomId) return;
        c.checked('adv_yes', passed: false);
        s.q12SiMissed = true;
        c.cancelCheckForQuest('adv_no');
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q12_12_4_if_says_no_or_silent_5_s',
          _hermana,
          asks: true,
        );
      case FamilyHouseStep.q12CheckNo:
        if (roomId != FamilyHouseBeats.patioRoomId) return;
        if (!s.q12SiMissed) c.checked('adv_no', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q12_12_6_if_says_s_or_silent_5_s',
          _hermana,
          asks: true,
        );
      case FamilyHouseStep.q12CheckBall1:
      case FamilyHouseStep.q12CheckBall2:
        if (roomId != FamilyHouseBeats.patioRoomId) return;
        final isFirst = s.step == FamilyHouseStep.q12CheckBall1;
        final askBig = isFirst ? !s.q12SwapSmallFirst : s.q12SwapSmallFirst;
        final expectedWord = askBig ? 'adj_big' : 'adj_small';
        final otherWord = askBig ? 'adj_small' : 'adj_big';
        if (isFirst || !s.q12FirstBallMissed) {
          c.checked(expectedWord, passed: false);
        }
        if (isFirst) {
          s.q12FirstBallMissed = true;
          c.cancelCheckForQuest(otherWord);
        }
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          askBig ? 'q12_12_7_u1' : 'q12_12_8_u1',
          _hermana,
          asks: true,
        );
      case FamilyHouseStep.q12CheckAdios:
        if (roomId != FamilyHouseBeats.patioRoomId) return;
        c.checked('phrase_goodbye', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q12_12_9_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q14NeedTired:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        s.helpShown = true;
        s.q14ChairHelped = true;
        c.cancelCheckForQuest('item_chair');
        c.cancelCheckForQuest('verb_sit_down');
        FamilyHouseQuestHelpers.say(
          c,
          'q14_14_2_if_nothing_for_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q14CheckCierra:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        c.checked('verb_close', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(c, 'q14_14_3_u1', _mama, asks: true);
      case FamilyHouseStep.q14CheckCasa:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        c.checked('item_house', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q14_14_4_if_wrong_prop',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q14NeedThirstJuice:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q14_14_5_if_nothing_for_5_s_or_brings_water',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q14CheckSilla:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        if (!s.q14ChairHelped) c.checked('item_chair', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(c, 'q14_14_6_u1', _mama, asks: true);
      case FamilyHouseStep.q14CheckVaso:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        c.checked('item_drinking_glass', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(c, 'q14_14_7_u1', _mama, asks: true);
      case FamilyHouseStep.q14CheckSeSienta:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        _missSeSienta(c, s);
      default:
        break;
    }
  }
}
