// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY, type TownStageEvent } from '@coqui/contracts';
import { buildFamilyHouseFrontScene } from '@coqui/town-scenes';
import * as THREE from 'three';
import { describe, expect, it, onTestFinished } from 'vitest';
import {
  createTownStageFactory,
  layoutPointToWorld,
  pickTargetAtScreenPos,
  type StageSceneDescriptor,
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

async function mountStage(scene: StageSceneDescriptor, reducedMotion = true) {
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
    initial, viewport: phone, quality: MOBILE_TOWN_STAGE_QUALITY, assets: (id) => id,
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

describe('Floor taps and walk commands', () => {
  it('reports the snapped street destination to the host and walks there across frames', async () => {
    const { stage, canvas, nav, events, actor } = await mountStage(front, false);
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
    const goal = layoutPointToWorld(front.floorSpace, tap.point);
    expect(goal.x).toBeCloseTo(-2.69, 4);
    expect(goal.z).toBeCloseTo(street.z, 1);
    expect(nav.isPointWalkable(goal)).toBe(true);
    stage.send({ type: 'walkTo', requestId: 'street', actorId: 'player', to: tap.point });
    for (let ms = 16; ms <= 2500; ms += 32) stage.stepFrameForTest(ms);
    expect(events.filter((event) => 'requestId' in event)).toEqual([{ type: 'completed', requestId: 'street' }]);
    expect(actor.position.x).toBeCloseTo(goal.x, 1);
    expect(actor.position.z).toBeCloseTo(goal.z, 1);
  });

  it('snaps direct requests at the street margin and on both sides of the balustrade', async () => {
    const { nav, actor, events, walk } = await mountStage(front);
    walk(3.45, 2.6, 'margin');
    expect(actor.position.x).toBeCloseTo(2.69);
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
  it('follows item and doorway guidance and clears the caption dock at the street spawn', async () => {
    const { stage, initial } = await mountStage(front);
    const before = stage.getCameraState().target;
    const player = stage.projectTargetToScreen({ kind: 'actor', id: 'player' });
    expect(player?.visible).toBe(true);
    expect(player?.y).toBeLessThan(phone.height * 0.5);
    stage.apply({ ...initial, items: [{ id: 'ta_fh_front_window', state: 'highlighted', position: null }] });
    expect(stage.getCameraState().target.x).toBeLessThan(before.x - 0.5);
    stage.apply({ ...initial, doorways: [{ id: 'door_to_living', open: false, highlighted: true }] });
    expect(stage.getCameraState().target.x).toBeCloseTo(before.x);
    expect(stage.getCameraState().target.z).toBeLessThan(before.z);
    const door = stage.projectTargetToScreen({ kind: 'doorway', id: 'door_to_living' });
    expect(door?.visible).toBe(true);
    expect(door?.y).toBeLessThan(phone.height * 0.5);
    expect(stage.projectTargetToScreen({ kind: 'actor', id: 'player' })?.y).toBeLessThan(phone.height * 0.55);
    stage.apply(initial);
    expect(stage.getCameraState().target).toEqual(before);
  });

  it.each([front, makeTestSceneDescriptor()])('fits the player and a distant target in $id across zoom and orbit', (scene) => {
    const controller = new TownCameraController();
    const playerPos = { x: -2.45, y: 0, z: 2.3 };
    const target = { x: 3.1, y: 0.16, z: -2.0 };
    for (const { width, height } of [phone, DEFAULT_VIEWPORT]) {
      const camera = new THREE.PerspectiveCamera(38, width / height, 0.1, 120);
      for (const mode of ['follow', 'focus', 'overview'] as const) {
        controller.resetForScene(scene.camera);
        for (const dx of [0, 500, -500]) {
          controller.applyOrbitDrag(dx, -dx);
          controller.snap(camera, {
            mode, playerPos, focusTargetPos: target, sceneCamera: scene.camera,
            walkBounds: scene.walkBounds, reducedMotion: true,
          });
          for (const subject of [playerPos, target]) {
            for (const y of [subject.y, 1.8]) {
              const ndc = new THREE.Vector3(subject.x, y, subject.z).project(camera);
              expect(Math.abs(ndc.x)).toBeLessThan(0.9);
              expect(ndc.y).toBeLessThan(0.85);
              expect(ndc.y).toBeGreaterThan(width < height ? -0.3 : -0.85);
              expect(Math.abs(ndc.z)).toBeLessThan(1);
            }
          }
        }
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
