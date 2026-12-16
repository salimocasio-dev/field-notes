import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const _offset = Duration.zero;
const _packPath = 'content/town/es';

Future<LoadedTownPack> loadBaselineTownPack() =>
    TownPackLoader((path) => File('../../content/town/$path').readAsString())
        .load('es');

TownWorldEngine openTown(
  TownPack pack,
  PalabrasStore store,
  FakeClock clock, {
  TownSave? initialSave,
  int initialMoney = 0,
}) {
  final engine = TownWorldEngine(
    pack: pack,
    progress: store,
    clock: clock,
    rng: Mulberry32(seed),
    initialSave: initialSave,
    initialMoney: initialMoney,
    utcOffset: _offset,
  );
  addTearDown(engine.dispose);
  return engine;
}

// The two due listening needs use the minimal shop setup from the world
// streak test. The extra three core words make 4/5 an exact graduation edge.
LoadedTownPack syntheticTownPack() {
  const shopWords = ['pan', 'pollo', 'bollo', 'sopa', 'arroz'];
  return LoadedTownPack(
    packCode: 'es',
    inheritanceChain: const ['es'],
    language: Language.spanish,
    layout: TownLayout(
      nodes: const [
        TownNode(id: 'n_home', x: 0, y: 0),
        TownNode(id: 'n_colmado', x: 10, y: 0),
      ],
      streets: [
        TownStreet(id: 'st_main', fromNodeId: 'n_home', toNodeId: 'n_colmado'),
      ],
      buildings: [
        TownBuilding(
          id: 'home',
          nodeId: 'n_home',
          entryRoomId: 'home_room',
          primaryArea: NeedArea.messyHome,
        ),
        TownBuilding(
          id: 'colmado',
          nodeId: 'n_colmado',
          entryRoomId: 'colmado_room',
          primaryArea: NeedArea.hungry,
        ),
      ],
    ),
    items: {
      for (final word in shopWords)
        word: TownItem(
          id: word,
          lemma: word,
          kind: ItemKind.word,
          level: CefrLevel.a1,
          area: NeedArea.hungry,
          isCore: true,
          forms: {'singular': word, 'clipId': 'clip_$word'},
        ),
    },
    rooms: {
      for (final building in ['home', 'colmado'])
        '${building}_room': TownRoomLayout(
          id: '${building}_room',
          buildingId: building,
          level: CefrLevel.a1,
          sizeW: 320,
          sizeH: 240,
          touchAreas: [
            if (building == 'colmado')
              for (final (index, word) in shopWords.indexed)
                TownTouchArea(
                  id: 'ta_$word',
                  itemId: word,
                  x: 10 + index * 40,
                  y: 20,
                  w: 30,
                  h: 30,
                ),
          ],
        ),
    },
    npcs: const {},
    dialogueRules: const [],
    countWords: const {},
    digitWords: const {},
    signs: const {},
  );
}

Json _packInput(TownPack pack) => {
  'language': pack.language.code,
  'layout': pack.layout.toJson(),
  'items': [for (final item in pack.items.values) item.toJson()],
  'rooms': [for (final room in pack.rooms.values) room.toJson()],
};

class _StreakStore extends PalabrasStore {
  _StreakStore(super.kv, super.clock) : super(utcOffset: _offset);

  int streakCalls = 0;

  @override
  void recordStreakDay() {
    streakCalls++;
    super.recordStreakDay();
  }
}

List<Json> townStreakScenarios() {
  final pack = syntheticTownPack();
  final clock = FakeClock(baseMs);
  final store = _StreakStore(MemoryKeys(), clock);
  addTearDown(store.dispose);
  final engine = openTown(pack, store, clock, initialMoney: 20);
  final steps = <Json>[];
  Json state() => {
    'lastRealDayUtc': engine.lastRealDayUtc,
    'townDay': engine.state.townDay,
    'needsClearedToday': engine.needsClearedToday,
    'hasAnyNeed': engine.inspectNeeds().hasAnyNeed,
    'dailyNeedsMet': engine.dailyNeedsMet,
    'streak': store.streak,
    'streakCalls': store.streakCalls,
    'minutes': store.minutes,
  };

  const minutes = 12.5;
  store.addLearningMinutes(minutes);
  engine.syncClock();
  expect(store.streak, 0);
  expect(engine.dailyNeedsMet, isFalse);
  steps.add(step('addLearningMinutesAndSync', {'minutes': minutes}, state()));

  // Set up due words with the production scheduler's introduction/retry path.
  for (final word in ['pan', 'pollo']) {
    store.markMet(word);
    store.answer(word, Skill.ear, ok: false, intro: true);
    steps.add(
      step(
        'makeListeningDue',
        {'word': word},
        {'dueMs': store.word(word)!.ear.due},
      ),
    );
  }
  clock.now += 15 * minuteMs;
  engine.syncClock();
  expect(engine.inspectNeeds().hasAnyNeed, isTrue);
  steps.add(step('syncClock', {'atMs': clock.now}, state()));
  engine.dispatch(const TravelTo('colmado'));
  steps.add(
    step(
      'travelTo',
      {'buildingId': 'colmado'},
      {'buildingId': engine.state.currentBuildingId},
    ),
  );

  for (final word in ['pan', 'pollo']) {
    engine.startListeningChallenge(targetWordId: word);
    final event = engine.dispatch(SubmitListeningPick(word));
    expect(event, isA<TownListeningOutcomeEvent>());
    final correct = (event as TownListeningOutcomeEvent).correct;
    expect(correct, isTrue);
    expect(engine.dailyNeedsMet, word == 'pollo');
    steps.add(
      step(
        'completeListeningChallenge',
        {'targetWordId': word, 'pick': word},
        {'correct': correct, ...state()},
      ),
    );
  }

  engine.recordWordMet('bollo');
  expect(store.streakCalls, 1);
  steps.add(step('recordWordMet', {'wordId': 'bollo'}, state()));
  // Cross midnight before yesterday's successful reviews are due again.
  clock.now = DateTime.utc(2026, 11, 21).millisecondsSinceEpoch;
  engine.syncClock();
  expect(engine.lastRealDayUtc, '2026-11-21');
  expect(engine.inspectNeeds().hasAnyNeed, isFalse);
  expect(engine.dailyNeedsMet, isFalse);
  expect(store.streakCalls, 1);
  steps.add(step('syncClock', {'atMs': clock.now}, state()));
  engine.recordWordMet('sopa');
  expect(store.streak, 2);
  expect(store.streakCalls, 2);
  steps.add(step('recordWordMet', {'wordId': 'sopa'}, state()));

  return [
    scenario('qualifying_activity_and_rollover', {
      'pack': _packInput(pack),
      'startMs': baseMs,
      'utcOffsetMinutes': 0,
      'initialMoney': 20,
      'seed': seed,
    }, steps),
  ];
}

