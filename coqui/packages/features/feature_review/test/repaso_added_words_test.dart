// Words the learner added, in Repaso: the games each one gets, the phone's voice, a word that joins or leaves an open
// review, and what the start, the games and the end show of them.
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/phone_voice.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:feature_review/src/logic/review_options.dart'
    show ReviewOptions;
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/ui/repaso_added.dart';
import 'package:feature_review/src/ui/repaso_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/recording_store.dart';
import 'support/repaso_course.dart';
import 'support/repaso_screen_rig.dart';

final course = RepasoTestCourse();

/// A voice that says every line at once, and writes it down.
class _Voice {
  final List<(String, String)> said = [];

  Future<bool> speak(String text, {required String locale}) async {
    said.add((text, locale));
    return true;
  }

  Future<void> stop() async {}
}

AddedWord _word(String w, {String? meaning, String? sentence}) => AddedWord(
  word: w,
  meaning: meaning,
  sentence: sentence,
  addedAt: curseNow - 1000,
);

String _emptyJson() =>
    jsonEncode({'palabras': {}, 'dias': {}, 'cuentos': {}, 'v': 1});

/// A learner who has finished every story and has [due] course words due, the rest met and not scheduled.
String _dueJson(int due) {
  final j = jsonDecode(everythingJson(realRepaso)) as Map<String, dynamic>;
  var n = 0;
  for (final r in (j['palabras'] as Map<String, dynamic>).values) {
    final ear = (r as Map<String, dynamic>)['ear'] as Map<String, dynamic>;
    // each has been asked before
    ear['n'] = 2;
    if (n++ >= due) ear['due'] = curseNow + 5 * 86400000;
  }
  return jsonEncode(j);
}

({RecordingStore store, VirtualTime vt}) _store(
  String json, [
  List<AddedWord> added = const [],
]) {
  final vt = VirtualTime()..now = curseNow;
  final store = RecordingStore(vt, clock: vt, json: json);
  added.forEach(store.addAddedWord);
  return (store: store, vt: vt);
}

RepasoPlanner _planner(
  ProgressStore store, {
  bool voice = true,
  RepasoData? data,
  Map<String, WordPictureAsset> assets = const {},
  int seed = 1,
}) => RepasoPlanner(
  data: data ?? realRepaso,
  progress: store,
  pairs: course.pairs,
  rng: Mulberry32(seed),
  clock: FakeClock(curseNow),
  wordAssets: assets,
  phoneVoice: voice,
);

/// A session played with no screen, its player wrapped as the screen wraps it.
class _Bench {
  _Bench(
    this.store,
    this.vt, {
    bool voiced = true,
    ReviewOptions options = const ReviewOptions(),
  }) {
    inner = ScriptedClips(vt);
    final clips = PhoneVoiceClips(
      inner: inner,
      locale: course.language.recognitionLocale,
      wait: vt.wait,
      speakText: voiced ? voice.speak : null,
      stopSpeaking: voice.stop,
    );
    s = RepasoSession(
      data: realRepaso,
      rng: FakeRng(1),
      clock: vt,
      course: course,
      progress: store,
      clips: clips,
      wait: vt.wait,
      options: options,
      phoneVoice: clips.hasVoice,
    );
    s.prepare();
  }

  final RecordingStore store;
  final VirtualTime vt;
  final _Voice voice = _Voice();
  late final ScriptedClips inner;
  late final RepasoSession s;
  bool _started = false;

  bool _needsMe(QueueEntry? acted) =>
      s.canNext ||
      s.choices.any((c) => c.sign) ||
      (s.yourTurn && !identical(acted, s.entry));

  /// Plays on until [until], or to the end. [wrong] says which items are answered wrong first.
  Future<void> play({
    bool Function()? until,
    bool Function(QueueEntry e)? wrong,
  }) async {
    if (!_started) {
      _started = true;
      s.run().ignore();
    }
    QueueEntry? acted;
    bool stop() => s.screen == LessonScreen.end || (until?.call() ?? false);
    for (var g = 0; g < 2000 && !stop(); g++) {
      await vt.runUntil(() => stop() || _needsMe(acted));
      if (stop()) break;
      if (s.canNext) {
        s.pressNext();
      } else if (s.choices.any((c) => c.sign)) {
        s.touch(s.choices.indexWhere((c) => c.sign));
      } else if (s.yourTurn && !identical(acted, s.entry)) {
        acted = s.entry;
        final it = s.item!;
        final miss = wrong?.call(s.entry!) ?? false;
        switch (it) {
          case CualItem() || HearItem() || MeaningItem() || WhereItem():
            final r = s.choices.indexWhere((c) => c.right);
            s.touch(miss ? (r == 0 ? 1 : 0) : r);
          case BuildItem():
            for (final t in it.order) {
              s.touch(s.choices.indexWhere((c) => !c.done && c.label == t));
            }
          case MatchItem():
            for (var i = 0; i < it.words.length; i++) {
              s.touchSpeaker(i);
              s.touch(it.wordOrder.indexOf(i));
            }
          case SayItem():
            s.cantSpeak();
        }
      }
      await vt.settle();
    }
  }

