import 'package:feature_town/src/play/family_house_migration.dart';
import 'package:feature_town/src/play/house_door_guide.dart';

/// Every step in the 16-quest V4.1 listening-first house loop (`Q00.1`–`Q15.6`).
enum FamilyHouseStep {
  // Quest 0 (1 step)
  q0SayMami,

  // Quest 1 (4 steps)
  q1TapDoor,
  q1TapWindow,
  q1MeetAbuela,
  q1TapWindowAgain,

  // Quest 2 (3 steps)
  q2HowAreYou,
  q2OpenDoor,
  q2CloseDoor,

  // Quest 3 (4 steps)
  q3PickWater1,
  q3GiveAbuela1,
  q3PickWater2,
  q3GiveAbuela2,

  // Quest 4 (6 steps)
  q4PickJuice,
  q4GiveAbuela,
  q4PickJuiceMama,
  q4GiveMamaJuice,
  q4PickWaterMama,
  q4GiveMamaWater,

  // Quest 5 (5 steps)
  q5PickWater1,
  q5WaterBig,
  q5TapSmall,
  q5PickWater2,
  q5WaterSmall,

  // Quest 6 (5 steps)
  q6NeedThirst,
  q6AskWater,
  q6DrinkWater,
  q6JuiceOffer,
  q6DrinkJuice,

  // Quest 7 (7 steps)
  q7PickGlass,
  q7PutGlass,
  q7Goodbye,
  q7CheckVentana,
  q7CloseWindow,
  q7OpenWindow,
  q7CloseWindowFinal,

  // Quest 8 (5 steps)
  q8TapHouse,
  q8CheckPuerta,
  q8GreetPapi,
  q8OpenDoorPapi,
  q8EnterLiving,

  // Quest 9 (7 steps)
  q9EnterKitchen,
  q9CheckAbuela,
  q9HungryChoice,
  q9TakeGuineo,
  q9EatGuineo,
  q9AnotherGuineo,
  q9EatSecondGuineo,

  // Quest 10 (4 steps)
  q10PickGuineo,
  q10GivePapaGuineo,
  q10GoFrontJuice,
  q10GivePapaJuice,

  // Quest 11 (4 steps)
  q11NeedMessy,
  q11SitKidChair,
  q11MamaChair,
  q11KidSofa,

  // Quest 12 (10 steps)
  q12GoFrontWater,
  q12GoPatio,
  q12MeetSofia,
  q12WaterFlowers,
  q12WantPlay,
  q12Ball1,
  q12Ball2,
  q12Ball3,
  q12SofiaPlays,
  q12Goodbye,

  // Quest 13 (4 steps)
  q13GoBath,
  q13WashHands,
  q13NeedHungry,
  q13TakeEat,

  // Quest 14 (10 steps)
  q14GoFront,
  q14NeedTired,
  q14CheckCasa,
  q14CheckCierra,
  q14HelloAbuela,
  q14NeedThirstJuice,
  q14CheckSilla,
  q14CheckVaso,
  q14CheckToma,
  q14AbuelaRests,

