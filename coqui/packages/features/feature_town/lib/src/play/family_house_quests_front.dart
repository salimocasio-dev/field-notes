import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';

/// Shared helper callbacks from [FamilyHouseScript] to quest handlers.
abstract final class FamilyHouseQuestHelpers {
  static void say(
    RoomCtx c,
    String key,
    String speakerId, {
    bool asks = false,
  }) => c.say(key, speakerId: speakerId, asksForAction: asks);

  static void completeQuest(
    RoomCtx c,
    FamilyHouseState s,
    int questNum,
    FamilyHouseStep nextStep,
  ) {
    final id = FamilyHouseBeats.questDefs[questNum].id;
    if (s.completedQuests.add(id)) c.done(id);
    final nextQ = (questNum + 1).clamp(0, 15);
    s.quest = nextQ;
    s.step = nextStep;
    s.resetStepLocals();
    c.houseSave.setQuestNumber(nextQ);
  }

  static void advanceStep(FamilyHouseState s, FamilyHouseStep nextStep) {
    s.step = nextStep;
    s.quest = nextStep.questNumber;
    s.resetStepLocals();
  }
}

/// Quests 0–7 (porch arc: `El frente`).
abstract final class FamilyHouseQuestsFront {
  static const _mama = FamilyHouseBeats.companionMamaId;
  static const _abuela = FamilyHouseBeats.guestAbuelaId;

