import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _dayMs = 86400000;
final _now = DateTime.utc(2026, 3, 7, 12).millisecondsSinceEpoch;

class _ScriptedRng implements Rng {
  _ScriptedRng(this.values);

  final List<double> values;
  int draws = 0;

  @override
  double next() => values[draws++];
}

class _TickingClock extends SettableClock {
  _TickingClock(super.now);

  @override
  int nowMs() => now++;
}

Map<String, dynamic> _snapshot(PalabrasStore store) =>
    jsonDecode(store.export()) as Map<String, dynamic>;

void main() {
  for (final skill in [Skill.read, Skill.mouth]) {
    group('${skill.name} placement', () {
      test('draws once per key in order and persists checks due at the requested dates', () {
        final kv = MemoryKeyValueStore();
        final clock = _TickingClock(_now);
        final store = PalabrasStore(kv, clock);
        final ProgressStore progress = store;
        final rng = _ScriptedRng([0, 0.5, 0.999]);
        final writes = kv.writes;
        clock.now = _now;

        final placed = progress.presumeSkillSpread(
          skill,
          ['nube', 'sol', 'nube', 'luna'],
          rng: rng,
          minDays: 2,
          maxDays: 5,
        );

        expect(placed, ['nube', 'sol', 'luna']);
        expect(() => placed.add('mar'), throwsUnsupportedError);
        expect(rng.draws, 3);
        expect(clock.now, _now + 1);
        expect(kv.writes, writes + 1);
        final reloaded = PalabrasStore(kv, SettableClock(_now));
        expect(reloaded.export(), store.export());
        for (final (key, days) in [('nube', 2), ('sol', 4), ('luna', 5)]) {
          final word = reloaded.word(key)!;
          final record = skill == Skill.read ? word.read! : word.mouth;
          final due = _now + days * _dayMs;
          expect(
            record.toJson(),
            SkillRecord(
              etapa: 3,
              paso: 2,
              presunta: 1,
              gap: days.toDouble(),
              due: due,
            ).toJson(),
          );
          expect(word.ear.isUntouched, isTrue);
          expect(reloaded.due(skill, at: due - 1), isNot(contains(key)));
          expect(reloaded.due(skill, at: due), contains(key));
          expect(progress.isMet(key), isFalse);
          expect(progress.needsSessionRecheck(key), isFalse);
          expect(progress.openForSpeaking(key), isFalse);
        }

        final before = store.export();
        final noOpRng = _ScriptedRng([]);
        for (final words in [placed, const <String>[]]) {
          final skipped = progress.presumeSkillSpread(
            skill,
            words,
            rng: noOpRng,
            minDays: 2,
            maxDays: 5,
          );
          expect(skipped, isEmpty);
          expect(() => skipped.add('mar'), throwsUnsupportedError);
        }
        expect(noOpRng.draws, 0);
        expect(store.export(), before);
        expect(kv.writes, writes + 1);
      });

      test(
        'skips target evidence and schedules and keeps unrelated saved state',
        () {
          final otherSkill = skill == Skill.read ? Skill.mouth : Skill.read;
          final target = skill.name;
          final kv = MemoryKeyValueStore(
            key: PalabrasStore.storageKey,
            stored: jsonEncode({
              'palabras': {
                'due': {
                  'w': 'due',
                  target: {'due': _now},
                },
                'evidence': {
                  'w': 'evidence',
                  target: {'n': 1},
                },
                'partial': {
                  'w': 'partial',
                  'primera': _now - _dayMs,
                  'met': true,
                  'recheck': true,
                  'agregada': 1,
                  'earAgregada': 1,
                  'unknownWordField': ['kept'],
                  'ear': {'etapa': 2, 'n': 2, 'due': _now},
                  otherSkill.name: {'bien': 1, 'unknownOtherSkillField': true},
                  target: {'aciertos': null, 'unknownTargetField': true},
                },
              },
              'dias': {'2026-03-06': 2},
              'cuentos': {
                'story': {'n': 1},
              },
              'nivel': {
                'cefr': 'A2',
                'log': ['kept'],
              },
              'oidos': {'story': 2},
              'minutos': 45,
            }),
          );
          final clock = SettableClock(_now);
          final store = PalabrasStore(kv, clock);
          final ProgressStore progress = store;
          final expected = _snapshot(store);
          final writes = kv.writes;
          final rng = _ScriptedRng([0.8]);

          expect(
            progress.presumeSkillSpread(
              skill,
              ['due', 'partial', 'evidence'],
              rng: rng,
              minDays: 3,
              maxDays: 3,
            ),
            ['partial'],
          );
          expect(rng.draws, 1);
          expect(kv.writes, writes + 1);
          final due = _now + 3 * _dayMs;
          expected['palabras']['partial'][target] = {
            ...SkillRecord(
              etapa: 3,
              paso: 2,
              presunta: 1,
              gap: 3,
              due: due,
            ).toJson(),
            'unknownTargetField': true,
          };
          expect(_snapshot(store), expected);
          expect(progress.isMet('partial'), isTrue);
          expect(progress.needsSessionRecheck('partial'), isTrue);

          clock.now = due;
          final correct = progress.answer('partial', skill, ok: true, ms: 400);
          expect(correct.n, 1);
          expect(correct.bien, 1);
          expect(correct.aciertos, [due]);
          expect(progress.needsSessionRecheck('partial'), isTrue);
        },
      );
    });
  }

  test('invalid skill and day ranges leave the store untouched', () {
    final kv = MemoryKeyValueStore();
    final store = PalabrasStore(kv, SettableClock(_now));
    final ProgressStore progress = store;
    final before = store.export();
    final writes = kv.writes;
    final rng = _ScriptedRng([]);
    for (final (skill, min, max) in [
      (Skill.ear, 1, 3),
      (Skill.read, 0, 3),
      (Skill.mouth, 3, 2),
    ]) {
      expect(
        () => progress.presumeSkillSpread(
          skill,
          ['sol'],
          rng: rng,
          minDays: min,
          maxDays: max,
        ),
        throwsArgumentError,
      );
    }
    expect(store.export(), before);
    expect(kv.writes, writes);
    expect(rng.draws, 0);
  });

  test('spoken mastery requires a successful graded spoken answer', () {
    final kv = MemoryKeyValueStore();
    final clock = SettableClock(_now);
    final ProgressStore progress = PalabrasStore(kv, clock);
    progress.presumeSkillSpread(
      Skill.mouth,
      ['mar'],
      rng: _ScriptedRng([0]),
      minDays: 1,
      maxDays: 1,
    );
    expect(progress.isFullyLearned('mar'), isFalse);

    clock.now += _dayMs;
    final miss = progress.answer('mar', Skill.mouth, ok: false);
    expect(miss.n, 1);
    expect(miss.bien, 0);
    expect(progress.isFullyLearned('mar'), isFalse);

    clock.now += 10 * 60000;
    final correct = progress.answer('mar', Skill.mouth, ok: true, ms: 400);
    expect(correct.n, 2);
    expect(correct.bien, 1);
    expect(progress.isFullyLearned('mar'), isTrue);
    expect(PalabrasStore(kv, clock).isFullyLearned('mar'), isTrue);
  });
}