  // Quest 15 (6 steps)
  q15CheckAbre,
  q15CheckSeSienta,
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
    q0SayMami => 0,
    q1TapDoor || q1TapWindow || q1MeetAbuela || q1TapWindowAgain => 1,
    q2HowAreYou || q2OpenDoor || q2CloseDoor => 2,
    q3PickWater1 || q3GiveAbuela1 || q3PickWater2 || q3GiveAbuela2 => 3,
    q4PickJuice ||
    q4GiveAbuela ||
    q4PickJuiceMama ||
    q4GiveMamaJuice ||
    q4PickWaterMama ||
    q4GiveMamaWater => 4,
    q5PickWater1 ||
    q5WaterBig ||
    q5TapSmall ||
    q5PickWater2 ||
    q5WaterSmall => 5,
    q6NeedThirst ||
    q6AskWater ||
    q6DrinkWater ||
    q6JuiceOffer ||
    q6DrinkJuice => 6,
    q7PickGlass ||
    q7PutGlass ||
    q7Goodbye ||
    q7CheckVentana ||
    q7CloseWindow ||
    q7OpenWindow ||
    q7CloseWindowFinal => 7,
    q8TapHouse ||
    q8CheckPuerta ||
    q8GreetPapi ||
    q8OpenDoorPapi ||
    q8EnterLiving => 8,
    q9EnterKitchen ||
    q9CheckAbuela ||
    q9HungryChoice ||
    q9TakeGuineo ||
    q9EatGuineo ||
    q9AnotherGuineo ||
    q9EatSecondGuineo => 9,
    q10PickGuineo ||
    q10GivePapaGuineo ||
    q10GoFrontJuice ||
    q10GivePapaJuice => 10,
    q11NeedMessy || q11SitKidChair || q11MamaChair || q11KidSofa => 11,
    q12GoFrontWater ||
    q12GoPatio ||
    q12MeetSofia ||
    q12WaterFlowers ||
    q12WantPlay ||
    q12Ball1 ||
    q12Ball2 ||
    q12Ball3 ||
    q12SofiaPlays ||
    q12Goodbye => 12,
    q13GoBath || q13WashHands || q13NeedHungry || q13TakeEat => 13,
    q14GoFront ||
    q14NeedTired ||
    q14CheckCasa ||
    q14CheckCierra ||
    q14HelloAbuela ||
    q14NeedThirstJuice ||
    q14CheckSilla ||
    q14CheckVaso ||
    q14CheckToma ||
    q14AbuelaRests => 14,
    q15CheckAbre ||
    q15CheckSeSienta ||
    q15NeedMessySelf ||
    q15GoBedroom ||
    q15SleepBed ||
    q15Done => 15,
  };
}

/// Cross-room state for [FamilyHouseScript], persisted in
/// `HouseLoopSave.scriptState`.
final class FamilyHouseState {
  static const int currentScriptVersion = 4;

  int scriptVersion = currentScriptVersion;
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
  String porchTableWater = 'shown';
  String porchTableJuice = 'shown';
  String plantBig = 'drooping';
  String plantSmall1 = 'drooping';
  String plantSmall2 = 'drooping';
  String abuelaAt = 'inside';
  String abuelaSpot = 'abuela_window_spot';
  bool abuelaArrivalPending = false;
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
  String? papaLivingSeatId;
  String kitchenGuineo = 'on_table';
  int guineoBunch = 0;
  bool abuelaKitchenSeated = false;
  String patioFlowers = 'thirsty';
  String patioBallBig = 'idle';
  String patioBallSmall = 'idle';
  bool patioBallsSwapped = false;
  String? q12Draw;
  bool hermanaBackTurned = false;
  String bathroomSink = 'idle';
  String bedroomBed = 'idle';

  // V4.1 deck & lap state.
  bool firstHouseVisitDone = false;
  int lap = 1;
  final Set<String> roundServed = <String>{};
  final List<String> lapPlan = <String>[];
  final Set<String> lapServed = <String>{};
  final Set<String> usedClipIds = <String>{};
  final Set<String> lapCompletedQuests = <String>{};
  bool lapRunning = false;
  String? pendingReplayRoomId;
  String? pendingMigrationRoomId;
  int? pendingSleepFromDay;

  // Branch flags.
  // Transient presentation gates. Entry reconstructs them from the current step.
  String? pendingRequest;
  final Set<String> queuedExposures = {};
  String? activeExposure;
  bool papaAskedForJuice = false;
  bool waitingForOpenPraise = false;
  bool acceptingChoice = false;
  bool micNotice = false;
  bool get smallWatered => plantSmall1 == 'watered' || plantSmall2 == 'watered';
  bool? q06ChoseYes;
  bool? q09ChoseYes;
  bool? q09ChoseAnother;
  bool? q12ChosePlay;

