import { describe, expect, it } from 'vitest';
import { compileQuest, QuestCompileError, solveQuest, type QuestEvent } from '../src/index';
import { advance, cross, door, fixture, fixtureManifest, greeter, lines, point, quest, room, talk, talkEvent } from './quest-fixtures';

describe('quest definition checking', () => {
  it('validates unknown JSON with the contract schemas and reports the data path', () => {
    expect(() => compileQuest(fixture({
      manifest: { ...fixtureManifest, rooms: ['hall', 'hall'] },
    }))).toThrow(/manifest\.rooms\.1/);
    expect(() => compileQuest(fixture({
      quests: quest([talk({ trigger: { kind: 'talkTo', npcId: 'unknown' } })]),
    }))).toThrow(/quests\[0\]\.steps\.0\.trigger\.npcId/);
    expect(() => compileQuest(fixture({
      rooms: [room('hall', { navmesh: { format: 'navcat', path: '../escape.json' } })],
    }))).toThrow(/rooms\[0\]\.navmesh\.path/);
  });

  it('rejects duplicate and unresolved definitions', () => {
    expect(() => compileQuest(fixture({ rooms: [room('hall'), room('hall')] }))).toThrow(/Duplicate room/);
    expect(() => compileQuest(fixture({ quests: [quest([talk()]), quest([talk()])] }))).toThrow(/Duplicate quest/);
    expect(() => compileQuest(fixture({
      quests: quest([talk({ targetRoomId: 'cellar' })]),
    }))).toThrow(/no room "cellar"/);
    expect(() => compileQuest(fixture({
      quests: quest([talk({ preconditions: [{ kind: 'questCompleted', questId: 'absent' }] })]),
    }))).toThrow(/checks unknown quest "absent"/);
    expect(() => compileQuest(fixture({
      quests: quest([talk({ effects: [{ kind: 'unlockDoor', doorId: 'cellar-door' }] })]),
    }))).toThrow(/changes unplaced door "cellar-door"/);
  });

  it('reports a prerequisite cycle and rejects unknown prerequisites', () => {
    expect(() => compileQuest(fixture({
      quests: [
        quest([talk()], { questId: 'a', prerequisites: ['b'] }),
        quest([talk()], { questId: 'b', prerequisites: ['a'] }),
      ],
    }))).toThrow(/a -> b -> a/);
    expect(() => compileQuest(fixture({
      quests: quest([talk()], { prerequisites: ['absent'] }),
    }))).toThrow(/unknown prerequisite "absent"/);
  });

  it('validates directed topology, portal collisions, and named arrival spawns', () => {
    expect(() => compileQuest(fixture({
      rooms: [room('hall'), room('kitchen', { doors: [door('hall-kitchen', 'hall')] })],
    }))).toThrow(/unreachable.*kitchen/);
    expect(() => compileQuest(fixture({
      rooms: [room('hall', { doors: [door('hall-kitchen', 'kitchen')] })],
    }))).toThrow(/missing room "kitchen"/);
    expect(() => compileQuest(fixture({
      rooms: [room('hall', { doors: [door('hall-kitchen', 'kitchen', 'oneWay', 'absent')] }), room('kitchen')],
    }))).toThrow(/missing arrival spawn "kitchen\/absent"/);
    expect(() => compileQuest(fixture({
      rooms: [
        room('hall', { doors: [door('hall-kitchen', 'kitchen', 'bidirectional')] }),
        room('kitchen', { doors: [door('hall-kitchen', 'garden')] }),
        room('garden'),
      ],
    }))).toThrow(QuestCompileError);
    const explicitReverse = compileQuest(fixture({
      rooms: [
        room('hall', { npcAnchors: [greeter], doors: [door('hall-kitchen', 'kitchen', 'bidirectional')] }),
        room('kitchen', { doors: [door('hall-kitchen', 'hall', 'bidirectional')] }),
      ],
    }));
    expect(explicitReverse.enabledEvents(explicitReverse.replay([cross('hall-kitchen')]))).toEqual([cross('hall-kitchen')]);
  });
});

