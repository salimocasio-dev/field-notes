import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

class _MemKv implements KeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

void main() {
  const utcMinus4 = Duration(hours: -4);

  ({TestClock clock, PalabrasStore progress, TownWorldEngine engine})
  createUtcMinus4Env(int initialNowMs, {TownSave? initialSave}) {
    final clock = TestClock(initialNowMs);
    final progress = PalabrasStore(_MemKv(), clock, utcOffset: utcMinus4);
    final engine = TownWorldEngine(
      pack: esPack(),
      progress: progress,
      clock: clock,
      rng: Mulberry32(1),
      initialSave: initialSave,
      utcOffset: utcMinus4,
    );
    addTearDown(engine.dispose);
    return (clock: clock, progress: progress, engine: engine);
  }

  group('Town local calendar day (UTC-4 & TownCalendar)', () {
    test('UTC-4 three-times boundary: 7:59 pm, 8:01 pm (UTC midnight crossed), and 12:01 am local', () {
      final t1959 = DateTime.utc(2026, 12, 1, 23, 59).millisecondsSinceEpoch;
      final (:clock, :progress, :engine) = createUtcMinus4Env(t1959);

      expect(engine.lastRealDayUtc, '2026-12-01');

      engine.recordWordMet('pan');
      expect(engine.dailyNeedsMet, isTrue);
      expect(engine.newWordsMetToday, 1);
      expect(progress.streak, 1);

      // 8:01 pm local = 00:01 UTC Dec 2 (past UTC midnight, still Dec 1 locally).
      final t2001 = DateTime.utc(2026, 12, 2, 0, 1).millisecondsSinceEpoch;
      clock.advanceMs(t2001 - clock.nowMs());
      final eventAfterUtcMidnight = engine.syncClock();

      expect(eventAfterUtcMidnight, isNull);
      expect(engine.lastRealDayUtc, '2026-12-01');
      expect(engine.slumpLevel, 0);
      expect(engine.state.townDay, 1);
      expect(engine.dailyNeedsMet, isTrue);
      expect(engine.newWordsMetToday, 1);
      expect(progress.streak, 1);

      // 12:01 am local Dec 2 = 04:01 UTC Dec 2 (past local midnight).
      final t0001Next = DateTime.utc(2026, 12, 2, 4, 1).millisecondsSinceEpoch;
      clock.advanceMs(t0001Next - clock.nowMs());
      final eventAfterLocalMidnight = engine.syncClock();

      expect(eventAfterLocalMidnight, isNull);
      expect(engine.lastRealDayUtc, '2026-12-02');
      expect(engine.slumpLevel, 0);
      expect(engine.dailyNeedsMet, isFalse);
      expect(engine.needsClearedToday, 0);
      expect(engine.newWordsMetToday, 0);
      expect(progress.streak, 1);

      // Completing a need / meeting a word on Day 2 increments streak to 2.
      engine.recordWordMet('pollo');
      expect(engine.dailyNeedsMet, isTrue);
      expect(progress.streak, 2);
    });

    test('heard today in plans respects UTC-4 local calendar day across UTC midnight', () {
      final t1959 = DateTime.utc(2026, 12, 1, 23, 59).millisecondsSinceEpoch;
      final (:clock, :progress, :engine) = createUtcMinus4Env(t1959);
      final pack = esPack();
      const calendar = TownCalendar(utcMinus4);

      // Miss intro on ear at 7:59 pm local -> due 10 minutes later (8:09 pm local).
      progress.markMet('pan');
      progress.answer('pan', Skill.ear, ok: false, intro: true);

      // Advance to 8:10 pm local (00:10 UTC Dec 2): due in progress, but still Dec 1 local.
      final t2010 = DateTime.utc(2026, 12, 2, 0, 10).millisecondsSinceEpoch;
      clock.advanceMs(t2010 - clock.nowMs());
      expect(progress.due(Skill.ear, at: t2010), contains('pan'));
      expect(
        canGradePlanWordOnRealClock(
          pack: pack,
          progress: progress,
          wordId: 'pan',
          nowMs: t2010,
          gradedPlanWordsToday: const <String>{},
          calendar: calendar,
        ),
        isFalse,
      );

      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday,
      );
      engine.completeStop(countsAsNeed: false);
      engine.dispatch(const TravelTo('colmado'));

      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isTrue);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isFalse);
      expect(progress.due(Skill.ear, at: t2010), contains('pan'));

      // Advance to 12:01 am local Dec 2 (04:01 UTC Dec 2): new local day, now gradable.
      final t0001Next = DateTime.utc(2026, 12, 2, 4, 1).millisecondsSinceEpoch;
      clock.advanceMs(t0001Next - clock.nowMs());
      expect(
        canGradePlanWordOnRealClock(
          pack: pack,
          progress: progress,
          wordId: 'pan',
          nowMs: t0001Next,
          gradedPlanWordsToday: const <String>{},
          calendar: calendar,
        ),
        isTrue,
      );

      engine.dispatch(const TravelTo('home'));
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
      expect(progress.due(Skill.ear, at: t0001Next), isNot(contains('pan')));
    });

    test('pre-change save with future-dated lastRealDayUtc normalizes to local day without slump or repeat day', () {
      // Save written at 9:00 pm local Dec 1 (01:00 UTC Dec 2) before fix had lastRealDayUtc: '2026-12-02'.
      final t2130 = DateTime.utc(2026, 12, 2, 1, 30).millisecondsSinceEpoch;
      final legacyClock = TestClock(t2130);
      final pack = esPack();

      final legacySave = TownSave(
        townDay: 3,
        timeBlock: TownTimeBlock.evening,
        currentBuildingId: 'colmado',
        currentRoomId: 'colmado_room',
        money: 42,
        slumpLevel: 0,
        appearance: testApp(),
        normalDailyNeedTarget: 4,
        lastRealDayUtc: '2026-12-02',
        worldFlags: const {
          'world.needsClearedToday': 2,
          'world.newWordsMetToday': 1,
        },
      );

      // 1) Load via TownWorldEngine(..., initialSave: legacySave).
      final progressA = PalabrasStore(
        _MemKv(),
        legacyClock,
        utcOffset: utcMinus4,
      );
      // Make a core word due so any false rollover would escalate slump.
      progressA.markMet('pan');
      progressA.answer('pan', Skill.ear, ok: false, intro: true);
      final t2145 = DateTime.utc(2026, 12, 2, 1, 45).millisecondsSinceEpoch;
      legacyClock.advanceMs(t2145 - legacyClock.nowMs());
      expect(progressA.due(Skill.ear, at: t2145), contains('pan'));

      final engineFromCtor = TownWorldEngine(
        pack: pack,
        progress: progressA,
        clock: legacyClock,
        rng: Mulberry32(1),
        initialSave: legacySave,
        utcOffset: utcMinus4,
      );
      addTearDown(engineFromCtor.dispose);

      expect(engineFromCtor.lastRealDayUtc, '2026-12-01');
      expect(engineFromCtor.exportSave().lastRealDayUtc, '2026-12-01');
      expect(engineFromCtor.slumpLevel, 0);
      expect(engineFromCtor.state.townDay, 3);
      expect(engineFromCtor.needsClearedToday, 2);
      expect(engineFromCtor.newWordsMetToday, 1);

      // 2) Load via engine.loadSave(legacySave).
      final loadClock = TestClock(t2130);
      final progressB = PalabrasStore(
        _MemKv(),
        loadClock,
        utcOffset: utcMinus4,
      );
      progressB.markMet('pan');
      progressB.answer('pan', Skill.ear, ok: false, intro: true);
      loadClock.advanceMs(t2145 - loadClock.nowMs());

      final engineViaLoadSave = TownWorldEngine(
        pack: pack,
        progress: progressB,
        clock: loadClock,
        rng: Mulberry32(1),
        utcOffset: utcMinus4,
      );
      addTearDown(engineViaLoadSave.dispose);

      engineViaLoadSave.loadSave(legacySave);
      expect(engineViaLoadSave.lastRealDayUtc, '2026-12-01');
      expect(engineViaLoadSave.exportSave().lastRealDayUtc, '2026-12-01');
      expect(engineViaLoadSave.slumpLevel, 0);
      expect(engineViaLoadSave.state.townDay, 3);
      expect(engineViaLoadSave.needsClearedToday, 2);
      expect(engineViaLoadSave.newWordsMetToday, 1);

      // Advancing past local midnight (Dec 2 00:01 local = 04:01 UTC) rolls cleanly to '2026-12-02'.
      final t0001Dec2 = DateTime.utc(2026, 12, 2, 4, 1).millisecondsSinceEpoch;
      legacyClock.advanceMs(t0001Dec2 - legacyClock.nowMs());
      final rolloverEvent = engineFromCtor.syncClock();

      expect(rolloverEvent, isNull);
      expect(engineFromCtor.lastRealDayUtc, '2026-12-02');
      expect(engineFromCtor.exportSave().lastRealDayUtc, '2026-12-02');
      expect(engineFromCtor.needsClearedToday, 0);
      expect(engineFromCtor.newWordsMetToday, 0);
      // Dec 1 had an active due word ('pan'), so rolling from Dec 1 -> Dec 2 escalates slump by 1.
      expect(engineFromCtor.slumpLevel, 1);
      expect(engineFromCtor.state.townDay, 3);
    });

    test('real two-day gap at UTC-4 evaluates active needs at local dayEndMs (including words due after UTC midnight)', () {
      // Start at Dec 1, 9:20 pm local (01:20 UTC Dec 2).
      final t2120 = DateTime.utc(2026, 12, 2, 1, 20).millisecondsSinceEpoch;
      final (:clock, :progress, :engine) = createUtcMinus4Env(t2120);

      expect(engine.lastRealDayUtc, '2026-12-01');
      expect(engine.state.townDay, 1);

      // Answer 'pan' wrong on intro at 9:20 pm local -> due at 9:30 pm local (01:30 UTC Dec 2),
      // which is AFTER UTC midnight of Dec 1->2, but BEFORE local midnight of Dec 1->2!
      progress.markMet('pan');
      progress.answer('pan', Skill.ear, ok: false, intro: true);

      // Jump two local days to Dec 3, 10:00 am local (14:00 UTC Dec 3).
      final tDec3 = DateTime.utc(2026, 12, 3, 14, 0).millisecondsSinceEpoch;
      clock.advanceMs(tDec3 - clock.nowMs());
      final rollover = engine.syncClock();

      expect(rollover, isNull);
      expect(engine.lastRealDayUtc, '2026-12-03');
      expect(engine.slumpLevel, 2);
      expect(engine.state.slumpTier, SlumpTier.mild);
      expect(engine.state.townDay, 1);

      // Starting from slumpLevel 4 with a word due at 9:30 pm local (after UTC midnight),
      // jumping two local days escalates slump by 2 to kMaxSlumpLevel (6) and triggers pass-out.
      final clockPassOut = TestClock(t2120);
      final progressPassOut = PalabrasStore(
        _MemKv(),
        clockPassOut,
        utcOffset: utcMinus4,
      );
      progressPassOut.markMet('pan');
      progressPassOut.answer('pan', Skill.ear, ok: false, intro: true);
      final enginePassOut = TownWorldEngine(
        pack: esPack(),
        progress: progressPassOut,
        clock: clockPassOut,
        rng: Mulberry32(1),
        initialSave: mkSave(clockPassOut, slump: 4, utcOffset: utcMinus4),
        utcOffset: utcMinus4,
      );
      addTearDown(enginePassOut.dispose);

      clockPassOut.advanceMs(tDec3 - clockPassOut.nowMs());
      final passOut = enginePassOut.syncClock();

      expect(enginePassOut.lastRealDayUtc, '2026-12-03');
      expect(enginePassOut.slumpLevel, kMaxSlumpLevel);
      expect(enginePassOut.state.slumpTier, SlumpTier.passedOut);
      expect(passOut, isNotNull);
      expect(passOut!.passedOut, isTrue);
      expect(enginePassOut.state.townDay, 2);
    });

    test('TownCalendar civil-day utilities across offsets and boundaries', () {
      const calMinus4 = TownCalendar(Duration(hours: -4));
      const calPlus9 = TownCalendar(Duration(hours: 9));
      const calUtc = TownCalendar(Duration.zero);
      const calLocal = TownCalendar();

      for (final cal in [calMinus4, calPlus9, calUtc, calLocal]) {
        for (final day in [
          '2026-12-01',
          '2026-12-31',
          '2024-02-28',
          '2024-02-29',
        ]) {
          final end = cal.dayEndMs(day);
          expect(
            cal.dayKey(end),
            day,
            reason: 'end of $day for ${cal.utcOffset}',
          );
          expect(
            cal.dayKey(end + 1),
            TownCalendar.addDays(day, 1),
            reason: 'next ms after $day for ${cal.utcOffset}',
          );
        }
      }

      // Month, year, and leap-year boundaries.
      expect(TownCalendar.addDays('2024-02-28', 1), '2024-02-29');
      expect(TownCalendar.addDays('2024-02-29', 1), '2024-03-01');
      expect(TownCalendar.addDays('2025-02-28', 1), '2025-03-01');
      expect(TownCalendar.addDays('2026-12-31', 1), '2027-01-01');
      expect(TownCalendar.addDays('2027-01-01', -1), '2026-12-31');

      expect(TownCalendar.daysBetween('2026-12-01', '2026-12-03'), 2);
      expect(TownCalendar.daysBetween('2026-12-03', '2026-12-01'), -2);
      expect(TownCalendar.daysBetween('2024-02-28', '2024-03-01'), 2);
      expect(TownCalendar.daysBetween('2026-12-31', '2027-01-01'), 1);

      expect(TownCalendar.parseDayKey('2026-12-01'), DateTime.utc(2026, 12, 1));
      for (final bad in [
        '',
        '2026-12-1',
        '2026-13-01',
        '2025-02-29',
        '2026-04-31',
        'not-a-date',
      ]) {
        expect(
          () => TownCalendar.parseDayKey(bad),
          throwsFormatException,
          reason: 'Expected FormatException for "$bad"',
        );
      }
    });
  });
}
