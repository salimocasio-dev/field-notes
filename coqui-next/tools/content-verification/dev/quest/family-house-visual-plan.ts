import {
  makeCharacterAppearance, TOWN_STAGE_CONTRACT_VERSION, type TownStageActorView, type TownStageItemView,
  type TownStageSnapshot,
} from '@coqui/contracts';
import { getSceneInteractionAnchor, worldPointToLayout, type TownSceneDescriptor, type Vec3 } from '@coqui/town-scenes';
import type { CompiledQuest, QuestSnapshot } from '@coqui/world';
import type { HouseCandidate } from './family-house-content.ts';
import type { HouseCheckpoint } from './family-house-runtime.ts';
import { houseNpcPosition, triggerTargets, type HouseBinding, type HouseSpatial } from './family-house-spatial.ts';
import { fail } from './report.ts';

const appearance = makeCharacterAppearance({
  bodyId: 'body_child_walking', skinToneId: 'default', hairId: 'hair_short_messy',
  hairColorId: 'default', accentColorId: 'default',
});
const worldBindingId = ({ entityId, roomId }: HouseBinding) => `${roomId}/${entityId}`;

export interface HouseVisualCase {
  readonly id: string;
  readonly snapshot: TownStageSnapshot;
  readonly shuttersOpen: boolean;
  readonly bindings: readonly HouseBinding[];
  readonly checkpoints: number[];
}

function actorsFor(candidate: HouseCandidate, scene: TownSceneDescriptor, position: Vec3, stepId: string,
  fields: QuestSnapshot['context']['fields'], bindings: readonly HouseBinding[]): TownStageActorView[] {
  const actors: TownStageActorView[] = [
    { id: 'player', kind: 'player', position: worldPointToLayout(scene.floorSpace, position), heading: 0, animation: 'idle', appearance },
  ];
  const authored = [
    'mama',
    ...(scene.id === 'family_house_front' && ['porch', 'at_window'].includes(String(fields['abuelaAt'])) ? ['abuela'] : []),
    ...(scene.id === 'family_house_front' && fields['papaAt'] === 'at_window' ? ['papa'] : []),
    ...(scene.id === 'family_house_living' && fields['papaAt'] === 'inside' ? ['papa'] : []),
    ...(scene.id === 'family_house_kitchen' && (fields['abuelaAt'] === 'kitchen' || /^q(?:9|13)/u.test(stepId)) ? ['abuela'] : []),
    ...(scene.id === 'family_house_patio' && stepId.startsWith('q12') ? ['hermana'] : []),
  ];
  const ids = new Set([...authored, ...bindings.filter(({ target }) => target.kind === 'actor').map(({ entityId }) => entityId)]);
  for (const id of ids) {
    const point = houseNpcPosition(candidate, scene, id, stepId, fields);
    if (!point) {
      if (bindings.some(({ target }) => target.kind === 'actor' && target.id === id)) {
        fail(candidate.source, 'quest.visual.actor', `Missing scripted actor ${scene.id}/${id} at ${stepId}.`);
      }
      continue;
    }
    const anchor = scene.npcs.find(({ npcId }) => npcId === id);
    actors.push({ id, kind: 'npc', position: worldPointToLayout(scene.floorSpace, point),
      heading: (anchor?.rotationY ?? 0) - Math.PI / 2, animation: 'idle', appearance: null });
  }
  return actors;
}

export function houseStageItems(scene: TownSceneDescriptor, fields: QuestSnapshot['context']['fields'],
  heldPropIds: readonly string[], bindings: readonly HouseBinding[]) {
  const items = new Map<string, TownStageItemView>();
  const glass = fields['porchChairEmptyGlass'] === 'on_chair'
    ? getSceneInteractionAnchor(scene, 'porch_chair_empty_glass_on_chair') : null;
  for (const prop of scene.props) {
    if (!prop.interactive) continue;
    const id = prop.touchAreaId ?? prop.id;
    // Match Town's held-item hiding. The script can mark a serving eaten
    // while the remaining bunch is still the next tappable objective.
    const hidden = heldPropIds.includes(id) || prop.itemId !== null && heldPropIds.includes(prop.itemId);
    items.set(id, { id, position: glass && id === 'ta_fh_front_drinking_glass'
      ? worldPointToLayout(scene.floorSpace, glass.contact) : null, state: hidden ? 'hidden' : 'normal' });
  }
  for (const { target } of bindings) {
    if (target.kind === 'item' && !items.has(target.id)) items.set(target.id, {
      id: target.id, position: null, state: 'normal',
    });
  }
  return [...items.values()];
}

function targetPresent(binding: HouseBinding, checkpoint: HouseCheckpoint, state: QuestSnapshot): boolean {
  const fields = state.context.fields;
  if (binding.entityId === 'porch_umbrella') {
    return fields['porchUmbrella'] === 'on_chair' ||
      checkpoint.stepId === 'q14CheckVaso' && fields['porchUmbrella'] === undefined;
  }
  if (binding.entityId === 'living_empty_glass') {
    return fields['livingEmptyGlass'] === 'on_sofa' || checkpoint.stepId === 'q11NeedMessy' &&
      fields['livingEmptyGlass'] === undefined && !state.context.heldPropIds.includes('item_drinking_glass');
  }
  return true;
}

