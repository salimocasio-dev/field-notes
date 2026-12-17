// Shared fixtures for the Quest Factory tests: neutral English ids, not real content.
import {
  createDeclarativeQuestSchema,
  createSpatialRoomSchema,
  createWorldIdSchemas,
} from '../src/index';

export const FIXTURE_MANIFEST = {
  rooms: ['kitchen', 'porch', 'bedroom'],
  npcs: ['mama', 'papa'],
  props: ['cup', 'key'],
  doors: ['kitchenToPorch', 'porchToKitchen'],
  audioClips: ['clipHello', 'clipThanks', 'clipKey'],
  vocab: ['taza', 'llave', 'puerta'],
} as const;

export const ids = createWorldIdSchemas(FIXTURE_MANIFEST);
export const questSchema = createDeclarativeQuestSchema(ids);
export const roomSchema = createSpatialRoomSchema(ids);

export function validQuest(): Record<string, unknown> {
  return {
    questId: 'fetchTheCup',
    startRoomId: 'kitchen',
    prerequisites: [],
    steps: [
      {
        stepId: 'askMama',
        hudPrompt: 'Talk to Mama',
        targetRoomId: 'kitchen',
        targetEntityId: 'mama',
        preconditions: [{ kind: 'flag', flag: 'started', value: false }],
        trigger: { kind: 'talkTo', npcId: 'mama' },
        effects: [
          { kind: 'giveProp', propId: 'cup' },
          { kind: 'teachVocab', vocabId: 'taza' },
        ],
        onExitRoomBehavior: 'keepActive',
        lines: [
          {
            speakerId: 'mama',
            text: 'Toma la taza.',
            audioClipId: 'clipHello',
            vocabIds: ['taza'],
          },
          {
            speakerId: null,
            text: 'Gracias.',
            audioClipId: null,
            vocabIds: [],
          },
        ],
      },
      {
        stepId: 'goToPorch',
        hudPrompt: 'Go to the porch',
        targetRoomId: 'porch',
        targetEntityId: 'kitchenToPorch',
        preconditions: [{ kind: 'holdingProp', propId: 'cup' }],
        trigger: { kind: 'useDoor', doorId: 'kitchenToPorch' },
        effects: [{ kind: 'unlockDoor', doorId: 'porchToKitchen' }],
        onExitRoomBehavior: 'resetStep',
        lines: [],
      },
    ],
  };
}

export function validRoom(): Record<string, unknown> {
  const position = (): Record<string, number> => ({ x: 0, y: 0, z: 0 });
  return {
    roomId: 'kitchen',
    zones: [
      {
        zoneId: 'floor',
        kind: 'walkableFloor',
        polygon: [
          { x: 0, z: 0 },
          { x: 4, z: 0 },
          { x: 4, z: 4 },
        ],
      },
    ],
    doors: [
      {
        doorId: 'kitchenToPorch',
        toRoomId: 'porch',
        traversal: 'bidirectional',
        position: position(),
        arrivalSpawnId: 'fromKitchen',
      },
    ],
    spawnPoints: [{ spawnId: 'start', position: position(), facingYawRadians: 0 }],
    propAnchors: [{ propId: 'cup', position: position() }],
    npcAnchors: [{ npcId: 'mama', position: position() }],
    navmesh: { format: 'navcat', path: 'navmeshes/kitchen.json' },
  };
}

// Clone, then change one value at a path, so a test fails for exactly one reason.
export function withValue(
  base: Record<string, unknown>,
  path: (string | number)[],
  value: unknown,
) {
  const copy: unknown = structuredClone(base);
  let node = copy;
  for (const key of path.slice(0, -1)) {
    node = (node as Record<string | number, unknown>)[key];
  }
  const last = path[path.length - 1];
  if (last === undefined) throw new Error('empty path');
  (node as Record<string | number, unknown>)[last] = value;
  return copy;
}
