import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:flutter_test/flutter_test.dart';

WordRecord known(String word) =>
    WordRecord(w: word, primera: 0, ear: SkillRecord(etapa: 4));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('coverage respects accents and recognizes known phrases only within an utterance', () {
    final vocabulary = ReadingVocabulary([known('té'), known('tengo sed')]);
    expect(readingCoverage('Tengo sed. Te doy té.', vocabulary).unknown, {
      'te': 1,
      'doy': 1,
    });
    expect(readingCoverage('Tengo. Sed.', vocabulary).unknown, {
      'tengo': 1,
      'sed': 1,
    });
  });

  test(
    'unique-word counting ignores repetitions of known and unknown words',
    () {
      final repeatedKnown = List.filled(98, 'casa').join(' ');
      final vocabulary = ReadingVocabulary([known('casa')]);

      final twoUnknownTokens = readingCoverage(
        '$repeatedKnown gato gato.',
        vocabulary,
      );
      expect(twoUnknownTokens.known, 1);
      expect(twoUnknownTokens.total, 2);
      expect(twoUnknownTokens.unknown, {'gato': 2});
      expect(meetsReadingCoverage(twoUnknownTokens), isFalse);

      final baseKnown = List.generate(18, (i) => 'pal$i');
      final richVocab = ReadingVocabulary([
        for (final w in baseKnown) known(w),
      ]);
      final bodyPrefix = baseKnown.join(' ');
      for (final repeats in [2, 3, 6]) {
        final target = List.filled(repeats, 'gato').join(' ');
        final coverage = readingCoverage('$bodyPrefix $target.', richVocab);
        expect(coverage.known, 18);
        expect(coverage.total, 19);
        expect(coverage.unknown, {'gato': repeats});
        expect(meetsReadingCoverage(coverage), isTrue);
      }
    },
  );

  test('realistic A1 Spanish short story allows 1 to 3 repeated target words and rejects 4 or single-use', () {
    const baseStory =
        'Hoy mamá está en la casa con papá y mi hermano. '
        'En la casa grande hace calor pero mamá toma agua fría. '
        'Papá abre la puerta de la casa y mira el sol. '
        'Abuela pone un vaso de agua y dos platos en la mesa blanca. '
        'El perro corre en el parque verde y mi hermano corre con él. '
        'Todos comen arroz con pollo y toman jugo bueno.';
    final baseTokens = readingWords(baseStory);
    expect(baseTokens.length, inInclusiveRange(60, 75));
    expect(baseTokens.toSet().length, inInclusiveRange(40, 50));

    final vocabulary = ReadingVocabulary([
      for (final word in baseTokens.toSet()) known(word),
    ]);

    StoryDraft? generateStory(String body, {List<String> focus = const []}) =>
        StoryGenerator([
          (
            title: 'En casa',
            beats: [
              [body],
            ],
          ),
        ]).generate(
          vocabulary: vocabulary,
          focus: focus,
          due: const [],
          previous: const {},
          rng: Mulberry32(1),
        );

    const oneNewTwice =
        '$baseStory Mira el gato en la casa. El gato toma agua.';
    final covOneTwice = readingCoverage(oneNewTwice, vocabulary);
    expect(covOneTwice.unknown, {'gato': 2});
    expect(meetsReadingCoverage(covOneTwice), isTrue);
    expect(generateStory(oneNewTwice, focus: ['gato'])?.body, oneNewTwice);

    const oneNewFourTimes =
        '$baseStory Mira el gato en la casa. El gato toma agua. '
        'El gato mira el sol. El gato corre.';
    final covOneFour = readingCoverage(oneNewFourTimes, vocabulary);
    expect(covOneFour.known, covOneTwice.known);
    expect(covOneFour.total, covOneTwice.total);
    expect(covOneFour.unknown, {'gato': 4});
    expect(meetsReadingCoverage(covOneFour), isTrue);
    expect(
      generateStory(oneNewFourTimes, focus: ['gato'])?.body,
      oneNewFourTimes,
    );

    const twoNew =
        '$baseStory Mira el gato en la casa. El gato toma agua. '
        'Mira la flor blanca. La flor está en la mesa.';
    final covTwo = readingCoverage(twoNew, vocabulary);
    expect(covTwo.unknown, {'gato': 2, 'flor': 2});
    expect(meetsReadingCoverage(covTwo), isTrue);
    expect(generateStory(twoNew)?.body, twoNew);

    const threeNew =
        '$baseStory Mira el gato en la casa. El gato toma agua. '
        'Mira la flor blanca. La flor está en la mesa. '
        'Mi hermano mira el libro. El libro está en la mesa.';
    final covThree = readingCoverage(threeNew, vocabulary);
    expect(covThree.unknown, {'gato': 2, 'flor': 2, 'libro': 2});
    expect(meetsReadingCoverage(covThree), isTrue);
    expect(generateStory(threeNew)?.body, threeNew);

    const fourNew =
        '$threeNew Papá mira el zapato. El zapato está en la puerta.';
    final covFour = readingCoverage(fourNew, vocabulary);
    expect(covFour.unknown, {'gato': 2, 'flor': 2, 'libro': 2, 'zapato': 2});
    expect(meetsReadingCoverage(covFour), isFalse);
    expect(generateStory(fourNew), isNull);

    const oneNewOnce = '$baseStory Mira el gato en la casa.';
    final covOneOnce = readingCoverage(oneNewOnce, vocabulary);
    expect(covOneOnce.unknown, {'gato': 1});
    expect(meetsReadingCoverage(covOneOnce), isTrue);
    expect(generateStory(oneNewOnce), isNull);
  });

  test('short-story 90 percent unique coverage boundaries', () {
    final vocab = ReadingVocabulary([
      for (var i = 0; i < 27; i++) known('k$i'),
    ]);
    String textWith(int knownCount, int unknownCount) => [
      for (var i = 0; i < knownCount; i++) 'k$i',
      for (var i = 0; i < unknownCount; i++) 'u$i',
    ].join(' ');

    final pass9of10 = readingCoverage(textWith(9, 1), vocab);
    expect(pass9of10.known, 9);
    expect(pass9of10.total, 10);
    expect(meetsReadingCoverage(pass9of10), isTrue);

    final fail8of9 = readingCoverage(textWith(8, 1), vocab);
    expect(fail8of9.known, 8);
    expect(fail8of9.total, 9);
    expect(meetsReadingCoverage(fail8of9), isFalse);

    final pass27of30 = readingCoverage(textWith(27, 3), vocab);
    expect(pass27of30.known, 27);
    expect(pass27of30.total, 30);
    expect(meetsReadingCoverage(pass27of30), isTrue);

    final fail26of29 = readingCoverage(textWith(26, 3), vocab);
    expect(fail26of29.known, 26);
    expect(fail26of29.total, 29);
    expect(meetsReadingCoverage(fail26of29), isFalse);
  });

  test('long-text 98 percent floor and 3-new-word generator cap', () {
    final vocab = ReadingVocabulary([
      for (var i = 0; i < 196; i++) known('w$i'),
    ]);

    final fourUnknownBody = [
      for (var i = 0; i < 196; i++) 'w$i',
      'n0',
      'n0',
      'n1',
      'n1',
      'n2',
      'n2',
      'n3',
      'n3',
    ].join(' ');
    final cov98 = readingCoverage(fourUnknownBody, vocab);
    expect(cov98.known, 196);
    expect(cov98.total, 200);
    expect(cov98.unknown.length, 4);
    expect(meetsReadingCoverage(cov98), isTrue);

    final generator = StoryGenerator([
      (
        title: 'Long',
        beats: [
          [fourUnknownBody],
        ],
      ),
    ]);
    expect(
      generator.generate(
        vocabulary: vocab,
        focus: const [],
        due: const [],
        previous: const {},
        rng: Mulberry32(1),
      ),
      isNull,
    );

    final fiveUnknownBody = [
      for (var i = 0; i < 195; i++) 'w$i',
      'n0',
      'n1',
      'n2',
      'n3',
      'n4',
    ].join(' ');
    final cov975 = readingCoverage(fiveUnknownBody, vocab);
    expect(cov975.known, 195);
    expect(cov975.total, 200);
    expect(cov975.unknown.length, 5);
    expect(meetsReadingCoverage(cov975), isFalse);
  });

  test('empty and punctuation-only text yields zero coverage and fails', () {
    final vocab = ReadingVocabulary([known('casa')]);
    for (final sample in ['', '   ', '... ¡?! — ؟']) {
      final cov = readingCoverage(sample, vocab);
      expect(cov.known, 0);
      expect(cov.total, 0);
      expect(cov.unknown, isEmpty);
      expect(meetsReadingCoverage(cov), isFalse);
    }
  });

  test('multi-word known phrase counts as one unique known item and respects utterance boundaries', () {
    final vocab = ReadingVocabulary([known('tengo sed')]);
    final repeated = readingCoverage('Tengo sed. Tengo sed.', vocab);
    expect(repeated.known, 1);
    expect(repeated.total, 1);
    expect(repeated.unknown, isEmpty);
    expect(meetsReadingCoverage(repeated), isTrue);

    final split = readingCoverage('Tengo. Sed.', vocab);
    expect(split.known, 0);
    expect(split.total, 2);
    expect(split.unknown, {'tengo': 1, 'sed': 1});
    expect(meetsReadingCoverage(split), isFalse);
  });

  test('bundled combinations pass with their matching vocabulary and are offered once', () async {
    final generator = await StoryGenerator.load();
    final vocabulary = ReadingVocabulary([
      for (final plot in generator.plots)
        for (final beat in plot.beats)
          for (final option in beat)
            for (final word in readingWords(option)) known(word),
    ]);
    final used = <String>{};
    while (true) {
      final draft = generator.generate(
        vocabulary: vocabulary,
        focus: [],
        due: [],
        previous: used,
        rng: Mulberry32(2),
      );
      if (draft == null) break;
      expect(used.add(draft.body), isTrue);
      expect(
        meetsReadingCoverage(readingCoverage(draft.body, vocabulary)),
        isTrue,
      );
    }
    expect(used, hasLength(40));
  });

  test(
    'generation prioritizes due vocabulary and requires requested words',
    () {
      final vocabulary = ReadingVocabulary([
        known('casa'),
        known('gato'),
        known('perro'),
      ]);
      final generator = StoryGenerator([
        (
          title: 'Cat',
          beats: [
            ['Casa gato.'],
          ],
        ),
        (
          title: 'Dog',
          beats: [
            ['Casa perro.'],
          ],
        ),
      ]);
      StoryDraft? draft(String focus) => generator.generate(
        vocabulary: vocabulary,
        focus: [focus],
        due: ['gato'],
        previous: {},
        rng: Mulberry32(3),
      );
      expect(draft('')?.title, 'Cat');
      expect(draft('perro')?.title, 'Dog');
      expect(draft('libro'), isNull);
    },
  );

  test('canWrite matches generate(focus: []) across empty, eligible, and exhausted states', () async {
    final generator = await StoryGenerator.load();
    final emptyVocab = ReadingVocabulary(const []);
    expect(
      generator.canWrite(
        vocabulary: emptyVocab,
        due: const [],
        previous: const {},
      ),
      isFalse,
    );
    expect(
      generator.generate(
        vocabulary: emptyVocab,
        focus: const [],
        due: const [],
        previous: const {},
        rng: Mulberry32(4),
      ),
      isNull,
    );

    final fullVocab = ReadingVocabulary([
      for (final plot in generator.plots)
        for (final beat in plot.beats)
          for (final option in beat)
            for (final word in readingWords(option)) known(word),
    ]);
    final used = <String>{};
    while (true) {
      final can = generator.canWrite(
        vocabulary: fullVocab,
        due: const ['casa'],
        previous: used,
      );
      final draft = generator.generate(
        vocabulary: fullVocab,
        focus: const [],
        due: const ['casa'],
        previous: used,
        rng: Mulberry32(5),
      );
      expect(can, draft != null);
      if (draft == null) break;
      used.add(draft.body);
    }
    expect(
      generator.canWrite(vocabulary: fullVocab, due: const [], previous: used),
      isFalse,
    );
  });

  test('etapa 0, 1, and 2 (single words and multi-word phrases) stay unknown for A1 beginners', () async {
    final generator = await StoryGenerator.load();
    const phrasesAndWords = [
      'tengo sed',
      'mamá',
      'aquí',
      'hay',
      'agua',
      'toma',
      'no',
      'gracias',
      'quiero',
      'jugo',
      '¿dónde está?',
      'papá',
      'está',
      'allá',
      'sí',
      'de nada',
      '¿y tú?',
      'yo',
      'también',
    ];

    for (final stage in [0, 1, 2]) {
      final vocabulary = ReadingVocabulary([
        for (final w in phrasesAndWords)
          WordRecord(
            w: w,
            primera: 0,
            ear: SkillRecord(etapa: stage),
          ),
      ]);
      expect(vocabulary.unknownCounts(readingWords('Tengo sed mamá')), {
        'tengo': 1,
        'sed': 1,
        'mamá': 1,
      }, reason: 'stage $stage must remain unknown');
      expect(
        generator.canWrite(
          vocabulary: vocabulary,
          due: const [],
          previous: const {},
        ),
        isFalse,
        reason: 'stage $stage must not unlock stories',
      );
      expect(
        generator.generate(
          vocabulary: vocabulary,
          focus: const [],
          due: const [],
          previous: const {},
          rng: Mulberry32(7),
        ),
        isNull,
        reason: 'stage $stage must not generate a story',
      );
    }
  });

  test('Level Check placement (etapa: 3, presunta: 1) on single words and multi-word phrases unlocks Tengo sed', () async {
    final generator = await StoryGenerator.load();
    const placedItems = [
      'tengo sed',
      'mamá',
      'aquí',
      'hay',
      'agua',
      'toma',
      'no',
      'gracias',
      'quiero',
      'jugo',
      '¿dónde está?',
      'papá',
      'está',
      'allá',
      'sí',
      'de nada',
      '¿y tú?',
      'yo',
      'también',
    ];
    final vocabulary = ReadingVocabulary([
      for (final item in placedItems)
        WordRecord(
          w: item,
          primera: 0,
          ear: SkillRecord(etapa: 3, presunta: 1),
        ),
    ]);

    expect(
      vocabulary.unknownCounts(
        readingWords('Tengo sed, mamá. ¿Dónde está papá? De nada. ¿Y tú?'),
      ),
      isEmpty,
    );
    expect(
      generator.canWrite(
        vocabulary: vocabulary,
        due: const [],
        previous: const {},
      ),
      isTrue,
    );
    final draft = generator.generate(
      vocabulary: vocabulary,
      focus: const [],
      due: const [],
      previous: const {},
      rng: Mulberry32(8),
    );
    expect(draft, isNotNull);
    expect(draft!.title, 'Tengo sed');
    expect(
      meetsReadingCoverage(readingCoverage(draft.body, vocabulary)),
      isTrue,
    );
  });
}
