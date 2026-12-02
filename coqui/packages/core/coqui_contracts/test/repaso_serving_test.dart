// The one rule for which words Repaso can serve (the readers' fixes, item N): the session's plan, the Palabras tab's "N words
// today" and the map's Today card all ask it.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

RepasoSentence _s(
  String clip,
  String story,
  String text, {
  bool hear = true,
  List<String> forbidden = const [],
}) => RepasoSentence(
  clip: clip,
  story: story,
  text: text,
  tokens: repasoTokens(text),
  forbidden: forbidden,
  forHearing: hear,
  forBuilding: false,
);

RepasoWord _w(
  String w, {
  RepasoScoring scoring = RepasoScoring.cual,
  String? solo,
  String? meaning,
  List<String> apart = const [],
  List<String> meaningApart = const [],
  List<int> sentences = const [],
  List<RepasoPairLine> cual = const [],
}) => RepasoWord(
  word: w,
  place: 'casa',
  scoring: scoring,
  solo: solo,
  meaning: meaning,
  apart: apart,
  meaningApart: meaningApart,
  sentences: sentences,
  pairLines: cual,
);

ReviewPair _pair(String w) => ReviewPair.fromJson({
  'w': w,
  'say': 'x',
  'si': {
    'cam': [0, 0],
  },
  'no': {
    'cam': [0, 0],
  },
}, scene: 'casa');

/// A progress store that answers only what the rule asks: the words met, the stories finished.
class _Progress implements ProgressStore {
  _Progress({
    this.met = const [],
    this.stories = const {},
    this.raw0 = const {},
  });
  final List<String> met;
  final Map<String, StoryRecord> stories;
  final Map<String, dynamic> raw0;

  @override
  Map<String, dynamic> get raw => raw0;

  @override
  WordRecord? word(String w) =>
      met.contains(w) ? WordRecord(w: w, primera: 1) : null;

