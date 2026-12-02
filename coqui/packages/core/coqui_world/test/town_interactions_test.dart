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
      final engine = createTestEngine(clock, progress, seed: 7);
      progress.clearLogs();

      expect(
        engine.dispatch(const TapObject('ta_mesa')),
        const TownObjectReactedEvent(
          touchAreaId: 'ta_mesa',
          itemId: 'mesa',
          clipId: 'clip_mesa',
          label: 'mesa',
        ),
      );
      expect(
        engine.dispatch(const TapObject('ta_sign')),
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
      expectNoProgressCalls(progress);
    });
  });

  group('Listening challenges, RepeatPrompt & WalkAway', () {
    test('auto-picks 3-4 plausible options deterministically, grades first pick only, clears need & steps down slump', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final pack = buildSpanishPack();
      final save = testSave(clock, building: 'colmado', money: 10, slump: 2);
      final e1 = createTestEngine(
        clock,
        progress,
        pack: pack,
        seed: 99,
        save: save,
      );
      final e2 = createTestEngine(
        clock,
        TestTownProgressStore(clock),
        pack: pack,
        seed: 99,
        save: save,
      );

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

      final repeat = e1.dispatch(const RepeatPrompt()) as TownDialogueEvent;
      expect(repeat.dueWordId, 'pan');
      expect(e1.state.activePrompt, isNotNull);
      expect(progress.answerCalls, isEmpty);

      final wrongId = p1.options.firstWhere((o) => o.itemId != 'pan').itemId!;
      expect(
        e1.dispatch(SubmitListeningPick(wrongId)),
        TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: wrongId,
          correct: false,
          correctionClipId: 'clip_pan',
        ),
      );
      expect(progress.answerCalls.length, 1);
      expect(
        (progress.answerCalls.single.skill, progress.answerCalls.single.ok),
        (Skill.ear, false),
      );
      expect(e1.state.activePrompt, isNotNull);
      expect((e1.needsClearedToday, e1.slumpLevel), (0, 2));

      expect(
        e1.dispatch(const TapObject('ta_pan')),
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(progress.answerCalls.length, 1);
      expect(e1.state.activePrompt, isNull);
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

      final engine = createTestEngine(
        clock,
        progress,
        seed: 3,
        save: testSave(clock, building: 'colmado', money: 10, slump: 2),
      );
      engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        engine.dispatch(const TapObject('ta_pan')),
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(
        (progress.answerCalls.single.skill, progress.answerCalls.single.ok),
        (Skill.ear, true),
      );
      expect((engine.slumpLevel, engine.needsClearedToday), (1, 1));
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);
    });

    test('WalkAway closes prompt without grading or clearing need', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      progress.clearLogs();

      final engine = createTestEngine(clock, progress, seed: 5);
      engine.startListeningChallenge(targetWordId: 'pan');
      expect(engine.state.activePrompt, isNotNull);

      expect(
        engine.dispatch(const WalkAway()),
        const TownNoOpEvent(reason: 'walked_away'),
      );
      expect(engine.state.activePrompt, isNull);
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
    });

    test('re-answering an already-cleared item does not double-credit needsClearedToday or slump recovery while another item in the area remains due', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      makeWordDue(progress, clock, 'pollo');
      progress.clearLogs();

      final pack = buildSpanishPack();
      final save = testSave(clock, building: 'colmado', money: 10, slump: 2);
      final listeningEngine = createTestEngine(
        clock,
        progress,
        pack: pack,
        seed: 31,
        save: save,
      );

      listeningEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        (listeningEngine.dispatch(
          const TapObject('ta_pan'),
        ) as TownListeningOutcomeEvent).correct,
        isTrue,
      );
      expect(
        (listeningEngine.needsClearedToday, listeningEngine.slumpLevel),
        (1, 1),
      );
      expect(
        listeningEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      listeningEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        (listeningEngine.dispatch(
          const TapObject('ta_pan'),
        ) as TownListeningOutcomeEvent).correct,
        isTrue,
      );
      expect(
        (listeningEngine.needsClearedToday, listeningEngine.slumpLevel),
        (1, 1),
      );

      final speechClock = MutableClock(baseUtcMs);
      final speechProgress = TestTownProgressStore(speechClock);
      makeMouthDueKeepEarClear(speechProgress, speechClock, 'pan');
      makeWordDue(speechProgress, speechClock, 'pollo', skill: Skill.ear);
      speechProgress.clearLogs();

      final speakingEngine = createTestEngine(
        speechClock,
        speechProgress,
        pack: pack,
        seed: 32,
        save: testSave(speechClock, building: 'colmado', money: 10, slump: 2),
      );

      speakingEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        saySpeech(speakingEngine, ['pan']).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(
        (speakingEngine.needsClearedToday, speakingEngine.slumpLevel),
        (1, 1),
      );
      expect(
        speakingEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      speakingEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        saySpeech(speakingEngine, ['pan']).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(
        (speakingEngine.needsClearedToday, speakingEngine.slumpLevel),
        (1, 1),
      );
    });
  });

  group('Speaking grading & normalization', () {
    test('top-1 only: never accepts alternatives[1..n]', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final engine = createTestEngine(clock, progress, seed: 1);

      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
        sceneItemIds: const ['pollo', 'bollo', 'pan'],
      );

      final ev1 = saySpeech(engine, ['bollo', 'pollo']);
      expect(
        (ev1.kind, ev1.matchedItemId),
        (TownSpeechOutcomeKind.wrongValidItem, 'bollo'),
      );
      expect(progress.answerCalls, isEmpty);

      engine.retrySpeakingPrompt();
      expect(
        saySpeech(engine, ['xyzgarble', 'pollo']).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
      expect(progress.answerCalls, isEmpty);
    });

    test('digit-to-word normalization, token boundaries, and synonyms', () {
      final pack = buildSpanishPack();
      expect(normalizeTownSpeech(pack, '3 panes!'), ' tres panes ');
      expect(normalizeTownSpeech(pack, '2 panes'), ' dos panes ');

      expect(
        matchTopOneSpeech(
          pack: pack,
          result: SpeechResult(alternatives: ['empanada']),
          targetWordId: 'pan',
          sceneItemIds: const ['pan', 'bollo'],
        ).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
      expect(
        matchTopOneSpeech(
          pack: pack,
          result: SpeechResult(alternatives: ['3 panes']),
          targetWordId: 'pan',
          sceneItemIds: const ['pan', 'bollo'],
        ).kind,
        TownSpeechOutcomeKind.accepted,
      );

      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'espejuelos', skill: Skill.mouth);
      progress.clearLogs();

      final engine = createTestEngine(clock, progress, pack: pack, seed: 2);
      engine.startSpeakingChallenge(
        targetWordId: 'espejuelos',
        sceneItemIds: const ['espejuelos', 'pan'],
      );
      expect(
        saySpeech(engine, ['quiero gafas']).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(
        (progress.answerCalls.single.skill, progress.answerCalls.single.ok),
        (Skill.mouth, true),
      );
      expect(progress.isFullyLearned('espejuelos'), isTrue);
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.none);
    });

    test('longest-match precedence resolves overlapping multi-word scene items ("pan" vs "pan dulce") and breaks ties in favor of target', () {
      final pack = buildSpanishPack(
        extraItems: {
          'pan_dulce': townTestItem(
            'pan_dulce',
            lemma: 'pan dulce',
            area: NeedArea.hungry,
            tags: const {'food', 'bakery'},
          ),
          'pan_tie': townTestItem(
            'pan_tie',
            lemma: 'pan',
            area: NeedArea.hungry,
            tags: const {'food', 'bakery'},
          ),
        },
      );
      const scene = ['pan', 'pan_dulce', 'bollo'];

      final wrongSpecific = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['quiero pan dulce']),
        targetWordId: 'pan',
        sceneItemIds: scene,
      );
      expect(
        (wrongSpecific.kind, wrongSpecific.matchedItemId),
        (TownSpeechOutcomeKind.wrongValidItem, 'pan_dulce'),
      );

      final rightSpecific = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['pan dulce']),
        targetWordId: 'pan_dulce',
        sceneItemIds: scene,
      );
      expect(
        (rightSpecific.kind, rightSpecific.matchedItemId),
        (TownSpeechOutcomeKind.accepted, 'pan_dulce'),
      );

      final carrierPhrase = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['quiero pan']),
        targetWordId: 'pan',
        sceneItemIds: scene,
      );
      expect(
        (carrierPhrase.kind, carrierPhrase.matchedItemId),
        (TownSpeechOutcomeKind.accepted, 'pan'),
      );

      final exactTie = matchTopOneSpeech(
        pack: pack,
        result: SpeechResult(alternatives: ['pan']),
        targetWordId: 'pan',
        sceneItemIds: const ['pan', 'pan_tie'],
      );
      expect(
        (exactTie.kind, exactTie.matchedItemId),
        (TownSpeechOutcomeKind.accepted, 'pan'),
      );
    });

    test('wrongValidItem -> retry succeeds cleanly OR confirm/BuyItem records clean mouth miss (ear untouched)', () async {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      progress.markMet('pollo');
      progress.answer('pollo', Skill.ear, ok: true);
      progress.answer('pollo', Skill.ear, ok: true);
      clock.advanceDays(3);
      progress.clearLogs();

      final engine = createTestEngine(
        clock,
        progress,
        seed: 11,
        economy: shopConfig(),
        money: 20,
      );
      engine.dispatch(const TravelTo('colmado'));

      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
      );
      expect(
        saySpeech(engine, ['bollo']).kind,
        TownSpeechOutcomeKind.wrongValidItem,
      );
      expect(engine.state.activePrompt?.kind, TownPromptKind.wrongItemConfirm);
      expect(progress.answerCalls, isEmpty);

      expect(saySpeech(engine, ['pollo']).kind, TownSpeechOutcomeKind.accepted);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.ok, isTrue);

      makeWordDue(progress, clock, 'sopa');
      progress.clearLogs();

      final emittedEvents = <TownEvent>[];
      final sub = engine.events.listen(emittedEvents.add);
      addTearDown(sub.cancel);

      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      final wrongSafe = saySpeech(engine, ['pan']);
      expect(
        (wrongSafe.kind, wrongSafe.matchedItemId),
        (TownSpeechOutcomeKind.wrongValidItem, 'pan'),
      );

      expect(
        engine.dispatch(const BuyItem('pan')),
        isA<TownInventoryChangedEvent>(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(progress.answerCalls.length, 1);
      expect(
        (
          progress.answerCalls.single.word,
          progress.answerCalls.single.skill,
          progress.answerCalls.single.ok,
        ),
        ('sopa', Skill.mouth, false),
      );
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

      progress.clearLogs();
      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      saySpeech(engine, ['bollo']);
      expect(
        (engine.confirmWrongSpokenItem() as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.missed,
      );
      expect(
        (
          progress.answerCalls.single.word,
          progress.answerCalls.single.skill,
          progress.answerCalls.single.ok,
        ),
        ('sopa', Skill.mouth, false),
      );
    });

    test('unrecognized / low-confidence / empty / error ASR carry zero penalty; null confidence allowed', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      final engine = createTestEngine(clock, progress, seed: 4);
      engine.startSpeakingChallenge(targetWordId: 'pan', speakerId: 'don_rafa');

      for (final ev in [
        saySpeech(engine, ['pan'], confidence: 0.2),
        saySpeech(engine, ['pan'], confidence: double.nan),
        saySpeech(engine, ['   ']),
        saySpeech(engine, [], error: 'no-speech'),
        saySpeech(engine, ['blabla']),
      ]) {
        expect(
          (ev.kind, ev.responseText, ev.clipId),
          (TownSpeechOutcomeKind.unrecognized, '¿Perdón?', 'clip_pardon'),
        );
      }
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePrompt?.kind, TownPromptKind.speaking);

      expect(
        saySpeech(engine, ['pan'], confidence: null).kind,
        TownSpeechOutcomeKind.accepted,
      );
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
          'khobz': townTestItem(
            'khobz',
            lemma: 'خبز',
            forms: const {'singular': 'خبز', 'plural': 'أرغفة'},
          ),
          'shai': townTestItem('shai', lemma: 'شاي'),
        },
        digitWords: const {'٣': 'ثلاثة'},
      );

      expect(normalizeTownSpeech(arPack, '٣ أَرْغِفَة'), ' ثلاثة ارغفة ');
      expect(
        matchTopOneSpeech(
          pack: arPack,
          result: SpeechResult(alternatives: ['٣ أَرْغِفَة']),
          targetWordId: 'khobz',
          sceneItemIds: const ['khobz', 'shai'],
        ).kind,
        TownSpeechOutcomeKind.accepted,
      );
    });
  });

  group('Max-1-due-word guard', () {
    test('rejects >1 due word IDs, due line words, and multi-slot rules', () {
      final clock = MutableClock(baseUtcMs);
      final progress = TestTownProgressStore(clock);
      makeWordDue(progress, clock, 'pan');
      makeWordDue(progress, clock, 'sopa');

      final engine = createTestEngine(clock, progress, seed: 7);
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
          'cafe': townTestItem('cafe', lemma: 'café', area: NeedArea.hungry),
        },
      );
      makeWordDue(progress, clock, 'cafe');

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

  group('Dialogue rule item criteria & dueWordSlot', () {
    test('selectDialogueRule filters item-scoped criteria before ranking so inapplicable rules never outscore fallback', () {
      final pack = buildSpanishPack(
        dialogueRules: [
          TownDialogueRule(
            id: 'fallback_prompt',
            criteria: const {
              'event': 'prompt',
              'building': 'colmado',
              'speaker': 'don_rafa',
            },
            template: 'Fallback {item}',
            clipId: 'clip_fb',
          ),
          TownDialogueRule(
            id: 'meat_only_prompt',
            criteria: const {
              'event': 'prompt',
              'building': 'colmado',
              'speaker': 'don_rafa',
              'itemId': 'pollo',
              'itemTags': ['food', 'meat'],
            },
            template: 'Meat {item}',
            clipId: 'clip_meat',
          ),
          TownDialogueRule(
            id: 'plural_required',
            criteria: const {
              'event': 'tap_object',
              'itemKind': 'word',
              'itemLevel': ['a1'],
              'itemArea': 'hungry',
              'itemSpeakingTier': 'active',
              'itemTag': 'food',
              'requiredForms': ['plural'],
            },
            template: 'Plural {item:plural}',
            clipId: 'clip_plural',
          ),
          TownDialogueRule(
            id: 'tap_fallback',
            criteria: const {'event': 'tap_object'},
            template: 'Tap',
            clipId: 'clip_tap_fb',
          ),
        ],
        extraItems: {
          'sit_item': TownItem(
            id: 'sit_item',
            lemma: 'sit',
            kind: ItemKind.phrase,
            level: CefrLevel.a2,
            situationId: 'bakery',
            area: NeedArea.hungry,
            tags: const {'food'},
          ),
        },
      );

      expect(
        selectDialogueRule(
          pack: pack,
          event: 'prompt',
          speakerId: 'don_rafa',
          buildingId: 'colmado',
          item: pack.items['pan'],
        )?.id,
        'fallback_prompt',
      );
      expect(
        selectDialogueRule(
          pack: pack,
          event: 'prompt',
          speakerId: 'don_rafa',
          buildingId: 'colmado',
          item: pack.items['pollo'],
        )?.id,
        'meat_only_prompt',
      );
      expect(
        selectDialogueRule(
          pack: pack,
          event: 'tap_object',
          item: pack.items['pan'],
        )?.id,
        'plural_required',
      );
      expect(
        selectDialogueRule(
          pack: pack,
          event: 'tap_object',
          item: pack.items['pollo'],
        )?.id,
        'tap_fallback',
      );

      final sitPack = buildSpanishPack(
        dialogueRules: [
          TownDialogueRule(
            id: 'sit_rule',
            criteria: const {
              'event': 'prompt',
              'itemIds': ['sit_item'],
              'itemSituationId': 'bakery',
              'itemTags': 'food',
            },
            template: '{item}',
          ),
        ],
        extraItems: pack.items,
      );
      expect(
        selectDialogueRule(
          pack: sitPack,
          event: 'prompt',
          item: sitPack.items['sit_item'],
        )?.id,
        'sit_rule',
      );
      expect(
        selectDialogueRule(
          pack: sitPack,
          event: 'prompt',
          item: sitPack.items['pan'],
        ),
        isNull,
      );

      final clock = MutableClock(baseUtcMs);
      final engine = createTestEngine(
        clock,
        TestTownProgressStore(clock),
        pack: pack,
        save: testSave(clock, building: 'colmado'),
      );
      final prompt = engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect((prompt.text, prompt.clipId), ('Fallback pan', 'clip_fb'));
      engine.dispatch(const WalkAway());
      expect(
        (engine.dispatch(
          const TapObject('ta_pan'),
        ) as TownObjectReactedEvent).clipId,
        'clip_plural',
      );
      expect(
        (engine.dispatch(
          const TapObject('ta_pollo'),
        ) as TownObjectReactedEvent).clipId,
        'clip_tap_fb',
      );
    });

    test('renderDialogueTemplate and challenges resolve custom dueWordSlot placeholders', () {
      final customRule = TownDialogueRule(
        id: 'custom_slot_ask',
        criteria: const {
          'event': 'prompt',
          'building': 'colmado',
          'speaker': 'don_rafa',
        },
        template: '¿Tienes {word} o {word:plural}?',
        clipId: 'clip_custom',
        dueWordSlot: 'word',
      );
      final pack = buildSpanishPack(dialogueRules: [customRule]);

      expect(
        renderDialogueTemplate(
          pack,
          customRule.template,
          item: pack.items['pan'],
          dueWordSlot: customRule.dueWordSlot,
        ),
        '¿Tienes pan o panes?',
      );

      final clock = MutableClock(baseUtcMs);
      final engine = createTestEngine(
        clock,
        TestTownProgressStore(clock),
        pack: pack,
        save: testSave(clock, building: 'colmado'),
      );
      expect(
        engine
            .startListeningChallenge(targetWordId: 'pan', speakerId: 'don_rafa')
            .text,
        '¿Tienes pan o panes?',
      );
      expect(
        engine
            .startSpeakingChallenge(targetWordId: 'pan', speakerId: 'don_rafa')
            .text,
        '¿Tienes pan o panes?',
      );
    });
  });
}
