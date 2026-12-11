import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';

/// 91-step V3 → V4.1 migration table and external-quest restore logic
/// (§5.5 item 2).
abstract final class FamilyHouseMigration {
  /// Exact 91-entry V3 step name → V4.1 [FamilyHouseStep] mapping from
  /// `<!--MIGRATION-->`.
  static const Map<String, FamilyHouseStep> v3StepMap = {
    'q0SayMami': FamilyHouseStep.q0SayMami,
    'q0SayHola': FamilyHouseStep.q1TapDoor,
    'q1TapDoor': FamilyHouseStep.q1TapDoor,
    'q1TapWindow': FamilyHouseStep.q1TapWindow,
    'q1SayHolaAbuela': FamilyHouseStep.q1MeetAbuela,
    'q1TapWindowAgain': FamilyHouseStep.q1TapWindowAgain,
    'q2SayBien': FamilyHouseStep.q2HowAreYou,
    'q2OpenDoor': FamilyHouseStep.q2OpenDoor,
    'q3PickWater1': FamilyHouseStep.q3PickWater1,
    'q3GiveAbuela1': FamilyHouseStep.q3PickWater1,
    'q3SayDeNada1': FamilyHouseStep.q3PickWater2,
    'q3PickWater2': FamilyHouseStep.q3PickWater2,
    'q3GiveAbuela2': FamilyHouseStep.q3PickWater2,
    'q3SayDeNada2': FamilyHouseStep.q4PickJuice,
    'q4CheckBien': FamilyHouseStep.q4PickJuice,
    'q4PickJuice': FamilyHouseStep.q4PickJuice,
    'q4GiveAbuela': FamilyHouseStep.q4PickJuice,
    'q4SayDeNada': FamilyHouseStep.q4PickJuiceMama,
    'q4PickWaterMama': FamilyHouseStep.q4PickJuiceMama,
    'q4GiveMamaWater': FamilyHouseStep.q4PickJuiceMama,
    'q4PickJuiceMama': FamilyHouseStep.q4PickJuiceMama,
    'q4GiveMamaJuice': FamilyHouseStep.q4PickJuiceMama,
    'q5PickWater1': FamilyHouseStep.q5PickWater1,
    'q5WaterBig': FamilyHouseStep.q5PickWater1,
    'q5TapSmall': FamilyHouseStep.q5PickWater1,
    'q5PickWater2': FamilyHouseStep.q5PickWater2,
    'q5WaterSmall': FamilyHouseStep.q5PickWater2,
    'q6NeedThirstWater': FamilyHouseStep.q6NeedThirst,
    'q6SayPorFavor1': FamilyHouseStep.q6NeedThirst,
    'q6TakeJuice1': FamilyHouseStep.q6NeedThirst,
    'q6SayGracias1': FamilyHouseStep.q6NeedThirst,
    'q6SayPorFavor2': FamilyHouseStep.q6NeedThirst,
    'q6TakeJuice2': FamilyHouseStep.q6NeedThirst,
    'q6SayGracias2': FamilyHouseStep.q6NeedThirst,
    'q7PickGlass': FamilyHouseStep.q7PickGlass,
    'q7PutGlass': FamilyHouseStep.q7PickGlass,
    'q7CheckVentana': FamilyHouseStep.q7CheckVentana,
    'q7CloseWindow1': FamilyHouseStep.q7CloseWindow,
    'q7OpenWindow1': FamilyHouseStep.q7OpenWindow,
    'q7CloseWindow2': FamilyHouseStep.q7CloseWindowFinal,
    'q7OpenWindow2': FamilyHouseStep.q7CloseWindowFinal,
    'q7SayAdios': FamilyHouseStep.q7Goodbye,
    'q7CloseWindowFinal': FamilyHouseStep.q7CloseWindowFinal,
    'q8TapHouse': FamilyHouseStep.q8TapHouse,
    'q8CheckPuertaToca': FamilyHouseStep.q8CheckPuerta,
    'q8CheckHolaPapi': FamilyHouseStep.q8GreetPapi,
    'q8CheckAbre': FamilyHouseStep.q8OpenDoorPapi,
    'q8EnterLiving': FamilyHouseStep.q8EnterLiving,
    'q9EnterKitchen': FamilyHouseStep.q9EnterKitchen,
    'q9CheckAbuela': FamilyHouseStep.q9CheckAbuela,
    'q9SaySi': FamilyHouseStep.q9HungryChoice,
    'q9CheckPorFavor': FamilyHouseStep.q9HungryChoice,
    'q9CheckToma': FamilyHouseStep.q9HungryChoice,
    'q9CheckGracias': FamilyHouseStep.q9HungryChoice,
    'q9EatGuineo': FamilyHouseStep.q9HungryChoice,
    'q9SayNo': FamilyHouseStep.q9HungryChoice,
    'q10PickGuineo': FamilyHouseStep.q10PickGuineo,
    'q10GivePapaGuineo': FamilyHouseStep.q10PickGuineo,
    'q10CheckDeNada': FamilyHouseStep.q10GoFrontJuice,
    'q10GoFrontJuice': FamilyHouseStep.q10GoFrontJuice,
    'q10GivePapaJuice': FamilyHouseStep.q10GoFrontJuice,
    'q10SayDeNadaFinal': FamilyHouseStep.q11NeedMessy,
    'q11NeedMessy': FamilyHouseStep.q11NeedMessy,
    'q11SitKidChair': FamilyHouseStep.q11SitKidChair,
    'q11MamaChair': FamilyHouseStep.q11MamaChair,
    'q11KidSofa': FamilyHouseStep.q11KidSofa,
    'q12GoFrontWater': FamilyHouseStep.q12GoFrontWater,
    'q12GoPatio': FamilyHouseStep.q12GoFrontWater,
    'q12SayHolaSofia': FamilyHouseStep.q12GoFrontWater,
    'q12CheckSi': FamilyHouseStep.q12GoFrontWater,
    'q12WaterFlowers': FamilyHouseStep.q12GoFrontWater,
    'q12CheckNo': FamilyHouseStep.q12GoFrontWater,
    'q12CheckBall1': FamilyHouseStep.q12GoFrontWater,
    'q12CheckBall2': FamilyHouseStep.q12GoFrontWater,
    'q12CheckAdios': FamilyHouseStep.q12GoFrontWater,
    'q13GoBath': FamilyHouseStep.q13GoBath,
    'q13WashHands': FamilyHouseStep.q13WashHands,
    'q13NeedHungry': FamilyHouseStep.q13NeedHungry,
    'q14GoFront': FamilyHouseStep.q14GoFront,
    'q14NeedTired': FamilyHouseStep.q14NeedTired,
    'q14CheckCierra': FamilyHouseStep.q14NeedTired,
    'q14CheckCasa': FamilyHouseStep.q14CheckCasa,
    'q14NeedThirstJuice': FamilyHouseStep.q14NeedThirstJuice,
    'q14CheckSilla': FamilyHouseStep.q14CheckSilla,
    'q14CheckVaso': FamilyHouseStep.q14CheckVaso,
    'q14PutGlassTable': FamilyHouseStep.q14CheckToma,
    'q14CheckSeSienta': FamilyHouseStep.q15CheckSeSienta,
    'q15NeedMessySelf': FamilyHouseStep.q15NeedMessySelf,
    'q15GoBedroom': FamilyHouseStep.q15GoBedroom,
    'q15SleepBed': FamilyHouseStep.q15SleepBed,
    'q15Done': FamilyHouseStep.q15Done,
  };

