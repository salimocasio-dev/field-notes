import type { ExtendedDeclarativeQuestInput, ExtendedQuestTrigger, QuestStateValue } from '@coqui/contracts';
import fc from 'fast-check';
import { describe, expect, it } from 'vitest';
import { compileQuest, solveQuest, type QuestEvent } from '../src/index';
import { abort, advance, cross, door, fixture, fixtureManifest, greeter, lines, point, room, talk, talkEvent } from './quest-fixtures';

type Step = ExtendedDeclarativeQuestInput['steps'][number];
const step = (id: string, trigger: ExtendedQuestTrigger, extras: Partial<Step> = {}): Step =>
  ({ ...talk(), stepId: id, trigger, ...extras });
const author = (steps: Step[], extras: Partial<ExtendedDeclarativeQuestInput> = {}): ExtendedDeclarativeQuestInput =>
  ({ questId: 'house', prerequisites: [], startRoomId: 'hall', steps, ...extras });
const tap = (entityId: string): QuestEvent => ({ type: 'tap', entityId });
const tick = (milliseconds: number): QuestEvent => ({ type: 'advanceTime', milliseconds });
const recognized = (turnSlotId: string, optionId?: string): QuestEvent =>
  ({ type: 'speechRecognized', turnSlotId, ...(optionId === undefined ? {} : { optionId }) });
const choice = (optionId: string): QuestEvent => ({ type: 'choice', optionId });
const [line, reply] = lines;
if (line === undefined || reply === undefined) throw new Error('Expected two dialogue lines');
const held: QuestEvent = { type: 'useHeld', propId: 'cup' };
const idle: QuestEvent = { type: 'idleTimeout' };
const fallback: QuestEvent = { type: 'speechUnavailable', turnSlotId: 'tell-me' };
const doors = [door('hall-kitchen', 'kitchen', 'bidirectional')];
const props = [{ propId: 'cup', position: point() }, { propId: 'key', position: point(2) }];
const rooms = [
  room('hall', { npcAnchors: [greeter], propAnchors: props, doors }),
  room('kitchen', { npcAnchors: [greeter], propAnchors: props }),
];

const equals = (key: string, value: QuestStateValue) => ({ kind: 'stateEquals', key, value } as const);

