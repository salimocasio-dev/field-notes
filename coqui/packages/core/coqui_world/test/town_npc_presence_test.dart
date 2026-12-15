import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

TownNpc _npc(
  String id, {
  String role = 'clerk',
  String homeBuilding = 'home',
  String? homeRoom,
  Map<TownTimeBlock, String?> schedule = const {},
  CefrLevel level = CefrLevel.a1,
  TownLifeStage? minLifeStage,
  TownFlagCondition? requiresFlag,
}) => TownNpc(
  id: id,
  name: id,
  role: role,
  homeBuildingId: homeBuilding,
  homeRoomId: homeRoom,
  roomSchedule: schedule,
  level: level,
  minLifeStage: minLifeStage,
  requiresFlag: requiresFlag,
  appearance: testApp(),
);

TownPack _packWithNpcs(List<TownNpc> npcs) {
  final pack = esPack();
  return TestPack(
    language: pack.language,
    items: pack.items,
    layout: pack.layout,
    rooms: {
      ...pack.rooms,
      'home_second_room': TownRoomLayout(
        id: 'home_second_room',
        buildingId: 'home',
        level: CefrLevel.a1,
        sizeW: 320,
        sizeH: 240,
      ),
    },
    npcs: {for (final npc in npcs) npc.id: npc},
  );
}

const _absent = TownNoOpEvent(reason: 'npc_not_present');

void main() {
  test(
    'room schedules override home and daily presence, with offstage blocks',
    () {
      final pack = _packWithNpcs([
        _npc(
          'worker',
          homeRoom: 'home_room',
          schedule: {
            TownTimeBlock.morning: 'home_room',
            TownTimeBlock.midday: 'home_second_room',
            TownTimeBlock.afternoon: 'colmado_room',
            TownTimeBlock.evening: null,
          },
        ),
        _npc('unplaced'),
        _npc('resident', homeRoom: 'home_second_room'),
      ]);
      final engine = mkEnv(pack: pack).engine;

      expect(
        engine.dispatch(const TapPerson('worker')),
        isA<TownDialogueEvent>(),
      );
      expect(engine.dispatch(const TapPerson('unplaced')), _absent);
      expect(engine.dispatch(const TapPerson('resident')), _absent);
      engine.dispatch(const TravelTo('home', roomId: 'home_second_room'));
      expect(engine.dispatch(const TapPerson('worker')), _absent);
      expect(
        engine.dispatch(const TapPerson('resident')),
        isA<TownDialogueEvent>(),
      );

      engine.completeStop(countsAsNeed: false);
      expect(
        engine.dispatch(const TapPerson('worker')),
        isA<TownDialogueEvent>(),
      );
      engine.completeStop(countsAsNeed: false);
      expect(engine.dispatch(const TapPerson('worker')), _absent);
      engine.dispatch(const TravelTo('colmado'));
      expect(
        engine.dispatch(const TapPerson('worker')),
        isA<TownDialogueEvent>(),
      );

      engine.dispatch(const TravelTo('home'));
      engine.completeStop(countsAsNeed: false);
      expect(engine.dispatch(const TapPerson('worker')), _absent);
      engine.completeStop(countsAsNeed: false);
      expect(engine.dispatch(const TapPerson('worker')), _absent);
    },
  );

  test('visibility uses level, life stage, and effective world flags', () {
    final clock = TestClock();
    final progress = TestProgress(clock);
    final pack = _packWithNpcs([
      _npc(
        'adult_only',
        homeRoom: 'home_room',
        minLifeStage: TownLifeStage.a2Adult,
        requiresFlag: TownFlagCondition(key: 'movedOut'),
      ),
      _npc('b1_only', homeRoom: 'home_room', level: CefrLevel.b1),
      _npc(
        'invited',
        homeRoom: 'home_room',
        requiresFlag: TownFlagCondition(key: 'invited', equals: 'yes'),
      ),
    ]);
    final engine = mkEngine(clock, progress, pack: pack);

    expect(engine.dispatch(const TapPerson('adult_only')), _absent);
    expect(engine.dispatch(const TapPerson('b1_only')), _absent);
    expect(engine.dispatch(const TapPerson('invited')), _absent);

    engine.loadSave(mkSave(clock, flags: {'movedOut': true, 'invited': 'yes'}));
    expect(
      engine.dispatch(const TapPerson('adult_only')),
      isA<TownDialogueEvent>(),
    );
    expect(engine.dispatch(const TapPerson('b1_only')), _absent);
    expect(
      engine.dispatch(const TapPerson('invited')),
      isA<TownDialogueEvent>(),
    );

    progress.setCefr('B1');
    engine.loadSave(mkSave(clock, flags: {'lifeStage': 'a1_kid'}));
    expect(engine.dispatch(const TapPerson('adult_only')), _absent);
    expect(
      engine.dispatch(const TapPerson('b1_only')),
      isA<TownDialogueEvent>(),
    );
    expect(engine.dispatch(const TapPerson('invited')), _absent);

    engine.loadSave(mkSave(clock));
    expect(
      engine.dispatch(const TapPerson('adult_only')),
      isA<TownDialogueEvent>(),
    );
  });

  test('legacy packs accept both home-building and daily presence', () {
    final clock = TestClock();
    final pack = _packWithNpcs([
      _npc('local'),
      _npc('visitor', homeBuilding: 'colmado'),
      _npc('absent', homeBuilding: 'colmado'),
    ]);
    final engine = mkEngine(
      clock,
      TestProgress(clock),
      pack: pack,
      save: mkSave(
        clock,
        flags: {
          'world.dailyState': TownDailyState(
            weather: 'sunny',
            npcPresence: {
              'home': ['visitor'],
            },
          ).toJson(),
        },
      ),
    );
    expect(engine.dispatch(const TapPerson('local')), isA<TownDialogueEvent>());
    expect(
      engine.dispatch(const TapPerson('visitor')),
      isA<TownDialogueEvent>(),
    );
    expect(engine.dispatch(const TapPerson('absent')), _absent);
  });

  test(
    'a visible on-stage A1 companion can follow, but never when offstage',
    () {
      final clock = TestClock();
      final pack = _packWithNpcs([
        _npc(
          'guide',
          role: 'companion',
          homeRoom: 'home_room',
          schedule: {TownTimeBlock.morning: 'home_room'},
          requiresFlag: TownFlagCondition(key: 'following'),
        ),
      ]);
      final engine = mkEngine(
        clock,
        TestProgress(clock),
        pack: pack,
        save: mkSave(clock, flags: {'following': true}),
      );
      expect(engine.isA1KidMode, isTrue);
      engine.dispatch(const TravelTo('colmado'));
      expect(
        engine.dispatch(const TapPerson('guide')),
        isA<TownDialogueEvent>(),
      );
      engine.completeStop(countsAsNeed: false);
      expect(engine.dispatch(const TapPerson('guide')), _absent);

      engine.loadSave(mkSave(clock));
      expect(engine.dispatch(const TapPerson('guide')), _absent);
      engine.loadSave(
        mkSave(clock, flags: {'following': true, 'movedOut': true}),
      );
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.dispatch(const TapPerson('guide')), _absent);
    },
  );
}