describe('stateful forward and reverse quest proof', () => {
  it('finds a shortest replayable witness and uses every completion for reverse BFS', () => {
    const runtime = compileQuest(fixture({
      rooms: [
        room('hall', { doors: [
          door('hall-kitchen', 'kitchen', 'oneWay', 'main'),
          door('side-door', 'kitchen', 'oneWay', 'side'),
        ] }),
        room('kitchen', {
          npcAnchors: [greeter],
          spawnPoints: [
            { spawnId: 'main', position: point(), facingYawRadians: 0 },
            { spawnId: 'side', position: point(2), facingYawRadians: 1 },
          ],
        }),
      ],
      quests: quest([talk({ targetRoomId: 'kitchen' })]),
    }));
    const witness = [cross('hall-kitchen'), talkEvent];
    expect(solveQuest(runtime)).toEqual({
      ok: true, exhaustive: true, reachableStates: 5, reachableEdges: 4, completionStates: 2,
      coReachableStates: 5, softLockStates: 0, affordanceFailureStates: 0,
      witness, shortestSoftLock: null, errors: [],
    });
    expect(runtime.view(runtime.replay(witness)).outcome).toBe('completed');
    expect(runtime.view(runtime.replay([cross('side-door'), talkEvent])).spawn.spawnId).toBe('side');
  });

  it('reports the empty trace for a key behind its own locked door', () => {
    const runtime = compileQuest(fixture({
      rooms: [
        room('hall', { doors: [door('hall-kitchen', 'kitchen')] }),
        room('kitchen', { propAnchors: [{ propId: 'key', position: point() }] }),
      ],
      lockedDoorIds: ['hall-kitchen'],
      quests: quest([talk({
        targetRoomId: 'kitchen', targetEntityId: 'key', trigger: { kind: 'tap', entityId: 'key' },
        effects: [{ kind: 'giveProp', propId: 'key' }, { kind: 'unlockDoor', doorId: 'hall-kitchen' }],
      })]),
    }));
    const result = solveQuest(runtime);
    expect(result).toMatchObject({
      ok: false, exhaustive: true, reachableStates: 1, completionStates: 0, coReachableStates: 0,
      softLockStates: 1, witness: null, shortestSoftLock: [],
    });
    expect(result.errors).toContainEqual({
      code: 'affordance', count: 1, trace: [], issues: ['fetch-cup/ask: no unlocked path to the target room'],
    });
  });

  it('finds the shortest one-way detour trap even when the quest can be won', () => {
    const runtime = compileQuest(fixture({
      rooms: [
        room('hall', {
          doors: [door('hall-kitchen', 'kitchen', 'bidirectional')], propAnchors: [{ propId: 'cup', position: point() }],
        }),
        room('kitchen', { npcAnchors: [greeter], doors: [door('garden-gate', 'garden')] }),
        room('garden'),
      ],
      lockedDoorIds: ['garden-gate'],
      quests: quest([
        talk({
          stepId: 'prepare', targetEntityId: 'cup', trigger: { kind: 'tap', entityId: 'cup' },
          effects: [{ kind: 'unlockDoor', doorId: 'garden-gate' }],
        }),
        talk({ targetRoomId: 'kitchen', lines }),
      ]),
    }));
    const tap: QuestEvent = { type: 'tap', entityId: 'cup' };
    const witness = [tap, cross('hall-kitchen'), talkEvent, advance, advance];
    const shortestSoftLock = [tap, cross('hall-kitchen'), cross('garden-gate')];
    const result = solveQuest(runtime);
    expect(result).toMatchObject({ ok: false, exhaustive: true, witness, shortestSoftLock });
    expect(result.softLockStates).toBeGreaterThan(0);
    expect(runtime.view(runtime.replay(witness)).outcome).toBe('completed');
    expect(runtime.view(runtime.replay(shortestSoftLock))).toMatchObject({
      roomId: 'garden', outcome: 'active', quests: [{ stepId: 'ask' }],
    });
  });

  it('treats abandonment as a reachable losing state and explores dialogue aborts', () => {
    const runtime = compileQuest(fixture({
      rooms: [
        room('hall', { npcAnchors: [greeter], doors: [door('hall-kitchen', 'kitchen', 'bidirectional')] }),
        room('kitchen'),
      ],
      quests: quest([talk({ lines, onExitRoomBehavior: 'abandonQuest' })]),
    }));
    const result = solveQuest(runtime);
    expect(result).toMatchObject({
      ok: false, witness: [talkEvent, advance, advance], shortestSoftLock: [cross('hall-kitchen')],
      coReachableStates: 4, softLockStates: 1, reachableEdges: 8,
    });
    expect(runtime.view(runtime.replay([cross('hall-kitchen')])).outcome).toBe('abandoned');
  });

  it('requires a physically usable door for a useDoor objective', () => {
    const input = fixture({
      rooms: [room('hall', { doors: [door('hall-kitchen', 'kitchen')] }), room('kitchen')],
      quests: quest([talk({
        targetRoomId: 'kitchen', targetEntityId: 'hall-kitchen', trigger: { kind: 'useDoor', doorId: 'hall-kitchen' },
      })]),
    });
    expect(solveQuest(compileQuest(input))).toMatchObject({ ok: true, witness: [cross('hall-kitchen')] });
    const locked = solveQuest(compileQuest({ ...input, lockedDoorIds: ['hall-kitchen'] }));
    expect(locked.errors).toContainEqual({
      code: 'affordance', count: 1, trace: [], issues: ['fetch-cup/ask: target door is locked'],
    });
  });

  it('requires an actual reachable ingress for an enterRoom objective while already inside', () => {
    const runtime = compileQuest(fixture({
      rooms: [
        room('hall', { npcAnchors: [greeter], doors: [door('hall-kitchen', 'kitchen', 'bidirectional')] }),
        room('kitchen'),
      ],
      quests: quest([talk({ trigger: { kind: 'enterRoom', roomId: 'hall' } })]),
    }));
    expect(solveQuest(runtime)).toMatchObject({
      ok: true, witness: [cross('hall-kitchen'), cross('hall-kitchen')],
    });
  });

  it.each([
    ['missing', fixture({ rooms: [room('hall')] }), 'no spatial anchor'],
    ['invisible', fixture({ entityOverrides: [{ roomId: 'hall', entityId: 'greeter', visible: false }] }), 'invisible'],
    ['unspawned', fixture({ entityOverrides: [{ roomId: 'hall', entityId: 'greeter', spawned: false }] }), 'unspawned'],
    ['non-interactable', fixture({ entityOverrides: [{ roomId: 'hall', entityId: 'greeter', interactable: false }] }), 'non-interactable'],
    ['outside navmesh', fixture({
      rooms: [room('hall', { npcAnchors: [{ ...greeter, position: point(8) }] })],
    }), 'outside the walkable navmesh'],
  ] as const)('rejects a %s target', (_label, input, reason) => {
    const result = solveQuest(compileQuest(input));
    expect(result).toMatchObject({ ok: false, shortestSoftLock: [], affordanceFailureStates: 1 });
    expect(result.errors).toContainEqual({
      code: 'affordance', count: 1, trace: [], issues: [expect.stringContaining(reason)],
    });
  });

  it('fails closed on absent navmesh evidence even with a replayable witness', () => {
    const result = solveQuest(compileQuest(fixture({ isWalkable: () => undefined })));
    expect(result).toMatchObject({ ok: false, exhaustive: true, witness: [talkEvent], softLockStates: 0 });
    expect(result.errors).toContainEqual({
      code: 'walkabilityEvidence', anchors: [expect.objectContaining({ roomId: 'hall', entityId: 'greeter' })], trace: [talkEvent],
    });
  });

  it('requires evidence for a reachable off-objective portal, even when the direct witness is verified', () => {
    const input = fixture({
      rooms: [
        room('hall', { npcAnchors: [greeter], doors: [door('hall-kitchen', 'kitchen', 'bidirectional')] }),
        room('kitchen'),
      ],
      isWalkable: ({ kind }) => kind === 'door' ? undefined : true,
    });
    const result = solveQuest(compileQuest(input));
    expect(result).toMatchObject({ ok: false, witness: [talkEvent], softLockStates: 0 });
    expect(result.errors).toContainEqual({
      code: 'walkabilityEvidence', trace: [cross('hall-kitchen')], anchors: [
        expect.objectContaining({ roomId: 'hall', entityId: 'hall-kitchen' }),
        expect.objectContaining({ roomId: 'kitchen', entityId: 'hall-kitchen' }),
      ],
    });
    expect(solveQuest(compileQuest({ ...input, lockedDoorIds: ['hall-kitchen'] }))).toMatchObject({ ok: true });
  });

  it('fails closed at the state cap without claiming a soft-lock count or a proof', () => {
    const runtime = compileQuest(fixture({ quests: quest([talk({ lines })]) }));
    expect(solveQuest(runtime, { maxStates: 1 })).toMatchObject({
      ok: false, exhaustive: false, reachableStates: 1,
      coReachableStates: null, softLockStates: null, witness: null, shortestSoftLock: null,
      errors: [{ code: 'stateBudget', limit: 1, trace: [talkEvent] }],
    });
    expect(solveQuest(runtime, { maxStates: 4 })).toMatchObject({ ok: true, reachableStates: 4 });
  });
});