describe('extended quest actuation and effects', () => {
  it('matches exact anchors and held inventory, then checks strict own-key state and clears fields', () => {
    const runtime = compileQuest(fixture({
      rooms,
      fields: { ['__proto__']: 'entry', count: 1 },
      entityOverrides: [{ roomId: 'hall', entityId: 'cup', interactable: false }],
      quests: author([
        step('take', { kind: 'tapAny', entityIds: ['cup', 'key'] }, {
          targetEntityId: 'cup',
          preconditions: [equals('__proto__', 'entry'), equals('count', 1)],
          effects: [{ kind: 'giveProp', propId: 'cup' }, { kind: 'setState', key: '__proto__', value: 'taken' }],
        }),
        step('drink', { kind: 'useHeld', propId: 'cup' }, {
          targetRoomId: 'kitchen', targetEntityId: 'cook',
          preconditions: [equals('__proto__', 'taken')],
          effects: [
            { kind: 'setState', key: '__proto__', value: null },
            { kind: 'takeProp', propId: 'cup' },
            { kind: 'proveNeed', need: 'thirst' },
            { kind: 'recordCheck', itemId: 'cup-word' },
          ],
        }),
      ]),
    }));
    const initial = runtime.initial();
    expect(runtime.enabledActions(initial)).toContainEqual({ event: tap('key'), anchors: [expect.objectContaining({ entityId: 'key' })] });
    expect(runtime.step(initial, tap('cup')).context).toEqual(initial.context);
    const carrying = runtime.replay([tap('key')], initial);
    expect(carrying.context.fields['__proto__']).toBe('taken');
    expect(initial.context.fields['__proto__']).toBe('entry');
    expect(runtime.step(carrying, held).context).toEqual(carrying.context);
    const inKitchen = runtime.step(carrying, cross('hall-kitchen'));
    expect(runtime.enabledActions(inKitchen)).toContainEqual({ event: held, anchors: [] });
    expect(runtime.step(inKitchen, { type: 'useHeld', propId: 'key' }).context).toEqual(inKitchen.context);
    const finished = runtime.step(inKitchen, held);
    expect(Object.hasOwn(finished.context.fields, '__proto__')).toBe(false);
    expect(finished.context.heldPropIds).toEqual([]);
    expect(finished.context.provenNeeds).toEqual(['thirst']);
    expect(finished.context.daily.fulfilledNeedIds).toEqual([]);
    expect(finished.context.checks).toEqual([{ itemId: 'cup-word', passed: true }]);
    expect(solveQuest(runtime)).toMatchObject({ ok: true, softLockStates: 0 });
  });

  it('skips only on activation, with no effects and no retroactive skip of pending responses', () => {
    const skip = (id: string, guards = [equals('mode', 'run')]) => step(id, { kind: 'talkTo', npcId: 'greeter' }, {
      skipIf: guards, effects: [{ kind: 'giveProp', propId: 'key' }],
    });
    const runtime = compileQuest(fixture({
      rooms, fields: { mode: 'run' },
      quests: [
        author([
          skip('initial'),
          step('prerequisite', { kind: 'talkTo', npcId: 'greeter' }, {
            effects: [{ kind: 'setState', key: 'later', value: true }],
          }),
        ], { questId: 'start' }),
        author([
          skip('unlocked'),
          skip('all-required', [equals('mode', 'run'), equals('later', 'true')]),
          skip('also-skipped'),
        ], { questId: 'dependent', prerequisites: ['start'] }),
        author([step('already-active', { kind: 'useDoor', doorId: 'hall-kitchen' }, {
          targetEntityId: 'hall-kitchen', skipIf: [equals('later', true)], lines: [line],
        })], { questId: 'parallel' }),
      ],
    }));
    expect(runtime.objectives(runtime.initial()).map(({ stepId }) => stepId)).toEqual(['prerequisite', 'already-active']);
    const activated = runtime.replay([talkEvent]);
    expect(runtime.objectives(activated).map(({ stepId }) => stepId)).toEqual(['all-required', 'already-active']);
    expect(activated.context.heldPropIds).toEqual([]);
    const pending = runtime.step(activated, cross('hall-kitchen'));
    expect(runtime.view(pending).playback).toMatchObject({ stepId: 'already-active' });
    expect(runtime.replay([advance, cross('hall-kitchen'), talkEvent], pending).context.heldPropIds).toEqual(['key']);
  });

  it('accepts each choice input only through its authored mode and commits only selected effects after its lines', () => {
    const options = [
      { optionId: 'yes', entityIds: ['cup'], lines: [line], effects: [{ kind: 'setState', key: 'answer', value: 'yes' }] },
      { optionId: 'no', entityIds: ['key'], lines: [reply], effects: [{ kind: 'setState', key: 'answer', value: 'no' }] },
    ] satisfies Extract<ExtendedQuestTrigger, { kind: 'choice' }>['options'];
    const rule = step('pick', { kind: 'choice', options, buttons: false, speech: null }, {
      effects: [{ kind: 'setState', key: 'answer', value: 'common' }, { kind: 'recordCheck', itemId: 'cup-word' }],
    });
    const runtime = compileQuest(fixture({ rooms, quests: author([rule]) }));
    const initial = runtime.initial();
    expect(runtime.replay([choice('yes'), recognized('slot', 'yes'), tap('greeter')]).context).toEqual(initial.context);
    const pending = runtime.step(initial, tap('key'));
    expect(runtime.view(pending).playback?.line).toEqual(lines[1]);
    expect(pending.context.fields).toEqual({});
    expect(runtime.replay([abort, advance], pending).context.fields).toEqual({});
    const done = runtime.replay([advance, advance], runtime.restore(runtime.serialize(pending)));
    expect(done.context.fields).toEqual({ answer: 'no' });
    expect(done.context.checks).toEqual([{ itemId: 'cup-word', passed: true }]);
    const spoken = compileQuest(fixture({
      rooms, quests: author([{ ...rule, trigger: { kind: 'choice', options, buttons: true, speech: { turnSlotId: 'slot', turnKind: 'elige' } } }]),
    }));
    expect(spoken.replay([recognized('incorrect', 'yes'), recognized('slot'), choice('other'), advance]).context).toEqual(spoken.initial().context);
    expect(spoken.replay([recognized('slot', 'yes'), advance]).context.fields).toEqual({ answer: 'yes' });
    expect(spoken.replay([choice('no'), advance]).context.fields).toEqual({ answer: 'no' });
  });

  it('plays gendered Ink prompt, wrong door feedback without crossing, and idle help with interrupt rules', () => {
    const input = fixture({
      rooms, gender: 'girl', resolveKnot: ({ gender }) => [{ ...line, text: gender }],
      quests: author([step('prompt', { kind: 'tap', entityId: 'cup' }, {
        targetEntityId: 'cup', inkKnot: 'start.greet', helpLine: { ...line, text: 'Help' },
        wrongHints: [
          { trigger: { kind: 'useDoor', doorId: 'hall-kitchen' }, line: { ...line, text: 'Wrong door' } },
          { trigger: { kind: 'tapAny', entityIds: ['key', 'greeter'] }, line },
        ],
        lines: [line], effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
      })]),
    });
    const runtime = compileQuest(input);
    const start = runtime.initial();
    expect(runtime.objectives(start)[0]).toMatchObject({ inkKnot: 'start.greet' });
    expect(runtime.view(start).playback).toMatchObject({ kind: 'prompt', line: { text: 'girl' } });
    expect(runtime.replay([tap('key'), cross('hall-kitchen')], start).context).toEqual(start.context);
    const hinted = runtime.replay([advance, cross('hall-kitchen')]);
    expect(runtime.view(hinted)).toMatchObject({ roomId: 'hall', playback: { kind: 'hint', line: { text: 'Wrong door' } } });
    expect(runtime.step(hinted, cross('hall-kitchen')).context).toEqual(hinted.context);
    expect(runtime.step(hinted, tap('cup')).context.dialogue).not.toBeNull();
    const helped = runtime.replay([advance, idle]);
    expect(runtime.view(helped).playback).toMatchObject({ kind: 'help' });
    expect(runtime.step(helped, tap('key')).context).toEqual(helped.context);
    expect(runtime.replay([tap('cup'), advance], helped).context.checks).toEqual([{ itemId: 'cup-word', passed: false }]);
    expect(runtime.replay([tap('cup'), advance], start).context.checks).toEqual([{ itemId: 'cup-word', passed: true }]);
    expect(solveQuest(runtime)).toMatchObject({ ok: true, softLockStates: 0 });

    const fixed = compileQuest({ ...input, quests: author([step('fixed', { kind: 'tap', entityId: 'cup' }, {
      targetEntityId: 'cup', inkKnot: 'start', interruptibleAudio: false,
    })]) });
    expect(fixed.replay([tap('cup'), cross('hall-kitchen')]).context).toEqual(fixed.initial().context);
    expect(fixed.view(fixed.replay([advance, tap('cup')])).outcome).toBe('completed');
    expect(() => compileQuest({ ...input, resolveKnot: () => [{ ...line, audioClipId: 'missing' }] }).initial()).toThrow(/Ink knot.*audioClipId/);
  });

  it('requires a matched speech slot, elapsed wait, and anchored sleep before a later day', () => {
    const runtime = compileQuest(fixture({
      rooms, startTimeMs: 86_399_995,
      quests: author([
        step('say', { kind: 'speech', turnSlotId: 'tell-me', turnKind: 'plain' }, {
          targetRoomId: 'kitchen', targetEntityId: 'cook', effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
        }),
        step('settle', { kind: 'wait', milliseconds: 10 }, { targetRoomId: 'kitchen', targetEntityId: 'cook', helpLine: line }),
        step('sleep', { kind: 'sleep', entityId: 'key' }, {
          targetRoomId: 'kitchen', targetEntityId: 'key', effects: [{ kind: 'proveNeed', need: 'rest' }],
        }),
      ]),
    }));
    const start = runtime.initial();
    expect(runtime.replay([fallback, recognized('tell-me')]).context).toEqual(start.context);
    const arrived = runtime.replay([cross('hall-kitchen'), recognized('unrelated')]);
    expect(runtime.step(arrived, idle).context).toEqual(arrived.context);
    const waiting = runtime.step(arrived, recognized('tell-me'));
    expect(waiting.context.checks).toEqual([{ itemId: 'cup-word', passed: true }]);
    expect(runtime.step(arrived, fallback).context.checks).toEqual([{ itemId: 'cup-word', passed: false }]);
    const partial = runtime.step(waiting, tick(9));
    expect(runtime.view(partial).quests[0]?.stepId).toBe('settle');
    const restored = runtime.restore(runtime.serialize(partial));
    const bedside = runtime.replay([idle, tick(10), advance, tick(1)], restored);
    expect(runtime.view(runtime.replay([tick(86_400_000), tap('cup')], bedside)).outcome).toBe('active');
    const sleep = runtime.step(bedside, tap('key'));
    expect(runtime.view(runtime.step(sleep, tick(1))).outcome).toBe('active');
    expect(runtime.replay([tick(86_400_000)], sleep).context.provenNeeds).toEqual(['rest']);
    expect(solveQuest(runtime)).toMatchObject({ ok: true, softLockStates: 0 });
  });

  it('validates skip references and option effects against compiled definitions', () => {
    const invalid = step('skip', { kind: 'tap', entityId: 'greeter' }, { skipIf: [{ kind: 'questCompleted', questId: 'absent' }] });
    expect(() => compileQuest(fixture({ quests: author([invalid]) }))).toThrow(/checks unknown quest "absent"/);
    const options = [
      { optionId: 'yes', entityIds: [], lines: [], effects: [{ kind: 'lockDoor', doorId: 'cellar-door' } as const] },
      { optionId: 'no', entityIds: [], lines: [], effects: [] },
    ];
    expect(() => compileQuest(fixture({
      quests: author([step('choose', { kind: 'choice', options, buttons: true, speech: null })]),
    }))).toThrow(/changes unplaced door "cellar-door"/);
  });
});

