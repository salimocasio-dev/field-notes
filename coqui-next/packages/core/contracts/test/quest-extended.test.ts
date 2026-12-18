import { readFileSync } from 'node:fs';
import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  INK_KNOT_MAX_LENGTH,
  QUEST_CONDITION_KINDS,
  QUEST_DRAW_CHOICES_MAX,
  QUEST_EFFECT_KINDS,
  QUEST_EXTENDED_CONDITION_KINDS,
  QUEST_EXTENDED_EFFECT_KINDS,
  QUEST_EXTENDED_TRIGGER_KINDS,
  QUEST_TAP_ANY_MAX,
  QUEST_TRIGGER_KINDS,
  QUEST_WRONG_HINTS_MAX,
  createDeclarativeQuestSchema,
  createExtendedDeclarativeQuestSchema,
  createWorldIdSchemas,
  type DeclarativeQuest,
  type ExtendedDeclarativeQuestInput,
  type ExtendedQuestCondition,
  type ExtendedQuestEffect,
  type ExtendedQuestTrigger,
  type QuestCondition,
  type QuestEffect,
  type QuestTrigger,
  type WorldManifest,
} from '../src/index';
import { HOUSE_MANIFEST, extendedSchema, line, validHouseQuest } from './quest-extended-support';
import { ids as coreIds, questSchema, validQuest, withValue } from './quest-support';

type Json = Record<string, unknown>;

function paths(input: unknown): unknown[] {
  const result = extendedSchema.safeParse(input);
  return result.success ? [] : result.error.issues.map((issue) => issue.path);
}

function stepsOf(quest: Json): Json[] {
  return quest['steps'] as Json[];
}

// The index of a house step by its stepId.
function at(stepId: string): number {
  const index = stepsOf(validHouseQuest()).findIndex((s) => s['stepId'] === stepId);
  if (index < 0) throw new Error(`no step ${stepId}`);
  return index;
}

function patched(stepId: string, patch: Json): Json {
  const base = validHouseQuest();
  const index = at(stepId);
  stepsOf(base)[index] = { ...stepsOf(base)[index], ...patch };
  return base;
}

describe('the house quest', () => {
  test('parses and materialises the defaults', () => {
    const result = extendedSchema.safeParse(validHouseQuest());
    expect(result.error?.issues).toBeUndefined();
    const first = result.data?.steps[0];
    expect(first?.wrongHints).toEqual([]);
    expect(first?.interruptibleAudio).toBe(true);
    expect(first?.skipIf).toEqual([]);
    expect(first?.helpLine).toBeUndefined();
    const drink = result.data?.steps.find((s) => s.stepId === 'q6DrinkWater');
    expect(drink?.interruptibleAudio).toBe(false);
  });

  test('stays within the step and line limits', () => {
    const steps = stepsOf(validHouseQuest());
    expect(steps.length).toBeLessThanOrEqual(32);
    for (const s of steps) expect((s['lines'] as unknown[]).length).toBeLessThanOrEqual(6);
  });

  test('uses every new kind and every new step field', () => {
    const steps = stepsOf(validHouseQuest());
    const triggers = new Set<unknown>();
    const conditions = new Set<unknown>();
    const effects = new Set<unknown>();
    const fields = new Set<string>();
    const collect = (items: unknown, into: Set<unknown>): void => {
      for (const item of items as Json[]) into.add(item['kind']);
    };
    for (const s of steps) {
      const trigger = s['trigger'] as Json;
      triggers.add(trigger['kind']);
      collect(s['preconditions'], conditions);
      collect(s['skipIf'] ?? [], conditions);
      collect(s['effects'], effects);
      for (const key of [
        'inkKnot',
        'helpLine',
        'wrongHints',
        'interruptibleAudio',
        'skipIf',
        'doorway',
      ]) {
        if (key in s) fields.add(key);
      }
      for (const option of (trigger['options'] ?? []) as Json[]) {
        collect(option['effects'], effects);
        if (trigger['speech'] !== null) fields.add('spokenChoice');
        if (trigger['buttons'] === false && trigger['speech'] === null) fields.add('tapsOnlyChoice');
        if ((option['entityIds'] as unknown[]).length > 0) fields.add('optionEntityIds');
        if ((option['lines'] as unknown[]).length > 0) fields.add('optionLines');
      }
      for (const hint of (s['wrongHints'] ?? []) as Json[]) {
        triggers.add(`hint:${String((hint['trigger'] as Json)['kind'])}`);
      }
    }
    const added = (all: readonly string[], core: readonly string[]): string[] =>
      all.filter((kind) => !core.includes(kind));
    const newTriggers = added(QUEST_EXTENDED_TRIGGER_KINDS, QUEST_TRIGGER_KINDS);
    const newConditions = added(QUEST_EXTENDED_CONDITION_KINDS, QUEST_CONDITION_KINDS);
    const newEffects = added(QUEST_EXTENDED_EFFECT_KINDS, QUEST_EFFECT_KINDS);
    expect([newTriggers.length, newConditions.length, newEffects.length]).toEqual([6, 2, 4]);
    for (const kind of newTriggers) expect(triggers).toContain(kind);
    for (const kind of newConditions) expect(conditions).toContain(kind);
    for (const kind of newEffects) expect(effects).toContain(kind);
    expect(triggers).toContain('hint:tap');
    expect(triggers).toContain('hint:tapAny');
    expect([...fields].sort()).toEqual(
      [
        'doorway',
        'spokenChoice',
        'tapsOnlyChoice',
        'helpLine',
        'inkKnot',
        'interruptibleAudio',
        'optionEntityIds',
        'optionLines',
        'skipIf',
        'wrongHints',
      ].sort(),
    );
  });
});