  static void onEnterFront(RoomCtx c, FamilyHouseState s) {
    if (s.step == FamilyHouseStep.q0SayMami && !s.introSpokenForStep) {
      s.introSpokenForStep = true;
      s.mamaFrontSpot = 'mama_spot';
      FamilyHouseQuestHelpers.say(c, 'q00_0_1_u1', _mama, asks: true);
      FamilyHouseQuestHelpers.say(c, 'q00_0_2_u1', _mama, asks: true);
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
      case FamilyHouseStep.q0SayMami:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'item_mom',
              npcId: _mama,
            )) {
          return _onSilenceOrWrongSpeech(c, s, 'q00_0_2_if_silent_5_s');
        }
        FamilyHouseQuestHelpers.say(c, 'q00_0_3_u1', _mama);
        FamilyHouseQuestHelpers.say(c, 'q00_0_4_u1', _mama, asks: true);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q0SayHola);
        return true;

      case FamilyHouseStep.q0SayHola:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_hello',
            )) {
          return _onSilenceOrWrongSpeech(c, s, 'q00_0_4_if_silent_5_s');
        }
        c.taught('phrase_hello');
        FamilyHouseQuestHelpers.say(c, 'q00_0_5_u1', _mama);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          0,
          FamilyHouseStep.q1TapDoor,
        );
        s.mamaFrontSpot = 'mama_door_spot';
        FamilyHouseQuestHelpers.say(c, 'q01_1_1_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q1SayHolaAbuela:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_hello',
            )) {
          s.silentCount++;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q01_1_5_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.taught('item_grandmother');
        c.taught('phrase_hello');
        FamilyHouseQuestHelpers.say(c, 'q01_1_6_u1', _abuela);
        s.porchShutters = 'closed';
        s.abuelaAt = 'inside';
        FamilyHouseQuestHelpers.advanceStep(
          s,
          FamilyHouseStep.q1TapWindowAgain,
        );
        s.mamaFrontSpot = 'mama_window_chat_spot';
        FamilyHouseQuestHelpers.say(c, 'q01_1_7_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q2SayBien:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'adv_well',
            )) {
          s.silentCount++;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q02_2_1_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.taught('phrase_how_are_you');
        c.taught('adv_well');
        FamilyHouseQuestHelpers.say(c, 'q02_2_2_u1', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q2OpenDoor);
        s.mamaFrontSpot = 'mama_door_spot';
        FamilyHouseQuestHelpers.say(c, 'q02_2_3_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q3SayDeNada1:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_youre_welcome',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(c, 'q03_3_5_u1', _mama, asks: true);
          return false;
        }
        c.taught('phrase_youre_welcome');
        FamilyHouseQuestHelpers.say(c, 'q03_3_6_u1', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3PickWater2);
        FamilyHouseQuestHelpers.say(c, 'q03_3_7_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q3SayDeNada2:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_youre_welcome',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(c, 'q03_3_8_u1', _mama, asks: true);
          return false;
        }
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          3,
          FamilyHouseStep.q4CheckBien,
        );
        FamilyHouseQuestHelpers.say(c, 'q04_4_1_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q4CheckBien:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'adv_well',
            )) {
          c.checked('adv_well', passed: false);
          c.checked('phrase_how_are_you', passed: false);
          s.helpShown = true;
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q04_4_1_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.checked('adv_well', passed: true, spoken: spokenByMic);
        c.checked('phrase_how_are_you', passed: true, spoken: false);
        FamilyHouseQuestHelpers.say(c, 'q04_4_1_u2', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4PickJuice);
        FamilyHouseQuestHelpers.say(c, 'q04_4_2_u1', _abuela, asks: true);
        FamilyHouseQuestHelpers.say(c, 'q04_4_3_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q4SayDeNada:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_youre_welcome',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(c, 'q04_4_5_u1', _mama, asks: true);
          return false;
        }
        c.taught('phrase_youre_welcome');
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4PickWaterMama);
        FamilyHouseQuestHelpers.say(c, 'q04_4_6_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q6SayPorFavor1:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_please',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q06_6_2_if_silent',
            _mama,
            asks: true,
          );
          return false;
        }
        c.taught('phrase_please');
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6TakeJuice1);
        FamilyHouseQuestHelpers.say(c, 'q06_6_3_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q6SayGracias1:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_thank_you',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q06_6_4_if_silent',
            _mama,
            asks: true,
          );
          return false;
        }
        c.taught('phrase_thank_you');
        FamilyHouseQuestHelpers.say(c, 'q06_6_5_u1', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6SayPorFavor2);
        s.mamaHeldItemId = 'item_juice';
        FamilyHouseQuestHelpers.say(c, 'q06_6_6_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q6SayPorFavor2:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_please',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q06_6_2_if_silent',
            _mama,
            asks: true,
          );
          return false;
        }
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6TakeJuice2);
        FamilyHouseQuestHelpers.say(c, 'q06_6_6_u2', _mama, asks: true);
        return true;

      case FamilyHouseStep.q6SayGracias2:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_thank_you',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q06_6_4_if_silent',
            _mama,
            asks: true,
          );
          return false;
        }
        FamilyHouseQuestHelpers.say(c, 'q06_6_6_u4', _mama);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          6,
          FamilyHouseStep.q7PickGlass,
        );
        s.porchChairEmptyGlass = 'on_chair';
        s.abuelaAt = 'inside';
        s.porchDoor = 'closed';
        s.porchShutters = 'closed';
        FamilyHouseQuestHelpers.say(c, 'q07_7_1_u1', _abuela);
        FamilyHouseQuestHelpers.say(c, 'q07_7_2_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q7SayAdios:
        if (!recognized ||
            !FamilyHouseSpeech.matchesTranscript(
              pack,
              transcript,
              'phrase_goodbye',
            )) {
          s.bubblesForced = true;
          FamilyHouseQuestHelpers.say(
            c,
            'q07_7_9_if_silent_5_s',
            _mama,
            asks: true,
          );
          return false;
        }
        c.taught('phrase_goodbye');
        s.abuelaBackTurned = true;
        FamilyHouseQuestHelpers.advanceStep(
          s,
          FamilyHouseStep.q7CloseWindowFinal,
        );
        FamilyHouseQuestHelpers.say(c, 'q07_7_11_u1', _mama, asks: true);
        return true;

      default:
        return false;
    }
  }

  static bool _onSilenceOrWrongSpeech(
    RoomCtx c,
    FamilyHouseState s,
    String lineKey,
  ) {
    s.silentCount++;
    if (s.silentCount >= 2) s.bubblesForced = true;
    FamilyHouseQuestHelpers.say(c, lineKey, _mama, asks: true);
    return false;
  }

  static bool onTapDoor(RoomCtx c, FamilyHouseState s, String doorwayId) {
    if (doorwayId != 'door_to_living') return false;
    switch (s.step) {
      case FamilyHouseStep.q1TapDoor:
        c.taught('verb_knock');
        c.taught('item_door');
        FamilyHouseQuestHelpers.say(c, 'q01_1_2_u1', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q1TapWindow);
        s.mamaFrontSpot = 'mama_window_chat_spot';
        FamilyHouseQuestHelpers.say(c, 'q01_1_3_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q2OpenDoor:
        s.porchDoor = 'open';
        s.porchShutters = 'closed';
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'guest_abuela_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
        c.taught('verb_open');
        c.taught('item_door');
        FamilyHouseQuestHelpers.say(c, 'q02_2_4_u1', _mama);
        FamilyHouseQuestHelpers.say(c, 'q02_2_5_u1', _mama);
        FamilyHouseQuestHelpers.say(c, 'q02_2_5_u2', _abuela);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          2,
          FamilyHouseStep.q3PickWater1,
        );
        FamilyHouseQuestHelpers.say(c, 'q03_3_1_u1', _abuela, asks: true);
        FamilyHouseQuestHelpers.say(c, 'q03_3_2_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q7CheckVentana:
        c.checked('item_window', passed: false);
        s.helpShown = true;
        s.porchDoor = 'closed';
        FamilyHouseQuestHelpers.say(
          c,
          'q07_7_5_if_taps_the_door',
          _mama,
          asks: true,
        );
        return false;

      default:
        return false;
    }
  }

  static bool onTapProp(RoomCtx c, FamilyHouseState s, String propId) {
    if (propId == 'door_to_living') {
      return onTapDoor(c, s, propId);
    }
    if (propId == 'porch_shutters') {
      return _tapWindow(c, s);
    }
    if (propId == 'porch_water_glass_full') {
      return _tapWater(c, s);
    }
    if (propId == 'porch_juice_glass_full') {
      return _tapJuice(c, s);
    }
    if (propId == 'porch_chair_empty_glass') {
      if (s.step == FamilyHouseStep.q7PickGlass &&
          s.porchChairEmptyGlass == 'on_chair') {
        s.porchChairEmptyGlass = 'picked_up';
        s.setHeld(
          itemId: 'item_drinking_glass',
          propId: 'porch_chair_empty_glass',
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7PutGlass);
        FamilyHouseQuestHelpers.say(c, 'q07_7_3_u1', _mama, asks: true);
        return true;
      }
      return false;
    }
    if (propId == 'porch_side_table') {
      if (s.step == FamilyHouseStep.q7PutGlass &&
          s.heldItemId == 'item_drinking_glass') {
        s.clearHeld();
        s.porchChairEmptyGlass = 'off';
        FamilyHouseQuestHelpers.say(c, 'q07_7_4_u1', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7CheckVentana);
        FamilyHouseQuestHelpers.say(c, 'q07_7_5_u1', _abuela, asks: true);
        return true;
      }
      return false;
    }
    if (propId.startsWith('plant_')) {
      return _tapPlant(c, s, propId);
    }
    return false;
  }

  static bool _tapWindow(RoomCtx c, FamilyHouseState s) {
    switch (s.step) {
      case FamilyHouseStep.q1TapWindow:
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.abuelaSpot = 'abuela_window_spot';
        s.mamaFrontSpot = 'mama_door_spot';
        c.taught('item_window');
        FamilyHouseQuestHelpers.say(c, 'q01_1_4_u1', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q1SayHolaAbuela);
        FamilyHouseQuestHelpers.say(c, 'q01_1_5_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q1TapWindowAgain:
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.abuelaSpot = 'abuela_window_spot';
        FamilyHouseQuestHelpers.say(c, 'q01_1_7_u2', _abuela);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          1,
          FamilyHouseStep.q2SayBien,
        );
        FamilyHouseQuestHelpers.say(c, 'q02_2_1_u1', _abuela, asks: true);
        FamilyHouseQuestHelpers.say(c, 'q02_2_1_u2', _mama, asks: true);
        return true;

      case FamilyHouseStep.q7CheckVentana:
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.abuelaSpot = 'abuela_window_spot';
        c.checked('item_window', passed: true);
        FamilyHouseQuestHelpers.say(c, 'q07_7_5_u2', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7CloseWindow1);
        FamilyHouseQuestHelpers.say(c, 'q07_7_6_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q7CloseWindow1:
        s.porchShutters = 'closed';
        c.taught('verb_close');
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7OpenWindow1);
        FamilyHouseQuestHelpers.say(c, 'q07_7_7_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q7OpenWindow1:
        s.porchShutters = 'open';
        FamilyHouseQuestHelpers.say(c, 'q07_7_7_u2', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7CloseWindow2);
        FamilyHouseQuestHelpers.say(c, 'q07_7_8_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q7CloseWindow2:
        s.porchShutters = 'closed';
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7OpenWindow2);
        FamilyHouseQuestHelpers.say(c, 'q07_7_8_u2', _mama, asks: true);
        return true;

      case FamilyHouseStep.q7OpenWindow2:
        s.porchShutters = 'open';
        FamilyHouseQuestHelpers.say(c, 'q07_7_8_u3', _abuela);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q7SayAdios);
        FamilyHouseQuestHelpers.say(c, 'q07_7_9_u1', _abuela);
        FamilyHouseQuestHelpers.say(c, 'q07_7_9_u2', _mama, asks: true);
        return true;

      case FamilyHouseStep.q7CloseWindowFinal:
        s.porchShutters = 'closed';
        s.abuelaAt = 'inside';
        s.abuelaBackTurned = false;
        s.mamaFrontSpot = 'mama_door_spot';
        FamilyHouseQuestHelpers.say(c, 'q07_7_11_u2', _mama);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          7,
          FamilyHouseStep.q8TapHouse,
        );
        FamilyHouseQuestHelpers.say(c, 'q08_8_1_u1', _mama, asks: true);
        return true;

      default:
        return false;
    }
  }

  static bool _tapWater(RoomCtx c, FamilyHouseState s) {
    switch (s.step) {
      case FamilyHouseStep.q3PickWater1:
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: false,
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3GiveAbuela1);
        FamilyHouseQuestHelpers.say(c, 'q03_3_3_u1', _mama, asks: true);
        return true;

      case FamilyHouseStep.q3PickWater2:
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: false,
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3GiveAbuela2);
        return true;

      case FamilyHouseStep.q4GiveAbuela:
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: false,
        );
        return true;

      case FamilyHouseStep.q4PickWaterMama:
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: false,
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4GiveMamaWater);
        return true;

      case FamilyHouseStep.q5PickWater1:
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: false,
        );
        s.abuelaSpot = 'mama_flowers_spot';
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5WaterBig);
        FamilyHouseQuestHelpers.say(c, 'q05_5_2_u1', _abuela, asks: true);
        return true;

      case FamilyHouseStep.q5PickWater2:
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: false,
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5WaterSmall);
        return true;

      case FamilyHouseStep.q6NeedThirstWater:
        if (s.helpShown && s.mamaHeldItemId == 'item_water') {
          s.mamaHeldItemId = null;
          return _completeNeedThirstWater(c, s);
        }
        s.setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
          canDrink: true,
        );
        return true;

      default:
        return false;
    }
  }

  static bool _tapJuice(RoomCtx c, FamilyHouseState s) {
    switch (s.step) {
      case FamilyHouseStep.q3PickWater1:
      case FamilyHouseStep.q3GiveAbuela1:
      case FamilyHouseStep.q3PickWater2:
      case FamilyHouseStep.q3GiveAbuela2:
        s.setHeld(
          itemId: 'item_juice',
          propId: 'porch_juice_glass_full',
          liquidId: 'juice',
          canDrink: false,
        );
        return true;

      case FamilyHouseStep.q4PickJuice:
        s.setHeld(
          itemId: 'item_juice',
          propId: 'porch_juice_glass_full',
          liquidId: 'juice',
          canDrink: false,
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4GiveAbuela);
        return true;

      case FamilyHouseStep.q4PickJuiceMama:
        s.setHeld(
          itemId: 'item_juice',
          propId: 'porch_juice_glass_full',
          liquidId: 'juice',
          canDrink: false,
        );
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4GiveMamaJuice);
        return true;

      case FamilyHouseStep.q5PickWater1:
      case FamilyHouseStep.q5PickWater2:
        s.clearHeld();
        FamilyHouseQuestHelpers.say(
          c,
          'q05_5_1_if_takes_the_juice',
          _abuela,
          asks: true,
        );
        return false;

      case FamilyHouseStep.q6NeedThirstWater:
        s.setHeld(
          itemId: 'item_juice',
          propId: 'porch_juice_glass_full',
          liquidId: 'juice',
          canDrink: true,
        );
        return true;

      case FamilyHouseStep.q6TakeJuice1:
        return _completeTakeJuice1(c, s);

      case FamilyHouseStep.q6TakeJuice2:
        return _completeTakeJuice2(c, s);

      default:
        return false;
    }
  }

  static bool _tapPlant(RoomCtx c, FamilyHouseState s, String propId) {
    if (s.step == FamilyHouseStep.q5WaterBig &&
        propId == 'plant_big_planter' &&
        s.heldItemId == 'item_water') {
      s.clearHeld();
      s.plantBig = 'blooming';
      s.abuelaSpot = 'guest_abuela_spot';
      c.taught('adj_big');
      FamilyHouseQuestHelpers.say(c, 'q05_5_3_u1', _abuela);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5TapSmall);
      FamilyHouseQuestHelpers.say(c, 'q05_5_4_u1', _abuela, asks: true);
      return true;
    }
    if (s.step == FamilyHouseStep.q5TapSmall &&
        (propId == 'plant_small_pot_1' || propId == 'plant_small_pot_2')) {
      c.taught('adj_small');
      FamilyHouseQuestHelpers.say(c, 'q05_5_5_u1', _abuela);
      FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q5PickWater2);
      FamilyHouseQuestHelpers.say(c, 'q05_5_6_u1', _abuela, asks: true);
      return true;
    }
    if (s.step == FamilyHouseStep.q5WaterSmall &&
        (propId == 'plant_small_pot_1' || propId == 'plant_small_pot_2') &&
        s.heldItemId == 'item_water') {
      s.clearHeld();
      s.plantSmall1 = 'blooming';
      c.taught('item_water');
      FamilyHouseQuestHelpers.say(c, 'q05_5_6_u2', _abuela);
      FamilyHouseQuestHelpers.completeQuest(
        c,
        s,
        5,
        FamilyHouseStep.q6NeedThirstWater,
      );
      return true;
    }
    return false;
  }

  static bool onTapNpc(RoomCtx c, FamilyHouseState s, String npcId) {
    if (npcId == _abuela) {
      if (s.step == FamilyHouseStep.q3GiveAbuela1) {
        if (s.heldItemId == 'item_water') {
          s.clearHeld();
          c.taught('item_water');
          c.taught('item_drinking_glass');
          FamilyHouseQuestHelpers.say(c, 'q03_3_4_u1', _abuela);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3SayDeNada1);
          FamilyHouseQuestHelpers.say(c, 'q03_3_5_u1', _mama, asks: true);
          return true;
        }
        if (s.heldItemId == 'item_juice') {
          s.clearHeld();
          s.step = FamilyHouseStep.q3PickWater1;
          FamilyHouseQuestHelpers.say(
            c,
            'q03_3_4_if_hands_her_the_juice',
            _abuela,
            asks: true,
          );
          return false;
        }
      }
      if (s.step == FamilyHouseStep.q3GiveAbuela2) {
        if (s.heldItemId == 'item_water') {
          s.clearHeld();
          FamilyHouseQuestHelpers.say(c, 'q03_3_7_u2', _abuela);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q3SayDeNada2);
          FamilyHouseQuestHelpers.say(c, 'q03_3_8_u1', _mama, asks: true);
          return true;
        }
        if (s.heldItemId == 'item_juice') {
          s.clearHeld();
          s.step = FamilyHouseStep.q3PickWater2;
          FamilyHouseQuestHelpers.say(
            c,
            'q03_3_4_if_hands_her_the_juice',
            _abuela,
            asks: true,
          );
          return false;
        }
      }
      if (s.step == FamilyHouseStep.q4GiveAbuela) {
        if (s.heldItemId == 'item_juice') {
          s.clearHeld();
          c.taught('item_juice');
          c.taught('verb_want_1sg');
          FamilyHouseQuestHelpers.say(c, 'q04_4_4_u1', _abuela);
          FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4SayDeNada);
          FamilyHouseQuestHelpers.say(c, 'q04_4_5_u1', _mama, asks: true);
          return true;
        }
        if (s.heldItemId == 'item_water') {
          s.clearHeld();
          s.step = FamilyHouseStep.q4PickJuice;
          FamilyHouseQuestHelpers.say(
            c,
            'q04_4_4_if_hands_her_the_water',
            _abuela,
            asks: true,
          );
          return false;
        }
      }
    }
    if (npcId == _mama) {
      if (s.step == FamilyHouseStep.q4GiveMamaWater &&
          s.heldItemId == 'item_water') {
        s.clearHeld();
        FamilyHouseQuestHelpers.say(c, 'q04_4_6_u2', _mama);
        FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q4PickJuiceMama);
        FamilyHouseQuestHelpers.say(c, 'q04_4_7_u1', _mama, asks: true);
        return true;
      }
      if (s.step == FamilyHouseStep.q4GiveMamaJuice &&
          s.heldItemId == 'item_juice') {
        s.clearHeld();
        FamilyHouseQuestHelpers.say(c, 'q04_4_7_u2', _mama);
        FamilyHouseQuestHelpers.completeQuest(
          c,
          s,
          4,
          FamilyHouseStep.q5PickWater1,
        );
        FamilyHouseQuestHelpers.say(c, 'q05_5_1_u1', _abuela, asks: true);
        return true;
      }
      if (s.step == FamilyHouseStep.q6NeedThirstWater &&
          s.mamaHeldItemId == 'item_water') {
        s.mamaHeldItemId = null;
        return _completeNeedThirstWater(c, s);
      }
      if (s.step == FamilyHouseStep.q6TakeJuice1) {
        return _completeTakeJuice1(c, s);
      }
      if (s.step == FamilyHouseStep.q6TakeJuice2) {
        return _completeTakeJuice2(c, s);
      }
    }
    return false;
  }

  static bool onDrinkOrTapSelf(RoomCtx c, FamilyHouseState s) {
    if (s.step != FamilyHouseStep.q6NeedThirstWater) return false;
    if (s.heldItemId == 'item_water') {
      s.clearHeld();
      return _completeNeedThirstWater(c, s);
    }
    if (s.heldItemId == 'item_juice') {
      s.clearHeld();
      s.helpShown = true;
      FamilyHouseQuestHelpers.say(
        c,
        'q06_6_1_if_drinks_the_juice',
        _mama,
        asks: true,
      );
      return false;
    }
    return false;
  }

  static bool _completeNeedThirstWater(RoomCtx c, FamilyHouseState s) {
    if (!s.helpShown) {
      c.houseSave.markNeedProven(HouseNeedFlag.thirstWater);
    }
    FamilyHouseQuestHelpers.say(c, 'q06_6_1_u1', _mama);
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6SayPorFavor1);
    s.mamaHeldItemId = 'item_juice';
    FamilyHouseQuestHelpers.say(c, 'q06_6_2_u1', _mama, asks: true);
    return true;
  }

  static bool _completeTakeJuice1(RoomCtx c, FamilyHouseState s) {
    s.mamaHeldItemId = null;
    s.clearHeld();
    c.taught('verb_drink_take');
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6SayGracias1);
    FamilyHouseQuestHelpers.say(c, 'q06_6_4_u1', _mama, asks: true);
    return true;
  }

  static bool _completeTakeJuice2(RoomCtx c, FamilyHouseState s) {
    s.mamaHeldItemId = null;
    s.clearHeld();
    c.taught('item_juice');
    FamilyHouseQuestHelpers.advanceStep(s, FamilyHouseStep.q6SayGracias2);
    FamilyHouseQuestHelpers.say(c, 'q06_6_6_u3', _mama, asks: true);
    return true;
  }

  static void onCheckTimeout(RoomCtx c, FamilyHouseState s, String roomId) {
    if (roomId != FamilyHouseBeats.frontRoomId) return;
    switch (s.step) {
      case FamilyHouseStep.q0SayMami:
        _onSilenceOrWrongSpeech(c, s, 'q00_0_2_if_silent_5_s');
      case FamilyHouseStep.q0SayHola:
        _onSilenceOrWrongSpeech(c, s, 'q00_0_4_if_silent_5_s');
      case FamilyHouseStep.q1SayHolaAbuela:
        s.silentCount++;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q01_1_5_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q2SayBien:
        s.silentCount++;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q02_2_1_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q3SayDeNada1:
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q03_3_5_u1', _mama, asks: true);
      case FamilyHouseStep.q3SayDeNada2:
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q03_3_8_u1', _mama, asks: true);
      case FamilyHouseStep.q4CheckBien:
        c.checked('adv_well', passed: false);
        c.checked('phrase_how_are_you', passed: false);
        s.helpShown = true;
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q04_4_1_if_silent_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q4SayDeNada:
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q04_4_5_u1', _mama, asks: true);
      case FamilyHouseStep.q6NeedThirstWater:
        s.helpShown = true;
        s.mamaHeldItemId = 'item_water';
        FamilyHouseQuestHelpers.say(
          c,
          'q06_6_1_if_nothing_for_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q6SayPorFavor1:
      case FamilyHouseStep.q6SayPorFavor2:
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q06_6_2_if_silent', _mama, asks: true);
      case FamilyHouseStep.q6SayGracias1:
      case FamilyHouseStep.q6SayGracias2:
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(c, 'q06_6_4_if_silent', _mama, asks: true);
      case FamilyHouseStep.q7CheckVentana:
        c.checked('item_window', passed: false);
        s.helpShown = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q07_7_5_if_nothing_for_5_s',
          _mama,
          asks: true,
        );
      case FamilyHouseStep.q7SayAdios:
        s.bubblesForced = true;
        FamilyHouseQuestHelpers.say(
          c,
          'q07_7_9_if_silent_5_s',
          _mama,
          asks: true,
        );
      default:
        break;
    }
  }
}
