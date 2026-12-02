import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  group('Free tapping (TapObject outside challenge)', () {
    test('emits TownObjectReactedEvent and never touches ProgressStore', () {
      final (:clock, :progress, :engine) = mkEnv(seed: 7);
      progress.clearLogs();

      expect(
        tapObj(engine, 'ta_mesa'),
        const TownObjectReactedEvent(
          touchAreaId: 'ta_mesa',
          itemId: 'mesa',
          clipId: 'clip_mesa',
          label: 'mesa',
        ),
      );
      expect(
        tapObj(engine, 'ta_sign'),
        const TownObjectReactedEvent(
          touchAreaId: 'ta_sign',
          itemId: null,
          clipId: null,
          label: 'Casa dulce',
        ),
      );
      expect(
        tapObj(engine, 'ta_missing'),
        const TownNoOpEvent(reason: 'unknown_touch_area'),
      );
      expectNoProgress(progress);
    });
  });

  group('Listening challenges, RepeatPrompt & WalkAway', () {
    test('auto-picks 3-4 plausible options deterministically, grades first pick only, clears need & steps down slump', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');
      progress.clearLogs();

      final pack = esPack();
      final save = mkSave(clock, building: 'colmado', money: 10, slump: 2);
      final e1 = mkEngine(clock, progress, pack: pack, seed: 99, save: save);
      final e2 = mkEngine(
        clock,
        TestProgress(clock),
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
      expect(progress.answerCalls, [
        (word: 'pan', skill: Skill.ear, ok: false),
      ]);
      expect(e1.state.activePrompt, isNotNull);
      expect((e1.needsClearedToday, e1.slumpLevel), (0, 2));

      expect(
        tapObj(e1, 'ta_pan'),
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
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');
      progress.clearLogs();

      final engine = mkEngine(
        clock,
        progress,
        seed: 3,
        save: mkSave(clock, building: 'colmado', money: 10, slump: 2),
      );
      engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        tapObj(engine, 'ta_pan'),
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
      );
      expect(progress.answerCalls, [(word: 'pan', skill: Skill.ear, ok: true)]);
      expect((engine.slumpLevel, engine.needsClearedToday), (1, 1));
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);
    });

    test('same-day clock advance refreshes state.areaNeeds on read-only TapObject dispatch', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');

      final engine = mkEngine(
        clock,
        progress,
        seed: 11,
        save: mkSave(clock, building: 'colmado'),
      );
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));

      final prompt = engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      final wrongId = prompt.options
          .firstWhere((o) => o.itemId != 'pan')
          .itemId!;
      engine.dispatch(SubmitListeningPick(wrongId));
      engine.dispatch(const WalkAway());
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);

      clock.advanceMs(11 * 60000);
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.none);

      tapObj(engine, 'ta_pan');
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
    });

    test('WalkAway closes prompt without grading or clearing need', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');
      progress.clearLogs();

      final engine = mkEngine(clock, progress, seed: 5);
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
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');
      dueWord(progress, clock, 'pollo');
      progress.clearLogs();

      final pack = esPack();
      final lEngine = mkEngine(
        clock,
        progress,
        pack: pack,
        seed: 31,
        save: mkSave(clock, building: 'colmado', money: 10, slump: 2),
      );

      lEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        (tapObj(lEngine, 'ta_pan') as TownListeningOutcomeEvent).correct,
        isTrue,
      );
      expect((lEngine.needsClearedToday, lEngine.slumpLevel), (1, 1));
      expect(
        lEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      lEngine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(
        (tapObj(lEngine, 'ta_pan') as TownListeningOutcomeEvent).correct,
        isTrue,
      );
      expect((lEngine.needsClearedToday, lEngine.slumpLevel), (1, 1));

      final sClock = TestClock();
      final sProgress = TestProgress(sClock);
      dueMouthOnly(sProgress, sClock, 'pan');
      dueWord(sProgress, sClock, 'pollo');
      sProgress.clearLogs();

      final sEngine = mkEngine(
        sClock,
        sProgress,
        pack: pack,
        seed: 32,
        save: mkSave(sClock, building: 'colmado', money: 10, slump: 2),
      );

      sEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(say(sEngine, ['pan']).kind, TownSpeechOutcomeKind.accepted);
      expect((sEngine.needsClearedToday, sEngine.slumpLevel), (1, 1));
      expect(
        sEngine.state.areaNeeds[NeedArea.hungry],
        isNot(NeedSeverity.none),
      );

      sEngine.startSpeakingChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect(say(sEngine, ['pan']).kind, TownSpeechOutcomeKind.accepted);
      expect((sEngine.needsClearedToday, sEngine.slumpLevel), (1, 1));
    });

    test('reviewing due side words (area == null, core or non-core) and non-core words (isCore == false) via listening or speaking never credits needsClearedToday or slump recovery', () {
      for (final itemCase in [
        (
          id: 'item_table',
          lemma: 'taburete',
          area: null as NeedArea?,
          core: false,
        ),
        (
          id: 'item_table_core',
          lemma: 'escritorio',
          area: null as NeedArea?,
          core: true,
        ),
        (
          id: 'non_core_hungry',
          lemma: 'aperitivo',
          area: NeedArea.hungry as NeedArea?,
          core: false,
        ),
      ]) {
        final pack = esPack(
          extraItems: {
            itemCase.id: tItem(
              itemCase.id,
              lemma: itemCase.lemma,
              area: itemCase.area,
              core: itemCase.core,
            ),
          },
        );

        final lClock = TestClock();
        final lProgress = TestProgress(lClock);
        dueWord(lProgress, lClock, 'pan');
        dueWord(lProgress, lClock, itemCase.id);
        lProgress.clearLogs();

        final lEngine = mkEngine(
          lClock,
          lProgress,
          pack: pack,
          seed: 33,
          save: mkSave(lClock, building: 'colmado', money: 10, slump: 2),
        );
        expect(
          lEngine.state.areaNeeds[NeedArea.hungry],
          isNot(NeedSeverity.none),
        );

        lEngine.startListeningChallenge(
          targetWordId: itemCase.id,
          speakerId: 'don_rafa',
          optionItemIds: [itemCase.id, 'pan', 'pollo', 'bollo'],
        );
        final listenOutcome = lEngine.dispatch(
          SubmitListeningPick(itemCase.id),
        ) as TownListeningOutcomeEvent;
        expect(listenOutcome.correct, isTrue);
        expect((lEngine.needsClearedToday, lEngine.slumpLevel), (0, 2));
        expect(
          lEngine.state.areaNeeds[NeedArea.hungry],
          isNot(NeedSeverity.none),
        );

        final sClock = TestClock();
        final sProgress = TestProgress(sClock);
        dueWord(sProgress, sClock, 'pan');
        dueMouthOnly(sProgress, sClock, itemCase.id);
        sProgress.clearLogs();

        final sEngine = mkEngine(
          sClock,
          sProgress,
          pack: pack,
          seed: 34,
          save: mkSave(sClock, building: 'colmado', money: 10, slump: 2),
        );
        expect(
          sEngine.state.areaNeeds[NeedArea.hungry],
          isNot(NeedSeverity.none),
        );

        sEngine.startSpeakingChallenge(
          targetWordId: itemCase.id,
          speakerId: 'don_rafa',
          sceneItemIds: [itemCase.id, 'pan', 'pollo'],
        );
        expect(
          say(sEngine, [itemCase.lemma]).kind,
          TownSpeechOutcomeKind.accepted,
        );
        expect((sEngine.needsClearedToday, sEngine.slumpLevel), (0, 2));
        expect(
          sEngine.state.areaNeeds[NeedArea.hungry],
          isNot(NeedSeverity.none),
        );
      }
    });
  });

  group('Speaking grading & normalization', () {
    test('top-1 only: never accepts alternatives[1..n]', () {
      final (:clock, :progress, :engine) = mkEnv(seed: 1);

      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
        sceneItemIds: const ['pollo', 'bollo', 'pan'],
      );

      final ev1 = say(engine, ['bollo', 'pollo']);
      expect(
        (ev1.kind, ev1.matchedItemId),
        (TownSpeechOutcomeKind.wrongValidItem, 'bollo'),
      );
      expect(progress.answerCalls, isEmpty);

      engine.retrySpeakingPrompt();
      expect(
        say(engine, ['xyzgarble', 'pollo']).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
      expect(progress.answerCalls, isEmpty);
    });

    test('digit-to-word normalization, token boundaries, and synonyms', () {
      final pack = esPack();
      expect(normalizeTownSpeech(pack, '3 panes!'), ' tres panes ');
      expect(normalizeTownSpeech(pack, '2 panes'), ' dos panes ');

      expect(
        matchSpeech(pack, ['empanada'], 'pan', const ['pan', 'bollo']).kind,
        TownSpeechOutcomeKind.unrecognized,
      );
      expect(
        matchSpeech(pack, ['3 panes'], 'pan', const ['pan', 'bollo']).kind,
        TownSpeechOutcomeKind.accepted,
      );

      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'espejuelos', skill: Skill.mouth);
      progress.clearLogs();

      final engine = mkEngine(clock, progress, pack: pack, seed: 2);
      engine.startSpeakingChallenge(
        targetWordId: 'espejuelos',
        sceneItemIds: const ['espejuelos', 'pan'],
      );
      expect(
        say(engine, ['quiero gafas']).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(progress.answerCalls, [
        (word: 'espejuelos', skill: Skill.mouth, ok: true),
      ]);
      expect(progress.isFullyLearned('espejuelos'), isTrue);
      expect(engine.state.areaNeeds[NeedArea.tired], NeedSeverity.none);
    });

    test('longest-match precedence resolves overlapping multi-word scene items ("pan" vs "pan dulce") and breaks ties in favor of target', () {
      final pack = esPack(
        extraItems: {
          'pan_dulce': tItem(
            'pan_dulce',
            lemma: 'pan dulce',
            area: NeedArea.hungry,
            tags: const {'food', 'bakery'},
          ),
          'pan_tie': tItem(
            'pan_tie',
            lemma: 'pan',
            area: NeedArea.hungry,
            tags: const {'food', 'bakery'},
          ),
        },
      );
      const scene = ['pan', 'pan_dulce', 'bollo'];

      final wrong = matchSpeech(pack, ['quiero pan dulce'], 'pan', scene);
      expect(
        (wrong.kind, wrong.matchedItemId),
        (TownSpeechOutcomeKind.wrongValidItem, 'pan_dulce'),
      );

      final right = matchSpeech(pack, ['pan dulce'], 'pan_dulce', scene);
      expect(
        (right.kind, right.matchedItemId),
        (TownSpeechOutcomeKind.accepted, 'pan_dulce'),
      );

      final carrier = matchSpeech(pack, ['quiero pan'], 'pan', scene);
      expect(
        (carrier.kind, carrier.matchedItemId),
        (TownSpeechOutcomeKind.accepted, 'pan'),
      );

      final tie = matchSpeech(pack, ['pan'], 'pan', const ['pan', 'pan_tie']);
      expect(
        (tie.kind, tie.matchedItemId),
        (TownSpeechOutcomeKind.accepted, 'pan'),
      );
    });

    test('wrongValidItem -> retry succeeds cleanly OR confirm/BuyItem records clean mouth miss (ear untouched)', () async {
      final clock = TestClock();
      final progress = TestProgress(clock);
      progress.markMet('pollo');
      progress.answer('pollo', Skill.ear, ok: true);
      progress.answer('pollo', Skill.ear, ok: true);
      clock.advanceDays(3);
      progress.clearLogs();

      final engine = mkEngine(
        clock,
        progress,
        seed: 11,
        economy: kShop,
        money: 20,
      )..dispatch(const TravelTo('colmado'));

      engine.startSpeakingChallenge(
        targetWordId: 'pollo',
        speakerId: 'don_rafa',
      );
      expect(say(engine, ['bollo']).kind, TownSpeechOutcomeKind.wrongValidItem);
      expect(engine.state.activePrompt?.kind, TownPromptKind.wrongItemConfirm);
      expect(progress.answerCalls, isEmpty);

      expect(say(engine, ['pollo']).kind, TownSpeechOutcomeKind.accepted);
      expect(progress.answerCalls.length, 1);
      expect(progress.answerCalls.single.ok, isTrue);

      dueWord(progress, clock, 'sopa');
      progress.clearLogs();

      final emitted = <TownEvent>[];
      final sub = engine.events.listen(emitted.add);
      addTearDown(sub.cancel);

      engine.startSpeakingChallenge(
        targetWordId: 'sopa',
        speakerId: 'don_rafa',
      );
      final wrongSafe = say(engine, ['pan']);
      expect(
        (wrongSafe.kind, wrongSafe.matchedItemId),
        (TownSpeechOutcomeKind.wrongValidItem, 'pan'),
      );

      expect(
        engine.dispatch(const BuyItem('pan')),
        isA<TownInventoryChangedEvent>(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(progress.answerCalls, [
        (word: 'sopa', skill: Skill.mouth, ok: false),
      ]);
      expect(progress.answerCalls.any((c) => c.skill == Skill.ear), isFalse);
      expect(engine.state.activePrompt, isNull);
      expect(engine.state.areaNeeds[NeedArea.hungry], isNot(NeedSeverity.none));
      expect(
        emitted.any(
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
      say(engine, ['bollo']);
      expect(
        (engine.confirmWrongSpokenItem() as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.missed,
      );
      expect(progress.answerCalls, [
        (word: 'sopa', skill: Skill.mouth, ok: false),
      ]);
    });

    test('unrecognized / low-confidence / empty / error ASR carry zero penalty; null confidence allowed', () {
      final (:clock, :progress, :engine) = mkEnv(seed: 4);
      engine.startSpeakingChallenge(targetWordId: 'pan', speakerId: 'don_rafa');

      for (final ev in [
        say(engine, ['pan'], confidence: 0.2),
        say(engine, ['pan'], confidence: double.nan),
        say(engine, ['   ']),
        say(engine, [], error: 'no-speech'),
        say(engine, ['blabla']),
      ]) {
        expect(
          (ev.kind, ev.responseText, ev.clipId),
          (TownSpeechOutcomeKind.unrecognized, '¿Perdón?', 'clip_pardon'),
        );
      }
      expect(progress.answerCalls, isEmpty);
      expect(engine.state.activePrompt?.kind, TownPromptKind.speaking);

      expect(
        say(engine, ['pan'], confidence: null).kind,
        TownSpeechOutcomeKind.accepted,
      );
      expect(progress.answerCalls.length, 1);
    });

    test('Arabic / RTL pack speech normalization & digit expansion works', () {
      final arPack = TestPack(
        language: arLang(),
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
          'khobz': tItem(
            'khobz',
            lemma: 'خبز',
            forms: const {'singular': 'خبز', 'plural': 'أرغفة'},
          ),
          'shai': tItem('shai', lemma: 'شاي'),
        },
        digitWords: const {'٣': 'ثلاثة'},
      );

      expect(normalizeTownSpeech(arPack, '٣ أَرْغِفَة'), ' ثلاثة ارغفة ');
      expect(
        matchSpeech(
          arPack,
          ['٣ أَرْغِفَة'],
          'khobz',
          const ['khobz', 'shai'],
        ).kind,
        TownSpeechOutcomeKind.accepted,
      );
    });
  });

  group('Max-1-due-word guard', () {
    test('rejects >1 due word IDs, due line words, and multi-slot rules', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      dueWord(progress, clock, 'pan');
      dueWord(progress, clock, 'sopa');

      final engine = mkEngine(clock, progress, seed: 7);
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
          tRule('bad_slot', 'x', dueWordSlot: 'a, b'),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );
      expect(
        () => assertRuleMaxOneDueWord(
          tRule('bad_placeholders', '{itemA} {itemB}'),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );
      expect(
        () => assertRuleMaxOneDueWord(
          tRule('bad_criteria', '{item}', criteria: const {'maxDueWords': 2}),
        ),
        throwsA(isA<TownDueWordGuardError>()),
      );

      progress.answer('sopa', Skill.ear, ok: true);
      final okPrompt = engine.startListeningChallenge(
        targetWordId: 'pan',
        lineWordIds: const ['pan', 'sopa'],
        rule: tRule(
          'ok_rule',
          '{speaker} {place} {item} {count}',
          dueWordSlot: 'item',
        ),
      );
      expect(okPrompt.dueWordId, 'pan');
    });

    test('canonicalizes id and lemma forms so passing the same word as both does not falsely throw', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      final pack = esPack(
        extraItems: {
          'cafe': tItem('cafe', lemma: 'café', area: NeedArea.hungry),
        },
      );
      dueWord(progress, clock, 'cafe');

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

      final lClock = TestClock();
      final lProgress = TestProgress(lClock);
      dueWord(lProgress, lClock, 'café');
      expect(
        () => assertGradedLineMaxOneDueWord(
          pack: pack,
          progress: lProgress,
          atMs: lClock.nowMs(),
          targetWordId: 'cafe',
          dueWordIds: const ['café'],
          lineWordIds: const ['café'],
        ),
        returnsNormally,
      );

      dueWord(progress, clock, 'pan');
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
      final pack = esPack(
        rules: [
          tRule(
            'fallback_prompt',
            'Fallback {item}',
            criteria: const {
              'event': 'prompt',
              'building': 'colmado',
              'speaker': 'don_rafa',
            },
            clipId: 'clip_fb',
          ),
          tRule(
            'meat_only_prompt',
            'Meat {item}',
            criteria: const {
              'event': 'prompt',
              'building': 'colmado',
              'speaker': 'don_rafa',
              'itemId': 'pollo',
              'itemTags': ['food', 'meat'],
            },
            clipId: 'clip_meat',
          ),
          tRule(
            'plural_required',
            'Plural {item:plural}',
            criteria: const {
              'event': 'tap_object',
              'itemKind': 'word',
              'itemLevel': ['a1'],
              'itemArea': 'hungry',
              'itemSpeakingTier': 'active',
              'itemTag': 'food',
              'requiredForms': ['plural'],
            },
            clipId: 'clip_plural',
          ),
          tRule(
            'tap_fallback',
            'Tap',
            criteria: const {'event': 'tap_object'},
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

      String? pick(
        TownPack p,
        String event,
        String itemId, {
        String? speaker,
        String? building,
      }) => selectDialogueRule(
        pack: p,
        event: event,
        speakerId: speaker,
        buildingId: building,
        item: p.items[itemId],
      )?.id;

      expect(
        pick(pack, 'prompt', 'pan', speaker: 'don_rafa', building: 'colmado'),
        'fallback_prompt',
      );
      expect(
        pick(pack, 'prompt', 'pollo', speaker: 'don_rafa', building: 'colmado'),
        'meat_only_prompt',
      );
      expect(pick(pack, 'tap_object', 'pan'), 'plural_required');
      expect(pick(pack, 'tap_object', 'pollo'), 'tap_fallback');

      final sitPack = esPack(
        rules: [
          tRule(
            'sit_rule',
            '{item}',
            criteria: const {
              'event': 'prompt',
              'itemIds': ['sit_item'],
              'itemSituationId': 'bakery',
              'itemTags': 'food',
            },
          ),
        ],
        extraItems: pack.items,
      );
      expect(pick(sitPack, 'prompt', 'sit_item'), 'sit_rule');
      expect(pick(sitPack, 'prompt', 'pan'), isNull);

      final clock = TestClock();
      final engine = mkEngine(
        clock,
        TestProgress(clock),
        pack: pack,
        save: mkSave(clock, building: 'colmado'),
      );
      final prompt = engine.startListeningChallenge(
        targetWordId: 'pan',
        speakerId: 'don_rafa',
      );
      expect((prompt.text, prompt.clipId), ('Fallback pan', 'clip_fb'));
      engine.dispatch(const WalkAway());
      expect(
        (tapObj(engine, 'ta_pan') as TownObjectReactedEvent).clipId,
        'clip_plural',
      );
      expect(
        (tapObj(engine, 'ta_pollo') as TownObjectReactedEvent).clipId,
        'clip_tap_fb',
      );
    });

    test('renderDialogueTemplate and challenges resolve custom dueWordSlot placeholders', () {
      final customRule = tRule(
        'custom_slot_ask',
        '¿Tienes {word} o {word:plural}?',
        criteria: const {
          'event': 'prompt',
          'building': 'colmado',
          'speaker': 'don_rafa',
        },
        clipId: 'clip_custom',
        dueWordSlot: 'word',
      );
      final pack = esPack(rules: [customRule]);

      expect(
        renderDialogueTemplate(
          pack,
          customRule.template,
          item: pack.items['pan'],
          dueWordSlot: customRule.dueWordSlot,
        ),
        '¿Tienes pan o panes?',
      );

      final clock = TestClock();
      final engine = mkEngine(
        clock,
        TestProgress(clock),
        pack: pack,
        save: mkSave(clock, building: 'colmado'),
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
