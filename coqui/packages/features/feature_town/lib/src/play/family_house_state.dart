import 'package:feature_town/src/play/house_door_guide.dart';

/// Every step in the 16-quest V3 house loop.
enum FamilyHouseStep {
  q0SayMami,
  q0SayHola,
  q1TapDoor,
  q1TapWindow,
  q1SayHolaAbuela,
  q1TapWindowAgain,
  q2SayBien,
  q2OpenDoor,
  q3PickWater1,
  q3GiveAbuela1,
  q3SayDeNada1,
  q3PickWater2,
  q3GiveAbuela2,
  q3SayDeNada2,
  q4CheckBien,
  q4PickJuice,
  q4GiveAbuela,
  q4SayDeNada,
  q4PickWaterMama,
  q4GiveMamaWater,
  q4PickJuiceMama,
  q4GiveMamaJuice,
  q5PickWater1,
  q5WaterBig,
  q5TapSmall,
  q5PickWater2,
  q5WaterSmall,
  q6NeedThirstWater,
  q6SayPorFavor1,
  q6TakeJuice1,
  q6SayGracias1,
  q6SayPorFavor2,
  q6TakeJuice2,
  q6SayGracias2,
  q7PickGlass,
  q7PutGlass,
  q7CheckVentana,
  q7CloseWindow1,
  q7OpenWindow1,
  q7CloseWindow2,
  q7OpenWindow2,
  q7SayAdios,
  q7CloseWindowFinal,
  q8TapHouse,
  q8CheckPuertaToca,
  q8CheckHolaPapi,
  q8CheckAbre,
  q8EnterLiving,
  q9EnterKitchen,
  q9CheckAbuela,
  q9SaySi,
  q9CheckPorFavor,
  q9CheckToma,
  q9CheckGracias,
  q9EatGuineo,
  q9SayNo,
  q10PickGuineo,
  q10GivePapaGuineo,
  q10CheckDeNada,
  q10GoFrontJuice,
  q10GivePapaJuice,
  q10SayDeNadaFinal,
  q11NeedMessy,
  q11SitKidChair,
  q11MamaChair,
  q11KidSofa,
  q12GoFrontWater,
  q12GoPatio,
  q12SayHolaSofia,
  q12CheckSi,
  q12WaterFlowers,
  q12CheckNo,
  q12CheckBall1,
  q12CheckBall2,
  q12CheckAdios,
  q13GoBath,
  q13WashHands,
  q13NeedHungry,
  q14GoFront,
  q14NeedTired,
  q14CheckCierra,
  q14CheckCasa,
  q14NeedThirstJuice,
  q14CheckSilla,
  q14CheckVaso,
  q14PutGlassTable,
  q14CheckSeSienta,
  q15NeedMessySelf,
  q15GoBedroom,
  q15SleepBed,
  q15Done;

  static FamilyHouseStep fromName(String? raw) {
    if (raw == null || raw.isEmpty) return FamilyHouseStep.q0SayMami;
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return FamilyHouseStep.q0SayMami;
  }