describe('a strict superset of the core quest', () => {
  test('the core fixture parses under the extended schema', () => {
    const schema = createExtendedDeclarativeQuestSchema(coreIds);
    const result = schema.safeParse(validQuest());
    expect(result.error?.issues).toBeUndefined();
    expect(result.data?.steps[1]?.skipIf).toEqual([]);
  });

  // The fixture is a byte-for-byte copy of coqui-next/tools/content-verification/quests/qa-kitchen-tour/ (tests may not read outside the package); the live pack is checked by verify:quest.
  test('the qa-kitchen-tour pack parses unchanged under both schemas', () => {
    const read = (file: URL): unknown => JSON.parse(readFileSync(file, 'utf8'));
    const world = read(
      new URL('./fixtures/qa-kitchen-tour/world.json', import.meta.url),
    ) as WorldManifest;
    const worldIds = createWorldIdSchemas(world);
    const quest = read(
      new URL('./fixtures/qa-kitchen-tour/quest.json', import.meta.url),
    );
    expect(createDeclarativeQuestSchema(worldIds).safeParse(quest).success).toBe(true);
    expect(createExtendedDeclarativeQuestSchema(worldIds).safeParse(quest).success).toBe(true);
  });

  test('the core schema still rejects each new trigger kind', () => {
    const extras = QUEST_EXTENDED_TRIGGER_KINDS.filter(
      (kind) => !(QUEST_TRIGGER_KINDS as readonly string[]).includes(kind),
    );
    expect(extras).toHaveLength(6);
    const steps = stepsOf(validHouseQuest());
    for (const kind of extras) {
      const sample = steps.find((s) => (s['trigger'] as Json)['kind'] === kind);
      expect(sample).toBeDefined();
      const quest = withValue(validQuest(), ['steps', 0, 'trigger'], (sample as Json)['trigger']);
      expect(questSchema.safeParse(quest).success).toBe(false);
    }
  });

  test('kind lists match the extended unions', () => {
    const kindsOf = (schema: { options: readonly { shape: { kind: { value: string } } }[] }) =>
      schema.options.map((option) => option.shape.kind.value);
    const shape = extendedSchema.shape.steps.element.shape;
    expect(kindsOf(shape.trigger)).toEqual([...QUEST_EXTENDED_TRIGGER_KINDS]);
    expect(kindsOf(shape.preconditions.element)).toEqual([...QUEST_EXTENDED_CONDITION_KINDS]);
    expect(kindsOf(shape.effects.element)).toEqual([...QUEST_EXTENDED_EFFECT_KINDS]);
    expect(QUEST_EXTENDED_TRIGGER_KINDS.slice(0, QUEST_TRIGGER_KINDS.length)).toEqual([
      ...QUEST_TRIGGER_KINDS,
    ]);
    expect(QUEST_EXTENDED_CONDITION_KINDS.slice(0, QUEST_CONDITION_KINDS.length)).toEqual([
      ...QUEST_CONDITION_KINDS,
    ]);
    expect(QUEST_EXTENDED_EFFECT_KINDS.slice(0, QUEST_EFFECT_KINDS.length)).toEqual([
      ...QUEST_EFFECT_KINDS,
    ]);
  });

  test('the core types extend the extended types', () => {
    expectTypeOf<QuestTrigger>().toExtend<ExtendedQuestTrigger>();
    expectTypeOf<QuestCondition>().toExtend<ExtendedQuestCondition>();
    expectTypeOf<QuestEffect>().toExtend<ExtendedQuestEffect>();
    expectTypeOf<DeclarativeQuest>().toExtend<ExtendedDeclarativeQuestInput>();
  });
});

