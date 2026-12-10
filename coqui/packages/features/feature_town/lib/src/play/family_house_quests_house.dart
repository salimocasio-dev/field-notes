import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';

/// Quests 8–11 (house entry, kitchen guineo, living-room Papá & chairs).
abstract final class FamilyHouseQuestsHouse {
  static const _mama = FamilyHouseBeats.companionMamaId;
  static const _abuela = FamilyHouseBeats.guestAbuelaId;
  static const _papa = FamilyHouseBeats.guestPapaId;

  static void onEnterRoom(RoomCtx c, FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q8EnterLiving &&
        roomId == FamilyHouseBeats.livingRoomId) {
      FamilyHouseQuestHelpers.completeQuest(
        c,
        s,
        8,
        FamilyHouseStep.q9EnterKitchen,
      );
      s.doorMode = HouseDoorMode.guided;
      s.doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
      FamilyHouseQuestHelpers.say(c, 'q09_9_1_u1', _mama, asks: true);
      return;
    }

    if (s.step == FamilyHouseStep.q9EnterKitchen &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      s.doorMode = HouseDoorMode.quiet;
      s.doorTargetRoomId = null;
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9CheckAbuela);
      FamilyHouseQuestHelpers.say(c, 'q09_9_3_u1', _mama, asks: true);
      return;
    }

    if (s.step == FamilyHouseStep.q10GoFrontJuice &&
        roomId == FamilyHouseBeats.frontRoomId) {
      s.doorMode = HouseDoorMode.quiet;
      s.doorTargetRoomId = null;
      s.helpShown = false;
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
      case FamilyHouseStep.q8CheckHolaPapi:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_hello',
            )) {
          c.checked('phrase_hello', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q08_8_4_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('phrase_hello', passed: true, spoken: spokenByMic);
        if (!s.helpShown) {
          c.houseSave.markNeedProven(HouseNeedFlag.talk);
        }
        FamilyHouseQuestHelpers.say(c, 'q08_8_4_u1', _papa);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8CheckAbre);
        FamilyHouseQuestHelpers.say(c, 'q08_8_5_u1', _papa, asks: true);
        return true;

      case FamilyHouseStep.q9SaySi:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(pack, transcript, 'adv_yes')) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(c, 'q09_9_4_u2', _mama, asks: true);
          return false;
        }
        c.taught('adv_yes');
        s.abuelaHeldItemId = 'item_banana';
        s.kitchenGuineo = 'held';
        FamilyHouseQuestHelpers.say(c, 'q09_9_5_u1', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9CheckPorFavor);
        return true;

      case FamilyHouseStep.q9CheckPorFavor:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_please',
            )) {
          c.checked('phrase_please', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q09_9_6_if_silent_5_s',
            _abuela,
            asks: true,
          );
          FamilyHouseQuestHelpers.say(
            c,
            'q09_9_6_if_silent_5_s_u2',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('phrase_please', passed: true, spoken: spokenByMic);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9CheckToma);
        FamilyHouseQuestHelpers.say(c, 'q09_9_7_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q9CheckGracias:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_thank_you',
            )) {
          c.checked('phrase_thank_you', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q09_9_8_if_silent_5_s',
            _abuela,
            asks: true,
          );
          FamilyHouseQuestHelpers.say(
            c,
            'q09_9_8_if_silent_5_s_u2',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('phrase_thank_you', passed: true, spoken: spokenByMic);
        FamilyHouseQuestHelpers.say(c, 'q09_9_8_u1', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9EatGuineo);
        return true;

      case FamilyHouseStep.q9SayNo:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(pack, transcript, 'adv_no')) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(c, 'q09_9_10_u2', _mama, asks: true);
          return false;
        }
        c.taught('adv_no');
        FamilyHouseQuestHelpers.say(c, 'q09_9_11_u1', _abuela);
        s.kitchenGuineo = 'on_table';
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          9,
          FamilyHouseStep.q10PickGuineo,
        );
        FamilyHouseQuestHelpers.say(c, 'q10_10_1_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q10CheckDeNada:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_youre_welcome',
            )) {
          c.checked('phrase_youre_welcome', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q10_10_4_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('phrase_youre_welcome', passed: true, spoken: spokenByMic);
        FamilyHouseQuestHelpers.say(c, 'q10_10_4_u2', _papa);
        FamilyHouseQuestHelpers.say(c, 'q10_10_5_u1', _papa);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q10GoFrontJuice);
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
        FamilyHouseQuestHelpers.say(c, 'q10_10_6_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q10SayDeNadaFinal:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_youre_welcome',
            )) {
          if (c.wordPhase('phrase_youre_welcome') == WordPhase.check) {
            c.checked('phrase_youre_welcome', passed: false);
          }
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q10_10_4_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('phrase_youre_welcome', passed: true, spoken: spokenByMic);
        s.livingEmptyGlass = 'on_sofa';
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          10,
          FamilyHouseStep.q11NeedMessy,
        );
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
    if (roomId == FamilyHouseBeats.frontRoomId &&
        doorwayId == 'door_to_living') {
      switch (s.step) {
        case FamilyHouseStep.q8TapHouse:
          c.taught('item_house');
          FamilyHouseQuestHelpers.say(c, 'q08_8_2_u1', _mama);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q8CheckPuertaToca,
          );
          FamilyHouseQuestHelpers.say(c, 'q08_8_3_u1', _mama, asks: true);
          return true;

        case FamilyHouseStep.q8CheckPuertaToca:
          if (!s.helpShown) {
            c.checked('item_door', passed: true);
            c.checked('verb_knock', passed: true);
          }
          s.porchShutters = 'open';
          s.papaAt = 'at_window';
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q8CheckHolaPapi,
          );
          FamilyHouseQuestHelpers.say(c, 'q08_8_3_u2', _papa, asks: true);
          return true;

        case FamilyHouseStep.q8CheckAbre:
          s.porchDoor = 'open';
          s.porchShutters = 'closed';
          s.papaAt = 'inside';
          c.checked('verb_open', passed: true);
          FamilyHouseQuestHelpers.say(c, 'q08_8_5_u2', _papa);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q8EnterLiving);
          s.doorMode = HouseDoorMode.guided;
          s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
          FamilyHouseQuestHelpers.say(c, 'q08_8_6_u1', _mama, asks: true);
          return true;

        default:
          break;
      }
      if (s.quest == 8 && s.porchDoor == 'closed') {
        return false;
      }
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
        (s.step == FamilyHouseStep.q8CheckPuertaToca ||
            s.step == FamilyHouseStep.q8CheckAbre)) {
      return onTapDoor(c, s, roomId, propId);
    }

    switch (s.step) {
      case FamilyHouseStep.q8TapHouse:
        if (propId == 'ta_fh_front_house' ||
            propId == 'door_to_living' ||
            propId == 'ta_fh_front_door') {
          c.taught('item_house');
          FamilyHouseQuestHelpers.say(c, 'q08_8_2_u1', _mama);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q8CheckPuertaToca,
          );
          FamilyHouseQuestHelpers.say(c, 'q08_8_3_u1', _mama, asks: true);
          return true;
        }

      case FamilyHouseStep.q8CheckPuertaToca:
        if (propId == 'porch_shutters') {
          c.checked('item_door', passed: false);
          c.cancelCheckForQuest('verb_knock');
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q08_8_3_if_taps_the_window',
            _mama,
            asks: true,
          );
          return false;
        }

      case FamilyHouseStep.q8CheckAbre:
        if (propId == 'porch_shutters') {
          c.checked('verb_open', passed: false);
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q08_8_5_if_taps_the_window',
            _mama,
            asks: true,
          );
          return false;
        }

      case FamilyHouseStep.q9CheckToma:
        if (propId == 'kitchen_guineo') {
          return _completeCheckToma(c, s);
        }

      case FamilyHouseStep.q10PickGuineo:
        if (propId == 'kitchen_guineo') {
          s.kitchenGuineo = 'held';
          s.setHeld(itemId: 'item_banana', propId: 'kitchen_guineo');
          s.doorMode = HouseDoorMode.guided;
          s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q10GivePapaGuineo,
          );
          FamilyHouseQuestHelpers.say(c, 'q10_10_2_u1', _mama, asks: true);
          return true;
        }

      case FamilyHouseStep.q10GoFrontJuice:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          if (propId == 'porch_juice_glass_full') {
            s.setHeld(
              itemId: 'item_juice',
              propId: 'porch_juice_glass_full',
              liquidId: 'juice',
              canDrink: false,
            );
            c.checked('item_juice', passed: true);
            c.checked('verb_want_1sg', passed: true);
            s.doorMode = HouseDoorMode.quiet;
            s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
            FamilyHouseQuestHelpers.advanceStep(
              s,
              FamilyHouseStep.q10GivePapaJuice,
            );
            return true;
          }
          if (propId == 'porch_water_glass_full') {
            s.clearHeld();
            c.checked('item_juice', passed: false);
            c.checked('verb_want_1sg', passed: false);
            s.helpShown = true;
            FamilyHouseQuestHelpers.say(
              c,
              'q10_10_7_if_picks_the_water',
              _mama,
              asks: true,
            );
            return false;
          }
        }

      case FamilyHouseStep.q11NeedMessy:
        if (propId == 'living_empty_glass' && s.livingEmptyGlass == 'on_sofa') {
          s.livingEmptyGlass = 'held';
          s.setHeld(
            itemId: 'item_drinking_glass',
            propId: 'living_empty_glass',
          );
          return true;
        }
        if (propId == 'ta_fh_living_table' &&
            s.heldItemId == 'item_drinking_glass') {
          return _completeLivingMessy(c, s);
        }

      default:
        break;
    }
    return false;
  }

  static bool onTapChair(
    RoomCtx c,
    FamilyHouseState s,
    String roomId,
    String chairId,
  ) {
    switch (s.step) {
      case FamilyHouseStep.q11SitKidChair:
        if (chairId == 'living_chair_seat') {
          s.playerSeatId = chairId;
          s.playerSeatRoomId = roomId;
          s.papaLivingSpot = 'papa_sofa_spot';
          c.taught('item_chair');
          c.taught('verb_sit_down');
          FamilyHouseQuestHelpers.say(c, 'q11_11_3_u1', _papa);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q11MamaChair);
          FamilyHouseQuestHelpers.say(c, 'q11_11_4_u1', _mama, asks: true);
          return true;
        }

      case FamilyHouseStep.q11MamaChair:
        if (chairId == 'living_chair_seat') {
          s.playerSeatId = null;
          s.playerSeatRoomId = null;
          s.mamaSeatId = 'living_chair_seat';
          s.mamaSeatRoomId = roomId;
          FamilyHouseQuestHelpers.say(c, 'q11_11_4_u2', _mama);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q11KidSofa);
          FamilyHouseQuestHelpers.say(c, 'q11_11_5_u1', _papa, asks: true);
          return true;
        }

      case FamilyHouseStep.q11KidSofa:
        if (chairId == 'living_sofa_seat') {
          s.playerSeatId = chairId;
          s.playerSeatRoomId = roomId;
          FamilyHouseQuestHelpers.say(c, 'q11_11_5_u2', _papa);
          s.mamaSeatId = null;
          s.mamaSeatRoomId = null;
          FamilyHouseQuestHelpers.completeQuest(
            c,
            s,
            11,
            FamilyHouseStep.q12GoFrontWater,
          );
          s.doorMode = HouseDoorMode.unhelped;
          s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
          s.doorWasHelped = false;
          FamilyHouseQuestHelpers.say(c, 'q12_12_1_u1', _mama, asks: true);
          return true;
        }

      default:
        break;
    }
    return false;
  }

  static bool onTapNpc(RoomCtx c, FamilyHouseState s, String npcId) {
    switch (s.step) {
      case FamilyHouseStep.q9CheckAbuela:
        if (npcId == _abuela) {
          c.checked('item_grandmother', passed: true);
          FamilyHouseQuestHelpers.say(c, 'q09_9_4_u1', _abuela);
          FamilyHouseQuestHelpers.say(c, 'q09_9_4_u2', _mama, asks: true);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9SaySi);
          return true;
        }
        if (npcId == _mama) {
          c.checked('item_grandmother', passed: false);
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q09_9_3_if_taps_mami',
            _mama,
            asks: true,
          );
          return false;
        }

      case FamilyHouseStep.q9CheckToma:
        if (npcId == _abuela) {
          return _completeCheckToma(c, s);
        }

      case FamilyHouseStep.q10GivePapaGuineo:
        if (npcId == _papa && s.heldItemId == 'item_banana') {
          s.clearHeld();
          s.kitchenGuineo = 'given';
          FamilyHouseQuestHelpers.say(c, 'q10_10_4_u1', _papa);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q10CheckDeNada,
          );
          return true;
        }

      case FamilyHouseStep.q10GivePapaJuice:
        if (npcId == _papa && s.heldItemId == 'item_juice') {
          s.clearHeld();
          FamilyHouseQuestHelpers.say(c, 'q10_10_8_u1', _papa);
          FamilyHouseQuestHelpers.advanceStep(
            s,
            FamilyHouseStep.q10SayDeNadaFinal,
          );
          return true;
        }

      default:
        break;
    }
    return false;
  }

  static bool onDrinkOrTapSelf(RoomCtx c, FamilyHouseState s) {
    if (s.step == FamilyHouseStep.q9EatGuineo &&
        s.heldItemId == 'item_banana') {
      s.clearHeld();
      s.kitchenGuineo = 'eaten';
      FamilyHouseQuestHelpers.say(c, 'q09_9_9_u1', _abuela);
      FamilyHouseQuestHelpers.say(c, 'q09_9_10_u1', _abuela);
      FamilyHouseQuestHelpers.say(c, 'q09_9_10_u2', _mama, asks: true);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9SayNo);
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
    if (s.step == FamilyHouseStep.q11NeedMessy &&
        roomId == FamilyHouseBeats.livingRoomId &&
        s.heldItemId == 'item_drinking_glass') {
      return _completeLivingMessy(c, s);
    }
    return false;
  }

  static bool _completeCheckToma(RoomCtx c, FamilyHouseState s) {
    s.abuelaHeldItemId = null;
    s.kitchenGuineo = 'held';
    s.setHeld(itemId: 'item_banana', propId: 'kitchen_guineo');
    c.checked('verb_drink_take', passed: true);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q9CheckGracias);
    return true;
  }

  static bool _completeLivingMessy(RoomCtx c, FamilyHouseState s) {
    s.clearHeld();
    s.livingEmptyGlass = 'on_table';
    s.papaLivingSpot = 'papa_sofa_spot';
    if (!s.helpShown) {
      c.houseSave.markNeedProven(HouseNeedFlag.messyThing);
    }
    FamilyHouseQuestHelpers.say(c, 'q11_11_1_u1', _papa);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q11SitKidChair);
    FamilyHouseQuestHelpers.say(c, 'q11_11_2_u1', _papa, asks: true);
    return true;
  }

  static void onCheckTimeout(RoomCtx c, FamilyHouseState s, String roomId) {
    switch (s.step) {
      case FamilyHouseStep.q8CheckPuertaToca:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        c.checked('item_door', passed: false);
        c.checked('verb_knock', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q08_8_3_if_nothing_for_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q8CheckHolaPapi:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        c.checked('phrase_hello', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q08_8_4_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q8CheckAbre:
        if (roomId != FamilyHouseBeats.frontRoomId) return;
        c.checked('verb_open', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(c, 'q08_8_5_u1', _papa, asks: true);
      case FamilyHouseStep.q9CheckAbuela:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return;
        c.checked('item_grandmother', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(c, 'q09_9_3_u1', _mama, asks: true);
      case FamilyHouseStep.q9SaySi:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q09_9_4_u2', _mama, asks: true);
      case FamilyHouseStep.q9CheckPorFavor:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return;
        c.checked('phrase_please', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q09_9_6_if_silent_5_s',
          _abuela,
          asks: true,
        );
        FamilyHouseQuestHelpers.say(
          c,
          'q09_9_6_if_silent_5_s_u2',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q9CheckToma:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return;
        c.checked('verb_drink_take', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q09_9_7_if_nothing_for_5_s',
          _abuela,
          asks: true,
        );
      case FamilyHouseStep.q9CheckGracias:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return;
        c.checked('phrase_thank_you', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q09_9_8_if_silent_5_s',
          _abuela,
          asks: true,
        );
        FamilyHouseQuestHelpers.say(
          c,
          'q09_9_8_if_silent_5_s_u2',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q9SayNo:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q09_9_10_u2', _mama, asks: true);
      case FamilyHouseStep.q10CheckDeNada:
        if (roomId != FamilyHouseBeats.livingRoomId) return;
        c.checked('phrase_youre_welcome', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q10_10_4_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q10SayDeNadaFinal:
        if (roomId != FamilyHouseBeats.livingRoomId) return;
        if (c.wordPhase('phrase_youre_welcome') == WordPhase.check) {
          c.checked('phrase_youre_welcome', passed: false);
        }
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q10_10_4_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q10GoFrontJuice:
        if (roomId == FamilyHouseBeats.frontRoomId) {
          c.checked('item_juice', passed: false);
          c.checked('verb_want_1sg', passed: false);
          s.helpShown = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q10_10_7_if_nothing_for_5_s_at_the_table',
            _mama,
            asks: true,
          );
        }
      case FamilyHouseStep.q11NeedMessy:
        if (roomId != FamilyHouseBeats.livingRoomId) return;
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q11_11_1_if_nothing_for_5_s',
          _papa,
          asks: true,
        );
      default:
        break;
    }
  }
}