  /// Quest number (`0`..`15`) that owns this step.
  int get questNumber => switch (this) {
    q0SayMami || q0SayHola => 0,
    q1TapDoor || q1TapWindow || q1SayHolaAbuela || q1TapWindowAgain => 1,
    q2SayBien || q2OpenDoor => 2,
    q3PickWater1 ||
    q3GiveAbuela1 ||
    q3SayDeNada1 ||
    q3PickWater2 ||
    q3GiveAbuela2 ||
    q3SayDeNada2 => 3,
    q4CheckBien ||
    q4PickJuice ||
    q4GiveAbuela ||
    q4SayDeNada ||
    q4PickWaterMama ||
    q4GiveMamaWater ||
    q4PickJuiceMama ||
    q4GiveMamaJuice => 4,
    q5PickWater1 ||
    q5WaterBig ||
    q5TapSmall ||
    q5PickWater2 ||
    q5WaterSmall => 5,
    q6NeedThirstWater ||
    q6SayPorFavor1 ||
    q6TakeJuice1 ||
    q6SayGracias1 ||
    q6SayPorFavor2 ||
    q6TakeJuice2 ||
    q6SayGracias2 => 6,
    q7PickGlass ||
    q7PutGlass ||
    q7CheckVentana ||
    q7CloseWindow1 ||
    q7OpenWindow1 ||
    q7CloseWindow2 ||
    q7OpenWindow2 ||
    q7SayAdios ||
    q7CloseWindowFinal => 7,
    q8TapHouse ||
    q8CheckPuertaToca ||
    q8CheckHolaPapi ||
    q8CheckAbre ||
    q8EnterLiving => 8,
    q9EnterKitchen ||
    q9CheckAbuela ||
    q9SaySi ||
    q9CheckPorFavor ||
    q9CheckToma ||
    q9CheckGracias ||
    q9EatGuineo ||
    q9SayNo => 9,
    q10PickGuineo ||
    q10GivePapaGuineo ||
    q10CheckDeNada ||
    q10GoFrontJuice ||
    q10GivePapaJuice ||
    q10SayDeNadaFinal => 10,
    q11NeedMessy || q11SitKidChair || q11MamaChair || q11KidSofa => 11,
    q12GoFrontWater ||
    q12GoPatio ||
    q12SayHolaSofia ||
    q12CheckSi ||
    q12WaterFlowers ||
    q12CheckNo ||
    q12CheckBall1 ||
    q12CheckBall2 ||
    q12CheckAdios => 12,
    q13GoBath || q13WashHands || q13NeedHungry => 13,
    q14GoFront ||
    q14NeedTired ||
    q14CheckCierra ||
    q14CheckCasa ||
    q14NeedThirstJuice ||
    q14CheckSilla ||
    q14CheckVaso ||
    q14PutGlassTable ||
    q14CheckSeSienta => 14,
    q15NeedMessySelf || q15GoBedroom || q15SleepBed || q15Done => 15,
  };
}

/// Cross-room state for [FamilyHouseScript], persisted in
/// `HouseLoopSave.scriptState`.
final class FamilyHouseState {
  int quest = 0;
  FamilyHouseStep step = FamilyHouseStep.q0SayMami;

  // Held item carried by the learner across all 6 rooms.
  String? heldItemId;
  String? heldPropId;
  String? heldLiquidId;
  bool heldCanDrink = false;

  // Player seat (room-local, cleared on room change).
  String? playerSeatId;
  String? playerSeatRoomId;

  // Porch props & actors.
  String porchDoor = 'closed';
  String porchShutters = 'closed';
  String porchUmbrella = 'off';
  String porchChairEmptyGlass = 'off';
  String plantBig = 'drooping';
  String plantSmall1 = 'drooping';
  String plantSmall2 = 'drooping';
  String abuelaAt = 'inside';
  String abuelaSpot = 'abuela_window_spot';
  bool abuelaBackTurned = false;
  String? abuelaHeldItemId;
  String papaAt = 'inside';
  String mamaFrontSpot = 'mama_spot';
  String? mamaHeldItemId;
  String? mamaSeatId;
  String? mamaSeatRoomId;

  // Inside room props & actors.
  String livingEmptyGlass = 'hidden';
  String papaLivingSpot = 'chair_living_spot';
  String kitchenGuineo = 'on_table';
  String patioFlowers = 'thirsty';
  String patioBallBig = 'idle';
  String patioBallSmall = 'idle';
  bool q12SwapSmallFirst = false;
  bool hermanaBackTurned = false;
  String bathroomSink = 'idle';
  String bedroomBed = 'idle';

  // Step-local guidance / speech / check flags.
  int silentCount = 0;
  bool helpShown = false;
  bool bubblesForced = false;
  bool q14ChairHelped = false;
  bool q12SiMissed = false;
  bool q12FirstBallMissed = false;
  bool eveningLight = false;
  bool dimmed = false;
  bool introSpokenForStep = false;
  String? lastEnteredRoomId;
  String? pointedTargetId;
  String? lastPromptLineKey;
  String? lastPromptSpeakerId;

  // Cross-room door guide state.
  HouseDoorMode doorMode = HouseDoorMode.quiet;
  String? doorTargetRoomId;
  bool doorWasHelped = false;

