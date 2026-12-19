// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY, TOWN_ACTION_CONTRACT_VERSION, type TownActionEvent, type TownStageEvent,
} from '@coqui/contracts';
import * as THREE from 'three';
import { describe, expect, it, onTestFinished } from 'vitest';
import {
  buildFamilyHouseBathroomScene,
  buildFamilyHouseBedroomScene,
  buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene,
  buildFamilyHouseLivingScene,
  buildFamilyHousePatioScene,
  buildHomeKitchenScene,
  buildPlazaSquareScene,
  AVATAR_RADIUS,
  buildSceneFromDescriptor,
  createTownStageFactory,
  DisposableRegistry,
  HITBOX_LAYER,
  layoutPointToWorld,
  pickTargetAtScreenPos,
  type StageSceneDescriptor,
  type ThreeTownStage,
  TownCameraController,
  worldPointToLayout,
} from '../src/index.ts';
import type { ActorState } from '../src/stage-helpers.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

const front = buildFamilyHouseFrontScene();
const phone = { width: 390, height: 844, devicePixelRatio: 2 };

async function mountStage(scene: StageSceneDescriptor, reducedMotion = true, viewport = phone) {
  const mount = document.createElement('div');
  const player = {
    id: 'player',
    kind: 'player' as const,
    appearance: DEFAULT_APPEARANCE,
    position: worldPointToLayout(scene.floorSpace, scene.spawn),
    heading: 0,
    animation: 'idle' as const,
  };
  const initial = makeTestSnapshot({
    sceneId: scene.id, roomId: scene.id, actors: [player], items: [], doorways: [], reducedMotion,
  });
  const factory = createTownStageFactory({
    createRenderer: createMockRendererHandle().createRenderer,
    sceneResolver: () => scene,
  });
  const stage = await factory.create(mount, {
    initial, viewport, quality: MOBILE_TOWN_STAGE_QUALITY, assets: (id) => id,
  });
  onTestFinished(() => { stage.dispose(); });
  const events: TownStageEvent[] = [];
  stage.subscribe((event) => events.push(event));
  await flushMicrotasks();
  const { actors } = stage as unknown as { actors: Map<string, ActorState> };
  const actor = actors.get('player');
  const canvas = mount.querySelector('canvas');
  const nav = stage.getNavController();
  if (!actor || !canvas || !nav) throw new Error('Stage did not mount');
  const walk = (x: number, z: number, requestId = 'walk'): void => {
    stage.send({ type: 'walkTo', requestId, actorId: 'player', to: worldPointToLayout(scene.floorSpace, { x, z }) });
  };
  return { stage, initial, player, actor, canvas, nav, events, walk };
}

function liveScene(stage: ThreeTownStage) {
  return stage as unknown as {
    actors: Map<string, ActorState>;
    builtScene: ReturnType<typeof buildSceneFromDescriptor>;
    camera: THREE.PerspectiveCamera;
    guidedPos: THREE.Vector3 | null;
    beacon: { update(seconds: number): void; group: THREE.Group; diamond: THREE.Mesh; hitProxy: THREE.Mesh };
    dynamicItems: Map<string, unknown>;
  };
}

function pixel(point: THREE.Vector3, camera: THREE.Camera, width: number, height: number) {
  const ndc = point.project(camera);
  return { clientX: (1 + ndc.x) * width / 2, clientY: (1 - ndc.y) * height / 2 };
}

const porchPhone = { ...phone, width: 393, height: 852 };
const drinks = ['ta_fh_front_water', 'ta_fh_front_juice'];
const porchItems = [...drinks, 'ta_fh_front_drinking_glass', 'ta_fh_front_table', 'ta_fh_front_window'];

