import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  final baseUtcMs = DateTime.utc(2026, 11, 20, 12, 0).millisecondsSinceEpoch;

  group('Free tapping (TapObject outside challenge)', () {
    test('emits TownObjectReactedEvent and never touches ProgressStore', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final pack = buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
      );
      addTearDown(engine.dispose);

      progress.clearLogs();
      final event = engine.dispatch(const TapObject('ta_mesa'));
      expect(
        event,
        const TownObjectReactedEvent(
          touchAreaId: 'ta_mesa',
          itemId: 'mesa',
          clipId: 'clip_mesa',
          label: 'mesa',
        ),
      );

      final signEvent = engine.dispatch(const TapObject('ta_sign'));
      expect(
        signEvent,
        const TownObjectReactedEvent(
          touchAreaId: 'ta_sign',
          itemId: null,
          clipId: null,
          label: 'Casa dulce',
        ),
      );

      expect(
        engine.dispatch(const TapObject('ta_missing')),
        const TownNoOpEvent(reason: 'unknown_touch_area'),
      );
      expect(progress.answerCalls, isEmpty);
      expect(progress.markMetCalls, isEmpty);
      expect(progress.heardCalls, isEmpty);
    });
  });

  group('Listening challenges, RepeatPrompt & WalkAway', () {
    test('auto-picks 3-4 plausible options deterministically, grades first pick only, clears need & steps down slump', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final pack = buildSpanishPack();
      final saveWithSlump = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(42),
      );
      addTearDown(saveWithSlump.dispose);

      // Two engines with same seed produce identical listening options.
      final e1 = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(99),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      final e2 = TownWorldEngine(
        pack: pack,
        progress: TestTownProgressStore(clock),
        clock: clock,
        rng: Mulberry32(99),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      addTearDown(e1.dispose);
      addTearDown(e2.dispose);

      final p1 = e1.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final p2 = e2.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(p1.kind, TownPromptKind.listening);
      expect(p1.options.length, inInclusiveRange(3, 4));
      expect(p1.options.any((o) => o.itemId == 'pan'), isTrue);
      expect(p1.options, p2.options);
      expect(e1.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));

      // RepeatPrompt replays dialogue without touching ProgressStore or closing prompt.
      final repeat = e1.dispatch(const RepeatPrompt());
      expect(repeat, isA<TownDialogueEvent>());
      expect((repeat as TownDialogueEvent).dueWordId, 'pan');
      expect(e1.state.activePrompt, isNotNull);
      expect(progress.answerCalls, isEmpty);

      // First pick wrong: grades Skill.ear false once, keeps prompt & need open.
      final wrongId = p1.options.firstWhere((o) => o.itemId != 'pan').itemId!;
      final wrongEvent = e1.dispatch(SubmitListeningPick(wrongId));
      expect(
        wrongEvent,
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'bollo',
          correct: false,
          correctionClipId: 'clip_pan',
        ).letOrMatch(wrongId),
      );
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.answerCalls.single.ok, isFalse);
      expect(e1.state.activePrompt, isNotNull);
      expect(e1.needsClearedToday, 0);
      expect(e1.slumpLevel, 2);

      // Second pick right via TapObject: does NOT grade Skill.ear a second time!
      final secondPick = e1.dispatch(const TapObject('ta_pan'));
      expect(
        secondPick,
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(progress.answerCalls.length, 1);
      expect(e1.state.activePrompt, isNull);
      // Still 0 needs cleared because first pick was wrong; word comes back due in 10 min.
      expect(e1.needsClearedToday, 0);
      clock.advanceMs(11 * 60000);
      e1.syncClock();
      expect(e1.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
    });

    test('first pick right clears need, steps down slump, closes prompt', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final pack = buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(3),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      addTearDown(engine.dispose);

      engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final outcome = engine.dispatch(const TapObject('ta_pan'));
      expect(
        outcome,
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(progress.answerCalls.single.skill, Skill.ear);
      expect(progress.answerCalls.single.ok, isTrue);
      expect(engine.slumpLevel, 1);
      expect(engine.needsClearedToday, 1);
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);
    });

    test('WalkAway closes prompt without grading or clearing need', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(5),
      );
      addTearDown(engine.dispose);

      engine.startListeningChallenge(targetWordId: 'pan');
      expect(engine.state.activePrompt, isNotNull);

      final event = engine.dispatch(const WalkAway());
      expect(event, const TownNoOpEvent(reason: 'walked_away'));
      expect(engine.state.activePrompt, isNull);
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
    });

    test('re-answering an already-cleared item does not double-credit needsClearedToday or slump recovery while another item in the area remains due', () {
      // Listening case: two hungry items ('pan' and 'pollo') are ear-due.
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      makeWordDue(progress, clock, 'pollo');
      progress.clearLogs();

      final pack = buildSpanishPack();
      final listeningEngine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(31),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(clock.nowMs()),
        ),
      );
      addTearDown(listeningEngine.dispose);

      listeningEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final firstListen = listeningEngine.dispatch(const TapObject('ta_pan'));
      expect((firstListen as TownListeningOutcomeEvent).correct, isTrue);
      expect(listeningEngine.needsClearedToday, 1);
      expect(listeningEngine.slumpLevel, 1);
      expect(
        listeningEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      // Re-running and answering the already-cleared 'pan' must NOT credit again.
      listeningEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final secondListen = listeningEngine.dispatch(const TapObject('ta_pan'));
      expect((secondListen as TownListeningOutcomeEvent).correct, isTrue);
      expect(listeningEngine.needsClearedToday, 1);
      expect(listeningEngine.slumpLevel, 1);

      // Speaking case: 'pan' is speaking-eligible & mouth-due; 'pollo' remains ear-due.
      final speechClock = MutableClock(baseUtcMs);
      final speechProgress = TestTownProgressStore(speechClock);
      speechProgress.markMet('pan');
      speechProgress.answer('pan', Skill.ear, ok: true);
      speechClock.advanceDays(1);
      speechProgress.answer('pan', Skill.ear, ok: true);
      speechProgress.answer('pan', Skill.mouth, ok: false, intro: true);
      speechClock.advanceMs(15 * 60000);
      // Keep ear non-due while mouth is due, and make 'pollo' ear-due in same area.
      speechProgress.answer('pan', Skill.ear, ok: true);
      makeWordDue(speechProgress, speechClock, 'pollo', skill: Skill.ear);
      speechProgress.clearLogs();

      final speakingEngine = TownWorldEngine(
        pack: pack,
        progress: speechProgress,
        clock: speechClock,
        rng: Mulberry32(32),
        initialSave: TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_room',
          money: 10,
          slumpLevel: 2,
          appearance: testAppearance(),
          normalDailyNeedTarget: 4,
          lastRealDayUtc: utcDayKey(speechClock.nowMs()),
        ),
      );
      addTearDown(speakingEngine.dispose);

      speakingEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final firstSpeech = speakingEngine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'])),
      );
      expect(
        (firstSpeech as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(speakingEngine.needsClearedToday, 1);
      expect(speakingEngine.slumpLevel, 1);
      expect(
        speakingEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      // Re-running and answering the already-cleared 'pan' must NOT credit again.
      speakingEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final secondSpeech = speakingEngine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'])),
      );
      expect(
        (secondSpeech as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(speakingEngine.needsClearedToday, 1);
      expect(speakingEngine.slumpLevel, 1);
    });
  });

  group('Speaking grading & normalization', () {
    test('top-1 only: never accepts alternatives[1..n]', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(1),
      );
      addTearDown(engine.dispose);

      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
        sceneItemIds: const ['pollo', 'bollo', 'pan'],
      );

      // alternatives[0] is 'bollo', alternatives[1] is 'pollo' -> must treat as wrongValidItem 'bollo'.
      final wrongTop1 = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['bollo', 'pollo'])),
      );
      expect(wrongTop1, isA<TownSpeechOutcomeEvent>());
      final ev1 = wrongTop1 as TownSpeechOutcomeEvent;
      expect(ev1.kind, TownSpeechOutcomeKind.wrongValidItem);
      expect(ev1.matchedItemId, 'bollo');
      expect(progress.answerCalls, isEmpty);

      // Return to speaking, then test garble + 'pollo' in alternatives[1] -> unrecognized.
      engine.retrySpeakingPrompt();
      final unrec = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['xyzgarble', 'pollo'])),
      );
      expect(
        (unrec as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
      expect(progress.answerCalls, isEmpty);
    });

    test('digit-to-word normalization, token boundaries, and synonyms', () {
      final pack = buildSpanishPack();
      expect(normalizeTownSpeech(pack, '3 panes!'), ' tres panes ');
      expect(normalizeTownSpeech(pack, '2 panes'), ' dos panes ');

      // Token boundary: 'empanada' does not contain ' pan '.
      final subBoundary = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['empanada']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'bollo'],
      );
      expect(subBoundary.kind, TownSpeechOutcomeKind.unrecognized);

      // '3 panes' matches 'pan' (plural surface form).
      final digitMatch = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['3 panes']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'bollo'],
      );
      expect(digitMatch.kind, TownSpeechOutcomeKind.accepted);

      // Synonym 'gafas' matches 'espejuelos'.
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'espejuelos', skill: Skill.mouth);
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(2),
      );
      addTearDown(engine.dispose);

      engine.startSpeakingChallenge(
        targetWordId: 'espejuelos',
        sceneItemIds: const ['espejuelos', 'pan'],
      );
      final res = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['quiero gafas'])),
      );
      expect(
        (res as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(progress.answerCalls.single.skill, Skill.mouth);
      expect(progress.answerCalls.single.ok, isTrue);
      expect(progress.isFullyLearned('espejuelos'), isTrue);
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.none);
    });

    test('longest-match precedence resolves overlapping multi-word scene items ("pan" vs "pan dulce") and breaks ties in favor of target', () {
      final pack = buildSpanishPack(
        extraItems: {
          'pan_dulce': TownItem(
            id: 'pan_dulce',
            lemma: 'pan dulce',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.hungry,
            forms: const {'singular': 'pan dulce'},
            tags: const {'food', 'bakery'},
          ),
          'pan_tie': TownItem(
            id: 'pan_tie',
            lemma: 'pan',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.hungry,
            forms: const {'singular': 'pan'},
            tags: const {'food', 'bakery'},
          ),
        },
      );

      // Target is 'pan', but learner says 'pan dulce' which is a distinct valid scene item.
      final wrongSpecific = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['quiero pan dulce']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'pan_dulce', 'bollo'],
      );
      expect(wrongSpecific.kind, TownSpeechOutcomeKind.wrongValidItem);
      expect(wrongSpecific.matchedItemId, 'pan_dulce');

      // Target is 'pan_dulce', learner says 'pan dulce' -> accepted.
      final rightSpecific = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['pan dulce']),
        targetWordId: 'pan_dulce',
        sceneItemIds: const ['pan', 'pan_dulce', 'bollo'],
      );
      expect(rightSpecific.kind, TownSpeechOutcomeKind.accepted);
      expect(rightSpecific.matchedItemId, 'pan_dulce');

      // Target is 'pan', learner says 'quiero pan' (when 'quiero' is not a scene item) -> accepted.
      final carrierPhrase = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['quiero pan']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'pan_dulce', 'bollo'],
      );
      expect(carrierPhrase.kind, TownSpeechOutcomeKind.accepted);
      expect(carrierPhrase.matchedItemId, 'pan');

      // Exact tie in token count and length -> target always wins.
      final exactTie = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['pan']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'pan_tie'],
      );
      expect(exactTie.kind, TownSpeechOutcomeKind.accepted);
      expect(exactTie.matchedItemId, 'pan');
    });

    test('wrongValidItem -> retry succeeds cleanly OR confirm/BuyItem records clean mouth miss (ear untouched)', () async {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      progress.markMet('pollo');
      progress.answer('pollo', Skill.ear, ok: true);
      progress.answer('pollo', Skill.ear, ok: true);
      // Make pollo mouth due & ear NOT due.
      clock.advanceDays(3);
      progress.clearLogs();

      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(11),
        economyConfig: shopConfig(),
        initialMoney: 20,
      );
      addTearDown(engine.dispose);
      engine.dispatch(const TravelTo('colmado'));

      // Case A: wrong item -> immediate voice retry -> accepted with zero miss!
      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
      );
      final wrong1 = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['bollo'])),
      );
      expect(
        (wrong1 as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.wrongValidItem,
      );
      expect(engine.state.activePrompt?.kind, TownPromptKind.wrongItemConfirm);
      expect(progress.answerCalls, isEmpty);

      final retryAccepted = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pollo'])),
      );
      expect(
        (retryAccepted as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.ok, isTrue);

      // Case B: wrong item -> BuyItem('pan') records clean mouth miss, ear untouched, need stays open.
      progress.clearLogs();
      makeWordDue(progress, clock, 'sopa');
      progress.clearLogs();

      final emittedEvents = <TownEvent>[];
      final sub = engine.events.listen(emittedEvents.add);
      addTearDown(sub.cancel);

      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      final wrongSafeWord = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'])),
      );
      expect(
        (wrongSafeWord as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.wrongValidItem,
      );
      expect(wrongSafeWord.matchedItemId, 'pan');

      final buyEvent = engine.dispatch(const BuyItem('pan'));
      expect(buyEvent, isA<TownInventoryChangedEvent>());
      await Future<void>.delayed(Duration.zero);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.word, 'sopa');
      expect(progress.answerCalls.single.skill, Skill.mouth);
      expect(progress.answerCalls.single.ok, isFalse);
      expect(progress.answerCalls.any((c) => c.skill == Skill.ear), isFalse);
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
      expect(
        emittedEvents.any(
          (e) =>
              e is TownSpeechOutcomeEvent &&
              e.targetWordId == 'sopa' &&
              e.kind == TownSpeechOutcomeKind.missed &&
              e.matchedItemId == 'pan',
        ),
        isTrue,
      );

      // Case C: confirmWrongSpokenItem() also records clean mouth miss.
      progress.clearLogs();
      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      engine.dispatch(SubmitSpeech(SpeechResult(alternatives: ['bollo'])));
      final missed = engine.confirmWrongSpokenItem();
      expect(
        (missed as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.missed,
      );
      expect(progress.answerCalls.single.word, 'sopa');
      expect(progress.answerCalls.single.skill, Skill.mouth);
      expect(progress.answerCalls.single.ok, isFalse);
    });

    test('unrecognized / low-confidence / empty / error ASR carry zero penalty; null confidence allowed', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final engine = TownWorldEngine(
        pack: buildSpanishPack(),
        progress: progress,
        clock: clock,
        rng: Mulberry32(4),
      );
      addTearDown(engine.dispose);

      engine.startSpeakingChallenge(targetWordId: 'pan', speakerId: 'don_rafa');

      final badCases = [
        SpeechResult(alternatives: ['pan'], confidence: 0.2),
        SpeechResult(alternatives: ['pan'], confidence: double.nan),
        SpeechResult(alternatives: ['   ']),
        SpeechResult(alternatives: [], error: 'no-speech'),
        SpeechResult(alternatives: ['blabla']),
      ];
      for (final bad in badCases) {
        final ev = engine.dispatch(SubmitSpeech(bad)) as TownSpeechOutcomeEvent;
        expect(ev.kind, TownSpeechOutcomeKind.unrecognized);
        expect(ev.responseText, '¿Perdón?');
        expect(ev.clipId, 'clip_pardon');
      }
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePrompt?.kind, TownPromptKind.speaking);

      // Null confidence is permitted by browsers and accepted.
      final okEv = engine.dispatch(
        SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: null)),
      ) as TownSpeechOutcomeEvent;
      expect(okEv.kind, TownSpeechOutcomeKind.accepted);
      expect(progress.answerCalls.length, 1);
    });

    test('Arabic / RTL pack speech normalization & digit expansion works', () {
      final arPack = TestTownPack(
        language: arabicLanguage(),
        layout: TownLayout(
          nodes: const [TownNode(id: 'n_home', x: 0, y: 0)],
          buildings: [
            TownBuilding(
              id: 'home',
              nodeId: 'n_home',
              entryRoomId: 'home_room',
            ),
          ],
        ),
        items: {
          'khobz': TownItem(
            id: 'khobz',
            lemma: 'خبز',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            forms: const {'singular': 'خبز', 'plural': 'أرغفة'},
          ),
          'shai': TownItem(
            id: 'shai',
            lemma: 'شاي',
            kind: ItemKind.word,
            level: CefrLevel.a1,
          ),
        },
        rooms: const {},
        npcs: const {},
        digitWords: const {'٣': 'ثلاثة'},
      );

      expect(normalizeTownSpeech(arPack, '٣ أَرْغِفَة'), ' ثلاثة ارغفة ');
      final matched = matchTopOneSpeech(
        pack: arPack,
        result: SpeechResult(alternatives: ['٣ أَرْغِفَة']),
        targetWordId: 'khobz',
        sceneItemIds: const ['khobz', 'shai'],
      );
      expect(matched.kind, TownSpeechOutcomeKind.accepted);
    });
  });

  group('Max-1-due-word guard', () {
    test('rejects >1 due word IDs, due line words, and multi-slot rules', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      makeWordDue(progress, clock, 'sopa');

      final pack = buildSpanishPack();
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
      );
      addTearDown(engine.dispose);

      expect(
        () => engine.startListeningChallenge(
          targetWordId: 'pan',
          dueWordIds: const ['pan', 'sopa'],
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => engine.startSpeakingChallenge(
          targetWordId: 'pan',
          lineWordIds: const ['pan', 'sopa'],
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => assertRuleMaxOneDueWord(
          TownDialogueRule(id: 'bad_slot', template: 'x', dueWordSlot: 'a, b'),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => assertRuleMaxOneDueWord(
          TownDialogueRule(id: 'bad_placeholders', template: '{itemA} {itemB}'),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      expect(
        () => assertRuleMaxOneDueWord(
          TownDialogueRule(
            id: 'bad_criteria',
            template: '{item}',
            criteria: const {'maxDueWords': 2},
          ),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      // 1 due word alongside non-due known words and context slots passes.
      progress.answer('sopa', Skill.ear, ok: true);
      final okPrompt = engine.startListeningChallenge(
        targetWordId: 'pan',
        lineWordIds: const ['pan', 'sopa'],
        rule: TownDialogueRule(
          id: 'ok_rule',
          template: '{speaker} {place} {item} {count}',
          dueWordSlot: 'item',
        ),
      );
      expect(okPrompt.dueWordId, 'pan');
    });

    test('canonicalizes id and lemma forms so passing the same word as both does not falsely throw', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final pack = buildSpanishPack(
        extraItems: {
          'cafe': TownItem(
            id: 'cafe',
            lemma: 'café',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            area: NeedArea.hungry,
            forms: const {'singular': 'café', 'clipId': 'clip_cafe'},
          ),
        },
      );
      makeWordDue(progress, clock, 'cafe');

      // Same word passed as id ('cafe') and lemma ('café') counts as 1 due word.
      expect(
        () => assertGradedLineMaxOneDueWord(
          pack: pack,
          progress: progress,
          atMs: clock.nowMs(),
          targetWordId: 'cafe',
          dueWordIds: const ['café'],
          lineWordIds: const ['cafe', 'café'],
        ),
        returnsNormally,
      );

      // Also works when progress tracks the lemma ('café') while lineWordIds passes 'cafe' or 'café'.
      final lemmaClock = MutableClock(baseUtcMs);
      final lemmaProgress = TestTownProgressStore(lemmaClock);
      makeWordDue(lemmaProgress, lemmaClock, 'café');
      expect(
        () => assertGradedLineMaxOneDueWord(
          pack: pack,
          progress: lemmaProgress,
          atMs: lemmaClock.nowMs(),
          targetWordId: 'cafe',
          dueWordIds: const ['café'],
          lineWordIds: const ['café'],
        ),
        returnsNormally,
      );

      // Adding a second distinct due word (even by lemma) still throws.
      makeWordDue(progress, clock, 'pan');
      expect(
        () => assertGradedLineMaxOneDueWord(
          pack: pack,
          progress: progress,
          atMs: clock.nowMs(),
          targetWordId: 'café',
          dueWordIds: const ['pan'],
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );
    });
  });
}

extension on TownListeningOutcomeEvent {
  TownListeningOutcomeEvent letOrMatch(String pickedId) =>
      TownListeningOutcomeEvent(
        targetWordId: targetWordId,
        pickedItemId: pickedId,
        correct: correct,
        correctionClipId: correctionClipId,
      );
}