  final Set<String> completedQuests = <String>{};

  void resetStepLocals() {
    silentCount = 0;
    helpShown = false;
    bubblesForced = false;
    introSpokenForStep = false;
    pointedTargetId = null;
    lastPromptLineKey = null;
    lastPromptSpeakerId = null;
  }

  void setHeld({
    required String itemId,
    required String propId,
    String? liquidId,
    bool canDrink = false,
  }) {
    heldItemId = itemId;
    heldPropId = propId;
    heldLiquidId = liquidId;
    heldCanDrink = canDrink;
  }

  void clearHeld() {
    heldItemId = null;
    heldPropId = null;
    heldLiquidId = null;
    heldCanDrink = false;
  }

  Map<String, Object?> toJson() => {
    'quest': quest,
    'step': step.name,
    'heldItemId': heldItemId,
    'heldPropId': heldPropId,
    'heldLiquidId': heldLiquidId,
    'heldCanDrink': heldCanDrink,
    'playerSeatId': playerSeatId,
    'playerSeatRoomId': playerSeatRoomId,
    'porchDoor': porchDoor,
    'porchShutters': porchShutters,
    'porchUmbrella': porchUmbrella,
    'porchChairEmptyGlass': porchChairEmptyGlass,
    'plantBig': plantBig,
    'plantSmall1': plantSmall1,
    'plantSmall2': plantSmall2,
    'abuelaAt': abuelaAt,
    'abuelaSpot': abuelaSpot,
    'abuelaBackTurned': abuelaBackTurned,
    'abuelaHeldItemId': abuelaHeldItemId,
    'papaAt': papaAt,
    'mamaFrontSpot': mamaFrontSpot,
    'mamaHeldItemId': mamaHeldItemId,
    'mamaSeatId': mamaSeatId,
    'mamaSeatRoomId': mamaSeatRoomId,
    'livingEmptyGlass': livingEmptyGlass,
    'papaLivingSpot': papaLivingSpot,
    'kitchenGuineo': kitchenGuineo,
    'patioFlowers': patioFlowers,
    'patioBallBig': patioBallBig,
    'patioBallSmall': patioBallSmall,
    'q12SwapSmallFirst': q12SwapSmallFirst,
    'hermanaBackTurned': hermanaBackTurned,
    'bathroomSink': bathroomSink,
    'bedroomBed': bedroomBed,
    'silentCount': silentCount,
    'helpShown': helpShown,
    'bubblesForced': bubblesForced,
    'q14ChairHelped': q14ChairHelped,
    'q12SiMissed': q12SiMissed,
    'q12FirstBallMissed': q12FirstBallMissed,
    'eveningLight': eveningLight,
    'dimmed': dimmed,
    'introSpokenForStep': introSpokenForStep,
    'lastEnteredRoomId': lastEnteredRoomId,
    'pointedTargetId': pointedTargetId,
    'lastPromptLineKey': lastPromptLineKey,
    'lastPromptSpeakerId': lastPromptSpeakerId,
    'doorMode': doorMode.name,
    'doorTargetRoomId': doorTargetRoomId,
    'doorWasHelped': doorWasHelped,
    'completedQuests': completedQuests.toList()..sort(),
  };

