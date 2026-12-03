import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_library/src/reader_word_keeper.dart';
import 'package:feature_library/src/reading.dart';
import 'package:flutter_test/flutter_test.dart';

class _NonAddedWordsProgress implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('extractReaderSentence', () {
    test('extracts only the single tapped sentence from a multi-sentence paragraph', () {
      const paragraph = ReaderParagraph([
        ReaderSentence(
          id: 's0',
          text: '¿Cómo estás? ¡Muy bien! "Hola." Adiós.',
        ),
      ]);

      final first = extractReaderSentence(paragraph, 1); // 'Cómo'
      expect(first.sentence, '¿Cómo estás?');
      expect(first.opensSentence, isTrue);

      final second = extractReaderSentence(paragraph, 18); // 'bien'
      expect(second.sentence, '¡Muy bien!');
      expect(second.opensSentence, isFalse);

      final third = extractReaderSentence(paragraph, 25); // 'Hola'
      expect(third.sentence, '"Hola."');
      expect(third.opensSentence, isTrue);

      final fourth = extractReaderSentence(paragraph, 32); // 'Adiós'
      expect(fourth.sentence, 'Adiós.');
      expect(fourth.opensSentence, isTrue);
    });

    test('handles multiple ReaderSentences in one paragraph', () {
      const paragraph = ReaderParagraph([
        ReaderSentence(id: 'c1', text: 'Primera oración. Segunda parte.'),
        ReaderSentence(id: 'c2', text: 'Tercera oración.'),
      ]);
      // Offset inside 'Segunda' (17)
      final second = extractReaderSentence(paragraph, 17);
      expect(second.sentence, 'Segunda parte.');
      expect(second.opensSentence, isTrue);

      // Offset inside 'oración' of c2
      final text = paragraph.text;
      final terceraStart = text.indexOf('Tercera');
      final third = extractReaderSentence(paragraph, terceraStart);
      expect(third.sentence, 'Tercera oración.');
      expect(third.opensSentence, isTrue);
    });
  });

  group('ReaderWordKeeper', () {
    test('keeps words with known or typed meaning as AddedWordSource.text without touching minutes', () {
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final course = FakeCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [
            RepasoWord(
              word: 'Casa',
              place: 'frente',
              scoring: RepasoScoring.cual,
              solo: 'solo-casa',
              meaning: 'house',
            ),
            RepasoWord(
              word: 'sol',
              place: 'frente',
              scoring: RepasoScoring.cual,
              meaning: 'sun',
            ),
            RepasoWord(
              word: 'agua',
              place: 'frente',
              scoring: RepasoScoring.cual,
              meaning: 'water',
            ),
          ],
        ),
      );
      final keeper = ReaderWordKeeper(
        progress: progress,
        course: course,
        nowMs: clock.nowMs,
      );

      expect(keeper.canKeep, isTrue);
      expect(keeper.stateOf('Casa'), ReaderKeepState.notKept);
      expect(keeper.needsMeaning('Casa'), isFalse);
      expect(keeper.needsMeaning('montaña'), isTrue);
      expect(keeper.needsMeaning('montaña', meaning: 'mountain'), isFalse);

      // Course word preserves course casing and meaning.
      expect(
        keeper.keep(
          word: 'casa',
          sentence: 'La casa es azul.',
          opensSentence: false,
          sourceTitle: 'Mi libro',
        ),
        isTrue,
      );
      final keptCasa = progress.addedWord('casa');
      expect(keptCasa, isNotNull);
      expect(keptCasa!.word, 'Casa');
      expect(keptCasa.meaning, 'house');
      expect(keptCasa.sentence, 'La casa es azul.');
      expect(keptCasa.source, AddedWordSource.text);
      expect(keptCasa.sourceTitle, 'Mi libro');
      expect(keeper.stateOf('casa'), ReaderKeepState.inRepasoToday);

      // Non-course word at sentence opening lowercases initial capital.
      expect(
        keeper.keep(
          word: 'Montaña',
          sentence: 'Montaña alta.',
          opensSentence: true,
          sourceTitle: 'Mi libro',
        ),
        isFalse,
      );
      expect(
        keeper.keep(
          word: 'Montaña',
          sentence: 'Montaña alta.',
          opensSentence: true,
          sourceTitle: 'Mi libro',
          typedMeaning: 'mountain',
        ),
        isTrue,
      );
      expect(progress.addedWord('montaña')?.word, 'montaña');
      expect(progress.addedWord('montaña')?.meaning, 'mountain');
      expect(progress.minutes, 0);
      expect(progress.streak, 0);
    });

    test(
      'canKeep is false when store does not implement AddedWordsProgressStore',
      () {
        final clock = FakeClock();
        final keeper = ReaderWordKeeper(
          progress: _NonAddedWordsProgress(),
          course: FakeCourseCatalog(),
          nowMs: clock.nowMs,
        );
        expect(keeper.canKeep, isFalse);
        expect(
          keeper.keep(
            word: 'casa',
            meaning: 'house',
            sentence: 'Casa.',
            opensSentence: true,
          ),
          isFalse,
        );
      },
    );
  });
}
