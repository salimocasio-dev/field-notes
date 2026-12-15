import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

const _idFlag = 'world.externalLearningOutcomeIdsToday';
const _savedCompletionFlag = 'world.savedWordCompletedToday';

void _addSavedWord(TestProgress progress, TestClock clock, String word) {
  progress.addAddedWord(
    AddedWord(
      word: word,
      meaning: 'translation only',
      sentence: 'an example sentence',
      addedAt: clock.nowMs(),
    ),
  );
}

void main() {
  test('external outcomes are unique per ID across Town sleep and reload', () {
    final (:engine, :progress, :clock) = mkEnv(utcOffset: Duration.zero);
    final at = clock.nowMs();
    expect(
      engine.recordLearningOutcome(
        outcomeId: 'z-ear',
        occurredAtMs: at,
        wordId: 'pan',
        skill: Skill.ear,
        ok: true,
      ),
      isTrue,
    );
    expect(
      engine.recordLearningOutcome(
        outcomeId: 'a-read',
        occurredAtMs: at,
        wordId: 'pan',
        skill: Skill.read,
        ok: true,
      ),
      isTrue,
    );

    engine.dispatch(const SleepAtHome());
    final exported = engine.exportSave();
    expect(exported.worldFlags[_idFlag], ['a-read', 'z-ear']);
    final reloaded = mkEngine(
      clock,
      progress,
      save: TownSave.fromJson(exported.toJson()),
      utcOffset: Duration.zero,
    );
    expect(
      reloaded.recordLearningOutcome(
        outcomeId: 'z-ear',
        occurredAtMs: at,
        wordId: 'pan',
        skill: Skill.mouth,
        ok: false,
      ),
      isFalse,
    );
    expect(
      reloaded.recordLearningOutcome(
        outcomeId: 'new-ear-attempt',
        occurredAtMs: at,
        wordId: 'pan',
        skill: Skill.ear,
        ok: true,
      ),
      isTrue,
    );
    expect(progress.answerCalls, [
      (word: 'pan', skill: Skill.ear, ok: true),
      (word: 'pan', skill: Skill.read, ok: true),
      (word: 'pan', skill: Skill.ear, ok: true),
    ]);
    expect(progress.word('pan')?.ear.bien, 1);
    expect(progress.word('pan')?.read?.bien, 1);
  });

  test(
    'real local midnight expires replay keys and rejects stale outcomes',
    () {
      const offset = Duration(hours: 2);
      final at = DateTime.utc(2026, 11, 20, 21, 59).millisecondsSinceEpoch;
      final clock = TestClock(at);
      final progress = TestProgress(clock, utcOffset: offset);
      final engine = mkEngine(clock, progress, utcOffset: offset);
      _addSavedWord(progress, clock, 'agua fresca');

      bool record(int occurredAtMs, {String id = 'quest-447'}) =>
          engine.recordLearningOutcome(
            outcomeId: id,
            occurredAtMs: occurredAtMs,
            wordId: 'agua fresca',
            skill: Skill.ear,
            ok: true,
          );

      expect(record(at, id: '   '), isFalse);
      expect(record(at + 1), isFalse);
      expect(record(-9007199254740991), isFalse);
      expect(record(at), isTrue);
      expect(progress.streak, 1);

      clock.advanceMs(const Duration(minutes: 1).inMilliseconds);
      expect(engine.exportSave().worldFlags[_idFlag], isEmpty);
      expect(engine.exportSave().worldFlags[_savedCompletionFlag], isFalse);
      expect(record(at), isFalse);
      expect(record(at, id: 'unseen-but-stale'), isFalse);
      expect(engine.lastRealDayUtc, '2026-11-21');
      expect(engine.dailyNeedsMet, isFalse);
      expect(engine.exportSave().worldFlags[_idFlag], isEmpty);
      expect(record(clock.nowMs(), id: 'quest-448'), isTrue);
      expect(progress.streak, 2);
      expect(progress.answerCalls, hasLength(2));
    },
  );

  test('old saves and malformed ID entries load safely', () {
    final (:engine, :progress, :clock) = mkEnv();
    final save = engine.exportSave();
    engine.loadSave(
      TownSave.fromJson({
        ...save.toJson(),
        'worldFlags': {
          _idFlag: ['reserved', 'reserved', 12, null, ' '],
          _savedCompletionFlag: 'true',
        },
      }),
    );
    expect(engine.exportSave().worldFlags[_idFlag], ['reserved']);
    expect(engine.dailyNeedsMet, isFalse);
    engine.loadSave(mkSave(clock));
    expect(engine.exportSave().worldFlags[_idFlag], isEmpty);
    expect(progress.answerCalls, isEmpty);
  });

  test(
    'external validation rejects unknown, closed-mouth, and Quiet targets',
    () {
      final (:engine, :progress, :clock) = mkEnv();
      _addSavedWord(progress, clock, 'agua fresca');

      bool record(String word, Skill skill, {String id = 'outcome'}) =>
          engine.recordLearningOutcome(
            outcomeId: id,
            occurredAtMs: clock.nowMs(),
            wordId: word,
            skill: skill,
            ok: true,
          );

      expect(record('unsaved target', Skill.ear), isFalse);
      expect(record('AGUA FRESCA', Skill.mouth), isFalse);
      engine.setQuietMode(true);
      expect(record('pan', Skill.mouth), isFalse);
      expect(progress.answerCalls, isEmpty);
      expect(progress.markMetCalls, isEmpty);
      expect(engine.exportSave().worldFlags[_idFlag], isEmpty);

      // Shared progress can unlock the skill independently of Town.
      progress.answer('agua fresca', Skill.mouth, ok: true);
      expect(
        engine.eligibleSkillsFor('  AGUA   FRESCA '),
        Skill.values.toSet(),
      );
      expect(record('agua fresca', Skill.mouth), isFalse);
      engine.setQuietMode(false);
      expect(record('  AGUA   FRESCA ', Skill.mouth), isTrue);
      expect(progress.answerCalls.last.word, 'agua fresca');
      expect(progress.word('  AGUA   FRESCA '), isNull);
    },
  );

  test('listening retries cannot regrade and a new challenge can', () {
    final (:engine, :progress, clock: _) = mkEnv();
    for (var attempt = 0; attempt < 2; attempt++) {
      engine.startListeningChallenge(
        targetWordId: 'pan',
        optionItemIds: ['pan', 'pollo', 'sopa'],
      );
      engine.dispatch(const SubmitListeningPick('pollo'));
      engine.dispatch(const SubmitListeningPick('pollo'));
      engine.dispatch(const SubmitListeningPick('pan'));
      engine.dispatch(const SubmitListeningPick('pan'));
    }
    expect(
      progress.answerCalls,
      List.filled(2, (word: 'pan', skill: Skill.ear, ok: false)),
    );
  });

  test('saved speech accepts surface and explicit phrases through retries', () {
    final (:engine, :progress, :clock) = mkEnv(
      pack: esPack(
        extraItems: {
          'fresh_water_pitcher': tItem(
            'fresh_water_pitcher',
            lemma: 'agua fresca de limón',
          ),
        },
      ),
    );
    const key = 'agua fresca';
    _addSavedWord(progress, clock, key);
    progress.answer(key, Skill.mouth, ok: true);
    progress.clearLogs();
    expect(engine.isItemEligibleForSpeaking(' AGUA   FRESCA '), isTrue);

    const target = '   AGUA   FRESCA  ';
    engine.startSpeakingChallenge(
      targetWordId: target,
      sceneItemIds: ['fresh_water_pitcher', 'pan', 'unknown scene item'],
      acceptedPhrases: ['  Échame   agua  ', '', '!?'],
    );
    for (final alternatives in [
      ['translation only'],
      ['an example sentence'],
      ['unknown scene item', 'agua fresca'],
      ['preagua frescamente'],
    ]) {
      expect(
        say(engine, alternatives).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
    }
    expect(
      say(engine, ['agua fresca'], confidence: 0.1).kind,
      TownSpeechOutcomeKind.unrecognized,
    );
    expect(
      say(engine, ['agua fresca'], error: 'network').kind,
      TownSpeechOutcomeKind.unrecognized,
    );

    final wrong = say(engine, ['agua fresca de limón']);
    expect(wrong.kind, TownSpeechOutcomeKind.wrongValidItem);
    expect(wrong.matchedItemId, 'fresh_water_pitcher');
    expect(engine.retrySpeakingPrompt(), isA<TownDialogueEvent>());
    expect(progress.answerCalls, isEmpty);
    expect(progress.streak, 0);
    expect(say(engine, ['¡Échame agua!']).kind, TownSpeechOutcomeKind.accepted);
    expect(
      engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['Échame agua'])),
      ),
      isA<TownNoOpEvent>(),
    );
    engine.startSpeakingChallenge(targetWordId: target, sceneItemIds: ['pan']);
    expect(
      say(engine, ['Quiero agua fresca']).kind,
      TownSpeechOutcomeKind.accepted,
    );
    expect(
      progress.answerCalls,
      List.filled(2, (word: key, skill: Skill.mouth, ok: true)),
    );
    expect(progress.streak, 1);
  });

  test('saved accents stay distinct in the one-due-word guard', () {
    final clock = TestClock();
    final progress = TestProgress(clock);
    final pack = esPack(
      extraItems: {'potato': tItem('potato', lemma: 'papa')},
      rules: [
        tRule(
          'two_due',
          'A line with two due words',
          dueWordSlot: 'item',
          criteria: const {
            'event': 'prompt',
            'lineWordIds': [' PAPÁ '],
          },
        ),
      ],
    );
    _addSavedWord(progress, clock, 'papá');
    _addSavedWord(progress, clock, 'potato');
    expect(canonicalProgressKey(progress, pack, 'potato'), 'papa');
    expect(canonicalProgressKey(progress, pack, ' PAPÁ '), 'papá');
    expect(canonicalProgressKey(progress, pack, ' unknown '), ' unknown ');
    expect(
      () => assertGradedLineMaxOneDueWord(
        pack: pack,
        progress: progress,
        atMs: clock.nowMs(),
        targetWordId: 'potato',
        lineWordIds: [' PAPÁ '],
      ),
      throwsA(isA<TownDueWordGuardError>()),
    );
    expect(
      () => assertGradedLineMaxOneDueWord(
        pack: pack,
        progress: progress,
        atMs: clock.nowMs(),
        targetWordId: 'papá',
        dueWordIds: ['  PAPÁ '],
        lineWordIds: [' PAPÁ '],
      ),
      returnsNormally,
    );

    dueWord(progress, clock, 'papa');
    final prompt = mkEngine(
      clock,
      progress,
      pack: pack,
    ).startSpeakingChallenge(targetWordId: 'potato');
    expect(prompt.text, 'papa');
  });

  test(
    'confirmed wrong saved-word speech grades once without streak credit',
    () {
      final (:engine, :progress, :clock) = mkEnv();
      _addSavedWord(progress, clock, 'agua fresca');
      engine.startSpeakingChallenge(
        targetWordId: ' AGUA   FRESCA ',
        sceneItemIds: ['pan'],
      );
      expect(say(engine, ['pan']).kind, TownSpeechOutcomeKind.wrongValidItem);
      expect(progress.answerCalls, isEmpty);
      expect(engine.confirmWrongSpokenItem(), isA<TownSpeechOutcomeEvent>());
      expect(engine.confirmWrongSpokenItem(), isA<TownNoOpEvent>());
      expect(progress.answerCalls, [
        (word: 'agua fresca', skill: Skill.mouth, ok: false),
      ]);
      expect(progress.markMetCalls, ['agua fresca']);
      expect(engine.newWordsMetToday, 0);
      expect(engine.dailyNeedsMet, isFalse);
      expect(progress.streak, 0);
    },
  );

  test('introducing a saved word grants no streak or new Town word credit', () {
    final (:engine, :progress, :clock) = mkEnv();
    _addSavedWord(progress, clock, 'agua fresca');
    engine.recordWordMet('  AGUA   FRESCA ');
    expect(progress.markMetCalls, ['agua fresca']);
    expect(progress.answerCalls, isEmpty);
    expect(engine.newWordsMetToday, 0);
    expect(engine.dailyNeedsMet, isFalse);
    expect(progress.streak, 0);
  });

  test(
    'a due saved-word plan credits the shared streak without an introduction',
    () {
      final (:engine, :progress, :clock) = mkEnv();
      _addSavedWord(progress, clock, 'agua fresca');
      engine.schedulePlan(wordId: ' AGUA   FRESCA ', buildingId: 'home');
      engine.schedulePlan(wordId: 'agua fresca', buildingId: 'home');
      final events = engine.resolvePlans();
      expect(events.map((event) => event.gradedOnRealClock), [true, false]);
      expect(progress.answerCalls, [
        (word: 'agua fresca', skill: Skill.ear, ok: true),
      ]);
      expect(progress.markMetCalls, ['agua fresca']);
      expect(engine.dailyNeedsMet, isTrue);
      expect(engine.newWordsMetToday, 0);
      expect(engine.needsClearedToday, 0);
      expect(progress.streak, 1);
    },
  );

  test('an expired saved plan only grades the miss', () {
    final (:engine, :progress, :clock) = mkEnv();
    _addSavedWord(progress, clock, 'agua fresca');
    engine.schedulePlan(wordId: 'agua fresca', buildingId: 'colmado');
    engine.completeStop(countsAsNeed: false);
    final event = engine.lastResolvedPlans.single;
    expect(event.remembered, isFalse);
    expect(event.gradedOnRealClock, isTrue);
    expect(progress.answerCalls, [
      (word: 'agua fresca', skill: Skill.ear, ok: false),
    ]);
    expect(progress.markMetCalls, isEmpty);
    expect(engine.dailyNeedsMet, isFalse);
    expect(progress.streak, 0);
  });
}
