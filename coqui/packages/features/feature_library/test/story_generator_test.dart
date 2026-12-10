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

  test('the 98 percent floor is enforced at token level', () {
    final text = List.filled(98, 'casa').join(' ');
    final vocabulary = ReadingVocabulary([known('casa')]);
    final generator = StoryGenerator([
      (
        title: 'Casa',
        beats: [
          ['$text gato gato.'],
        ],
      ),
    ]);
    final story = generator.generate(
      vocabulary: vocabulary,
      focus: ['gato'],
      due: [],
      previous: {},
      rng: Mulberry32(1),
    );
    expect(story, isNotNull);
    expect(readingCoverage(story!.body, vocabulary).unknown, {'gato': 2});
    expect(
      meetsReadingCoverage(
        readingCoverage('$text gato gato gato.', vocabulary),
      ),
      isFalse,
    );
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
