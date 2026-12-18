import { resolve } from 'node:path';
import { beforeAll, describe, expect, it } from 'vitest';
import { checkHouseLanguage, houseFlowchart, readHouse, selectHouse } from '../dev/quest/family-house-content.ts';
import { compileHouseSpatial, houseStepTargets } from '../dev/quest/family-house-spatial.ts';
import { inspectHouseFrame } from '../dev/quest/family-house-visual.ts';
import { houseStageItems, type HouseVisualCase } from '../dev/quest/family-house-visual-plan.ts';

const repo = resolve(import.meta.dirname, '../../../..');
let candidate: Awaited<ReturnType<typeof readHouse>>;

beforeAll(async () => { candidate = await readHouse(repo, 'all'); }, 20_000);

describe('Family House verification', () => {
  it('selects only the complete pack and the exact q00–q15 aliases', () => {
    expect(selectHouse(['family_house'])).toBe('all');
    for (let id = 0; id < 16; id += 1) expect(selectHouse([`q${String(id).padStart(2, '0')}`])).toBe(id);
    for (const args of [[], ['q0'], ['Q00'], ['q16'], ['q00', 'extra'], ['../q00'], ['family_house', 'q00']]) {
      expect(selectHouse(args)).toBeNull();
    }
  });

  it('keeps real prerequisites when selecting the final quest', async () => {
    const selected = await readHouse(repo, 15);
    expect(selected.quests.map(({ questId }) => questId)).toEqual(['quest_house_15']);
    expect(selected.prefix.map(({ questId }) => questId)).toEqual(candidate.quests.map(({ questId }) => questId));
  }, 20_000);

  it('maps real source doors and alternate props without inventing held items', () => {
    const metrics = {};
    const spatial = compileHouseSpatial(candidate, metrics);
    expect(metrics).toMatchObject({ navmeshes: 6, unreachableAnchors: 0,
      inventoryControls: ['item_banana', 'porch_juice_glass_full', 'porch_water_glass_full'] });
    expect(spatial.stepBindings.get('q8EnterLiving')).toContainEqual(expect.objectContaining({
      roomId: 'family_house_front', target: { kind: 'doorway', id: 'door_to_living' },
    }));
    expect(spatial.stepBindings.get('q5WaterSmall')?.map(({ target }) => target.id)).toContain('ta_fh_front_plant_small_2');
    expect(spatial.stepBindings.get('q6DrinkWater')).toEqual([]);
    const choice = candidate.quests[12]?.steps.find(({ stepId }) => stepId === 'q12WantPlay');
    if (!choice) throw new Error('Missing patio choice.');
    expect(houseStepTargets(choice)).toEqual(['patio_ball_big', 'patio_ball_small', 'hermana']);
  });

  it('fails closed on a missing real Town scene approach', () => {
    const firstQuest = candidate.quests[0];
    const step = firstQuest?.steps[0];
    if (!firstQuest || !step) throw new Error('Missing porch entry.');
    expect(() => compileHouseSpatial({
      ...candidate, prefix: [{ ...firstQuest, steps: [{ ...step, trigger: { kind: 'tap', entityId: 'missing' } }] }],
    }, {})).toThrow(expect.objectContaining({
      findings: [expect.objectContaining({ rule: 'quest.spatial.prop' })],
    }));
  });

  it('keeps deterministic escaped Mermaid labels and real branches', () => {
    const quests = candidate.quests.map((quest) => ({
      ...quest, steps: quest.steps.map((step) => ({ ...step, hudPrompt: 'Hola "#<>&\n' })),
    }));
    const output = houseFlowchart(quests);
    expect(output).toBe(houseFlowchart(quests));
    expect(output).toContain('Hola #34;#35;#60;#62;#38;#10;');
    expect(output).toContain('skip if drawIn');
    expect(output).toContain('["yes"] -->');
  });

  it('rejects an unrecorded source clip used by both gender runs', async () => {
    const id = 'a1_house_v3_q00_model_mami';
    const recordedClipIds = new Set(candidate.town.recordedClipIds);
    recordedClipIds.delete(id);
    await expect(checkHouseLanguage({ ...candidate, town: { ...candidate.town, recordedClipIds } }, {}))
      .rejects.toThrow(expect.objectContaining({
        findings: expect.arrayContaining([expect.objectContaining({ rule: 'quest.audio.parity' })]) as unknown,
      }));
  });

  it('keeps the kitchen bunch pickable after the learner eats a serving', () => {
    const scene = compileHouseSpatial(candidate, {}).scenes.get('family_house_kitchen');
    if (!scene) throw new Error('Missing kitchen scene.');
    const fields = { kitchenGuineo: 'eaten', guineoBunch: 2 };
    const id = 'ta_fh_kitchen_banana';
    expect(houseStageItems(scene, fields, [], []).find((item) => item.id === id)?.state).toBe('normal');
    expect(houseStageItems(scene, fields, ['item_banana'], []).find((item) => item.id === id)?.state).toBe('hidden');
  });

  it('rejects a wrong screen pick and a blank SwiftShader frame', () => {
    const target = { kind: 'actor', id: 'mama' } as const;
    const roomId = 'family_house_front';
    const pose = { x: 0, y: 0, z: 0 };
    const entry: HouseVisualCase = {
      id: 'frame-000', shuttersOpen: false, checkpoints: [0],
      bindings: [{ roomId, entityId: 'mama', target, approach: pose, position: pose }],
      snapshot: { version: 1, sceneId: roomId, roomId, buildingId: 'family_house',
        actors: [], items: [], doorways: [], camera: { mode: 'overview' }, timeBlock: 'morning', reducedMotion: true },
    };
    const frame = { frames: 1, width: 390, height: 844, webgl2: true, gpu: 'SwiftShader',
      triangles: 2, drawCalls: 1, litCoverage: 0, range: 0 };
    const pick = { kind: 'actor', id: 'papa', x: 10, y: 10, source: 'stage', corner: 'se' } as const;
    const hits = [{ target, attempts: 1, pick, observed: ['actor:papa'] }];
    expect(inspectHouseFrame(entry, { sceneId: roomId, frame, hits }, 'report.json').map(({ rule }) => rule))
      .toEqual(['quest.visual.frame', 'quest.visual.hitbox']);
  });
});
