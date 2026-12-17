import type { DeclarativeQuest, QuestStep, SpatialRoom } from '@coqui/contracts';
import type { NavMesh } from 'navcat';
import { generateSoloNavMesh } from 'navcat/blocks';
import type { QuestHarnessInput } from '../src/index.ts';

export const point = (x: number, z: number) => ({ x, y: 0, z });

export function bake(blocker: 'table' | 'divider' | 'none'): NavMesh {
  const positions = [0, 0, 0, 0, 0, 8, 12, 0, 8, 12, 0, 0];
  const indices = [0, 1, 2, 0, 2, 3];
  if (blocker !== 'none') {
    const [near, far] = blocker === 'divider' ? [0, 8] : [2, 6];
    positions.push(4, 0.2, near, 4, 0.2, far, 6, 0.2, far, 6, 0.2, near);
    // A downward-facing cap cuts out the floor, matching the QF05 bake.
    indices.push(4, 6, 5, 4, 7, 6);
  }
  const { navMesh } = generateSoloNavMesh({ positions, indices }, {
    cellSize: 0.1, cellHeight: 0.05,
    walkableRadiusVoxels: 2, walkableRadiusWorld: 0.2,
    walkableClimbVoxels: 1, walkableClimbWorld: 0.05,
    walkableHeightVoxels: 36, walkableHeightWorld: 1.8,
    walkableSlopeAngleDegrees: 45, borderSize: 0, minRegionArea: 8, mergeRegionArea: 20,
    maxSimplificationError: 0.5, maxEdgeLength: 32, maxVerticesPerPoly: 6,
    detailSampleDistance: 0.5, detailSampleMaxError: 0.05,
  });
  return JSON.parse(JSON.stringify(navMesh)) as NavMesh;
}

const door = (doorId: string, toRoomId: string, x: number, z: number,
  traversal: SpatialRoom['doors'][number]['traversal'] = 'oneWay',
  arrivalSpawnId: string | null = null): SpatialRoom['doors'][number] =>
  ({ doorId, toRoomId, position: point(x, z), traversal, arrivalSpawnId });

function room(roomId: string, data: Partial<SpatialRoom>): SpatialRoom {
  return {
    roomId,
    doors: [],
    zones: [{
      zoneId: 'floor', kind: 'walkableFloor',
      polygon: [{ x: 0, z: 0 }, { x: 0, z: 8 }, { x: 12, z: 8 }, { x: 12, z: 0 }],
    }],
    propAnchors: [{ propId: 'mug', position: point(2, 2) }],
    npcAnchors: [],
    spawnPoints: [{ spawnId: 'default', position: point(2, 4), facingYawRadians: 0 }],
    navmesh: { format: 'navcat', path: `rooms/${roomId}.navmesh.json` },
    ...data,
  };
}

const hall = room('hall', {
  doors: [door('short-door', 'kitchen', 2, 1.5), door('hall-side', 'side', 10, 6.5)],
  propAnchors: [
    { propId: 'key', position: point(10, 4) },
    { propId: 'mug', position: point(2, 2) },
    { propId: 'shelf', position: point(2, 5) },
  ],
  npcAnchors: [{ npcId: 'host', position: point(3, 2) }],
});
const side = room('side', {
  doors: [
    door('side-fast', 'kitchen', 2, 3),
    door('side-kitchen', 'kitchen', 3, 5, 'bidirectional', 'by-table'),
    door('side-hall', 'hall', 2, 6),
  ],
});
const kitchen = room('kitchen', {
  spawnPoints: [
    { spawnId: 'default', position: point(2, 4), facingYawRadians: 0 },
    { facingYawRadians: Math.PI / 2, position: { z: 4, x: 9, y: 0 }, spawnId: 'by-table' },
  ],
  npcAnchors: [{ npcId: 'cook', position: point(8, 5) }],
});

function step(stepId: string, targetRoomId: string, targetEntityId: string, trigger: QuestStep['trigger'],
  rest: Partial<QuestStep> = {}): QuestStep {
  return {
    stepId, targetRoomId, targetEntityId, trigger, hudPrompt: `Find ${targetEntityId}`,
    preconditions: [], effects: [], onExitRoomBehavior: 'keepActive', lines: [], ...rest,
  };
}

function quest(questId: string, steps: QuestStep[], prerequisites: string[] = []): DeclarativeQuest {
  return { questId, startRoomId: 'hall', prerequisites, steps };
}

export const takeKey = step('get-key', 'hall', 'key', { kind: 'tap', entityId: 'key' }, {
  effects: [{ kind: 'giveProp', propId: 'key' }],
});
const talkToCook = step('ask-cook', 'kitchen', 'cook', { kind: 'talkTo', npcId: 'cook' }, {
  lines: [
    { speakerId: 'cook', text: '¿Tienes la llave?', audioClipId: null, vocabIds: [] },
    { speakerId: null, text: 'Sí, aquí está.', audioClipId: null, vocabIds: [] },
  ],
});

const chapter = [
  quest('key-quest', [
    takeKey,
    talkToCook,
    step('give-key', 'kitchen', 'cook', { kind: 'giveProp', npcId: 'cook', propId: 'key' }, {
      effects: [{ kind: 'takeProp', propId: 'key' }],
    }),
    step('reenter-kitchen', 'kitchen', 'cook', { kind: 'enterRoom', roomId: 'kitchen' }),
    step('use-return', 'hall', 'side-hall', { kind: 'useDoor', doorId: 'side-hall' }),
  ]),
  quest('return-quest', [
    step('thank-host', 'hall', 'host', { kind: 'talkTo', npcId: 'host' }),
  ], ['key-quest']),
];

export function brokenChapter() {
  return [quest('broken-quest', [
    takeKey,
    step('ask-host', 'hall', 'host', { kind: 'talkTo', npcId: 'host' }),
    step('check-shelf', 'hall', 'shelf', { kind: 'tap', entityId: 'shelf' }, { onExitRoomBehavior: 'abandonQuest' }),
  ])];
}

export const seedProgress = '{"words":{"llave":{"heard":3}}}';

export function fixture(overrides: Partial<QuestHarnessInput> = {}): QuestHarnessInput {
  const flat = bake('none');
  return {
    manifest: {
      rooms: ['hall', 'kitchen', 'side'], npcs: ['host', 'cook'], props: ['key', 'mug', 'shelf'],
      doors: ['short-door', 'hall-side', 'side-fast', 'side-kitchen', 'side-hall'],
      audioClips: [], vocab: [],
    },
    rooms: [hall, side, kitchen],
    navmeshes: new Map([
      ['rooms/hall.navmesh.json', bake('table')], ['rooms/side.navmesh.json', flat], ['rooms/kitchen.navmesh.json', flat],
    ]),
    quests: chapter,
    lockedDoorIds: ['short-door', 'side-fast'],
    startTimeMs: 1_000,
    seed: 23,
    createProgress() {
      let json = seedProgress;
      return { export: () => json, import: (value) => { json = value; } };
    },
    ...overrides,
  };
}

export function parallelChapter() {
  return [
    quest('distant-quest', [talkToCook]),
    quest('unlock-quest', [{
      ...takeKey,
      effects: [{ kind: 'unlockDoor', doorId: 'short-door' }],
    }]),
  ];
}