  static FamilyHouseStep v3ToV4Step(String? rawStep) =>
      v3StepMap[rawStep] ?? FamilyHouseStep.q0SayMami;

  /// Canonical room on load for any V4.1 [step].
  static String startRoomForStep(FamilyHouseStep step) => switch (step) {
    FamilyHouseStep.q0SayMami ||
    FamilyHouseStep.q1TapDoor ||
    FamilyHouseStep.q1TapWindow ||
    FamilyHouseStep.q1MeetAbuela ||
    FamilyHouseStep.q1TapWindowAgain ||
    FamilyHouseStep.q2HowAreYou ||
    FamilyHouseStep.q2OpenDoor ||
    FamilyHouseStep.q2CloseDoor ||
    FamilyHouseStep.q3PickWater1 ||
    FamilyHouseStep.q3GiveAbuela1 ||
    FamilyHouseStep.q3PickWater2 ||
    FamilyHouseStep.q3GiveAbuela2 ||
    FamilyHouseStep.q4PickJuice ||
    FamilyHouseStep.q4GiveAbuela ||
    FamilyHouseStep.q4PickJuiceMama ||
    FamilyHouseStep.q4GiveMamaJuice ||
    FamilyHouseStep.q4PickWaterMama ||
    FamilyHouseStep.q4GiveMamaWater ||
    FamilyHouseStep.q5PickWater1 ||
    FamilyHouseStep.q5WaterBig ||
    FamilyHouseStep.q5TapSmall ||
    FamilyHouseStep.q5PickWater2 ||
    FamilyHouseStep.q5WaterSmall ||
    FamilyHouseStep.q6NeedThirst ||
    FamilyHouseStep.q6AskWater ||
    FamilyHouseStep.q6DrinkWater ||
    FamilyHouseStep.q6JuiceOffer ||
    FamilyHouseStep.q6DrinkJuice ||
    FamilyHouseStep.q7PickGlass ||
    FamilyHouseStep.q7PutGlass ||
    FamilyHouseStep.q7Goodbye ||
    FamilyHouseStep.q7CheckVentana ||
    FamilyHouseStep.q7CloseWindow ||
    FamilyHouseStep.q7OpenWindow ||
    FamilyHouseStep.q7CloseWindowFinal ||
    FamilyHouseStep.q8TapHouse ||
    FamilyHouseStep.q8CheckPuerta ||
    FamilyHouseStep.q8GreetPapi ||
    FamilyHouseStep.q8OpenDoorPapi ||
    FamilyHouseStep.q8EnterLiving => FamilyHouseBeats.frontRoomId,
    FamilyHouseStep.q9EnterKitchen => FamilyHouseBeats.livingRoomId,
    FamilyHouseStep.q9CheckAbuela ||
    FamilyHouseStep.q9HungryChoice ||
    FamilyHouseStep.q9TakeGuineo ||
    FamilyHouseStep.q9EatGuineo ||
    FamilyHouseStep.q9AnotherGuineo ||
    FamilyHouseStep.q9EatSecondGuineo ||
    FamilyHouseStep.q10PickGuineo => FamilyHouseBeats.kitchenRoomId,
    FamilyHouseStep.q10GivePapaGuineo ||
    FamilyHouseStep.q10GoFrontJuice ||
    FamilyHouseStep.q10GivePapaJuice ||
    FamilyHouseStep.q11NeedMessy ||
    FamilyHouseStep.q11SitKidChair ||
    FamilyHouseStep.q11MamaChair ||
    FamilyHouseStep.q11KidSofa ||
    FamilyHouseStep.q12GoFrontWater => FamilyHouseBeats.livingRoomId,
    FamilyHouseStep.q12GoPatio => FamilyHouseBeats.frontRoomId,
    FamilyHouseStep.q12MeetSofia ||
    FamilyHouseStep.q12WaterFlowers ||
    FamilyHouseStep.q12WantPlay ||
    FamilyHouseStep.q12Ball1 ||
    FamilyHouseStep.q12Ball2 ||
    FamilyHouseStep.q12Ball3 ||
    FamilyHouseStep.q12SofiaPlays ||
    FamilyHouseStep.q12Goodbye ||
    FamilyHouseStep.q13GoBath => FamilyHouseBeats.patioRoomId,
    FamilyHouseStep.q13WashHands ||
    FamilyHouseStep.q13NeedHungry => FamilyHouseBeats.bathroomRoomId,
    FamilyHouseStep.q13TakeEat ||
    FamilyHouseStep.q14GoFront => FamilyHouseBeats.kitchenRoomId,
    FamilyHouseStep.q14NeedTired ||
    FamilyHouseStep.q14CheckCasa ||
    FamilyHouseStep.q14CheckCierra ||
    FamilyHouseStep.q14HelloAbuela ||
    FamilyHouseStep.q14NeedThirstJuice ||
    FamilyHouseStep.q14CheckSilla ||
    FamilyHouseStep.q14CheckVaso ||
    FamilyHouseStep.q14CheckToma ||
    FamilyHouseStep.q14AbuelaRests ||
    FamilyHouseStep.q15CheckAbre => FamilyHouseBeats.frontRoomId,
    FamilyHouseStep.q15CheckSeSienta ||
    FamilyHouseStep.q15NeedMessySelf => FamilyHouseBeats.livingRoomId,
    FamilyHouseStep.q15GoBedroom => FamilyHouseBeats.bathroomRoomId,
    FamilyHouseStep.q15SleepBed ||
    FamilyHouseStep.q15Done => FamilyHouseBeats.bedroomRoomId,
  };

