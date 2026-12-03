import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

RepasoSentence _sentence(
  String clip,
  String story,
  String text, {
  bool hear = true,
  bool build = false,
  List<String> forbidden = const [],
}) => RepasoSentence(
  clip: clip,
  story: story,
  text: text,
  tokens: repasoTokens(text),
  forbidden: forbidden,
  forHearing: hear,
  forBuilding: build,
);

RepasoWord _courseWord(
  String w, {
  RepasoScoring scoring = RepasoScoring.cual,
  String? solo,
  String? meaning,
  List<String> apart = const [],
  List<String> meaningApart = const [],
  List<int> sentences = const [],
  List<RepasoPairLine> cual = const [],
  List<RepasoSay> say = const [],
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
  say: say,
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

/// Minimal legacy [ProgressStore] that does NOT implement
/// [AddedWordsProgressStore].
class _LegacyProgressStore implements ProgressStore {
  final List<String> _extra = ['goal:10'];
  final Map<String, WordRecord> _words = {};
  final Map<String, StoryRecord> _stories = {};

  @override
  List<String> get added => List.unmodifiable(_extra);

  @override
  void add(String wordOrGoal) => _extra.add(wordOrGoal);

  @override
  WordRecord? word(String w) => _words[w];

  @override
  StoryRecord? story(String id) => _stories[id];

  @override
  Iterable<WordRecord> get words => _words.values;

  @override
  Map<String, dynamic> get raw => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('$invocation');
}

/// Realistic in-memory [ProgressStore] implementing [AddedWordsProgressStore]
/// to verify deduplication, scheduling on [Skill.ear], preservation of existing
/// progress, removal, and Words-vs-Repaso due-today count agreement.
class _InMemoryAddedWordsStore
    implements ProgressStore, AddedWordsProgressStore {
  _InMemoryAddedWordsStore({
    required this.nowMs,
    Iterable<WordRecord> initialWords = const [],
    Map<String, StoryRecord> stories = const {},
  }) : _stories = Map.of(stories) {
    for (final record in initialWords) {
      _words[record.w] = record;
    }
  }

  int nowMs;
  final Map<String, WordRecord> _words = {};
  final Map<String, StoryRecord> _stories;
  final List<AddedWord> _addedWords = [];
  final List<String> _extra = [];
  final StreamController<void> _changes = StreamController<void>.broadcast();

  WordRecord? _findWordByKey(String key) {
    for (final record in _words.values) {
      if (addedWordKey(record.w) == key) return record;
    }
    return null;
  }

  @override
  List<AddedWord> get addedWords => List.unmodifiable(_addedWords);

  @override
  AddedWord? addedWord(String word) {
    final key = addedWordKey(word);
    for (final entry in _addedWords) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  @override
  AddedWord addAddedWord(AddedWord entry) {
    final existing = addedWord(entry.word);
    if (existing != null) return existing;

    _addedWords.add(entry);
    final tracked = _findWordByKey(entry.key);
    if (tracked == null) {
      _words[entry.word] = WordRecord(
        w: entry.word,
        primera: nowMs,
        ear: SkillRecord(etapa: 1, paso: 1, due: nowMs),
      );
    }
    _changes.add(null);
    return entry;
  }

  @override
  AddedWord? editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  }) {
    final key = addedWordKey(word);
    final index = _addedWords.indexWhere((e) => e.key == key);
    if (index < 0) return null;
    final updated = _addedWords[index].copyWith(
      meaning: meaning,
      clearMeaning: clearMeaning,
      sentence: sentence,
      clearSentence: clearSentence,
    );
    _addedWords[index] = updated;
    _changes.add(null);
    return updated;
  }

  @override
  bool removeAddedWord(String word) {
    final key = addedWordKey(word);
    final index = _addedWords.indexWhere((e) => e.key == key);
    if (index < 0) return false;
    _addedWords.removeAt(index);
    _changes.add(null);
    return true;
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Map<String, dynamic> get raw => const {};

  @override
  Iterable<WordRecord> get words => _words.values;

  @override
  WordRecord? word(String w) => _words[w] ?? _findWordByKey(addedWordKey(w));

  @override
  StoryRecord? story(String id) => _stories[id];

  @override
  bool played(String id) => (_stories[id]?.n ?? 0) > 0;

  @override
  List<String> due(Skill skill, {int? at}) {
    final t = at ?? nowMs;
    final dueRecords = <WordRecord>[];
    for (final r in _words.values) {
      final s = switch (skill) {
        Skill.ear => r.ear,
        Skill.mouth => r.mouth,
        Skill.read => r.read,
      };
      if (s == null) continue;
      if (s.etapa > 0 && s.aparcada <= t && s.due <= t) {
        dueRecords.add(r);
      }
    }
    dueRecords.sort((a, b) {
      final sa = a.of(skill);
      final sb = b.of(skill);
      return sa.due.compareTo(sb.due);
    });
    return [for (final r in dueRecords) r.w];
  }

  @override
  List<String> get added => List.unmodifiable(_extra);

  @override
  void add(String wordOrGoal) => _extra.add(wordOrGoal);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('$invocation');
}

void main() {
  group('addedWordKey and deduplicateAddedWords', () {
    test(
      'trims, collapses internal whitespace, folds case, and preserves accents',
      () {
        expect(addedWordKey('Zapato'), 'zapato');
        expect(addedWordKey('zapato'), 'zapato');
        expect(addedWordKey('  ZAPATO  '), 'zapato');
        expect(addedWordKey('  hace   \t\n  calor  '), 'hace calor');

        expect(addedWordKey('papa'), 'papa');
        expect(addedWordKey('papá'), 'papá');
        expect(addedWordKey('PAPÁ'), 'papá');
        expect(addedWordKey('papa'), isNot(addedWordKey('papá')));
      },
    );

    test('deduplicateAddedWords keeps first entry per key and returns unmodifiable list', () {
      final first = AddedWord(word: 'Zapato', meaning: 'shoe', addedAt: 100);
      final duplicate = AddedWord(
        word: '  zapato  ',
        meaning: 'boot',
        addedAt: 200,
      );
      final accented = AddedWord(word: 'papá', meaning: 'dad', addedAt: 300);
      final unaccented = AddedWord(
        word: 'papa',
        meaning: 'potato',
        addedAt: 400,
      );

      final result = deduplicateAddedWords([
        first,
        duplicate,
        accented,
        unaccented,
      ]);

      expect(result, [first, accented, unaccented]);
      expect(() => result.add(first), throwsUnsupportedError);
    });
  });

  group('AddedWord model', () {
    test('normalizes fields and validates word and addedAt', () {
      final w = AddedWord(
        word: '  Buenos   días  ',
        meaning: '  good morning  ',
        sentence: '   ',
        source: AddedWordSource.video,
        sourceTitle: '  Episode 1  ',
        addedAt: 0,
      );

      expect(w.word, 'Buenos días');
      expect(w.key, 'buenos días');
      expect(w.meaning, 'good morning');
      expect(w.hasMeaning, isTrue);
      expect(w.sentence, isNull);
      expect(w.hasSentence, isFalse);
      expect(w.source, AddedWordSource.video);
      expect(w.sourceTitle, 'Episode 1');
      expect(w.addedAt, 0);

      final emptyMeaning = AddedWord(
        word: 'sol',
        meaning: '',
        sourceTitle: '\t',
        addedAt: 10,
      );
      expect(emptyMeaning.meaning, isNull);
      expect(emptyMeaning.sourceTitle, isNull);
      expect(emptyMeaning.source, AddedWordSource.typed);

      expect(() => AddedWord(word: '   ', addedAt: 1), throwsArgumentError);
      expect(() => AddedWord(word: 'hola', addedAt: -1), throwsRangeError);
    });

    test(
      'copyWith updates, preserves on null, and clears via flags or empty text',
      () {
        final base = AddedWord(
          word: 'mesa',
          meaning: 'table',
          sentence: 'La mesa.',
          source: AddedWordSource.text,
          sourceTitle: 'Book 1',
          addedAt: 500,
        );

        // Passing null without clear flag keeps existing values.
        expect(base.copyWith(), base);

        // Clear flags take precedence over new values.
        final cleared = base.copyWith(
          meaning: 'desk',
          clearMeaning: true,
          sentence: 'Otra frase.',
          clearSentence: true,
          sourceTitle: 'Book 2',
          clearSourceTitle: true,
        );
        expect(cleared.meaning, isNull);
        expect(cleared.sentence, isNull);
        expect(cleared.sourceTitle, isNull);
        expect(cleared.word, 'mesa');

        // Passing empty/whitespace clears via normalization.
        final whitespaceCleared = base.copyWith(
          meaning: '  ',
          sentence: '',
          sourceTitle: '\n',
        );
        expect(whitespaceCleared.meaning, isNull);
        expect(whitespaceCleared.sentence, isNull);
        expect(whitespaceCleared.sourceTitle, isNull);

        // Updating fields directly.
        final updated = base.copyWith(
          meaning: '  desk ',
          sentence: ' Una mesa grande. ',
          source: AddedWordSource.migrated,
          sourceTitle: ' Legacy ',
          addedAt: 900,
        );
        expect(updated.meaning, 'desk');
        expect(updated.sentence, 'Una mesa grande.');
        expect(updated.source, AddedWordSource.migrated);
        expect(updated.sourceTitle, 'Legacy');
        expect(updated.addedAt, 900);
      },
    );

    test('toJson and fromJson round-trip for every AddedWordSource and omit null fields', () {
      for (final src in AddedWordSource.values) {
        final full = AddedWord(
          word: 'café',
          meaning: 'coffee',
          sentence: 'Quiero café.',
          source: src,
          sourceTitle: 'Title ${src.name}',
          addedAt: 1700000000000,
        );
        final json = full.toJson();
        expect(AddedWord.fromJson(json), full);
        expect(AddedWord.fromJson(json).hashCode, full.hashCode);
      }

      final minimal = AddedWord(word: 'agua', addedAt: 42);
      final minimalJson = minimal.toJson();
      expect(minimalJson, {'word': 'agua', 'source': 'typed', 'addedAt': 42});
      expect(minimalJson.containsKey('meaning'), isFalse);
      expect(minimalJson.containsKey('sentence'), isFalse);
      expect(minimalJson.containsKey('sourceTitle'), isFalse);
      expect(AddedWord.fromJson(minimalJson), minimal);

      // Missing source defaults to typed; whole-number double addedAt works on VM & Chrome.
      expect(
        AddedWord.fromJson({'word': 'pan', 'addedAt': 10.0}),
        AddedWord(word: 'pan', addedAt: 10),
      );
    });

    test('fromJson throws FormatException on invalid inputs', () {
      expect(() => AddedWord.fromJson({'addedAt': 1}), throwsFormatException);
      expect(
        () => AddedWord.fromJson({'word': '', 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': '   ', 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 123, 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'meaning': 5, 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'sentence': true, 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () =>
            AddedWord.fromJson({'word': 'a', 'sourceTitle': [], 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () =>
            AddedWord.fromJson({'word': 'a', 'source': 'bogus', 'addedAt': 1}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'source': 1, 'addedAt': 1}),
        throwsFormatException,
      );
      expect(() => AddedWord.fromJson({'word': 'a'}), throwsFormatException);
      expect(
        () => AddedWord.fromJson({'word': 'a', 'addedAt': -1}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'addedAt': 1.5}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'addedAt': double.nan}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'addedAt': double.infinity}),
        throwsFormatException,
      );
      expect(
        () => AddedWord.fromJson({'word': 'a', 'addedAt': '10'}),
        throwsFormatException,
      );
    });

    test(
      'equality and hashCode compare all 6 fields and toString is informative',
      () {
        final a = AddedWord(
          word: 'sol',
          meaning: 'sun',
          sentence: 'Hace sol.',
          source: AddedWordSource.video,
          sourceTitle: 'Clip',
          addedAt: 100,
        );
        final b = AddedWord(
          word: 'sol',
          meaning: 'sun',
          sentence: 'Hace sol.',
          source: AddedWordSource.video,
          sourceTitle: 'Clip',
          addedAt: 100,
        );
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a.copyWith(addedAt: 101), isNot(a));
        expect(a.copyWith(meaning: 'star'), isNot(a));
        expect(a.copyWith(sentence: 'El sol.'), isNot(a));
        expect(a.copyWith(source: AddedWordSource.typed), isNot(a));
        expect(a.copyWith(sourceTitle: 'Other'), isNot(a));
        expect(a.toString(), contains('sol'));
        expect(a.toString(), contains('video'));
      },
    );
  });

  group('AddedWordsProgressStore & AddedWordsProgress extension', () {
    test('legacy ProgressStore returns safe read defaults, throws UnsupportedError on writes, and preserves added', () {
      final legacy = _LegacyProgressStore();
      expect(legacy.supportsAddedWords, isFalse);
      expect(legacy.addedWords, isEmpty);
      expect(legacy.addedWord('zapato'), isNull);
      expect(legacy.isAddedWord('zapato'), isFalse);
      expect(legacy.added, ['goal:10']);

      expect(
        () => legacy.addAddedWord(AddedWord(word: 'zapato', addedAt: 1)),
        throwsUnsupportedError,
      );
      expect(
        () => legacy.editAddedWord('zapato', meaning: 'shoe'),
        throwsUnsupportedError,
      );
      expect(() => legacy.removeAddedWord('zapato'), throwsUnsupportedError);
      expect(legacy.added, ['goal:10']);
    });

    test('implementing store supports add, list, case-insensitive lookup, edit, remove, and dedup', () {
      final store = _InMemoryAddedWordsStore(nowMs: 1000);
      expect(store.supportsAddedWords, isTrue);

      final first = store.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: 1000),
      );
      expect(store.addedWords, [first]);
      expect(store.addedWord('ZAPATO'), first);
      expect(store.isAddedWord('  Zapato '), isTrue);

      // Adding case/whitespace variants returns existing entry unchanged and creates no duplicate.
      for (final variant in ['Zapato', 'ZAPATO', '  zapato  ']) {
        final dup = store.addAddedWord(
          AddedWord(word: variant, meaning: 'different', addedAt: 2000),
        );
        expect(dup, first);
        expect(store.addedWords, hasLength(1));
      }

      // Edit preserves word & updates meaning/sentence.
      final edited = store.editAddedWord(
        'ZAPATO',
        meaning: 'footwear',
        sentence: 'Mi zapato nuevo.',
      );
      expect(edited?.meaning, 'footwear');
      expect(edited?.sentence, 'Mi zapato nuevo.');
      expect(store.addedWord('zapato'), edited);

      // Remove takes word out of addedWords.
      expect(store.removeAddedWord('Zapato'), isTrue);
      expect(store.removeAddedWord('Zapato'), isFalse);
      expect(store.addedWords, isEmpty);
      expect(store.isAddedWord('zapato'), isFalse);
    });
  });

  group('RepasoServing with added words', () {
    RepasoData buildCourseData() => RepasoData(
      sentences: [
        _sentence(
          'c_puerta',
          's_puerta',
          'Abre la puerta.',
          forbidden: ['puerta'],
        ),
        _sentence(
          'c_mesa',
          's_mesa',
          'La mesa es grande.',
          hear: true,
          build: true,
          forbidden: ['mesa'],
        ),
      ],
      words: [
        _courseWord(
          'puerta',
          solo: 's_puerta',
          meaning: 'door',
          sentences: [0],
          cual: [RepasoPairLine(clip: 'p_puerta', text: 'Esta es la puerta.')],
        ),
        _courseWord(
          'bizcocho',
          scoring: RepasoScoring.none,
          solo: 's_bizcocho',
          meaning: 'sponge cake',
        ),
        _courseWord('agua', solo: 's_agua', meaning: 'water'),
        _courseWord('pan', solo: 's_pan', meaning: 'bread'),
        _courseWord('sin_significado', solo: 's_sin', meaning: null),
        _courseWord(
          'mesa',
          sentences: [1],
          say: [
            RepasoSay(
              clip: 'd_mesa',
              story: 's_mesa',
              text: 'La mesa.',
              forms: const ['la mesa'],
              before: 'b_mesa',
            ),
          ],
        ),
      ],
    );

    test('known course word added (including uppercase) uses course material and sets both flags', () {
      final data = buildCourseData();
      final store = _InMemoryAddedWordsStore(nowMs: 1000);
      store.addAddedWord(
        AddedWord(word: 'Puerta', meaning: 'custom door', addedAt: 1000),
      );

      final serving = RepasoServing(
        data: data,
        progress: store,
        pairs: [_pair('puerta')],
      );

      expect(serving.isCourseWord('Puerta'), isTrue);
      expect(serving.isAddedWord('Puerta'), isTrue);
      expect(serving.courseWord('Puerta')?.word, 'puerta');
      expect(serving.canServe('Puerta'), isTrue);
      expect(serving.gamesFor('Puerta'), contains(RepasoGame.cual));
      expect(serving.canServeGame('Puerta', RepasoGame.cual), isTrue);
    });

    test('known course word without cual (bizcocho) added with 0 met words & 0 finished stories is servable via meaning fallback', () {
      final data = buildCourseData();

      // Non-added bizcocho with 0 met words cannot be served (needs 2 met distractors).
      final withoutAdded = _InMemoryAddedWordsStore(nowMs: 1000);
      final servingWithout = RepasoServing(
        data: data,
        progress: withoutAdded,
        pairs: const [],
      );
      expect(servingWithout.canServe('bizcocho'), isFalse);
      expect(servingWithout.canServeMeaning(data.word('bizcocho')!), isFalse);

      // Adding bizcocho makes it servable via course meaning fallback.
      final withAdded = _InMemoryAddedWordsStore(nowMs: 1000);
      withAdded.addAddedWord(AddedWord(word: 'bizcocho', addedAt: 1000));
      final servingWith = RepasoServing(
        data: data,
        progress: withAdded,
        pairs: const [],
      );
      expect(servingWith.canServeMeaning(data.word('bizcocho')!), isFalse);
      expect(servingWith.servable(data.word('bizcocho')!), isTrue);
      expect(servingWith.canServe('bizcocho'), isTrue);
      expect(servingWith.gamesFor('bizcocho'), [RepasoGame.meaning]);
    });

    test('unknown added word with meaning and optional sentence maps to expected RepasoGames', () {
      final data = buildCourseData();
      final store = _InMemoryAddedWordsStore(nowMs: 1000);
      store.addAddedWord(
        AddedWord(word: 'paraguas', meaning: 'umbrella', addedAt: 1000),
      );
      store.addAddedWord(
        AddedWord(
          word: 'sombrilla',
          meaning: 'parasol',
          sentence: 'Llevo una sombrilla roja.',
          addedAt: 1000,
        ),
      );
      store.addAddedWord(
        AddedWord(
          word: 'lluvia',
          meaning: 'rain',
          sentence: 'Lluvia.',
          addedAt: 1000,
        ),
      );

      final serving = RepasoServing(
        data: data,
        progress: store,
        pairs: const [],
      );

      expect(serving.isCourseWord('paraguas'), isFalse);
      expect(serving.isAddedWord('paraguas'), isTrue);
      expect(serving.canServe('paraguas'), isTrue);
      expect(serving.gamesFor('paraguas'), [
        RepasoGame.meaning,
        RepasoGame.hear,
        RepasoGame.match,
        RepasoGame.say,
      ]);
      expect(serving.canServeGame('paraguas', RepasoGame.cual), isFalse);
      expect(serving.canServeGame('paraguas', RepasoGame.build), isFalse);

      expect(serving.gamesFor('sombrilla'), [
        RepasoGame.meaning,
        RepasoGame.hear,
        RepasoGame.match,
        RepasoGame.say,
        RepasoGame.build,
      ]);

      // Single-word sentence does NOT get build.
      expect(serving.gamesFor('lluvia'), [
        RepasoGame.meaning,
        RepasoGame.hear,
        RepasoGame.match,
        RepasoGame.say,
      ]);
    });

    test('words with no meaning or exact-spelling cognates are never offered to RepasoGame.meaning', () {
      final data = buildCourseData();
      final store = _InMemoryAddedWordsStore(nowMs: 1000);
      final noMeaningNull = AddedWord(word: 'relámpago', addedAt: 1000);
      final noMeaningEmpty = AddedWord(
        word: 'trueno',
        meaning: '',
        addedAt: 1000,
      );
      final noMeaningSpaces = AddedWord(
        word: 'granizo',
        meaning: '   ',
        addedAt: 1000,
      );
      final cognate = AddedWord(word: 'taxi', meaning: 'TAXI', addedAt: 1000);

      store.addAddedWord(noMeaningNull);
      store.addAddedWord(noMeaningEmpty);
      store.addAddedWord(noMeaningSpaces);
      store.addAddedWord(cognate);
      store.addAddedWord(AddedWord(word: 'sin_significado', addedAt: 1000));

      final serving = RepasoServing(
        data: data,
        progress: store,
        pairs: const [],
      );

      for (final w in [noMeaningNull, noMeaningEmpty, noMeaningSpaces]) {
        final games = serving.gamesFor(w.word);
        expect(games, [RepasoGame.hear, RepasoGame.match, RepasoGame.say]);
        expect(games.any((g) => g.needsMeaning), isFalse);
        expect(serving.canServeGame(w.word, RepasoGame.meaning), isFalse);
        expect(serving.meaningWrongChoicesForAdded(w), isEmpty);
        expect(serving.canServe(w.word), isTrue);
      }

      // Course word with null meaning cannot use meaning game.
      expect(serving.gamesFor('sin_significado'), isEmpty);
      expect(
        serving.canServeGame('sin_significado', RepasoGame.meaning),
        isFalse,
      );

      // Exact-spelling cognate unknown word is never offered to meaning.
      expect(serving.canServeGame('taxi', RepasoGame.meaning), isFalse);
      expect(serving.gamesFor('taxi'), [
        RepasoGame.hear,
        RepasoGame.match,
        RepasoGame.say,
      ]);
    });

    test('meaningWrongChoicesForAdded prefers met distractors and falls back to course words', () {
      final data = buildCourseData();
      final target = AddedWord(
        word: 'paraguas',
        meaning: 'umbrella',
        addedAt: 1000,
      );

      // With >= 2 mutually fair met distractors, returns only met words.
      final metStore = _InMemoryAddedWordsStore(
        nowMs: 1000,
        initialWords: [
          WordRecord(w: 'agua', primera: 100),
          WordRecord(w: 'pan', primera: 100),
        ],
      );
      final metServing = RepasoServing(
        data: data,
        progress: metStore,
        pairs: const [],
      );
      expect(
        [
          for (final w in metServing.meaningWrongChoicesForAdded(target))
            w.word,
        ],
        ['agua', 'pan'],
      );

      // With < 2 fair met distractors, appends remaining eligible course words.
      final sparseStore = _InMemoryAddedWordsStore(
        nowMs: 1000,
        initialWords: [WordRecord(w: 'agua', primera: 100)],
      );
      final sparseServing = RepasoServing(
        data: data,
        progress: sparseStore,
        pairs: const [],
      );
      expect(
        [
          for (final w in sparseServing.meaningWrongChoicesForAdded(target))
            w.word,
        ],
        ['agua', 'puerta', 'bizcocho', 'pan'],
      );
    });

    test('removing an unknown added word drops canServe to false', () {
      final data = buildCourseData();
      final store = _InMemoryAddedWordsStore(nowMs: 1000);
      store.addAddedWord(
        AddedWord(word: 'paraguas', meaning: 'umbrella', addedAt: 1000),
      );

      final beforeRemove = RepasoServing(
        data: data,
        progress: store,
        pairs: const [],
      );
      expect(beforeRemove.canServe('paraguas'), isTrue);

      expect(store.removeAddedWord('paraguas'), isTrue);
      final afterRemove = RepasoServing(
        data: data,
        progress: store,
        pairs: const [],
      );
      expect(afterRemove.canServe('paraguas'), isFalse);
      expect(afterRemove.gamesFor('paraguas'), isEmpty);
    });

    test('Words tab vs Repaso due-today count and word set stay in exact agreement', () {
      final nowDt = DateTime(2026, 6, 15, 10, 0);
      final nowMs = nowDt.millisecondsSinceEpoch;
      final earlierTodayMs = nowDt
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      final laterTodayMs = nowDt
          .add(const Duration(hours: 2))
          .millisecondsSinceEpoch;
      final tomorrowMs = DateTime(2026, 6, 16, 9, 0).millisecondsSinceEpoch;
      final parkedUntilMs = nowDt
          .add(const Duration(days: 7))
          .millisecondsSinceEpoch;

      final data = buildCourseData();

      bool sameLocalDay(num aMs, num bMs) {
        final a = DateTime.fromMillisecondsSinceEpoch(aMs.truncate());
        final b = DateTime.fromMillisecondsSinceEpoch(bMs.truncate());
        return a.year == b.year && a.month == b.month && a.day == b.day;
      }

      // (a) Words tab's due-today calculation
      Set<String> wordsTabDueToday(
        ProgressStore progress,
        RepasoServing serving,
      ) {
        final result = <String>{};
        for (final r in progress.words) {
          final ear = r.ear;
          if (ear.etapa <= 0) continue;
          if (ear.aparcada > nowMs) continue;
          final effectiveDue = ear.due;
          if (effectiveDue <= nowMs ||
              (effectiveDue != 0 && sameLocalDay(effectiveDue, nowMs))) {
            if (serving.canServe(r.w)) {
              result.add(r.w);
            }
          }
        }
        return result;
      }

      // (b) Repaso's due-today calculation
      List<String> repasoDueToday(
        ProgressStore progress,
        RepasoServing serving,
      ) {
        final seen = <String>{};
        final list = <String>[];
        for (final w in progress.due(Skill.ear, at: nowMs)) {
          if (seen.add(addedWordKey(w)) && serving.canServe(w)) {
            list.add(w);
          }
        }
        final later = <WordRecord>[];
        for (final r in progress.words) {
          final ear = r.ear;
          if (!seen.contains(addedWordKey(r.w)) &&
              ear.etapa > 0 &&
              ear.due != 0 &&
              ear.due.isFinite &&
              !(ear.aparcada > nowMs) &&
              ear.due > nowMs &&
              sameLocalDay(ear.due, nowMs) &&
              serving.canServe(r.w)) {
            later.add(r);
          }
        }
        later.sort((a, b) => a.ear.due.compareTo(b.ear.due));
        for (final r in later) {
          if (seen.add(addedWordKey(r.w))) {
            list.add(r.w);
          }
        }
        return list;
      }

      void assertAgreement(
        _InMemoryAddedWordsStore store, {
        required int expectedCount,
      }) {
        final serving = RepasoServing(
          data: data,
          progress: store,
          pairs: [_pair('puerta')],
        );
        final fromWordsTab = wordsTabDueToday(store, serving);
        final fromRepaso = repasoDueToday(store, serving);
        final fromServing = serving.dueToday(atMs: nowMs);

        expect(fromWordsTab.length, expectedCount);
        expect(fromRepaso.length, expectedCount);
        expect(fromServing, fromRepaso);
        expect(serving.dueTodayCount(atMs: nowMs), expectedCount);
        expect(fromServing.toSet(), fromWordsTab);
        for (final w in fromServing) {
          expect(serving.isDueToday(w, atMs: nowMs), isTrue);
        }
      }

      final store = _InMemoryAddedWordsStore(
        nowMs: nowMs,
        initialWords: [
          // Servable and due earlier today
          WordRecord(
            w: 'puerta',
            primera: earlierTodayMs,
            ear: SkillRecord(etapa: 1, due: earlierTodayMs),
          ),
          // Servable and due later today
          WordRecord(
            w: 'agua',
            primera: earlierTodayMs,
            ear: SkillRecord(etapa: 1, due: laterTodayMs),
          ),
          // Servable (if pan is paired? No, pan is not servable without pair/sentence/solo)
          // Unservable course word due today (no pair, no sentences, no solo)
          WordRecord(
            w: 'sin_significado',
            primera: earlierTodayMs,
            ear: SkillRecord(etapa: 1, due: earlierTodayMs),
          ),
          // Parked course word (excluded)
          WordRecord(
            w: 'mesa',
            primera: earlierTodayMs,
            ear: SkillRecord(
              etapa: 1,
              due: earlierTodayMs,
              aparcada: parkedUntilMs,
            ),
          ),
          // Due tomorrow (excluded)
          WordRecord(
            w: 'pan',
            primera: earlierTodayMs,
            ear: SkillRecord(etapa: 1, due: tomorrowMs),
          ),
        ],
        stories: {'s_mesa': StoryRecord(n: 1, primera: 1)},
      );

      // Initially: puerta (due) + agua (due later today, servable via meaning since agua & bizcocho... wait: agua has solo & meaning; how many fair distractors met? puerta, agua, pan -> 3 met words with distinct meanings!).
      assertAgreement(store, expectedCount: 2);

      // Add a course word (bizcocho) — scheduled due now, servable via meaning.
      store.addAddedWord(AddedWord(word: 'bizcocho', addedAt: nowMs));
      assertAgreement(store, expectedCount: 3);

      // Add an unknown word — scheduled due now, servable via hear/meaning.
      store.addAddedWord(
        AddedWord(word: 'paraguas', meaning: 'umbrella', addedAt: nowMs),
      );
      assertAgreement(store, expectedCount: 4);

      // Try adding a case-only duplicate — count stays unchanged.
      store.addAddedWord(
        AddedWord(word: 'PARAGUAS', meaning: 'parasol', addedAt: nowMs + 1000),
      );
      assertAgreement(store, expectedCount: 4);

      // Remove the unknown added word — count drops by 1.
      expect(store.removeAddedWord('paraguas'), isTrue);
      assertAgreement(store, expectedCount: 3);
    });
  });
}
