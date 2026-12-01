import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/src/transcript_scorer.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

WordLookup _lookup(FakeProgressStore p, {Map<String, String>? meanings}) =>
    WordLookup(
      normalize: Language.spanish.normalize,
      records: p.words,
      meanings: meanings ?? const {},
    );

void main() {
  late FakeProgressStore progress;

  setUp(() => progress = FakeProgressStore(clock: FakeClock()));

  test('status: known after a right answer, learning when only heard, else unknown', () {
    progress.answer('casa', Skill.ear, ok: true);
    progress.heard('perro');
    progress.answer('gato', Skill.mouth, ok: false);
    final l = _lookup(progress);
    expect(l.statusOf('casa'), WordStatus.known);
    expect(l.statusOf('perro'), WordStatus.learning);
    expect(l.statusOf('gato'), WordStatus.learning);
    expect(l.statusOf('pájaro'), WordStatus.unknown);
  });

  test('written forms match: case, accents on the record, punctuation', () {
    progress.answer('pájaro', Skill.ear, ok: true);
    final l = _lookup(progress);
    expect(l.statusOf('¡Pájaro!'), WordStatus.known);
    expect(l.statusOf('PAJARO,'), WordStatus.known);
  });

  test('unknown is the same set the comprehension score treats as unknown', () {
    progress.heard('casa');
    progress.answer('puerta', Skill.ear, ok: true);
    final l = _lookup(progress);
    final scorer = TranscriptScorer(
      normalize: Language.spanish.normalize,
      knownWords: [for (final r in progress.words) r.w],
    );
    const line = 'La casa y la puerta y el sol';
    final unknown = l
        .wordsOf(line)
        .where((w) => l.statusOf(w) == WordStatus.unknown);
    final s = scorer.score(line);
    expect(unknown.length, s.totalTokens - s.knownTokens);
  });

  test('meaning comes from the course data, trimmed; none when absent', () {
    progress.heard('casa');
    final l = _lookup(progress, meanings: {'Casa': ' house ', 'sol': ''});
    expect(l.infoFor('casa').meaning, 'house');
    expect(l.infoFor('sol').meaning, isNull);
    expect(l.infoFor('luna').meaning, isNull);
    expect(l.infoFor('luna').status, WordStatus.unknown);
  });

  test('meanings are read from a course that keeps Repaso data', () {
    final course = FakeCourseCatalog(
      repaso: RepasoData(
        sentences: [],
        words: [
          RepasoWord(
            word: 'casa',
            place: 'frente',
            scoring: RepasoScoring.none,
            meaning: 'house',
          ),
        ],
      ),
    );
    final l = WordLookup.fromServices(progress, course);
    expect(l.infoFor('Casa.').meaning, 'house');
    expect(l.infoFor('Casa.').status, WordStatus.unknown);
  });

  test('i+1: exactly one unknown word', () {
    progress
      ..answer('la', Skill.ear, ok: true)
      ..answer('casa', Skill.ear, ok: true)
      ..answer('es', Skill.ear, ok: true);
    final l = _lookup(progress);
    expect(l.isIPlusOne('La casa es grande.'), isTrue);
    expect(l.isIPlusOne('La casa es.'), isFalse, reason: 'none unknown');
    expect(
      l.isIPlusOne('La casa es muy grande.'),
      isFalse,
      reason: 'two unknown',
    );
    expect(l.isIPlusOne('¿ ... !'), isFalse, reason: 'no words');
  });

  test('a learning word is not unknown for i+1', () {
    progress
      ..heard('casa')
      ..heard('es');
    final l = _lookup(progress);
    expect(l.isIPlusOne('Casa es grande'), isTrue);
  });
}