  /// Populates [s] when initialized from an external `HouseLoopSave.questNumber`
  /// without a `scriptState` payload.
  static void applyExternalQuest(FamilyHouseState s, Object? rawQuest) {
    final q = rawQuest is num ? rawQuest.toInt().clamp(0, 16) : 0;
    if (q >= 16) {
      s.step = FamilyHouseStep.q15Done;
      s.quest = 15;
      s.firstHouseVisitDone = true;
      for (var i = 0; i <= 15; i++) {
        s.completedQuests.add('quest_house_${i.toString().padLeft(2, '0')}');
      }
      _applyBaselinePropsForStep(s, FamilyHouseStep.q15Done);
      return;
    }
    final step = switch (q) {
      1 => FamilyHouseStep.q1TapDoor,
      2 => FamilyHouseStep.q2HowAreYou,
      3 => FamilyHouseStep.q3PickWater1,
      4 => FamilyHouseStep.q4PickJuice,
      5 => FamilyHouseStep.q5PickWater1,
      6 => FamilyHouseStep.q6NeedThirst,
      7 => FamilyHouseStep.q7PickGlass,
      8 => FamilyHouseStep.q8EnterLiving,
      9 => FamilyHouseStep.q9EnterKitchen,
      10 => FamilyHouseStep.q10PickGuineo,
      11 => FamilyHouseStep.q11NeedMessy,
      12 => FamilyHouseStep.q12GoFrontWater,
      13 => FamilyHouseStep.q13GoBath,
      14 => FamilyHouseStep.q14GoFront,
      15 => FamilyHouseStep.q15NeedMessySelf,
      _ => FamilyHouseStep.q0SayMami,
    };
    s.step = step;
    s.quest = step.questNumber;
    for (var i = 0; i < q; i++) {
      s.completedQuests.add('quest_house_${i.toString().padLeft(2, '0')}');
    }
    _applyBaselinePropsForStep(s, step);
  }