  // Turn & step locals.
  bool turnActive = false;
  bool turnAwaitingAutoReply = false;
  bool turnModelPlaying = false;
  int turnMissCount = 0;
  int q00Strikes = 0;
  bool turnRedirectUsed = false;
  bool modelHeardWritten = false;
  bool p3bFallbackPending = false;
  String? pendingMicOpenLineKey;
  bool q00MicTutorialStarted = false;
  bool q01HouseOutlineActive = false;
  bool badgePulseShown = false;
  bool q06DeclineWalkPending = false;
  bool q12PlayPausePending = false;
  bool q14DuskPausePending = false;
  bool q13PostEatLinesPending = false;
  bool q15SinkHelpShown = false;
  bool q12Ball1WrongCancelled = false;
  bool q12Ball2WrongCancelled = false;

  // Step-local guidance / speech / check flags.
  int silentCount = 0;
  bool helpShown = false;
  bool bubblesForced = false;
  bool q14ChairHelped = false;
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
  final Set<String> visitedRooms = <String>{};

  /// Creates a clean V4.1 replay lap state from [previous], copying only the
  /// lifetime `completedQuests` and cross-lap deck fields (§5.5 item 7).
  static FamilyHouseState forReplayLap(
    FamilyHouseState previous, {
    required List<String> nextLapPlan,
  }) {
    final next = FamilyHouseState()
      ..firstHouseVisitDone = previous.firstHouseVisitDone
      ..lap = previous.lap + 1
      ..roundServed.addAll(previous.roundServed)
      ..lapPlan.addAll(nextLapPlan)
      ..bedroomBed = 'made'
      ..lapRunning = true
      ..pendingReplayRoomId = 'family_house_front'
      ..completedQuests.addAll(previous.completedQuests)
      ..visitedRooms.addAll(previous.visitedRooms);
    next.step = FamilyHouseStep.q1TapDoor;
    next.quest = FamilyHouseStep.q1TapDoor.questNumber;
    return next;
  }

  /// Copies all persisted fields from [other] in place.
  void copyFrom(FamilyHouseState other) => restoreFrom(other.toJson());

  void clearPlayback() {
    pendingRequest = null;
    waitingForOpenPraise = false;
    queuedExposures.clear();
    activeExposure = null;
  }

