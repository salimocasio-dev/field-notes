import type { QuestStep, SpatialRoom } from '@coqui/contracts';
import { createQuestHarness, type QuestHarness } from '@coqui/testing';
import type { TownSceneDescriptor } from '@coqui/town-scenes';
import { buildNavMeshFromDescriptor } from '@coqui/town-stage';
import type { NavMesh } from 'navcat';
import { requireValue } from './fixture.ts';

export const QUEST_ROOM = 'home_kitchen';
export const QUEST_ID = 'qa-kitchen-tour';
export const glossary = {
  nevera: { word: 'nevera', meaning: 'refrigerator' },
  estufa: { word: 'estufa', meaning: 'stove' },
};
const targets = [
  { entity: 'ta_kitchen_fridge', vocab: 'nevera', stepId: 'find-fridge', approachOffsetX: 0.95,
    text: 'Aquí está la nevera. Guarda la comida fría.' },
  { entity: 'ta_kitchen_stove', vocab: 'estufa', stepId: 'find-stove', approachOffsetX: -0.8,
    text: 'Aquí está la estufa. Sirve para cocinar.' },
] as const;

export interface VisualQuest {
  readonly harness: QuestHarness;
  readonly meshes: ReadonlyMap<string, NavMesh>;
  readonly scenes: Readonly<Record<string, TownSceneDescriptor>>;
  readonly glossary: Readonly<Record<string, { readonly word: string; readonly meaning: string }>>;
  readonly steps: ReadonlyMap<string, QuestStep>;
}

export function createVisualQuest(scenes: VisualQuest['scenes']): VisualQuest {
  const scene = requireValue(scenes[QUEST_ROOM], QUEST_ROOM);
  const { minX, minZ, maxX, maxZ } = scene.walkBounds;
  const path = `rooms/${scene.id}.navmesh.json`;
  const spatial: SpatialRoom = {
    roomId: scene.id,
    doors: [],
    zones: [{
      zoneId: 'floor', kind: 'walkableFloor',
      polygon: [{ x: minX, z: minZ }, { x: minX, z: maxZ }, { x: maxX, z: maxZ }, { x: maxX, z: minZ }],
    }],
    propAnchors: targets.map(({ entity, approachOffsetX }) => {
      const prop = requireValue(scene.props.find(({ id, interactive }) => id === entity && interactive), entity);
      const approach = requireValue(prop.walkTo, `${entity} interaction pose`);
      // Stand to the side of the authored approach so the body and its tap
      // proxy leave the objective visible and reachable in the portrait view.
      return { propId: prop.id, position: { ...approach, x: approach.x + approachOffsetX } };
    }),
    npcAnchors: [],
    spawnPoints: [{ spawnId: 'default', position: scene.spawn, facingYawRadians: 0 }],
    navmesh: { format: 'navcat', path },
  };
  const steps: QuestStep[] = targets.map(({ entity, vocab, stepId, text }) => ({
    stepId, targetRoomId: scene.id, targetEntityId: entity, trigger: { kind: 'tap', entityId: entity },
    hudPrompt: `Toca la ${glossary[vocab].word}.`,
    preconditions: [], onExitRoomBehavior: 'keepActive',
    effects: [{ kind: 'setFlag', flag: stepId, value: true }],
    lines: [{ speakerId: null, text, audioClipId: null, vocabIds: [vocab] }],
  }));
  const mesh = buildNavMeshFromDescriptor(scene.walkBounds, scene.obstacles);
  const harness = createQuestHarness({
    rooms: [spatial], navmeshes: new Map([[path, mesh]]),
    manifest: { rooms: [scene.id], props: targets.map(({ entity }) => entity), npcs: [], doors: [],
      audioClips: [], vocab: Object.keys(glossary) },
    quests: [{ questId: QUEST_ID, startRoomId: scene.id, prerequisites: [], steps }],
    seed: 1768, startTimeMs: 1_000, maxMovementTicks: 128,
    createProgress() {
      let json = '{"words":{"nevera":{"heard":2}}}';
      return { export: () => json, import: (value) => { json = value; } };
    },
  });
  return { harness, meshes: new Map([[scene.id, mesh]]), scenes, glossary,
    steps: new Map(steps.map((step) => [stepKey(QUEST_ID, step.stepId), step])) };
}

export function stepKey(questId: string, stepId: string) {
  return JSON.stringify([questId, stepId]);
}