  Future<void> reach(int at) => play(until: () => s.index == at && s.yourTurn);

  List<List<Object?>> get answers => [
    for (final c in store.calls)
      if (c['op'] == 'responde') (c['args'] as List).cast<Object?>(),
  ];
}

/// A store that does not take added words: the fake's progress behind the plain interface.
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
  StoryRecord? story(String id) => inner.story(id);
  @override
  bool played(String id) => inner.played(id);
  @override
  List<String> due(Skill skill, {int? at}) => inner.due(skill, at: at);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A store that puts an answered word off to the next day, as the real one does.
class _MovingStore extends RecordingStore {
  _MovingStore(super.vt, {required super.clock, super.json});

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    final e = super.answer(w, skill, ok: ok, ms: ms, intro: intro);
    final r = word(w)!;
    r.of(skill).due = curseNow + 3 * 86400000;
    put(r);
    return e;
  }
}

List<RepasoWord> _courseWords(RepasoPlanner p, int n) => [
  for (final w in p.met)
    if (p.hearSentences(w).isNotEmpty) w,
].take(n).toList();

void main() {
  group('a word the course does not know', () {
    test('with a meaning and a voice: ¿Qué significa? first, then ¿Qué oyes? by its Ear count, ¿Qué significa? after a '
        'miss; never ¿Cuál?, and no speakers on its tiles', () {
      final m = _store(_emptyJson(), [_word('zapato', meaning: 'shoe')]);
      final p = _planner(
        m.store,
        assets: const {
          'zapato': WordPictureAsset(
            word: 'zapato',
            yesAsset: 'word_assets/a.png',
            noAsset: 'word_assets/b.png',
          ),
        },
      );
      final ws = p.sessionWords();
      expect(ws.words.single.word, 'zapato');
      final w = ws.words.single;
      expect(p.isOwn(w), isTrue);
      expect(p.scoredKinds(w), [GameKind.meaning, GameKind.hear]);

      final first = p.scoredItem(w) as MeaningItem;
      expect(first.words[first.answer], 'zapato');
      expect(first.meanings[first.answer], 'shoe');
      expect(first.meanings.toSet(), hasLength(3));
      expect(first.clip, phoneVoiceId('zapato'));

      m.store.answer('zapato', Skill.ear, ok: true);
      final second = p.scoredItem(w) as HearItem;
      expect(second.tiles[second.answer], 'zapato');
      expect(second.tiles.toSet(), hasLength(3));
      expect(second.solo, [null, null, null]);
      expect(second.speakers, isFalse);
      expect(second.text, 'zapato');
      expect(p.hasAlternateSentence(second), isFalse);
      expect(p.returnItem(second), isA<HearItem>());

      m.store.answer('zapato', Skill.ear, ok: true);
      expect(p.scoredKind(w), GameKind.meaning);
      m.store.answer('zapato', Skill.ear, ok: true);
      final r = m.store.word('zapato')!;
      r.ear.fallos = 1;
      m.store.put(r);
      expect(p.scoredKind(w), GameKind.meaning);
      expect(p.cualLines(w), isEmpty);
      expect(p.exampleSentence(w), isNull);
    });

    test('it is never a wrong choice of another word\'s item', () {
      final m = _store(_dueJson(10), [_word('zapato', meaning: 'shoe')]);
      for (var seed = 0; seed < 5; seed++) {
        final p = _planner(m.store, seed: seed);
        for (final w in _courseWords(p, 30)) {
          for (final s in p.hearSentences(w)) {
            expect(p.hearItem(w, s).tiles, isNot(contains('zapato')));
          }
          if (p.canServeMeaning(w)) {
            expect(p.meaningItem(w).words, isNot(contains('zapato')));
          }
        }
      }
    });

    test('plays in Parejas, and in Dilo once it is open for speaking', () {
      final m = _store(everythingJson(realRepaso), [
        _word('zapato', meaning: 'shoe'),
      ]);
      final p = _planner(m.store);
      final own = p.wordOf('zapato')!;
      final words = [own, ..._courseWords(p, 12)];

      p.nextKind = playKinds.indexOf(GameKind.match);
      final match = p.playItem(words, canSay: false) as MatchItem;
      expect(match.words.first, 'zapato');
      expect(match.sentences.first.clip, phoneVoiceId('zapato'));

      // not open for speaking yet
      p.nextKind = playKinds.indexOf(GameKind.say);
      expect(p.playItem([own], canSay: true), isNull);
      final r = m.store.word('zapato')!;
      r.ear.etapa = 3;
      m.store.put(r);
      p.nextKind = playKinds.indexOf(GameKind.say);
      // the sentence of Parejas is the only sound the word has: used again
      final say = p.playItem([own], canSay: true) as SayItem;
      expect(say.clip, phoneVoiceId('zapato'));
      expect(say.text, 'zapato');
      expect(say.line.forms, ['zapato']);
      expect(say.wordAlone, isTrue);
      expect(itemInstruction(say), RepasoStrings.sayWordInstruction);

      // no sentence: no Arma la frase
      p.nextKind = playKinds.indexOf(GameKind.build);
      expect(p.playItem([own], canSay: false), isNot(isA<BuildItem>()));
    });

    test('a kept sentence of 3 to 6 words: ¿Qué oyes? plays it, Arma la frase builds it, the end shows it', () {
      const sentence = 'Mira mi zapato nuevo.';
      final m = _store(everythingJson(realRepaso), [
        _word('zapato', meaning: 'shoe', sentence: sentence),
      ]);
      final p = _planner(m.store);
      final own = p.wordOf('zapato')!;
      final hear = p.hearSentences(own).single;
      expect(hear.clip, phoneVoiceId(sentence));
      expect(hear.text, sentence);
      expect(hear.tokens, ['mira', 'mi', 'zapato', 'nuevo']);
      // the course words in it are never offered beside it
      expect(hear.forbidden, contains('mira'));
      expect(p.exampleSentence(own), (
        clip: phoneVoiceId(sentence),
        text: sentence,
      ));

      p.nextKind = playKinds.indexOf(GameKind.build);
      final build = p.playItem([own], canSay: false) as BuildItem;
      expect(build.clip, phoneVoiceId(sentence));
      expect(build.order, ['mira', 'mi', 'zapato', 'nuevo']);
      expect(build.pool, hasLength(6));

      // the sentence is taken: Dilo says the word alone
      final r = m.store.word('zapato')!;
      r.ear.etapa = 3;
      m.store.put(r);
      p.nextKind = playKinds.indexOf(GameKind.say);
      expect((p.playItem([own], canSay: true) as SayItem).wordAlone, isTrue);
      p.used.clear();
      p.nextKind = playKinds.indexOf(GameKind.say);
      final say = p.playItem([own], canSay: true) as SayItem;
      expect(say.text, sentence);
      expect(say.wordAlone, isFalse);
    });

    test('a sentence too long, or without the word, is not used for hearing; a repeated word cannot be built', () {
      for (final sentence in [
        'Hoy yo tengo un zapato grande y muy bonito aquí.',
        'Mira lo que tengo.',
        'zapato',
      ]) {
        final m = _store(everythingJson(realRepaso), [
          _word('zapato', meaning: 'shoe', sentence: sentence),
        ]);
        final p = _planner(m.store);
        final hear = p.hearSentences(p.wordOf('zapato')!).single;
        expect(hear.text, 'zapato', reason: sentence);
      }
      for (final sentence in [
        'Un zapato, un zapato.',
        'Mi zapato.',
        'Hoy yo tengo un zapato muy bonito.',
      ]) {
        final m = _store(everythingJson(realRepaso), [
          _word('zapato', sentence: sentence),
        ]);
        final p = _planner(m.store);
        p.nextKind = playKinds.indexOf(GameKind.build);
        expect(
          p.playItem([p.wordOf('zapato')!], canSay: false),
          isNull,
          reason: sentence,
        );
      }
    });

    test('no voice: only ¿Qué significa?, and with no meaning it is left out; a voice and no meaning: ¿Qué oyes?', () {
      final m = _store(_emptyJson(), [
        _word('zapato', meaning: 'shoe', sentence: 'Mira mi zapato.'),
        _word('parcha'),
        // a meaning that is the word itself asks nothing
        _word('mango', meaning: 'Mango'),
      ]);
      final quiet = _planner(m.store, voice: false);
      final zapato = quiet.wordOf('zapato')!;
      expect(quiet.scoredKinds(zapato), [GameKind.meaning]);
      for (final kind in playKinds) {
        quiet.nextKind = playKinds.indexOf(kind);
        expect(quiet.playItem([zapato], canSay: true), isNull);
      }
      expect([for (final w in quiet.sessionWords().words) w.word], ['zapato']);

      final voiced = _planner(m.store);
      expect(voiced.scoredKinds(voiced.wordOf('parcha')!), [GameKind.hear]);
      expect(voiced.scoredKinds(voiced.wordOf('mango')!), [GameKind.hear]);
      expect(voiced.sessionWords().words, hasLength(3));
    });

    test('the voice is asked for exactly the word or the kept sentence, in the course\'s locale', () async {
      const sentence = 'Mira mi zapato nuevo.';
      final m = _store(_emptyJson(), [
        _word('parcha'),
        _word('zapato', sentence: sentence),
      ]);
      final b = _Bench(m.store, m.vt);
      await b.play();
      expect(b.s.screen, LessonScreen.end);
      expect(b.voice.said.toSet(), {('parcha', 'es-US'), (sentence, 'es-US')});
      expect(b.inner.plays, isEmpty);
      expect(b.inner.preloaded, isEmpty);
    });
  });

  test('"the car" typed as a meaning: no wrong choice says car', () {
    RepasoWord w(String word, String meaning) => RepasoWord(
      word: word,
      place: 'x',
      scoring: RepasoScoring.queOyes,
      solo: 'solo_$word',
      meaning: meaning,
    );
    final data = RepasoData(
      sentences: [],
      words: [
        w('uno', 'a car'),
        w('dos', 'car wash'),
        w('tres', 'the dog'),
        w('cuatro', 'to run'),
        w('cinco', 'house'),
      ],
    );
    final m = _store(_emptyJson(), [_word('carro', meaning: 'the car')]);
    for (var seed = 0; seed < 20; seed++) {
      final p = _planner(m.store, data: data, seed: seed);
      final item = p.meaningItem(p.wordOf('carro')!);
      for (var k = 0; k < 3; k++) {
        if (k != item.answer) {
          expect(item.meanings[k], isNot(contains('car')));
        }
      }
    }
    // nothing else to offer: the whole pool, so the word can still be asked
    final only = RepasoData(
      sentences: [],
      words: [w('uno', 'a car'), w('dos', 'car wash')],
    );
    final p = _planner(m.store, data: only);
    expect(p.canServeMeaning(p.wordOf('carro')!), isTrue);
  });

  test('a kept sentence that leaves no fair wrong tiles: the word alone is still asked in ¿Qué oyes?', () {
    RepasoWord w(String word) => RepasoWord(
      word: word,
      place: 'x',
      scoring: RepasoScoring.queOyes,
      solo: 'solo_$word',
      meaning: 'm $word',
    );
    final data = RepasoData(
      sentences: [],
      words: [w('uno'), w('dos'), w('tres')],
    );
    // every course word is in the sentence: none is left to stand beside it
    final m = _store(_emptyJson(), [
      _word('carro', sentence: 'uno dos tres carro'),
    ]);
    final p = _planner(m.store, data: data);
    final own = p.wordOf('carro')!;
    final hear = p.hearSentences(own).single;
    expect(hear.text, 'carro');
    expect(p.servable(own), isTrue);
    expect(p.scoredKinds(own), [GameKind.hear]);
    final item = p.hearItem(own, hear);
    expect(item.clip, phoneVoiceId('carro'));
    // with no voice there is nothing
    final quiet = _planner(m.store, data: data, voice: false);
    expect(quiet.hearSentences(quiet.wordOf('carro')!), isEmpty);
  });

  group('the words of a session', () {
    test('15 due, one just added: it is first of the ten, and a line says how many are due', () {
      final m = _store(_dueJson(14), [_word('zapato', meaning: 'shoe')]);
      final b = _Bench(m.store, m.vt);
      expect(b.s.words, hasLength(10));
      expect(b.s.words.first.word, 'zapato');
      expect(b.s.queue.first.item!.word, 'zapato');
      expect(b.s.screenLines, contains(RepasoStrings.moreDue(15, 10)));
      expect(
        RepasoStrings.moreDue(15, 10),
        '15 words are due today. One review takes up to 10.',
      );
      final card = b.s.startCard!;
      expect([for (final r in card.rows) r.word].first, 'zapato');
      expect(card.rows.first.meaning, 'shoe');
      expect(card.rows.first.added, isTrue);
      expect(card.rows, hasLength(3));
      expect(card.rows[1].added, isFalse);
      expect(card.more, 7);

      // ten or fewer due: no such line, and no card with nothing added
      final none = _store(_dueJson(4));
      final plain = _Bench(none.store, none.vt);
      expect(plain.s.screenLines.any((l) => l.contains('due today')), isFalse);
      expect(plain.s.startCard, isNull);
    });

    test('added as "Puerta" with the course\'s "puerta": asked once, written to the stored record, no longer due', () async {
      final vt = VirtualTime()..now = curseNow;
      final store = _MovingStore(vt, clock: vt, json: _emptyJson());
      store.addAddedWord(_word('Puerta'));
      expect(store.word('Puerta'), isNotNull);
      final b = _Bench(store, vt);
      expect([for (final w in b.s.words) w.word], ['puerta']);
      expect(b.s.practice, isFalse);
      expect(b.s.startCard!.rows.single.added, isTrue);
      await b.play();
      expect(b.answers, hasLength(1));
      expect(b.answers.single[0], 'Puerta');
      // a real answer, not a practice one
      expect(b.answers.single[4], isFalse);
      expect(store.word('puerta'), isNull);
      expect(store.due(Skill.ear), isEmpty);
      expect(b.s.end!.groups.single.rows.single.days, 3);
      expect(b.s.end!.groups.single.rows.single.added, isTrue);
      expect(b.s.end!.groups.single.rows.single.meaning, isNull);
    });

    test('a course word he added plays with few words met, and the planner serves what the counts count', () {
      final vt = VirtualTime()..now = curseNow;
      final all = RecordingStore(vt, clock: vt, json: _emptyJson());
      for (final w in realRepaso.words) {
        all.addAddedWord(_word(w.word));
      }
      for (final voice in [true, false]) {
        final p = _planner(all, voice: voice);
        for (final w in realRepaso.words) {
          expect(p.servable(w), p.serving.canServe(w.word), reason: w.word);
        }
      }

      // one word with no picture pair and no finished story, nothing else met
      final pairs = {for (final pair in course.pairs) pair.word};
      final word = realRepaso.words
          .firstWhere(
            (x) =>
                !pairs.contains(x.word) &&
                x.meaning != null &&
                x.meaning!.toLowerCase() != x.word,
          )
          .word;
      final one = _store(_emptyJson(), [_word(word)]);
      final p = _planner(one.store);
      final w = p.wordOf(word)!;
      expect(p.meaningWrongChoices(w), isEmpty);
      expect(p.scoredKinds(w), [GameKind.meaning]);
      expect(p.scoredItem(w), isA<MeaningItem>());
    });

    test(
      'a miss comes back three items later, unscored, and is written once',
      () async {
        final m = _store(_emptyJson(), [
          for (final w in ['zapato', 'parcha', 'mango', 'china', 'guagua'])
            _word(w, meaning: 'meaning of $w'),
        ]);
        final b = _Bench(m.store, m.vt);
        expect(b.s.words, hasLength(5));
        final missed = b.s.queue.first.item!.word;
        await b.play(wrong: (e) => b.s.index == 0);
        expect(b.s.played[3].again, isTrue);
        expect(b.s.played[3].item!.word, missed);
        expect(
          [
            for (final a in b.answers)
              if (a[0] == missed) a[2],
          ],
          [false],
        );
        expect(b.s.end!.groups.first.rows.single.word, missed);
      },
    );
  });

  group('a word added or removed while the review is open', () {
    test('added while playing: it joins the end over the cap, gets a dash, is asked and listed', () async {
      final m = _store(_dueJson(10));
      final b = _Bench(m.store, m.vt);
      expect(b.s.words, hasLength(10));
      final dashes = b.s.barSegments;
      await b.reach(1);
      b.store.addAddedWord(_word('zapato', meaning: 'shoe'));
      b.store.addAddedWord(_word('Zapato'));
      await m.vt.settle();
      expect(b.s.words, hasLength(11));
      expect(b.s.words.last.word, 'zapato');
      expect(b.s.queue.where((q) => q.item?.word == 'zapato'), hasLength(1));
      expect(b.s.queue.last.item!.word, 'zapato');
      expect(b.s.barSegments, dashes + 1);
      expect(b.s.barMarks, hasLength(dashes + 1));
      await b.play();
      expect(b.s.screen, LessonScreen.end);
      expect([for (final a in b.answers) a[0]], contains('zapato'));
      final rows = [for (final g in b.s.end!.groups) ...g.rows];
      expect(rows, hasLength(11));
      expect(rows.singleWhere((r) => r.word == 'zapato').added, isTrue);
    });

    test('added during the last item: it is still asked', () async {
      final m = _store(_emptyJson(), [_word('zapato', meaning: 'shoe')]);
      final b = _Bench(m.store, m.vt);
      await b.reach(0);
      b.store.addAddedWord(_word('parcha', meaning: 'passion fruit'));
      await m.vt.settle();
      await b.play();
      expect([for (final q in b.s.played) q.item!.word], ['zapato', 'parcha']);
      expect(b.s.end!.of, 2);
    });

    test('the third scored item brings a play place with it', () async {
      final m = _store(_emptyJson(), [
        _word('zapato', meaning: 'shoe'),
        _word('parcha', meaning: 'passion fruit'),
      ]);
      final b = _Bench(m.store, m.vt);
      await b.reach(0);
      b.store.addAddedWord(_word('mango', meaning: 'a fruit'));
      await m.vt.settle();
      expect(b.s.queue, hasLength(4));
      expect(b.s.queue.last.slot, isTrue);
    });

    test('added on the start screen: an empty or practice start becomes a real review, and the card shows it', () async {
      final m = _store(_emptyJson());
      final b = _Bench(m.store, m.vt);
      expect(b.s.words, isEmpty);
      expect(b.s.screenLines, [
        RepasoStrings.nothingYet,
        RepasoStrings.nothingYetSub,
      ]);
      b.store.addAddedWord(_word('zapato', meaning: 'shoe'));
      await m.vt.settle();
      expect(b.s.practice, isFalse);
      expect([for (final w in b.s.words) w.word], ['zapato']);
      expect(b.s.queue, hasLength(1));
      expect(b.s.startCard!.rows.single.added, isTrue);

      b.store.addAddedWord(_word('parcha', meaning: 'passion fruit'));
      b.store.addAddedWord(_word('PARCHA'));
      await m.vt.settle();
      expect([for (final w in b.s.words) w.word], ['zapato', 'parcha']);

      b.store.removeAddedWord('zapato');
      await m.vt.settle();
      expect([for (final w in b.s.words) w.word], ['parcha']);
      expect(b.s.queue.single.item!.word, 'parcha');
    });

    test('removed before its turn: not asked, and its dash goes', () async {
      final m = _store(_emptyJson(), [
        _word('zapato', meaning: 'shoe'),
        _word('parcha', meaning: 'passion fruit'),
      ]);
      final b = _Bench(m.store, m.vt);
      await b.reach(0);
      b.store.removeAddedWord('parcha');
      await m.vt.settle();
      expect([for (final w in b.s.words) w.word], ['zapato']);
      expect(b.s.barSegments, 1);
      await b.play();
      expect([for (final q in b.s.played) q.item!.word], ['zapato']);
      expect([for (final a in b.answers) a[0]], ['zapato']);
    });

    test('removed while on screen and missed: it does not come back', () async {
      final m = _store(_emptyJson(), [
        _word('zapato', meaning: 'shoe'),
        _word('parcha', meaning: 'passion fruit'),
      ]);
      final b = _Bench(m.store, m.vt);
      await b.reach(0);
      final first = b.s.item!.word;
      b.store.removeAddedWord(first);
      await m.vt.settle();
      await b.play(wrong: (e) => e.item!.word == first);
      expect([for (final q in b.s.played) q.again], [false, false]);
    });

    test('removed while on screen and answered: no record comes back, and it is not listed', () async {
      final m = _store(_emptyJson(), [
        _word('zapato', meaning: 'shoe'),
        _word('parcha', meaning: 'passion fruit'),
      ]);
      final b = _Bench(m.store, m.vt);
      await b.reach(0);
      final first = b.s.item!.word;
      expect(b.s.item, isA<MeaningItem>());
      expect((b.s.item as MeaningItem).word, first);
      b.store.removeAddedWord(first);
      await m.vt.settle();
      await b.play();
      expect(b.s.screen, LessonScreen.end);
      expect(b.store.word(first), isNull);
      expect([for (final a in b.answers) a[0]], isNot(contains(first)));
      final rows = [for (final g in b.s.end!.groups) ...g.rows];
      expect([for (final r in rows) r.word], isNot(contains(first)));
    });

    test('after leaving, an added word changes nothing', () async {
      final m = _store(_emptyJson(), [_word('zapato', meaning: 'shoe')]);
      final b = _Bench(m.store, m.vt);
      await b.reach(0);
      b.s.leave();
      b.store.addAddedWord(_word('parcha', meaning: 'passion fruit'));
      await m.vt.settle();
      expect(b.s.words, hasLength(1));
      b.s.dispose();
    });
  });

  group('on screen', () {
    test('both empty-state subtitles direct the learner to the Town', () {
      expect(RepasoStrings.nothingYetSub, contains('Town'));
      expect(ReviewStrings.nothingToReviewSub, contains('Town'));
    });

    const sizes = <(double, double, double, double)>[
      (390, 844, 3, 1),
      (360, 640, 2, 1),
      (390, 844, 3, 2),
      (360, 640, 2, 2),
    ];

    for (final (w, h, dpr, text) in sizes) {
      testWidgets(
        'the start card, the badge, the end and the empty start at $w x $h, text $text',
        (t) async {
          final voice = _Voice();
          final sc = Screen(t, json: _dueJson(14), speakText: voice.speak);
          sc.store.addAddedWord(
            _word('zapato', meaning: 'shoe', sentence: 'Mira mi zapato.'),
          );
          await sc.open(w: w, h: h, dpr: dpr, text: text);
          final card = find.byKey(const ValueKey('review-start-card'));
          expect(card, findsOneWidget);
          expect(find.text(RepasoStrings.inThisReview), findsOneWidget);
          expect(find.text(RepasoStrings.andMore(7)), findsOneWidget);
          expect(find.byType(AddedBadge), findsOneWidget);
          expect(find.text(RepasoStrings.moreDue(15, 10)), findsOneWidget);
          if (w == 390 && h == 844 && text == 1) {
            expect(
              t.getRect(card).bottom,
              lessThan(t.getRect(find.byType(NochePlayDisc)).top),
            );
          } else {
            // it scrolls to its end
            await t.ensureVisible(card);
            await sc.settle();
          }

          // ¿Qué significa? of the added word carries the badge
          await t.tap(find.byType(NochePlayDisc));
          await sc.settle();
          await sc.vt.runUntil(() => sc.s.yourTurn);
          await sc.settle();
          expect(sc.s.item, isA<MeaningItem>());
          final prompt = find.byKey(const ValueKey('meaning-prompt'));
          expect(
            find.descendant(of: prompt, matching: find.byType(AddedBadge)),
            findsOneWidget,
          );
          expect(
            t.getRect(find.byType(AddedBadge)).bottom,
            lessThan(
              t
                  .getRect(
                    find.descendant(of: prompt, matching: find.text('zapato')),
                  )
                  .top,
            ),
          );

          // the end
          sc.s.words = sc.s.words.take(1).toList();
          sc.s.queue.removeRange(1, sc.s.queue.length);
          await t.ensureVisible(find.byType(LocalNocheWordTile).first);
          await sc.settle();
          final item = sc.s.item! as MeaningItem;
          final tiles = find.byType(LocalNocheWordTile);
          expect(tiles, findsNWidgets(3));
          expect(
            t.widgetList<LocalNocheWordTile>(tiles).map((tile) => tile.word),
            item.meanings,
          );
          expect(find.byType(LocalNochePictureChoice), findsNothing);
          await t.ensureVisible(tiles.at(item.answer));
          await sc.settle();
          await t.tap(find.byType(LocalNocheWordTile).at(item.answer));
          await sc.vt.runUntil(() => sc.s.canNext);
          await sc.settle();
          await t.tap(find.text(RepasoStrings.next));
          await sc.vt.runUntil(() => sc.s.screen == LessonScreen.end);
          await t.pump(const Duration(milliseconds: 1600));
          await sc.settle();
          final row = find.byKey(const ValueKey('end_word_zapato'));
          expect(
            find.descendant(of: row, matching: find.byType(AddedBadge)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: row, matching: find.text('Mira mi zapato.')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: row, matching: find.text('back later today')),
            findsOneWidget,
          );
          voice.said.clear();
          final label = find.bySemanticsLabel(
            'zapato: Mira mi zapato., back later today, You added this',
          );
          await t.ensureVisible(label);
          await sc.settle();
          await t.tap(label);
          await sc.settle();
          expect(voice.said, [('Mira mi zapato.', 'es-US')]);

          // the empty screen opens the add-word sheet
          await t.pumpWidget(const SizedBox());
          final empty = Screen(t, json: _emptyJson());
          await empty.open(w: w, h: h, dpr: dpr, text: text);
          expect(find.text(RepasoStrings.nothingYet), findsOneWidget);
          expect(find.text(RepasoStrings.nothingYetSub), findsOneWidget);
          expect(find.text(RepasoStrings.addWordNote), findsOneWidget);
          expect(find.byType(AddedBadge), findsNothing);
          final add = find.byKey(const Key('review-empty-back-button'));
          expect(
            find.descendant(of: add, matching: find.text('Add a word')),
            findsOneWidget,
          );
          // the last line scrolls clear of the button
          await t.ensureVisible(find.text(RepasoStrings.nothingYetSub));
          await empty.settle();
          // from near the top: the button and its line stand over the lower part
          await t.dragFrom(Offset(w / 2, 100), const Offset(0, -2000));
          await t.pumpAndSettle();
          expect(
            t.getRect(find.text(RepasoStrings.nothingYetSub)).bottom,
            lessThanOrEqualTo(t.getRect(add).top),
          );
          await t.tap(add);
          expect(empty.nav.routes, [const AddWordRoute()]);
        },
      );
    }

    testWidgets('on its side the start disc stands under the card, not on it', (
      t,
    ) async {
      final sc = Screen(t, json: _dueJson(4));
      sc.store.addAddedWord(_word('zapato', meaning: 'shoe'));
      await sc.open(w: 844, h: 390);
      await t.dragFrom(const Offset(430, 80), const Offset(0, -2000));
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byKey(const ValueKey('review-start-card'))).bottom,
        lessThanOrEqualTo(t.getRect(find.byType(NochePlayDisc)).top),
      );
    });

    testWidgets('an own word with no sentence shows its meaning at the end; ¿Qué oyes? carries no badge; Dilo of a word alone '
        'writes it once', (t) async {
      final voice = _Voice();
      final sc = Screen(t, json: _emptyJson(), speakText: voice.speak);
      sc.store.addAddedWord(_word('zapato', meaning: 'shoe'));
      await sc.open();
      final p = sc.s.planner;
      final own = p.wordOf('zapato')!;
      final hear = p.hearItem(own, p.hearSentences(own).single);
      p.used.clear();
      final r = sc.store.word('zapato')!;
      r.ear.etapa = 3;
      sc.store.put(r);
      p.nextKind = playKinds.indexOf(GameKind.say);
      final say = p.playItem([own], canSay: true)!;
      sc.s.queue = [QueueEntry.scored(hear), QueueEntry.play(say)];
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      expect(find.byType(AddedBadge), findsNothing);
      await t.tap(find.byType(LocalNocheWordTile).at(hear.answer));
      await sc.vt.runUntil(() => sc.s.canNext);
      await sc.settle();
      await t.tap(find.text(RepasoStrings.next));
      await sc.vt.runUntil(() => sc.s.mic == MicState.ready);
      await sc.settle();
      expect(find.text(RepasoStrings.sayWordInstruction), findsOneWidget);
      expect(find.byKey(const ValueKey('say-sentence')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('say-prompt')),
          matching: find.textContaining('zapato', findRichText: true),
        ),
        findsOneWidget,
      );
      await t.tap(find.text(RepasoStrings.cantSpeak));
      await sc.vt.runUntil(() => sc.s.screen == LessonScreen.end);
      await t.pump(const Duration(milliseconds: 1600));
      await sc.settle();
      final row = find.byKey(const ValueKey('end_word_zapato'));
      expect(
        find.descendant(of: row, matching: find.text('shoe')),
        findsOneWidget,
      );
    });

    testWidgets('a word added on the start screen updates the card', (t) async {
      final sc = Screen(t, json: _dueJson(2));
      await sc.open();
      expect(find.byKey(const ValueKey('review-start-card')), findsNothing);
      sc.store.addAddedWord(_word('zapato', meaning: 'shoe'));
      await sc.settle();
      expect(find.byKey(const ValueKey('review-start-card')), findsOneWidget);
      expect(find.text('shoe'), findsOneWidget);
      expect(sc.s.words, hasLength(3));
    });

    testWidgets('a store that takes no words: the empty start is as it was', (
      t,
    ) async {
      final vt = VirtualTime(settler: t.idle)..now = curseNow;
      final nav = FakeNavigator();
      await t.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: RepasoScreen(
            services: fakeServices(
              progress: _PlainStore(
                FakeProgressStore(clock: vt, json: _emptyJson()),
              ),
              course: course,
              clips: ScriptedClips(vt),
              clock: vt,
              nav: nav,
            ),
            data: realRepaso,
            wait: vt.wait,
          ),
        ),
      );
      await vt.settle();
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text(ReviewStrings.nothingToReview), findsOneWidget);
      expect(find.text(ReviewStrings.nothingToReviewSub), findsOneWidget);
      expect(find.text(RepasoStrings.addWord), findsNothing);
      expect(
        find.text(ReviewStrings.backToWords(CoquiLabels.words)),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('review-empty-back-button')));
      expect(nav.backs, 0);
      expect(nav.routes, [const TabRoute('words')]);
    });
  });
}