  void resetStepLocals() {
    acceptingChoice = false;
    micNotice = false;
    silentCount = 0;
    helpShown = false;
    bubblesForced = false;
    introSpokenForStep = false;
    pointedTargetId = null;
    lastPromptLineKey = null;
    lastPromptSpeakerId = null;
    turnActive = false;
    turnAwaitingAutoReply = false;
    turnModelPlaying = false;
    turnMissCount = 0;
    q00Strikes = 0;
    turnRedirectUsed = false;
    modelHeardWritten = false;
    p3bFallbackPending = false;
    pendingMicOpenLineKey = null;
    q00MicTutorialStarted = false;
    q01HouseOutlineActive = false;
    badgePulseShown = false;
    q06DeclineWalkPending = false;
    q12PlayPausePending = false;
    q14DuskPausePending = false;
    q13PostEatLinesPending = false;
    q15SinkHelpShown = false;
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
    'scriptVersion': scriptVersion,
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
    'porchTableWater': porchTableWater,
    'porchTableJuice': porchTableJuice,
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
    'papaLivingSeatId': papaLivingSeatId,
    'kitchenGuineo': kitchenGuineo,
    'guineoBunch': guineoBunch,
    'abuelaKitchenSeated': abuelaKitchenSeated,
    'patioFlowers': patioFlowers,
    'patioBallBig': patioBallBig,
    'patioBallSmall': patioBallSmall,
    'patioBallsSwapped': patioBallsSwapped,
    'q12Draw': q12Draw,
    'hermanaBackTurned': hermanaBackTurned,
    'bathroomSink': bathroomSink,
    'bedroomBed': bedroomBed,
    'firstHouseVisitDone': firstHouseVisitDone,
    'lap': lap,
    'roundServed': roundServed.toList()..sort(),
    'lapPlan': List<String>.of(lapPlan),
    'lapServed': lapServed.toList()..sort(),
    'usedClipIds': usedClipIds.toList()..sort(),
    'lapCompletedQuests': lapCompletedQuests.toList()..sort(),
    'lapRunning': lapRunning,
    'pendingReplayRoomId': pendingReplayRoomId,
    'pendingMigrationRoomId': pendingMigrationRoomId,
    'pendingSleepFromDay': pendingSleepFromDay,
    'q06ChoseYes': q06ChoseYes,
    'q09ChoseYes': q09ChoseYes,
    'q09ChoseAnother': q09ChoseAnother,
    'q12ChosePlay': q12ChosePlay,
    'turnActive': turnActive,
    'turnAwaitingAutoReply': turnAwaitingAutoReply,
    'turnModelPlaying': turnModelPlaying,
    'turnMissCount': turnMissCount,
    'q00Strikes': q00Strikes,
    'turnRedirectUsed': turnRedirectUsed,
    'modelHeardWritten': modelHeardWritten,
    'p3bFallbackPending': p3bFallbackPending,
    'pendingMicOpenLineKey': pendingMicOpenLineKey,
    'q00MicTutorialStarted': q00MicTutorialStarted,
    'q01HouseOutlineActive': q01HouseOutlineActive,
    'badgePulseShown': badgePulseShown,
    'q06DeclineWalkPending': q06DeclineWalkPending,
    'q12PlayPausePending': q12PlayPausePending,
    'q14DuskPausePending': q14DuskPausePending,
    'q13PostEatLinesPending': q13PostEatLinesPending,
    'q15SinkHelpShown': q15SinkHelpShown,
    'q12Ball1WrongCancelled': q12Ball1WrongCancelled,
    'q12Ball2WrongCancelled': q12Ball2WrongCancelled,
    'silentCount': silentCount,
    'helpShown': helpShown,
    'bubblesForced': bubblesForced,
    'q14ChairHelped': q14ChairHelped,
    'eveningLight': eveningLight,
    'dimmed': dimmed,
    'introSpokenForStep': introSpokenForStep,
    'lastEnteredRoomId': lastEnteredRoomId,
    'pointedTargetId': pointedTargetId,
    'outstandingBeats': {...queuedExposures, ?activeExposure}.toList(),
    'lastPromptLineKey': lastPromptLineKey,
    'lastPromptSpeakerId': lastPromptSpeakerId,
    'doorMode': doorMode.name,
    'doorTargetRoomId': doorTargetRoomId,
    'doorWasHelped': doorWasHelped,
    'completedQuests': completedQuests.toList()..sort(),
    'visitedRooms': visitedRooms.toList()..sort(),
  };