describe('local rules of the extended quest', () => {
  const trigger = (value: Json): Json => ({ trigger: value });

  test('tapAny needs 1 to 16 entities, with no repeats', () => {
    const base = (entityIds: string[]): Json =>
      patched('q5TapSmall', trigger({ kind: 'tapAny', entityIds }));
    const i = at('q5TapSmall');
    expect(paths(base([]))).toEqual([
      ['steps', i, 'trigger', 'entityIds'],
      ['steps', i, 'trigger', 'entityIds'],
    ]);
    expect(paths(base(['smallPot1', 'smallPot2', 'smallPot1']))).toEqual([
      ['steps', i, 'trigger', 'entityIds', 2],
    ]);
    const all = [...HOUSE_MANIFEST.npcs, ...HOUSE_MANIFEST.props, ...HOUSE_MANIFEST.doors];
    expect(all).toHaveLength(QUEST_TAP_ANY_MAX + 1);
    expect(paths(base(all.slice(0, QUEST_TAP_ANY_MAX)))).toEqual([]);
    const tooMany = ['smallPot1', ...all.filter((id) => id !== 'smallPot1')];
    expect(paths(base(tooMany))).toEqual([['steps', i, 'trigger', 'entityIds']]);
  });

  test('tapAny must include the target; sleep must be the target', () => {
    const i = at('q5TapSmall');
    expect(paths(patched('q5TapSmall', trigger({ kind: 'tapAny', entityIds: ['smallPot2'] })))).toEqual([
      ['steps', i, 'trigger', 'entityIds'],
    ]);
    const j = at('q15SleepBed');
    expect(paths(patched('q15SleepBed', trigger({ kind: 'sleep', entityId: 'banana' })))).toEqual([
      ['steps', j, 'trigger', 'entityId'],
    ]);
  });

  test('useHeld, choice and speech accept any target entity', () => {
    for (const id of ['papa', 'frontDoor', 'bigPot']) {
      expect(paths(patched('q6DrinkWater', { targetEntityId: id }))).toEqual([]);
      expect(paths(patched('q6JuiceOffer', { targetEntityId: id }))).toEqual([]);
      expect(paths(patched('q0SayMami', { targetEntityId: id }))).toEqual([]);
    }
  });

  test('wait needs 1 to 60000 milliseconds', () => {
    const i = at('q12SofiaPlays');
    const wait = (milliseconds: number): Json =>
      patched('q12SofiaPlays', trigger({ kind: 'wait', milliseconds }));
    for (const bad of [0, 60001, -5]) {
      expect(paths(wait(bad))).toEqual([['steps', i, 'trigger', 'milliseconds']]);
    }
    for (const good of [1, 60000]) expect(paths(wait(good))).toEqual([]);
    expect(paths(wait(1.5))).toEqual([['steps', i, 'trigger', 'milliseconds']]);
  });

  test('a wait accepts no entity, so any wrong hint is allowed', () => {
    const wrong = { trigger: { kind: 'tap', entityId: 'sister' }, line: line('mama', 'No.') };
    expect(paths(patched('q12SofiaPlays', { wrongHints: [wrong] }))).toEqual([]);
  });

  describe('choice turns', () => {
    const i = at('q6JuiceOffer');
    const turn = { turnSlotId: 'juiceAnswer', turnKind: 'elige' };
    const options = (entityIds: string[][]): Json[] =>
      entityIds.map((ids, n) => ({ optionId: `o${String(n)}`, entityIds: ids, effects: [], lines: [] }));
    const choice = (speech: Json | null, buttons: boolean, opts: Json[]): Json =>
      patched('q6JuiceOffer', trigger({ kind: 'choice', speech, buttons, options: opts }));

    test('a spoken choice needs its buttons', () => {
      expect(paths(choice(turn, false, options([[], []])))).toEqual([
        ['steps', i, 'trigger', 'buttons'],
      ]);
      expect(paths(choice(turn, true, options([[], []])))).toEqual([]);
    });

    test('a taps-only choice needs an entity on every option', () => {
      expect(paths(choice(null, false, options([['abuela'], []])))).toEqual([
        ['steps', i, 'trigger', 'options', 1, 'entityIds'],
      ]);
      expect(paths(choice(null, false, options([['abuela'], ['papa']])))).toEqual([]);
    });

    test('a choice without the speech and buttons fields fails', () => {
      const bare = patched('q6JuiceOffer', trigger({ kind: 'choice', options: options([[], []]) }));
      expect(extendedSchema.safeParse(bare).success).toBe(false);
    });
  });

  test('wrong-hint tapAny has the same list limits', () => {
    const i = at('q3PickWater1');
    const all = [...HOUSE_MANIFEST.npcs, ...HOUSE_MANIFEST.props, ...HOUSE_MANIFEST.doors].filter(
      (id) => id !== 'waterGlass',
    );
    const hintOf = (entityIds: string[]): Json => ({
      wrongHints: [{ trigger: { kind: 'tapAny', entityIds }, line: line('mama', 'No.') }],
    });
    const base = (entityIds: string[]): Json => patched('q3PickWater1', hintOf(entityIds));
    const hintPath = ['steps', i, 'wrongHints', 0, 'trigger', 'entityIds'];
    expect(paths(base([]))).toEqual([hintPath]);
    expect(paths(base(['banana', 'smallBall', 'banana']))).toEqual([[...hintPath, 2]]);
    expect(paths(base(all.slice(0, QUEST_TAP_ANY_MAX)))).toEqual([]);
    expect(paths(base([...all, 'waterGlass']))).toEqual([
      hintPath,
      ['steps', i, 'wrongHints', 0, 'trigger'],
    ]);
  });

  test('gift keys with colons do not collide', () => {
    const manifest = {
      rooms: ['r'],
      npcs: ['c', 'b:c'],
      props: ['a:b', 'a'],
      doors: [],
      audioClips: [],
      vocab: [],
    } as const;
    const schema = createExtendedDeclarativeQuestSchema(createWorldIdSchemas(manifest));
    const quest = (hintProp: string, hintNpc: string): Json => ({
      questId: 'q',
      startRoomId: 'r',
      prerequisites: [],
      steps: [
        {
          stepId: 's',
          hudPrompt: 'x',
          targetRoomId: 'r',
          targetEntityId: 'c',
          preconditions: [],
          trigger: { kind: 'giveProp', propId: 'a:b', npcId: 'c' },
          effects: [],
          onExitRoomBehavior: 'keepActive',
          lines: [],
          wrongHints: [
            {
              trigger: { kind: 'giveProp', propId: hintProp, npcId: hintNpc },
              line: line(null, 'No.'),
            },
          ],
        },
      ],
    });
    expect(schema.safeParse(quest('a', 'b:c')).success).toBe(true);
    expect(schema.safeParse(quest('a:b', 'c')).success).toBe(false);
  });

  describe('choice', () => {
    const i = at('q6JuiceOffer');
    const option = (optionId: string, entityIds: string[] = [], lines: Json[] = []): Json => ({
      optionId,
      entityIds,
      effects: [],
      lines,
    });
    const choice = (options: Json[]): Json => patched('q6JuiceOffer', trigger({ kind: 'choice', speech: null, buttons: true, options }));

    test('needs 2 to 4 options', () => {
      expect(paths(choice([option('a')]))).toEqual([['steps', i, 'trigger', 'options']]);
      expect(paths(choice(['a', 'b', 'c', 'd', 'e'].map((id) => option(id))))).toEqual([
        ['steps', i, 'trigger', 'options'],
      ]);
      expect(paths(choice(['a', 'b', 'c', 'd'].map((id) => option(id))))).toEqual([]);
    });

    test('a repeated optionId fails at the later one', () => {
      expect(paths(choice([option('a'), option('b'), option('a')]))).toEqual([
        ['steps', i, 'trigger', 'options', 2, 'optionId'],
      ]);
    });

    test('an entity on two options fails at the later one', () => {
      expect(paths(choice([option('a', ['abuela']), option('b', ['papa', 'abuela'])]))).toEqual([
        ['steps', i, 'trigger', 'options', 1, 'entityIds', 1],
      ]);
    });

    test('seven option lines fail at lines', () => {
      const lines = Array.from({ length: 7 }, () => line('mama', 'Hola.'));
      expect(paths(choice([option('a', [], lines), option('b')]))).toEqual([
        ['steps', i, 'trigger', 'options', 0, 'lines'],
      ]);
    });
  });

  describe('wrongHints', () => {
    const hint = (trigger: Json): Json => ({ trigger, line: line('mama', 'No.') });

    test('more than eight fail at wrongHints', () => {
      const i = at('q3PickWater1');
      const hints = Array.from({ length: QUEST_WRONG_HINTS_MAX + 1 }, () =>
        hint({ kind: 'tap', entityId: 'banana' }),
      );
      expect(paths(patched('q3PickWater1', { wrongHints: hints }))).toEqual([
        ['steps', i, 'wrongHints'],
      ]);
    });

    test.each([
      ['tap', { kind: 'tap', entityId: 'waterGlass' }],
      ['tapAny', { kind: 'tapAny', entityIds: ['banana', 'waterGlass'] }],
    ])('a %s hint that the trigger accepts fails at the hint trigger', (_name, wrong) => {
      const i = at('q3PickWater1');
      expect(paths(patched('q3PickWater1', { wrongHints: [hint(wrong)] }))).toEqual([
        ['steps', i, 'wrongHints', 0, 'trigger'],
      ]);
    });

    test('talkTo and useDoor hints are compared with the accepted entities', () => {
      const i = at('q3GiveAbuela1');
      const j = at('q1TapDoor');
      const talk = patched('q3GiveAbuela1', {
        trigger: { kind: 'talkTo', npcId: 'abuela' },
        wrongHints: [hint({ kind: 'tap', entityId: 'abuela' })],
      });
      expect(paths(talk)).toEqual([['steps', i, 'wrongHints', 0, 'trigger']]);
      expect(
        paths(patched('q1TapDoor', { wrongHints: [hint({ kind: 'useDoor', doorId: 'frontDoor' })] })),
      ).toEqual([['steps', j, 'wrongHints', 0, 'trigger']]);
    });

    test('a hint on an option entity of a choice fails', () => {
      const i = at('q6JuiceOffer');
      expect(
        paths(patched('q6JuiceOffer', { wrongHints: [hint({ kind: 'tap', entityId: 'abuela' })] })),
      ).toEqual([['steps', i, 'wrongHints', 0, 'trigger']]);
    });

    test('a giveProp hint of another prop to the same npc is allowed', () => {
      const wrong = hint({ kind: 'giveProp', propId: 'juiceGlass', npcId: 'abuela' });
      expect(paths(patched('q3GiveAbuela1', { wrongHints: [wrong] }))).toEqual([]);
      const same = hint({ kind: 'giveProp', propId: 'waterGlass', npcId: 'abuela' });
      expect(paths(patched('q3GiveAbuela1', { wrongHints: [same] }))).toEqual([
        ['steps', at('q3GiveAbuela1'), 'wrongHints', 0, 'trigger'],
      ]);
    });

    test('a giveProp hint never matches an entity key', () => {
      const wrong = hint({ kind: 'giveProp', propId: 'banana', npcId: 'mama' });
      expect(paths(patched('q1TapDoor', { wrongHints: [wrong] }))).toEqual([]);
    });

    test('enterRoom and speech triggers accept no entity', () => {
      const wrong = hint({ kind: 'tap', entityId: 'mama' });
      expect(paths(patched('q0SayMami', { wrongHints: [wrong] }))).toEqual([]);
      expect(paths(patched('q12GoPatio', { wrongHints: [wrong] }))).toEqual([]);
    });
  });

  describe('draw lists', () => {
    const drawIn = (values: string[]): Json => ({ kind: 'drawIn', key: 'k', values });
    const drawVariant = (choices: string[]): Json => ({ kind: 'drawVariant', key: 'k', choices });
    const many = Array.from({ length: QUEST_DRAW_CHOICES_MAX + 1 }, (_, n) => `v${String(n)}`);

    test('drawIn values in preconditions and skipIf', () => {
      const i = at('q12Ball1');
      expect(paths(patched('q12Ball1', { skipIf: [drawIn([])] }))).toEqual([
        ['steps', i, 'skipIf', 0, 'values'],
      ]);
      expect(paths(patched('q12Ball1', { preconditions: [drawIn(many)] }))).toEqual([
        ['steps', i, 'preconditions', 0, 'values'],
      ]);
      expect(paths(patched('q12Ball1', { skipIf: [drawIn(['a', 'b', 'a'])] }))).toEqual([
        ['steps', i, 'skipIf', 0, 'values', 2],
      ]);
    });

    test('drawVariant choices in effects and in choice option effects', () => {
      const i = at('q12GoPatio');
      expect(paths(patched('q12GoPatio', { effects: [drawVariant(['a'])] }))).toEqual([
        ['steps', i, 'effects', 0, 'choices'],
      ]);
      expect(paths(patched('q12GoPatio', { effects: [drawVariant(many)] }))).toEqual([
        ['steps', i, 'effects', 0, 'choices'],
      ]);
      expect(paths(patched('q12GoPatio', { effects: [drawVariant(['a', 'b', 'b'])] }))).toEqual([
        ['steps', i, 'effects', 0, 'choices', 2],
      ]);
      const j = at('q6JuiceOffer');
      const options = [
        { optionId: 'yes', entityIds: [], effects: [drawVariant(['a', 'a'])], lines: [] },
        { optionId: 'no', entityIds: [], effects: [], lines: [] },
      ];
      expect(
        paths(patched('q6JuiceOffer', trigger({ kind: 'choice', speech: null, buttons: true, options }))),
      ).toEqual([['steps', j, 'trigger', 'options', 0, 'effects', 0, 'choices', 1]]);
    });
  });
});

