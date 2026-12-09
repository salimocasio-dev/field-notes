import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _dayMs = 86400000;
const _tenMinMs = 10 * 60000;
// 2026-03-02T12:00:00Z
final _t0 = DateTime.utc(2026, 3, 2, 12).millisecondsSinceEpoch;

PalabrasStore _store({
  String? stored,
  MemoryKeyValueStore? kv,
  SettableClock? clock,
  Duration utcOffset = Duration.zero,
  bool palabrasJsScheduler = false,
}) => PalabrasStore(
  kv ?? MemoryKeyValueStore(stored: stored, key: PalabrasStore.storageKey),
  clock ?? SettableClock(_t0),
  utcOffset: utcOffset,
  palabrasJsScheduler: palabrasJsScheduler,
);

int _utcNextMorning(int t, {Duration offset = Duration.zero}) {
  final offsetMs = offset.inMilliseconds;
  final shifted = DateTime.fromMillisecondsSinceEpoch(
    t + offsetMs,
    isUtc: true,
  );
  final morning = DateTime.utc(
    shifted.year,
    shifted.month,
    shifted.day,
    4,
  ).millisecondsSinceEpoch;
  return morning - offsetMs + _dayMs;
}

Map<String, dynamic> _rawWord(PalabrasStore s, String w) =>
    (s.raw['palabras'] as Map<String, dynamic>)[w] as Map<String, dynamic>;

