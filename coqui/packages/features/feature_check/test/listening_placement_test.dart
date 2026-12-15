import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/feature_check.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_level_check.dart';

void main() {
  for (final (level, stage, expected) in [
    (CheckLevel.a1, CheckLevel.a2, ['first']),
    (CheckLevel.a2, CheckLevel.b1, ['first', 'next']),
    (CheckLevel.b1, CheckLevel.b2, ['first', 'next', 'third']),
  ]) {
    test('$level in all four skills seeds vocabulary through $level', () {
      final progress = _SpreadProgress();
      final store = _store(progress, townPack: _tieredPack());

      _complete(store, level);

      expect(store.placementStage, stage);
      expect(progress.batches.single, expected);
      for (final key in expected) {
        final word = progress.word(key)!;
        expect(word.ear.presunta, 1);
        expect(word.ear.bien, 0);
        expect(word.mouth.isUntouched, isTrue);
        expect(word.read, isNull);
        expect(progress.isFullyLearned(key), isFalse);
      }
    });
  }

  test('last skill can be speaking and listening can exceed placement', () {
    final progress = _SpreadProgress();
    final store = _store(progress, townPack: _tieredPack());
    store.saveResult(_result(CheckSkill.listening, CheckLevel.b1));
    store.saveResult(_result(CheckSkill.reading, CheckLevel.a2));
    store.saveResult(_result(CheckSkill.writing, CheckLevel.a2));
    store.saveInProgress(
      SkillCheckInProgress(
        skill: CheckSkill.speaking,
        testId: 'sample',
        taskIndex: 0,
        startedAtMs: 1,
        updatedAtMs: 2,
      ),
    );
    expect(progress.batches, isEmpty);
    expect(store.placementStage, isNull);

    store.saveResult(_result(CheckSkill.speaking, CheckLevel.belowA1));

    expect(store.placementStage, CheckLevel.a1);
    expect(progress.batches.single, ['first', 'next', 'third']);
    expect(progress.skillsAtSpread, hasLength(4));
    expect(progress.skillsAtSpread[CheckSkill.speaking], CheckLevel.belowA1);
    expect(progress.hadSpeakingSessionAtSpread, isFalse);
  });

  test(
    'below A1 listening stays empty even when other skills are stronger',
    () {
      final progress = _SpreadProgress();
      final store = _store(progress, townPack: _tieredPack());

      _complete(store, CheckLevel.belowA1, otherSkills: CheckLevel.b2);

      expect(progress.batches, isEmpty);
      expect(store.hasPresumedListeningWords, isFalse);
    },
  );

  test('canonical keys use pack levels before unlevelled course words', () {
    final pack = _pack([
      _item('high-duplicate-id', 'Side Table', CefrLevel.b2),
      _item('high-only-id', 'High Only', CefrLevel.b1),
      _item('low-duplicate-id', ' side  TABLE ', CefrLevel.a1),
      _item('same-level-id', 'side table', CefrLevel.a1),
      _item('blank-id', '  ', CefrLevel.a1),
    ]);
    final progress = _SpreadProgress();
    final store = _store(
      progress,
      course: _Course(
        reviewWords: ['HIGH ONLY', 'side table', 'from review'],
        pairWords: [' Side  TABLE ', 'from pair'],
        checkWords: ['from review', 'from check', '  '],
      ),
      townPack: pack,
    );

    _complete(store, CheckLevel.a1);

    expect(progress.batches.single, [
      'side table',
      'from review',
      'from pair',
      'from check',
    ]);
    expect(progress.word('a synonym'), isNull);
    expect(progress.word('low-duplicate-id'), isNull);
    expect(progress.word('high only'), isNull);
  });

  test('without a pack the legacy A1 review lists supply the words', () {
    final progress = _SpreadProgress();
    final store = _store(
      progress,
      course: _Course(
        reviewWords: [' Review  Word '],
        pairWords: ['Pair Word'],
        checkWords: ['CHECK WORD', 'review word'],
      ),
    );

    _complete(store, CheckLevel.a1);

    expect(progress.batches.single, ['review word', 'pair word', 'check word']);
  });

  test('ignores a foreign-language pack and can use native course words', () {
    final progress = _SpreadProgress();
    final store = _store(
      progress,
      course: _Course(reviewWords: ['native']),
      townPack: _pack([
        _item('foreign-id', 'foreign', CefrLevel.a1),
      ], language: arabicTestLanguage),
    );

    _complete(store, CheckLevel.b1);

    expect(progress.batches.single, ['native']);
  });

  test('skips a progress store for another language', () {
    final progress = _SpreadProgress(language: arabicTestLanguage);
    final store = _store(progress, townPack: _tieredPack());

    _complete(store, CheckLevel.b1);

    expect(progress.batches, isEmpty);
  });

  test('skips a completed check with an empty word pool', () {
    final progress = _SpreadProgress();
    final rng = FakeRng();
    final store = _store(progress, rng: rng);

    _complete(store, CheckLevel.b1);

    expect(progress.batches, isEmpty);
    expect(rng.draws, 0);
  });

  test('protects ear evidence and keeps read and mouth evidence intact', () {
    final progress = _SpreadProgress();
    final otherSkillsOnly = WordRecord(
      w: 'other skills',
      primera: 30,
      oida: 2,
      read: SkillRecord(n: 3, bien: 2, due: 50),
      mouth: SkillRecord(n: 2, bien: 1, due: 60),
    );
    final protected = [
      WordRecord(w: 'right', primera: 1, ear: SkillRecord(n: 1, bien: 1)),
      WordRecord(w: 'wrong', primera: 1, ear: SkillRecord(n: 1, fallos: 1)),
      WordRecord(w: 'scheduled', primera: 1, ear: SkillRecord(due: 42)),
      WordRecord(w: 'presumed', primera: 1, ear: SkillRecord(presunta: 1)),
      WordRecord(w: ' MIXED  Case ', primera: 1, ear: SkillRecord(n: 1)),
      WordRecord(w: 'Older Untouched', primera: 1),
    ];
    for (final word in [...protected, otherSkillsOnly]) {
      progress.put(word);
    }
    progress.markMet('pending');
    final store = _store(
      progress,
      course: _Course(
        reviewWords: [
          for (final word in protected) wordProgressKey(word.w),
          'pending',
          'other skills',
          'new',
        ],
      ),
    );

    _complete(store, CheckLevel.a1);

    expect(progress.batches.single, ['other skills', 'new']);
    for (final word in protected) {
      expect(progress.word(word.w)!.toJson(), word.toJson());
    }
    expect(progress.needsSessionRecheck('pending'), isTrue);
    expect(progress.word('pending')!.ear.isUntouched, isTrue);
    expect(progress.word('mixed case'), isNull);
    expect(progress.word('older untouched'), isNull);
    final placed = progress.word('other skills')!;
    expect(placed.ear.presunta, 1);
    expect(placed.oida, otherSkillsOnly.oida);
    expect(placed.primera, otherSkillsOnly.primera);
    expect(placed.read!.toJson(), otherSkillsOnly.read!.toJson());
    expect(placed.mouth.toJson(), otherSkillsOnly.mouth.toJson());
  });

  test(
    'lower and equal retakes keep dates, higher listening adds new words',
    () {
      final progress = _SpreadProgress();
      final rng = FakeRng();
      final store = _store(progress, townPack: _tieredPack(), rng: rng);
      _complete(store, CheckLevel.a2);
      final dates = [
        progress.word('first')!.ear.due,
        progress.word('next')!.ear.due,
      ];
      (progress.clock as FakeClock).advance(const Duration(days: 7));

      final lower = store.saveResult(
        _result(CheckSkill.listening, CheckLevel.a1),
      );
      store.saveResult(_result(CheckSkill.listening, CheckLevel.a2));
      store.saveResult(_result(CheckSkill.reading, CheckLevel.b2));
      expect(lower.kept.level, CheckLevel.a2);
      expect(progress.batches, hasLength(1));
      expect(rng.draws, 2);

      final higher = store.saveResult(
        _result(CheckSkill.listening, CheckLevel.b1),
      );

      expect(higher.improved, isTrue);
      expect(progress.batches.last, ['third']);
      expect(progress.batches, hasLength(2));
      expect(rng.draws, 3);
      expect([
        progress.word('first')!.ear.due,
        progress.word('next')!.ear.due,
      ], dates);
    },
  );

  test('forwards the injected RNG and spreads through 14 and 60 days', () {
    final progress = _SpreadProgress();
    final rng = _EndpointRng();
    final store = _store(progress, townPack: _tieredPack(), rng: rng);

    _complete(store, CheckLevel.a2);

    expect(progress.spreadRng, same(rng));
    expect((progress.minDays, progress.maxDays), (14, 60));
    expect(rng.draws, 2);
    final now = progress.clock.nowMs();
    expect(progress.word('first')!.ear.due, now + _days(14));
    expect(progress.word('next')!.ear.due, now + _days(60));
  });

  for (final (name, replaceServices, listeningLevel) in [
    ('uses initial services', false, CheckLevel.a2),
    ('uses replacement services', true, CheckLevel.a2),
    ('omits the note below A1 listening', false, CheckLevel.belowA1),
  ]) {
    testWidgets('Writing completion $name', (tester) async {
      final inactive = _SpreadProgress();
      final inactiveRng = FakeRng();
      final progress = _SpreadProgress();
      final rng = FakeRng();
      progress.saveSkillCheckResult(
        _result(CheckSkill.listening, listeningLevel),
      );
      progress.saveSkillCheckResult(_result(CheckSkill.reading, CheckLevel.b1));
      progress.saveSkillCheckResult(
        _result(CheckSkill.speaking, CheckLevel.a1),
      );
      final writing = buildTestLevelCheck().paperFor(CheckSkill.writing)!;
      final module = CheckModule(
        levelCheck: CheckTest(
          id: 'placement-test',
          kind: CheckKind.levelCheck,
          papers: [writing],
        ),
      );
      Future<void> pumpWith(Services services) => tester.pumpWidget(
        FeatureDevApp(
          module: module,
          services: services,
          route: const LevelCheckRoute(),
        ),
      );
      final active = fakeServices(
        progress: progress,
        course: _Course(reviewWords: ['active course']),
        townPack: _tieredPack(),
        rng: rng,
      );
      if (replaceServices) {
        await pumpWith(
          fakeServices(
            progress: inactive,
            course: _Course(reviewWords: ['inactive course']),
            townPack: _pack([
              _item('inactive-id', 'inactive pack', CefrLevel.a1),
            ]),
            rng: inactiveRng,
          ),
        );
      }
      await pumpWith(active);

      await _tap(tester, 'skill-card-writing');
      await tester.enterText(
        find.byKey(const Key('writing-input')),
        'Hello Daniel, welcome! There is a bakery on the corner and a park nearby.',
      );
      await tester.pump();
      await _tap(tester, 'writing-finish');
      await _tap(tester, 'writing-finish-confirm');
      await _tap(tester, 'check-end-primary');

      expect(progress.skillCheckResults, hasLength(4));
      expect(inactive.batches, isEmpty);
      expect(inactiveRng.draws, 0);
      if (listeningLevel.isStage) {
        expect(progress.batches.single, ['first', 'next', 'active course']);
        expect(progress.spreadRng, same(rng));
        expect(find.text(CheckWording.knownWordsNote), findsOneWidget);
      } else {
        expect(progress.batches, isEmpty);
        expect(rng.draws, 0);
        expect(find.text(CheckWording.knownWordsNote), findsNothing);
      }
    });
  }
}

