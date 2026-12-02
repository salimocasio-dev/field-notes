// Tests for returning missed scored items in a different sentence when available,
// falling back to rearranged choices when none exists, and keeping the start screen hint honest.
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:feature_review/src/logic/review_session.dart'
    show ReviewOptions;
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/recording_store.dart';
import 'support/repaso_course.dart';

class _LocalCourse extends RepasoTestCourse {
  _LocalCourse({required RepasoData data, required this.customPairs})
    : super(data: data);

  final List<ReviewPair> customPairs;

  @override
  List<ReviewPair> get pairs => customPairs;
}

class _SessionBench {
  _SessionBench({
    required RepasoData data,
    required CourseCatalog course,
    required String storeJson,
    int now = curseNow,
    int seed = 1,
    ReviewOptions options = const ReviewOptions(),
    Map<String, WordPictureAsset> wordAssets = const {},
  }) : vt = VirtualTime(),
       kv = FakeKeyValueStore() {
    store = RecordingStore(vt, clock: FakeClock(now), json: storeJson);
    clips = ScriptedClips(vt);
    s = RepasoSession(
      data: data,
      rng: FakeRng(seed),
      clock: vt,
      course: course,
      progress: store,
      clips: clips,
      wait: vt.wait,
      storage: kv,
      options: options,
      wordAssets: wordAssets,
    );
    s.prepare();
  }

  final VirtualTime vt;
  late final RecordingStore store;
  late final ScriptedClips clips;
  final FakeKeyValueStore kv;
  late final RepasoSession s;

  Future<void> play({
    required String Function(QueueEntry e, int n) plan,
  }) async {
    QueueEntry? acted;
    var n = 0;
    final run = s.run();
    bool needsMe() =>
        s.canNext ||
        s.choices.any((c) => c.sign) ||
        (s.yourTurn && !identical(acted, s.entry));
    for (var g = 0; g < 4000 && s.screen != LessonScreen.end; g++) {
      await vt.runUntil(() => s.screen == LessonScreen.end || needsMe());
      if (s.screen == LessonScreen.end) break;
      if (s.canNext) {
        s.pressNext();
      } else if (s.choices.any((c) => c.sign)) {
        s.touch(s.choices.indexWhere((c) => c.sign));
      } else if (s.yourTurn && !identical(acted, s.entry)) {
        acted = s.entry;
        _act(plan(s.entry!, n));
        n++;
      }
      await vt.settle();
    }
    await vt.runUntil(() => false, limit: 50);
    await run;
  }

  void _act(String what) {
    final it = s.item!;
    switch (it) {
      case CualItem() || HearItem() || MeaningItem() || WhereItem():
        final r = s.choices.indexWhere((c) => c.right);
        if (what == 'r') s.touch(r);
        if (what == 'w') s.touch(r == 0 ? 1 : 0);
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
        break;
    }
  }
}

String _syntheticStoreJson({
  required List<String> words,
  required List<String> stories,
  int earN = 0,
  int due = curseNow - 1000,
}) {
  final db = jsonDecode(seedJson('vacio')) as Map<String, dynamic>;
  final pals = db['palabras'] as Map<String, dynamic>;
  for (var i = 0; i < words.length; i++) {
    pals[words[i]] = {
      'w': words[i],
      'primera': curseNow - 86400000,
      'oida': 1,
      'ear': {
        'etapa': 1,
        'paso': 1,
        'seguidas': 0,
        'fallos': 0,
        'gap': 1,
        'due': due + i,
        'aciertos': <int>[],
        'ultima': 0,
        'aparcada': 0,
        'marca': 0,
        'n': earN,
        'bien': earN,
      },
      'mouth': {
        'etapa': 0,
        'paso': 1,
        'seguidas': 0,
        'fallos': 0,
        'gap': 0,
        'due': 0,
      },
    };
  }
  final cuentos = db['cuentos'] as Map<String, dynamic>;
  for (final s in stories) {
    cuentos[s] = {'n': 1, 'primera': curseNow - 86400000};
  }
  return jsonEncode(db);
}

ReviewPair _pair(String word) => ReviewPair(
  word: word,
  say: 'clip_${word}_0',
  scene: 'frente',
  yes: PictureSpec(cam: const [0, 0, 10, 10]),
  no: PictureSpec(cam: const [1, 1, 10, 10]),
);

