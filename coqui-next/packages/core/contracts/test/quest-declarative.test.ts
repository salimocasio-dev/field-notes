import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  HUD_PROMPT_MAX_LENGTH,
  QUEST_CONDITION_KINDS,
  QUEST_EFFECT_KINDS,
  QUEST_TRIGGER_KINDS,
  type DeclarativeQuest,
} from '../src/index';
import { questSchema, validQuest, withValue } from './quest-support';

function paths(input: unknown): unknown[] {
  const result = questSchema.safeParse(input);
  return result.success ? [] : result.error.issues.map((issue) => issue.path);
}

function step(index: number, patch: Record<string, unknown>): Record<string, unknown> {
  const base = validQuest();
  const steps = base['steps'] as Record<string, unknown>[];
  const target = steps[index];
  if (target === undefined) throw new Error('no such step');
  steps[index] = { ...target, ...patch };
  return base;
}

describe('a valid quest', () => {
  test('parses, with a null speaker and a null audio clip', () => {
    const result = questSchema.safeParse(validQuest());
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.steps[0]?.lines[1]?.speakerId).toBeNull();
      expect(result.data.steps[0]?.lines[1]?.audioClipId).toBeNull();
    }
  });

  test('the inferred type has literal ids', () => {
    expectTypeOf<DeclarativeQuest['startRoomId']>().toEqualTypeOf<string>();
    expectTypeOf<
      NonNullable<
        ReturnType<typeof questSchema.parse>['steps'][number]['lines'][number]['speakerId']
      >
    >().toEqualTypeOf<'mama' | 'papa'>();
    expectTypeOf<ReturnType<typeof questSchema.parse>['startRoomId']>().toEqualTypeOf<
      'kitchen' | 'porch' | 'bedroom'
    >();
  });
});

describe('unknown ids fail at their exact path', () => {
  test('startRoomId', () => {
    expect(paths(withValue(validQuest(), ['startRoomId'], 'garage'))).toEqual([['startRoomId']]);
  });
  test('targetRoomId', () => {
    expect(paths(withValue(validQuest(), ['steps', 1, 'targetRoomId'], 'garage'))).toEqual([
      ['steps', 1, 'targetRoomId'],
    ]);
  });
  test('an enterRoom trigger room', () => {
    const quest = step(1, {
      targetRoomId: 'porch',
      trigger: { kind: 'enterRoom', roomId: 'garage' },
    });
    expect(paths(quest)).toContainEqual(['steps', 1, 'trigger', 'roomId']);
  });
  test('a talkTo npc', () => {
    expect(
      paths(withValue(validQuest(), ['steps', 0, 'trigger', 'npcId'], 'abuela')),
    ).toContainEqual(['steps', 0, 'trigger', 'npcId']);
  });
  test('a line speaker', () => {
    expect(paths(withValue(validQuest(), ['steps', 0, 'lines', 0, 'speakerId'], 'abuela'))).toEqual(
      [['steps', 0, 'lines', 0, 'speakerId']],
    );
  });
  test('a prop in an effect', () => {
    expect(paths(withValue(validQuest(), ['steps', 0, 'effects', 0, 'propId'], 'sword'))).toEqual([
      ['steps', 0, 'effects', 0, 'propId'],
    ]);
  });
  test('a door in an effect', () => {
    expect(paths(withValue(validQuest(), ['steps', 1, 'effects', 0, 'doorId'], 'gate'))).toEqual([
      ['steps', 1, 'effects', 0, 'doorId'],
    ]);
  });
  test('a door in a trigger', () => {
    expect(
      paths(withValue(validQuest(), ['steps', 1, 'trigger', 'doorId'], 'gate')),
    ).toContainEqual(['steps', 1, 'trigger', 'doorId']);
  });
  test('an audio clip', () => {
    expect(paths(withValue(validQuest(), ['steps', 0, 'lines', 0, 'audioClipId'], 'nope'))).toEqual(
      [['steps', 0, 'lines', 0, 'audioClipId']],
    );
  });
  test('a vocab id in a line', () => {
    expect(paths(withValue(validQuest(), ['steps', 0, 'lines', 0, 'vocabIds', 0], 'nope'))).toEqual(
      [['steps', 0, 'lines', 0, 'vocabIds', 0]],
    );
  });
  test('a vocab id in teachVocab', () => {
    expect(paths(withValue(validQuest(), ['steps', 0, 'effects', 1, 'vocabId'], 'nope'))).toEqual([
      ['steps', 0, 'effects', 1, 'vocabId'],
    ]);
  });
  test('a target entity', () => {
    expect(
      paths(withValue(validQuest(), ['steps', 0, 'targetEntityId'], 'kitchen')),
    ).toContainEqual(['steps', 0, 'targetEntityId']);
  });
});