describe('Porch interactions', () => {
  it('opens only for an alcove visitor and switches picks between pane, visitor and leaves', async () => {
    const { stage, initial, player } = await mountStage(front, false, porchPhone);
    const { actors, builtScene, camera } = liveScene(stage);
    const windowTarget = { kind: 'item' as const, id: 'ta_fh_front_window' };
    const pane = builtScene.propsById.get('front_window')?.hitProxy;
    if (!pane || !builtScene.shutterProxies) throw new Error('Window hitboxes missing');
    const leaves = builtScene.shutterProxies;
    const visit = (z: number) => {
      stage.apply({
        ...initial, items: [{ id: windowTarget.id, state: 'normal', position: null }],
        actors: [player, { ...player, kind: 'npc', id: 'abuela', appearance: null,
          position: worldPointToLayout(front.floorSpace, { x: -2.11, z }) }],
      });
    };
    const pick = (mesh: THREE.Object3D) => {
      const p = pixel(mesh.getWorldPosition(new THREE.Vector3()), camera, 393, 852);
      return stage.pickTargetAtScreenPos(p.clientX, p.clientY);
    };
    visit(-1.1);
    expect(pane.userData['hitDisabled']).toBe(false);
    expect(leaves).toHaveLength(2);
    expect(leaves.every((leaf) => leaf.userData['hitDisabled'])).toBe(true);
    stage.send({ type: 'walkTo', actorId: 'abuela', requestId: 'interrupted', to: player.position });
    visit(-2.3);
    for (let t = 0; t <= 960; t += 32) stage.stepFrameForTest(t);
    const visitor = actors.get('abuela');
    if (!visitor) throw new Error('Missing visitor');
    expect(visitor.position).toEqual({ x: -2.11, y: 0.16, z: -2.3 });
    expect(visitor.yaw).toBe(0);
    expect(visitor.rig.currentAnimation).toBe('wave');
    expect(pane.userData['hitDisabled']).toBe(true);
    expect(pick(visitor.hitProxy)).toEqual({ kind: 'actor', id: 'abuela' });
    for (const leaf of leaves) expect(pick(leaf)).toEqual(windowTarget);
    stage.setShuttersOpen(false);
    visit(-2.3);
    expect(visitor.hitProxy.userData['hitDisabled']).toBe(true);
    expect(pick(pane)).toEqual(windowTarget);
    expect(leaves.every((leaf) => leaf.userData['hitDisabled'])).toBe(true);
    stage.setShuttersOpen(true);
    expect(visitor.hitProxy.userData['hitDisabled']).toBe(false);
    expect(visitor.waveUntil).toBeDefined();
    for (let t = 992; t <= 4800; t += 32) stage.stepFrameForTest(t);
    expect(visitor.rig.currentAnimation).toBe('idle');
  });

  it('reserves radius around plinths and the open door, leaving a clear central approach', async () => {
    const { nav } = await mountStage(front);
    for (const x of [-3.44, -0.92, 0.92, 3.44]) {
      expect(nav.isPointWalkable({ x, y: 0.16, z: 0.18 + AVATAR_RADIUS - 0.05 })).toBe(false);
    }
    expect(nav.isPointWalkable({ x: -0.3, y: 0.16, z: -1.04 })).toBe(false);
    const doorApproach = front.doorways.find((d) => d.id === 'door_to_living')?.walkTo;
    if (!doorApproach) throw new Error('Missing door_to_living.walkTo');
    expect(nav.hasClearSurfaceLine({ x: 0, y: 0, z: 1.4 }, doorApproach)).toBe(true);
  });

  it.each(['handOff', 'water', 'drink', 'normal', 'highlighted'])('restores a carried vessel after %s', async (action) => {
    const { stage, initial, player, actor } = await mountStage(front, true, porchPhone);
    const id = action === 'drink' ? 'ta_fh_front_juice' : 'ta_fh_front_water';
    const prop = { kind: 'item' as const, id };
    const partner = { kind: 'actor' as const, id: 'abuela' };
    const snapshot = {
      ...initial,
      actors: [player, { ...player, id: partner.id, kind: 'npc' as const, appearance: null }],
      items: porchItems.map((item) => ({ id: item, state: 'normal' as const, position: null })),
    };
    stage.apply(snapshot);
    const { actors, builtScene, beacon } = liveScene(stage);
    const bottle = builtScene.propsById.get(id);
    const actions: TownActionEvent[] = [];
    stage.subscribeActions((event) => actions.push(event));
    const base = {
      version: TOWN_ACTION_CONTRACT_VERSION, mode: 'oneShot' as const, roomId: front.id,
      actor: { kind: 'actor' as const, id: 'player' }, gear: [], partner: null,
    };
    const pick = (actionId: string) => {
      stage.startAction({
        ...base, action: 'pickUp', actionId, vessel: null, target: prop,
        contacts: [{ id: 'take', effect: 'grab', prop }],
      });
    };
    if (action === 'drink') {
      stage.startAction({
        ...base, action: 'handOff', actionId: 'offer', actor: partner, partner: base.actor,
        vessel: prop, target: base.actor, contacts: [{ id: 'transfer', effect: 'handOff', prop }],
      });
    } else {
      pick('pick');
    }
    expect(stage.getHeldPropOwner(id)).toEqual(base.actor);
    const carried = actor.rig.heldPropGroup;
    expect(carried).not.toBeNull();
    stage.apply({ ...snapshot, items: [{ id, position: null, state: 'hidden' }] });
    expect(stage.getHeldPropOwner(id)).toEqual(base.actor);
    expect(actor.rig.heldPropGroup).toBe(carried);
    expect(bottle?.group.visible).toBe(false);
    expect(bottle?.hitProxy.userData['hitDisabled']).toBe(true);
    if (action === 'normal' || action === 'highlighted') {
      stage.apply({ ...snapshot, items: [{ id, position: null, state: action }] });
      expect(beacon.group.visible).toBe(action === 'highlighted');
    } else {
      // The host makes action items available before starting the next request.
      stage.apply(snapshot);
      const give = action === 'handOff';
      stage.startAction({
        ...base, action, actionId: 'use', vessel: prop, partner: give ? partner : null,
        target: give ? partner : null,
        contacts: [{ id: 'use', effect: give ? 'handOff' : 'touch', prop }],
      });
      expect(actions.at(-1)).toMatchObject({ type: 'ended', outcome: 'finished' });
    }
    expect(stage.getHeldPropOwner(id)).toBeNull();
    expect(actor.rig.heldPropGroup).toBeNull();
    expect(actors.get('abuela')?.rig.heldPropGroup).toBeNull();
    expect(bottle?.group.visible).toBe(true);
    expect(bottle?.hitProxy.userData['hitDisabled']).toBe(false);
    const screen = stage.projectTargetToScreen(prop);
    if (!screen?.visible) throw new Error('Missing refill');
    expect(stage.pickTargetAtScreenPos(screen.x, screen.y)).toEqual(prop);
    stage.apply({ ...snapshot, items: [{ id, position: null, state: 'highlighted' }] });
    expect(beacon.group.visible).toBe(true);
    expect(beacon.hitProxy.userData['stageTarget']).toEqual(prop);
    pick('repeat');
    expect(stage.getHeldPropOwner(id)).toEqual(base.actor);
    expect(beacon.group.visible).toBe(false);
  });

  it.each([[393, 852], [1280, 800]])('picks the object and its diamond at %i × %i', async (width, height) => {
    const { stage, initial, canvas, events, player } = await mountStage(front, true, { ...phone, width, height });
    const { camera, beacon } = liveScene(stage);
    const abuela = {
      ...player, id: 'abuela', kind: 'npc' as const, appearance: null,
      position: worldPointToLayout(front.floorSpace, { x: -2.11, z: -2.4 }),
    };
    for (const id of [...drinks, 'ta_fh_front_window', 'door_to_living']) {
      const target = { kind: id === 'door_to_living' ? 'doorway' as const : 'item' as const, id };
      stage.apply({
        ...initial, actors: [player, abuela],
        items: porchItems.map((item) => ({ id: item, state: item === id ? 'highlighted' : 'normal', position: null })),
        doorways: [{ id: 'door_to_living', open: true, highlighted: target.kind === 'doorway' }],
      });
      const screen = stage.projectTargetToScreen(target);
      if (!screen?.visible) throw new Error(id);
      const diamond = pixel(beacon.diamond.getWorldPosition(new THREE.Vector3()), camera, width, height);
      expect(Math.abs(diamond.clientX - screen.x)).toBeLessThan(8);
      if (drinks.includes(id)) expect(diamond.clientY).toBeLessThan(screen.y - 10);
      for (const coords of [diamond, { clientX: screen.x, clientY: screen.y }]) {
        canvas.dispatchEvent(new MouseEvent('pointerdown', coords));
        window.dispatchEvent(new MouseEvent('pointerup', coords));
        expect(events.pop(), id).toMatchObject({ type: 'tap', target });
      }
      if (drinks.includes(id)) {
        for (const peer of [...drinks, 'ta_fh_front_drinking_glass', 'ta_fh_front_table']) {
          const other = { kind: 'item' as const, id: peer };
          const center = stage.projectTargetToScreen(other);
          if (!center?.visible) throw new Error(peer);
          expect(stage.pickTargetAtScreenPos(center.x, center.y)).toEqual(other);
        }
        for (const dx of [-8, 0, 8]) {
          expect(stage.pickTargetAtScreenPos(screen.x + dx, screen.y - 6), id).toEqual(target);
        }
      }
      if (target.kind === 'doorway') {
        for (const x of [-0.45, 0.45]) {
          const tap = pixel(new THREE.Vector3(x, 1.2, -2), camera, width, height);
          expect(stage.pickTargetAtScreenPos(tap.clientX, tap.clientY)).toEqual(target);
        }
      }
    }
  });

  it('follows an NPC during a walk and clears its guide without spawning a box', async () => {
    const { stage, initial, player } = await mountStage(front, false, porchPhone);
    const { actors, camera, beacon, dynamicItems } = liveScene(stage);
    const id = 'guide:actor:mama';
    const start = worldPointToLayout(front.floorSpace, { x: -1.5, z: 2.4 });
    stage.apply({
      ...initial, actors: [player, { ...player, id: 'mama', kind: 'npc', position: start, appearance: null }],
      items: [{ id, state: 'highlighted', position: player.position }],
    });
    expect(dynamicItems.has(id)).toBe(false);
    expect(liveScene(stage).guidedPos).not.toBe(actors.get('mama')?.rig.root.position);
    const before = beacon.diamond.position.x;
    stage.send({
      type: 'walkTo', actorId: 'mama', requestId: 'move',
      to: worldPointToLayout(front.floorSpace, { x: -0.25, z: 2.4 }),
    });
    for (let ms = 16; ms <= 420; ms += 32) stage.stepFrameForTest(ms);
    const position = actors.get('mama')?.rig.root.position;
    expect(liveScene(stage).guidedPos?.x).toBe(position?.x);
    expect(beacon.diamond.position.x).toBeGreaterThan(before);
    expect(beacon.diamond.position.x).toBe(position?.x);
    expect(beacon.diamond.position.y).toBeGreaterThan(1.5);
    const { clientX, clientY } = pixel(beacon.diamond.position.clone(), camera, 393, 852);
    expect(stage.pickTargetAtScreenPos(clientX, clientY)).toEqual({ kind: 'actor', id: 'mama' });
    stage.apply({ ...initial, items: [{ id, state: 'highlighted', position: player.position }] });
    expect(beacon.group.visible).toBe(false);
    expect(dynamicItems.has(id)).toBe(false);
  });

  it.each(['finish', 'cancel', 'walk', 'supersede'])('restores the highlighted drink on %s', async (end) => {
    const { stage, initial, walk, actor: player } = await mountStage(front, false, porchPhone);
    const { beacon, builtScene, camera } = liveScene(stage);
    const id = 'front_water';
    const vessel = { kind: 'item' as const, id };
    const snapshot = { ...initial, items: [{ id, position: null, state: 'highlighted' as const }] };
    stage.apply(snapshot);
    const actor = { kind: 'actor' as const, id: 'player' };
    const sip = (actionId: string) => {
      stage.startAction({
        version: TOWN_ACTION_CONTRACT_VERSION, actionId, mode: 'oneShot', roomId: front.id,
        action: 'drink', actor, vessel, gear: [], partner: null, target: null,
        contacts: [{ id: 'sip', effect: 'touch', prop: vessel }],
      });
    };
    sip('sip');
    stage.apply(snapshot);
    expect(stage.getHeldPropOwner(id)).toEqual(actor);
    expect(beacon.group.visible).toBe(false);
    expect(builtScene.propsById.get(id)?.group.visible).toBe(false);
    if (end === 'cancel') stage.cancelAction('sip');
    else if (end === 'walk') walk(-1, 2.4);
    else if (end === 'supersede') {
      const carried = player.rig.heldPropGroup;
      sip('second');
      expect(player.rig.heldPropGroup).toBe(carried);
      expect(beacon.group.visible).toBe(false);
      stage.cancelAction('second');
    } else {
      for (let ms = 16; ms <= 3200; ms += 32) stage.stepFrameForTest(ms);
    }
    expect(stage.getHeldPropOwner(id)).toBeNull();
    expect(beacon.group.visible).toBe(true);
    expect(beacon.hitProxy.userData['stageTarget']).toEqual(vessel);
    expect(builtScene.propsById.get(id)?.group.visible).toBe(true);
    expect(builtScene.propsById.get(id)?.hitProxy.userData['hitDisabled']).toBe(false);
    const diamond = pixel(beacon.diamond.getWorldPosition(new THREE.Vector3()), camera, 393, 852);
    expect(stage.pickTargetAtScreenPos(diamond.clientX, diamond.clientY)).toEqual(vessel);
  });

  it('frames the roof, curb and player, then walks to the edge from a foreground tap', async () => {
    const { stage, actor, events, nav } = await mountStage(front, false, porchPhone);
    const { camera } = liveScene(stage);
    const projectY = (y: number, z: number) => pixel(new THREE.Vector3(0, y, z), camera, 393, 852).clientY;
    expect(projectY(3.8, -1.82)).toBeGreaterThan(140);
    expect(projectY(0, 1.3) / 852).toBeGreaterThan(0.59);
    expect(projectY(0, 1.3) / 852).toBeLessThan(0.75);
    expect(projectY(0, front.spawn.z) / 852).toBeLessThan(0.72);
    const tap = stage.pickTargetAtScreenPos(80, 620);
    if (tap?.kind !== 'point') throw new Error('Expected street tap');
    expect(layoutPointToWorld(front.floorSpace, tap.point, 0).z).toBeCloseTo(2.65);
    stage.send({ type: 'walkTo', actorId: 'player', requestId: 'edge', to: tap.point });
    for (let ms = 16; ms <= 2500; ms += 32) stage.stepFrameForTest(ms);
    expect(events).toContainEqual({ type: 'completed', requestId: 'edge' });
    expect(nav.isPointWalkable(actor.position)).toBe(true);
    expect(actor.position.z).toBeCloseTo(2.65, 1);
    expect(actor.position.x).toBeLessThan(-1);
  });
});