int _days(int days) => Duration(days: days).inMilliseconds;

Future<void> _tap(WidgetTester tester, String key) async {
  final button = find.byKey(Key(key));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

SkillCheckResult _result(CheckSkill skill, CheckLevel level) =>
    SkillCheckResult(
      skill: skill,
      level: level,
      points: 50,
      completedAtMs: 1000,
    );

void _complete(
  CheckStateStore store,
  CheckLevel listening, {
  CheckLevel? otherSkills,
}) {
  for (final skill in CheckSkill.values) {
    store.saveResult(
      _result(
        skill,
        skill == CheckSkill.listening ? listening : (otherSkills ?? listening),
      ),
    );
  }
}

CheckStateStore _store(
  ProgressStore progress, {
  CourseCatalog? course,
  TownPack? townPack,
  Rng? rng,
}) => CheckStateStore(
  progress: progress,
  fallbackStorage: FakeKeyValueStore(),
  course: course ?? _Course(),
  townPack: townPack,
  rng: rng ?? FakeRng(),
);

FakeTownPack _tieredPack() => _pack([
  _item('one', 'first', CefrLevel.a1),
  _item('two', 'next', CefrLevel.a2),
  _item('three', 'third', CefrLevel.b1),
  _item('four', 'fourth', CefrLevel.b2),
]);

FakeTownPack _pack(List<TownItem> items, {Language? language}) => FakeTownPack(
  language: language,
  items: {for (final item in items) item.id: item},
);

TownItem _item(String id, String lemma, CefrLevel level) => TownItem(
  id: id,
  lemma: lemma,
  kind: ItemKind.word,
  level: level,
  synonyms: const ['a synonym'],
);

class _Course extends FakeCourseCatalog {
  _Course({
    List<String> reviewWords = const [],
    List<String> pairWords = const [],
    List<String> checkWords = const [],
  }) : pairs = [
         for (final word in pairWords)
           ReviewPair(
             word: word,
             say: '',
             scene: '',
             yes: PictureSpec(cam: []),
             no: PictureSpec(cam: []),
           ),
       ],
       levelItems = [
         for (final word in checkWords)
           LevelItem(word: word, step: 1, pictures: []),
       ],
       super(
         repaso: RepasoData(
           sentences: [],
           words: [
             for (final word in reviewWords)
               RepasoWord(word: word, place: '', scoring: RepasoScoring.cual),
           ],
         ),
       );

  @override
  final List<ReviewPair> pairs;

  @override
  final List<LevelItem> levelItems;
}

class _EndpointRng implements Rng {
  int draws = 0;

  @override
  double next() => const [0.0, 0.999999][draws++];
}

class _SpreadProgress extends FakeProgressStore implements TownProgressStore {
  _SpreadProgress({super.language});

  final batches = <List<String>>[];
  final _pending = <String>{};
  final _met = <String>{};
  int? minDays;
  int? maxDays;
  Rng? spreadRng;
  Map<CheckSkill, CheckLevel> skillsAtSpread = {};
  bool? hadSpeakingSessionAtSpread;

  @override
  bool isMet(String word) => _met.contains(word);

  @override
  bool needsSessionRecheck(String word) => _pending.contains(word);

  @override
  void markMet(String w) {
    if (!_met.add(w)) return;
    _pending.add(w);
    if (word(w) == null) put(WordRecord(w: w, primera: clock.nowMs()));
  }

  @override
  bool isFullyLearned(String w) => (word(w)?.mouth.bien ?? 0) > 0;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {
    expect(stories, isEmpty);
    expect(log, isEmpty);
    skillsAtSpread = skillCheckResults.map(
      (skill, result) => MapEntry(skill, result.level),
    );
    hadSpeakingSessionAtSpread =
        skillCheckInProgress(CheckSkill.speaking) != null;
    batches.add(List.of(words));
    spreadRng = rng;
    this.minDays = minDays;
    this.maxDays = maxDays;
    final now = clock.nowMs();
    for (final key in words) {
      final record = word(key) ?? WordRecord(w: key, primera: now);
      final days = minDays + (rng.next() * (maxDays - minDays + 1)).floor();
      record.ear = SkillRecord(
        etapa: 3,
        paso: 2,
        presunta: 1,
        gap: days.toDouble(),
        due: now + _days(days),
      );
      _met.add(key);
      _pending.remove(key);
      put(record);
    }
  }
}
