import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  group('Plans & real-clock-only grading', () {
    test('resolveScheduledSlot computes laterToday, tomorrow, recurring', () {
      (int, TownTimeBlock) slot(int d, TownTimeBlock b, TownPlanKind k) {
        final r = resolveScheduledSlot(
          currentTownDay: d,
          currentTimeBlock: b,
          kind: k,
        );
        return (r.townDay, r.timeBlock);
      }

      expect(slot(1, TownTimeBlock.morning, TownPlanKind.laterToday), (
        1,
        TownTimeBlock.midday,
      ));
      expect(slot(1, TownTimeBlock.night, TownPlanKind.laterToday), (
        2,
        TownTimeBlock.morning,
      ));
      expect(slot(1, TownTimeBlock.afternoon, TownPlanKind.tomorrow), (
        2,
        TownTimeBlock.morning,
      ));
      expect(slot(3, TownTimeBlock.evening, TownPlanKind.recurring), (
        4,
        TownTimeBlock.evening,
      ));
    });

    test('in-world plans resolve on arrival/expiry, recurring reschedules, and grading obeys real UTC clock only', () async {
      final pack = esPack();
      final (:clock, :progress, :engine) = mkEnv(pack: pack, seed: 15);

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

      dueWord(progress, clock, 'pan');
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
      expect(progress.answerCalls, [(word: 'pan', skill: Skill.ear, ok: true)]);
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
      final restored = mkEngine(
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
      final clock = TestClock();
      final progress = TestProgress(clock);
      final pack = esPack();

      TownSave pastRecurringSave(TownTimeBlock block) => mkSave(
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

      final eSame = mkEngine(
        clock,
        progress,
        pack: pack,
        seed: 16,
        save: pastRecurringSave(TownTimeBlock.morning),
      );
      final resSame = eSame.resolvePlans();
      expect(
        (
          resSame.length,
          resSame.single.remembered,
          eSame.state.activePlans.length,
        ),
        (1, false, 1),
      );
      final nextSame = eSame.state.activePlans.single;
      expect(nextSame.townDay, greaterThanOrEqualTo(5));
      expect(
        (nextSame.townDay, nextSame.timeBlock),
        (6, TownTimeBlock.morning),
      );

      final eEarlier = mkEngine(
        clock,
        progress,
        pack: pack,
        seed: 17,
        save: pastRecurringSave(TownTimeBlock.evening),
      );
      final resEarlier = eEarlier.resolvePlans();
      expect(
        (
          resEarlier.length,
          resEarlier.single.remembered,
          eEarlier.state.activePlans.length,
        ),
        (1, false, 1),
      );
      final nextEarlier = eEarlier.state.activePlans.single;
      expect(
        (nextEarlier.townDay, nextEarlier.timeBlock),
        (5, TownTimeBlock.evening),
      );
    });

    test('remembered real-clock-due plans for side/non-core words grade Skill.ear without crediting needsClearedToday or slump; core control plan credits both', () {
      final pack = esPack(
        extraItems: {
          'item_table': tItem(
            'item_table',
            lemma: 'taburete',
            area: null,
            core: false,
          ),
          'non_core_hungry': tItem(
            'non_core_hungry',
            lemma: 'aperitivo',
            area: NeedArea.hungry,
            core: false,
          ),
        },
      );
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');
      dueWord(progress, clock, 'item_table');
      dueWord(progress, clock, 'non_core_hungry');
      clock.advanceDays(1);
      progress.clearLogs();

      final engine = mkEngine(
        clock,
        progress,
        pack: pack,
        seed: 18,
        save: mkSave(clock, building: 'home', slump: 2),
      );
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));

      engine.schedulePlan(
        wordId: 'item_table',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday,
      );
      engine.completeStop(countsAsNeed: false);
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.lastResolvedPlans.length, 1);
      expect(
        (
          engine.lastResolvedPlans.single.remembered,
          engine.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (true, true),
      );
      expect((engine.needsClearedToday, engine.slumpLevel), (0, 2));

      engine.dispatch(const TravelTo('home'));
      engine.schedulePlan(
        wordId: 'non_core_hungry',
        buildingId: 'colmado',
        kind: TownPlanKind.laterToday,
      );
      engine.completeStop(countsAsNeed: false);
      engine.dispatch(const TravelTo('colmado'));
      expect(engine.lastResolvedPlans.length, 1);
      expect(
        (
          engine.lastResolvedPlans.single.remembered,
          engine.lastResolvedPlans.single.gradedOnRealClock,
        ),
        (true, true),
      );
      expect((engine.needsClearedToday, engine.slumpLevel), (0, 2));

      engine.dispatch(const TravelTo('home'));
      engine.schedulePlan(
        wordId: 'pan',
        buildingId: 'colmado',
        kind: TownPlanKind.tomorrow,
      );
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
      expect((engine.needsClearedToday, engine.slumpLevel), (1, 1));
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);
    });
  });

  group('Quiet mode & A1 vs A2+ bubbles', () {
    test('Quiet mode routes speaking challenges to listening, rejects SubmitSpeech, never grades mouth or sets isFullyLearned', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      progress.markMet('pan');
      progress.answer('pan', Skill.ear, ok: true);
      clock.advanceDays(1);
      progress.answer('pan', Skill.ear, ok: true);
      progress.answer('pan', Skill.mouth, ok: false, intro: true);
      clock.advanceDays(5);
      progress.clearLogs();

      final engine = mkEngine(clock, progress, seed: 8, quiet: true)
        ..dispatch(const TravelTo('colmado'));

      expect(tapNpc(engine), isA<TownDialogueEvent>());
      expect(engine.state.activePrompt?.kind, TownPromptKind.listening);
      expect(
        engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['pan']))),
        const TownNoOpEvent(reason: 'quiet_mode_no_speaking'),
      );

      expect(
        (tapObj(engine, 'ta_pan') as TownListeningOutcomeEvent).correct,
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
      final (:clock, :progress, :engine) = mkEnv(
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
      expect(tapNpc(engine), isA<TownDialogueEvent>());
      expect(engine.state.activePrompt, isNull);
      expect(
        engine.dispatch(const SubmitQuietBubble('q1')),
        const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1'),
      );
    });

    test('A2+ Quiet reply bubbles offer 2-3 options, preview on 1st tap, commit on 2nd tap, and give ZERO progress credit', () {
      final clock = TestClock();
      final progress = TestProgress(clock)..setCefr('A2', a1Done: true);

      final engine = mkEngine(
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
      )..dispatch(const TravelTo('colmado'));
      progress.clearLogs();

      expect(tapNpc(engine), isA<TownDialogueEvent>());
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

      const q1Ev = TownQuietReplyEvent(
        optionId: 'q1',
        text: 'Muy bien',
        clipId: 'c_q1',
      );
      const q2Ev = TownQuietReplyEvent(
        optionId: 'q2',
        text: 'Más o menos',
        clipId: 'c_q2',
      );

      expect(tapBubble(engine, 'q1'), q1Ev);
      expect(engine.isQuietBubbleArmed('q1'), isTrue);
      expect(engine.state.activePrompt, isNotNull);

      expect(tapBubble(engine, 'q2'), q2Ev);
      expect(engine.armedQuietBubbleOptionId, 'q2');
      expect(engine.state.activePrompt, isNotNull);

      expect(tapBubble(engine, 'q2'), q2Ev);
      expect(engine.armedQuietBubbleOptionId, isNull);
      expect(engine.state.activePrompt, isNull);
      expectNoProgress(progress);
    });

    test('TapPerson skips ungradable due items (mouth-only in Quiet, read-only or speaking-ineligible mouth-only in normal) in favor of actionable due items', () {
      final qEnv = mkEnv(seed: 41, quiet: true);
      dueMouthOnly(qEnv.progress, qEnv.clock, 'bollo');
      dueWord(qEnv.progress, qEnv.clock, 'pan');
      qEnv.engine.dispatch(const TravelTo('colmado'));
      expect(
        (tapNpc(qEnv.engine).dueWordId, qEnv.engine.state.activePrompt?.kind),
        ('pan', TownPromptKind.listening),
      );

      final rEnv = mkEnv(seed: 42);
      rEnv.progress.markMet('bollo');
      rEnv.progress.answer('bollo', Skill.read, ok: true);
      rEnv.clock.advanceDays(2);
      dueWord(rEnv.progress, rEnv.clock, 'pan');
      rEnv.engine.dispatch(const TravelTo('colmado'));
      expect(
        (tapNpc(rEnv.engine).dueWordId, rEnv.engine.state.activePrompt?.kind),
        ('pan', TownPromptKind.listening),
      );

      final recPack = esPack(
        extraItems: {
          'bollo': tItem(
            'bollo',
            area: NeedArea.hungry,
            tier: SpeakingTier.receptiveFirst,
            tags: const {'food', 'bakery'},
            core: true,
          ),
        },
      );
      final iEnv = mkEnv(pack: recPack, seed: 43);
      iEnv.progress.markMet('bollo');
      iEnv.progress.answer('bollo', Skill.mouth, ok: false, intro: true);
      dueWord(iEnv.progress, iEnv.clock, 'pan');
      iEnv.engine.dispatch(const TravelTo('colmado'));

      expect(
        isWordDueInProgress(
          iEnv.progress,
          recPack,
          'bollo',
          atMs: iEnv.clock.nowMs(),
          skill: Skill.mouth,
        ),
        isTrue,
      );
      expect(iEnv.engine.isItemEligibleForSpeaking('bollo'), isFalse);
      expect(
        (tapNpc(iEnv.engine).dueWordId, iEnv.engine.state.activePrompt?.kind),
        ('pan', TownPromptKind.listening),
      );
    });

    const rafaBubbles = TownInteractionConfig(
      quietReplyOptionsBySpeaker: {
        'don_rafa': [
          TownPromptOption(id: 'q1', label: 'Muy bien', clipId: 'c_q1'),
          TownPromptOption(id: 'q2', label: 'Más o menos', clipId: 'c_q2'),
        ],
      },
    );
    const noSpeaking = TownNoOpEvent(reason: 'quiet_mode_no_speaking');

    TownEvent submitPan(TownWorldEngine engine) =>
        engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['pan'])));

    test('SetQuietMode turns Quiet on and off, emits on changes and events, and survives a save round-trip', () async {
      final (:clock, :progress, :engine) = mkEnv(seed: 50);
      final changes = <bool>[];
      final events = <TownEvent>[];
      final changeSub = engine.changes.listen((s) => changes.add(s.quietMode));
      final eventSub = engine.events.listen(events.add);
      addTearDown(changeSub.cancel);
      addTearDown(eventSub.cancel);

      const on = TownNoOpEvent(reason: 'quiet_mode_on');
      const off = TownNoOpEvent(reason: 'quiet_mode_off');
      var emitted = <bool>[];

      for (final (enabled, event) in [(true, on), (false, off)]) {
        expect(engine.dispatch(SetQuietMode(enabled)), event);
        expect(engine.state.quietMode, enabled);
        await Future<void>.delayed(Duration.zero);
        emitted = [...emitted, enabled];
        expect(changes, emitted);
        expect(events.last, event);

        expect(engine.dispatch(SetQuietMode(enabled)), event);
        expect(engine.state.quietMode, enabled);
        await Future<void>.delayed(Duration.zero);
        expect(changes, emitted);

        final savedJson = jsonEncode(engine.exportSave().toJson());
        final restored = mkEngine(
          clock,
          progress,
          seed: 50,
          quiet: !enabled,
          save: TownSave.fromJson(
            jsonDecode(savedJson) as Map<String, dynamic>,
          ),
        );
        expect(restored.state.quietMode, enabled);
      }
      expect(events, [on, on, off, off]);
    });

    test('SetQuietMode on clears an active speaking prompt and records no progress', () {
      final (:clock, :progress, :engine) = mkEnv(seed: 51);
      dueMouthOnly(progress, clock, 'pan');
      engine.dispatch(const TravelTo('colmado'));
      tapNpc(engine);
      expect(engine.state.activePrompt?.kind, TownPromptKind.speaking);
      progress.clearLogs();

      engine.dispatch(const SetQuietMode(true));
      expect(engine.state.activePrompt, isNull);
      expect(submitPan(engine), noSpeaking);
      expectNoProgress(progress);
    });

    test('SetQuietMode on clears an active wrong-item confirm prompt and records no progress', () {
      final (:clock, :progress, :engine) = mkEnv(seed: 52);
      dueMouthOnly(progress, clock, 'pan');
      engine.dispatch(const TravelTo('colmado'));
      tapNpc(engine);
      say(engine, ['sopa']);
      expect(engine.state.activePrompt?.kind, TownPromptKind.wrongItemConfirm);
      progress.clearLogs();

      engine.dispatch(const SetQuietMode(true));
      expect(engine.state.activePrompt, isNull);
      expect(submitPan(engine), noSpeaking);
      expectNoProgress(progress);
    });

    test('SetQuietMode on keeps an active listening prompt answerable', () {
      final (:clock, :progress, :engine) = mkEnv(seed: 53);
      dueWord(progress, clock, 'pan');
      engine.dispatch(const TravelTo('colmado'));
      tapNpc(engine);
      final prompt = engine.state.activePrompt;
      expect(prompt?.kind, TownPromptKind.listening);
      progress.clearLogs();

      engine.dispatch(const SetQuietMode(true));
      expect(engine.state.activePrompt, prompt);
      expect(
        (tapObj(engine, 'ta_pan') as TownListeningOutcomeEvent).correct,
        isTrue,
      );
      expect(progress.answerCalls, [(word: 'pan', skill: Skill.ear, ok: true)]);
    });

    test('SetQuietMode opens and closes A2+ reply bubbles with ZERO progress credit', () {
      final clock = TestClock();
      final progress = TestProgress(clock)..setCefr('A2', a1Done: true);
      final engine = mkEngine(
        clock,
        progress,
        seed: 54,
        interaction: rafaBubbles,
      )..dispatch(const TravelTo('colmado'));
      progress.clearLogs();
      const inactive = TownNoOpEvent(reason: 'quiet_mode_inactive');
      expect(engine.dispatch(const SubmitQuietBubble('q1')), inactive);

      engine.dispatch(const SetQuietMode(true));
      tapNpc(engine);
      expect(engine.state.activePrompt?.kind, TownPromptKind.quietChoice);
      tapBubble(engine, 'q1');
      expect(engine.armedQuietBubbleOptionId, 'q1');

      engine.dispatch(const SetQuietMode(false));
      expect(engine.state.activePrompt, isNull);
      expect(engine.armedQuietBubbleOptionId, isNull);
      expect(engine.dispatch(const SubmitQuietBubble('q1')), inactive);
      expectNoProgress(progress);
    });

    test('SetQuietMode on never opens reply bubbles at A1', () {
      final (:clock, :progress, :engine) = mkEnv(
        seed: 55,
        interaction: rafaBubbles,
      );
      engine.dispatch(const TravelTo('colmado'));
      engine.dispatch(const SetQuietMode(true));
      expect(engine.state.quietMode, isTrue);

      tapNpc(engine);
      expect(engine.state.activePrompt, isNull);
      expect(
        engine.dispatch(const SubmitQuietBubble('q1')),
        const TownNoOpEvent(reason: 'bubbles_forbidden_at_a1'),
      );
    });

    test(
      'SetQuietMode is kept when it is the command that discovers a pass-out',
      () async {
        final (:clock, :progress, :engine) = mkEnv(seed: 56);
        engine.dispatch(const TravelTo('colmado'));
        engine.recordWordMet('pan');
        progress.answer('pan', Skill.ear, ok: true, intro: true);
        // 1 day until due + 6 missed days -> slump level 6 pass-out.
        clock.advanceDays(7);
        final changes = <bool>[];
        final sub = engine.changes.listen((s) => changes.add(s.quietMode));
        addTearDown(sub.cancel);

        expect(
          engine.dispatch(const SetQuietMode(true)),
          const TownDayAdvancedEvent(
            townDay: 2,
            timeBlock: TownTimeBlock.morning,
            passedOut: true,
          ),
        );
        expect(engine.state.quietMode, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(changes.last, isTrue);
      },
    );
  });
}