describe('Floor taps and walk commands', () => {
  it('reports the raw street tap, then walks to the snapped destination and keeps it on host echo', async () => {
    const { stage, canvas, nav, events, actor, initial, player } = await mountStage(front, false);
    const street = { x: -3.3, y: 0, z: 2.55 };
    expect(nav.findPath(front.spawn, street).reachable).toBe(false);
    const projected = stage.projectTargetToScreen({
      kind: 'point', point: worldPointToLayout(front.floorSpace, street),
    });
    if (!projected?.visible) throw new Error('Street is outside the viewport');
    const coords = { clientX: projected.x, clientY: projected.y };
    canvas.dispatchEvent(new MouseEvent('pointerdown', coords));
    window.dispatchEvent(new MouseEvent('pointerup', coords));
    const tap = events.find((event) => event.type === 'tap');
    if (tap?.target.kind !== 'point') throw new Error('Expected a floor tap');
    expect(tap.target.point).toEqual(tap.point);
    const hit = layoutPointToWorld(front.floorSpace, tap.point);
    expect(hit.x).toBeCloseTo(street.x, 1);
    expect(hit.z).toBeCloseTo(street.z, 1);
    expect(nav.isPointWalkable(hit)).toBe(false);
    stage.send({ type: 'walkTo', requestId: 'street', actorId: 'player', to: tap.point });
    for (let ms = 16; ms <= 2500; ms += 32) stage.stepFrameForTest(ms);
    expect(events.filter((event) => 'requestId' in event)).toEqual([{ type: 'completed', requestId: 'street' }]);
    expect(actor.position.x).toBeCloseTo(front.walkBounds.minX + AVATAR_RADIUS, 1);
    expect(actor.position.z).toBeCloseTo(street.z, 1);
    expect(nav.isPointWalkable(actor.position)).toBe(true);
    const reached = actor.position;
    const echo = { ...initial, actors: [{ ...player, position: { ...tap.point } }] };
    stage.apply(echo);
    expect(actor.position).toEqual(reached);
    const facing = actor.yaw;
    stage.setActive(false);
    stage.setActive(true);
    stage.apply({ ...echo, timeBlock: 'afternoon' });
    expect(nav.isPointWalkable(actor.position)).toBe(true);
    expect(actor.position).toEqual(reached);
    expect(actor.yaw).toBeCloseTo(facing);
  });

  it('keeps a noninteractive planter tap at its footprint until the host asks to walk', async () => {
    const scene = {
      ...front,
      props: front.props.map((prop) => prop.id === 'decor_porch_plant'
        ? { ...prop, interactive: false, touchAreaId: null } : prop),
    };
    const { stage, canvas, nav, events, actor } = await mountStage(scene);
    const plant = scene.props.find((prop) => prop.id === 'decor_porch_plant');
    if (!plant) throw new Error('Missing porch plant');
    const position = worldPointToLayout(scene.floorSpace, plant.position);
    const screen = stage.projectTargetToScreen({ kind: 'point', point: position });
    if (!screen?.visible) throw new Error('Plant is outside the viewport');
    stage.subscribe((event) => {
      if (event.type === 'tap' && event.target.kind === 'point') {
        stage.send({ type: 'walkTo', requestId: 'tap', actorId: 'player', to: event.point });
      }
    });
    const coords = { clientX: screen.x, clientY: screen.y };
    canvas.dispatchEvent(new MouseEvent('pointerdown', coords));
    window.dispatchEvent(new MouseEvent('pointerup', coords));
    const tap = events.find((event) => event.type === 'tap');
    if (tap?.target.kind !== 'point') throw new Error('Expected a floor tap');
    const hit = layoutPointToWorld(scene.floorSpace, tap.point);
    expect(hit.x).toBeCloseTo(plant.position.x, 1);
    expect(hit.z).toBeCloseTo(plant.position.z, 1);
    expect(events).toContainEqual({ type: 'completed', requestId: 'tap' });
    expect(nav.isPointWalkable(actor.position)).toBe(true);
    stage.send({ type: 'walkTo', requestId: 'direct', actorId: 'player', to: tap.point });
    expect(events).toContainEqual({ type: 'rejected', requestId: 'direct', reason: 'unreachable' });
  });

  it('snaps a new host destination on resume and preserves its elevation', async () => {
    const { stage, initial, player, actor, nav } = await mountStage(front);
    const position = worldPointToLayout(front.floorSpace, { x: -1.8, z: -0.1 });
    stage.setActive(false);
    stage.setActive(true);
    stage.apply({ ...initial, actors: [{ ...player, position }] });
    expect(nav.isPointWalkable(actor.position)).toBe(true);
    expect(actor.position.z).toBeCloseTo(-0.36);
    expect(actor.position.y).toBeCloseTo(0.16);
  });

  it('snaps direct requests at the street margin and on both sides of the balustrade', async () => {
    const { nav, actor, events, walk } = await mountStage(front);
    walk(3.45, 2.6, 'margin');
    expect(actor.position.x).toBeCloseTo(front.walkBounds.maxX - AVATAR_RADIUS);
    walk(-1.8, 0.25, 'street');
    expect(actor.position.z).toBeCloseTo(0.52);
    walk(-1.8, -0.1, 'porch');
    expect(actor.position.z).toBeCloseTo(-0.36);
    expect(actor.position.y).toBeCloseTo(0.16);
    expect(nav.isPointWalkable(actor.position)).toBe(true);
    expect(events.filter((event) => 'requestId' in event)).toEqual([
      { type: 'completed', requestId: 'margin' },
      { type: 'completed', requestId: 'street' },
      { type: 'completed', requestId: 'porch' },
    ]);
  });

  it('rejects distant goals and never substitutes a reachable island for a blocked destination', async () => {
    const scene = makeTestSceneDescriptor('split', {
      spawn: { x: -1, y: 0, z: 0 },
      obstacles: [{ id: 'wall', minX: -0.1, maxX: 0.1, minZ: -3, maxZ: 3 }],
      navPortals: [{
        doorId: 'gate', fromRoomId: 'west', toRoomId: 'east', locked: true,
        start: { x: -0.55, y: 0, z: 0 }, end: { x: 0.55, y: 0, z: 0 }, traversal: 'bidirectional',
      }],
    });
    const { stage, actor, events, walk } = await mountStage(scene);
    walk(-100, 0, 'distant');
    walk(0.5, 0, 'locked');
    walk(0.29, 0, 'edge');
    expect(actor.position.x).toBeCloseTo(-1);
    expect(events.filter((event) => 'requestId' in event)).toEqual(
      ['distant', 'locked', 'edge'].map((requestId) => ({ type: 'rejected', reason: 'unreachable', requestId })),
    );
    stage.setDoorLocked('gate', false);
    walk(0.29, 0, 'unlocked');
    expect(events.at(-1)).toEqual({ type: 'completed', requestId: 'unlocked' });
    expect(actor.position.x).toBeCloseTo(0.36);
  });

  it('preserves a completed walk and turn on HUD updates and reconciles each changed field separately', async () => {
    const { stage, actor, initial, player, walk } = await mountStage(front);
    walk(1, 2.4);
    stage.send({ type: 'turnTo', requestId: 'turn', actorId: 'player', target: { kind: 'doorway', id: 'door_to_living' } });
    const yaw = actor.yaw;
    expect(yaw).toBeCloseTo(Math.atan2(-1, -4.4));
    stage.apply({ ...initial, timeBlock: 'afternoon' });
    expect(actor.rig.root.position.x).toBeCloseTo(1);
    expect(actor.rig.root.position.z).toBeCloseTo(2.4);
    expect(actor.rig.root.rotation.y).toBeCloseTo(yaw);
    const position = worldPointToLayout(front.floorSpace, { x: 0.5, z: -0.8 });
    stage.apply({ ...initial, actors: [{ ...player, position }] });
    expect(actor.position.x).toBeCloseTo(0.5);
    expect(actor.position.y).toBeCloseTo(0.16);
    expect(actor.yaw).toBeCloseTo(yaw);
    walk(0, 1.2);
    stage.apply({ ...initial, actors: [{ ...player, position, heading: 0.5 }] });
    expect(actor.position.z).toBeCloseTo(1.2);
    expect(actor.yaw).toBeCloseTo(Math.PI / 2 + 0.5);
  });

  it('keeps a door walk on redraw but restores spawn and facing on same-room re-entry', async () => {
    const room = buildPlazaSquareScene();
    const exit = room.doorways.find((door) => door.id === 'exit_to_town_map');
    if (!exit) throw new Error('Missing town map exit');
    const { stage, actor, initial, events, walk } = await mountStage(room);
    const spawn = { ...actor.position };
    const heading = actor.yaw;
    const switches = stage.getStats().roomSwitches;
    const readyCount = () => events.filter((event) => event.type === 'ready').length;
    const ready = readyCount();

    walk(exit.walkTo.x, exit.walkTo.z);
    expect(events).toContainEqual({ type: 'completed', requestId: 'walk' });
    const facing = actor.yaw;
    expect(facing).not.toBeCloseTo(heading);
    stage.apply(initial);
    expect(actor.position.x).toBeCloseTo(exit.walkTo.x);
    expect(actor.position.z).toBeCloseTo(exit.walkTo.z);
    expect(actor.yaw).toBeCloseTo(facing);

    stage.setActive(false);
    stage.setActive(true);
    stage.apply(initial);
    await flushMicrotasks();
    expect(actor.position).toEqual(spawn);
    expect(actor.yaw).toBeCloseTo(heading);
    expect(stage.getStats().roomSwitches).toBe(switches);
    expect(readyCount()).toBe(ready);

    walk(exit.walkTo.x, exit.walkTo.z, 'again');
    stage.setActive(true);
    stage.apply(initial);
    expect(actor.position.z).toBeCloseTo(exit.walkTo.z);
    expect(actor.yaw).toBeCloseTo(facing);
  });

  it('applies a host move and turn received during a walk on the next idle snapshot', async () => {
    const { stage, initial, player, actor, events, walk } = await mountStage(front, false);
    walk(1, 2.4);
    stage.stepFrameForTest(16);
    const position = worldPointToLayout(front.floorSpace, { x: -0.5, z: -0.8 });
    const updated = { ...initial, actors: [{ ...player, position, heading: 0.5 }] };
    stage.apply(updated);
    expect(actor.activeWalkRequestId).toBe('walk');
    expect(actor.position.z).toBeGreaterThan(2);
    for (let ms = 48; ms <= 1500; ms += 32) stage.stepFrameForTest(ms);
    expect(events).toContainEqual({ type: 'completed', requestId: 'walk' });
    expect(actor.position.x).toBeCloseTo(1, 1);
    stage.apply({ ...updated, timeBlock: 'afternoon' });
    expect(actor.rig.root.position.x).toBeCloseTo(-0.5);
    expect(actor.rig.root.position.y).toBeCloseTo(0.16);
    expect(actor.rig.root.position.z).toBeCloseTo(-0.8);
    expect(actor.rig.root.rotation.y).toBeCloseTo(Math.PI / 2 + 0.5);
  });

  it.each([
    ['back edge', -3.14, 0.16, 8.2],
    ['upper ramp', 0.2, 0.152, 8.2],
    ['mid ramp', 0.38, 0.08, 8.2],
    ['ramp from the north', 0.38, 0.08, -8.2],
    ['lower ramp', 0.56, 0.008, 8.2],
    ['street', 0.6, 0, 8.2],
  ] as const)('round-trips a floor tap on the family house %s', (_, z, y, cameraZ) => {
    const registry = new DisposableRegistry();
    onTestFinished(() => { registry.disposeAll(); });
    const built = buildSceneFromDescriptor(front, () => null, registry);
    const getFloorY = (x: number, z: number): number => built.getFloorY(x, z);
    const camera = new THREE.PerspectiveCamera(45, 4 / 3, 0.1, 120);
    camera.position.set(2, 6.2, cameraZ);
    camera.lookAt(0, 0.7, -0.4);
    camera.updateMatrixWorld();
    const point = new THREE.Vector3(0.4, y, z);
    expect(getFloorY(point.x, z)).toBeCloseTo(y, 6);
    const ndc = point.clone().project(camera);
    const pick = pickTargetAtScreenPos(
      (1 + ndc.x) * 400, (1 - ndc.y) * 300, 800, 600, camera, new THREE.Scene(), getFloorY, front.floorSpace,
      undefined, front.elevationZones,
    );
    expect(pick?.worldPoint.x).toBeCloseTo(point.x, 4);
    expect(pick?.worldPoint.y).toBeCloseTo(y, 4);
    expect(pick?.worldPoint.z).toBeCloseTo(z, 4);
  });

  it('round-trips oblique street and porch rays and discards reprojections off the ledge', () => {
    const camera = new THREE.PerspectiveCamera(45, 4 / 3, 0.1, 120);
    camera.position.set(2, 6.2, 8.2);
    camera.lookAt(0, 0.7, -0.4);
    camera.updateMatrixWorld();
    const floor = (x: number, z: number): number => Math.abs(x) < 3.6 && z <= 0.18 ? 0.16 : 0;
    for (const point of [
      new THREE.Vector3(1, 0, 2.5),
      new THREE.Vector3(-1, 0.16, -1),
      new THREE.Vector3(0, 0, 0.15),
    ]) {
      const ndc = point.clone().project(camera);
      const pick = pickTargetAtScreenPos(
        (1 + ndc.x) * 400, (1 - ndc.y) * 300, 800, 600, camera, new THREE.Scene(), floor, front.floorSpace,
      );
      expect(pick?.worldPoint.x).toBeCloseTo(point.x, 6);
      expect(pick?.worldPoint.y).toBeCloseTo(point.y, 6);
      expect(pick?.worldPoint.z).toBeCloseTo(point.z, 6);
    }
  });
});