void main() {
  group('proportional early-practice scaling', () {
    test(
      'halfway early right answer (fraction 0.5) scales gap 10.0 to 17.5',
      () {
        final t1 = _t0;
        final due1 = t1 + 10 * _dayMs;
        final stored = jsonEncode({
          'palabras': {
            'casa': {
              'w': 'casa',
              'primera': t1,
              'oida': 1,
              'ear': {
                'etapa': 3,
                'paso': 2,
                'seguidas': 0,
                'fallos': 0,
                'gap': 10,
                'due': due1,
                'aciertos': [t1],
                'ultima': t1,
                'aparcada': 0,
                'marca': 0,
                'n': 2,
                'bien': 2,
              },
              'mouth': {
                'etapa': 0,
                'paso': 1,
                'seguidas': 0,
                'fallos': 0,
                'gap': 0,
                'due': 0,
                'aciertos': [],
                'ultima': 0,
                'aparcada': 0,
                'marca': 0,
                'n': 0,
                'bien': 0,
              },
            },
          },
        });
        final clock = SettableClock(t1 + 5 * _dayMs);
        final s = _store(stored: stored, clock: clock);

        final rec = s.answer('casa', Skill.ear, ok: true, ms: 500);
        expect(rec.gap, closeTo(17.5, 1e-9));
        expect(rec.due, closeTo(clock.now + 17.5 * _dayMs, 1e-6));
      },
    );

    test('early right answer at fraction 0.2 scales gap 10.0 to 13.0', () {
      final t1 = _t0;
      final stored = jsonEncode({
        'palabras': {
          'casa': {
            'w': 'casa',
            'primera': t1,
            'oida': 1,
            'ear': {
              'etapa': 3,
              'paso': 2,
              'seguidas': 0,
              'fallos': 0,
              'gap': 10,
              'due': t1 + 10 * _dayMs,
              'aciertos': [t1],
              'ultima': t1,
              'aparcada': 0,
              'marca': 0,
              'n': 2,
              'bien': 2,
            },
            'mouth': {
              'etapa': 0,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 0,
              'due': 0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
          },
        },
      });
      final clock = SettableClock(t1 + 2 * _dayMs);
      final s = _store(stored: stored, clock: clock);

      final rec = s.answer('casa', Skill.ear, ok: true, ms: 400);
      expect(rec.gap, closeTo(13.0, 1e-9));
      expect(rec.due, closeTo(clock.now + 13.0 * _dayMs, 1e-6));
    });

    test('clock skew (t < ultima on another day) clamps fraction to 0 (factor 1.0)', () {
      final t1 = _t0 + 5 * _dayMs;
      final clock = SettableClock(t1);
      final s = _store(clock: clock);
      s.answer(
        'casa',
        Skill.ear,
        ok: true,
        ms: 400,
      ); // gap = 2.5, due = t1 + 2.5d

      // Clock jumps backward 2 days (different day key, t < ultima < due).
      clock.now = t1 - 2 * _dayMs;
      final rec = s.answer('casa', Skill.ear, ok: true, ms: 400);
      expect(rec.gap, closeTo(2.5, 1e-9));
      expect(rec.due, closeTo(clock.now + 2.5 * _dayMs, 1e-6));
    });

    test('at or after due (t >= due) applies full 2.5x gap growth', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);
      final first = s.answer('casa', Skill.ear, ok: true, ms: 400);
      expect(first.gap, 2.5);

      clock.now = first.due.ceil();
      final second = s.answer('casa', Skill.ear, ok: true, ms: 400);
      expect(second.gap, closeTo(6.25, 1e-9));
    });

    test('slow early answer (ms > 2000) keeps gap unchanged', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);
      s.answer(
        'casa',
        Skill.ear,
        ok: true,
        ms: 400,
      ); // gap = 2.5, due = _t0 + 2.5d

      clock.now = _t0 + _dayMs; // early (day 1 of 2.5)
      final slow = s.answer('casa', Skill.ear, ok: true, ms: 2500);
      expect(slow.gap, closeTo(2.5, 1e-9));
      expect(slow.due, closeTo(clock.now + 2.5 * _dayMs, 1e-6));
    });
  });

  group('same-real-day right answer cap & miss recovery', () {
    test('same-day repeated right answers leave record and storage completely untouched', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = _store(kv: kv, clock: clock);

      final first = s.answer('casa', Skill.ear, ok: true, ms: 400);
      final writesAfterFirst = kv.writes;
      final exportAfterFirst = s.export();

      clock.now = _t0 + 3600000; // +1 hour, same UTC day
      final second = s.answer('casa', Skill.ear, ok: true, ms: 300);
      expect(kv.writes, writesAfterFirst);
      expect(s.export(), exportAfterFirst);
      expect(second.gap, first.gap);
      expect(second.due, first.due);
      expect(second.ultima, _t0);
      expect(second.aciertos, [_t0]);
      expect(second.n, 1);
      expect(second.bien, 1);

      // Next day: elapsed is measured from original _t0, not _t0 + 1h.
      clock.now = _t0 + _dayMs; // 1.0 / 2.5 = 0.4 -> factor = 1 + 1.5 * 0.4 = 1.6 -> gap = 4.0
      final nextDay = s.answer('casa', Skill.ear, ok: true, ms: 400);
      expect(nextDay.gap, closeTo(4.0, 1e-9));
      expect(nextDay.n, 2);
      expect(nextDay.bien, 2);
      expect(nextDay.aciertos, [_t0, _t0 + _dayMs]);
    });

    test('same-day miss followed by retry right keeps penalized gap, clears fallos, and moves due out of past', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);
      s.answer('casa', Skill.ear, ok: true, ms: 400); // gap = 2.5
      clock.now = _t0 + 3 * _dayMs;
      s.answer('casa', Skill.ear, ok: true, ms: 400); // gap = 6.25

      // Same day as next review: miss divides gap by 3 -> 6.25 / 3.
      final tMiss = _t0 + 10 * _dayMs;
      clock.now = tMiss;
      final missed = s.answer('casa', Skill.ear, ok: false);
      final penalizedGap = 6.25 / 3;
      expect(missed.gap, closeTo(penalizedGap, 1e-9));
      expect(missed.fallos, 1);
      expect(missed.due, tMiss + _tenMinMs);

      // 10 minutes later it is due.
      clock.now = tMiss + _tenMinMs;
      expect(s.due(Skill.ear), ['casa']);

      // Retry right: gap stays penalized, fallos resets to 0, due moves off past timestamp.
      final recovered = s.answer('casa', Skill.ear, ok: true, ms: 400);
      expect(recovered.gap, closeTo(penalizedGap, 1e-9));
      expect(recovered.fallos, 0);
      expect(recovered.due, closeTo(clock.now + penalizedGap * _dayMs, 1e-6));
      expect(s.due(Skill.ear), isEmpty);
    });

    test('same-day intro miss followed by retry right keeps gap 1 and schedules next morning', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);

      final missed = s.answer('agua', Skill.ear, ok: false, intro: true);
      expect(missed.due, _t0 + _tenMinMs);
      expect(missed.gap, 1);

      clock.now = _t0 + _tenMinMs;
      expect(s.due(Skill.ear), ['agua']);

      final retried = s.answer('agua', Skill.ear, ok: true, intro: true);
      expect(retried.gap, 1);
      expect(retried.fallos, 0);
      expect(retried.due, _utcNextMorning(clock.now));
      expect(s.due(Skill.ear), isEmpty);
    });

    test('story intro miss (answer & storyFinished) followed by early same-day Repaso right advances due and protects repeat', () {
      void verifyRecovery(
        String word,
        SkillRecord Function(PalabrasStore store) triggerIntroMiss,
      ) {
        final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final clock = SettableClock(_t0);
        final s = _store(kv: kv, clock: clock);

        final missed = triggerIntroMiss(s);
        expect(missed.fallos, 0);
        expect(missed.due, _t0 + _tenMinMs);
        expect(missed.n, 1);
        expect(missed.bien, 0);

        final writesBeforeRepaso = kv.writes;
        final repasoTime = _t0 + 2 * 60000;
        clock.now = repasoTime;
        final recovered = s.answer(
          word,
          Skill.ear,
          ok: true,
          ms: 400,
          intro: false,
        );
        expect(recovered.n, 2);
        expect(recovered.bien, 1);
        expect(recovered.ultima, repasoTime);
        expect(recovered.fallos, 0);
        expect(recovered.gap, 1);
        expect(recovered.due, repasoTime + _dayMs);
        expect(kv.writes, writesBeforeRepaso + 1);
        expect(s.due(Skill.ear), isEmpty);

        final writesAfterRepaso = kv.writes;
        clock.now = _t0 + 5 * 60000;
        final repeat = s.answer(
          word,
          Skill.ear,
          ok: true,
          ms: 400,
          intro: false,
        );
        expect(kv.writes, writesAfterRepaso);
        expect(repeat.due, repasoTime + _dayMs);
        expect(repeat.n, 2);
        expect(repeat.bien, 1);
        expect(repeat.ultima, repasoTime);
      }

      verifyRecovery(
        'agua',
        (s) => s.answer('agua', Skill.ear, ok: false, intro: true),
      );
      verifyRecovery('pan', (s) {
        s.storyFinished(
          StoryResult(
            id: 'story_1',
            backAgain: const ['pan'],
            log: [Decision(word: 'pan', ok: false, ms: 400)],
          ),
        );
        return s.word('pan')!.ear;
      });
    });

    test('same-day intro miss followed by early same-day intro: true right returns untouched', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = _store(kv: kv, clock: clock);

      final missed = s.answer('agua', Skill.ear, ok: false, intro: true);
      expect(missed.due, _t0 + _tenMinMs);
      final writesAfterMiss = kv.writes;
      final exportAfterMiss = s.export();

      clock.now = _t0 + 2 * 60000;
      final earlyIntroRight = s.answer(
        'agua',
        Skill.ear,
        ok: true,
        ms: 400,
        intro: true,
      );
      expect(kv.writes, writesAfterMiss);
      expect(s.export(), exportAfterMiss);
      expect(earlyIntroRight.due, _t0 + _tenMinMs);
      expect(earlyIntroRight.n, 1);
      expect(earlyIntroRight.bien, 0);
    });

    test('already-graded-today protection keeps prevDue == 0 and future-day prevDue untouched', () {
      final stored = jsonEncode({
        'palabras': {
          'cero': {
            'w': 'cero',
            'primera': _t0,
            'oida': 1,
            'ear': {
              'etapa': 2,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 1,
              'due': 0,
              'aciertos': [],
              'ultima': _t0,
              'aparcada': 0,
              'marca': 0,
              'n': 1,
              'bien': 1,
            },
            'mouth': {
              'etapa': 0,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 0,
              'due': 0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
          },
        },
      });
      final kvZero = MemoryKeyValueStore(
        stored: stored,
        key: PalabrasStore.storageKey,
      );
      final clockZero = SettableClock(_t0 + 2 * 60000);
      final sZero = _store(kv: kvZero, clock: clockZero);
      final writesZero = kvZero.writes;
      final zeroRes = sZero.answer(
        'cero',
        Skill.ear,
        ok: true,
        ms: 400,
        intro: false,
      );
      expect(kvZero.writes, writesZero);
      expect(zeroRes.due, 0);
      expect(zeroRes.n, 1);

      final kvFuture = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clockFuture = SettableClock(_t0);
      final sFuture = _store(kv: kvFuture, clock: clockFuture);
      final introRight = sFuture.answer(
        'luz',
        Skill.ear,
        ok: true,
        ms: 400,
        intro: true,
      );
      expect(introRight.due, _utcNextMorning(_t0));
      final writesFuture = kvFuture.writes;

      clockFuture.now = _t0 + 2 * 60000;
      final repeatFuture = sFuture.answer(
        'luz',
        Skill.ear,
        ok: true,
        ms: 400,
        intro: false,
      );
      expect(kvFuture.writes, writesFuture);
      expect(repeatFuture.due, _utcNextMorning(_t0));
      expect(repeatFuture.n, 1);
    });

    test(
      'a far-future imported due date stays untouched on same-day practice',
      () {
        final store = _store();
        final first = store.answer('casa', Skill.ear, ok: true);
        final snapshot = jsonDecode(store.export()) as Map;
        final ear = snapshot['palabras']['casa']['ear'] as Map;
        ear['due'] = 1e18;
        store.import(jsonEncode(snapshot));

        final reviewed = store.answer('casa', Skill.ear, ok: true);
        expect(reviewed.n, first.n);
        expect(reviewed.due, 1e18);
      },
    );

    test('a loaded park returns to its short retry and accepts a same-day right answer', () {
      final parkUntil = _t0 + 7 * _dayMs;
      final stored = jsonEncode({
        'palabras': {
          'freno': {
            'w': 'freno',
            'primera': _t0,
            'oida': 1,
            'ear': {
              'etapa': 2,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 1,
              'due': parkUntil,
              'aciertos': [],
              'ultima': _t0,
              'aparcada': parkUntil,
              'marca': 1,
              'n': 1,
              'bien': 0,
            },
            'mouth': {
              'etapa': 0,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 0,
              'due': 0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
          },
        },
      });
      final kv = MemoryKeyValueStore(
        stored: stored,
        key: PalabrasStore.storageKey,
      );
      final clock = SettableClock(_t0 + _tenMinMs - 1);
      final s = _store(kv: kv, clock: clock);
      expect(kv.writes, 0);
      expect(kv.read(PalabrasStore.storageKey), stored);
      expect(s.word('freno')!.ear.due, _t0 + _tenMinMs);
      expect(s.word('freno')!.ear.aparcada, 0);
      expect(s.word('freno')!.ear.marca, 1);
      expect(s.due(Skill.ear), isEmpty);
      clock.now++;
      expect(s.due(Skill.ear), ['freno']);

      final res = s.answer('freno', Skill.ear, ok: true, ms: 400, intro: false);
      expect(kv.writes, 1);
      expect(res.due, clock.now + _dayMs);
      expect(res.aparcada, 0);
      expect(res.marca, 1);
      expect(res.n, 2);
      expect(res.bien, 1);
    });

    test('explicit utcOffset (-5h) scopes dueLaterToday to local calendar day across UTC midnight', () {
      const offset = Duration(hours: -5);

      // 2026-03-02T23:55:00Z == 18:55 local Mar 2 -> due 2026-03-03T00:05:00Z (19:05 local Mar 2).
      final kvSameLocal = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final tMissSame = DateTime.utc(2026, 3, 2, 23, 55).millisecondsSinceEpoch;
      final clockSame = SettableClock(tMissSame);
      final sSame = _store(
        kv: kvSameLocal,
        clock: clockSame,
        utcOffset: offset,
      );
      final missedSame = sSame.answer(
        'ayer',
        Skill.ear,
        ok: false,
        intro: true,
      );
      expect(
        missedSame.due,
        DateTime.utc(2026, 3, 3, 0, 5).millisecondsSinceEpoch,
      );

      final tRepasoSame = DateTime.utc(
        2026,
        3,
        2,
        23,
        57,
      ).millisecondsSinceEpoch;
      clockSame.now = tRepasoSame;
      final recoveredSame = sSame.answer(
        'ayer',
        Skill.ear,
        ok: true,
        ms: 400,
        intro: false,
      );
      expect(recoveredSame.due, tRepasoSame + _dayMs);
      expect(recoveredSame.n, 2);
      expect(recoveredSame.bien, 1);

      // 2026-03-03T04:55:00Z == 23:55 local Mar 2 -> due 2026-03-03T05:05:00Z (00:05 local Mar 3).
      final kvNextLocal = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final tMissNext = DateTime.utc(2026, 3, 3, 4, 55).millisecondsSinceEpoch;
      final clockNext = SettableClock(tMissNext);
      final sNext = _store(
        kv: kvNextLocal,
        clock: clockNext,
        utcOffset: offset,
      );
      final missedNext = sNext.answer('hoy', Skill.ear, ok: false, intro: true);
      final expectedDueNext = DateTime.utc(
        2026,
        3,
        3,
        5,
        5,
      ).millisecondsSinceEpoch;
      expect(missedNext.due, expectedDueNext);
      final writesBeforeNext = kvNextLocal.writes;

      clockNext.now = DateTime.utc(2026, 3, 3, 4, 57).millisecondsSinceEpoch;
      final protectedNext = sNext.answer(
        'hoy',
        Skill.ear,
        ok: true,
        ms: 400,
        intro: false,
      );
      expect(kvNextLocal.writes, writesBeforeNext);
      expect(protectedNext.due, expectedDueNext);
      expect(protectedNext.n, 1);
    });
  });

  test('import clears legacy parks while preserving partial records and independent due dates', () {
    final oldPark = _t0 + 7 * _dayMs;
    final recovery = {'etapa': 2, 'due': oldPark, 'aparcada': oldPark};
    final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
    final s = _store(kv: kv);

    s.import(
      jsonEncode({
        'palabras': {
          'casa': {
            'w': 'casa',
            'ear': {...recovery, 'marca': 1, 'extraSkillField': 'keep'},
            'mouth': {...recovery},
            'read': {...recovery, 'due': _t0 + _dayMs},
            'extraWordField': true,
          },
          'agua': {
            'w': 'agua',
            'ear': {'due': 5, 'aparcada': 5},
            'mouth': {'aparcada': oldPark},
          },
          'pan': {
            'w': 'pan',
            'ear': {'aparcada': 'invalid'},
            'read': false,
          },
        },
      }),
    );

    final casa = _rawWord(s, 'casa');
    expect(casa, {
      'w': 'casa',
      'ear': {
        'etapa': 2,
        'due': _t0 + _tenMinMs,
        'aparcada': 0,
        'marca': 1,
        'extraSkillField': 'keep',
      },
      'mouth': {'etapa': 2, 'due': _t0 + _tenMinMs, 'aparcada': 0},
      'read': {'etapa': 2, 'due': _t0 + _dayMs, 'aparcada': 0},
      'extraWordField': true,
    });
    expect(_rawWord(s, 'agua'), {
      'w': 'agua',
      'ear': {'due': 5, 'aparcada': 0},
      'mouth': {'aparcada': 0},
    });
    expect(_rawWord(s, 'pan'), {
      'w': 'pan',
      'ear': {'aparcada': 'invalid'},
      'read': false,
    });
    expect(kv.writes, 1);
    expect(kv.read(PalabrasStore.storageKey), s.export());
  });

  group('same-day and early misses', () {
    test(
      'early miss and same-day miss apply full gap/3 penalty floored at 1.0',
      () {
        final clock = SettableClock(_t0);
        final s = _store(clock: clock);
        s.answer('casa', Skill.ear, ok: true, ms: 400); // gap = 2.5
        clock.now = _t0 + 3 * _dayMs;
        s.answer(
          'casa',
          Skill.ear,
          ok: true,
          ms: 400,
        ); // gap = 6.25, due = +6.25d

        // Early miss on same day (1 hour later, well before due).
        clock.now = _t0 + 3 * _dayMs + 3600000;
        final m1 = s.answer('casa', Skill.ear, ok: false);
        expect(m1.gap, closeTo(6.25 / 3, 1e-9));
        expect(m1.fallos, 1);
        expect(m1.due, clock.now + _tenMinMs);

        // Second miss 10 min later floors at 1.0.
        clock.now += _tenMinMs;
        final m2 = s.answer('casa', Skill.ear, ok: false);
        expect(m2.gap, 1.0);
        expect(m2.fallos, 2);

        // Third miss flags the word and schedules the same 10-minute retry.
        clock.now += _tenMinMs;
        final m3 = s.answer('casa', Skill.ear, ok: false);
        final retryDue = clock.now + _tenMinMs;
        expect(m3.aparcada, 0);
        expect(m3.due, retryDue);
        expect(m3.gap, 1.0);
        expect(m3.paso, 1);
        expect(m3.seguidas, 0);
        expect(m3.marca, 1);
        expect(m3.fallos, 0);
        expect(m3.etapa, 2);
        expect(m3.aciertos, isEmpty);

        // Town reads this exact-time due list.
        expect(s.due(Skill.ear, at: retryDue - 1), isEmpty);
        expect(s.due(Skill.ear, at: retryDue), ['casa']);
      },
    );
  });

  group('skill isolation (mouth vs ear vs read)', () {
    test('three speaking misses leave ear and read untouched', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);
      s.answer('casa', Skill.ear, ok: true, ms: 400);
      s.answer('casa', Skill.mouth, ok: true, ms: 400);
      clock.now = _t0 + 3 * _dayMs;
      s.answer('casa', Skill.read, ok: true, ms: 400);

      final earBefore = jsonEncode(s.word('casa')!.ear.toJson());
      final readBefore = jsonEncode(s.word('casa')!.read!.toJson());

      for (var i = 0; i < 3; i++) {
        clock.now += _tenMinMs;
        s.answer('casa', Skill.mouth, ok: false);
      }

      final after = s.word('casa')!;
      expect(after.mouth.aparcada, 0);
      expect(after.mouth.due, clock.now + _tenMinMs);
      expect(after.mouth.marca, 1);
      expect(s.due(Skill.mouth, at: clock.now + _tenMinMs - 1), isEmpty);
      expect(s.due(Skill.mouth, at: clock.now + _tenMinMs), ['casa']);
      expect(jsonEncode(after.ear.toJson()), earBefore);
      expect(jsonEncode(after.read!.toJson()), readBefore);
    });
  });

  group('lazy Skill.read support', () {
    test(
      'read is omitted from raw, export, and WordRecord.read until graded',
      () {
        final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final clock = SettableClock(_t0);
        final s = _store(kv: kv, clock: clock);

        s.heard('uno');
        s.answer('dos', Skill.ear, ok: true, ms: 400);
        s.answer('tres', Skill.mouth, ok: true, ms: 400);
        s.markMet('cuatro');
        s.presume(['cinco'], ['s1'], const []);
        s.presumeSpread(['seis'], ['s2'], const [], rng: Mulberry32(1));

        final writesBeforeDue = kv.writes;
        expect(s.due(Skill.read), isEmpty);
        expect(s.due(Skill.read, at: _t0 + 30 * _dayMs), isEmpty);
        expect(kv.writes, writesBeforeDue);

        for (final w in ['uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis']) {
          expect(_rawWord(s, w).containsKey('read'), isFalse);
          expect(s.word(w)!.read, isNull);
        }
        expect(s.export(), isNot(contains('"read"')));
      },
    );

    test('grading Skill.read creates it lazily, scales/caps/misses, persists, and appears in due', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = _store(kv: kv, clock: clock);

      final r1 = s.answer('libro', Skill.read, ok: true, ms: 400);
      expect(r1.gap, 2.5);
      expect(r1.etapa, 3);
      expect(_rawWord(s, 'libro').containsKey('read'), isTrue);
      expect(s.word('libro')!.read, isNotNull);

      // Same-day right answer on Skill.read is capped/untouched.
      final writesBeforeSameDay = kv.writes;
      clock.now = _t0 + 1800000;
      final rSameDay = s.answer('libro', Skill.read, ok: true, ms: 400);
      expect(kv.writes, writesBeforeSameDay);
      expect(rSameDay.gap, 2.5);

      // Early practice next day scales proportionally: elapsed=1d, gap=2.5 -> 4.0.
      clock.now = _t0 + _dayMs;
      final rEarly = s.answer('libro', Skill.read, ok: true, ms: 400);
      expect(rEarly.gap, closeTo(4.0, 1e-9));

      // Due check after gap elapses.
      expect(s.due(Skill.read, at: clock.now + 3 * _dayMs), isEmpty);
      expect(s.due(Skill.read, at: clock.now + 4 * _dayMs), ['libro']);

      // Persistence across restart and export/import.
      final restarted = _store(kv: kv, clock: clock);
      expect(restarted.word('libro')!.read!.gap, closeTo(4.0, 1e-9));
      expect(restarted.due(Skill.read, at: clock.now + 4 * _dayMs), ['libro']);

      final imported = _store(clock: clock);
      imported.import(s.export());
      expect(imported.word('libro')!.read!.gap, closeTo(4.0, 1e-9));

      // Miss on Skill.read applies gap/3 penalty.
      clock.now += 4 * _dayMs;
      final rMiss = restarted.answer('libro', Skill.read, ok: false);
      expect(rMiss.gap, closeTo(4.0 / 3, 1e-9));
      expect(rMiss.fallos, 1);
      expect(rMiss.due, clock.now + _tenMinMs);
    });
  });

  group('markMet, re-check gate, and openForSpeaking', () {
    test('heard does not markMet or trigger recheck', () {
      final s = _store();
      s.heard('hola');
      expect(s.isMet('hola'), isFalse);
      expect(s.needsSessionRecheck('hola'), isFalse);
      expect(_rawWord(s, 'hola').containsKey('met'), isFalse);
      expect(_rawWord(s, 'hola').containsKey('recheck'), isFalse);
    });

    test('markMet sets met & recheck, persists, and is idempotent', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = _store(kv: kv, clock: clock);

      expect(s.isMet('hola'), isFalse);
      expect(s.needsSessionRecheck('hola'), isFalse);

      s.markMet('hola');
      expect(s.isMet('hola'), isTrue);
      expect(s.needsSessionRecheck('hola'), isTrue);
      expect(kv.writes, 1);

      // Idempotent call does not save again.
      s.markMet('hola');
      expect(kv.writes, 1);

      // Persists across restart and export/import.
      final restarted = _store(kv: kv, clock: clock);
      expect(restarted.isMet('hola'), isTrue);
      expect(restarted.needsSessionRecheck('hola'), isTrue);

      final imported = _store(clock: clock);
      imported.import(s.export());
      expect(imported.isMet('hola'), isTrue);
      expect(imported.needsSessionRecheck('hola'), isTrue);

      // Once re-check is cleared, calling markMet again remains idempotent (does not re-flag).
      restarted.answer('hola', Skill.ear, ok: true, ms: 400);
      expect(restarted.needsSessionRecheck('hola'), isFalse);
      final writesAfterClear = kv.writes;
      restarted.markMet('hola');
      expect(restarted.needsSessionRecheck('hola'), isFalse);
      expect(kv.writes, writesAfterClear);
    });

    test('failed ear re-check keeps needsSessionRecheck true; passing clears it and omits recheck from JSON', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = _store(kv: kv, clock: clock);

      s.markMet('mesa');
      expect(s.needsSessionRecheck('mesa'), isTrue);

      // Fail re-check first.
      s.answer('mesa', Skill.ear, ok: false);
      expect(s.isMet('mesa'), isTrue);
      expect(s.needsSessionRecheck('mesa'), isTrue);
      expect(_rawWord(s, 'mesa')['recheck'], isTrue);

      // Pass re-check later in same session (10 minutes later, same day).
      clock.now += _tenMinMs;
      final passed = s.answer('mesa', Skill.ear, ok: true, ms: 400);
      expect(s.isMet('mesa'), isTrue);
      expect(s.needsSessionRecheck('mesa'), isFalse);
      expect(_rawWord(s, 'mesa')['met'], isTrue);
      expect(_rawWord(s, 'mesa').containsKey('recheck'), isFalse);
      expect(s.export(), isNot(contains('"recheck"')));
      expect(passed.gap, 1);
      expect(passed.fallos, 0);
      expect(passed.due, _utcNextMorning(clock.now));
      expect(passed.aciertos, [clock.now]);
    });

    test('only Skill.ear ok clears needsSessionRecheck; Skill.read and Skill.mouth leave it true', () {
      final s = _store();
      s.markMet('sol');
      expect(s.needsSessionRecheck('sol'), isTrue);

      s.answer('sol', Skill.read, ok: true, ms: 400);
      expect(s.needsSessionRecheck('sol'), isTrue);

      s.answer('sol', Skill.mouth, ok: true, ms: 400);
      expect(s.needsSessionRecheck('sol'), isTrue);

      s.answer('sol', Skill.ear, ok: true, ms: 400);
      expect(s.needsSessionRecheck('sol'), isFalse);
    });

    test('openForSpeaking ignores non-finite and null entries in malformed imported aciertos', () {
      final t1 = DateTime.utc(2026, 3, 2, 12).millisecondsSinceEpoch;
      final t2 = DateTime.utc(2026, 3, 3, 12).millisecondsSinceEpoch;
      final stored = jsonEncode({
        'palabras': {
          'rio': {
            'w': 'rio',
            'primera': t1,
            'oida': 1,
            'ear': {
              'etapa': 3,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 2.5,
              'due': t1,
              'aciertos': ['bad', null, t1],
              'ultima': t1,
              'aparcada': 0,
              'marca': 0,
              'n': 1,
              'bien': 1,
            },
            'mouth': {
              'etapa': 0,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 0,
              'due': 0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
          },
          'nube': {
            'w': 'nube',
            'primera': t1,
            'oida': 1,
            'met': true,
            'recheck': true,
            'ear': {
              'etapa': 2,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 1,
              'due': t1,
              'aciertos': ['bad', null],
              'ultima': t1,
              'aparcada': 0,
              'marca': 0,
              'n': 1,
              'bien': 1,
            },
            'mouth': {
              'etapa': 0,
              'paso': 1,
              'seguidas': 0,
              'fallos': 0,
              'gap': 0,
              'due': 0,
              'aciertos': [],
              'ultima': 0,
              'aparcada': 0,
              'marca': 0,
              'n': 0,
              'bien': 0,
            },
          },
        },
      });
      final clock = SettableClock(t2);
      final s = _store(stored: stored, clock: clock);

      expect(s.openForSpeaking('rio'), isFalse);

      // Adding a second distinct finite day opens speaking without throwing.
      // Recheck with malformed trailing aciertos also clears recheck and records t2.
      s.storyFinished(
        StoryResult(
          id: 'repaso',
          backAgain: const ['rio', 'nube'],
          log: [
            Decision(word: 'rio', ok: true, ms: 400),
            Decision(word: 'nube', ok: true, ms: 400),
          ],
        ),
      );
      expect(s.openForSpeaking('rio'), isTrue);
      expect(s.needsSessionRecheck('nube'), isFalse);
      expect((_rawWord(s, 'nube')['ear'] as Map)['aciertos'], [
        'bad',
        null,
        t2,
      ]);
      expect(s.openForSpeaking('nube'), isFalse);
    });

    test('openForSpeaking requires 2 distinct successful ear days, presunta, stageMax, or mouth.n > 0', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);

      expect(s.openForSpeaking('nada'), isFalse);

      s.heard('uno');
      expect(s.openForSpeaking('uno'), isFalse);

      s.markMet('uno');
      expect(s.openForSpeaking('uno'), isFalse);

      // Day 1 ear re-check + repeated same-day ear attempts: still false (1 day).
      s.answer('uno', Skill.ear, ok: true, ms: 400);
      expect(s.openForSpeaking('uno'), isFalse);
      clock.now += 3600000;
      s.answer('uno', Skill.ear, ok: true, ms: 400);
      expect(s.openForSpeaking('uno'), isFalse);

      // Day 2 ear right answer -> 2 distinct days -> open!
      clock.now = _t0 + _dayMs;
      s.answer('uno', Skill.ear, ok: true, ms: 400);
      expect(s.openForSpeaking('uno'), isTrue);

      // Presumed words are open immediately.
      s.presume(['dos'], ['s1'], const []);
      expect(s.openForSpeaking('dos'), isTrue);
      s.presumeSpread(['tres'], ['s2'], const [], rng: Mulberry32(7));
      expect(s.openForSpeaking('tres'), isTrue);

      // Mouth attempt opens immediately.
      s.answer('cuatro', Skill.mouth, ok: false);
      expect(s.openForSpeaking('cuatro'), isTrue);
    });
  });

  group('isFullyLearned & TownProgress extension', () {
    test('isFullyLearned is true only after Skill.mouth ok: true and survives restart', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = _store(kv: kv, clock: clock);

      expect(s.isFullyLearned('sol'), isFalse);
      s.heard('sol');
      expect(s.isFullyLearned('sol'), isFalse);
      s.markMet('sol');
      expect(s.isFullyLearned('sol'), isFalse);

      // Reach ear stage 4 over >14 days.
      s.answer('sol', Skill.ear, ok: true, ms: 400); // clears recheck
      clock.now = _t0 + _dayMs;
      s.answer('sol', Skill.ear, ok: true, ms: 400);
      clock.now = _t0 + 16 * _dayMs;
      final earMax = s.answer('sol', Skill.ear, ok: true, ms: 400);
      expect(earMax.etapa, 4);
      expect(s.isFullyLearned('sol'), isFalse);

      // Read-only does not make fully learned.
      s.answer('sol', Skill.read, ok: true, ms: 400);
      expect(s.isFullyLearned('sol'), isFalse);

      // Presume / presumeSpread do not make fully learned.
      s.presume(['luna'], ['s1'], const []);
      expect(s.isFullyLearned('luna'), isFalse);
      s.presumeSpread(['mar'], ['s2'], const [], rng: Mulberry32(3));
      expect(s.isFullyLearned('mar'), isFalse);

      // Mouth miss alone does not make fully learned.
      s.answer('sol', Skill.mouth, ok: false);
      expect(s.isFullyLearned('sol'), isFalse);

      // Mouth right makes fully learned and persists.
      clock.now += _tenMinMs;
      s.answer('sol', Skill.mouth, ok: true, ms: 400);
      expect(s.isFullyLearned('sol'), isTrue);

      final restarted = _store(kv: kv, clock: clock);
      expect(restarted.isFullyLearned('sol'), isTrue);
    });

    test(
      'all 5 TownProgressStore methods work through ProgressStore extension',
      () {
        final clock = SettableClock(_t0);
        final ProgressStore p = _store(clock: clock);

        expect(p.isMet('flor'), isFalse);
        expect(p.needsSessionRecheck('flor'), isFalse);
        expect(p.isFullyLearned('flor'), isFalse);

        p.markMet('flor');
        expect(p.isMet('flor'), isTrue);
        expect(p.needsSessionRecheck('flor'), isTrue);

        p.answer('flor', Skill.ear, ok: true, ms: 400);
        expect(p.needsSessionRecheck('flor'), isFalse);

        p.answer('flor', Skill.mouth, ok: true, ms: 400);
        expect(p.isFullyLearned('flor'), isTrue);

        p.presumeSpread(
          ['nube'],
          ['s1'],
          const [],
          rng: Mulberry32(99),
          minDays: 14,
          maxDays: 21,
        );
        expect(p.isMet('nube'), isTrue);
        expect(p.needsSessionRecheck('nube'), isFalse);
        expect(p.isFullyLearned('nube'), isFalse);
        expect(p.openForSpeaking('nube'), isTrue);
      },
    );
  });

  group('presumeSpread', () {
    test('spreads 400 words across days 14..21 with zero Day-2 spike and deterministic export', () {
      final words = [for (var i = 0; i < 400; i++) 'w$i'];
      final kvA = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final kvB = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final sA = _store(kv: kvA, clock: SettableClock(_t0));
      final sB = _store(kv: kvB, clock: SettableClock(_t0));

      sA.presumeSpread(
        words,
        ['s1', 's2'],
        [
          {'w': 'w0', 'ok': true},
        ],
        rng: Mulberry32(42),
        cefr: 'A2',
      );
      sB.presumeSpread(
        words,
        ['s1', 's2'],
        [
          {'w': 'w0', 'ok': true},
        ],
        rng: Mulberry32(42),
        cefr: 'A2',
      );

      expect(sA.export(), sB.export());
      expect(sA.cefrLevel, 'A2');
      expect(sA.played('s1'), isTrue);
      expect(sA.played('s2'), isTrue);
      expect(sA.levelResult?['historias'], 2);

      // Zero words due on days 0..13.
      for (var d = 0; d <= 13; d++) {
        expect(sA.due(Skill.ear, at: _t0 + d * _dayMs), isEmpty);
      }

      // All 8 buckets (14..21) populated and roughly uniform (400 / 8 = 50).
      final counts = <int, int>{for (var d = 14; d <= 21; d++) d: 0};
      for (final w in words) {
        final rec = sA.word(w)!;
        final gap = rec.ear.gap.toInt();
        expect(gap, inInclusiveRange(14, 21));
        expect(rec.ear.due, _t0 + gap * _dayMs);
        expect(rec.ear.etapa, 3);
        expect(rec.ear.paso, 2);
        expect(rec.ear.presunta, 1);
        expect(sA.isMet(w), isTrue);
        expect(sA.needsSessionRecheck(w), isFalse);
        expect(sA.openForSpeaking(w), isTrue);
        expect(sA.isFullyLearned(w), isFalse);
        expect(_rawWord(sA, w).containsKey('read'), isFalse);
        counts[gap] = counts[gap]! + 1;
      }
      for (var d = 14; d <= 21; d++) {
        expect(counts[d], inInclusiveRange(25, 80));
      }
      expect(sA.due(Skill.ear, at: _t0 + 21 * _dayMs).length, 400);
    });

    test('preserves existing etapa >= 3 and throws ArgumentError on invalid bounds', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);

      // Reach etapa 4 on 'vieja'.
      s.answer('vieja', Skill.ear, ok: true, ms: 400);
      clock.now = _t0 + 3 * _dayMs;
      s.answer('vieja', Skill.ear, ok: true, ms: 400);
      clock.now = _t0 + 18 * _dayMs;
      final before = s.answer('vieja', Skill.ear, ok: true, ms: 400);
      expect(before.etapa, 4);

      s.presumeSpread(['vieja', 'nueva'], ['s1'], const [], rng: Mulberry32(5));
      expect(s.word('vieja')!.ear.etapa, 4);
      expect(s.word('vieja')!.ear.gap, before.gap);
      expect(s.word('vieja')!.ear.due, before.due);
      expect(s.isMet('vieja'), isTrue);
      expect(s.needsSessionRecheck('vieja'), isFalse);

      expect(
        () => s.presumeSpread(
          ['x'],
          const [],
          const [],
          rng: Mulberry32(1),
          minDays: 0,
          maxDays: 5,
        ),
        throwsArgumentError,
      );
      expect(
        () => s.presumeSpread(
          ['x'],
          const [],
          const [],
          rng: Mulberry32(1),
          minDays: 10,
          maxDays: 9,
        ),
        throwsArgumentError,
      );
    });

    test('early practice on a presumed word scales proportionally', () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock);
      s.presumeSpread(
        ['pronto'],
        const [],
        const [],
        rng: Mulberry32(1),
        minDays: 16,
        maxDays: 16,
      );
      expect(s.word('pronto')!.ear.gap, 16);

      // Day 4 of 16 -> fraction = 0.25 -> factor = 1 + 1.5 * 0.25 = 1.375 -> gap = 22.
      clock.now = _t0 + 4 * _dayMs;
      final updated = s.answer('pronto', Skill.ear, ok: true, ms: 400);
      expect(updated.gap, closeTo(22.0, 1e-9));
      expect(updated.due, closeTo(clock.now + 22.0 * _dayMs, 1e-6));
    });
  });

  group('deterministic UTC day boundary and utcOffset', () {
    test('explicit zero offset schedules the next day at 04:00 UTC regardless of host TZ', () {
      // 2026-03-02T23:30:00Z (18:30 in America/New_York, same UTC day 2026-03-02).
      final lateUtc = DateTime.utc(2026, 3, 2, 23, 30).millisecondsSinceEpoch;
      final s = _store(clock: SettableClock(lateUtc));
      final rec = s.heard('noche');
      expect(rec.ear.due, DateTime.utc(2026, 3, 3, 4).millisecondsSinceEpoch);
    });

    test(
      'explicit utcOffset shifts day key and 04:00 boundary deterministically',
      () {
        // 2026-03-03T02:00:00Z is 2026-03-02T21:00:00 at UTC-5.
        final t = DateTime.utc(2026, 3, 3, 2).millisecondsSinceEpoch;
        const offset = Duration(hours: -5);
        final clock = SettableClock(t);
        final s = _store(clock: clock, utcOffset: offset);

        final h = s.heard('tarde');
        // Next morning at UTC-5 is 2026-03-03T04:00:00-05:00 = 2026-03-03T09:00:00Z.
        expect(h.ear.due, DateTime.utc(2026, 3, 3, 9).millisecondsSinceEpoch);

        // Answer right at 02:00Z (21:00 on Mar 2 at UTC-5), then again at 04:30Z (23:30 on Mar 2 at UTC-5).
        final first = s.answer('luna', Skill.ear, ok: true, ms: 400);
        clock.now = DateTime.utc(2026, 3, 3, 4, 30).millisecondsSinceEpoch;
        final sameLocalDay = s.answer('luna', Skill.ear, ok: true, ms: 400);
        expect(sameLocalDay.n, first.n);
        expect(sameLocalDay.gap, first.gap);

        // 05:30Z is 00:30 on Mar 3 at UTC-5 -> new day!
        clock.now = DateTime.utc(2026, 3, 3, 5, 30).millisecondsSinceEpoch;
        final nextLocalDay = s.answer('luna', Skill.ear, ok: true, ms: 400);
        expect(nextLocalDay.n, 2);
      },
    );

    test('ProgressStores forwards utcOffset to language stores', () {
      final kv = MemoryKeyValueStore();
      final t = DateTime.utc(2026, 3, 3, 2).millisecondsSinceEpoch;
      final stores = ProgressStores(
        kv,
        SettableClock(t),
        utcOffset: const Duration(hours: -5),
      );
      final es = stores.forLanguage(Language.spanish);
      final rec = es.heard('noche');
      expect(rec.ear.due, DateTime.utc(2026, 3, 3, 9).millisecondsSinceEpoch);
      stores.dispose();
    });

    test('00:00..04:00 local window schedules today 04:00 + 24h for UTC and positive utcOffset', () {
      // UTC 02:00:00Z -> next morning is next UTC day 04:00:00Z (2026-03-03T04:00:00Z).
      final utcEarly = DateTime.utc(2026, 3, 2, 2).millisecondsSinceEpoch;
      final utcStore = _store(clock: SettableClock(utcEarly));
      expect(
        utcStore.heard('alba').ear.due,
        DateTime.utc(2026, 3, 3, 4).millisecondsSinceEpoch,
      );

      // Tokyo (UTC+9): 2026-03-02T16:30:00Z == 2026-03-03T01:30:00+09:00.
      const tokyoOffset = Duration(hours: 9);
      final tokyoClock = SettableClock(
        DateTime.utc(2026, 3, 2, 16, 30).millisecondsSinceEpoch,
      );
      final tokyoStore = _store(clock: tokyoClock, utcOffset: tokyoOffset);
      // 2026-03-04T04:00:00+09:00 == 2026-03-03T19:00:00Z.
      expect(
        tokyoStore.heard('sol').ear.due,
        DateTime.utc(2026, 3, 3, 19).millisecondsSinceEpoch,
      );

      // Same-day cap in UTC+9 stays capped through 2026-03-03T14:59:59Z (23:59:59+09:00)
      // and flips at 2026-03-03T15:00:00Z (2026-03-04T00:00:00+09:00).
      final first = tokyoStore.answer('mar', Skill.ear, ok: true, ms: 400);
      tokyoClock.now = DateTime.utc(
        2026,
        3,
        3,
        14,
        59,
        59,
      ).millisecondsSinceEpoch;
      final stillSameDay = tokyoStore.answer(
        'mar',
        Skill.ear,
        ok: true,
        ms: 400,
      );
      expect(stillSameDay.n, first.n);
      expect(stillSameDay.gap, first.gap);

      tokyoClock.now = DateTime.utc(2026, 3, 3, 15).millisecondsSinceEpoch;
      final nextDay = tokyoStore.answer('mar', Skill.ear, ok: true, ms: 400);
      expect(nextDay.n, 2);
    });
  });
}
