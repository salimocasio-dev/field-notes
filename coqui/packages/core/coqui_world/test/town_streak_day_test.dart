import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

class _MemKv implements KeyValueStore {
  final Map<String, String> _values = <String, String>{};
  int writes = 0;

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    writes += 1;
    _values[key] = value;
  }
}

class _StreakSpyStore extends PalabrasStore {
  _StreakSpyStore(super.kv, super.clock) : super(utcOffset: Duration.zero);

  int recordStreakDayCalls = 0;
  int addMinutesCalls = 0;
  final markMetCalls = <String>[];

  @override
  void markMet(String word) {
    markMetCalls.add(word);
    super.markMet(word);
  }

  @override
  void recordStreakDay() {
    recordStreakDayCalls += 1;
    super.recordStreakDay();
  }

  @override
  void addMinutes(double m) {
    addMinutesCalls += 1;
    super.addMinutes(m);
  }
}

void _makeEarDue(_StreakSpyStore store, TestClock clock, String word) {
  store.markMet(word);
  store.answer(word, Skill.ear, ok: false, intro: true);
  clock.advanceMs(15 * 60000);
}

void _makeMouthDueOnly(_StreakSpyStore store, TestClock clock, String word) {
  store.markMet(word);
  store.answer(word, Skill.ear, ok: true);
  clock.advanceDays(1);
  store.answer(word, Skill.ear, ok: true);
  store.answer(word, Skill.mouth, ok: false, intro: true);
  clock.advanceMs(15 * 60000);
  store.answer(word, Skill.ear, ok: true);
}

({TestClock clock, _StreakSpyStore progress, TownWorldEngine engine, _MemKv kv})
_createEnv({
  TownPack? pack,
  int money = 0,
  TownSave? initialSave,
  TestClock? clock,
  _StreakSpyStore? progress,
  _MemKv? kv,
}) {
  final c = clock ?? TestClock();
  final mem = kv ?? _MemKv();
  final store = progress ?? _StreakSpyStore(mem, c);
  final engine = TownWorldEngine(
    pack: pack ?? esPack(),
    progress: store,
    clock: c,
    rng: Mulberry32(1),
    initialMoney: money,
    initialSave: initialSave,
    utcOffset: Duration.zero,
  );
  addTearDown(engine.dispose);
  return (clock: c, progress: store, engine: engine, kv: mem);
}

TestPack _a1ExtraIntroPack() {
  TownTouchArea ta(String id, String itemId, double x) =>
      TownTouchArea(id: id, itemId: itemId, x: x, y: 20, w: 30, h: 30);

  TownItem stageItem(String id, NeedArea area) => tItem(
    id,
    lemma: id,
    core: true,
    area: area,
    tags: const {'stage:a1_1', 'countable'},
  );

  return TestPack(
    language: Language.spanish,
    layout: TownLayout(
      nodes: const [
        TownNode(id: 'n_home', x: 0, y: 0),
        TownNode(id: 'n_family_house', x: 10, y: 0),
      ],
      streets: [
        TownStreet(
          id: 'st_main',
          fromNodeId: 'n_home',
          toNodeId: 'n_family_house',
        ),
      ],
      buildings: [
        TownBuilding(
          id: 'home',
          nodeId: 'n_home',
          lockedUntilLevel: CefrLevel.a1,
          entryRoomId: 'home_room',
          primaryArea: NeedArea.bills,
        ),
        TownBuilding(
          id: 'family_house',
          nodeId: 'n_family_house',
          lockedUntilLevel: CefrLevel.a1,
          entryRoomId: 'family_house_front',
          primaryArea: NeedArea.lonely,
        ),
      ],
    ),
    items: {
      'puerta': stageItem('puerta', NeedArea.tired),
      'mesa': stageItem('mesa', NeedArea.messyHome),
      'silla': stageItem('silla', NeedArea.tired),
      'agua': stageItem('agua', NeedArea.hungry),
    },
    rooms: {
      'home_room': TownRoomLayout(
        id: 'home_room',
        buildingId: 'home',
        level: CefrLevel.a2,
        sizeW: 200,
        sizeH: 200,
        touchAreas: [ta('ta_puerta_h', 'puerta', 10)],
      ),
      'family_house_front': TownRoomLayout(
        id: 'family_house_front',
        buildingId: 'family_house',
        level: CefrLevel.a1,
        sizeW: 200,
        sizeH: 200,
        touchAreas: [
          ta('ta_puerta', 'puerta', 10),
          ta('ta_mesa', 'mesa', 50),
          ta('ta_silla', 'silla', 90),
          ta('ta_agua', 'agua', 130),
        ],
      ),
    },
  );
}

