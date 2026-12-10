import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Shared quest IDs, word IDs, and the full 185-base-beat catalog (200 rules /
/// 187 MP3 clips) for the V3 16-quest family house loop.
abstract final class FamilyHouseBeats {
  static const String dialogueRoomId = 'family_house_v3';
  static const String questGroupKey = 'house_v3';

  static const String companionMamaId = 'mama';
  static const String guestAbuelaId = 'abuela';
  static const String guestPapaId = 'papa';
  static const String guestHermanaId = 'hermana';

  static const String shutterPropId = 'porch_shutters';
  static const String abuelaWindowRevealBeatKey = 'q01_1_6_u1';

  static const String frontRoomId = 'family_house_front';
  static const String livingRoomId = 'family_house_living';
  static const String kitchenRoomId = 'family_house_kitchen';
  static const String patioRoomId = 'family_house_patio';
  static const String bedroomRoomId = 'family_house_bedroom';
  static const String bathroomRoomId = 'family_house_bathroom';

  static List<String> get allRoomIds => HouseFloorPlanGraph.houseRoomIds;

  /// Canonical 25 Porch word IDs taught & checked across Quests 0..15.
  static const List<String> porch25WordIds = [
    'phrase_hello',
    'verb_knock',
    'item_door',
    'item_window',
    'item_grandmother',
    'phrase_how_are_you',
    'adv_well',
    'verb_open',
    'item_water',
    'item_drinking_glass',
    'phrase_youre_welcome',
    'item_juice',
    'verb_want_1sg',
    'adj_big',
    'adj_small',
    'verb_drink_take',
    'phrase_please',
    'phrase_thank_you',
    'verb_close',
    'phrase_goodbye',
    'item_house',
    'adv_yes',
    'adv_no',
    'item_chair',
    'verb_sit_down',
  ];

  /// All 16 quest IDs and metadata in loop order (`0`..`15`).
  static const List<
    ({String id, String labelKey, List<String> icons, int stepsTotal})
  >
  questDefs = [
    (
      id: 'quest_house_00',
      labelKey: 'q00_0_1_u1',
      icons: ['phrase_hello'],
      stepsTotal: 2,
    ),
    (
      id: 'quest_house_01',
      labelKey: 'q01_1_1_u1',
      icons: ['item_door', 'item_window'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_02',
      labelKey: 'q02_2_1_u1',
      icons: ['adv_well', 'item_door'],
      stepsTotal: 2,
    ),
    (
      id: 'quest_house_03',
      labelKey: 'q03_3_1_u1',
      icons: ['item_water', 'item_drinking_glass'],
      stepsTotal: 6,
    ),
    (
      id: 'quest_house_04',
      labelKey: 'q04_4_2_u1',
      icons: ['item_juice'],
      stepsTotal: 8,
    ),
    (
      id: 'quest_house_05',
      labelKey: 'q05_5_1_u1',
      icons: ['adj_big', 'adj_small'],
      stepsTotal: 5,
    ),
    (
      id: 'quest_house_06',
      labelKey: 'q06_6_2_u1',
      icons: ['phrase_please', 'phrase_thank_you'],
      stepsTotal: 7,
    ),
    (
      id: 'quest_house_07',
      labelKey: 'q07_7_2_u1',
      icons: ['verb_close', 'phrase_goodbye'],
      stepsTotal: 9,
    ),
    (
      id: 'quest_house_08',
      labelKey: 'q08_8_1_u1',
      icons: ['item_house', 'item_door'],
      stepsTotal: 5,
    ),
    (
      id: 'quest_house_09',
      labelKey: 'q09_9_1_u1',
      icons: ['adv_yes', 'adv_no'],
      stepsTotal: 8,
    ),
    (
      id: 'quest_house_10',
      labelKey: 'q10_10_1_u1',
      icons: ['item_juice', 'phrase_youre_welcome'],
      stepsTotal: 6,
    ),
    (
      id: 'quest_house_11',
      labelKey: 'q11_11_2_u1',
      icons: ['item_chair', 'verb_sit_down'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_12',
      labelKey: 'q12_12_1_u1',
      icons: ['adj_big', 'adj_small'],
      stepsTotal: 9,
    ),
    (
      id: 'quest_house_13',
      labelKey: 'q13_13_1_u1',
      icons: ['item_water'],
      stepsTotal: 3,
    ),
    (
      id: 'quest_house_14',
      labelKey: 'q14_14_1_u1',
      icons: ['item_house', 'item_chair'],
      stepsTotal: 9,
    ),
    (
      id: 'quest_house_15',
      labelKey: 'q15_15_2_u1',
      icons: ['item_chair'],
      stepsTotal: 3,
    ),
  ];

  /// Every base beat key across the 200 `house_v3` dialogue rules.
  static const List<String> allBaseBeatKeys = [
    'q00_0_1_u1',
    'q00_0_2_u1',
    'q00_0_3_u1',
    'q00_0_4_u1',
    'q00_0_5_u1',
    'q00_0_2_if_silent_5_s',
    'q00_0_4_if_silent_5_s',
    'q01_1_1_u1',
    'q01_1_2_u1',
    'q01_1_3_u1',
    'q01_1_4_u1',
    'q01_1_5_u1',
    'q01_1_6_u1',
    'q01_1_7_u1',
    'q01_1_7_u2',
    'q01_1_5_if_silent_5_s',
    'q02_2_1_u1',
    'q02_2_1_u2',
    'q02_2_2_u1',
    'q02_2_3_u1',
    'q02_2_4_u1',
    'q02_2_5_u1',
    'q02_2_5_u2',
    'q02_2_1_if_silent_5_s',
    'q03_3_1_u1',
    'q03_3_2_u1',
    'q03_3_3_u1',
    'q03_3_4_u1',
    'q03_3_5_u1',
    'q03_3_6_u1',
    'q03_3_7_u1',
    'q03_3_7_u2',
    'q03_3_8_u1',
    'q03_3_4_if_hands_her_the_juice',
    'q04_4_1_u1',
    'q04_4_1_u2',
    'q04_4_2_u1',
    'q04_4_3_u1',
    'q04_4_4_u1',
    'q04_4_5_u1',
    'q04_4_6_u1',
    'q04_4_6_u2',
    'q04_4_7_u1',
    'q04_4_7_u2',
    'q04_4_1_if_silent_5_s',
    'q04_4_4_if_hands_her_the_water',
    'q05_5_1_u1',
    'q05_5_2_u1',
    'q05_5_3_u1',
    'q05_5_4_u1',
    'q05_5_5_u1',
    'q05_5_6_u1',
    'q05_5_6_u2',
    'q05_5_1_if_takes_the_juice',
    'q06_6_1_u1',
    'q06_6_2_u1',
    'q06_6_3_u1',
    'q06_6_4_u1',
    'q06_6_5_u1',
    'q06_6_6_u1',
    'q06_6_6_u2',
    'q06_6_6_u3',
    'q06_6_6_u4',
    'q06_6_1_if_nothing_for_5_s',
    'q06_6_1_if_drinks_the_juice',
    'q06_6_2_if_silent',
    'q06_6_4_if_silent',
    'q07_7_1_u1',
    'q07_7_2_u1',
    'q07_7_3_u1',
    'q07_7_4_u1',
    'q07_7_5_u1',
    'q07_7_5_u2',
    'q07_7_6_u1',
    'q07_7_7_u1',
    'q07_7_7_u2',
    'q07_7_8_u1',
    'q07_7_8_u2',
    'q07_7_8_u3',
    'q07_7_9_u1',
    'q07_7_9_u2',
    'q07_7_11_u1',
    'q07_7_11_u2',
    'q07_7_5_if_taps_the_door',
    'q07_7_5_if_nothing_for_5_s',
    'q07_7_9_if_silent_5_s',
    'q08_8_1_u1',
    'q08_8_2_u1',
    'q08_8_3_u1',
    'q08_8_3_u2',
    'q08_8_4_u1',
    'q08_8_5_u1',
    'q08_8_5_u2',
    'q08_8_6_u1',
    'q08_8_3_if_taps_the_window',
    'q08_8_3_if_nothing_for_5_s',
    'q08_8_4_if_silent_5_s',
    'q08_8_5_if_taps_the_window',
    'q09_9_1_u1',
    'q09_9_3_u1',
    'q09_9_4_u1',
    'q09_9_4_u2',
    'q09_9_5_u1',
    'q09_9_7_u1',
    'q09_9_8_u1',
    'q09_9_9_u1',
    'q09_9_10_u1',
    'q09_9_10_u2',
    'q09_9_11_u1',
    'q09_9_3_if_taps_mami',
    'q09_9_6_if_silent_5_s',
    'q09_9_6_if_silent_5_s_u2',
    'q09_9_7_if_nothing_for_5_s',
    'q09_9_8_if_silent_5_s',
    'q09_9_8_if_silent_5_s_u2',
    'q10_10_1_u1',
    'q10_10_2_u1',
    'q10_10_4_u1',
    'q10_10_4_u2',
    'q10_10_5_u1',
    'q10_10_6_u1',
    'q10_10_8_u1',
    'q10_10_4_if_silent_5_s',
    'q10_10_7_if_picks_the_water',
    'q10_10_7_if_nothing_for_5_s_at_the_table',
    'q11_11_1_u1',
    'q11_11_2_u1',
    'q11_11_3_u1',
    'q11_11_4_u1',
    'q11_11_4_u2',
    'q11_11_5_u1',
    'q11_11_5_u2',
    'q11_11_1_if_nothing_for_5_s',
    'q12_12_1_u1',
    'q12_12_2_u1',
    'q12_12_3_u1',
    'q12_12_4_u1',
    'q12_12_4_u2',
    'q12_12_6_u1',
    'q12_12_6_u2',
    'q12_12_7_u1',
    'q12_12_7_u2',
    'q12_12_8_u1',
    'q12_12_8_u2',
    'q12_12_9_u1',
    'q12_12_9_u2',
    'q12_12_1_if_picks_the_juice',
    'q12_12_1_if_nothing_for_5_s_at_the_table',
    'q12_12_4_if_says_no_or_silent_5_s',
    'q12_12_6_if_says_s_or_silent_5_s',
    'q12_12_7_if_taps_the_small_ball',
    'q12_12_8_if_taps_the_big_ball',
    'q12_12_9_if_silent_5_s',
    'q13_13_1_u1',
    'q13_13_2_u1',
    'q13_13_3_u1',
    'q13_13_3_u2',
    'q13_13_4_u1',
    'q13_13_4_if_8_s_with_no_step_toward_a_door_on_the_way_or_a_wrong_room',
    'q14_14_1_u1',
    'q14_14_2_u1',
    'q14_14_3_u1',
    'q14_14_3_u2',
    'q14_14_4_u1',
    'q14_14_4_u2',
    'q14_14_5_u1',
    'q14_14_6_u1',
    'q14_14_6_u2',
    'q14_14_7_u1',
    'q14_14_7_u2',
    'q14_14_8_u1',
    'q14_14_8_u2',
    'q14_14_2_if_nothing_for_5_s',
    'q14_14_3_if_taps_the_window',
    'q14_14_4_if_wrong_prop',
    'q14_14_4_if_door_or_window',
    'q14_14_5_if_nothing_for_5_s_or_brings_water',
    'q14_14_6_if_taps_the_table',
    'q14_14_7_if_taps_the_umbrella',
    'q14_14_8_if_anything_else_or_5_s',
    'q15_15_1_u1',
    'q15_15_2_u1',
    'q15_15_3_u1',
    'q15_15_3_u2',
    'q15_15_1_if_8_s_with_no_step_toward_a_door_on_the_way',
  ];

  static const List<List<String>> _questSteps = [
    ['q0SayMami', 'q0SayHola'],
    ['q1TapDoor', 'q1TapWindow', 'q1SayHolaAbuela', 'q1TapWindowAgain'],
    ['q2SayBien', 'q2OpenDoor'],
    [
      'q3PickWater1',
      'q3GiveAbuela1',
      'q3SayDeNada1',
      'q3PickWater2',
      'q3GiveAbuela2',
      'q3SayDeNada2',
    ],
    [
      'q4CheckBien',
      'q4PickJuice',
      'q4GiveAbuela',
      'q4SayDeNada',
      'q4PickWaterMama',
      'q4GiveMamaWater',
      'q4PickJuiceMama',
      'q4GiveMamaJuice',
    ],
    [
      'q5PickWater1',
      'q5WaterBig',
      'q5TapSmall',
      'q5PickWater2',
      'q5WaterSmall',
    ],
    [
      'q6NeedThirstWater',
      'q6SayPorFavor1',
      'q6TakeJuice1',
      'q6SayGracias1',
      'q6SayPorFavor2',
      'q6TakeJuice2',
      'q6SayGracias2',
    ],
    [
      'q7PickGlass',
      'q7PutGlass',
      'q7CheckVentana',
      'q7CloseWindow1',
      'q7OpenWindow1',
      'q7CloseWindow2',
      'q7OpenWindow2',
      'q7SayAdios',
      'q7CloseWindowFinal',
    ],
    [
      'q8TapHouse',
      'q8CheckPuertaToca',
      'q8CheckHolaPapi',
      'q8CheckAbre',
      'q8EnterLiving',
    ],
    [
      'q9EnterKitchen',
      'q9CheckAbuela',
      'q9SaySi',
      'q9CheckPorFavor',
      'q9CheckToma',
      'q9CheckGracias',
      'q9EatGuineo',
      'q9SayNo',
    ],
    [
      'q10PickGuineo',
      'q10GivePapaGuineo',
      'q10CheckDeNada',
      'q10GoFrontJuice',
      'q10GivePapaJuice',
      'q10SayDeNadaFinal',
    ],
    ['q11NeedMessy', 'q11SitKidChair', 'q11MamaChair', 'q11KidSofa'],
    [
      'q12GoFrontWater',
      'q12GoPatio',
      'q12SayHolaSofia',
      'q12CheckSi',
      'q12WaterFlowers',
      'q12CheckNo',
      'q12CheckBall1',
      'q12CheckBall2',
      'q12CheckAdios',
    ],
    ['q13GoBath', 'q13WashHands', 'q13NeedHungry'],
    [
      'q14GoFront',
      'q14NeedTired',
      'q14CheckCierra',
      'q14CheckCasa',
      'q14NeedThirstJuice',
      'q14CheckSilla',
      'q14CheckVaso',
      'q14PutGlassTable',
      'q14CheckSeSienta',
    ],
    ['q15NeedMessySelf', 'q15GoBedroom', 'q15SleepBed', 'q15Done'],
  ];

  /// Number of steps completed so far inside [quest] at [step].
  static int stepsDoneFor({required int quest, required String step}) {
    if (quest < 0 || quest >= _questSteps.length) return 0;
    final idx = _questSteps[quest].indexOf(step);
    if (idx < 0) return 0;
    return idx.clamp(0, questDefs[quest].stepsTotal);
  }

  /// Builds the live [QuestCard] list for [quest] and [completedQuests].
  static List<QuestCard> buildQuests({
    required int quest,
    required int stepIndex,
    required Set<String> completedQuests,
  }) {
    final limit = quest.clamp(0, questDefs.length - 1);
    return [
      for (var i = 0; i <= limit; i++)
        () {
          final def = questDefs[i];
          final done = completedQuests.contains(def.id) || i < quest;
          final stepsDone = done
              ? def.stepsTotal
              : (i == quest ? stepIndex.clamp(0, def.stepsTotal) : 0);
          return QuestCard(
            id: def.id,
            labelKey: def.labelKey,
            iconItemIds: def.icons,
            isDone: done,
            stepsDone: stepsDone,
            stepsTotal: def.stepsTotal,
          );
        }(),
    ];
  }

  /// Active prompt line & speaker for restoring captions on reload or Mami tap,
  /// returning `null` for silent unhelped need checks or non-owning rooms.
  static ({String lineKey, String speakerId})? promptLineForStep(
    FamilyHouseState s,
    String roomId,
  ) {
    switch (s.step) {
      case FamilyHouseStep.q0SayMami:
        return roomId == frontRoomId
            ? (lineKey: 'q00_0_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q0SayHola:
        return roomId == frontRoomId
            ? (lineKey: 'q00_0_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1TapDoor:
        return roomId == frontRoomId
            ? (lineKey: 'q01_1_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1TapWindow:
        return roomId == frontRoomId
            ? (lineKey: 'q01_1_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1SayHolaAbuela:
        return roomId == frontRoomId
            ? (lineKey: 'q01_1_5_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1TapWindowAgain:
        return roomId == frontRoomId
            ? (lineKey: 'q01_1_7_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q2SayBien:
        return roomId == frontRoomId
            ? (lineKey: 'q02_2_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q2OpenDoor:
        return roomId == frontRoomId
            ? (lineKey: 'q02_2_3_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q3PickWater1:
        return roomId == frontRoomId
            ? (lineKey: 'q03_3_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q3GiveAbuela1:
        return roomId == frontRoomId
            ? (lineKey: 'q03_3_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q3SayDeNada1:
        return roomId == frontRoomId
            ? (lineKey: 'q03_3_5_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q3PickWater2:
      case FamilyHouseStep.q3GiveAbuela2:
        return roomId == frontRoomId
            ? (lineKey: 'q03_3_7_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q3SayDeNada2:
        return roomId == frontRoomId
            ? (lineKey: 'q03_3_8_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q4CheckBien:
        return roomId == frontRoomId
            ? (lineKey: 'q04_4_1_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q4PickJuice:
      case FamilyHouseStep.q4GiveAbuela:
        return roomId == frontRoomId
            ? (lineKey: 'q04_4_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q4SayDeNada:
        return roomId == frontRoomId
            ? (lineKey: 'q04_4_5_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q4PickWaterMama:
      case FamilyHouseStep.q4GiveMamaWater:
        return roomId == frontRoomId
            ? (lineKey: 'q04_4_6_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q4PickJuiceMama:
      case FamilyHouseStep.q4GiveMamaJuice:
        return roomId == frontRoomId
            ? (lineKey: 'q04_4_7_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q5PickWater1:
        return roomId == frontRoomId
            ? (lineKey: 'q05_5_1_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q5WaterBig:
        return roomId == frontRoomId
            ? (lineKey: 'q05_5_2_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q5TapSmall:
        return roomId == frontRoomId
            ? (lineKey: 'q05_5_4_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q5PickWater2:
      case FamilyHouseStep.q5WaterSmall:
        return roomId == frontRoomId
            ? (lineKey: 'q05_5_6_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q6NeedThirstWater:
        return (roomId == frontRoomId && s.helpShown)
            ? (
                lineKey: 'q06_6_1_if_nothing_for_5_s',
                speakerId: companionMamaId,
              )
            : null;
      case FamilyHouseStep.q6SayPorFavor1:
        return roomId == frontRoomId
            ? (lineKey: 'q06_6_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q6TakeJuice1:
        return roomId == frontRoomId
            ? (lineKey: 'q06_6_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q6SayGracias1:
        return roomId == frontRoomId
            ? (lineKey: 'q06_6_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q6SayPorFavor2:
        return roomId == frontRoomId
            ? (lineKey: 'q06_6_6_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q6TakeJuice2:
        return roomId == frontRoomId
            ? (lineKey: 'q06_6_6_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q6SayGracias2:
        return roomId == frontRoomId
            ? (lineKey: 'q06_6_6_u3', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7PickGlass:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7PutGlass:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7CheckVentana:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_5_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q7CloseWindow1:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_6_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q7OpenWindow1:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_7_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7CloseWindow2:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_8_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q7OpenWindow2:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_8_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7SayAdios:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_9_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7CloseWindowFinal:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_11_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8TapHouse:
        return roomId == frontRoomId
            ? (lineKey: 'q08_8_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8CheckPuertaToca:
        return roomId == frontRoomId
            ? (lineKey: 'q08_8_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8CheckHolaPapi:
        return roomId == frontRoomId
            ? (lineKey: 'q08_8_3_u2', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q8CheckAbre:
        return roomId == frontRoomId
            ? (lineKey: 'q08_8_5_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q8EnterLiving:
        return roomId == frontRoomId
            ? (lineKey: 'q08_8_6_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9EnterKitchen:
        return roomId == livingRoomId
            ? (lineKey: 'q09_9_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9CheckAbuela:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_9_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9SaySi:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_9_4_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9CheckPorFavor:
        if (roomId != kitchenRoomId) return null;
        return s.helpShown
            ? (lineKey: 'q09_9_6_if_silent_5_s_u2', speakerId: companionMamaId)
            : (lineKey: 'q09_9_5_u1', speakerId: guestAbuelaId);
      case FamilyHouseStep.q9CheckToma:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_9_7_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q9CheckGracias:
        if (roomId != kitchenRoomId) return null;
        return s.helpShown
            ? (lineKey: 'q09_9_8_if_silent_5_s_u2', speakerId: companionMamaId)
            : (lineKey: 'q09_9_7_u1', speakerId: guestAbuelaId);
      case FamilyHouseStep.q9EatGuineo:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_9_8_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q9SayNo:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_9_10_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q10PickGuineo:
        return roomId == kitchenRoomId
            ? (lineKey: 'q10_10_1_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q10GivePapaGuineo:
        return (lineKey: 'q10_10_2_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q10CheckDeNada:
        return roomId == livingRoomId
            ? (
                lineKey: s.helpShown ? 'q10_10_4_if_silent_5_s' : 'q10_10_4_u1',
                speakerId: s.helpShown ? companionMamaId : guestPapaId,
              )
            : null;
      case FamilyHouseStep.q10GoFrontJuice:
        if (roomId == frontRoomId && s.heldItemId != 'item_juice') {
          return s.helpShown
              ? (
                  lineKey: 'q10_10_7_if_nothing_for_5_s_at_the_table',
                  speakerId: companionMamaId,
                )
              : null;
        }
        return (lineKey: 'q10_10_6_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q10GivePapaJuice:
        return roomId == livingRoomId
            ? (lineKey: 'q10_10_5_u1', speakerId: guestPapaId)
            : (lineKey: 'q10_10_2_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q10SayDeNadaFinal:
        return roomId == livingRoomId
            ? (
                lineKey: s.helpShown ? 'q10_10_4_if_silent_5_s' : 'q10_10_8_u1',
                speakerId: s.helpShown ? companionMamaId : guestPapaId,
              )
            : null;
      case FamilyHouseStep.q11NeedMessy:
        return (roomId == livingRoomId && s.helpShown)
            ? (lineKey: 'q11_11_1_if_nothing_for_5_s', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q11SitKidChair:
        return roomId == livingRoomId
            ? (lineKey: 'q11_11_2_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q11MamaChair:
        return roomId == livingRoomId
            ? (lineKey: 'q11_11_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q11KidSofa:
        return roomId == livingRoomId
            ? (lineKey: 'q11_11_5_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q12GoFrontWater:
        if (roomId == frontRoomId && s.heldItemId != 'item_water') {
          return s.helpShown
              ? (
                  lineKey: 'q12_12_1_if_nothing_for_5_s_at_the_table',
                  speakerId: companionMamaId,
                )
              : null;
        }
        return (lineKey: 'q12_12_1_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q12GoPatio:
        return (lineKey: 'q12_12_2_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q12SayHolaSofia:
        return roomId == patioRoomId
            ? (lineKey: 'q12_12_3_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12CheckSi:
        return roomId == patioRoomId
            ? (lineKey: 'q12_12_4_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12WaterFlowers:
        return roomId == patioRoomId
            ? (lineKey: 'q12_12_4_u2', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12CheckNo:
        return roomId == patioRoomId
            ? (lineKey: 'q12_12_6_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12CheckBall1:
        return roomId == patioRoomId
            ? (
                lineKey: s.q12SwapSmallFirst ? 'q12_12_8_u1' : 'q12_12_7_u1',
                speakerId: guestHermanaId,
              )
            : null;
      case FamilyHouseStep.q12CheckBall2:
        return roomId == patioRoomId
            ? (
                lineKey: s.q12SwapSmallFirst ? 'q12_12_7_u1' : 'q12_12_8_u1',
                speakerId: guestHermanaId,
              )
            : null;
      case FamilyHouseStep.q12CheckAdios:
        return roomId == patioRoomId
            ? (lineKey: 'q12_12_9_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q13GoBath:
        return (lineKey: 'q13_13_2_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q13WashHands:
        return roomId == bathroomRoomId
            ? (lineKey: 'q13_13_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q13NeedHungry:
        return s.helpShown
            ? (
                lineKey: 'q13_13_4_if_8_s_with_no_step_toward_a_door_on_the_way_or_a_wrong_room',
                speakerId: companionMamaId,
              )
            : null;
      case FamilyHouseStep.q14GoFront:
        return (lineKey: 'q14_14_1_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q14NeedTired:
        return (roomId == frontRoomId && s.helpShown)
            ? (
                lineKey: 'q14_14_2_if_nothing_for_5_s',
                speakerId: companionMamaId,
              )
            : null;
      case FamilyHouseStep.q14CheckCierra:
        return roomId == frontRoomId
            ? (lineKey: 'q14_14_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckCasa:
        return roomId == frontRoomId
            ? (lineKey: 'q14_14_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14NeedThirstJuice:
        return (roomId == frontRoomId && s.helpShown)
            ? (
                lineKey: 'q14_14_5_if_nothing_for_5_s_or_brings_water',
                speakerId: companionMamaId,
              )
            : null;
      case FamilyHouseStep.q14CheckSilla:
        return roomId == frontRoomId
            ? (lineKey: 'q14_14_6_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckVaso:
      case FamilyHouseStep.q14PutGlassTable:
        return roomId == frontRoomId
            ? (lineKey: 'q14_14_7_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckSeSienta:
        return roomId == frontRoomId
            ? (lineKey: 'q14_14_8_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q15NeedMessySelf:
        return (s.helpShown || s.doorWasHelped)
            ? (
                lineKey:
                    'q15_15_1_if_8_s_with_no_step_toward_a_door_on_the_way',
                speakerId: companionMamaId,
              )
            : null;
      case FamilyHouseStep.q15GoBedroom:
        return (lineKey: 'q15_15_2_u1', speakerId: companionMamaId);
      case FamilyHouseStep.q15SleepBed:
        return roomId == bedroomRoomId
            ? (lineKey: 'q15_15_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q15Done:
        return null;
    }
  }
}