describe('bounds and strictness', () => {
  test('a HUD prompt of 80 passes and 81 fails at hudPrompt', () => {
    expect(
      paths(withValue(validQuest(), ['steps', 0, 'hudPrompt'], 'a'.repeat(HUD_PROMPT_MAX_LENGTH))),
    ).toEqual([]);
    expect(paths(withValue(validQuest(), ['steps', 0, 'hudPrompt'], 'a'.repeat(81)))).toEqual([
      ['steps', 0, 'hudPrompt'],
    ]);
  });

  test('an empty HUD prompt fails', () => {
    expect(paths(withValue(validQuest(), ['steps', 1, 'hudPrompt'], ''))).toEqual([
      ['steps', 1, 'hudPrompt'],
    ]);
  });

  test('an extra key fails at every level', () => {
    expect(questSchema.safeParse({ ...validQuest(), extra: 1 }).success).toBe(false);
    expect(paths(withValue(validQuest(), ['steps', 0, 'extra'], 1))).toEqual([['steps', 0]]);
    expect(paths(withValue(validQuest(), ['steps', 0, 'trigger', 'extra'], 1))).toEqual([
      ['steps', 0, 'trigger'],
    ]);
  });

  test('an unknown trigger kind fails', () => {
    expect(
      questSchema.safeParse(withValue(validQuest(), ['steps', 0, 'trigger'], { kind: 'fly' }))
        .success,
    ).toBe(false);
  });
});

describe('local rules', () => {
  test('zero steps fails at steps', () => {
    expect(paths(withValue(validQuest(), ['steps'], []))).toEqual([['steps']]);
  });

  test('33 steps fails at steps', () => {
    const base = validQuest();
    const first = (base['steps'] as unknown[])[0];
    const steps = Array.from({ length: 33 }, (_, i) => ({
      ...(first as Record<string, unknown>),
      stepId: `s${String(i)}`,
    }));
    expect(paths(withValue(base, ['steps'], steps))).toEqual([['steps']]);
  });

  test('32 steps pass', () => {
    const base = validQuest();
    const first = (base['steps'] as unknown[])[0];
    const steps = Array.from({ length: 32 }, (_, i) => ({
      ...(first as Record<string, unknown>),
      stepId: `s${String(i)}`,
    }));
    expect(paths(withValue(base, ['steps'], steps))).toEqual([]);
  });

  test('a duplicate stepId fails at the later one', () => {
    expect(paths(withValue(validQuest(), ['steps', 1, 'stepId'], 'askMama'))).toEqual([
      ['steps', 1, 'stepId'],
    ]);
  });

  test('a duplicate prerequisite fails at the later one', () => {
    expect(paths(withValue(validQuest(), ['prerequisites'], ['a', 'b', 'a']))).toEqual([
      ['prerequisites', 2],
    ]);
  });

  test('a quest that requires itself fails', () => {
    expect(paths(withValue(validQuest(), ['prerequisites'], ['x', 'fetchTheCup']))).toEqual([
      ['prerequisites', 1],
    ]);
  });

  test('seven lines fail at lines, six pass', () => {
    const line = {
      speakerId: 'mama',
      text: 'Hola.',
      audioClipId: null,
      vocabIds: [],
    };
    expect(paths(withValue(validQuest(), ['steps', 1, 'lines'], Array(7).fill(line)))).toEqual([
      ['steps', 1, 'lines'],
    ]);
    expect(paths(withValue(validQuest(), ['steps', 1, 'lines'], Array(6).fill(line)))).toEqual([]);
  });

  test.each([
    ['tap', { kind: 'tap', entityId: 'papa' }, 'entityId'],
    ['talkTo', { kind: 'talkTo', npcId: 'papa' }, 'npcId'],
    ['giveProp', { kind: 'giveProp', propId: 'cup', npcId: 'papa' }, 'npcId'],
    ['useDoor', { kind: 'useDoor', doorId: 'porchToKitchen' }, 'doorId'],
  ])('a %s trigger that is not the target fails', (_name, trigger, field) => {
    const quest = step(0, { trigger });
    expect(paths(quest)).toEqual([['steps', 0, 'trigger', field]]);
  });

  test('an enterRoom trigger that is not the target room fails', () => {
    const quest = step(1, {
      targetRoomId: 'porch',
      trigger: { kind: 'enterRoom', roomId: 'bedroom' },
    });
    expect(paths(quest)).toEqual([['steps', 1, 'trigger', 'roomId']]);
  });

  test('matching triggers pass', () => {
    expect(paths(step(0, { trigger: { kind: 'tap', entityId: 'mama' } }))).toEqual([]);
    expect(
      paths(
        step(1, {
          targetRoomId: 'porch',
          trigger: { kind: 'enterRoom', roomId: 'porch' },
        }),
      ),
    ).toEqual([]);
    expect(
      paths(
        step(0, {
          trigger: { kind: 'giveProp', propId: 'cup', npcId: 'mama' },
        }),
      ),
    ).toEqual([]);
  });
});

describe('kind lists match the unions', () => {
  const kindsOf = (schema: { options: readonly { shape: { kind: { value: string } } }[] }) =>
    schema.options.map((option) => option.shape.kind.value);

  test('trigger, condition and effect', () => {
    const stepShape = questSchema.shape.steps.element.shape;
    expect(kindsOf(stepShape.trigger)).toEqual([...QUEST_TRIGGER_KINDS]);
    expect(kindsOf(stepShape.preconditions.element)).toEqual([...QUEST_CONDITION_KINDS]);
    expect(kindsOf(stepShape.effects.element)).toEqual([...QUEST_EFFECT_KINDS]);
  });
});