  void restoreFrom(Map<String, Object?> data) {
    final defaults = FamilyHouseState();
    if (data['fromExternalSave'] == true) {
      copyFrom(defaults);
      FamilyHouseMigration.applyExternalQuest(this, data['quest']);
      return;
    }
    if (data['scriptVersion'] != currentScriptVersion) {
      copyFrom(defaults);
      FamilyHouseMigration.migrateV3Save(this, data);
      return;
    }

    scriptVersion = currentScriptVersion;
    step = FamilyHouseStep.fromName(data['step'] as String?);
    final q = data['quest'];
    quest = q is num ? q.toInt().clamp(0, 15) : step.questNumber;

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
    porchTableWater = (data['porchTableWater'] as String?) ?? 'shown';
    porchTableJuice = (data['porchTableJuice'] as String?) ?? 'shown';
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
    papaLivingSeatId = data['papaLivingSeatId'] as String?;
    kitchenGuineo = (data['kitchenGuineo'] as String?) ?? 'on_table';
    guineoBunch = (data['guineoBunch'] as num?)?.toInt().clamp(0, 4) ?? 0;
    abuelaKitchenSeated = data['abuelaKitchenSeated'] == true;
    patioFlowers = (data['patioFlowers'] as String?) ?? 'thirsty';
    patioBallBig = (data['patioBallBig'] as String?) ?? 'idle';
    patioBallSmall = (data['patioBallSmall'] as String?) ?? 'idle';
    patioBallsSwapped = data['patioBallsSwapped'] == true;
    q12Draw = data['q12Draw'] as String?;
    hermanaBackTurned = data['hermanaBackTurned'] == true;
    bathroomSink = (data['bathroomSink'] as String?) ?? 'idle';
    bedroomBed = (data['bedroomBed'] as String?) ?? 'idle';

    firstHouseVisitDone = data['firstHouseVisitDone'] == true;
    lap = (data['lap'] as num?)?.toInt() ?? 1;
    _readStringSet(data['roundServed'], roundServed);
    lapPlan.clear();
    final rawPlan = data['lapPlan'];
    if (rawPlan is List) {
      for (final item in rawPlan) {
        if (item is String && item.isNotEmpty) lapPlan.add(item);
      }
    }
    _readStringSet(data['lapServed'], lapServed);
    _readStringSet(data['usedClipIds'], usedClipIds);
    _readStringSet(data['lapCompletedQuests'], lapCompletedQuests);
    lapRunning = data['lapRunning'] == true;
    pendingReplayRoomId = data['pendingReplayRoomId'] as String?;
    pendingMigrationRoomId = data['pendingMigrationRoomId'] as String?;
    final rawPendingSleep = data['pendingSleepFromDay'];
    pendingSleepFromDay = rawPendingSleep is num
        ? rawPendingSleep.toInt()
        : null;

    q06ChoseYes = data['q06ChoseYes'] is bool
        ? data['q06ChoseYes'] as bool
        : null;
    q09ChoseYes = data['q09ChoseYes'] is bool
        ? data['q09ChoseYes'] as bool
        : null;
    q09ChoseAnother = data['q09ChoseAnother'] is bool
        ? data['q09ChoseAnother'] as bool
        : null;
    q12ChosePlay = data['q12ChosePlay'] is bool
        ? data['q12ChosePlay'] as bool
        : null;

    turnActive = data['turnActive'] == true;
    turnAwaitingAutoReply = data['turnAwaitingAutoReply'] == true;
    turnModelPlaying = data['turnModelPlaying'] == true;
    turnMissCount = (data['turnMissCount'] as num?)?.toInt() ?? 0;
    q00Strikes = (data['q00Strikes'] as num?)?.toInt() ?? 0;
    turnRedirectUsed = data['turnRedirectUsed'] == true;
    modelHeardWritten = data['modelHeardWritten'] == true;
    p3bFallbackPending = data['p3bFallbackPending'] == true;
    pendingMicOpenLineKey = data['pendingMicOpenLineKey'] as String?;
    q00MicTutorialStarted = data['q00MicTutorialStarted'] == true;
    q01HouseOutlineActive = data['q01HouseOutlineActive'] == true;
    badgePulseShown = data['badgePulseShown'] == true;
    q06DeclineWalkPending = data['q06DeclineWalkPending'] == true;
    q12PlayPausePending = data['q12PlayPausePending'] == true;
    q14DuskPausePending = data['q14DuskPausePending'] == true;
    q13PostEatLinesPending = data['q13PostEatLinesPending'] == true;
    q15SinkHelpShown = data['q15SinkHelpShown'] == true;
    q12Ball1WrongCancelled = data['q12Ball1WrongCancelled'] == true;
    q12Ball2WrongCancelled = data['q12Ball2WrongCancelled'] == true;

    silentCount = (data['silentCount'] as num?)?.toInt() ?? 0;
    helpShown = data['helpShown'] == true;
    bubblesForced = data['bubblesForced'] == true;
    q14ChairHelped = data['q14ChairHelped'] == true;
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
    _readStringSet(data['completedQuests'], completedQuests);
    _readStringSet(data['visitedRooms'], visitedRooms);

    if (abuelaAt == 'window') abuelaAt = 'at_window';
    if (papaAt == 'window' || papaAt == 'door') {
      papaAt = step == FamilyHouseStep.q15CheckAbre ? 'inside' : 'at_window';
    }

    // One ordinary-reload recovery (§5.5 item 2): an interrupted Q13.4 handoff
    // loads back into Abuela's hand with the kid's hand empty.
    if (step == FamilyHouseStep.q13TakeEat && kitchenGuineo == 'held') {
      kitchenGuineo = 'offered';
      clearHeld();
      abuelaHeldItemId = 'item_banana';
    }

    // Clear transient in-flight turn/playback flags on reload so dead audio
    // callbacks cannot hang the loop.
    clearPlayback();
    _readStringSet(data['outstandingBeats'], queuedExposures);
    if (step == FamilyHouseStep.q2CloseDoor && porchDoor == 'open') {
      abuelaAt = 'porch';
      abuelaSpot = 'guest_abuela_spot';
    }
    papaAskedForJuice = false;
    acceptingChoice = false;
    micNotice = false;
    final wasMidPlayback =
        turnActive ||
        turnModelPlaying ||
        turnAwaitingAutoReply ||
        p3bFallbackPending ||
        q06DeclineWalkPending ||
        q12PlayPausePending ||
        q14DuskPausePending ||
        q13PostEatLinesPending;
    turnActive = false;
    turnModelPlaying = false;
    turnAwaitingAutoReply = false;
    turnMissCount = 0;
    turnRedirectUsed = false;
    p3bFallbackPending = false;
    pendingMicOpenLineKey = null;

    final isAutoOrEligeStep =
        step == FamilyHouseStep.q2HowAreYou ||
        step == FamilyHouseStep.q6AskWater ||
        step == FamilyHouseStep.q14HelloAbuela ||
        step == FamilyHouseStep.q12SofiaPlays ||
        step == FamilyHouseStep.q6JuiceOffer ||
        step == FamilyHouseStep.q9HungryChoice ||
        step == FamilyHouseStep.q9AnotherGuineo ||
        step == FamilyHouseStep.q12WantPlay;
    final isLineDrivenStep =
        step == FamilyHouseStep.q1TapDoor ||
        step == FamilyHouseStep.q1MeetAbuela ||
        step == FamilyHouseStep.q1TapWindowAgain ||
        step == FamilyHouseStep.q5WaterSmall ||
        step == FamilyHouseStep.q7Goodbye ||
        step == FamilyHouseStep.q8GreetPapi ||
        step == FamilyHouseStep.q10GivePapaGuineo ||
        step == FamilyHouseStep.q12MeetSofia ||
        step == FamilyHouseStep.q12Goodbye ||
        step == FamilyHouseStep.q13TakeEat ||
        step == FamilyHouseStep.q14AbuelaRests;
    final isQ00MidTutorial =
        step == FamilyHouseStep.q0SayMami &&
        (q00MicTutorialStarted || introSpokenForStep);

    if (wasMidPlayback ||
        isAutoOrEligeStep ||
        isLineDrivenStep ||
        isQ00MidTutorial) {
      introSpokenForStep = false;
    }
    if (isQ00MidTutorial) {
      q00MicTutorialStarted = false;
      q00Strikes = 0;
    }
    if (step == FamilyHouseStep.q1TapWindowAgain &&
        abuelaAt == 'at_window' &&
        porchShutters == 'open') {
      abuelaAt = 'inside';
      porchShutters = 'closed';
    }
    q06DeclineWalkPending =
        step == FamilyHouseStep.q6JuiceOffer && q06ChoseYes == false;
    if (q12PlayPausePending) {
      q12PlayPausePending = false;
    }
    if (q14DuskPausePending) {
      q14DuskPausePending = false;
    }
    if (step == FamilyHouseStep.q14AbuelaRests) {
      abuelaAt = 'at_window';
      porchShutters = 'open';
    }
    if (q13PostEatLinesPending) {
      q13PostEatLinesPending = false;
    }
  }

  static void _readStringSet(Object? raw, Set<String> target) {
    target.clear();
    if (raw is List) {
      for (final item in raw) {
        if (item is String && item.isNotEmpty) target.add(item);
      }
    }
  }
}
