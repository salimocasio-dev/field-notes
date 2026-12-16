import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _LegacyProgressStore implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LegacyTownEngine implements TownEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRng implements Rng {
  @override
  double next() => 0.5;
}

class _PlacementStore extends _LegacyProgressStore
    implements SkillPlacementProgressStore {
  final calls = <List<Object?>>[];

  @override
  List<String> presumeSkillSpread(
    Skill skill,
    List<String> words, {
    required Rng rng,
    required int minDays,
    required int maxDays,
  }) {
    calls.add([skill, words, rng, minDays, maxDays]);
    return const ['a'];
  }
}

class _OutcomeEngine extends _LegacyTownEngine
    implements LearningOutcomeTownEngine {
  _OutcomeEngine(this.answer);

  final bool answer;
  final calls = <List<Object?>>[];

  @override
  bool recordLearningOutcome({
    required String outcomeId,
    required int occurredAtMs,
    required String wordId,
    required Skill skill,
    required bool ok,
  }) {
    calls.add([outcomeId, occurredAtMs, wordId, skill, ok]);
    return answer;
  }
}

void main() {
  group('SkillPlacementProgress', () {
    test('delegates with every argument unchanged', () {
      final store = _PlacementStore();
      final rng = _FakeRng();
      final words = ['a', 'b'];
      final result = (store as ProgressStore).presumeSkillSpread(
        Skill.mouth,
        words,
        rng: rng,
        minDays: 3,
        maxDays: 9,
      );
      expect(result, ['a']);
      expect(store.calls, hasLength(1));
      final c = store.calls.single;
      expect(c[0], Skill.mouth);
      expect(identical(c[1], words), isTrue);
      expect(identical(c[2], rng), isTrue);
      expect(c[3], 3);
      expect(c[4], 9);
    });

    test('throws UnsupportedError on a legacy store', () {
      expect(
        () => _LegacyProgressStore().presumeSkillSpread(
          Skill.read,
          ['a'],
          rng: _FakeRng(),
          minDays: 1,
          maxDays: 2,
        ),
        throwsUnsupportedError,
      );
    });
  });

  group('TownEngineLearningOutcome', () {
    for (final answer in [true, false]) {
      test('delegates all five arguments and returns $answer', () {
        final engine = _OutcomeEngine(answer);
        final result = (engine as TownEngine).recordLearningOutcome(
          outcomeId: 'o1',
          occurredAtMs: 1234,
          wordId: 'w1',
          skill: Skill.read,
          ok: true,
        );
        expect(result, answer);
        expect(engine.calls, [
          ['o1', 1234, 'w1', Skill.read, true],
        ]);
      });
    }

    test('returns false on a legacy engine', () {
      expect(
        _LegacyTownEngine().recordLearningOutcome(
          outcomeId: 'o1',
          occurredAtMs: 1,
          wordId: 'w',
          skill: Skill.ear,
          ok: true,
        ),
        isFalse,
      );
    });
  });
}
