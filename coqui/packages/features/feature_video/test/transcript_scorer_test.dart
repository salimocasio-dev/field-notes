import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/transcript_scorer.dart';
import 'package:flutter_test/flutter_test.dart';

TranscriptScorer _scorer(Iterable<String> known) =>
    TranscriptScorer(normalize: Language.spanish.normalize, knownWords: known);

void main() {
  test('empty transcript: no tokens, 0 per cent', () {
    final s = _scorer(['hola']).score('  \n ');
    expect(s.totalTokens, 0);
    expect(s.knownPercent, 0);
    expect(s.iPlusOneSentences, 0);
    expect(s.inSweetSpot, isFalse);
  });

  test('nothing known is 0 per cent', () {
    final s = _scorer([]).score('hola amigo');
    expect(s.totalTokens, 2);
    expect(s.knownPercent, 0);
  });

  test('half known is 50 per cent', () {
    final s = _scorer(['hola', 'casa']).score('hola casa perro gato');
    expect(s.knownPercent, 50);
    expect(s.knownTokens, 2);
  });

  test('all known is 100 per cent, outside the sweet spot', () {
    final s = _scorer(['hola', 'amigo']).score('Hola, amigo. Hola amigo!');
    expect(s.knownPercent, 100);
    expect(s.inSweetSpot, isFalse);
  });

  test('one unknown in 40 is 97.5 per cent, in the sweet spot', () {
    final words = [for (var i = 0; i < 39; i++) 'palabra${'x' * i}'];
    final s = _scorer(words).score('${words.join(' ')} desconocida');
    expect(s.totalTokens, 40);
    expect(s.knownPercent, 97.5);
    expect(s.inSweetSpot, isTrue);
    expect(s.iPlusOneSentences, 1);
  });

  test('94 per cent is below the sweet spot, 99 above', () {
    final low = _scorer(['a']).score('${'a ' * 94}b b b b b b');
    expect(low.knownPercent, 94);
    expect(low.inSweetSpot, isFalse);
    final high = _scorer(['a']).score('${'a ' * 99}b');
    expect(high.knownPercent, 99);
    expect(high.inSweetSpot, isFalse);
  });

  test('punctuation and accents go through the real normalizer', () {
    final s = _scorer(['Está', 'ÁNGEL']).score('¿Esta angel? ¡ESTÁ, Ángel!…');
    expect(s.totalTokens, 4);
    expect(s.knownPercent, 100);
  });

  test('known words are trimmed and normalized like the transcript', () {
    final s = _scorer(['  Canción ']).score('cancion');
    expect(s.knownPercent, 100);
  });

  test('i+1 sentences have exactly one unknown word', () {
    final s = _scorer(['yo', 'tengo', 'un']).score(
      'Yo tengo un perro. Yo tengo un gato grande.\nYo tengo un\n¿Tengo?',
    );
    // perro: 1 unknown (i+1); gato grande: 2; "yo tengo un": 0; "tengo": 0.
    expect(s.iPlusOneSentences, 1);
    expect(s.totalTokens, 4 + 5 + 3 + 1);
  });

  test('learning words are not known, and are not new for i+1', () {
    final s = TranscriptScorer(
      normalize: Language.spanish.normalize,
      knownWords: ['yo'],
      seenWords: ['tengo', 'un'],
    ).score('Yo tengo un perro. Yo tengo un gato grande.');
    expect(s.knownTokens, 2, reason: 'only yo is known');
    expect(s.iPlusOneSentences, 1, reason: 'perro is the one new word');
  });
}
