import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Shared quest IDs, word IDs, beat keys, and the 238-base-beat catalog
/// (252 rules) for the V4.1 16-quest listening-first family house loop.
abstract final class FamilyHouseBeats {
  static const String dialogueRoomId = 'family_house_v4';
  static const String questGroupKey = 'house_v4';

  static const String companionMamaId = 'mama';
  static const String guestAbuelaId = 'abuela';
  static const String guestPapaId = 'papa';
  static const String guestHermanaId = 'hermana';

  static const String shutterPropId = 'porch_shutters';
  static const String replayQuestId = 'house_replay';
  static const String needHungryIconId = 'need_hungry';

  static const porchArrival = 'q02_2_u2';
  static const porchFarewell = 'q07_3_u3';
  static const patioFarewell = 'q12_10_u3';
  static const String abuelaWindowRevealBeatKey = 'q01_4_u4';
  static const String abuelaWindowGoodbyeBeatKey = 'q01_4_u1';
  static const String abuelaDuskGoodbyeBeatKey = 'q14_10_u2';
  static const String ahoraTuBeatKey = 'q00_runtime_ahora_tu';
  static const String abuelaKitchenSitBeatKey = 'q13_4_u4';
  static const String papaSofaSitBeatKey = 'q11_4_u1';
  static const String bedtimeGoodnightBeatKey = 'q15_5_u2';

  static const String frontRoomId = 'family_house_front';
  static const String livingRoomId = 'family_house_living';
  static const String kitchenRoomId = 'family_house_kitchen';
  static const String patioRoomId = 'family_house_patio';
  static const String bedroomRoomId = 'family_house_bedroom';
  static const String bathroomRoomId = 'family_house_bathroom';

  static List<String> get allRoomIds => HouseFloorPlanGraph.houseRoomIds;

  static const taughtByBeat = <String, String>{
    'q03_1_u2': 'item_water',
    'q03_3_u1': 'item_water',
    'q04_1_u2': 'item_juice',
    'q04_2_u1': 'item_juice',
    'q04_5_u1': 'item_water',
    'q05_1_u1': 'item_water',
    'q05_2_u1': 'adj_big',
    'q05_3_u1': 'adj_small',
    'q05_4_u1': 'adj_small',
    'q08_4_u1': 'verb_open',
    'q10_4_u3': 'verb_drink_take',
  };