  /// Migrates a V3 `scriptState` map into a clean V4.1 [FamilyHouseState].
  static void migrateV3Save(FamilyHouseState s, Map<String, Object?> data) {
    final target = v3ToV4Step(data['step'] as String?);
    s.scriptVersion = FamilyHouseState.currentScriptVersion;
    s.step = target;
    s.quest = target.questNumber;
    final startRoom = startRoomForStep(target);
    s.lastEnteredRoomId = startRoom;
    s.pendingMigrationRoomId = startRoom;
    s.clearHeld();
    s.abuelaHeldItemId = null;
    s.mamaHeldItemId = null;
    s.q06ChoseYes = null;
    s.q09ChoseYes = null;
    s.q09ChoseAnother = null;
    s.q12ChosePlay = null;
    s.q12Draw = null;
    s.patioBallsSwapped = false;
    s.lap = 1;
    s.lapRunning = false;
    s.firstHouseVisitDone = target == FamilyHouseStep.q15Done;
    s.lapCompletedQuests.clear();
    final rawDone = data['completedQuests'];
    if (rawDone is List) {
      for (final item in rawDone) {
        if (item is String && item.isNotEmpty) {
          s.completedQuests.add(item);
        }
      }
    }
    _applyBaselinePropsForStep(s, target);
  }

