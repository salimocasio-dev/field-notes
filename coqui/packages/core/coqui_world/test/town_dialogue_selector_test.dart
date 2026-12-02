import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  group('DialogueSelector specificity & criterion matching', () {
    test('ranks specificity across speaker, place, room, timeBlock, activeNeed/need, recentEvent, level, worldFlags, itemTags, promptKind, count, countRange, and agreement', () {
      final pack = esPack(
        rules: [
          tRule('r_generic', 'Generic', criteria: const {'event': 'order'}),
          tRule(
            'r_speaker_place',
            'Speaker+Place',
            criteria: const {
              'event': 'order',
              'speaker': 'colmado_clerk',
              'place': 'grocery_store',
            },
          ),
          tRule(
            'r_room_time_need',
            'Room+Time+Need',
            criteria: const {
              'event': 'order',
              'speaker': 'colmado_clerk',
              'place': 'grocery_store',
              'room': 'counter',
              'timeBlock': 'afternoon',
              'activeNeed': 'hungry',
              'recentEvent': 'arrived',
              'level': 'a2',
              'promptKind': 'speaking',
              'countRange': '2-5',
              'agreement': 'pl',
              'itemTags': ['colmado', 'countable'],
              'worldFlags': {'hasBasket': true, 'mood': 'cheerful'},
            },
          ),
          tRule(
            'r_exact_count_plus',
            'ExactCount+NeedAlias',
            criteria: const {
              'event': 'order',
              'speaker': 'colmado_clerk',
              'place': 'grocery_store',
              'room': 'counter',
              'timeBlock': 'afternoon',
              'need': 'hungry',
              'recentEvent': 'arrived',
              'level': 'a2',
              'promptKind': 'speaking',
              'count': 3,
              'countRange': [2, 5],
              'agreement': 'pl',
              'itemTags': ['colmado', 'countable'],
              'worldFlags': ['hasBasket', 'vip'],
            },
          ),
        ],
      );

      final selector = DialogueSelector(pack);
      final apple = tItem(
        'apple',
        lemma: 'manzana',
        area: NeedArea.hungry,
        tags: const {'colmado', 'countable'},
        forms: const {
          'singular': 'manzana',
          'plural': 'manzanas',
          'gender': 'f',
        },
      );

      final baseContext = DialogueContext(
        event: 'order',
        speaker: 'colmado_clerk',
        place: 'grocery_store',
        room: 'counter',
        timeBlock: TownTimeBlock.afternoon,
        activeNeed: NeedArea.hungry,
        recentEvent: 'arrived',
        level: CefrLevel.a2,
        promptKind: TownPromptKind.speaking,
        count: 3,
        item: apple,
        worldFlags: const {'hasBasket': true, 'mood': 'cheerful', 'vip': false},
      );

      expect(selector.select(baseContext)?.id, 'r_room_time_need');

      final withVip = DialogueContext(
        event: 'order',
        speaker: 'colmado_clerk',
        place: 'grocery_store',
        room: 'counter',
        timeBlock: TownTimeBlock.afternoon,
        activeNeed: NeedArea.hungry,
        recentEvent: 'arrived',
        level: CefrLevel.a2,
        promptKind: TownPromptKind.speaking,
        count: 3,
        item: apple,
        worldFlags: const {'hasBasket': true, 'mood': 'cheerful', 'vip': true},
      );
      expect(selector.select(withVip)?.id, 'r_exact_count_plus');

      final wrongCount = DialogueContext(
        event: 'order',
        speaker: 'colmado_clerk',
        place: 'grocery_store',
        room: 'counter',
        timeBlock: TownTimeBlock.afternoon,
        activeNeed: NeedArea.hungry,
        recentEvent: 'arrived',
        level: CefrLevel.a2,
        promptKind: TownPromptKind.speaking,
        count: 1,
        item: apple,
        worldFlags: const {'hasBasket': true, 'mood': 'cheerful', 'vip': true},
      );
      expect(selector.select(wrongCount)?.id, 'r_speaker_place');
    });

    test('top-level worldFlag criteria (weather, curriculumPart) require presence and exact match', () {
      final pack = esPack(
        rules: [
          tRule(
            'r_greet_base',
            'Hola',
            criteria: const {'event': 'greet', 'speaker': 'vecina'},
          ),
          tRule(
            'r_weather_stormy',
            'Tormenta',
            criteria: const {
              'event': 'greet',
              'speaker': 'vecina',
              'weather': 'stormy',
            },
          ),
          tRule(
            'r_part7',
            'Parte 7',
            criteria: const {
              'event': 'greet',
              'speaker': 'vecina',
              'curriculumPart': 'part7',
            },
          ),
        ],
      );

      final selector = DialogueSelector(pack);

      expect(
        selector.select(DialogueContext(event: 'greet', speaker: 'vecina'))?.id,
        'r_greet_base',
      );
      expect(
        selector
            .select(
              DialogueContext(
                event: 'greet',
                speaker: 'vecina',
                worldFlags: const {'weather': 'sunny'},
              ),
            )
            ?.id,
        'r_greet_base',
      );
      expect(
        selector
            .select(
              DialogueContext(
                event: 'greet',
                speaker: 'vecina',
                worldFlags: const {'weather': 'stormy'},
              ),
            )
            ?.id,
        'r_weather_stormy',
      );
      expect(
        selector
            .select(
              DialogueContext(
                event: 'greet',
                speaker: 'vecina',
                worldFlags: const {'curriculumPart': 'part7'},
              ),
            )
            ?.id,
        'r_part7',
      );
    });

    test('PR #635 regression: item_bed (tired) + duena at home picks rule_need_tired_prompt, never rule_need_bills_prompt', () {
      final bed = tItem(
        'item_bed',
        lemma: 'cama',
        area: NeedArea.tired,
        core: true,
      );
      final pack = esPack(
        extraItems: {'item_bed': bed},
        rules: [
          tRule(
            'rule_need_bills_prompt',
            'Bills prompt',
            criteria: const {
              'building': 'home',
              'speaker': 'duena',
              'activeNeed': 'bills',
              'event': 'prompt',
              'promptKind': 'listening',
            },
          ),
          tRule(
            'rule_need_tired_prompt',
            'Tired prompt',
            criteria: const {
              'building': 'home',
              'speaker': 'duena',
              'activeNeed': 'tired',
              'event': 'prompt',
              'promptKind': 'listening',
            },
          ),
        ],
      );

      final selector = DialogueSelector(pack);
      final picked = selector.select(
        DialogueContext(
          event: 'prompt',
          speaker: 'duena',
          place: 'home',
          promptKind: TownPromptKind.listening,
          item: bed,
        ),
      );
      expect(picked?.id, 'rule_need_tired_prompt');

      // Also verifies `need` alias matches activeNeed / item.area.
      final aliasPack = esPack(
        extraItems: {'item_bed': bed},
        rules: [
          tRule(
            'rule_need_bills_alias',
            'Bills alias',
            criteria: const {'event': 'prompt', 'need': 'bills'},
          ),
          tRule(
            'rule_need_tired_alias',
            'Tired alias',
            criteria: const {'event': 'prompt', 'need': 'tired'},
          ),
        ],
      );
      expect(
        DialogueSelector(aliasPack)
            .select(
              DialogueContext(event: 'prompt', activeNeed: NeedArea.tired),
            )
            ?.id,
        'rule_need_tired_alias',
      );
      expect(
        DialogueSelector(aliasPack)
            .select(DialogueContext(event: 'prompt', item: bed))
            ?.id,
        'rule_need_tired_alias',
      );
    });
  });

  group('DialogueSelector cooldowns & TownWorldEngine integration', () {
    test('cooldownTicks > 0 blocks reselection until ticked down; cooldownTicks == 0 repeats immediately', () {
      final pack = esPack(
        rules: [
          TownDialogueRule(
            id: 'r_cd2',
            criteria: const {'event': 'greet', 'speaker': 'duena'},
            template: 'Line A',
            cooldownTicks: 2,
          ),
          TownDialogueRule(
            id: 'r_cd0',
            criteria: const {'event': 'greet'},
            template: 'Line B',
            cooldownTicks: 0,
          ),
        ],
      );

      final selector = DialogueSelector(pack);
      final ctx = DialogueContext(event: 'greet', speaker: 'duena');

      expect(selector.select(ctx)?.id, 'r_cd2');
      expect(selector.remainingCooldown('r_cd2'), 2);
      expect(selector.isOnCooldown('r_cd2'), isTrue);

      expect(selector.select(ctx)?.id, 'r_cd0');
      expect(selector.select(ctx)?.id, 'r_cd0');

      selector.tickCooldowns();
      expect(selector.remainingCooldown('r_cd2'), 1);
      expect(selector.select(ctx)?.id, 'r_cd0');

      selector.tickCooldowns();
      expect(selector.remainingCooldown('r_cd2'), 0);
      expect(selector.isOnCooldown('r_cd2'), isFalse);
      expect(selector.select(ctx)?.id, 'r_cd2');
    });

    test('TownWorldEngine syncs DialogueSelector cooldowns across SleepAtHome and exportSave/loadSave', () {
      final clock = TestClock();
      final progress = TestProgress(clock);
      final pack = TestPack(
        language: Language.spanish,
        layout: esPack().layout,
        items: esPack().items,
        rooms: esPack().rooms,
        npcs: {
          'duena': TownNpc(
            id: 'duena',
            name: 'Doña Carmen',
            role: 'landlord',
            homeBuildingId: 'home',
            appearance: testApp(),
          ),
        },
        dialogueRules: [
          TownDialogueRule(
            id: 'home_greet_cd2',
            criteria: const {
              'event': 'greet',
              'building': 'home',
              'speaker': 'duena',
            },
            template: 'Primary greet',
            cooldownTicks: 2,
            clipId: 'clip_1',
          ),
          TownDialogueRule(
            id: 'home_greet_fallback',
            criteria: const {'event': 'greet', 'building': 'home'},
            template: 'Fallback greet',
            cooldownTicks: 0,
            clipId: 'clip_2',
          ),
        ],
      );

      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
        initialAppearance: testApp(),
      );

      final e1 = engine.dispatch(const TapPerson('duena')) as TownDialogueEvent;
      expect(e1.ruleId, 'home_greet_cd2');
      expect(engine.exportSave().dialogueCooldowns, {'home_greet_cd2': 2});

      final e2 = engine.dispatch(const TapPerson('duena')) as TownDialogueEvent;
      expect(e2.ruleId, 'home_greet_fallback');

      final saved = engine.exportSave();
      final restored = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(7),
        initialAppearance: testApp(),
        initialSave: saved,
      );
      expect(restored.exportSave().dialogueCooldowns, {'home_greet_cd2': 2});

      restored.dispatch(const SleepAtHome());
      expect(restored.exportSave().dialogueCooldowns, {'home_greet_cd2': 1});
      expect(
        (restored.dispatch(
          const TapPerson('duena'),
        ) as TownDialogueEvent).ruleId,
        'home_greet_fallback',
      );

      restored.dispatch(const SleepAtHome());
      expect(restored.exportSave().dialogueCooldowns, isEmpty);
      expect(
        (restored.dispatch(
          const TapPerson('duena'),
        ) as TownDialogueEvent).ruleId,
        'home_greet_cd2',
      );
    });
  });

  group('DialogueSelector deterministic tie-breaking', () {
    test('identical Rng seeds produce identical sequences regardless of dialogueRules order; different seeds diverge', () {
      final rulesForward = [
        for (var i = 0; i < 6; i++)
          tRule(
            'tied_$i',
            'Line $i',
            criteria: const {'event': 'greet', 'speaker': 'vecino'},
          ),
      ];
      final rulesReversed = rulesForward.reversed.toList();

      List<String?> runSequence(List<TownDialogueRule> rules, int seed) {
        final selector = DialogueSelector(esPack(rules: rules));
        final rng = Mulberry32(seed);
        final ctx = DialogueContext(event: 'greet', speaker: 'vecino');
        return [
          for (var i = 0; i < 12; i++) selector.select(ctx, rng: rng)?.id,
        ];
      }

      final seqA1 = runSequence(rulesForward, 12345);
      final seqA2 = runSequence(rulesReversed, 12345);
      final seqB = runSequence(rulesForward, 99999);

      expect(seqA1, seqA2);
      expect(seqA1.toSet().length, greaterThan(1));
      expect(seqA1, isNot(equals(seqB)));
    });
  });

  group('DialogueSelector max-1-due-word enforcement', () {
    test('skips structurally multi-slot graded rules and falls back to valid 1-slot rule', () {
      final pan = tItem('pan', lemma: 'pan', area: NeedArea.hungry);
      final pack = esPack(
        rules: [
          tRule(
            'bad_multi_slot',
            '{itemA} and {itemB}',
            criteria: const {
              'event': 'prompt',
              'speaker': 'don_rafa',
              'building': 'colmado',
            },
            dueWordSlot: 'itemA',
          ),
          tRule(
            'bad_max_due_words',
            '{item}',
            criteria: const {
              'event': 'prompt',
              'speaker': 'don_rafa',
              'maxDueWords': 2,
            },
            dueWordSlot: 'item',
          ),
          tRule(
            'valid_one_slot',
            'Quiero {item}.',
            criteria: const {'event': 'prompt'},
            dueWordSlot: 'item',
          ),
        ],
      );

      final selector = DialogueSelector(pack);
      final picked = selector.select(
        DialogueContext(
          event: 'prompt',
          speaker: 'don_rafa',
          place: 'colmado',
          promptKind: TownPromptKind.speaking,
          item: pan,
        ),
      );
      expect(picked?.id, 'valid_one_slot');

      // Without valid fallback, returns null rather than selecting invalid graded rule.
      final badOnlyPack = esPack(rules: [pack.dialogueRules.first]);
      expect(
        DialogueSelector(badOnlyPack).select(
          DialogueContext(
            event: 'prompt',
            speaker: 'don_rafa',
            place: 'colmado',
            promptKind: TownPromptKind.speaking,
            item: pan,
          ),
        ),
        isNull,
      );
    });

    test('runtime dueWordIds check skips rules whose line words contain >1 due word when graded, allows <=1 due word, and ignores ungraded rules', () {
      final pan = tItem('pan', lemma: 'pan', area: NeedArea.hungry);
      final cafe = tItem('cafe', lemma: 'café', area: NeedArea.hungry);
      final pack = esPack(
        extraItems: {'cafe': cafe},
        rules: [
          tRule(
            'specific_two_line_words',
            'Tienes {item}?',
            criteria: const {
              'event': 'prompt',
              'speaker': 'don_rafa',
              'lineWordIds': ['café'],
            },
            dueWordSlot: 'item',
          ),
          tRule(
            'fallback_single_word',
            'Mira {item}.',
            criteria: const {'event': 'prompt'},
            dueWordSlot: 'item',
          ),
          tRule(
            'ungraded_chat',
            'Charla con {item}.',
            criteria: const {
              'event': 'chat',
              'lineWordIds': ['pan', 'café'],
            },
          ),
        ],
      );

      final selector = DialogueSelector(pack);

      // Both pan and cafe are due -> specific_two_line_words hits 2 due words -> skipped.
      expect(
        selector
            .select(
              DialogueContext(
                event: 'prompt',
                speaker: 'don_rafa',
                promptKind: TownPromptKind.listening,
                item: pan,
                dueWordIds: const {'pan', 'cafe'},
              ),
            )
            ?.id,
        'fallback_single_word',
      );

      // Only pan is due -> specific_two_line_words has 1 due word -> allowed.
      expect(
        selector
            .select(
              DialogueContext(
                event: 'prompt',
                speaker: 'don_rafa',
                promptKind: TownPromptKind.listening,
                item: pan,
                dueWordIds: const {'pan'},
              ),
            )
            ?.id,
        'specific_two_line_words',
      );

      // Ungraded context/rule is unaffected.
      expect(
        selector
            .select(
              DialogueContext(
                event: 'chat',
                item: pan,
                dueWordIds: const {'pan', 'cafe'},
                graded: false,
              ),
            )
            ?.id,
        'ungraded_chat',
      );
    });

    test('treats list-valued promptKind criteria containing listening/speaking as graded even when context.graded is null and context.promptKind is dialogue', () {
      final pan = tItem('pan', lemma: 'pan', area: NeedArea.hungry);
      final pack = esPack(
        rules: [
          tRule(
            'bad_list_prompt_kind',
            '{itemA} and {itemB}',
            criteria: const {
              'event': 'prompt',
              'promptKind': ['dialogue', 'speaking'],
            },
          ),
        ],
      );

      final selector = DialogueSelector(pack);
      final picked = selector.select(
        DialogueContext(
          event: 'prompt',
          promptKind: TownPromptKind.dialogue,
          item: pan,
        ),
      );
      expect(picked, isNull);
    });
  });
}