  /// Vocabulary credited only after the original narration finishes.
  static const exposures = <String, List<String>>{
    'q02_3_u2': ['phrase_thank_you'],
    'q03_1_u1': ['verb_want_1sg'],
    'q03_2_u2': ['phrase_thank_you'],
    'q03_2_u3': ['phrase_youre_welcome'],
    'q03_3_u1': ['phrase_please'],
    'q03_4_u1': ['phrase_thank_you'],
    'q04_1_u1': ['verb_want_1sg', 'phrase_please'],
    'q04_2_u1': ['phrase_thank_you'],
    'q04_4_u1': ['phrase_thank_you'],
    'q04_5_u1': ['verb_want_1sg'],
    'q04_6_u1': ['phrase_thank_you'],
    'q05_1_u1': ['phrase_please'],
    'q05_2_u1': ['verb_knock'],
    'q05_2_u2': ['adv_yes'],
    'q05_3_u1': ['verb_knock'],
    'q05_3_u2': ['adv_yes'],
    'q05_4_u1': ['phrase_please'],
    'q05_5_u2': ['phrase_thank_you'],
    'q10_2_u2': ['phrase_thank_you'],
    'q10_2_u4': ['phrase_please'],
    'q10_4_u2': ['phrase_thank_you'],
    'q11_1_u1': ['adv_no'],
    'q12_1_u1': ['phrase_please'],
    'q14_8_u2': ['phrase_thank_you'],
    'q15_1_u1': ['phrase_please'],
  };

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
      labelKey: 'q00_1_u1',
      icons: ['item_mom'],
      stepsTotal: 1,
    ),
    (
      id: 'quest_house_01',
      labelKey: 'q01_1_u2',
      icons: ['item_door', 'item_window'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_02',
      labelKey: 'q02_1_u1',
      icons: ['adv_well', 'item_door'],
      stepsTotal: 3,
    ),
    (
      id: 'quest_house_03',
      labelKey: 'q03_1_u1',
      icons: ['item_water', 'item_drinking_glass'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_04',
      labelKey: 'q04_1_u1',
      icons: ['item_juice'],
      stepsTotal: 6,
    ),
    (
      id: 'quest_house_05',
      labelKey: 'q05_1_u1',
      icons: ['adj_big', 'adj_small'],
      stepsTotal: 5,
    ),
    (
      id: 'quest_house_06',
      labelKey: 'q06_2_u1',
      icons: ['phrase_please', 'item_water'],
      stepsTotal: 5,
    ),
    (
      id: 'quest_house_07',
      labelKey: 'q07_1_u1',
      icons: ['verb_close', 'phrase_goodbye'],
      stepsTotal: 7,
    ),
    (
      id: 'quest_house_08',
      labelKey: 'q08_1_u1',
      icons: ['item_house', 'item_door'],
      stepsTotal: 5,
    ),
    (
      id: 'quest_house_09',
      labelKey: 'q09_1_u1',
      icons: ['adv_yes', 'adv_no'],
      stepsTotal: 7,
    ),
    (
      id: 'quest_house_10',
      labelKey: 'q10_1_u2',
      icons: ['item_juice', 'phrase_youre_welcome'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_11',
      labelKey: 'q11_2_u1',
      icons: ['item_chair', 'verb_sit_down'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_12',
      labelKey: 'q12_1_u1',
      icons: ['adj_big', 'adj_small'],
      stepsTotal: 10,
    ),
    (
      id: 'quest_house_13',
      labelKey: 'q13_1_u1',
      icons: ['item_soap', 'item_banana'],
      stepsTotal: 4,
    ),
    (
      id: 'quest_house_14',
      labelKey: 'q14_1_u1',
      icons: ['item_house', 'item_chair'],
      stepsTotal: 10,
    ),
    (
      id: 'quest_house_15',
      labelKey: 'q15_1_u1',
      icons: ['item_chair'],
      stepsTotal: 5,
    ),
  ];

  /// Every base beat key across the 252 `house_v4` dialogue rules.
  static const List<String> allBaseBeatKeys = [
    'q00_1_u1',
    'q00_1_u2',
    'q00_1_u3',
    'q00_1_h1',
    'q00_1_h2',
    'q01_1_u1',
    'q01_1_u2',
    'q01_1_u3',
    'q01_1_h1',
    'q01_2_u1',
    'q01_2_u2',
    'q01_2_h1',
    'q01_3_u1',
    'q01_3_u2',
    'q01_3_u3',
    'q01_3_u4',
    'q01_3_h1',
    'q01_4_u1',
    'q01_4_u2',
    'q01_4_u3',
    'q01_4_u4',
    'q01_4_h1',
    'q02_1_u1',
    'q02_1_u2',
    'q02_1_u3',
    'q02_2_u1',
    'q02_2_u2',
    'q02_2_h1',
    'q02_3_u1',
    'q02_3_u2',
    'q03_1_u1',
    'q03_1_u2',
    'q03_1_h1',
    'q03_2_u1',
    'q03_2_u2',
    'q03_2_u3',
    'q03_3_u1',
    'q03_3_h1',
    'q03_4_u1',
    'q04_1_u1',
    'q04_1_u2',
    'q04_1_h1',
    'q04_2_u1',
    'q04_2_u2',
    'q04_2_u3',
    'q04_3_h1',
    'q04_4_u1',
    'q04_4_u2',
    'q04_5_u1',
    'q04_5_h1',
    'q04_6_u1',
    'q05_1_u1',
    'q05_1_h1',
    'q05_2_u1',
    'q05_2_u2',
    'q05_3_u1',
    'q05_3_u2',
    'q05_4_u1',
    'q05_4_h1',
    'q05_5_u1',
    'q05_5_u2',
    'q05_5_u3',
    'q06_1_h1',
    'q06_1_h2',
    'q06_2_u1',
    'q06_2_u2',
    'q06_2_u3',
    'q06_3_u1',
    'q06_4_u1',
    'q06_4_u2',
    'q06_4_u3',
    'q06_4_u4',
    'q06_4_u5',
    'q06_4_u6',
    'q06_4_u7',
    'q06_5_u1',
    'q06_5_u2',
    'q06_5_h1',
    'q07_1_u1',
    'q07_2_u1',
    'q07_2_u2',
    'q07_3_u1',
    'q07_3_u2',
    'q07_3_u3',
    'q07_4_u1',
    'q07_4_u2',
    'q07_4_h1',
    'q07_4_h2',
    'q07_5_u1',
    'q07_5_u2',
    'q07_6_u1',
    'q07_6_u2',
    'q07_7_u1',
    'q07_7_u2',
    'q08_1_u1',
    'q08_1_u2',
    'q08_2_u1',
    'q08_2_h1',
    'q08_2_h2',
    'q08_3_u1',
    'q08_3_u2',
    'q08_3_u3',
    'q08_3_h1',
    'q08_4_u1',
    'q08_4_u2',
    'q08_4_u3',
    'q08_4_u4',
    'q08_4_h1',
    'q08_5_u1',
    'q09_1_u1',
    'q09_2_u1',
    'q09_2_u2',
    'q09_2_h1',
    'q09_3_u1',
    'q09_3_u2',
    'q09_3_u3',
    'q09_3_u4',
    'q09_3_u5',
    'q09_4_u1',
    'q09_4_h1',
    'q09_5_u1',
    'q09_5_u2',
    'q09_5_u3',
    'q09_6_u1',
    'q09_6_u2',
    'q09_6_u3',
    'q09_6_u4',
    'q09_6_u5',
    'q09_7_u1',
    'q10_1_u1',
    'q10_1_u2',
    'q10_2_u1',
    'q10_2_u2',
    'q10_2_u3',
    'q10_2_u4',
    'q10_3_u1',
    'q10_3_h1',
    'q10_3_h2',
    'q10_4_u1',
    'q10_4_u2',
    'q10_4_u3',
    'q11_1_u1',
    'q11_1_u2',
    'q11_1_h1',
    'q11_2_u1',
    'q11_2_u2',
    'q11_3_u1',
    'q11_3_u2',
    'q11_4_u1',
    'q11_4_u2',
    'q12_1_u1',
    'q12_1_h1',
    'q12_1_h2',
    'q12_2_u1',
    'q12_3_u1',
    'q12_3_u2',
    'q12_3_u3',
    'q12_4_u1',
    'q12_5_u1',
    'q12_5_u2',
    'q12_5_u3',
    'q12_5_u4',
    'q12_6_u1',
    'q12_6_u2',
    'q12_6_u3',
    'q12_6_u4',
    'q12_6_h1',
    'q12_6_h2',
    'q12_7_u1',
    'q12_7_u2',
    'q12_7_u3',
    'q12_7_u4',
    'q12_7_h1',
    'q12_7_h2',
    'q12_8_u1',
    'q12_8_u2',
    'q12_8_u3',
    'q12_8_u4',
    'q12_8_h1',
    'q12_8_h2',
    'q12_9_u1',
    'q12_10_u1',
    'q12_10_u2',
    'q12_10_u3',
    'q13_1_u1',
    'q13_1_u2',
    'q13_2_u1',
    'q13_2_u2',
    'q13_3_u1',
    'q13_3_h1',
    'q13_4_u1',
    'q13_4_u2',
    'q13_4_u3',
    'q13_4_u4',
    'q14_1_u1',
    'q14_2_u1',
    'q14_2_h1',
    'q14_3_u1',
    'q14_3_u2',
    'q14_3_h1',
    'q14_4_u1',
    'q14_4_u2',
    'q14_4_h1',
    'q14_4_h2',
    'q14_5_u1',
    'q14_5_u2',
    'q14_5_u3',
    'q14_5_u4',
    'q14_6_u1',
    'q14_6_u2',
    'q14_6_u3',
    'q14_6_h1',
    'q14_7_u1',
    'q14_7_u2',
    'q14_7_h1',
    'q14_8_u1',
    'q14_8_u2',
    'q14_8_h1',
    'q14_9_u1',
    'q14_9_u2',
    'q14_9_h1',
    'q14_9_h2',
    'q14_10_u1',
    'q14_10_u2',
    'q15_1_u1',
    'q15_1_u2',
    'q15_1_h1',
    'q15_2_u1',
    'q15_2_u2',
    'q15_2_h1',
    'q15_3_u1',
    'q15_3_u2',
    'q15_3_h1',
    'q15_3_h2',
    'q15_4_u1',
    'q15_5_u1',
    'q15_5_u2',
    'q00_runtime_ahora_tu',
  ];

  static const List<List<FamilyHouseStep>> _questSteps = [
    [FamilyHouseStep.q0SayMami],
    [
      FamilyHouseStep.q1TapDoor,
      FamilyHouseStep.q1TapWindow,
      FamilyHouseStep.q1MeetAbuela,
      FamilyHouseStep.q1TapWindowAgain,
    ],
    [
      FamilyHouseStep.q2HowAreYou,
      FamilyHouseStep.q2OpenDoor,
      FamilyHouseStep.q2CloseDoor,
    ],
    [
      FamilyHouseStep.q3PickWater1,
      FamilyHouseStep.q3GiveAbuela1,
      FamilyHouseStep.q3PickWater2,
      FamilyHouseStep.q3GiveAbuela2,
    ],
    [
      FamilyHouseStep.q4PickJuice,
      FamilyHouseStep.q4GiveAbuela,
      FamilyHouseStep.q4PickJuiceMama,
      FamilyHouseStep.q4GiveMamaJuice,
      FamilyHouseStep.q4PickWaterMama,
      FamilyHouseStep.q4GiveMamaWater,
    ],
    [
      FamilyHouseStep.q5PickWater1,
      FamilyHouseStep.q5WaterBig,
      FamilyHouseStep.q5TapSmall,
      FamilyHouseStep.q5PickWater2,
      FamilyHouseStep.q5WaterSmall,
    ],
    [
      FamilyHouseStep.q6NeedThirst,
      FamilyHouseStep.q6AskWater,
      FamilyHouseStep.q6DrinkWater,
      FamilyHouseStep.q6JuiceOffer,
      FamilyHouseStep.q6DrinkJuice,
    ],
    [
      FamilyHouseStep.q7PickGlass,
      FamilyHouseStep.q7PutGlass,
      FamilyHouseStep.q7Goodbye,
      FamilyHouseStep.q7CheckVentana,
      FamilyHouseStep.q7CloseWindow,
      FamilyHouseStep.q7OpenWindow,
      FamilyHouseStep.q7CloseWindowFinal,
    ],
    [
      FamilyHouseStep.q8TapHouse,
      FamilyHouseStep.q8CheckPuerta,
      FamilyHouseStep.q8GreetPapi,
      FamilyHouseStep.q8OpenDoorPapi,
      FamilyHouseStep.q8EnterLiving,
    ],
    [
      FamilyHouseStep.q9EnterKitchen,
      FamilyHouseStep.q9CheckAbuela,
      FamilyHouseStep.q9HungryChoice,
      FamilyHouseStep.q9TakeGuineo,
      FamilyHouseStep.q9EatGuineo,
      FamilyHouseStep.q9AnotherGuineo,
      FamilyHouseStep.q9EatSecondGuineo,
    ],
    [
      FamilyHouseStep.q10PickGuineo,
      FamilyHouseStep.q10GivePapaGuineo,
      FamilyHouseStep.q10GoFrontJuice,
      FamilyHouseStep.q10GivePapaJuice,
    ],
    [
      FamilyHouseStep.q11NeedMessy,
      FamilyHouseStep.q11SitKidChair,
      FamilyHouseStep.q11MamaChair,
      FamilyHouseStep.q11KidSofa,
    ],
    [
      FamilyHouseStep.q12GoFrontWater,
      FamilyHouseStep.q12GoPatio,
      FamilyHouseStep.q12MeetSofia,
      FamilyHouseStep.q12WaterFlowers,
      FamilyHouseStep.q12WantPlay,
      FamilyHouseStep.q12Ball1,
      FamilyHouseStep.q12Ball2,
      FamilyHouseStep.q12Ball3,
      FamilyHouseStep.q12SofiaPlays,
      FamilyHouseStep.q12Goodbye,
    ],
    [
      FamilyHouseStep.q13GoBath,
      FamilyHouseStep.q13WashHands,
      FamilyHouseStep.q13NeedHungry,
      FamilyHouseStep.q13TakeEat,
    ],
    [
      FamilyHouseStep.q14GoFront,
      FamilyHouseStep.q14NeedTired,
      FamilyHouseStep.q14CheckCasa,
      FamilyHouseStep.q14CheckCierra,
      FamilyHouseStep.q14HelloAbuela,
      FamilyHouseStep.q14NeedThirstJuice,
      FamilyHouseStep.q14CheckSilla,
      FamilyHouseStep.q14CheckVaso,
      FamilyHouseStep.q14CheckToma,
      FamilyHouseStep.q14AbuelaRests,
    ],
    [
      FamilyHouseStep.q15CheckAbre,
      FamilyHouseStep.q15CheckSeSienta,
      FamilyHouseStep.q15NeedMessySelf,
      FamilyHouseStep.q15GoBedroom,
      FamilyHouseStep.q15SleepBed,
      FamilyHouseStep.q15Done,
    ],
  ];

  /// Number of steps completed so far inside [quest] at [step].
  static int stepsDoneFor({required int quest, required FamilyHouseStep step}) {
    if (quest < 0 || quest >= _questSteps.length) return 0;
    final idx = _questSteps[quest].indexOf(step);
    if (idx < 0) return 0;
    return idx.clamp(0, questDefs[quest].stepsTotal);
  }

  /// Builds the live [QuestCard] list for the active lap (§5.5 item 7).
  static List<QuestCard> buildQuests(FamilyHouseState s) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) {
      return const [
        QuestCard(
          id: replayQuestId,
          labelKey: '',
          iconItemIds: ['item_house', 'replay'],
          isDone: false,
          stepsDone: 0,
          stepsTotal: 1,
          iconOnly: true,
        ),
      ];
    }
    final limit = s.quest.clamp(0, questDefs.length - 1);
    final stepIndex = stepsDoneFor(quest: s.quest, step: s.step);
    return [
      for (var i = 0; i <= limit; i++)
        () {
          final def = questDefs[i];
          final done =
              s.lapCompletedQuests.contains(def.id) ||
              i < s.quest ||
              s.step == FamilyHouseStep.q15Done;
          final stepsDone = done
              ? def.stepsTotal
              : (i == s.quest ? stepIndex.clamp(0, def.stepsTotal) : 0);
          final isQ13HungerIconOnly =
              i == 13 &&
              !done &&
              s.step == FamilyHouseStep.q13NeedHungry &&
              !s.helpShown &&
              !s.doorWasHelped;
          return QuestCard(
            id: def.id,
            labelKey: def.labelKey,
            iconItemIds: isQ13HungerIconOnly
                ? const [needHungryIconId]
                : i != s.quest
                ? def.icons
                : switch (s.step) {
                    FamilyHouseStep.q10PickGuineo ||
                    FamilyHouseStep.q10GivePapaGuineo => const ['item_banana'],
                    FamilyHouseStep.q10GoFrontJuice ||
                    FamilyHouseStep.q10GivePapaJuice => const ['item_juice'],
                    FamilyHouseStep.q13GoBath ||
                    FamilyHouseStep.q13WashHands => const ['item_soap'],
                    FamilyHouseStep.q13NeedHungry ||
                    FamilyHouseStep.q13TakeEat => const ['item_banana'],
                    FamilyHouseStep.q15GoBedroom ||
                    FamilyHouseStep.q15SleepBed ||
                    FamilyHouseStep.q15Done => const ['item_bed'],
                    _ => def.icons,
                  },
            isDone: done,
            stepsDone: stepsDone,
            stepsTotal: def.stepsTotal,
            iconOnly: isQ13HungerIconOnly,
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
        return (roomId == frontRoomId && s.q00MicTutorialStarted)
            ? (lineKey: 'q00_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1TapDoor:
        return roomId == frontRoomId
            ? (lineKey: 'q01_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1TapWindow:
        return roomId == frontRoomId
            ? (lineKey: 'q01_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1MeetAbuela:
        return (roomId == frontRoomId && s.turnActive)
            ? (lineKey: 'q01_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q1TapWindowAgain:
        return roomId == frontRoomId
            ? (lineKey: 'q01_4_u3', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q2HowAreYou:
        return roomId == frontRoomId
            ? (lineKey: 'q02_1_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q2OpenDoor:
        return roomId == frontRoomId
            ? (lineKey: 'q02_2_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q2CloseDoor:
        return roomId == frontRoomId
            ? (lineKey: 'q02_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q3PickWater1:
        return roomId == frontRoomId
            ? (lineKey: 'q03_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q3GiveAbuela1:
      case FamilyHouseStep.q3GiveAbuela2:
      case FamilyHouseStep.q4GiveAbuela:
        return roomId == frontRoomId
            ? (lineKey: 'q03_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q3PickWater2:
        return roomId == frontRoomId
            ? (lineKey: 'q03_3_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q4PickJuice:
        return roomId == frontRoomId
            ? (lineKey: 'q04_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q4PickJuiceMama:
      case FamilyHouseStep.q4GiveMamaJuice:
        return roomId == frontRoomId
            ? (lineKey: 'q04_2_u3', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q4PickWaterMama:
      case FamilyHouseStep.q4GiveMamaWater:
        return roomId == frontRoomId
            ? (lineKey: 'q04_5_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q5PickWater1:
        return roomId == frontRoomId
            ? (lineKey: 'q05_1_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q5WaterBig:
        return roomId == frontRoomId
            ? (lineKey: 'q05_2_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q5TapSmall:
        return roomId == frontRoomId
            ? (lineKey: 'q05_3_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q5PickWater2:
      case FamilyHouseStep.q5WaterSmall:
        return roomId == frontRoomId
            ? (lineKey: 'q05_4_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q6NeedThirst:
        return (roomId == frontRoomId && s.helpShown)
            ? (lineKey: 'q06_1_h2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q6AskWater:
        return roomId == frontRoomId
            ? (lineKey: 'q06_2_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q6JuiceOffer:
        return roomId == frontRoomId
            ? (lineKey: 'q06_4_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q6DrinkWater:
        return roomId == frontRoomId
            ? (lineKey: 'q06_2_u3', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q6DrinkJuice:
        return (roomId == frontRoomId && s.helpShown)
            ? (lineKey: 'q06_5_h1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7PickGlass:
        return roomId == frontRoomId
            ? (lineKey: 'q07_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7PutGlass:
        return roomId == frontRoomId
            ? (lineKey: 'q07_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7Goodbye:
        return roomId == frontRoomId
            ? (lineKey: 'q07_3_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q7CheckVentana:
        return roomId == frontRoomId
            ? (lineKey: 'q07_4_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q7CloseWindow:
        return roomId == frontRoomId
            ? (lineKey: 'q07_5_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q7OpenWindow:
        return roomId == frontRoomId
            ? (lineKey: 'q07_6_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q7CloseWindowFinal:
        return roomId == frontRoomId
            ? (lineKey: 'q07_7_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8TapHouse:
        return roomId == frontRoomId
            ? (lineKey: 'q08_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8CheckPuerta:
        return roomId == frontRoomId
            ? (lineKey: 'q08_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8GreetPapi:
        return (roomId == frontRoomId && s.helpShown)
            ? (lineKey: 'q08_3_h1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q8OpenDoorPapi:
        return roomId == frontRoomId
            ? (lineKey: 'q08_4_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q8EnterLiving:
        return roomId == frontRoomId
            ? (lineKey: 'q08_5_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9EnterKitchen:
        return roomId == livingRoomId
            ? (lineKey: 'q09_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9CheckAbuela:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q9HungryChoice:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_3_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q9TakeGuineo:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_4_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q9AnotherGuineo:
        return roomId == kitchenRoomId
            ? (lineKey: 'q09_6_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q10PickGuineo:
        return roomId == kitchenRoomId
            ? (lineKey: 'q10_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q10GivePapaGuineo:
        return roomId == livingRoomId
            ? (lineKey: 'q10_1_u2', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q10GivePapaJuice:
        return roomId == livingRoomId || roomId == frontRoomId
            ? (lineKey: 'q10_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q10GoFrontJuice:
        return roomId == frontRoomId || roomId == livingRoomId
            ? (lineKey: 'q10_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q11NeedMessy:
        return roomId == livingRoomId
            ? (
                lineKey: s.helpShown || s.heldItemId != null
                    ? 'q11_1_h1'
                    : 'q11_1_u1',
                speakerId: guestPapaId,
              )
            : null;
      case FamilyHouseStep.q11SitKidChair:
        return roomId == livingRoomId
            ? (lineKey: 'q11_2_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q11MamaChair:
        return roomId == livingRoomId
            ? (lineKey: 'q11_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q11KidSofa:
        return roomId == livingRoomId
            ? (lineKey: 'q11_4_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q12GoFrontWater:
        return (roomId == livingRoomId || roomId == frontRoomId)
            ? (lineKey: 'q12_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q12GoPatio:
        return roomId == livingRoomId || roomId == frontRoomId
            ? (lineKey: 'q12_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q12MeetSofia:
        return roomId == patioRoomId
            ? (lineKey: 'q12_3_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12WaterFlowers:
        return roomId == patioRoomId
            ? (lineKey: 'q12_3_u3', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12WantPlay:
        return roomId == patioRoomId
            ? (lineKey: 'q12_5_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q12Ball1:
        if (roomId != patioRoomId) return null;
        final askBig1 = (s.q12Draw ?? 'GP').startsWith('G');
        return (
          lineKey: askBig1 ? 'q12_6_u1' : 'q12_6_u2',
          speakerId: guestHermanaId,
        );
      case FamilyHouseStep.q12Ball2:
        if (roomId != patioRoomId) return null;
        final draw = s.q12Draw ?? 'GP';
        final askBig2 = draw.length > 1 && draw[1] == 'G';
        return (
          lineKey: askBig2 ? 'q12_7_u1' : 'q12_7_u2',
          speakerId: guestHermanaId,
        );
      case FamilyHouseStep.q12Ball3:
        if (roomId != patioRoomId) return null;
        final askSmall3 = s.q12Draw == 'GG';
        return (
          lineKey: askSmall3 ? 'q12_8_u1' : 'q12_8_u2',
          speakerId: guestHermanaId,
        );
      case FamilyHouseStep.q12Goodbye:
        return roomId == patioRoomId
            ? (lineKey: 'q12_10_u1', speakerId: guestHermanaId)
            : null;
      case FamilyHouseStep.q13GoBath:
        return roomId == livingRoomId
            ? (lineKey: 'q13_1_u2', speakerId: companionMamaId)
            : (roomId == patioRoomId
                  ? (lineKey: 'q13_1_u1', speakerId: companionMamaId)
                  : null);
      case FamilyHouseStep.q13WashHands:
        return roomId == bathroomRoomId
            ? (lineKey: 'q13_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q13NeedHungry:
        return (s.doorWasHelped && roomId != kitchenRoomId)
            ? (lineKey: 'q13_3_h1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q13TakeEat:
        return roomId == kitchenRoomId
            ? (
                lineKey: s.kitchenGuineo == 'held' ? 'q09_4_h1' : 'q13_3_u1',
                speakerId: guestAbuelaId,
              )
            : null;
      case FamilyHouseStep.q14GoFront:
        return (roomId == kitchenRoomId || roomId == livingRoomId)
            ? (lineKey: 'q14_1_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14NeedTired:
        return (roomId == frontRoomId && s.helpShown)
            ? (lineKey: 'q14_2_h1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckCasa:
        return roomId == frontRoomId
            ? (lineKey: 'q14_3_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckCierra:
        return roomId == frontRoomId
            ? (lineKey: 'q14_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14HelloAbuela:
        return roomId == frontRoomId
            ? (lineKey: 'q14_5_u1', speakerId: guestAbuelaId)
            : null;
      case FamilyHouseStep.q14NeedThirstJuice:
        return roomId == frontRoomId
            ? (
                lineKey: s.helpShown ? 'q14_6_h1' : 'q14_6_u1',
                speakerId: s.helpShown ? companionMamaId : guestAbuelaId,
              )
            : null;
      case FamilyHouseStep.q14CheckSilla:
        return roomId == frontRoomId
            ? (lineKey: 'q14_7_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckVaso:
        return roomId == frontRoomId
            ? (lineKey: 'q14_8_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14CheckToma:
        return roomId == frontRoomId
            ? (lineKey: 'q14_9_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q14AbuelaRests:
        return roomId == frontRoomId
            ? (lineKey: 'q14_10_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q15CheckAbre:
        return roomId == frontRoomId
            ? (lineKey: 'q15_1_u1', speakerId: guestPapaId)
            : null;
      case FamilyHouseStep.q15CheckSeSienta:
        return roomId == livingRoomId
            ? (lineKey: 'q15_2_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q15NeedMessySelf:
        return (roomId != bathroomRoomId && s.doorWasHelped)
            ? (lineKey: 'q15_3_h1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q15GoBedroom:
        return roomId == livingRoomId
            ? (lineKey: 'q15_4_u1', speakerId: companionMamaId)
            : null;
      case FamilyHouseStep.q15SleepBed:
        return roomId == bedroomRoomId
            ? (lineKey: 'q15_5_u1', speakerId: companionMamaId)
            : null;
      default:
        return null;
    }
  }
}