describe('extended quest proof', () => {
  it('reports losing draw combinations even when the seeded completion works, and replays the losing route', () => {
    const draw = { kind: 'drawVariant', choices: ['won', 'lost'] } as const;
    const runtime = compileQuest(fixture({
      rooms, seed: 42,
      quests: author([
        step('draw', { kind: 'talkTo', npcId: 'greeter' }, {
          effects: [{ ...draw, key: 'first', choices: [...draw.choices] }, { ...draw, key: 'second', choices: [...draw.choices] }],
        }),
        step('win', { kind: 'wait', milliseconds: 100 }, {
          preconditions: [{ kind: 'drawIn', key: 'first', values: ['lost'] }, { kind: 'drawIn', key: 'second', values: ['lost'] }],
        }),
      ]),
    }));
    const initial = runtime.initial();
    expect(runtime.replay([talkEvent], initial).context.draws).toEqual({ first: 'lost', second: 'lost' });
    const result = solveQuest(runtime);
    expect(result).toMatchObject({ ok: false, exhaustive: true, witness: [talkEvent, tick(100)] });
    expect(result.softLockStates).toBeGreaterThan(0);
    const trace = result.shortestSoftLock ?? [];
    expect(trace).toContainEqual(expect.objectContaining({ type: 'qaDraws' }));
    const replayed = runtime.replay(trace);
    expect(replayed.context.draws).not.toEqual({ first: 'lost', second: 'lost' });
    expect(runtime.enabledEvents(replayed)).not.toContainEqual(tick(100));
    expect(solveQuest(runtime, { maxStates: 2 })).toMatchObject({ exhaustive: false, softLockStates: null });
  });

  it('finds the non-default choice soft lock', () => {
    const runtime = compileQuest(fixture({
      rooms, quests: author([
        step('fork', { kind: 'choice', speech: null, buttons: true, options: [
          { optionId: 'yes', entityIds: [], lines: [], effects: [] },
          { optionId: 'no', entityIds: [], lines: [], effects: [{ kind: 'lockDoor', doorId: 'hall-kitchen' }] },
        ] }),
        step('kitchen', { kind: 'talkTo', npcId: 'greeter' }, { targetRoomId: 'kitchen' }),
      ]),
    }));
    const result = solveQuest(runtime);
    expect(result).toMatchObject({ ok: false, shortestSoftLock: [choice('no')], witness: [choice('yes'), cross('hall-kitchen'), talkEvent] });
  });

  it('proves randomized room routes, both choice branches, speech, wait, sleep and replayed draws', () => {
    fc.assert(fc.property(fc.integer(), fc.integer({ min: 1, max: 60_000 }), fc.boolean(), fc.boolean(),
      (seed, delay, yes, useFallback) => {
        const runtime = compileQuest(fixture({
          rooms, seed, manifest: fixtureManifest,
          quests: author([
            step('collect', { kind: 'tapAny', entityIds: ['cup', 'key'] }, {
              targetEntityId: 'cup', effects: [{ kind: 'giveProp', propId: 'cup' }],
            }),
            step('decide', { kind: 'choice', speech: null, buttons: true, options: [
              { optionId: 'yes', entityIds: ['cup'], lines: [], effects: [{ kind: 'setState', key: 'skip', value: true }] },
              { optionId: 'no', entityIds: ['key'], lines: [], effects: [] },
            ] }, { targetRoomId: 'kitchen', effects: [{ kind: 'drawVariant', key: 'draw', choices: ['one', 'two'] }] }),
            step('hold', { kind: 'useHeld', propId: 'cup' }, { targetRoomId: 'kitchen', skipIf: [equals('skip', true)] }),
            step('say', { kind: 'speech', turnSlotId: 'tell-me', turnKind: 'plain' }, { targetRoomId: 'kitchen' }),
            step('wait', { kind: 'wait', milliseconds: delay }, { targetRoomId: 'kitchen' }),
            step('bed', { kind: 'sleep', entityId: 'key' }, { targetRoomId: 'kitchen', targetEntityId: 'key' }),
          ]),
        }));
        const route = [tap(yes ? 'cup' : 'key'), cross('hall-kitchen'), choice(yes ? 'yes' : 'no')];
        const partial = runtime.replay(route);
        expect(runtime.replay(route).context.draws).toEqual(partial.context.draws);
        const events = [...yes ? [] : [held], useFallback ? fallback : recognized('tell-me'), tick(delay), tap('key'), tick(86_400_000)];
        const restored = runtime.restore(runtime.serialize(partial));
        expect(runtime.view(runtime.replay(events, restored)).outcome).toBe('completed');
        const proof = solveQuest(runtime);
        expect(proof).toMatchObject({ ok: true, exhaustive: true, softLockStates: 0 });
        expect(runtime.view(runtime.replay(proof.witness ?? [])).outcome).toBe('completed');
        expect(proof.completionStates).toBe(4);
      }), { numRuns: 60 });
  }, 30_000);
});

