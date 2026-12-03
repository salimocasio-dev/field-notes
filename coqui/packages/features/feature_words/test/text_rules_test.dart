// app.html: occs and vuelve, as pure functions.
import 'package:feature_words/src/text_rules.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('app.html: vuelve (comesBack)', () {
    final now = DateTime(2026, 11, 19, 23, 59, 59, 999).millisecondsSinceEpoch;
    const dayMs = 86400000;

    test('no return date: nothing is said', () {
      expect(comesBack(0, now), '');
      expect(comesBack(double.nan, now), '');
    });

    test('due now or past: "Comes back today"', () {
      expect(comesBack(now, now), WordsWording.comesBackToday);
      expect(comesBack(now - 5 * dayMs, now), WordsWording.comesBackToday);
    });

    test('later on today\'s local date: "Comes back today"', () {
      final noon = DateTime(2026, 11, 19, 12).millisecondsSinceEpoch;
      expect(comesBack(noon + 1, noon), WordsWording.comesBackToday);
      expect(
        comesBack(noon + 10 * 60 * 1000, noon),
        WordsWording.comesBackToday,
      );
    });

    test('on a later local date: a day or less (rounded, at least one): "Comes back tomorrow"', () {
      expect(comesBack(now + 1, now), WordsWording.comesBackTomorrow);
      expect(
        comesBack(now + dayMs ~/ 2 - 1, now),
        WordsWording.comesBackTomorrow,
      );
      expect(comesBack(now + dayMs, now), WordsWording.comesBackTomorrow);
      expect(
        comesBack(now + 1.49 * dayMs, now),
        WordsWording.comesBackTomorrow,
      );
    });

    test(
      '2 to 13 days: "Comes back in N days", Math.round (a half goes up)',
      () {
        expect(
          comesBack(now + 1.5 * dayMs, now),
          WordsWording.comesBackInDays(2),
        );
        expect(
          comesBack(now + 2.4 * dayMs, now),
          WordsWording.comesBackInDays(2),
        );
        expect(
          comesBack(now + 10 * dayMs, now),
          WordsWording.comesBackInDays(10),
        );
        expect(
          comesBack(now + 13 * dayMs, now),
          WordsWording.comesBackInDays(13),
        );
      },
    );

    test(
      '14+ days: "Comes back in N weeks", matching row interval rounding',
      () {
        expect(
          comesBack(now + 14 * dayMs, now),
          WordsWording.comesBackInWeeks(2),
        );
        expect(
          comesBack(now + 20 * dayMs, now),
          WordsWording.comesBackInWeeks(3),
        );
        expect(
          comesBack(now + 21 * dayMs, now),
          WordsWording.comesBackInWeeks(3),
        );
      },
    );

    test('a fraction of a millisecond in the stored date is read as it is', () {
      expect(
        comesBack(now + 3 * dayMs + 0.25, now),
        WordsWording.comesBackInDays(3),
      );
    });
  });

  group('app.html: occs (occurrences)', () {
    List<String> found(String text, List<List<String>> phrases) => [
      for (final o in occurrences(text, phrases)) text.substring(o.a, o.z),
    ];

    test('a word, whatever its case, accents or punctuation', () {
      expect(found('Mira: abuela y ABUELO.', [wordTokens('abuelo')]), [
        'ABUELO',
      ]);
      expect(found('¿Qué está?', [wordTokens('esta')]), ['está']);
    });

    test('a phrase is a run of tokens', () {
      expect(found('Hola, ¿cómo estás? Bien.', [wordTokens('¿cómo estás?')]), [
        'cómo estás',
      ]);
      expect(found('cómo y estás', [wordTokens('cómo estás')]), isEmpty);
    });

    test('every place the word occurs, and nothing inside another word', () {
      expect(found('casa, casas, la casa', [wordTokens('casa')]), [
        'casa',
        'casa',
      ]);
    });

    test('the first phrase of the list that fits wins at a place', () {
      final o = occurrences('la casa grande', [
        wordTokens('casa grande'),
        wordTokens('casa'),
      ]);
      expect([for (final x in o) (x.a, x.z, x.k)], [(3, 14, 0)]);
    });

    test('offsets are UTF-16 offsets of the text', () {
      final o = occurrences('¡Sí! casa', [wordTokens('casa')]);
      expect((o.single.a, o.single.z), (5, 9));
    });
  });

  test('wordTokens: the normalised tokens of a word or phrase', () {
    expect(wordTokens('¿cómo estás?'), ['como', 'estas']);
    expect(wordTokens('Árbol'), ['arbol']);
  });
}
