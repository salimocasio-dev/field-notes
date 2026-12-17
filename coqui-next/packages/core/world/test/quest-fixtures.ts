import type { DeclarativeQuest, QuestLine, QuestStep, SpatialRoom } from '@coqui/contracts';
import type { CompileQuestInput, QuestEvent, QuestWalkability } from '../src/index';

export const fixtureManifest = {
  rooms: ['hall', 'kitchen', 'garden', 'cellar'],
  npcs: ['greeter', 'cook'],
  props: ['cup', 'key'],
  doors: ['hall-kitchen', 'side-door', 'garden-gate', 'return-door', 'cellar-door'],
  audioClips: ['cup-clip'],
  vocab: ['cup-word'],
};

export const point = (x = 1, z = 1) => ({ x, y: 0, z });

export const fixtureWalkability: QuestWalkability = ({ position }, navmesh) =>
  navmesh.path.startsWith('baked/') && position.y === 0 &&
  position.x >= 0 && position.x <= 4 && position.z >= 0 && position.z <= 4;

export function door(
  doorId: string,
  toRoomId: string,
  traversal: SpatialRoom['doors'][number]['traversal'] = 'oneWay',
  arrivalSpawnId: string | null = null,
): SpatialRoom['doors'][number] {
  return { doorId, toRoomId, traversal, arrivalSpawnId, position: point() };
}

export function room(roomId: string, overrides: Partial<SpatialRoom> = {}): SpatialRoom {
  return {
    roomId,
    zones: [{
      zoneId: 'floor', kind: 'walkableFloor',
      polygon: [point(0, 0), point(4, 0), point(4, 4), point(0, 4)]
        .map(({ x, z }) => ({ x, z })),
    }],
    doors: [],
    spawnPoints: [{ spawnId: 'default', position: point(), facingYawRadians: 0 }],
    propAnchors: [],
    npcAnchors: [],
    navmesh: { format: 'navcat', path: `baked/${roomId}.json` },
    ...overrides,
  };
}

export function quest(steps: QuestStep[], options: Partial<DeclarativeQuest> = {}): DeclarativeQuest {
  return { questId: 'fetch-cup', startRoomId: 'hall', prerequisites: [], steps, ...options };
}

export function talk(overrides: Partial<QuestStep> = {}): QuestStep {
  return {
    stepId: 'ask', hudPrompt: 'Talk to the greeter', targetRoomId: 'hall', targetEntityId: 'greeter',
    preconditions: [], trigger: { kind: 'talkTo', npcId: 'greeter' },
    effects: [], lines: [], onExitRoomBehavior: 'keepActive',
    ...overrides,
  };
}

export const lines: QuestLine[] = [
  { speakerId: 'greeter', text: 'Your cup.', audioClipId: 'cup-clip', vocabIds: ['cup-word'] },
  { speakerId: null, text: 'Thanks.', audioClipId: null, vocabIds: [] },
];

export const greeter = { npcId: 'greeter', position: point() };
export const talkEvent: QuestEvent = { type: 'talkTo', npcId: 'greeter' };
export const advance: QuestEvent = { type: 'advanceDialogue' };
export const abort: QuestEvent = { type: 'abortDialogue' };
export const cross = (doorId: string): QuestEvent => ({ type: 'useDoor', doorId });

export function fixture(overrides: Partial<CompileQuestInput> = {}): CompileQuestInput {
  return {
    manifest: fixtureManifest,
    rooms: [room('hall', { npcAnchors: [greeter] })],
    quests: quest([talk()]),
    isWalkable: fixtureWalkability,
    ...overrides,
  };
}