describe('Camera framing', () => {
  it('aims above the porch without lowering the eye over the props', async () => {
    const { stage } = await mountStage(front);
    const { position, target } = stage.getCameraState();
    const { position: eye, target: aim } = front.camera;
    const boost = Math.min(1.65, 0.88 * phone.height / phone.width);
    // A phone keeps 0.86 of the scene camera's rise, so the window alcove shows under the eaves.
    expect(position.y - target.y).toBeCloseTo((eye.y - aim.y) * 0.86 * boost * 1.12);
    expect(target.y).toBeGreaterThan(aim.y);
  });

  it.each(['follow', 'focus'] as const)('keeps the fridge clear of the player in portrait %s', (mode) => {
    const scene = buildHomeKitchenScene();
    const fridge = scene.props.find((prop) => prop.id === 'ta_kitchen_fridge');
    if (!fridge) throw new Error('Missing kitchen fridge');
    const playerPos = { x: -0.6, y: 0, z: -1.35 };
    const camera = new THREE.PerspectiveCamera(scene.camera.fov, phone.width / phone.height, 0.1, 120);
    const controller = new TownCameraController();
    controller.resetForScene(scene.camera);
    const focusTargetPos = mode === 'focus' ? fridge.faceTarget
      : { ...fridge.faceTarget, y: fridge.hitBox.maxY + 0.35 };
    controller.snap(camera, {
      mode, playerPos, focusTargetPos, sceneCamera: scene.camera,
      walkBounds: scene.walkBounds, reducedMotion: true,
    });
    const { minX, maxX, minY, maxY, minZ, maxZ } = fridge.hitBox;
    const bounds = new THREE.Box3(new THREE.Vector3(minX, minY, minZ), new THREE.Vector3(maxX, maxY, maxZ));
    const projection = camera.projectionMatrix.clone().multiply(camera.matrixWorldInverse);
    const fridgeScreen = bounds.applyMatrix4(projection);
    const playerScreen = new THREE.Box3().setFromCenterAndSize(
      new THREE.Vector3(playerPos.x, 0.75, playerPos.z), new THREE.Vector3(0.42, 1.5, 0.38),
    ).applyMatrix4(projection);
    expect(playerScreen.min.x).toBeGreaterThan(fridgeScreen.max.x);
    expect(playerScreen.min.y).toBeGreaterThan(-0.3);
  });

  it('restores the selected corner when the user pins the current guided view', async () => {
    const scene = buildHomeKitchenScene();
    const { stage, initial, player } = await mountStage(scene);
    const position = worldPointToLayout(scene.floorSpace, { x: -0.6, z: -1.35 });
    stage.apply({
      ...initial, actors: [{ ...player, position }],
      items: [{ id: 'ta_kitchen_fridge', state: 'highlighted', position: null }],
    });
    const yaw = (): number => {
      const { position: eye, target } = stage.getCameraState();
      return Math.atan2(eye.x - target.x, eye.z - target.z);
    };
    expect(yaw()).toBeLessThan(Math.PI / 4);
    stage.setCorner('se');
    expect(yaw()).toBeCloseTo(Math.PI / 4);
  });

  it('follows item and doorway guidance and clears the caption dock at the street spawn', async () => {
    const { stage, initial } = await mountStage(front);
    const before = stage.getCameraState().target;
    const player = stage.projectTargetToScreen({ kind: 'actor', id: 'player' });
    expect(player?.visible).toBe(true);
    expect(player?.y).toBeLessThan(phone.height * 0.67);
    stage.apply({ ...initial, items: [{ id: 'ta_fh_front_window', state: 'highlighted', position: null }] });
    expect(stage.getCameraState().target.x).toBeLessThan(before.x - 0.5);
    stage.apply({ ...initial, doorways: [{ id: 'door_to_living', open: false, highlighted: true }] });
    expect(stage.getCameraState().target.x).toBeCloseTo(before.x);
    expect(stage.getCameraState().target.z).toBeLessThan(before.z);
    const door = stage.projectTargetToScreen({ kind: 'doorway', id: 'door_to_living' });
    expect(door?.visible).toBe(true);
    expect(door?.y).toBeLessThan(phone.height * 0.5);
    expect(stage.projectTargetToScreen({ kind: 'actor', id: 'player' })?.y).toBeLessThan(phone.height * 0.67);
    stage.apply(initial);
    expect(stage.getCameraState().target).toEqual(before);
  });

  describe.each([
    front, buildFamilyHouseLivingScene(), buildFamilyHouseKitchenScene(),
    buildFamilyHouseBathroomScene(), buildFamilyHouseBedroomScene(), buildFamilyHousePatioScene(),
  ])('$id doorway guides', (room) => {
    it.each([
      [393, 852], [360, 800], [393, 992], [390, 844], [1280, 800],
    ] as const)('shows and picks each guide and its own door at %i × %i', async (width, height) => {
      const { stage, initial, canvas, events } = await mountStage(room, true, { ...phone, width, height });
      const { scene, camera, beacon } = stage as unknown as {
        scene: THREE.Scene;
        camera: THREE.PerspectiveCamera;
        beacon: { group: THREE.Group; diamond: THREE.Mesh; hitProxy: THREE.Mesh };
      };
      expect(room.doorways.length).toBeGreaterThan(0);
      for (const { id } of room.doorways) {
        const target = { kind: 'doorway' as const, id };
        stage.apply({ ...initial, doorways: [{ id, open: false, highlighted: true }] });
        expect(beacon.group.visible, id).toBe(true);
        const center = beacon.diamond.getWorldPosition(new THREE.Vector3()).project(camera);
        expect.soft(Math.max(Math.abs(center.x), Math.abs(center.y), Math.abs(center.z)), id).toBeLessThan(1);

        // Check the rendered meshes independently of the invisible picking layer.
        const meshes: THREE.Object3D[] = [];
        scene.traverseVisible((object) => {
          if (object instanceof THREE.Mesh && object.layers.test(camera.layers)) meshes.push(object);
        });
        const ray = new THREE.Raycaster();
        ray.setFromCamera(new THREE.Vector2(center.x, center.y), camera);
        const firstHit = ray.intersectObjects(meshes, false)[0]?.object;
        expect.soft(firstHit === beacon.diamond, `${id} guide is occluded`).toBe(true);
        const coords = { clientX: (1 + center.x) * width / 2, clientY: (1 - center.y) * height / 2 };
        canvas.dispatchEvent(new MouseEvent('pointerdown', coords));
        window.dispatchEvent(new MouseEvent('pointerup', coords));
        expect.soft(events.at(-1), `${id} diamond`).toMatchObject({ type: 'tap', target });

        // The guide must not steal taps from adjacent doors or the player.
        for (const other of room.doorways) {
          const doorway = { kind: 'doorway' as const, id: other.id };
          const screen = stage.projectTargetToScreen(doorway);
          if (!screen?.visible) {
            expect.soft(other.id, 'Highlighted hitbox is outside the viewport').not.toBe(id);
            continue;
          }
          expect.soft(stage.pickTargetAtScreenPos(screen.x, screen.y), `${id} → ${other.id} hitbox`).toEqual(doorway);
        }
        const player = { kind: 'actor' as const, id: 'player' };
        const screen = stage.projectTargetToScreen(player);
        if (!screen?.visible) throw new Error('Player is outside the viewport');
        expect.soft(stage.pickTargetAtScreenPos(screen.x, screen.y), `${id} player`).toEqual(player);
        stage.apply(initial);
        expect(beacon.group.visible).toBe(false);
        expect(beacon.hitProxy.userData['hitDisabled']).toBe(true);
        expect(beacon.hitProxy.userData['stageTarget']).toBeUndefined();
      }
    });
  });

  it('switches the pickable guide to the item when an item takes priority over a door', async () => {
    const { stage, initial } = await mountStage(front);
    const { beacon } = stage as unknown as { beacon: { group: THREE.Group; diamond: THREE.Mesh; hitProxy: THREE.Mesh } };
    const doorways = [{ id: 'door_to_living', open: false, highlighted: true }];
    stage.apply({ ...initial, doorways });
    expect(beacon.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
    stage.apply({ ...initial, doorways, items: [{ id: 'ta_fh_front_window', state: 'highlighted', position: null }] });
    expect(beacon.group.visible).toBe(true);
    expect(beacon.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);
    expect(beacon.hitProxy.userData['stageTarget']).toEqual({ kind: 'item', id: 'ta_fh_front_window' });
    expect(beacon.hitProxy.userData['hitDisabled']).toBe(false);
    expect(beacon.diamond.userData['hitDisabled']).toBe(true);
  });

  it.each([front, makeTestSceneDescriptor()])('bounds guided zoom in $id independently of orbit', (scene) => {
    const controller = new TownCameraController();
    const playerPos = { x: -2.45, y: 0, z: 2.3 };
    const target = { x: 3.1, y: 0.16, z: -2.0 };
    for (const { width, height } of [phone, DEFAULT_VIEWPORT]) {
      const camera = new THREE.PerspectiveCamera(38, width / height, 0.1, 120);
      const inputs = {
        mode: 'follow' as const, playerPos, sceneCamera: scene.camera, frontPorch: scene === front,
        walkBounds: scene.walkBounds, reducedMotion: true,
      };
      controller.resetForScene(scene.camera);
      const distance = () => camera.position.distanceTo(new THREE.Vector3().copy(controller.getState().target));
      controller.snap(camera, { ...inputs, focusTargetPos: null });
      const baseline = distance();
      controller.snap(camera, { ...inputs, focusTargetPos: target });
      const guided = distance();
      expect(guided).toBeGreaterThanOrEqual(baseline - 1e-6);
      expect(guided).toBeLessThanOrEqual(baseline * (width < height ? 1.48 : 1.42) + 1e-6);
      for (const dx of [500, -500]) {
        controller.applyOrbitDrag(dx, 0);
        controller.snap(camera, { ...inputs, focusTargetPos: target });
        expect(distance()).toBeCloseTo(guided, 6);
        expect(Math.abs(controller.getState().orbitYawOffset)).toBeCloseTo(0.65);
      }
    }
  });

  it('honors an explicit orbit opt-out and eases to the same framing at different frame rates', () => {
    const controller = new TownCameraController({ freeOrbitEnabled: false });
    expect(controller.applyOrbitDrag(100, 100)).toBe(false);
    controller.setFreeOrbitEnabled(true);
    const camera = new THREE.PerspectiveCamera(45, phone.width / phone.height, 0.1, 120);
    const inputs = {
      mode: 'follow' as const, playerPos: front.spawn, focusTargetPos: null,
      sceneCamera: front.camera, walkBounds: front.walkBounds, reducedMotion: false,
    };
    const positions = [30, 120].map((fps) => {
      controller.resetForScene(front.camera);
      controller.snap(camera, inputs);
      const start = camera.position.clone();
      controller.applyOrbitDrag(-80, 60);
      for (let i = 0; i < fps / 5; i += 1) controller.update(camera, 1 / fps, inputs);
      const mid = camera.position.clone();
      controller.snap(camera, inputs);
      expect(mid.x).toBeGreaterThan(start.x);
      expect(mid.x).toBeLessThan(camera.position.x);
      return mid.x;
    });
    expect(positions[0]).toBeCloseTo(positions[1] ?? 0, 6);
  });
});

describe('Family House snapshot and portrait regressions (#1869)', () => {
  const actor = { kind: 'actor' as const, id: 'player' };
  const base = {
    version: TOWN_ACTION_CONTRACT_VERSION, mode: 'oneShot' as const, actor, gear: [], partner: null,
  };

  it('moves the glass from its chair to its own place on the table in a single action', async () => {
    const { stage, initial } = await mountStage(front, true, porchPhone);
    const prop = { kind: 'item' as const, id: 'ta_fh_front_drinking_glass' };
    const chair = front.interactionAnchors?.['porch_chair_empty_glass_on_chair']?.contact;
    const glass = liveScene(stage).builtScene.propsById.get(prop.id);
    if (!chair || !glass) throw new Error('Missing chair or glass');
    stage.apply({ ...initial, items: [
      { id: prop.id, state: 'normal', position: worldPointToLayout(front.floorSpace, chair) },
    ] });
    expect(glass.group.position.y + glass.spec.position.y).toBeCloseTo(chair.y);
    stage.startAction({
      ...base, roomId: front.id, action: 'place', actionId: 'move', vessel: null,
      target: { kind: 'spot', id: 'porch_side_table' },
      contacts: [{ id: 'take', effect: 'grab', prop }, { id: 'set', effect: 'release', prop }],
    });
    expect(glass.group.position.toArray()).toEqual([0, 0, 0]);
    expect(glass.group.visible).toBe(true);
    expect(stage.getHeldPropOwner(prop.id)).toBeNull();
  });

  it('keeps one glass through a movement echo, transfer, placement and repeat pickup', async () => {
    const { stage, initial, player, nav } = await mountStage(front, true, porchPhone);
    const { actors, builtScene } = liveScene(stage);
    const prop = { kind: 'item' as const, id: 'ta_fh_front_drinking_glass' };
    const table = { kind: 'item' as const, id: 'ta_fh_front_table' };
    const partner = { kind: 'actor' as const, id: 'papa' };
    const snapshot = {
      ...initial, actors: [player, { ...player, kind: 'npc' as const, id: partner.id, appearance: null }],
      items: [prop, table].map(({ id }) => ({ id, state: 'normal' as const, position: null })),
    };
    stage.apply(snapshot);
    const glass = builtScene.propsById.get('front_drinking_glass');
    const giver = actors.get(actor.id);
    const receiver = actors.get(partner.id);
    if (!glass || !giver || !receiver) throw new Error('Missing glass or handoff actor');
    const pick = (actionId: string) => {
      stage.startAction({
        ...base, roomId: front.id, action: 'pickUp', actionId, target: prop, vessel: null,
        contacts: [{ id: 'take', effect: 'grab', prop }],
      });
    };
    pick('first');
    expect(nav.isPointWalkable(giver.position)).toBe(true);
    expect(giver.rig.root.position.distanceTo(receiver.rig.root.position)).toBeGreaterThan(2 * AVATAR_RADIUS);
    const carried = giver.rig.heldPropGroup;
    expect(carried).not.toBeNull();
    stage.apply(snapshot);
    expect(giver.rig.heldPropGroup).toBe(carried);
    stage.apply({ ...snapshot, items: [{ id: prop.id, state: 'hidden', position: null }, ...snapshot.items.slice(1)] });
    expect(giver.rig.heldPropGroup).toBe(carried);
    expect(glass.group.visible).toBe(false);
    stage.apply(snapshot);
    pick('again');
    stage.startAction({
      ...base, roomId: front.id, action: 'handOff', actionId: 'give', partner, target: partner, vessel: prop,
      contacts: [{ id: 'give', effect: 'handOff', prop }],
    });
    expect(stage.getHeldPropOwner(prop.id)).toEqual(partner);
    expect(giver.rig.heldPropGroup).toBeNull();
    expect(receiver.rig.heldPropGroup).not.toBeNull();
    expect(glass.group.visible).toBe(false);
    stage.startAction({
      ...base, actor: partner, roomId: front.id, action: 'place', actionId: 'set-down', target: table, vessel: prop,
      contacts: [{ id: 'set-down', effect: 'release', prop }],
    });
    expect(receiver.rig.heldPropGroup).toBeNull();
    expect(stage.getHeldPropOwner(prop.id)).toBeNull();
    expect(glass.group.position.toArray()).toEqual([0, 0, 0]);
    expect(glass.group.visible).toBe(true);
    expect(glass.hitProxy.userData['hitDisabled']).toBe(false);
    pick('repeat');
    expect(stage.getHeldPropOwner(prop.id)).toEqual(actor);
    expect(glass.group.visible).toBe(false);
  });

  it.each(['eatGuineo', 'handOff'])('returns the kitchen banana after %s and accepts the next pickup', async (action) => {
    const room = buildFamilyHouseKitchenScene();
    const { stage, initial, player } = await mountStage(room, false, porchPhone);
    const { builtScene, actors, beacon, camera } = liveScene(stage);
    const banana = builtScene.propsById.get('kitchen_banana');
    const prop = { kind: 'item' as const, id: 'ta_fh_kitchen_banana' };
    const papa = { kind: 'actor' as const, id: 'papa' };
    const snapshot = {
      ...initial, actors: [player, { ...player, id: papa.id, kind: 'npc' as const, appearance: null }],
      items: [{ id: prop.id, state: 'highlighted' as const, position: null }],
    };
    let ms = 0;
    function advance() {
      for (let i = 0; i < 48; i++) stage.stepFrameForTest(ms += 32);
    }
    function pickup(actionId: string) {
      stage.startAction({
        ...base, roomId: room.id, action: 'pickUp', actionId, vessel: null, target: prop,
        contacts: [{ id: 'take', effect: 'grab', prop }],
      });
      advance();
      expect(stage.getHeldPropOwner('kitchen_banana')).toEqual(actor);
      expect(banana?.group.visible).toBe(false);
      expect(beacon.group.visible).toBe(false);
    }
    stage.apply(snapshot);
    pickup('first');
    const give = action === 'handOff';
    stage.startAction({
      ...base, roomId: room.id, action, actionId: 'use', vessel: prop,
      partner: give ? papa : null, target: give ? papa : null,
      contacts: [{ id: 'use', effect: give ? 'handOff' : 'touch', prop }],
    });
    stage.apply({ ...snapshot, items: [{ id: 'kitchen_guineo', position: null, state: 'highlighted' }] });
    expect(stage.getHeldPropOwner(prop.id)).toEqual(actor);
    expect(banana?.group.visible).toBe(false);
    advance();
    expect(stage.getHeldPropOwner(prop.id)).toBeNull();
    expect(actors.get(actor.id)?.rig.heldPropGroup).toBeNull();
    expect(actors.get(papa.id)?.rig.heldPropGroup).toBeNull();
    expect(banana?.group.visible).toBe(true);
    expect(banana?.group.position.toArray()).toEqual([0, 0, 0]);
    expect(banana?.hitProxy.userData['hitDisabled']).toBe(false);
    expect(beacon.group.visible).toBe(true);
    stage.apply(snapshot);
    advance();
    const diamond = pixel(beacon.diamond.getWorldPosition(new THREE.Vector3()), camera, 393, 852);
    expect(stage.pickTargetAtScreenPos(diamond.clientX, diamond.clientY)).toEqual(prop);
    const screen = stage.projectTargetToScreen(prop);
    if (!screen?.visible) throw new Error('Missing kitchen banana');
    expect(stage.pickTargetAtScreenPos(screen.x, screen.y)).toEqual(prop);
    pickup('second');
  });

  it.each(['normal', 'highlighted'] as const)('releases an idle non-consumable on a %s host echo', async (state) => {
    const { stage, initial } = await mountStage(front, true, porchPhone);
    const prop = { kind: 'item' as const, id: 'ta_fh_front_drinking_glass' };
    stage.apply({ ...initial, items: [{ id: prop.id, position: null, state: 'normal' }] });
    stage.startAction({
      ...base, roomId: front.id, action: 'pickUp', actionId: 'carry', target: prop, vessel: null,
      contacts: [{ id: 'grab', effect: 'grab', prop }],
    });
    expect(stage.getHeldPropOwner(prop.id)).toEqual(actor);
    stage.apply({ ...initial, items: [{ id: 'front_drinking_glass', position: null, state }] });
    expect(stage.getHeldPropOwner(prop.id)).toBeNull();
    expect(liveScene(stage).beacon.group.visible).toBe(state === 'highlighted');
  });

  it.each(['water', 'juice'])('hides only the correct bistro vessel for porch_%s_glass_full', async (liquid) => {
    const { stage, initial } = await mountStage(front, true, porchPhone);
    const prop = { kind: 'item' as const, id: `porch_${liquid}_glass_full` };
    const other = liquid === 'water' ? 'juice' : 'water';
    const { builtScene } = liveScene(stage);
    stage.apply({ ...initial, items: [prop.id, `ta_fh_front_${other}`].map((id) => ({
      id, position: null, state: 'normal' as const,
    })) });
    stage.startAction({
      ...base, roomId: front.id, action: 'pickUp', actionId: 'carry', target: prop, vessel: null,
      contacts: [{ id: 'grab', effect: 'grab', prop }],
    });
    stage.apply({ ...initial, items: [
      { id: `ta_fh_front_${liquid}`, position: null, state: 'hidden' },
      { id: `ta_fh_front_${other}`, position: null, state: 'normal' },
    ] });
    expect(stage.getHeldPropOwner(prop.id)).toEqual(actor);
    for (const drink of ['water', 'juice']) {
      const entry = builtScene.propsById.get(`front_${drink}`);
      expect(entry?.group.visible).toBe(drink !== liquid);
      expect(entry?.hitProxy.userData['hitDisabled']).toBe(drink === liquid);
    }
  });

  it.each([
    buildFamilyHouseLivingScene(), buildFamilyHouseKitchenScene(), buildFamilyHouseBedroomScene(),
    buildFamilyHouseBathroomScene(), buildFamilyHousePatioScene(),
  ])('fills the portrait width in $id and keeps the player above captions', async (room) => {
    const { stage, initial } = await mountStage(room, true, porchPhone);
    const { camera } = liveScene(stage);
    const { halfW, halfD, wallHeight } = room.shell;
    const side = room.doorways[0];
    if (!side) throw new Error('Expected doorway');
    const corners = [-halfW, halfW].flatMap((x) => [-halfD, halfD].flatMap((z) =>
      [0, wallHeight].map((y) => pixel(new THREE.Vector3(x, y, z), camera, 393, 852))));
    const xs = corners.map((p) => p.clientX);
    const ys = corners.map((p) => p.clientY);
    expect(Math.min(...xs)).toBeLessThan(0);
    expect(Math.max(...xs)).toBeGreaterThan(393);
    expect(Math.max(...ys) - Math.min(...ys)).toBeGreaterThan(0.48 * porchPhone.height);
    const feet = pixel(new THREE.Vector3().copy(room.spawn), camera, 393, 852);
    const head = pixel(new THREE.Vector3().copy(room.spawn).setY(room.spawn.y + 1.4), camera, 393, 852);
    expect(feet.clientY).toBeLessThan(0.71 * 852);
    expect(feet.clientY - head.clientY).toBeGreaterThan(65);
    const before = stage.getCameraState().target;
    stage.apply({ ...initial, doorways: [{ id: side.id, highlighted: true, open: false }] });
    expect(stage.getCameraState().target).not.toEqual(before);
    expect(stage.projectTargetToScreen({ kind: 'doorway', id: side.id })?.visible).toBe(true);
  });

  it('keeps street walks north of the map while the direct exit stays tappable', async () => {
    const { stage } = await mountStage(front, true, porchPhone);
    for (const x of [65, 196, 325]) {
      for (const y of [625, 650]) {
        const hit = stage.pickTargetAtScreenPos(x, y);
        if (hit?.kind !== 'point') throw new Error(`Expected street at ${String(x)}, ${String(y)}`);
        expect(layoutPointToWorld(front.floorSpace, hit.point, 0).z).toBeLessThanOrEqual(2.65 + 1e-6);
      }
    }
    const exit = { kind: 'doorway' as const, id: 'exit_to_town_map' };
    const center = stage.projectTargetToScreen(exit);
    if (!center?.visible) throw new Error('Missing street exit');
    expect(stage.pickTargetAtScreenPos(center.x, center.y)).toEqual(exit);
  });
});

describe.each([[393, 992, -140], [1280, 800, 0]] as const)('live guide picks at %i × %i', (width, height, top) => {
  it.each([
    [front, ['front_water', 'front_juice', 'front_window', 'door_to_living']],
    [buildFamilyHouseKitchenScene(), ['kitchen_banana']],
    [buildFamilyHouseLivingScene(), ['living_sofa']],
  ] as const)('picks the bobbing diamond through orbit, occlusion and CSS scaling in $0.id', async (room, ids) => {
    const { stage, initial, canvas, events, actor } = await mountStage(room, false, { ...phone, width, height });
    const { camera, beacon } = liveScene(stage);
    for (const id of ids) {
      const door = id === 'door_to_living';
      const target = { kind: door ? 'doorway' : 'item', id };
      for (const open of [false, true]) {
        stage.apply({
          ...initial,
          items: door ? [] : [{ id, state: 'highlighted', position: null }],
          doorways: [{ id: 'door_to_living', open, highlighted: door }],
        });
        expect(beacon.group.visible, id).toBe(true);
        const center = beacon.diamond.getWorldPosition(new THREE.Vector3());
        for (const angle of [-0.82, 0, 0.93]) {
          camera.position.copy(center).add(new THREE.Vector3(6 * Math.sin(angle), 3, 6 * Math.cos(angle)));
          camera.lookAt(center);
          camera.updateMatrixWorld();
          actor.rig.root.position.copy(center).lerp(camera.position, 0.42).y -= 0.7;
          for (const seconds of [0, 0.51, 1.52]) {
            beacon.update(seconds);
            const point = beacon.diamond.getWorldPosition(new THREE.Vector3());
            expect(beacon.hitProxy.getWorldPosition(new THREE.Vector3())).toEqual(point);
            for (const offset of [[0, 0], [0, 0.22], [0, -0.22], [0.137, 0]] as const) {
              const sample = beacon.diamond.localToWorld(new THREE.Vector3(...offset, 0));
              const { clientX, clientY } = pixel(sample, camera, width, height);
              expect(stage.pickTargetAtScreenPos(clientX, clientY), id).toEqual(target);
            }
            const { clientX, clientY } = pixel(point, camera, width, height);
            for (const scale of [1, 0.85]) {
              canvas.getBoundingClientRect = () => new DOMRect(12, top, width * scale, height * scale);
              const coords = { clientX: 12 + clientX * scale, clientY: top + clientY * scale };
              canvas.dispatchEvent(new MouseEvent('pointerdown', coords));
              // During a tap the follow camera may still be settling after orbit.
              const before = camera.position.clone();
              camera.position.x += 0.9;
              camera.updateMatrixWorld();
              window.dispatchEvent(new MouseEvent('pointerup', coords));
              expect(events.pop(), id).toMatchObject({ type: 'tap', target });
              camera.position.copy(before);
              camera.updateMatrixWorld();
            }
          }
        }
      }
    }
  });

  it.each([buildFamilyHouseLivingScene(), buildFamilyHousePatioScene()])('keeps taps at spawn and on the floor before the mat inside $id', async (room) => {
    const { stage } = await mountStage(room, true, { ...phone, width, height });
    const { camera } = liveScene(stage);
    const depths = width === 1280 ? [2, 2.15, 2.25, 2.3] : [2.3, 2.45];
    for (const z of depths) {
      const tap = pixel(new THREE.Vector3(room.spawn.x, 0, z), camera, width, height);
      const hit = stage.pickTargetAtScreenPos(tap.clientX, tap.clientY);
      if (width === 393 && hit?.kind === 'point') {
        expect(layoutPointToWorld(room.floorSpace, hit.point, 0).z).toBeCloseTo(z);
      } else {
        expect(hit, `z=${String(z)}`).toEqual({ kind: 'actor', id: 'player' });
      }
    }
  });

  it.each([buildFamilyHouseLivingScene(), buildFamilyHousePatioScene()])('keeps the whole mat and ring tappable under the player in $id', async (room) => {
    const { stage, actor } = await mountStage(room, true, { ...phone, width, height });
    const { camera, builtScene } = liveScene(stage);
    const door = builtScene.doorways.find((dw) => dw.spec.isFrontThreshold);
    if (!door) throw new Error('Missing threshold');
    const { x, z } = door.spec.position;
    const check = (dx: number, offset: number, y: number) => {
      const tap = pixel(new THREE.Vector3(x + dx, y, z + offset), camera, width, height);
      expect(stage.pickTargetAtScreenPos(tap.clientX, tap.clientY)).toEqual({ kind: 'doorway', id: door.spec.id });
    };
    for (const dz of [0, -0.45]) {
      actor.rig.root.position.set(x, 0, z + dz);
      check(0, 0, 0.03);
      // Center and edges of the offset 1.24 × 0.56 m mat, then the halo at peak pulse.
      for (const dx of [-0.62, 0, 0.62]) {
        for (const offset of [-0.54, -0.26, 0.02]) check(dx, offset, 0.019);
      }
      const radius = 0.56 * 1.26;
      for (let i = 0; i < 24; i++) {
        const angle = i * Math.PI / 12;
        check(radius * Math.cos(angle), radius * Math.sin(angle), 0.035);
      }
    }
  });
});

it.each(['actor', 'item', 'doorway'])('looks through the player to a nearby %s only', (kind) => {
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(40, 1, 0.05, 50);
  camera.position.set(0, 0.7, 5);
  const add = (target: { kind: string; id: string }, player: boolean) => {
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(0.4, 1, 0.4));
    mesh.layers.set(HITBOX_LAYER);
    mesh.position.y = 0.7;
    mesh.userData = { stageTarget: target, isHitProxy: true, isPlayerActor: player };
    scene.add(mesh);
    return mesh;
  };
  const player = { kind: 'actor', id: 'player' };
  const target = { kind, id: 'behind' };
  add(player, true);
  const pick = () => pickTargetAtScreenPos(100, 100, 200, 200, camera, scene, () => 0, front.floorSpace)?.target;
  expect(pick()).toEqual(player);
  const other = add(target, false);
  for (const z of [-0.6, -1.5, -2.2]) {
    other.position.z = z;
    expect(pick()).toEqual(target);
  }
  other.position.z = -4;
  expect(pick()).toEqual(player);
});