List<Json> townA1Scenarios(TownPack realPack) {
  final clock = FakeClock(baseMs);
  final progress = PalabrasStore(MemoryKeys(), clock, utcOffset: _offset);
  addTearDown(progress.dispose);
  final engine = openTown(realPack, progress, clock);
  final stages = engine.a1Stages;
  final stageIds = [for (var n = 1; n <= 10; n++) 'a1_$n'];
  expect(stages.map((stage) => stage.id), stageIds);

  Json unlockState() => {
    'stage': engine.a1Stage,
    'unlocked': engine.unlockedA1Stages.toList(),
  };

  final steps = [step('inspectStages', {}, unlockState())];
  expect(engine.unlockedA1Stages, {'a1_1'});
  // Use the real pack's stage bases. The engine, not the fixture, decides
  // which stage unlocks after each batch of recorded encounters.
  for (final (index, stage) in stages.indexed) {
    final basis = stage.coreItems.isEmpty ? stage.items : stage.coreItems;
    final keys = basis.map((item) => item.progressKey).toSet().toList();
    for (final key in keys) {
      progress.markMet(key);
    }
    engine.syncClock();
    expect(engine.unlockedA1Stages, stageIds.take(index + 2).toSet());
    steps.add(
      step('markMetAndInspectStages', {'progressKeys': keys}, unlockState()),
    );
  }
  return [
    scenario('sequential_unlocks', {
      'packPath': _packPath,
      'startMs': baseMs,
      'utcOffsetMinutes': 0,
      'seed': seed,
    }, steps),
  ];
}

List<Json> townGraduationScenarios(TownPack realPack) {
  final clock = FakeClock(baseMs);
  final pack = syntheticTownPack();
  final progress = PalabrasStore(MemoryKeys(), clock, utcOffset: _offset);
  addTearDown(progress.dispose);
  final engine = openTown(pack, progress, clock);
  final steps = <Json>[];
  for (final keys in [
    ['pan', 'pollo', 'bollo'],
    ['sopa'],
  ]) {
    for (final key in keys) {
      progress.markMet(key);
    }
    final worldReady = engine.isA1GraduationReady;
    final featureReady = TownA1Layer.isA1GraduationReady(
      pack: pack,
      progress: progress,
    );
    expect(worldReady, keys.length == 1);
    expect(featureReady, worldReady);
    steps.add(
      step(
        'markMetAndCheckGraduation',
        {'progressKeys': keys},
        {'worldReady': worldReady, 'featureReady': featureReady},
      ),
    );
  }

  // The shell can evaluate A1 progress before a newer snapshot arrives.
  // Test the stored a1Done path with an A1 snapshot as well as the A2 path.
  final kid = openTown(realPack, progress, clock).exportSave();
  const cases = [
    (level: CefrLevel.a1, done: false, handled: false, movedOut: false),
    (level: CefrLevel.a2, done: false, handled: false, movedOut: false),
    (level: CefrLevel.a1, done: true, handled: false, movedOut: false),
    (level: CefrLevel.a2, done: true, handled: true, movedOut: false),
    (level: CefrLevel.a2, done: true, handled: false, movedOut: true),
  ];
  for (final testCase in cases) {
    if (testCase.done) progress.markA1Done();
    final saveJson = kid.toJson();
    (saveJson['worldFlags'] as Json)['movedOut'] = testCase.movedOut;
    final snapshot = TownSnapshot(
      currentBuildingId: kid.currentBuildingId,
      currentRoomId: kid.currentRoomId,
      timeBlock: kid.timeBlock,
      townDay: kid.townDay,
      learnerLevel: testCase.level,
      money: kid.money,
      appearance: kid.appearance,
    );
    final trigger = TownA1Layer.shouldTriggerGrowUp(
      snapshot: snapshot,
      progress: progress,
      save: TownSave.fromJson(saveJson),
      alreadyHandledInSession: testCase.handled,
    );
    steps.add(
      step('shouldTriggerGrowUp', {
        'snapshotLearnerLevel': testCase.level.name,
        'markA1Done': testCase.done,
        'alreadyHandledInSession': testCase.handled,
        'save': saveJson,
      }, trigger),
    );
  }
  return [
    scenario('graduation_and_grow_up', {
      'pack': _packInput(pack),
      'startMs': baseMs,
      'utcOffsetMinutes': 0,
      'seed': seed,
    }, steps),
  ];
}
