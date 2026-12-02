import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  final baseUtcMs = DateTime.utc(2026, 11, 20, 12, 0).millisecondsSinceEpoch;

  group('Plans & real-clock-only grading', () {
    test('resolveScheduledSlot computes laterToday, tomorrow, recurring', () {
      expect(
        resolveScheduledSlot(
          currentTownDay: 1,
          currentTimeBlock: TownTimeBlock.morning,
          kind: TownPlanKind.laterToday,
        ),
        (townDay: 1, timeBlock: TownTimeBlock.midday),
      );
      expect(
        resolveScheduledSlot(
          currentTownDay: 1,
          currentTimeBlock: TownTimeBlock.night,
          kind: TownPlanKind.laterToday,
        ),
        (townDay: 2, timeBlock: TownTimeBlock.morning),
      );
      expect(
        resolveScheduledSlot(
          currentTownDay: 1,
          currentTimeBlock: TownTimeBlock.afternoon,
          kind: TownPlanKind.tomorrow,
        ),
        (townDay: 2, timeBlock: TownTimeBlock.morning),
      );
      expect(
        resolveScheduledSlot(
          currentTownDay: 3,
          currentTimeBlock: TownTimeBlock.evening,
          kind: TownPlanKind.recurring,
        ),
        (townDay: 4, timeBlock: TownTimeBlock.evening),
      );
    });

    test('in-world plans resolve on arrival/expiry, recurring reschedules, and grading obeys real UTC clock only', () async {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final pack = buildSpanishPack();
      final engine = createTestEngine(clock, progress, pack: pack, seed: 15);

      final planEvents = <TownPlanResolvedEvent>[];
      final sub = engine.events.listen((e) {
        if (e is TownPlanResolvedEvent) planEvents.add(e);
      });
      addTearDown(sub.cancel);

      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday,
      );
      engine.completeStop();
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.lastResolvedPlans.length, 1);
      expect(
        (
          engine.lastResolvedPlans.single.remembered,
          engine.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (true, false),
      );
      expect(progress.answerCalls, isEmpty);

      makeWordDue(progress, clock, 'pan');
      clock.advanceDays(3);
      engine.syncClock();
      progress.clearLogs();

      engine.dispatch(const TravelTo('home'));
      final recurring = engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.recurring,
        timeBlock: TownTimeBlock.morning,
      );
      expect(recurring.townDay, 2);

      engine.dispatch(const SleepAtHome());
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.lastResolvedPlans.length, 1);
      expect(
        (
          engine.lastResolvedPlans.single.remembered,
          engine.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (true, true),
      );
      expect(progress.answerCalls.length, 1);
      expect(
        (progress.answerCalls.single.skill, progress.answerCalls.single.ok),
        (Skill.ear, true),
      );
      expect(
        (
          engine.state.activePlans.length,
          engine.state.activePlans.single.townDay,
        ),
        (1, 3),
      );

      progress.clearLogs();
      engine.dispatch(const TravelTo('home'));
      engine.dispatch(const SleepAtHome());
      engine.completeStop();
      expect(engine.lastResolvedPlans.length, 1);
      expect(
        (
          engine.lastResolvedPlans.single.remembered,
          engine.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (false, false),
      );
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePlans.single.townDay, 4);

      final savedJson = jsonEncode(engine.exportSave().toJson());
      final restored = createTestEngine(
        clock,
        progress,
        pack: pack,
        seed: 15,
        save: TownSave.fromJson(jsonDecode(savedJson) as Map<String, dynamic>),
      );
      expect(restored.exportSave(), engine.exportSave());

      clock.advanceDays(3);
      restored.dispatch(const SleepAtHome());
      restored.completeStop();
      expect(
        (
          restored.lastResolvedPlans.single.remembered,
          restored.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (false, true),
      );
      expect(progress.answerCalls.single.ok, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(planEvents.length, 3);
    });

    test('recurring plan loaded from past day resolves forgotten and reschedules into the future', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final pack = buildSpanishPack();

      TownSave pastRecurringSave(TownTimeBlock block) => testSave(
        clock,
        day: 5,
        plans: [
          TownPlan(
            id: 'plan_1',
            wordId: 'pan',
            buildingId: 'colmado',
            townDay: 1,
            timeBlock: block,
          ),
        ],
        flags: const {
          'world.recurringPlanIds': ['plan_1'],
          'world.nextPlanSeq': 1,
        },
      );

      final engineSame = createTestEngine(
        clock,
        progress,
        pack: pack,
        seed: 16,
        save: pastRecurringSave(TownTimeBlock.morning),
      );
      final resSame = engineSame.resolvePlans();
      expect(
        (
          resSame.length,
          resSame.single.remembered,
          engineSame.state.activePlans.length,
        ),
        (1, false, 1),
      );
      final nextSame = engineSame.state.activePlans.single;
      expect(nextSame.townDay, greaterThanOrEqualTo(5));
      expect(
        (nextSame.townDay, nextSame.timeBlock),
        (6, TownTimeBlock.morning),
      );

      final engineEarlier = createTestEngine(
        clock,
        progress,
        pack: pack,
        seed: 17,
        save: pastRecurringSave(TownTimeBlock.evening),
      );
      final resEarlier = engineEarlier.resolvePlans();
      expect(
        (
          resEarlier.length,
          resEarlier.single.remembered,
          engineEarlier.state.activePlans.length,
        ),
        (1, false, 1),
      );
      final nextEarlier = engineEarlier.state.activePlans.single;
      expect(
        (nextEarlier.townDay, nextEarlier.timeBlock),
        (5, TownTimeBlock.evening),
      );
    });
  });

  group('Quiet mode & A1 vs A2+ bubbles', () {
    test('Quiet mode routes speaking challenges to listening, rejects SubmitSpeech, never grades mouth or sets isFullyLearned', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      progress.markMet('pan');
      progress.answer('pan', Skill.ear, ok: true);
      clock.advanceDays(1);
      progress.answer('pan', Skill.ear, ok: true);
      progress.answer('pan', Skill.mouth, ok: false, intro: true);
      clock.advanceDays(5);
      progress.clearLogs();

      final engine = createTestEngine(clock, progress, seed: 8, quiet: true);
      engine.dispatch(const TravelTo('colmado'));

      expect(
        engine.dispatch(const TapPerson('don_rafa')),
        isA<TownDialogueEvent>(),
      );
      expect(engine.state.activePrompt?.kind, TownPromptKind.listening);
      expect(
        engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['pan']))),
        const TownNoOpEvent(reason: 'quiet_mode_no_speaking'),
      );

      expect(
        (engine.dispatch(
          const TapObject('ta_pan'),
        ) as TownListeningOutcomeEvent).correct,
        isTrue,
      );
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.isFullyLearned('pan'), isFalse);
      expect(
        engine.startSpeakingChallenge(targetWordId: 'sopa').kind,
        TownPromptKind.listening,
      );
    });

    test('A1 strictly forbids Quiet reply bubbles', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final engine = createTestEngine(
        clock,
        progress,
        seed: 9,
        quiet: true,
        interaction: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'don_rafa': [
              TownPromptOption(id: 'q1', label: 'Bien', clipId: 'c_q1'),
              TownPromptOption(id: 'q2', label: 'Gracias', clipId: 'c_q2'),
            ],
          },
        ),
      );
      engine.dispatch(const TravelTo('colmado'));

      expect(
        engine.startQuietBubblePrompt(
          speakerId: 'don_rafa',
          promptText: '¿Cómo estás?',
          options: const [
            TownPromptOption(id: 'q1', label: 'Bien'),
            TownPromptOption(id: 'q2', label: 'Gracias'),
          ],
        ),
        isNull,
      );
      expect(
        engine.dispatch(const TapPerson('don_rafa')),
        isA<TownDialogueEvent>(),
      );
      expect(engine.state.activePrompt, isNull);
      expect(
        engine.dispatch(const SubmitQuietBubble('q1')),
        const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1'),
      );
    });

    test('A2+ Quiet reply bubbles offer 2-3 options, preview on 1st tap, commit on 2nd tap, and give ZERO progress credit', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      progress.setCefr('A2', a1Done: true);

      final engine = createTestEngine(
        clock,
        progress,
        seed: 10,
        quiet: true,
        interaction: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'don_rafa': [
              TownPromptOption(id: 'q1', label: 'Muy bien', clipId: 'c_q1'),
              TownPromptOption(id: 'q2', label: 'Más o menos', clipId: 'c_q2'),
              TownPromptOption(id: 'q3', label: 'Cansado', clipId: 'c_q3'),
            ],
          },
        ),
      );
      engine.dispatch(const TravelTo('colmado'));
      progress.clearLogs();

      expect(
        engine.dispatch(const TapPerson('don_rafa')),
        isA<TownDialogueEvent>(),
      );
      final prompt = engine.state.activePrompt!;
      expect(
        (
          prompt.kind,
          prompt.allowQuietBubbles,
          prompt.options.length,
          prompt.dueWordId,
        ),
        (TownPromptKind.quietChoice, true, 3, null),
      );

      expect(
        tapBubble(engine, 'q1'),
        const TownQuietReplyEvent(
          optionId: 'q1',
          text: 'Muy bien',
          clipId: 'c_q1',
        ),
      );
      expect(engine.isQuietBubbleArmed('q1'), isTrue);
      expect(engine.state.activePrompt, isNotNull);

      expect(
        tapBubble(engine, 'q2'),
        const TownQuietReplyEvent(
          optionId: 'q2',
          text: 'Más o menos',
          clipId: 'c_q2',
        ),
      );
      expect(engine.armedQuietBubbleOptionId, 'q2');
      expect(engine.state.activePrompt, isNotNull);

      expect(
        tapBubble(engine, 'q2'),
        const TownQuietReplyEvent(
          optionId: 'q2',
          text: 'Más o menos',
          clipId: 'c_q2',
        ),
      );
      expect(engine.armedQuietBubbleOptionId, isNull);
      expect(engine.state.activePrompt, isNull);
      expectNoProgressCalls(progress);
    });

    test('TapPerson skips ungradable due items (mouth-only in Quiet, read-only or speaking-ineligible mouth-only in normal) in favor of actionable due items', () {
      final quietClock = MutableClock(baseUtcMs);
      final quietProgress = TestTownProgressStore(quietClock);
      makeMouthDueKeepEarClear(quietProgress, quietClock, 'bollo');
      makeWordDue(quietProgress, quietClock, 'pan', skill: Skill.ear);
      final quietEngine = createTestEngine(
        quietClock,
        quietProgress,
        seed: 41,
        quiet: true,
      )..dispatch(const TravelTo('colmado'));
      expect(
        (tapNpc(quietEngine).dueWordId, quietEngine.state.activePrompt?.kind),
        ('pan', TownPromptKind.listening),
      );

      final readClock = MutableClock(baseUtcMs);
      final readProgress = TestTownProgressStore(readClock);
      readProgress.markMet('bollo');
      readProgress.answer('bollo', Skill.read, ok: true);
      readClock.advanceDays(2);
      makeWordDue(readProgress, readClock, 'pan', skill: Skill.ear);
      final readEngine = createTestEngine(readClock, readProgress, seed: 42)
        ..dispatch(const TravelTo('colmado'));
      expect(
        (tapNpc(readEngine).dueWordId, readEngine.state.activePrompt?.kind),
        ('pan', TownPromptKind.listening),
      );

      final receptiveFirstPack = buildSpanishPack(
        extraItems: {
          'bollo': townTestItem(
            'bollo',
            area: NeedArea.hungry,
            tier: SpeakingTier.receptiveFirst,
            tags: const {'food', 'bakery'},
            core: true,
          ),
        },
      );
      final ineligClock = MutableClock(baseUtcMs);
      final ineligProgress = TestTownProgressStore(ineligClock);
      ineligProgress.markMet('bollo');
      ineligProgress.answer('bollo', Skill.mouth, ok: false, intro: true);
      makeWordDue(ineligProgress, ineligClock, 'pan', skill: Skill.ear);
      final ineligEngine = createTestEngine(
        ineligClock,
        ineligProgress,
        pack: receptiveFirstPack,
        seed: 43,
      )..dispatch(const TravelTo('colmado'));

      expect(
        isWordDueInProgress(
          ineligProgress,
          receptiveFirstPack,
          'bollo',
          atMs: ineligClock.nowMs(),
          skill: Skill.mouth,
        ),
        isTrue,
      );
      expect(ineligEngine.isItemEligibleForSpeaking('bollo'), isFalse);
      expect(
        (tapNpc(ineligEngine).dueWordId, ineligEngine.state.activePrompt?.kind),
        ('pan', TownPromptKind.listening),
      );
    });
  });
}