describe('unknown ids fail at their exact path', () => {
  test.each([
    ['a tapAny entity', 'q5TapSmall', ['trigger', 'entityIds', 1], 'nope'],
    ['a useHeld prop', 'q6DrinkWater', ['trigger', 'propId'], 'nope'],
    ['a recordCheck itemId', 'q7CheckVentana', ['effects', 0, 'itemId'], 'nope'],
    ['a sleep entity', 'q15SleepBed', ['trigger', 'entityId'], 'nope'],
    ['a wrong hint trigger entity', 'q3PickWater1', ['wrongHints', 0, 'trigger', 'entityId'], 'nope'],
  ])('%s', (_name, stepId, path, value) => {
    const i = at(stepId);
    const quest = withValue(validHouseQuest(), ['steps', i, ...path], value);
    expect(paths(quest)).toContainEqual(['steps', i, ...path]);
  });

  test('an effect prop inside a choice option', () => {
    const i = at('q6JuiceOffer');
    const path = ['steps', i, 'trigger', 'options', 0, 'effects'];
    const quest = withValue(validHouseQuest(), path, [{ kind: 'giveProp', propId: 'nope' }]);
    expect(paths(quest)).toEqual([[...path, 0, 'propId']]);
  });
});

describe('strictness', () => {
  test.each([
    ['tapAny', 'q5TapSmall', ['trigger']],
    ['useHeld', 'q6DrinkWater', ['trigger']],
    ['choice', 'q6JuiceOffer', ['trigger']],
    ['speech', 'q0SayMami', ['trigger']],
    ['sleep', 'q15SleepBed', ['trigger']],
    ['wait', 'q12SofiaPlays', ['trigger']],
    ['a choice speech turn', 'q6JuiceOffer', ['trigger', 'speech']],
    ['a choice option', 'q6JuiceOffer', ['trigger', 'options', 0]],
    ['a wrong hint', 'q3PickWater1', ['wrongHints', 0]],
    ['a stateEquals condition', 'q6DrinkJuice', ['skipIf', 0]],
    ['a drawIn condition', 'q12Ball1', ['skipIf', 0]],
    ['a setState effect', 'q1TapWindow', ['effects', 0]],
    ['a proveNeed effect', 'q3GiveAbuela1', ['effects', 1]],
    ['a recordCheck effect', 'q7CheckVentana', ['effects', 0]],
    ['a drawVariant effect', 'q12GoPatio', ['effects', 0]],
  ])('an extra key on %s fails there', (_name, stepId, path) => {
    const i = at(stepId);
    const quest = withValue(validHouseQuest(), ['steps', i, ...path, 'extra'], 1);
    expect(paths(quest)).toEqual([['steps', i, ...path]]);
  });

  test('ink knot names', () => {
    const i = at('q0SayMami');
    for (const bad of [
      'a.b.c',
      'has space',
      'bad-dash',
      '',
      'a'.repeat(INK_KNOT_MAX_LENGTH + 1),
    ]) {
      expect(new Set(paths(patched('q0SayMami', { inkKnot: bad })).map(String))).toEqual(
        new Set([['steps', i, 'inkKnot'].map(String).join(',')]),
      );
    }
    for (const good of ['ñandú', '1bad', 'knot', 'knot.stitch', '_x1.y_2']) {
      expect(paths(patched('q0SayMami', { inkKnot: good }))).toEqual([]);
    }
  });

  test('an unknown doorway mode fails at doorway', () => {
    const i = at('q12GoPatio');
    expect(paths(patched('q12GoPatio', { doorway: 'teleport' }))).toEqual([['steps', i, 'doorway']]);
    expect(paths(patched('q12GoPatio', { doorway: 'guided' }))).toEqual([]);
  });

  test('an unknown speech turn kind fails', () => {
    const i = at('q0SayMami');
    const quest = withValue(validHouseQuest(), ['steps', i, 'trigger', 'turnKind'], 'shout');
    expect(paths(quest)).toContainEqual(['steps', i, 'trigger', 'turnKind']);
  });
});