  void restoreFrom(Map<String, Object?> data) {
    final q = data['quest'];
    if (q is num) quest = q.toInt().clamp(0, 15);
    if (data['fromExternalSave'] == true) {
      for (var i = 0; i < quest; i++) {
        completedQuests.add('quest_house_${i.toString().padLeft(2, '0')}');
      }
      if (quest >= 8) {
        porchDoor = 'open';
        porchShutters = 'closed';
        abuelaAt = 'porch';
        abuelaSpot = 'abuela_door_spot';
      }
      step = switch (quest) {
        1 => FamilyHouseStep.q1TapDoor,
        2 => FamilyHouseStep.q2SayBien,
        3 => FamilyHouseStep.q3PickWater1,
        4 => FamilyHouseStep.q4CheckBien,
        5 => FamilyHouseStep.q5PickWater1,
        6 => FamilyHouseStep.q6NeedThirstWater,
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
      return;
    }
    step = FamilyHouseStep.fromName(data['step'] as String?);
    heldItemId = data['heldItemId'] as String?;
    heldPropId = data['heldPropId'] as String?;
    heldLiquidId = data['heldLiquidId'] as String?;
    heldCanDrink = data['heldCanDrink'] == true;
    playerSeatId = data['playerSeatId'] as String?;
    playerSeatRoomId = data['playerSeatRoomId'] as String?;
    porchDoor = (data['porchDoor'] as String?) ?? 'closed';
    porchShutters = (data['porchShutters'] as String?) ?? 'closed';
    porchUmbrella = (data['porchUmbrella'] as String?) ?? 'off';
    porchChairEmptyGlass = (data['porchChairEmptyGlass'] as String?) ?? 'off';
    plantBig = (data['plantBig'] as String?) ?? 'drooping';
    plantSmall1 = (data['plantSmall1'] as String?) ?? 'drooping';
    plantSmall2 = (data['plantSmall2'] as String?) ?? 'drooping';
    abuelaAt = (data['abuelaAt'] as String?) ?? 'inside';
    abuelaSpot = (data['abuelaSpot'] as String?) ?? 'abuela_window_spot';
    abuelaBackTurned = data['abuelaBackTurned'] == true;
    abuelaHeldItemId = data['abuelaHeldItemId'] as String?;
    papaAt = (data['papaAt'] as String?) ?? 'inside';
    mamaFrontSpot = (data['mamaFrontSpot'] as String?) ?? 'mama_spot';
    mamaHeldItemId = data['mamaHeldItemId'] as String?;
    mamaSeatId = data['mamaSeatId'] as String?;
    mamaSeatRoomId = data['mamaSeatRoomId'] as String?;
    livingEmptyGlass = (data['livingEmptyGlass'] as String?) ?? 'hidden';
    papaLivingSpot = (data['papaLivingSpot'] as String?) ?? 'chair_living_spot';
    kitchenGuineo = (data['kitchenGuineo'] as String?) ?? 'on_table';
    patioFlowers = (data['patioFlowers'] as String?) ?? 'thirsty';
    patioBallBig = (data['patioBallBig'] as String?) ?? 'idle';
    patioBallSmall = (data['patioBallSmall'] as String?) ?? 'idle';
    q12SwapSmallFirst = data['q12SwapSmallFirst'] == true;
    hermanaBackTurned = data['hermanaBackTurned'] == true;
    bathroomSink = (data['bathroomSink'] as String?) ?? 'idle';
    bedroomBed = (data['bedroomBed'] as String?) ?? 'idle';
    silentCount = (data['silentCount'] as num?)?.toInt() ?? 0;
    helpShown = data['helpShown'] == true;
    bubblesForced = data['bubblesForced'] == true;
    q14ChairHelped = data['q14ChairHelped'] == true;
    q12SiMissed = data['q12SiMissed'] == true;
    q12FirstBallMissed = data['q12FirstBallMissed'] == true;
    eveningLight = data['eveningLight'] == true;
    dimmed = data['dimmed'] == true;
    introSpokenForStep = data['introSpokenForStep'] == true;
    lastEnteredRoomId = data['lastEnteredRoomId'] as String?;
    pointedTargetId = data['pointedTargetId'] as String?;
    lastPromptLineKey = data['lastPromptLineKey'] as String?;
    lastPromptSpeakerId = data['lastPromptSpeakerId'] as String?;
    final rawMode = data['doorMode'] as String?;
    doorMode = HouseDoorMode.values.firstWhere(
      (m) => m.name == rawMode,
      orElse: () => HouseDoorMode.quiet,
    );
    doorTargetRoomId = data['doorTargetRoomId'] as String?;
    doorWasHelped = data['doorWasHelped'] == true;
    completedQuests.clear();
    final rawDone = data['completedQuests'];
    if (rawDone is List) {
      for (final item in rawDone) {
        if (item is String && item.isNotEmpty) completedQuests.add(item);
      }
    }
  }
}
