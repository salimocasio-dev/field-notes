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
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(15),
      );
      addTearDown(engine.dispose);

      final planEvents = <TownPlanResolvedEvent>[];
      final sub = engine.events.listen((e) {
        if (e is TownPlanResolvedEvent) planEvents.add(e);
      });
      addTearDown(sub.cancel);

      // 1. Word NOT due on real clock -> plays out in-world, gradedOnRealClock: false.
      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday, // day 1 midday
      );
      engine.completeStop(); // day 1 midday at home (still not at colmado)
      engine.dispatch(
        const TravelTo('colmado'),
      ); // arrives at colmado day 1 midday
      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isTrue);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isFalse);
      expect(progress.answerCalls, isEmpty);

      // 2. Make 'pan' due on real clock from an earlier UTC day; schedule recurring plan for tomorrow morning.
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

      // Sleep to Town day 2 morning (still same real UTC day!), travel to colmado -> remembered & graded!
      engine.dispatch(const SleepAtHome());
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.lastResolvedPlans.length, 1);
      final firstResolution = engine.lastResolvedPlans.single;
      expect(firstResolution.remembered, isTrue);
      expect(firstResolution.gradedOnRealClock, isTrue);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.answerCalls.single.ok, isTrue);
      // Recurring plan automatically rescheduled for Town day 3 morning.
      expect(engine.state.activePlans.length, 1);
      expect(engine.state.activePlans.single.townDay, 3);

      // 3. Second Town day on SAME real UTC day: miss recurring plan -> zero extra penalty!
      progress.clearLogs();
      engine.dispatch(const TravelTo('home'));
      engine.dispatch(const SleepAtHome()); // Town day 3 morning at home
      engine.completeStop(); // Town day 3 midday at home -> expires colmado morning plan
      expect(engine.lastResolvedPlans.length, 1);
      expect(engine.lastResolvedPlans.single.remembered, isFalse);
      expect(engine.lastResolvedPlans.single.gradedOnRealClock, isFalse);
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePlans.single.townDay, 4);

      // 4. Save/load round-trip preserves activePlans & recurring IDs & graded today state.
      final savedJson = jsonEncode(engine.exportSave().toJson());
      final restored = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(15),
        initialSave: TownSave.fromJson(
          jsonDecode(savedJson) as Map<String, dynamic>,
        ),
      );
      addTearDown(restored.dispose);
      expect(restored.exportSave(), engine.exportSave());

      // 5. Advance real UTC clock by 3 days so 'pan' is due again -> miss on real clock grades false!
      clock.advanceDays(3);
      restored.dispatch(const SleepAtHome()); // Town day 4 morning
      restored
          .completeStop(); // Town day 4 midday -> expires colmado morning plan
      expect(restored.lastResolvedPlans.single.remembered, isFalse);
      expect(restored.lastResolvedPlans.single.gradedOnRealClock, isTrue);
      expect(progress.answerCalls.single.ok, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(planEvents.length, 3);
    });

    test('recurring plan loaded from past day resolves forgotten and reschedules into the future', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final pack = buildSpanishPack();

      // Past recurring plan (townDay 1 morning) loaded on townDay 5 morning -> schedules townDay 6 morning.
      final engineSameBlock = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(16),
        initialSave: TownSave(
          townDay: 5,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'home',
          currentRoomId: 'home_room',
          money: 0,
          slumpLevel: 0,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
          activePlans: const [
            TownPlan(
              id: 'plan_1',
              wordId: 'pan',
              buildingId: 'colmado',
              townDay: 1,
              timeBlock: TownTimeBlock.morning,
            ),
          ],
          worldFlags: const {
            'world.recurringPlanIds': ['plan_1'],
            'world.nextPlanSeq': 1,
          },
        ),
      );
      addTearDown(engineSameBlock.dispose);

      final resolvedSameBlock = engineSameBlock.resolvePlans();
      expect(resolvedSameBlock.length, 1);
      expect(resolvedSameBlock.single.remembered, isFalse);
      expect(engineSameBlock.state.activePlans.length, 1);
      final nextSameBlock = engineSameBlock.state.activePlans.single;
      expect(nextSameBlock.townDay, greaterThanOrEqualTo(5));
      expect(nextSameBlock.townDay, 6);
      expect(nextSameBlock.timeBlock, TownTimeBlock.morning);

      // Past recurring plan (townDay 1 evening) loaded on townDay 5 morning -> schedules townDay 5 evening.
      final engineEarlierBlock = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(17),
        initialSave: TownSave(
          townDay: 5,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'home',
          currentRoomId: 'home_room',
          money: 0,
          slumpLevel: 0,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
          activePlans: const [
            TownPlan(
              id: 'plan_1',
              wordId: 'pan',
              buildingId: 'colmado',
              townDay: 1,
              timeBlock: TownTimeBlock.evening,
            ),
          ],
          worldFlags: const {
            'world.recurringPlanIds': ['plan_1'],
            'world.nextPlanSeq': 1,
          },
        ),
      );
      addTearDown(engineEarlierBlock.dispose);

      final resolvedEarlierBlock = engineEarlierBlock.resolvePlans();
      expect(resolvedEarlierBlock.length, 1);
      expect(resolvedEarlierBlock.single.remembered, isFalse);
      expect(engineEarlierBlock.state.activePlans.length, 1);
      final nextEarlierBlock = engineEarlierBlock.state.activePlans.single;
      expect(nextEarlierBlock.townDay, 5);
      expect(nextEarlierBlock.timeBlock, TownTimeBlock.evening);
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

      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(8),
        quietMode: true,
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));

      // TapPerson with due word starts listening even if mouth is due & eligible.
      final dlg = engine.dispatch(const TapPerson('don_rafa'));
      expect(dlg, isA<TownDialogueEvent>());
      expect(engine.state.activePrompt?.kind, TownPromptKind.listening);

      // SubmitSpeech rejected in Quiet mode.
      expect(
        engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['pan']))),
        const TownNoOpEvent(reason: 'quiet_mode_no_speaking'),
      );

      // Tapping object grades Skill.ear ONLY, never Skill.mouth or isFullyLearned.
      final pick = engine.dispatch(const TapObject('ta_pan'));
      expect((pick as TownListeningOutcomeEvent).correct, isTrue);
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.isFullyLearned('pan'), isFalse);

      // Explicit startSpeakingChallenge also downgrades to listening in Quiet mode.
      final downgraded = engine.startSpeakingChallenge(targetWordId: 'sopa');
      expect(downgraded.kind, TownPromptKind.listening);
    });

    test('A1 strictly forbids Quiet reply bubbles', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(9),
        quietMode: true,
        interactionConfig: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'don_rafa': [
              TownPromptOption(id: 'q1', label: 'Bien', clipId: 'c_q1'),
              TownPromptOption(id: 'q2', label: 'Gracias', clipId: 'c_q2'),
            ],
          },
        ),
      );
      addTearDown(engine.dispose);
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

      final tap = engine.dispatch(const TapPerson('don_rafa'));
      expect(tap, isA<TownDialogueEvent>());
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

      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(10),
        quietMode: true,
        interactionConfig: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {
            'don_rafa': [
              TownPromptOption(id: 'q1', label: 'Muy bien', clipId: 'c_q1'),
              TownPromptOption(id: 'q2', label: 'Más o menos', clipId: 'c_q2'),
              TownPromptOption(id: 'q3', label: 'Cansado', clipId: 'c_q3'),
            ],
          },
        ),
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));
      progress.clearLogs();

      final tap = engine.dispatch(const TapPerson('don_rafa'));
      expect(tap, isA<TownDialogueEvent>());
      final prompt = engine.state.activePrompt!;
      expect(prompt.kind, TownPromptKind.quietChoice);
      expect(prompt.allowQuietBubbles, isTrue);
      expect(prompt.options.length, 3);
      expect(prompt.dueWordId, isNull);

      // First tap previews/arms q1.
      final preview1 = engine.dispatch(const SubmitQuietBubble('q1'));
      expect(
        preview1,
        const TownQuietReplyEvent(
          optionId: 'q1',
          text: 'Muy bien',
          clipId: 'c_q1',
        ),
      );
      expect(engine.isQuietBubbleArmed('q1'), isTrue);
      expect(engine.state.activePrompt, isNotNull);

      // Tapping a different option switches armed preview to q2.
      final preview2 = engine.dispatch(const SubmitQuietBubble('q2'));
      expect(
        preview2,
        const TownQuietReplyEvent(
          optionId: 'q2',
          text: 'Más o menos',
          clipId: 'c_q2',
        ),
      );
      expect(engine.armedQuietBubbleOptionId, 'q2');
      expect(engine.state.activePrompt, isNotNull);

      // Second tap on q2 commits reply and closes prompt.
      final commit = engine.dispatch(const SubmitQuietBubble('q2'));
      expect(
        commit,
        const TownQuietReplyEvent(
          optionId: 'q2',
          text: 'Más o menos',
          clipId: 'c_q2',
        ),
      );
      expect(engine.armedQuietBubbleOptionId, isNull);
      expect(engine.state.activePrompt, isNull);

      // ZERO progress credit.
      expect(progress.answerCalls, isEmpty);
      expect(progress.markMetCalls, isEmpty);
      expect(progress.heardCalls, isEmpty);
    });

    test('TapPerson skips ungradable due items (mouth-only in Quiet, read-only or speaking-ineligible mouth-only in normal) in favor of actionable due items', () {
      final pack = buildSpanishPack();

      // 1. Quiet mode: 'bollo' (alphabetically first) is ONLY Skill.mouth-due; 'pan' is Skill.ear-due.
      final quietClock = MutableClock(baseUtcMs);
      final quietProgress = TestTownProgressStore(quietClock);
      quietProgress.markMet('bollo');
      quietProgress.answer('bollo', Skill.ear, ok: true);
      quietClock.advanceDays(1);
      quietProgress.answer('bollo', Skill.ear, ok: true);
      quietProgress.answer('bollo', Skill.mouth, ok: false, intro: true);
      quietClock.advanceMs(15 * 60000);
      quietProgress.answer('bollo', Skill.ear, ok: true);
      makeWordDue(quietProgress, quietClock, 'pan', skill: Skill.ear);

      final quietEngine = TownWorldEngine(
        pack: pack,
        progress: quietProgress,
        clock: quietClock,
        rng: Mulberry32(41),
        quietMode: true,
      );
      addTearDown(quietEngine.dispose);
      quietEngine.dispatch(const TravelTo('colmado'));

      final quietDlg = quietEngine.dispatch(
        const TapPerson('don_rafa'),
      ) as TownDialogueEvent;
      expect(quietDlg.dueWordId, 'pan');
      expect(quietEngine.state.activePrompt?.kind, TownPromptKind.listening);

      // 2. Normal mode: 'bollo' is ONLY Skill.read-due; 'pan' is Skill.ear-due.
      final readClock = MutableClock(baseUtcMs);
      final readProgress = TestTownProgressStore(readClock);
      readProgress.markMet('bollo');
      readProgress.answer('bollo', Skill.read, ok: true);
      readClock.advanceDays(2);
      makeWordDue(readProgress, readClock, 'pan', skill: Skill.ear);

      final readEngine = TownWorldEngine(
        pack: pack,
        progress: readProgress,
        clock: readClock,
        rng: Mulberry32(42),
      );
      addTearDown(readEngine.dispose);
      readEngine.dispatch(const TravelTo('colmado'));

      final readDlg =
          readEngine.dispatch(const TapPerson('don_rafa')) as TownDialogueEvent;
      expect(readDlg.dueWordId, 'pan');
      expect(readEngine.state.activePrompt?.kind, TownPromptKind.listening);

      // 3. Normal mode: 'bollo' is Skill.mouth-due ONLY, but speaking-ineligible (receptiveFirst with 0 ear passes); 'pan' is Skill.ear-due.
      final receptiveFirstPack = TestTownPack(
        language: pack.language,
        layout: pack.layout,
        items: {
          ...pack.items,
          'bollo': TownItem(
            id: 'bollo',
            lemma: 'bollo',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            speakingTier: SpeakingTier.receptiveFirst,
            area: NeedArea.hungry,
            forms: const {'singular': 'bollo', 'clipId': 'clip_bollo'},
            tags: const {'food', 'bakery'},
            isCore: true,
          ),
        },
        rooms: pack.rooms,
        npcs: pack.npcs,
        dialogueRules: pack.dialogueRules,
        countWords: pack.countWords,
        digitWords: pack.digitWords,
        signs: pack.signs,
      );
      final ineligibleClock = MutableClock(baseUtcMs);
      final ineligibleProgress = TestTownProgressStore(ineligibleClock);
      ineligibleProgress.markMet('bollo');
      ineligibleProgress.answer('bollo', Skill.mouth, ok: false, intro: true);
      makeWordDue(ineligibleProgress, ineligibleClock, 'pan', skill: Skill.ear);

      final ineligibleEngine = TownWorldEngine(
        pack: receptiveFirstPack,
        progress: ineligibleProgress,
        clock: ineligibleClock,
        rng: Mulberry32(43),
      );
      addTearDown(ineligibleEngine.dispose);
      ineligibleEngine.dispatch(const TravelTo('colmado'));

      expect(
        isWordDueInProgress(
          ineligibleProgress,
          receptiveFirstPack,
          'bollo',
          atMs: ineligibleClock.nowMs(),
          skill: Skill.mouth,
        ),
        isTrue,
      );
      expect(ineligibleEngine.isItemEligibleForSpeaking('bollo'), isFalse);
      final ineligibleDlg = ineligibleEngine.dispatch(
        const TapPerson('don_rafa'),
      ) as TownDialogueEvent;
      expect(ineligibleDlg.dueWordId, 'pan');
      expect(
        ineligibleEngine.state.activePrompt?.kind,
        TownPromptKind.listening,
      );
    });
  });
}