  @override
  StoryRecord? story(String id) => stories[id];

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class _Course implements CourseCatalog, RepasoCatalog {
  _Course(this.repaso, this.pairs);
  @override
  final RepasoData? repaso;
  @override
  final List<ReviewPair> pairs;

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

StoryRecord _played() => StoryRecord(n: 1, primera: 1);

void main() {
  // puerta: a pair of pictures and its own sentence; mesa: no pair, one ¿Qué oyes? sentence of story s1; sol and luna:
  // two met words that are in no sentence of it (the two wrong tiles); sin: nothing a game can use
  final data = RepasoData(
    sentences: [
      _s('a', 's1', 'Abuela pone la mesa.', forbidden: ['mesa']),
      _s('b', 's2', 'Mira la puerta.', forbidden: ['puerta']),
    ],
    words: [
      _w(
        'puerta',
        sentences: [1],
        cual: [RepasoPairLine(clip: 'p', text: 'Esta es la puerta.')],
      ),
      _w('mesa', sentences: [0]),
      _w('sol'),
      _w('luna'),
      _w('sin'),
    ],
  );
  ProgressStore learner({
    List<String> met = const ['puerta', 'mesa', 'sol', 'luna', 'sin'],
    Map<String, StoryRecord>? stories,
  }) => _Progress(met: met, stories: stories ?? {'s1': _played()});
  RepasoServing serving(
    ProgressStore p, {
    List<String> pairs = const ['puerta'],
  }) => RepasoServing(
    data: data,
    progress: p,
    pairs: [for (final w in pairs) _pair(w)],
  );

  test('a word with a picture pair is served by the pair\'s own sentence, whatever stories he has finished', () {
    final s = serving(learner(stories: {}));
    expect(s.canServe('puerta'), isTrue);
    expect(s.cualLines(data.word('puerta')!).single.clip, 'p');
  });

  test('a word with no pair is served by ¿Qué oyes? only from a finished story, with two fair wrong tiles', () {
    // s1 is finished, sol and luna are met and are in no word of the sentence
    expect(serving(learner()).canServe('mesa'), isTrue);
    // the story is not finished
    expect(serving(learner(stories: {})).canServe('mesa'), isFalse);
    // fewer than two wrong tiles: only sol is left to be met
    expect(serving(learner(met: ['mesa', 'sol'])).canServe('mesa'), isFalse);
    // a word with nothing for any game, and a word the data does not know
    expect(serving(learner()).canServe('sin'), isFalse);
    expect(serving(learner()).canServe('nada'), isFalse);
  });

  test('the wrong tiles are met words that are in no word of the sentence', () {
    final s = serving(learner());
    final tiles = s.wrongTileChoices(data.word('mesa')!, data.sentences[0]);
    expect([for (final t in tiles) t.word], ['puerta', 'sol', 'luna', 'sin']);
    // a word that is in the sentence is no tile
    final withSol = RepasoData(
      sentences: [
        _s('a', 's1', 'El sol sale.', forbidden: ['sol']),
      ],
      words: [
        _w('mesa', sentences: [0]),
        _w('sol'),
        _w('luna'),
      ],
    );
    final t = RepasoServing(
      data: withSol,
      progress: learner(),
      pairs: const [],
    ).wrongTileChoices(withSol.word('mesa')!, withSol.sentences[0]);
    expect([for (final x in t) x.word], ['luna']);
  });

  test('a story finished: played to its end, not only presumed by the level check; a picture story heard to its end', () {
    expect(repasoStoryFinished(learner(), 's1'), isTrue);
    expect(repasoStoryFinished(learner(), 'nope'), isFalse);
    final presumed = _Progress(
      stories: {'s1': StoryRecord(n: 1, primera: 1, presunto: 1)},
    );
    expect(repasoStoryFinished(presumed, 's1'), isFalse);
    final replayed = _Progress(
      stories: {'s1': StoryRecord(n: 2, primera: 1, presunto: 1)},
    );
    expect(repasoStoryFinished(replayed, 's1'), isTrue);
    final heard = _Progress(
      raw0: {
        'oidos': {'s9': 1},
      },
    );
    expect(repasoStoryFinished(heard, 's9'), isTrue);
  });

  test('a course that has not read the file gives no rule: the caller keeps today\'s (a word with a pair)', () {
    final p = learner();
    final s = repasoServing(_Course(data, [_pair('puerta')]), p);
    expect(s, isNotNull);
    expect(s!.language, Language.spanish);
    expect(repasoServing(_Course(null, [_pair('puerta')]), p), isNull);
    expect(repasoServing(_CourseOnly([_pair('puerta')]), p), isNull);
  });

  group('language-aware repasoTokens and RepasoServing', () {
    final arabic = Language(
      code: 'ar',
      englishName: 'Arabic',
      nativeName: 'العربية',
      recognitionLocale: 'ar-SA',
      direction: LanguageDirection.rtl,
      script: 'Arab',
      partnerName: 'Nadia',
      callAgentId: 'agent_arabic_test',
      micWords: const {
        'ready': 'تحدث',
        'listening': 'أستمع',
        'thinking': 'لحظة',
        'theySpeak': 'اسمع',
        'right': 'ممتاز',
        'notYet': 'مرة أخرى',
      },
      tabNames: const {
        'library': 'المكتبة',
        'words': 'الكلمات',
        'map': 'الخريطة',
        'speak': 'تحدث',
        'me': 'أنا',
      },
    );

    test(
      'repasoTokens uses Spanish by default and honours explicit language',
      () {
        expect(repasoTokens('¡El café, por favor!'), [
          'el',
          'cafe',
          'por',
          'favor',
        ]);
        expect(repasoTokens('أُرِيدُ قَهْوَةً، مِنْ فَضْلِكَ!'), isEmpty);
        expect(
          repasoTokens('أُرِيدُ قَهْوَةً، مِنْ فَضْلِكَ!', language: arabic),
          ['اريد', 'قهوة', 'من', 'فضلك'],
        );
      },
    );

    test('RepasoServing handles Arabic wrongTileChoices (single and multi-word) and hearSentences', () {
      final arabicSentence = RepasoSentence(
        clip: 'ar1',
        story: 's1',
        text: 'أُرِيدُ قَهْوَةً وَمَاءً.',
        tokens: repasoTokens('أُرِيدُ قَهْوَةً وَمَاءً.', language: arabic),
        forbidden: const ['قهوة'],
        forHearing: true,
        forBuilding: true,
      );
      final arabicData = RepasoData(
        sentences: [arabicSentence],
        words: [
          _w('قهوة', sentences: [0]),
          _w('أريد'), // in sentence (alef + diacritics variant)
          _w('شاي'), // single-word valid distractor
          _w('حليب'), // single-word valid distractor
          _w('صباح الخير'), // multi-word distractor
        ],
      );
      final progress = _Progress(
        met: const ['قهوة', 'أريد', 'شاي', 'حليب', 'صباح الخير'],
        stories: {'s1': _played()},
      );

      final serving = RepasoServing(
        data: arabicData,
        progress: progress,
        pairs: const [],
        language: arabic,
      );

      expect(serving.language, arabic);
      final allWrong = serving.wrongTileChoices(
        arabicData.word('قهوة')!,
        arabicSentence,
      );
      expect([for (final w in allWrong) w.word], ['شاي', 'حليب', 'صباح الخير']);

      final singleWrong = serving.wrongTileChoices(
        arabicData.word('قهوة')!,
        arabicSentence,
        singleWords: true,
      );
      expect([for (final w in singleWrong) w.word], ['شاي', 'حليب']);

      expect(serving.canServe('قهوة'), isTrue);
      expect(serving.hearSentences(arabicData.word('قهوة')!), [arabicSentence]);

      // repasoServing forwards course.language from LanguageCatalog.
      final course = _LanguageRepasoCourse(arabicData, const [], arabic);
      final fromCourse = repasoServing(course, progress)!;
      expect(fromCourse.language, arabic);
      expect(
        [
          for (final w in fromCourse.wrongTileChoices(
            arabicData.word('قهوة')!,
            arabicSentence,
            singleWords: true,
          ))
            w.word,
        ],
        ['شاي', 'حليب'],
      );
    });
  });

  group('¿Qué significa? servability (meaningWrongChoices, canServeMeaning, servable)', () {
    RepasoServing makeServing(
      List<RepasoWord> words, {
      required List<String> met,
      List<RepasoSentence> sentences = const [],
      Map<String, StoryRecord> stories = const {},
      List<String> pairs = const [],
    }) => RepasoServing(
      data: RepasoData(sentences: sentences, words: words),
      progress: _Progress(met: met, stories: stories),
      pairs: [for (final p in pairs) _pair(p)],
    );

    group('meaningWrongChoices', () {
      test('returns met words other than target in data order and excludes unmet words', () {
        final target = _w('color', meaning: 'what color?');
        final first = _w('calor', meaning: 'hot');
        final unmet = _w('frio', meaning: 'cold');
        final third = _w('agua', meaning: 'water');
        final s = makeServing(
          [third, target, unmet, first],
          met: ['first_unlisted', 'color', 'calor', 'agua'],
        );
        expect(
          [for (final w in s.meaningWrongChoices(target)) w.word],
          ['agua', 'calor'],
        );
      });

      test('excludes words with null, empty, or whitespace-only meaning', () {
        final target = _w('calor', meaning: 'hot');
        final s = makeServing(
          [
            target,
            _w('sinNull'),
            _w('sinEmpty', meaning: ''),
            _w('sinSpace', meaning: '   \t '),
            _w('bueno', meaning: 'good'),
          ],
          met: ['calor', 'sinNull', 'sinEmpty', 'sinSpace', 'bueno'],
        );
        expect(
          [for (final w in s.meaningWrongChoices(target)) w.word],
          ['bueno'],
        );
      });

      test('returns empty list when target has null, empty, or whitespace-only meaning', () {
        final wNull = _w('a');
        final wEmpty = _w('b', meaning: '');
        final wSpace = _w('c', meaning: '   ');
        final valid = _w('d', meaning: 'water');
        final s = makeServing(
          [wNull, wEmpty, wSpace, valid],
          met: ['a', 'b', 'c', 'd'],
        );
        expect(s.meaningWrongChoices(wNull), isEmpty);
        expect(s.meaningWrongChoices(wEmpty), isEmpty);
        expect(s.meaningWrongChoices(wSpace), isEmpty);
      });

      test('excludes words with the same trimmed lowercase meaning', () {
        final target = _w('este', meaning: 'this');
        final s = makeServing(
          [target, _w('esta', meaning: '  THIS '), _w('ese', meaning: 'that')],
          met: ['este', 'esta', 'ese'],
        );
        expect(
          [for (final w in s.meaningWrongChoices(target)) w.word],
          ['ese'],
        );
      });

      test('excludes words conflicting via apart or meaningApart in either direction', () {
        final target = _w(
          'calor',
          meaning: 'hot',
          apart: ['frio'],
          meaningApart: ['tibio'],
        );
        final s = makeServing(
          [
            target,
            _w('frio', meaning: 'cold'), // target.apart
            _w('helado', meaning: 'freezing', apart: ['calor']), // m.apart
            _w('tibio', meaning: 'warm'), // target.meaningApart
            _w(
              'fresco',
              meaning: 'cool',
              meaningApart: ['calor'],
            ), // m.meaningApart
            _w('agua', meaning: 'water'),
          ],
          met: ['calor', 'frio', 'helado', 'tibio', 'fresco', 'agua'],
        );
        expect(
          [for (final w in s.meaningWrongChoices(target)) w.word],
          ['agua'],
        );
      });

      test('includes exact-spelling cognates and words with null solo as wrong choices for another target', () {
        final target = _w('agua', meaning: 'water');
        final s = makeServing(
          [
            target,
            _w('no', meaning: 'no'), // exact cognate, null solo
            _w(
              'chocolate',
              solo: 's_choc',
              meaning: 'chocolate',
            ), // exact cognate
            _w('pan', meaning: 'bread'), // null solo
          ],
          met: ['agua', 'no', 'chocolate', 'pan'],
        );
        expect(
          [for (final w in s.meaningWrongChoices(target)) w.word],
          ['no', 'chocolate', 'pan'],
        );
      });
    });

    group('canServeMeaning', () {
      test('returns true when solo and meaning are non-empty, non-cognate, and a mutually fair pair exists', () {
        final target = _w('hace calor', solo: 's_hc', meaning: 'it is hot');
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final s = makeServing(
          [target, c1, c2],
          met: ['hace calor', 'agua', 'pan'],
        );
        expect(s.canServeMeaning(target), isTrue);
      });

      test('returns false when solo is null, empty, or whitespace-only', () {
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final wNull = _w('a', meaning: 'one');
        final wEmpty = _w('b', solo: '', meaning: 'two');
        final wSpace = _w('c', solo: '   ', meaning: 'three');
        final s = makeServing(
          [wNull, wEmpty, wSpace, c1, c2],
          met: ['a', 'b', 'c', 'agua', 'pan'],
        );
        expect(s.canServeMeaning(wNull), isFalse);
        expect(s.canServeMeaning(wEmpty), isFalse);
        expect(s.canServeMeaning(wSpace), isFalse);
      });

      test('returns false when meaning is null, empty, or whitespace-only', () {
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final wNull = _w('a', solo: 'sa');
        final wEmpty = _w('b', solo: 'sb', meaning: '');
        final wSpace = _w('c', solo: 'sc', meaning: '  \n ');
        final s = makeServing(
          [wNull, wEmpty, wSpace, c1, c2],
          met: ['a', 'b', 'c', 'agua', 'pan'],
        );
        expect(s.canServeMeaning(wNull), isFalse);
        expect(s.canServeMeaning(wEmpty), isFalse);
        expect(s.canServeMeaning(wSpace), isFalse);
      });

      test('returns false for exact-spelling cognates including mixed-case and whitespace', () {
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final no = _w('no', solo: 's_no', meaning: 'no');
        final choc = _w('chocolate', solo: 's_choc', meaning: 'chocolate');
        final mixedNo = _w(' No ', solo: 's_no2', meaning: ' no ');
        final s = makeServing(
          [no, choc, mixedNo, c1, c2],
          met: ['no', 'chocolate', ' No ', 'agua', 'pan'],
        );
        expect(s.canServeMeaning(no), isFalse);
        expect(s.canServeMeaning(choc), isFalse);
        expect(s.canServeMeaning(mixedNo), isFalse);
      });

      test('returns false when fewer than 2 met wrong choices exist', () {
        final target = _w('hace calor', solo: 's_hc', meaning: 'it is hot');
        final c1 = _w('agua', meaning: 'water');
        final unmet = _w('pan', meaning: 'bread');
        final sZero = makeServing([target, unmet], met: ['hace calor']);
        final sOne = makeServing(
          [target, c1, unmet],
          met: ['hace calor', 'agua'],
        );
        expect(sZero.canServeMeaning(target), isFalse);
        expect(sOne.canServeMeaning(target), isFalse);
      });

      test('returns false when >= 2 choices exist but no pair is mutually fair, and true once a third forms a pair', () {
        final target = _w('hace calor', solo: 's_hc', meaning: 'it is hot');

        // 1. Identical trimmed lowercase meaning between choices
        final same1 = _w('este', meaning: 'this');
        final same2 = _w('esta', meaning: 'THIS');
        final sSame = makeServing(
          [target, same1, same2],
          met: ['hace calor', 'este', 'esta'],
        );
        expect(sSame.meaningWrongChoices(target).length, 2);
        expect(sSame.canServeMeaning(target), isFalse);

        // 2. Conflict via apart between choices
        final apart1 = _w('sol', meaning: 'sun', apart: ['luna']);
        final apart2 = _w('luna', meaning: 'moon');
        final sApart = makeServing(
          [target, apart1, apart2],
          met: ['hace calor', 'sol', 'luna'],
        );
        expect(sApart.meaningWrongChoices(target).length, 2);
        expect(sApart.canServeMeaning(target), isFalse);

        // 3. Conflict via meaningApart between choices
        final mApart1 = _w('rojo', meaning: 'red');
        final mApart2 = _w('azul', meaning: 'blue', meaningApart: ['rojo']);
        final sMApart = makeServing(
          [target, mApart1, mApart2],
          met: ['hace calor', 'rojo', 'azul'],
        );
        expect(sMApart.meaningWrongChoices(target).length, 2);
        expect(sMApart.canServeMeaning(target), isFalse);

        // Adding a third choice that forms a mutually fair pair with one of them makes it true
        final third = _w('pan', meaning: 'bread');
        expect(
          makeServing(
            [target, same1, same2, third],
            met: ['hace calor', 'este', 'esta', 'pan'],
          ).canServeMeaning(target),
          isTrue,
        );
        expect(
          makeServing(
            [target, apart1, apart2, third],
            met: ['hace calor', 'sol', 'luna', 'pan'],
          ).canServeMeaning(target),
          isTrue,
        );
        expect(
          makeServing(
            [target, mApart1, mApart2, third],
            met: ['hace calor', 'rojo', 'azul', 'pan'],
          ).canServeMeaning(target),
          isTrue,
        );
      });
    });

    group('servable and canServe with ¿Qué significa?', () {
      test('word with no pair and no finished hearing sentence is servable when canServeMeaning is true', () {
        final w = _w('¿de qué color?', solo: 's_dqc', meaning: 'what color?');
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final s = makeServing(
          [w, c1, c2],
          met: ['¿de qué color?', 'agua', 'pan'],
        );
        expect(s.cualLines(w), isEmpty);
        expect(s.hearSentences(w), isEmpty);
        expect(s.canServeMeaning(w), isTrue);
        expect(s.servable(w), isTrue);
        expect(s.canServe(w.word), isTrue);
      });

      test('word with no pair, no finished hearing sentence, and canServeMeaning false is not servable', () {
        final noSolo = _w('frio', meaning: 'cold');
        final cognate = _w('no', solo: 's_no', meaning: 'no');
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final sWithChoices = makeServing(
          [noSolo, cognate, c1, c2],
          met: ['frio', 'no', 'agua', 'pan'],
        );
        for (final w in [noSolo, cognate]) {
          expect(sWithChoices.canServeMeaning(w), isFalse);
          expect(sWithChoices.servable(w), isFalse);
          expect(sWithChoices.canServe(w.word), isFalse);
        }

        final noPair = _w('sol', solo: 's_sol', meaning: 'sun');
        final d1 = _w('este', meaning: 'this');
        final d2 = _w('esta', meaning: 'THIS');
        final sNoPair = makeServing(
          [noPair, d1, d2],
          met: ['sol', 'este', 'esta'],
        );
        expect(sNoPair.canServeMeaning(noPair), isFalse);
        expect(sNoPair.servable(noPair), isFalse);
        expect(sNoPair.canServe(noPair.word), isFalse);
      });

      test('word with picture pair or finished hearing sentence stays servable even when canServeMeaning is false', () {
        final withPair = _w(
          'no',
          solo: 's_no',
          meaning: 'no', // cognate -> canServeMeaning false
          cual: [RepasoPairLine(clip: 'p_no', text: 'No quiero.')],
        );
        final withHear = _w(
          'mesa',
          meaning: 'table', // no solo -> canServeMeaning false
          sentences: [0],
        );
        final c1 = _w('agua', meaning: 'water');
        final c2 = _w('pan', meaning: 'bread');
        final s = makeServing(
          [withPair, withHear, c1, c2],
          met: ['no', 'mesa', 'agua', 'pan'],
          sentences: [
            _s('a', 's1', 'La mesa.', forbidden: ['mesa']),
          ],
          stories: {'s1': _played()},
          pairs: ['no'],
        );
        expect(s.canServeMeaning(withPair), isFalse);
        expect(s.servable(withPair), isTrue);
        expect(s.canServe('no'), isTrue);

        expect(s.canServeMeaning(withHear), isFalse);
        expect(s.servable(withHear), isTrue);
        expect(s.canServe('mesa'), isTrue);
      });
    });
  });
}

class _LanguageRepasoCourse extends _Course implements LanguageCatalog {
  _LanguageRepasoCourse(super.repaso, super.pairs, this.language);

  @override
  final Language language;
}

/// A course that knows nothing of Repaso's data.
class _CourseOnly implements CourseCatalog {
  _CourseOnly(this.pairs);
  @override
  final List<ReviewPair> pairs;

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}