  static void _applyBaselinePropsForStep(
    FamilyHouseState s,
    FamilyHouseStep step,
  ) {
    // Guineo inventory on both sides of Q13.4 (§5.5 item 2).
    if (step.questNumber <= 9) {
      s.kitchenGuineo = 'on_table';
      s.guineoBunch = 0;
    } else if (step == FamilyHouseStep.q10PickGuineo) {
      s.kitchenGuineo = 'on_table';
      s.guineoBunch = 2;
    } else if (step.questNumber <= 12) {
      s.kitchenGuineo = 'given';
      s.guineoBunch = 1;
    } else if (step == FamilyHouseStep.q13GoBath ||
        step == FamilyHouseStep.q13WashHands ||
        step == FamilyHouseStep.q13NeedHungry) {
      s.kitchenGuineo = 'offered';
      s.guineoBunch = 1;
      s.abuelaHeldItemId = 'item_banana';
    } else {
      s.kitchenGuineo = 'eaten';
      s.guineoBunch = 0;
    }

    if (step.questNumber >= 6) {
      s.plantBig = 'blooming';
      s.plantSmall1 = 'blooming';
      s.plantSmall2 = 'blooming';
    }
    if (step.questNumber >= 13) {
      s.patioFlowers = 'blooming';
    }

    switch (step) {
      case FamilyHouseStep.q0SayMami:
        s.mamaFrontSpot = 'mama_spot';
      case FamilyHouseStep.q1TapDoor:
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q1TapWindow:
      case FamilyHouseStep.q1TapWindowAgain:
        s.mamaFrontSpot = 'mama_window_chat_spot';
      case FamilyHouseStep.q1MeetAbuela:
      case FamilyHouseStep.q2HowAreYou:
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.abuelaSpot = 'abuela_window_spot';
        s.mamaFrontSpot = 'mama_window_chat_spot';
      case FamilyHouseStep.q2OpenDoor:
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q3PickWater1:
      case FamilyHouseStep.q3GiveAbuela1:
      case FamilyHouseStep.q3PickWater2:
      case FamilyHouseStep.q3GiveAbuela2:
      case FamilyHouseStep.q4PickJuice:
      case FamilyHouseStep.q4GiveAbuela:
      case FamilyHouseStep.q4PickJuiceMama:
      case FamilyHouseStep.q4GiveMamaJuice:
      case FamilyHouseStep.q4PickWaterMama:
      case FamilyHouseStep.q4GiveMamaWater:
        s.porchShutters = 'closed';
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'guest_abuela_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
      case FamilyHouseStep.q5PickWater1:
      case FamilyHouseStep.q5WaterBig:
      case FamilyHouseStep.q5TapSmall:
      case FamilyHouseStep.q5PickWater2:
      case FamilyHouseStep.q5WaterSmall:
        s.porchShutters = 'closed';
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'mama_flowers_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
      case FamilyHouseStep.q6NeedThirst:
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'guest_abuela_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
        s.abuelaHeldItemId = 'item_water';
        s.porchTableWater = 'hidden';
      case FamilyHouseStep.q7PickGlass:
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'guest_abuela_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
        s.porchChairEmptyGlass = 'on_chair';
      case FamilyHouseStep.q7Goodbye:
        s.abuelaAt = 'porch';
        s.abuelaSpot = 'guest_abuela_spot';
        s.mamaFrontSpot = 'mama_serving_spot';
      case FamilyHouseStep.q7CheckVentana:
      case FamilyHouseStep.q7OpenWindow:
        s.mamaFrontSpot = 'mama_window_chat_spot';
      case FamilyHouseStep.q7CloseWindow:
      case FamilyHouseStep.q7CloseWindowFinal:
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.mamaFrontSpot = step == FamilyHouseStep.q7CloseWindowFinal
            ? 'mama_door_spot'
            : 'mama_window_chat_spot';
      case FamilyHouseStep.q8TapHouse:
      case FamilyHouseStep.q8CheckPuerta:
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q8GreetPapi:
        s.porchShutters = 'open';
        s.papaAt = 'at_window';
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q8OpenDoorPapi:
        s.porchShutters = 'open';
        s.papaAt = 'inside';
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q8EnterLiving:
        s.porchDoor = 'open';
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.livingRoomId;
      case FamilyHouseStep.q9EnterKitchen:
        s.porchDoor = 'open';
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
      case FamilyHouseStep.q9CheckAbuela:
      case FamilyHouseStep.q9HungryChoice:
      case FamilyHouseStep.q10PickGuineo:
        s.porchDoor = 'open';
      case FamilyHouseStep.q10GoFrontJuice:
      case FamilyHouseStep.q12GoFrontWater:
        s.porchDoor = 'open';
        s.doorMode = HouseDoorMode.unhelped;
        s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
      case FamilyHouseStep.q11NeedMessy:
        s.porchDoor = 'open';
        s.livingEmptyGlass = 'on_sofa';
      case FamilyHouseStep.q11SitKidChair:
      case FamilyHouseStep.q11MamaChair:
        s.porchDoor = 'open';
        s.livingEmptyGlass = 'on_table';
        s.papaLivingSpot = 'papa_sofa_spot';
      case FamilyHouseStep.q11KidSofa:
        s.porchDoor = 'open';
        s.livingEmptyGlass = 'on_table';
        s.papaLivingSpot = 'papa_sofa_spot';
        s.mamaSeatRoomId = FamilyHouseBeats.livingRoomId;
        s.mamaSeatId = 'living_chair_seat';
      case FamilyHouseStep.q13GoBath:
        s.porchDoor = 'open';
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
      case FamilyHouseStep.q13WashHands:
        s.porchDoor = 'open';
      case FamilyHouseStep.q13NeedHungry:
        s.porchDoor = 'open';
        s.bathroomSink = 'washed';
        s.doorMode = HouseDoorMode.unhelped;
        s.doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
      case FamilyHouseStep.q14GoFront:
        s.porchDoor = 'open';
        s.bathroomSink = 'washed';
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.frontRoomId;
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q14NeedTired:
      case FamilyHouseStep.q14CheckCasa:
        s.porchDoor = 'open';
        s.porchShutters = 'closed';
        s.abuelaAt = 'inside';
        s.porchUmbrella = 'on_chair';
        s.porchChairEmptyGlass = 'on_chair';
        s.bathroomSink = 'washed';
        s.mamaFrontSpot = 'mama_door_spot';
      case FamilyHouseStep.q14NeedThirstJuice:
      case FamilyHouseStep.q14CheckSilla:
      case FamilyHouseStep.q14CheckVaso:
        s.porchDoor = 'closed';
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.porchUmbrella = 'on_chair';
        s.porchChairEmptyGlass = 'on_chair';
        s.bathroomSink = 'washed';
      case FamilyHouseStep.q14CheckToma:
        s.porchDoor = 'closed';
        s.porchShutters = 'open';
        s.abuelaAt = 'at_window';
        s.porchUmbrella = 'on_chair';
        s.porchChairEmptyGlass = 'on_table';
        s.mamaSeatRoomId = FamilyHouseBeats.frontRoomId;
        s.mamaSeatId = 'porch_chair_mama';
        s.bathroomSink = 'washed';
      case FamilyHouseStep.q15CheckAbre:
        s.porchDoor = 'closed';
        s.porchShutters = 'open';
        s.abuelaAt = 'inside';
        s.papaAt = 'inside';
        s.mamaSeatRoomId = FamilyHouseBeats.frontRoomId;
        s.mamaSeatId = 'porch_chair_mama';
        s.bathroomSink = 'washed';
        s.eveningLight = true;
      case FamilyHouseStep.q15CheckSeSienta:
        s.porchDoor = 'open';
        s.porchShutters = 'open';
        s.papaLivingSpot = 'mama_guide_bedroom';
        s.bathroomSink = 'washed';
        s.eveningLight = true;
      case FamilyHouseStep.q15NeedMessySelf:
        s.porchDoor = 'open';
        s.porchShutters = 'open';
        s.papaLivingSpot = 'mama_guide_bedroom';
        s.mamaSeatRoomId = FamilyHouseBeats.livingRoomId;
        s.mamaSeatId = 'living_sofa_seat';
        s.doorMode = HouseDoorMode.unhelped;
        s.doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
        s.bathroomSink = 'washed';
        s.eveningLight = true;
      case FamilyHouseStep.q15GoBedroom:
        s.porchDoor = 'open';
        s.porchShutters = 'open';
        s.papaLivingSpot = 'papa_spot';
        s.bathroomSink = 'washed';
        s.doorMode = HouseDoorMode.guided;
        s.doorTargetRoomId = FamilyHouseBeats.bedroomRoomId;
        s.eveningLight = true;
      case FamilyHouseStep.q15SleepBed:
        s.porchDoor = 'open';
        s.porchShutters = 'open';
        s.papaLivingSpot = 'papa_spot';
        s.bathroomSink = 'washed';
        s.eveningLight = true;
      case FamilyHouseStep.q15Done:
        s.porchDoor = 'closed';
        s.porchShutters = 'open';
        s.dimmed = false;
        s.eveningLight = false;
        s.playerSeatId = null;
        s.playerSeatRoomId = null;
        s.bedroomBed = 'made';
        s.bathroomSink = 'washed';
      default:
        break;
    }
  }
}
