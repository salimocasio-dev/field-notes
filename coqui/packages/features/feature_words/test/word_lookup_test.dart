// What the add sheet finds for a typed word: the learner's words, the
// course's, or nothing (pure, no widgets).
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_words/src/word_lookup.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Future<Rig> _rig({bool zapato = false}) async {
  final rig = addedRig(zapatoInCourse: zapato);
  await rig.course.load();
  return rig;
}

AddedWord _added(Rig rig, String word, {String? meaning}) => rig.progress
    .addAddedWord(AddedWord(word: word, meaning: meaning, addedAt: rig.now));

void main() {
  group('LookupEmpty', () {
    test('no word in the text: blank, spaces, bare punctuation', () async {
      final rig = await _rig();
      for (final t in ['', '   ', '¿?!', ' . , ']) {
        expect(lookUpWord(rig.services, t), isA<LookupEmpty>(), reason: '"$t"');
      }
    });
  });

  group('LookupUnknown', () {
    test('neither the learner nor the course has it: the typed text, trimmed and collapsed', () async {
      final rig = await _rig();
      final r = lookUpWord(rig.services, '  za   pato ');
      expect(r, isA<LookupUnknown>());
      expect((r as LookupUnknown).word, 'za pato');
    });

    test('a record with only Mouth progress is not the learner\'s word, nor the course\'s: unknown', () async {
      final rig = await _rig();
      rig.word('luna', ear: 0, mouth: 1);
      final r = lookUpWord(rig.services, 'luna');
      expect(r, isA<LookupUnknown>());
    });
  });

  group('LookupKnown', () {
    test('a course word he has not met brings its spelling, meaning, picture and sound', () async {
      final rig = await _rig(zapato: true);
      final r = lookUpWord(rig.services, 'ZAPATO');
      expect(r, isA<LookupKnown>());
      final k = r as LookupKnown;
      expect(k.word, 'zapato');
      expect(k.meaning, 'shoe');
      expect(k.picturePath, 'word_assets/zapato.png');
      expect(k.soloClip, 'solo-zapato');
      expect(k.suggested, isFalse);
    });

    test('no sound when the course has no clip of that id; no meaning when it has none', () async {
      final rig = await _rig(zapato: true);
      rig.course.repaso = RepasoData(
        sentences: [],
        words: [
          RepasoWord(
            word: 'zapato',
            place: 'casa',
            scoring: RepasoScoring.cual,
            solo: 'solo-ghost',
          ),
        ],
      );
      final k = lookUpWord(rig.services, 'zapato') as LookupKnown;
      expect(k.soloClip, isNull);
      expect(k.meaning, isNull);
      expect(k.picturePath, 'word_assets/zapato.png');
    });

    test('with no games data the course is its picture pairs: no meaning, no sound, and dedicated picturePath only when present', () async {
      final course = madeCourse(
        places: [
          place('casa', 1, 'La casa', ['s1']),
        ],
        stories: {
          's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
        },
        pairs: ['casa'],
        wordPictures: const [
          WordPictureEntry(
            word: 'casa',
            place: 'casa',
            picturable: true,
            image: 'word_assets/casa.png',
          ),
        ],
      );
      final rig = Rig(course: course);
      await course.load();
      final k = lookUpWord(rig.services, 'casa') as LookupKnown;
      expect(k.word, 'casa');
      expect(k.meaning, isNull);
      expect(k.soloClip, isNull);
      expect(k.picturePath, 'word_assets/casa.png');
    });

    test(
      'picturable false and invalid img/... paths resolve picturePath to null',
      () async {
        final rig = addedRig(
          zapatoInCourse: true,
          wordPictures: const [
            WordPictureEntry(
              word: 'zapato',
              place: 'casa',
              picturable: false,
              image: 'word_assets/zapato.png',
            ),
            WordPictureEntry(
              word: 'pájaro',
              place: 'casa',
              picturable: true,
              image: 'img/story.png',
            ),
          ],
        );
        await rig.course.load();
        final zapato = lookUpWord(rig.services, 'zapato') as LookupKnown;
        expect(zapato.picturePath, isNull);
        final pajaro = lookUpWord(rig.services, 'pájaro') as LookupKnown;
        expect(pajaro.picturePath, isNull);
        final casa = lookUpWord(rig.services, 'casa') as LookupAlready;
        expect(casa.picturePath, isNull);
      },
    );

    test(
      'a record with only Mouth progress still lets a course word be added',
      () async {
        final rig = await _rig();
        rig.word('pájaro', ear: 0, mouth: 2, mouthN: 2);
        final r = lookUpWord(rig.services, 'pájaro');
        expect(r, isA<LookupKnown>());
        expect((r as LookupKnown).word, 'pájaro');
      },
    );
  });

  group('LookupAlready', () {
    test('a course word he has met: the record\'s spelling, the course meaning, when it comes back', () async {
      final rig = await _rig();
      final a = lookUpWord(rig.services, 'CASA') as LookupAlready;
      expect(a.word, 'casa');
      expect(a.meaning, 'house');
      expect(a.back, WordsWording.comesBackInDays(3));
      expect(a.record?.w, 'casa');
      expect(a.suggested, isFalse);
    });

    test('an added word: its own meaning and the same return line', () async {
      final rig = await _rig();
      _added(rig, 'zapato', meaning: 'shoe');
      final a = lookUpWord(rig.services, 'Zapato') as LookupAlready;
      expect(a.word, 'zapato');
      expect(a.meaning, 'shoe');
      expect(a.back, WordsWording.comesBackToday);
      expect(a.record, isNotNull);
      expect(a.picturePath, isNull);
      expect(a.soloClip, isNull);
    });

    test('any Ear progress counts, Mouth progress alone does not', () {
      final cases = <String, (SkillRecord, int)>{
        'etapa': (SkillRecord(etapa: 1), 0),
        'due': (SkillRecord(due: 5), 0),
        'n': (SkillRecord(n: 1), 0),
        'presunta': (SkillRecord(presunta: 1), 0),
        'oida': (SkillRecord(), 1),
      };
      for (final e in cases.entries) {
        expect(
          hasEarProgress(
            WordRecord(w: 'x', primera: 0, oida: e.value.$2, ear: e.value.$1),
          ),
          isTrue,
          reason: e.key,
        );
      }
      expect(
        hasEarProgress(
          WordRecord(w: 'x', primera: 0, mouth: SkillRecord(etapa: 2, n: 2)),
        ),
        isFalse,
      );
    });

    test('a course word he met that Repaso cannot serve comes back in a story only when an unfinished story brings it', () async {
      final rig = await _rig();
      rig.course.repaso = RepasoData(
        sentences: [
          RepasoSentence(
            clip: 'c-sol',
            story: 's2',
            text: 'El sol.',
            tokens: const ['el', 'sol'],
            forbidden: const ['sol'],
            forHearing: true,
            forBuilding: false,
          ),
        ],
        words: [
          RepasoWord(
            word: 'sol',
            place: 'casa',
            scoring: RepasoScoring.none,
            sentences: const [0],
          ),
          RepasoWord(word: 'luna', place: 'casa', scoring: RepasoScoring.none),
        ],
      );
      rig.word('sol', ear: 2, due: 4);
      rig.word('luna', ear: 2, due: 4);
      final a = lookUpWord(rig.services, 'sol') as LookupAlready;
      expect(a.back, WordsWording.comesBackInStory);
      final b = lookUpWord(rig.services, 'luna') as LookupAlready;
      expect(b.back, '');
    });
  });

  group('suggestions', () {
    test('the same word without accents finds the accented one', () async {
      final rig = await _rig();
      final k = lookUpWord(rig.services, 'pajaro') as LookupKnown;
      expect(k.word, 'pájaro');
      expect(k.suggested, isTrue);
    });

    test('asTyped: the typed spelling only', () async {
      final rig = await _rig();
      final u = lookUpWord(rig.services, 'pajaro', asTyped: true);
      expect(u, isA<LookupUnknown>());
      expect((u as LookupUnknown).word, 'pajaro');
    });

    test('a phrase without its accents and marks finds it', () async {
      final rig = await _rig();
      _added(rig, '¿cómo estás?', meaning: 'how are you?');
      final a = lookUpWord(rig.services, 'como estas') as LookupAlready;
      expect(a.word, '¿cómo estás?');
      expect(a.suggested, isTrue);
    });

    test('a short first word in front: the rest is found', () async {
      final rig = await _rig();
      final a = lookUpWord(rig.services, 'la casa') as LookupAlready;
      expect(a.word, 'casa');
      expect(a.suggested, isTrue);
      final k = lookUpWord(rig.services, 'el pajaro') as LookupKnown;
      expect(k.word, 'pájaro');
      expect(k.suggested, isTrue);
      final withAsTyped = lookUpWord(rig.services, 'la casa', asTyped: true);
      expect(withAsTyped, isA<LookupUnknown>());
      expect((withAsTyped as LookupUnknown).word, 'la casa');
    });

    test('a first word of more than three letters is not set aside', () async {
      final rig = await _rig();
      expect(lookUpWord(rig.services, 'dame casa'), isA<LookupUnknown>());
      expect(lookUpWord(rig.services, 'la'), isA<LookupUnknown>());
    });

    test(
      'the exact word beats a look-alike, and is not a suggestion',
      () async {
        final rig = await _rig();
        _added(rig, 'papá', meaning: 'dad');
        _added(rig, 'papa', meaning: 'potato');
        final a = lookUpWord(rig.services, 'papa') as LookupAlready;
        expect(a.word, 'papa');
        expect(a.suggested, isFalse);
        final b = lookUpWord(rig.services, 'PAPÁ') as LookupAlready;
        expect(b.word, 'papá');
        expect(b.suggested, isFalse);
      },
    );
  });

  test(
    'the Arabic course finds a word he has met and is empty on marks',
    () async {
      final course = FakeCourseCatalog.arabic();
      final rig = Rig(course: course);
      await course.load();
      rig.word('بيت', ear: 2, due: 3);
      final a = lookUpWord(rig.services, 'بيت') as LookupAlready;
      expect(a.word, 'بيت');
      expect(lookUpWord(rig.services, '؟!'), isA<LookupEmpty>());
      expect(lookUpWord(rig.services, 'قطة'), isA<LookupUnknown>());
    },
  );

  group('dictionaryForCourse', () {
    test('returns null when services.dictionary is null', () {
      final rig = addedRig();
      expect(dictionaryForCourse(rig.services), isNull);
    });

    test('returns dictionary when languageCode matches course language', () {
      final dict = FakeWordDictionary(languageCode: 'es');
      final rig = addedRig(dictionary: dict);
      expect(dictionaryForCourse(rig.services), same(dict));
    });

    test('returns null when dictionary language does not match course', () {
      final dict = FakeWordDictionary(languageCode: 'es');
      final rig = Rig(course: FakeCourseCatalog.arabic(), dictionary: dict);
      expect(dictionaryForCourse(rig.services), isNull);
    });
  });

  group('formatDictionaryMeanings', () {
    test(
      'matching headword shows meaning alone across case and edge punctuation',
      () {
        const meanings = [
          DictionaryMeaning(headword: 'casa', meaning: 'house; home'),
        ];
        expect(formatDictionaryMeanings('casa', meanings), 'house; home');
        expect(formatDictionaryMeanings('Casa', meanings), 'house; home');
        expect(formatDictionaryMeanings('¡casa!', meanings), 'house; home');
      },
    );

    test(
      'form with multiple headwords shows headword: meaning joined by /',
      () {
        const meanings = [
          DictionaryMeaning(headword: 'ir', meaning: 'to go'),
          DictionaryMeaning(headword: 'ser', meaning: 'to be'),
        ];
        expect(
          formatDictionaryMeanings('fue', meanings),
          'ir: to go / ser: to be',
        );
      },
    );

    test('mixed same headword and different headword', () {
      const meanings = [
        DictionaryMeaning(headword: 'como', meaning: 'like; as'),
        DictionaryMeaning(headword: 'comer', meaning: 'to eat'),
      ];
      expect(
        formatDictionaryMeanings('como', meanings),
        'like; as / comer: to eat',
      );
    });

    test('accent difference keeps headword label', () {
      const meanings = [
        DictionaryMeaning(headword: 'canción', meaning: 'song'),
      ];
      expect(formatDictionaryMeanings('cancion', meanings), 'canción: song');
    });

    test('empty list or blank meaning entries return null', () {
      expect(formatDictionaryMeanings('casa', const []), isNull);
      expect(
        formatDictionaryMeanings('casa', const [
          DictionaryMeaning(headword: 'casa', meaning: '   '),
        ]),
        isNull,
      );
    });
  });
}