void main() {
  group('Daily Town needs streak day recording', () {
    test('open needs: clearing one leaves streak unmet; clearing last marks streak once with zero minutes', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);
      _makeEarDue(progress, clock, 'pan');
      _makeEarDue(progress, clock, 'pollo');

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
        money: 20,
      );

      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.streak, 0);
      expect(progress.recordStreakDayCalls, 0);

      engine.dispatch(const TravelTo('colmado'));
      engine.startListeningChallenge(targetWordId: 'pan');
      final panPick = engine.dispatch(const SubmitListeningPick('pan'));
      expect((panPick as TownListeningOutcomeEvent).correct, isTrue);

      expect(engine.needsClearedToday, 1);
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.streak, 0);
      expect(progress.recordStreakDayCalls, 0);

      engine.startListeningChallenge(targetWordId: 'pollo');
      final polloPick = engine.dispatch(const SubmitListeningPick('pollo'));
      expect((polloPick as TownListeningOutcomeEvent).correct, isTrue);

      expect(engine.needsClearedToday, 2);
      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);

      // Subsequent same-day actions must not re-record today's streak day.
      engine.recordWordMet('bollo');
      engine.completeStop(clearedNeedArea: NeedArea.hungry);
      engine.payExpense(expenseId: 'rent_1', amount: 5);

      expect(progress.recordStreakDayCalls, 1);
      expect(progress.streak, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test('day with no needs and nothing done does not mark streak day across travel, free tap, or syncClock', () {
      final (:clock, :progress, :engine, kv: _) = _createEnv();

      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isFalse);

      engine.dispatch(const TravelTo('colmado'));
      tapObj(engine, 'ta_pan');
      clock.advanceMs(60000);
      engine.syncClock();

      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.streak, 0);
      expect(progress.recordStreakDayCalls, 0);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test('earned saved-word history survives removing the saved entry', () {
      final (:clock, :progress, :engine, kv: _) = _createEnv();
      const key = 'agua fresca';
      final at = clock.nowMs();
      progress.addAddedWord(AddedWord(word: key, addedAt: at));
      expect(progress.isMet(key), isFalse);

      bool record() => engine.recordLearningOutcome(
        outcomeId: 'read-and-answer',
        occurredAtMs: at,
        wordId: ' AGUA   FRESCA ',
        skill: Skill.ear,
        ok: true,
      );

      expect(record(), isTrue);
      expect(progress.isMet(key), isTrue);
      expect(record(), isFalse);
      expect(progress.markMetCalls, [key]);
      final before = progress.word(key)!.ear;
      expect((before.n, before.bien), (1, 1));
      expect(progress.removeAddedWord(key), isTrue);
      expect(progress.addedWord(key), isNull);
      expect(progress.isMet(key), isTrue);
      final after = progress.word(key)!.ear;
      expect(
        (after.n, after.bien, after.due),
        (before.n, before.bien, before.due),
      );
      expect(engine.newWordsMetToday, 0);
      expect(engine.needsClearedToday, 0);
    });

    test(
      'saved-word activity survives reload but waits for the last open need',
      () {
        final clock = TestClock();
        final kv = _MemKv();
        final progress = _StreakSpyStore(kv, clock);
        _makeEarDue(progress, clock, 'pan');
        const key = 'agua fresca';
        progress.addAddedWord(AddedWord(word: key, addedAt: clock.nowMs()));
        progress.markMet(key);
        final (:engine, clock: _, progress: _, kv: _) = _createEnv(
          clock: clock,
          progress: progress,
          kv: kv,
          initialSave: mkSave(clock, slump: 2, utcOffset: Duration.zero),
        );

        final needs = engine.inspectNeeds();
        expect(needs.hasAnyNeed, isTrue);
        expect(
          engine.recordLearningOutcome(
            outcomeId: 'quest-read',
            occurredAtMs: clock.nowMs(),
            wordId: '   AGUA   FRESCA ',
            skill: Skill.read,
            ok: true,
          ),
          isTrue,
        );
        expect(progress.word(key)?.read?.bien, 1);
        expect(progress.word(key)?.mouth.n, 0);
        expect(progress.word('   AGUA   FRESCA '), isNull);
        expect(progress.streak, 0);
        expect(progress.recordStreakDayCalls, 0);
        final after = engine.inspectNeeds();
        expect(after.areaNeeds, needs.areaNeeds);
        expect(after.buildingNeeds, needs.buildingNeeds);
        expect(after.metCoreCounts, needs.metCoreCounts);
        expect(after.dueCoreCounts, needs.dueCoreCounts);
        expect(engine.dailyNeedsMet, isFalse);
        expect(engine.needsClearedToday, 0);
        expect(engine.newWordsMetToday, 0);
        expect(engine.slumpLevel, 2);

        engine.startListeningChallenge(
          targetWordId: key,
          optionItemIds: [key, 'pollo', 'sopa'],
        );
        engine.dispatch(const SubmitListeningPick(key));
        expect(progress.recordStreakDayCalls, 0);
        expect(progress.word(key)?.ear.bien, 1);

        final save = engine.exportSave();
        final restored = _createEnv(
          clock: clock,
          progress: progress,
          initialSave: save,
        ).engine;
        expect(progress.streak, 0);
        expect(progress.recordStreakDayCalls, 0);
        expect(restored.dailyNeedsMet, isFalse);
        expect(restored.inspectNeeds().hasAnyNeed, isTrue);

        // Clearing the last due word on another surface leaves the saved
        // interaction as the only qualifying Town activity on reload.
        progress.answer('pan', Skill.ear, ok: true);
        restored.loadSave(save);
        expect(restored.needsClearedToday, 0);
        expect(restored.newWordsMetToday, 0);
        expect(restored.inspectNeeds().hasAnyNeed, isFalse);
        expect(restored.dailyNeedsMet, isTrue);
        expect(progress.streak, 1);
        expect(progress.recordStreakDayCalls, 1);
        restored.completeStop(countsAsNeed: false);
        expect(progress.recordStreakDayCalls, 1);

        clock.advanceDays(1);
        restored.syncClock();
        expect(
          restored.exportSave().worldFlags['world.savedWordCompletedToday'],
          isFalse,
        );
        expect(progress.recordStreakDayCalls, 1);
      },
    );

    test(
      'new word met on a day with no needs marks streak day via recordWordMet',
      () {
        final (:clock, :progress, :engine, kv: _) = _createEnv();

        expect(engine.inspectNeeds().hasAnyNeed, isFalse);
        expect(engine.dailyNeedsMet, isFalse);

        engine.recordWordMet('pan');

        expect(engine.newWordsMetToday, 1);
        expect(engine.dailyNeedsMet, isTrue);
        expect(progress.streak, 1);
        expect(progress.recordStreakDayCalls, 1);
        expect(progress.minutes, 0);
        expect(progress.addMinutesCalls, 0);

        // Already-met word does not increment calls.
        engine.recordWordMet('pan');
        expect(progress.recordStreakDayCalls, 1);
        expect(progress.streak, 1);
      },
    );

    test('A1 extra-intro listening prompt meeting a new word with no needs marks streak day', () {
      final (:clock, :progress, :engine, kv: _) = _createEnv(
        pack: _a1ExtraIntroPack(),
      );

      final intro = engine.startA1ExtraIntroPrompt();
      expect(intro, isNotNull);
      final targetId = intro!.dueWordId!;

      final result = engine.dispatch(SubmitListeningPick(targetId));
      expect((result as TownListeningOutcomeEvent).correct, isTrue);

      expect(engine.newWordsMetToday, 1);
      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test('speaking challenge (SubmitSpeech) clearing the last due mouth word marks streak day', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);
      _makeMouthDueOnly(progress, clock, 'pan');

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
      );

      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);

      engine.dispatch(const TravelTo('colmado'));
      engine.startSpeakingChallenge(targetWordId: 'pan');
      final outcome = say(engine, ['pan']);
      expect(outcome.kind, TownSpeechOutcomeKind.accepted);

      expect(engine.needsClearedToday, 1);
      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test(
      'remembered scheduled plan clearing the last due word marks streak day',
      () {
        final clock = TestClock();
        final kv = _MemKv();
        final progress = _StreakSpyStore(kv, clock);
        _makeEarDue(progress, clock, 'pan');
        // Advance 2 UTC days so:
        // (1) canGradePlanWordOnRealClock allows grading 'pan' (not answered today)
        // (2) yesterday has no activity in PalabrasStore so streak starts at 0.
        clock.advanceDays(2);

        final (:engine, clock: _, progress: _, kv: _) = _createEnv(
          clock: clock,
          progress: progress,
          kv: kv,
        );

        expect(engine.inspectNeeds().hasAnyNeed, isTrue);
        expect(engine.dailyNeedsMet, isFalse);

        engine.schedulePlan(
          wordId: 'pan',
          buildingId: 'colmado',
          kind: TownPlanKind.laterToday,
        );
        engine.completeStop(countsAsNeed: false);
        engine.dispatch(const TravelTo('colmado'));

        expect(engine.lastResolvedPlans.length, 1);
        expect(engine.lastResolvedPlans.single.remembered, isTrue);
        expect(engine.lastResolvedPlans.single.gradedOnRealClock, isTrue);
        expect(engine.needsClearedToday, 1);
        expect(engine.inspectNeeds().hasAnyNeed, isFalse);
        expect(engine.dailyNeedsMet, isTrue);
        expect(progress.streak, 1);
        expect(progress.recordStreakDayCalls, 1);
        expect(progress.minutes, 0);
        expect(progress.addMinutesCalls, 0);
      },
    );

    test('completeStop resolving a due plan clears the last need and first records streak day', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);
      _makeEarDue(progress, clock, 'pan');
      clock.advanceDays(2);

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
      );

      engine.dispatch(const TravelTo('colmado'));
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);

      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday,
      );
      engine.completeStop(countsAsNeed: false);

      expect(engine.state.timeBlock, TownTimeBlock.midday);
      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isTrue);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isTrue);
      expect(engine.needsClearedToday, 1);
      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test('payExpense advancing clock to resolve a due plan clears the last need and first records streak day', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);
      _makeEarDue(progress, clock, 'pan');
      clock.advanceDays(2);

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
        money: 20,
      );

      engine.dispatch(const TravelTo('colmado'));
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);

      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday,
      );
      engine.payExpense(expenseId: 'bill_1', amount: 5, advanceTownClock: true);

      expect(engine.state.timeBlock, TownTimeBlock.midday);
      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isTrue);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isTrue);
      expect(engine.needsClearedToday, 1);
      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test('completeStop and payExpense while a core need remains open do not record streak day', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);
      _makeEarDue(progress, clock, 'pan');

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
        money: 20,
      );

      engine.dispatch(const TravelTo('colmado'));
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);

      engine.completeStop(countsAsNeed: true);
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.streak, 0);
      expect(progress.recordStreakDayCalls, 0);

      engine.payExpense(expenseId: 'bill_1', amount: 5, advanceTownClock: true);
      expect(engine.inspectNeeds().hasAnyNeed, isTrue);
      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.streak, 0);
      expect(progress.recordStreakDayCalls, 0);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });

    test('reloading the same day keeps dailyNeedsMet and streak idempotently, and backfills streak if missing in progress', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);
      _makeEarDue(progress, clock, 'pan');

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
      );

      engine.dispatch(const TravelTo('colmado'));
      engine.startListeningChallenge(targetWordId: 'pan');
      engine.dispatch(const SubmitListeningPick('pan'));
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);

      final saved = engine.exportSave();
      final writesBeforeReload = kv.writes;

      // Reload via TownWorldEngine(..., initialSave: saved) on same progress.
      final reloadedFromCtor = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
        initialSave: saved,
      );
      expect(reloadedFromCtor.engine.dailyNeedsMet, isTrue);
      expect(progress.recordStreakDayCalls, 2);
      expect(kv.writes, writesBeforeReload);
      expect(progress.streak, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);

      // Subsequent same-day action on reloadedFromCtor.engine must not call
      // recordStreakDay again.
      reloadedFromCtor.engine.recordWordMet('bollo');
      expect(progress.recordStreakDayCalls, 2);
      expect(progress.streak, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);

      // Reload via engine.loadSave(saved).
      final writesBeforeLoadSave = kv.writes;
      engine.loadSave(saved);
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.recordStreakDayCalls, 3);
      expect(kv.writes, writesBeforeLoadSave);
      expect(progress.streak, 1);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);

      // Reload same-day save onto a progress store that did not yet have
      // today's streak day recorded -> records it on load.
      final freshKv = _MemKv();
      final unrecordedProgress = _StreakSpyStore(freshKv, clock);
      unrecordedProgress.markMet('pan');
      unrecordedProgress.answer('pan', Skill.ear, ok: true);
      expect(unrecordedProgress.streak, 0);
      expect(unrecordedProgress.recordStreakDayCalls, 0);

      final backfilled = _createEnv(
        clock: clock,
        progress: unrecordedProgress,
        kv: freshKv,
        initialSave: saved,
      );
      expect(backfilled.engine.dailyNeedsMet, isTrue);
      expect(unrecordedProgress.streak, 1);
      expect(unrecordedProgress.recordStreakDayCalls, 1);
      expect(unrecordedProgress.minutes, 0);
      expect(unrecordedProgress.addMinutesCalls, 0);
    });

    test('next Town day starts unmet and meeting Day 2 increments streak to 2; loading yesterday save does not grant today streak', () {
      final clock = TestClock();
      final kv = _MemKv();
      final progress = _StreakSpyStore(kv, clock);

      final (:engine, clock: _, progress: _, kv: _) = _createEnv(
        clock: clock,
        progress: progress,
        kv: kv,
      );

      // Day 1: meet a new word -> dailyNeedsMet == true, streak == 1.
      engine.recordWordMet('pan');
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 1);
      expect(progress.recordStreakDayCalls, 1);

      final yesterdaySave = engine.exportSave();

      // Advance to Day 2 and syncClock: starts unmet even with no open needs.
      clock.advanceDays(1);
      engine.syncClock();
      expect(engine.inspectNeeds().hasAnyNeed, isFalse);
      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.recordStreakDayCalls, 1);
      expect(progress.streak, 1);

      // Loading yesterday's met save on Day 2 must NOT grant Day 2's streak.
      final freshKv = _MemKv();
      final freshProgress = _StreakSpyStore(freshKv, clock);
      freshProgress.markMet('pan');
      final loadedYesterday = _createEnv(
        clock: clock,
        progress: freshProgress,
        kv: freshKv,
        initialSave: yesterdaySave,
      );
      expect(loadedYesterday.engine.dailyNeedsMet, isFalse);
      expect(freshProgress.recordStreakDayCalls, 0);
      expect(freshProgress.streak, 0);

      // Now meet a word on Day 2 on the original engine -> streak becomes 2.
      engine.recordWordMet('pollo');
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.recordStreakDayCalls, 2);
      expect(progress.streak, 2);
      expect(progress.minutes, 0);
      expect(progress.addMinutesCalls, 0);
    });
  });
}
