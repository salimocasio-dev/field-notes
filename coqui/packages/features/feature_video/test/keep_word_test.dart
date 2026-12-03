import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

/// A store that reads like [inner] but cannot hold words the learner adds.
class _PlainStore implements ProgressStore {
  _PlainStore(this.inner);

  final FakeProgressStore inner;

  @override
  Stream<void> get changes => inner.changes;

  @override
  Map<String, dynamic> get raw => inner.raw;

  @override
  Iterable<WordRecord> get words => inner.words;

  @override
  WordRecord? word(String w) => inner.word(w);

  @override
  List<String> due(Skill skill, {int? at}) => inner.due(skill, at: at);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RepasoWord _course(String word, String meaning, {String? solo}) => RepasoWord(
  word: word,
  place: 'frente',
  scoring: RepasoScoring.none,
  solo: solo,
  meaning: meaning,
);

void main() {
  const day = 24 * 60 * 60 * 1000;
  late FakeClock clock;
  late FakeProgressStore progress;
  late FakeCourseCatalog course;

  FakeCourseCatalog courseOf(List<RepasoWord> words) => FakeCourseCatalog(
    repaso: RepasoData(sentences: [], words: words),
  );

  WordKeeper keeper({ProgressStore? store, CourseCatalog? catalog}) =>
      WordKeeper(
        progress: store ?? progress,
        course: catalog ?? course,
        nowMs: clock.nowMs,
      );

  /// The card's word as the panel would hand it over.
  WordInfo info(String written, {CourseCatalog? catalog}) =>
      WordLookup.fromServices(progress, catalog ?? course).infoFor(written);

  setUp(() {
    clock = FakeClock();
    progress = FakeProgressStore(clock: clock);
    course = courseOf([_course('grande', 'big'), _course('árbol', 'tree')]);
  });

  test('an unknown word outside the course is added, due today', () {
    final k = keeper();
    expect(k.canKeep, isTrue);
    expect(k.stateOf('corre'), KeepState.notKept);
    expect(k.needsMeaning(info('corre')), isTrue);
    expect(
      k.keep(
        info('corre'),
        line: 'El perro corre',
        opensSentence: false,
        typedMeaning: '  runs  ',
      ),
      isTrue,
    );
    final added = progress.addedWords.single;
    expect(added.word, 'corre');
    expect(added.source, AddedWordSource.video);
    expect(added.sentence, 'El perro corre');
    expect(added.meaning, 'runs');
    expect(added.sourceTitle, isNull);
    expect(added.addedAt, clock.nowMs());
    expect(progress.due(Skill.ear, at: clock.nowMs()), contains('corre'));
    expect(k.stateOf('corre'), KeepState.inRepasoToday);
    expect(progress.added, isEmpty);
    expect(
      repasoServing(course, progress)!.gamesFor('corre'),
      contains(RepasoGame.meaning),
    );
  });

  test('without a meaning nothing is added', () {
    final k = keeper();
    final before = jsonEncode(progress.raw);
    for (final typed in [null, '', '   ', '\n\t']) {
      expect(
        k.keep(
          info('corre'),
          line: 'El perro corre',
          opensSentence: false,
          typedMeaning: typed,
        ),
        isFalse,
        reason: '$typed',
      );
    }
    expect(
      k.keep(
        const WordInfo(word: 'corre', status: WordStatus.unknown, meaning: ' '),
        line: 'El perro corre',
        opensSentence: false,
      ),
      isFalse,
    );
    expect(jsonEncode(progress.raw), before);
    expect(k.stateOf('corre'), KeepState.notKept);
  });

  test('which words need a meaning typed', () {
    final k = keeper();
    WordInfo card(String word, [String? meaning]) =>
        WordInfo(word: word, status: WordStatus.unknown, meaning: meaning);
    expect(
      k.needsMeaning(card('Grande')),
      isFalse,
      reason: 'the course has it',
    );
    expect(k.needsMeaning(card('arbol', 'tree')), isFalse, reason: 'the card');
    expect(k.needsMeaning(card('corre')), isTrue);
    expect(k.needsMeaning(card('corre', '   ')), isTrue);
    expect(
      keeper(catalog: courseOf([_course('grande', '  ')]))
          .needsMeaning(card('grande')),
      isTrue,
    );
  });

  test(
    'the meaning is the course\'s, else the card\'s, else the typed one',
    () {
      String? saved(WordInfo card) {
        final store = FakeProgressStore(clock: clock);
        keeper(
          store: store,
        ).keep(card, line: 'una', opensSentence: false, typedMeaning: 'typed');
        return store.addedWords.single.meaning;
      }

      expect(
        saved(
          const WordInfo(
            word: 'grande',
            status: WordStatus.unknown,
            meaning: 'card',
          ),
        ),
        'big',
      );
      expect(
        saved(
          const WordInfo(
            word: 'arbol',
            status: WordStatus.unknown,
            meaning: 'card',
          ),
        ),
        'card',
      );
      expect(
        saved(const WordInfo(word: 'corre', status: WordStatus.unknown)),
        'typed',
      );
    },
  );

  test('a blank word adds nothing and does not throw', () {
    final before = jsonEncode(progress.raw);
    for (final word in ['', '   ']) {
      expect(
        keeper().keep(
          WordInfo(word: word, status: WordStatus.unknown),
          line: 'una línea',
          opensSentence: true,
          typedMeaning: 'x',
        ),
        isFalse,
      );
    }
    expect(jsonEncode(progress.raw), before);
  });

  test('a course word is saved as the course writes it, with its meaning', () {
    // The card brought no meaning: the course word's own is saved.
    keeper().keep(
      const WordInfo(word: 'Grande', status: WordStatus.unknown),
      line: 'Es Grande',
      opensSentence: false,
    );
    expect(progress.addedWords.single.word, 'grande');
    expect(progress.addedWords.single.meaning, 'big');
  });

  test('a meaning found without the accent still comes from the card', () {
    final card = info('arbol');
    expect(card.meaning, 'tree');
    keeper().keep(card, line: 'Un arbol', opensSentence: false);
    expect(progress.addedWords.single.word, 'arbol');
    expect(progress.addedWords.single.meaning, 'tree');
  });

  test('which chunks open a sentence', () {
    bool opens(String line, int index) =>
        WordKeeper.opensSentence(line.split(RegExp(r'\s+')), index);
    expect(opens('Hola amigo', 0), isTrue);
    expect(opens('Hola amigo', 1), isFalse);
    expect(opens('y ¿Qué', 1), isTrue);
    expect(opens('y ¡Mira', 1), isTrue);
    expect(opens('si — Claro', 2), isTrue);
    for (final end in [
      'ya.',
      'ya!',
      'ya?',
      'ya…',
      'ya...',
      'ya."',
      "ya.'",
      'ya?»',
      'ya!”',
      'ya.’',
      'ya.)',
      'ya.]',
      'ya.»)',
    ]) {
      expect(opens('$end Luego', 1), isTrue, reason: end);
    }
    for (final open in ['ya,', 'ya:', 'ya;', 'ya)', 'ya"', 'a.m']) {
      expect(opens('$open Luego', 1), isFalse, reason: open);
    }
  });

  test('only a capital that belongs to the sentence is lowered', () {
    String kept(String line, int index) {
      final store = FakeProgressStore(clock: clock);
      final words = line.split(' ');
      final k = keeper(store: store);
      k.keep(
        WordInfo(
          word: WordLookup.trimEdges(words[index]),
          status: WordStatus.unknown,
        ),
        line: line,
        opensSentence: WordKeeper.opensSentence(words, index),
        typedMeaning: 'x',
      );
      return store.addedWords.single.word;
    }

    expect(kept('Después vamos', 0), 'después');
    expect(kept('vimos a Carmen ayer', 2), 'Carmen');
    expect(kept('ONU dice', 0), 'ONU');
    expect(kept('y ¿Qué pasa?', 1), 'qué');
  });

  test('keeping again does nothing', () async {
    final k = keeper();
    bool keepIt(String written, String line, {bool opens = false}) => k.keep(
      info(written),
      line: line,
      opensSentence: opens,
      typedMeaning: 'runs',
    );
    expect(keepIt('corre', 'El perro corre'), isTrue);
    await pumpEventQueue();
    var events = 0;
    final sub = progress.changes.listen((_) => events++);
    final before = jsonEncode(progress.raw);
    clock = FakeClock();
    expect(keepIt('corre', 'El perro corre'), isFalse);
    expect(keepIt('corre', 'Otra línea corre'), isFalse);
    expect(keepIt('CORRE', 'CORRE ya', opens: true), isFalse);
    await pumpEventQueue();
    expect(progress.addedWords.single.sentence, 'El perro corre');
    expect(jsonEncode(progress.raw), before);
    expect(events, 0);
    await sub.cancel();
  });

  group('a course word already met', () {
    late FakeCourseCatalog servable;

    setUp(() {
      servable = courseOf([
        _course('grande', 'big', solo: 'g'),
        _course('casa', 'house', solo: 'c'),
        _course('perro', 'dog', solo: 'p'),
      ]);
      progress
        ..heard('grande')
        ..heard('casa')
        ..heard('perro');
    });

    test('that Repaso can serve is in Repaso without being added', () {
      final k = keeper(catalog: servable);
      expect(
        repasoServing(servable, progress)!.canServe('grande'),
        isTrue,
        reason: 'the setup must make it servable',
      );
      final before = jsonEncode(progress.raw);
      expect(k.stateOf('Grande'), KeepState.inRepaso);
      k.keep(
        info('Grande', catalog: servable),
        line: 'Grande y bonita',
        opensSentence: true,
      );
      expect(progress.addedWords, isEmpty);
      expect(jsonEncode(progress.raw), before);
    });

    test('shows today when it is due', () {
      progress.put(
        WordRecord(
          w: 'grande',
          primera: clock.nowMs(),
          oida: 1,
          ear: SkillRecord(etapa: 2, due: clock.nowMs()),
        ),
      );
      expect(
        keeper(catalog: servable).stateOf('grande'),
        KeepState.inRepasoToday,
      );
    });
  });

  test('a met word Repaso cannot serve can be kept, its record untouched', () {
    progress.answer('grande', Skill.ear, ok: true);
    expect(repasoServing(course, progress)!.canServe('grande'), isFalse);
    final k = keeper();
    expect(k.stateOf('grande'), KeepState.notKept);
    final ear = jsonEncode(progress.word('grande')!.ear.toJson());
    k.keep(info('grande'), line: 'La casa es grande', opensSentence: false);
    expect(progress.addedWords.single.word, 'grande');
    expect(jsonEncode(progress.word('grande')!.ear.toJson()), ear);
    expect(k.stateOf('grande'), isNot(KeepState.notKept));
  });

  test('a word due later is in Repaso, not in today\'s', () {
    final k = keeper();
    k.keep(
      info('corre'),
      line: 'El perro corre',
      opensSentence: false,
      typedMeaning: 'runs',
    );
    progress.put(
      WordRecord(
        w: 'corre',
        primera: clock.nowMs(),
        ear: SkillRecord(etapa: 2, due: clock.nowMs() + 3 * day),
      ),
    );
    expect(k.stateOf('corre'), KeepState.inRepaso);
  });

  test('a course with no Repaso data can still keep', () {
    final bare = FakeCourseCatalog();
    final k = keeper(catalog: bare);
    expect(repasoServing(bare, progress), isNull);
    expect(k.stateOf('corre'), KeepState.notKept);
    k.keep(
      info('Corre', catalog: bare),
      line: 'Corre ya',
      opensSentence: true,
      typedMeaning: 'runs',
    );
    expect(progress.addedWords.single.word, 'corre');
    expect(progress.addedWords.single.meaning, 'runs');
    expect(k.stateOf('Corre'), KeepState.inRepasoToday);
    progress.put(
      WordRecord(
        w: 'corre',
        primera: clock.nowMs(),
        ear: SkillRecord(etapa: 2, due: clock.nowMs() + 3 * day),
      ),
    );
    expect(k.stateOf('corre'), KeepState.inRepaso);
  });

  test('a store that cannot hold added words keeps nothing', () {
    final k = keeper(store: _PlainStore(progress));
    expect(k.canKeep, isFalse);
    expect(k.stateOf('corre'), KeepState.notKept);
    final before = jsonEncode(progress.raw);
    expect(
      k.keep(
        info('corre'),
        line: 'El perro corre',
        opensSentence: false,
        typedMeaning: 'runs',
      ),
      isFalse,
    );
    expect(jsonEncode(progress.raw), before);
  });

  test('keeping earns no minutes, streak or points', () {
    progress
      ..addMinutes(2)
      ..answer('casa', Skill.ear, ok: true);
    String rest() => jsonEncode({
      for (final e in progress.raw.entries)
        if (e.key != 'palabras' && e.key != 'addedWords') e.key: e.value,
    });
    final minutes = progress.minutes;
    final streak = progress.streak;
    final before = rest();
    keeper().keep(
      info('corre'),
      line: 'El perro corre',
      opensSentence: false,
      typedMeaning: 'runs',
    );
    expect(progress.addedWords, hasLength(1));
    expect(progress.minutes, minutes);
    expect(progress.streak, streak);
    expect(rest(), before);
  });
}