void main() {
  test('a) missed HearItem with multiple sentences returns 3 items later in a different sentence, preloaded, unscored, and recorded in LastAsked', () async {
    final b = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
      seed: 3,
      options: const ReviewOptions(only: ['ahora', 'bizcocho', 'para']),
    );
    expect(b.s.queue.first.item, isA<HearItem>());
    final first = b.s.queue.first.item! as HearItem;

    await b.play(plan: (e, n) => n == 0 ? 'w' : 'r');

    final again = b.s.played.where((q) => q.again).toList();
    expect(again, hasLength(1));
    expect(b.s.played.indexOf(again.single), 3);

    final back = again.single.item!;
    expect(back.word, first.word);
    expect(back.clip, isNot(first.clip));
    expect(back.text, isNot(first.text));
    expect(b.clips.preloaded, contains(back.clip));
    expect(b.s.secondAnswers.single.ok, isTrue);

    final earWrites = b.store.calls
        .where(
          (c) => c['op'] == 'responde' && (c['args'] as List)[0] == first.word,
        )
        .toList();
    expect(earWrites, hasLength(1));

    final last = jsonDecode(b.kv.read(LastAsked.key)!) as Map<String, dynamic>;
    expect(last[first.word], back.clip);
  });

  test('b) missed CualItem with multiple cualLines returns 3 items later in a different cualLine with flipped rightPanel, preloaded, unscored', () async {
    final data = RepasoData(
      sentences: [
        RepasoSentence(
          clip: 's_uno_1',
          story: 's1',
          text: 'Uno primero.',
          tokens: const ['uno', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_dos_1',
          story: 's1',
          text: 'Dos primero.',
          tokens: const ['dos', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_tres_1',
          story: 's1',
          text: 'Tres primero.',
          tokens: const ['tres', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_cuatro_1',
          story: 's1',
          text: 'Cuatro primero.',
          tokens: const ['cuatro', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
      ],
      words: [
        RepasoWord(
          word: 'uno',
          place: 'casa',
          scoring: RepasoScoring.cual,
          solo: 'solo_uno',
          sentences: const [0],
          pairLines: [
            RepasoPairLine(clip: 'c_uno_1', text: 'Uno en casa.', story: 's1'),
            RepasoPairLine(clip: 'c_uno_2', text: 'Uno en mesa.', story: 's1'),
          ],
        ),
        RepasoWord(
          word: 'dos',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_dos',
          sentences: const [1],
        ),
        RepasoWord(
          word: 'tres',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_tres',
          sentences: const [2],
        ),
        RepasoWord(
          word: 'cuatro',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_cuatro',
          sentences: const [3],
        ),
      ],
    );
    final course = _LocalCourse(data: data, customPairs: [_pair('uno')]);
    final assets = {
      'uno': const WordPictureAsset(
        word: 'uno',
        yesAsset: 'word_assets/uno_yes.png',
        noAsset: 'word_assets/uno_no.png',
      ),
    };
    final b = _SessionBench(
      data: data,
      course: course,
      storeJson: _syntheticStoreJson(
        words: const ['uno', 'dos', 'tres', 'cuatro'],
        stories: const ['s1'],
      ),
      wordAssets: assets,
    );
    final first = b.s.queue.first.item! as CualItem;
    expect(first.word, 'uno');

    await b.play(plan: (e, n) => n == 0 ? 'w' : 'r');

    final again = b.s.played.where((q) => q.again).toList();
    expect(again, hasLength(1));
    expect(b.s.played.indexOf(again.single), 3);

    final back = again.single.item! as CualItem;
    expect(back.word, 'uno');
    expect(back.clip, isNot(first.clip));
    expect(back.text, isNot(first.text));
    expect(back.rightPanel, 1 - first.rightPanel);
    expect(b.clips.preloaded, contains(back.clip));

    final earWrites = b.store.calls
        .where((c) => c['op'] == 'responde' && (c['args'] as List)[0] == 'uno')
        .toList();
    expect(earWrites, hasLength(1));
  });

  test('c) missed CualItem with only 1 cualLine but another hearSentence returns 3 items later as a HearItem in that sentence', () async {
    final data = RepasoData(
      sentences: [
        RepasoSentence(
          clip: 's_uno_hear',
          story: 's1',
          text: 'Veo uno aqui.',
          tokens: const ['veo', 'uno', 'aqui'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_dos_1',
          story: 's1',
          text: 'Dos primero.',
          tokens: const ['dos', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_tres_1',
          story: 's1',
          text: 'Tres primero.',
          tokens: const ['tres', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_cuatro_1',
          story: 's1',
          text: 'Cuatro primero.',
          tokens: const ['cuatro', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
      ],
      words: [
        RepasoWord(
          word: 'uno',
          place: 'casa',
          scoring: RepasoScoring.cual,
          solo: 'solo_uno',
          sentences: const [0],
          pairLines: [
            RepasoPairLine(
              clip: 'c_uno_only',
              text: 'Uno en casa.',
              story: 's1',
            ),
          ],
        ),
        RepasoWord(
          word: 'dos',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_dos',
          sentences: const [1],
        ),
        RepasoWord(
          word: 'tres',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_tres',
          sentences: const [2],
        ),
        RepasoWord(
          word: 'cuatro',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_cuatro',
          sentences: const [3],
        ),
      ],
    );
    final course = _LocalCourse(data: data, customPairs: [_pair('uno')]);
    final assets = {
      'uno': const WordPictureAsset(
        word: 'uno',
        yesAsset: 'word_assets/uno_yes.png',
        noAsset: 'word_assets/uno_no.png',
      ),
    };
    final b = _SessionBench(
      data: data,
      course: course,
      storeJson: _syntheticStoreJson(
        words: const ['uno', 'dos', 'tres', 'cuatro'],
        stories: const ['s1'],
      ),
      wordAssets: assets,
    );
    final first = b.s.queue.first.item! as CualItem;

    await b.play(plan: (e, n) => n == 0 ? 'w' : 'r');

    final again = b.s.played.where((q) => q.again).single;
    expect(b.s.played.indexOf(again), 3);
    final back = again.item! as HearItem;
    expect(back.word, 'uno');
    expect(back.clip, 's_uno_hear');
    expect(back.clip, isNot(first.clip));
    expect(back.text, isNot(first.text));
  });

  test('d) missed HearItem with only 1 sentence in finished stories (de nada in curso.json) falls back to the same sentence with rearranged tiles, unscored', () async {
    final b = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
      seed: 3,
      options: const ReviewOptions(
        only: ['de nada', 'ahora', 'bizcocho', 'para'],
      ),
    );
    final targetEntry = b.s.queue.firstWhere((q) => q.item?.word == 'de nada');
    final first = targetEntry.item! as HearItem;
    expect(first.word, 'de nada');
    expect(b.s.planner.hasAlternateSentence(first), isFalse);

    final seen = <QueueEntry, List<String>>{};
    await b.play(
      plan: (e, n) {
        if (e.item?.scored ?? false) {
          seen[e] = [for (final c in b.s.choices) c.label];
        }
        return identical(e, targetEntry) ? 'w' : 'r';
      },
    );

    final again = b.s.played.where((q) => q.again).single;
    final back = again.item! as HearItem;
    expect(back.word, 'de nada');
    expect(back.clip, first.clip);
    expect(back.text, first.text);
    expect(seen[again], isNot(seen[targetEntry]));
    expect(b.s.secondAnswers.single.ok, isTrue);
    final earWrites = b.store.calls
        .where(
          (c) => c['op'] == 'responde' && (c['args'] as List)[0] == 'de nada',
        )
        .toList();
    expect(earWrites, hasLength(1));
  });

  test('e) missed CualItem with only 1 sentence total falls back to the same sentence with flipped rightPanel, unscored', () async {
    final data = RepasoData(
      sentences: [
        RepasoSentence(
          clip: 's_dos_1',
          story: 's1',
          text: 'Dos primero.',
          tokens: const ['dos', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
        RepasoSentence(
          clip: 's_tres_1',
          story: 's1',
          text: 'Tres primero.',
          tokens: const ['tres', 'primero'],
          forbidden: const [],
          forHearing: true,
          forBuilding: false,
        ),
      ],
      words: [
        RepasoWord(
          word: 'uno',
          place: 'casa',
          scoring: RepasoScoring.cual,
          solo: 'solo_uno',
          pairLines: [
            RepasoPairLine(
              clip: 'c_uno_only',
              text: 'Uno en casa.',
              story: 's1',
            ),
          ],
        ),
        RepasoWord(
          word: 'dos',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_dos',
          sentences: const [0],
        ),
        RepasoWord(
          word: 'tres',
          place: 'casa',
          scoring: RepasoScoring.queOyes,
          solo: 'solo_tres',
          sentences: const [1],
        ),
      ],
    );
    final course = _LocalCourse(data: data, customPairs: [_pair('uno')]);
    final assets = {
      'uno': const WordPictureAsset(
        word: 'uno',
        yesAsset: 'word_assets/uno_yes.png',
        noAsset: 'word_assets/uno_no.png',
      ),
    };
    final b = _SessionBench(
      data: data,
      course: course,
      storeJson: _syntheticStoreJson(
        words: const ['uno', 'dos', 'tres'],
        stories: const ['s1'],
      ),
      wordAssets: assets,
    );
    final first = b.s.queue.first.item! as CualItem;
    expect(b.s.planner.hasAlternateSentence(first), isFalse);

    await b.play(plan: (e, n) => n == 0 ? 'w' : 'r');

    final again = b.s.played.where((q) => q.again).single;
    final back = again.item! as CualItem;
    expect(back.word, 'uno');
    expect(back.clip, first.clip);
    expect(back.text, first.text);
    expect(back.rightPanel, 1 - first.rightPanel);
    expect(b.s.secondAnswers.single.ok, isTrue);
  });

  test('f) start screen hint honesty across normal and practice sessions', () {
    // All scored items are sentence items with another sentence available -> promises a new sentence.
    final allAlt = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
      options: const ReviewOptions(only: ['ahora', 'bizcocho', 'para']),
    );
    expect(allAlt.s.practice, isFalse);
    expect(allAlt.s.screenLines, contains(RepasoStrings.startHint));
    expect(allAlt.s.screenLines, isNot(contains(RepasoStrings.startHintPlain)));

    // Contains a single-sentence word (de nada) -> plain hint.
    final withSingleSentence = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
      options: const ReviewOptions(only: ['ahora', 'de nada']),
    );
    expect(
      withSingleSentence.s.screenLines,
      contains(RepasoStrings.startHintPlain),
    );
    expect(
      withSingleSentence.s.screenLines.any((l) => l.contains('new sentence')),
      isFalse,
    );

    // Contains a MeaningItem (default curso.json, and gracias alone with n=3).
    final defaultSession = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
    );
    expect(
      defaultSession.s.screenLines,
      contains(RepasoStrings.startHintPlain),
    );
    expect(
      defaultSession.s.screenLines.any((l) => l.contains('new sentence')),
      isFalse,
    );

    final meaningOnly = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: _syntheticStoreJson(
        words: const ['gracias', 'ahora', 'para'],
        stories: const ['la-lluvia'],
        earN: 3,
      ),
      options: const ReviewOptions(only: ['gracias']),
    );
    expect(meaningOnly.s.queue.single.item, isA<MeaningItem>());
    expect(meaningOnly.s.screenLines, contains(RepasoStrings.startHintPlain));
    expect(
      meaningOnly.s.screenLines.any((l) => l.contains('new sentence')),
      isFalse,
    );

    // Practice sessions (now before any due timestamp).
    const practiceNow = 1700000000000;
    final practiceAllAlt = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
      now: practiceNow,
      options: const ReviewOptions(only: ['ahora', 'bizcocho', 'para']),
    );
    expect(practiceAllAlt.s.practice, isTrue);
    expect(
      practiceAllAlt.s.screenLines,
      containsAllInOrder([
        ReviewStrings.extraPracticeNotice,
        RepasoStrings.startHint,
      ]),
    );

    final practiceWithSingle = _SessionBench(
      data: realRepaso,
      course: RepasoTestCourse(),
      storeJson: seedJson('curso'),
      now: practiceNow,
      options: const ReviewOptions(only: ['ahora', 'de nada']),
    );
    expect(practiceWithSingle.s.practice, isTrue);
    expect(
      practiceWithSingle.s.screenLines,
      containsAllInOrder([
        ReviewStrings.extraPracticeNotice,
        RepasoStrings.startHintPlain,
      ]),
    );
    expect(
      practiceWithSingle.s.screenLines.any((l) => l.contains('new sentence')),
      isFalse,
    );
  });
}