describe('authored Family House proof cases', () => {
  it('shares seeded draw keys with state guards and skips all Q12 throws on decline', () => {
    const input = fixture({
      quests: author([
        step('draw', { kind: 'talkTo', npcId: 'greeter' }, {
          effects: [{ kind: 'drawVariant', key: 'q12Draw', choices: ['GG', 'PP'] }],
        }),
        step('choose', { kind: 'choice', speech: null, buttons: true, options: [
          { optionId: 'yes', entityIds: [], lines: [], effects: [] },
          { optionId: 'no', entityIds: [], lines: [], effects: [{ kind: 'setState', key: 'q12Draw', value: 'declined' }] },
        ] }),
        step('ball', { kind: 'tap', entityId: 'greeter' }, {
          skipIf: [{ kind: 'drawIn', key: 'q12Draw', values: ['declined'] }],
          effects: [{ kind: 'recordCheck', itemId: 'cup-word' }],
        }),
        step('declined', { kind: 'wait', milliseconds: 1 }, {
          skipIf: [{ kind: 'drawIn', key: 'q12Draw', values: ['GG', 'PP'] }],
          preconditions: [equals('q12Draw', 'declined')], effects: [{ kind: 'setState', key: 'q12Draw', value: null }],
        }),
      ], { questId: 'quest_house_12' }),
    });
    const runtime = compileQuest(input);
    const before = runtime.replay([talkEvent]);
    expect(before.context.fields['q12Draw']).toBe(before.context.draws['q12Draw']);
    const declined = runtime.step(before, choice('no'));
    expect(declined.context.draws['q12Draw']).toBe('declined');
    expect(declined.context.checks).toEqual([]);
    expect(runtime.view(declined).quests[0]?.stepId).toBe('declined');
    const cleared = runtime.replay([tick(1)], runtime.restore(runtime.serialize(declined)));
    expect(cleared.context.draws['q12Draw']).toBeUndefined();
    expect(cleared.context.fields['q12Draw']).toBeUndefined();
    expect(solveQuest(runtime)).toMatchObject({ ok: true, softLockStates: 0 });

    const saved = compileQuest({ ...input, fields: { q12Draw: 'declined' }, draws: { q12Draw: 'PP', accent: 'test' } });
    expect(saved.initial().context.fields).toEqual({ q12Draw: 'declined', accent: 'test' });
    expect(saved.initial().context.draws).toEqual({ q12Draw: 'declined', accent: 'test' });
  });

  it('keeps recorded outcomes while merging proof histories that differ only by assistance', () => {
    const runtime = compileQuest(fixture({ quests: author([
      step('check', { kind: 'talkTo', npcId: 'greeter' }, {
        helpLine: line, effects: [{ kind: 'recordCheck', itemId: 'cup-word' }, { kind: 'proveNeed', need: 'talk' }],
      }),
    ]) }));
    expect(runtime.replay([talkEvent]).context.checks).toEqual([{ itemId: 'cup-word', passed: true }]);
    expect(runtime.replay([idle, advance, talkEvent]).context.checks).toEqual([{ itemId: 'cup-word', passed: false }]);
    expect(solveQuest(runtime)).toMatchObject({ ok: true, completionStates: 1 });
  });

  it('plays a non-interruptible arrival instruction before travel and uses source-side portal evidence', () => {
    const runtime = compileQuest(fixture({
      rooms: [room('hall', { doors }), room('kitchen')],
      resolveKnot: () => [line], quests: author([
        step('go', { kind: 'enterRoom', roomId: 'kitchen' }, {
          targetRoomId: 'kitchen', targetEntityId: 'hall-kitchen', inkKnot: 'travel', interruptibleAudio: false,
        }),
      ]),
    }));
    const initial = runtime.initial();
    expect(runtime.view(initial)).toMatchObject({ roomId: 'hall', playback: { kind: 'prompt' } });
    expect(runtime.replay([cross('hall-kitchen'), abort]).context).toEqual(initial.context);
    const proof = solveQuest(runtime);
    expect(proof).toMatchObject({ ok: true, witness: [advance, cross('hall-kitchen')] });
    expect(runtime.view(runtime.replay(proof.witness ?? [])).outcome).toBe('completed');
  });
});