export function planHouseVisual(candidate: HouseCandidate, spatial: HouseSpatial, runtime: CompiledQuest,
  checkpoints: readonly HouseCheckpoint[]) {
  const cases: HouseVisualCase[] = [];
  const byVisual = new Map<string, HouseVisualCase>();
  const needed = new Map<string, HouseBinding>();
  const planned = new Set<string>();
  const steps = candidate.quests.flatMap((quest) => quest.steps);
  const wholeChain = candidate.quests.length === candidate.house.quests.length;
  for (const step of steps) {
    for (const binding of spatial.stepBindings.get(step.stepId) ?? []) needed.set(worldBindingId(binding), binding);
  }
  if (wholeChain) {
    for (const binding of spatial.bindings.values()) {
      if (binding.target.kind === 'doorway') needed.set(worldBindingId(binding), binding);
    }
  }
  function add(scene: TownSceneDescriptor, position: Vec3, stepId: string, fields: QuestSnapshot['context']['fields'],
    heldPropIds: readonly string[], bindings: readonly HouseBinding[], checkpoint?: number) {
    const actors = actorsFor(candidate, scene, position, stepId, fields, bindings);
    const snapshot: TownStageSnapshot = {
      version: TOWN_STAGE_CONTRACT_VERSION, sceneId: scene.id, buildingId: scene.buildingId, roomId: scene.id,
      timeBlock: fields['eveningLight'] === true ? 'evening' : 'morning', actors,
      items: houseStageItems(scene, fields, heldPropIds, bindings),
      doorways: scene.doorways.map(({ id }) => ({
        id, open: id === 'door_to_living' && fields['porchDoor'] === 'open', highlighted: false,
      })),
      camera: { mode: 'follow', actorId: 'player' }, reducedMotion: true,
    };
    const shuttersOpen = fields['porchShutters'] === 'open';
    const key = JSON.stringify([snapshot, shuttersOpen, bindings.map(worldBindingId)]);
    const existing = byVisual.get(key);
    if (existing) {
      if (checkpoint !== undefined) existing.checkpoints.push(checkpoint);
      return;
    }
    const entry = { id: `frame-${String(cases.length).padStart(3, '0')}`, snapshot, shuttersOpen, bindings,
      checkpoints: checkpoint === undefined ? [] : [checkpoint] };
    byVisual.set(key, entry);
    cases.push(entry);
    for (const binding of bindings) planned.add(worldBindingId(binding));
  }
  const arrivals: { index: number; state: QuestSnapshot }[] = [];
  for (const [index, checkpoint] of checkpoints.entries()) {
    const state = runtime.restore(checkpoint.state);
    const view = runtime.view(state);
    const scene = spatial.scenes.get(checkpoint.roomId);
    if (!scene || view.roomId !== checkpoint.roomId || !view.quests.some(({ questId, stepId, status }) =>
      questId === checkpoint.questId && stepId === checkpoint.stepId && status === 'active')) {
      fail(candidate.source, 'quest.visual.checkpoint', `Restored state does not match checkpoint ${String(index)}.`);
    }
    const bindings = (spatial.stepBindings.get(checkpoint.stepId) ?? []).filter(({ roomId }) => roomId === checkpoint.roomId);
    // Probe on objective frames, when a target is actionable. Dialogue frames
    // still get a render, including after an item has been picked up.
    const actionable = !view.playback || view.playback.canAdvance && view.playback.lineIndex === 0 &&
      view.playback.stepId === checkpoint.stepId && state.context.feedback?.kind === 'prompt';
    const targets = actionable ? bindings.filter((binding) => targetPresent(binding, checkpoint, state)) : [];
    const active = steps.find(({ stepId }) => stepId === checkpoint.stepId);
    if (actionable && active) {
      const primary = new Set(triggerTargets(active.trigger));
      const missing = bindings.find((binding) => primary.has(binding.entityId) && !targetPresent(binding, checkpoint, state));
      if (missing) fail(candidate.source, 'quest.visual.spawn', `Required ${worldBindingId(missing)} is absent at ${checkpoint.stepId}.`);
    }
    add(scene, checkpoint.position, checkpoint.stepId, state.context.fields, state.context.heldPropIds, targets, index);
    const action = checkpoint.event.type === 'qaDraws' ? checkpoint.event.event : checkpoint.event;
    if (action.type === 'useDoor') {
      const arrival = runtime.replay([checkpoint.event], state);
      if (arrival.context.roomId !== checkpoint.roomId) arrivals.push({ index, state: arrival });
    }
  }
  const shown = new Set(cases.map(({ snapshot }) => snapshot.sceneId));
  for (const { index, state } of arrivals) {
    const view = runtime.view(state);
    if (shown.has(view.roomId)) continue;
    const scene = spatial.scenes.get(view.roomId);
    if (!scene) return fail(candidate.source, 'quest.visual.room', `No scene for restored arrival in ${view.roomId}.`);
    const objective = view.quests.find(({ status }) => status === 'active');
    add(scene, view.spawn.position, objective?.stepId ?? '', state.context.fields, state.context.heldPropIds, [], index);
    shown.add(view.roomId);
  }
  for (const [key, binding] of needed) {
    if (planned.has(key)) continue;
    // All authored room portals are inspected at their real approach, including
    // doors not used by the witnesses and the Town map threshold outside the chain.
    if (binding.target.kind !== 'doorway') fail(candidate.source, 'quest.visual.coverage', `No actionable restored checkpoint includes ${key}.`);
    const scene = spatial.scenes.get(binding.roomId);
    if (!scene) return fail(candidate.source, 'quest.visual.room', `No scene for ${key}.`);
    add(scene, binding.approach, '', {}, [], [binding]);
  }
  return { cases, targets: [...needed.keys()].sort(), checkpointCount: checkpoints.length,
    expectedScenes: wholeChain ? [...spatial.scenes.keys()].sort() : [...new Set(cases.map(({ snapshot }) => snapshot.sceneId))].sort() };
}
