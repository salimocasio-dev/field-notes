import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/src/learner.dart';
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

  test('known and new are the same sets the hub score uses', () {
    progress.heard('casa');
    progress.answer('puerta', Skill.ear, ok: true);
    progress.answer('sol', Skill.ear, ok: false);
    final l = _lookup(progress);
    final n = Language.spanish.normalize;
    final scorer = TranscriptScorer(
      normalize: n,
      knownWords: knownWordsFrom(progress.words, n),
      seenWords: seenWordsFrom(progress.words, n),
    );
    const line = 'La casa y la puerta y el sol';
    final known = l
        .wordsOf(line)
        .where((w) => l.statusOf(w) == WordStatus.known);
    final s = scorer.score(line);
    expect(s.knownTokens, known.length, reason: 'only puerta is known');
    expect(s.knownTokens, 1);
    // New words: la, y, la, y, el (casa and sol are learning).
    expect(l.isIPlusOne(line), isFalse);
    expect(s.iPlusOneSentences, 0);
    expect(l.isIPlusOne('casa sol luna'), isTrue);
    expect(scorer.score('casa sol luna').iPlusOneSentences, 1);
  });

  test('edge punctuation is trimmed before any language rule sees it', () {
    progress.answer('amigos', Skill.ear, ok: true);
    progress.heard('qué');
    // A rule that keeps punctuation, unlike Spanish's.
    final l = WordLookup(
      normalize: (s) => (s ?? '').toLowerCase(),
      records: progress.words,
    );
    expect(l.statusOf('amigos.'), WordStatus.known);
    expect(l.infoFor('amigos.').status, WordStatus.known);
    expect(l.infoFor('amigos.').word, 'amigos');
    expect(l.statusOf('¿Qué'), WordStatus.learning);
    expect(l.infoFor('¡¿Qué?!').word, 'Qué');
    expect(l.keyOf('¿?'), isEmpty);
    expect(l.isIPlusOne('¿Qué tal, amigos.'), isTrue, reason: 'tal is new');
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
