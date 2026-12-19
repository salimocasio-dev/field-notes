// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownStageActorView,
  type TownStageSafeInsets,
  type TownStageSnapshot,
  type TownStageViewport,
} from '@coqui/contracts';
import * as THREE from 'three';
import { describe, expect, it, onTestFinished } from 'vitest';
import {
  apertureDoorwayViews,
  buildFamilyHouseFrontScene,
  buildFamilyHouseLivingScene,
  createTownStageFactory,
  frameCameraInSafeArea,
  FRONT_WINDOW_APERTURE_ID,
  NO_SAFE_INSETS,
  reachSpotIdOf,
  resolveSafeInsets,
  resolveSnapshotSymbols,
  resolveWalkDestination,
  sceneSpotLayoutPoint,
  sceneStandSpot,
  sceneStandSpotIds,
  shutterApertureOpen,
  type StageSceneDescriptor,
  worldPointToLayout,
} from '../src/index.ts';
import type { ActorState } from '../src/stage-helpers.ts';
import { isMesh } from '../src/types.ts';
import { createMockRendererHandle, DEFAULT_APPEARANCE, flushMicrotasks, makeTestSnapshot } from './helpers.ts';

/**
 * Town Borders: the stage places people and things by the names the scene publishes, draws its
 * doors and the porch shutters from the snapshot's apertures, and frames the room inside the part
 * of the screen the host's HUD leaves free.
 */

const front = buildFamilyHouseFrontScene();
const living = buildFamilyHouseLivingScene();
/** A phone, with the top bar and the dock (line, mic, tab bar) over the picture. */
const PHONE: TownStageViewport = {
  width: 393, height: 852, devicePixelRatio: 2, safeInsets: { top: 76, right: 0, bottom: 236, left: 0 },
};
const DESKTOP: TownStageViewport = {
  width: 1280, height: 800, devicePixelRatio: 1, safeInsets: { top: 72, right: 0, bottom: 0, left: 0 },
};

function playerOn(scene: StageSceneDescriptor): TownStageActorView {
  return {
    id: 'player', kind: 'player', appearance: DEFAULT_APPEARANCE,
    position: worldPointToLayout(scene.floorSpace, scene.spawn), heading: 0, animation: 'idle',
  };
}

function npc(id: string, scene: StageSceneDescriptor, spotId?: string): TownStageActorView {
  return {
    id, kind: 'npc', appearance: null, heading: 0, animation: 'idle',
    // Where the host last thought they were: the symbol wins when the scene knows it.
    position: worldPointToLayout(scene.floorSpace, scene.spawn),
    ...(spotId === undefined ? {} : { spotId }),
  };
}

function snapshotOn(scene: StageSceneDescriptor, overrides: Partial<TownStageSnapshot> = {}): TownStageSnapshot {
  return makeTestSnapshot({
    sceneId: scene.id, roomId: scene.id, actors: [playerOn(scene)], items: [], doorways: [],
    reducedMotion: true, ...overrides,
  });
}

interface LiveStage {
  readonly actors: Map<string, ActorState>;
  readonly camera: THREE.PerspectiveCamera;
  readonly dynamicItems: ReadonlyMap<string, { readonly position: { readonly x: number; readonly y: number; readonly z: number }; readonly group: THREE.Group }>;
  readonly builtScene: {
    readonly group: THREE.Group;
    readonly doorwaysById: ReadonlyMap<string, { open: boolean }>;
    readonly propsById: ReadonlyMap<string, { readonly hitProxy: THREE.Object3D }>;
  };
}

async function mountStage(scene: StageSceneDescriptor, initial: TownStageSnapshot, viewport: TownStageViewport) {
  const factory = createTownStageFactory({
    createRenderer: createMockRendererHandle().createRenderer,
    sceneResolver: () => scene,
  });
  const stage = await factory.create(document.createElement('div'), {
    initial, viewport, quality: MOBILE_TOWN_STAGE_QUALITY, assets: (id) => id,
  });
  onTestFinished(() => {
    stage.dispose();
  });
  await flushMicrotasks();
  for (let t = 0; t <= 2000; t += 32) stage.stepFrameForTest(t);
  return { stage, live: stage as unknown as LiveStage };
}

function screenOf(point: THREE.Vector3, camera: THREE.Camera, viewport: TownStageViewport) {
  const ndc = point.clone().project(camera);
  return { x: ((1 + ndc.x) * viewport.width) / 2, y: ((1 - ndc.y) * viewport.height) / 2 };
}

describe('The porch publishes where people stand, by name', () => {
  it('names each standing place and the place to stand to reach it', () => {
    expect(sceneStandSpotIds(front)).toEqual(
      expect.arrayContaining(['abuela_window_a1', 'abuela_door_a2', 'mama_door_m1', 'mama_window_mw', 'mama_table_m2']),
    );
    expect(sceneStandSpotIds(front).some((id) => id.endsWith('_reach'))).toBe(false);
    const window = sceneStandSpot(front, 'abuela_window_a1');
    expect(window?.reachSpotId).toBe(reachSpotIdOf('abuela_window_a1'));
    expect(window?.reach).toEqual(sceneSpotLayoutPoint(front, reachSpotIdOf('abuela_window_a1')));
    expect(sceneStandSpot(front, 'mama_door_m1')?.reach ?? null).toBeNull();
    expect(front.shutterApertureIds).toEqual([FRONT_WINDOW_APERTURE_ID]);
    expect(sceneStandSpotIds(living)).toEqual([]);
    expect(living.shutterApertureIds).toBeUndefined();
  });

  it('places an actor at the spot it names, and an unknown name leaves the position the host sent', () => {
    const base = snapshotOn(front, { actors: [playerOn(front), npc('abuela', front, 'abuela_window_a1')] });
    const placed = resolveSnapshotSymbols(base, front);
    expect(placed.actors[1]?.position).toEqual(sceneSpotLayoutPoint(front, 'abuela_window_a1'));
    const unknown = snapshotOn(front, { actors: [playerOn(front), npc('abuela', front, 'nowhere')] });
    expect(resolveSnapshotSymbols(unknown, front)).toBe(unknown);
    // A snapshot of another scene is left alone.
    expect(resolveSnapshotSymbols(base, living)).toBe(base);
  });

  it('places an item at the interaction anchor it names', () => {
    const anchors = front.interactionAnchors ?? {};
    const [anchorId, anchor] = Object.entries(anchors)[0] ?? [];
    if (anchorId === undefined || anchor === undefined) throw new Error('the porch has no interaction anchors');
    const base = snapshotOn(front, { items: [{ id: 'cup', position: null, state: 'normal', anchorId }] });
    expect(resolveSnapshotSymbols(base, front).items[0]?.position).toEqual(
      worldPointToLayout(front.floorSpace, anchor.contact),
    );
  });

  it('walks to a named spot, else to the point sent', () => {
    const to = { x: 1, y: 2 };
    expect(resolveWalkDestination(front, to, reachSpotIdOf('mama_table_m2'))).toEqual(
      sceneSpotLayoutPoint(front, reachSpotIdOf('mama_table_m2')),
    );
    expect(resolveWalkDestination(front, to, 'nowhere')).toBe(to);
    expect(resolveWalkDestination(front, to, undefined)).toBe(to);
  });

  it('on the live stage, a person sent by spot stands there', async () => {
    const { live } = await mountStage(
      front, snapshotOn(front, { actors: [playerOn(front), npc('mama', front, 'mama_table_m2')] }), PHONE,
    );
    const mama = live.actors.get('mama');
    const spot = front.standSpots?.['mama_table_m2'];
    if (mama === undefined || spot === undefined) throw new Error('Mamá is not on the porch');
    expect(Math.hypot(mama.position.x - spot.position.x, mama.position.z - spot.position.z)).toBeLessThan(0.05);
  });
});

describe('Doors and the porch shutters are drawn from the apertures', () => {
  it('an aperture over a doorway wins, and a locked one is drawn shut', () => {
    const ids = new Set(['door_a', 'door_b']);
    const base = snapshotOn(front, { doorways: [{ id: 'door_a', open: false, highlighted: false }] });
    expect(apertureDoorwayViews(base, ids)).toBe(base.doorways);
    const views = apertureDoorwayViews(
      {
        ...base,
        apertures: [
          { id: 'door_a', open: true, highlighted: true },
          { id: 'door_b', open: true, locked: true, highlighted: false },
          { id: FRONT_WINDOW_APERTURE_ID, open: true, highlighted: false },
        ],
      },
      ids,
    );
    expect(views).toEqual([
      { id: 'door_a', open: true, highlighted: true },
      { id: 'door_b', open: false, highlighted: false },
    ]);
  });

  it('the porch window aperture says open, shut, or leaves it to the stage', () => {
    const base = snapshotOn(front);
    expect(shutterApertureOpen(base, front)).toBeNull();
    const open = { ...base, apertures: [{ id: FRONT_WINDOW_APERTURE_ID, open: true, highlighted: false }] };
    expect(shutterApertureOpen(open, front)).toBe(true);
    expect(shutterApertureOpen({ ...base, apertures: [{ id: FRONT_WINDOW_APERTURE_ID, open: false, highlighted: false }] }, front)).toBe(false);
    expect(shutterApertureOpen({ ...base, apertures: [{ id: FRONT_WINDOW_APERTURE_ID, open: true, locked: true, highlighted: false }] }, front)).toBe(false);
    expect(shutterApertureOpen(open, living)).toBeNull();
  });

  it('on the live stage, the shutters and the front door follow the snapshot', async () => {
    const door = front.doorways.find((entry) => entry.touchAreaId === 'ta_fh_front_door')?.id;
    if (door === undefined) throw new Error('the porch has no front door');
    const shown = (open: boolean) => snapshotOn(front, {
      apertures: [
        { id: FRONT_WINDOW_APERTURE_ID, open, highlighted: false },
        { id: door, open, highlighted: false },
      ],
    });
    const { stage, live } = await mountStage(front, shown(true), PHONE);
    const left = live.builtScene.group.getObjectByName('front_left_shutter_pivot');
    if (left === undefined) throw new Error('the porch has no shutters');
    expect(Math.abs(left.rotation.y)).toBeGreaterThan(1.5);
    expect(live.builtScene.doorwaysById.get(door)?.open).toBe(true);
    stage.apply(shown(false));
    for (let t = 2032; t <= 3000; t += 32) stage.stepFrameForTest(t);
    expect(Math.abs(left.rotation.y)).toBeLessThan(0.1);
    expect(live.builtScene.doorwaysById.get(door)?.open).toBe(false);
  });
});

describe('The room is framed inside the HUD’s safe area', () => {
  it('keeps at least a third of each side free, and ignores nonsense', () => {
    expect(resolveSafeInsets({ width: 400, height: 800, devicePixelRatio: 1 }, null)).toEqual(NO_SAFE_INSETS);
    const huge = resolveSafeInsets(
      { width: 400, height: 800, devicePixelRatio: 1, safeInsets: { top: 600, right: -5, bottom: 600, left: Number.NaN } },
      null,
    );
    expect(huge.top + huge.bottom).toBeCloseTo(800 * 0.65);
    expect(huge.left).toBe(0);
    expect(huge.right).toBe(0);
    // The snapshot's insets win over the viewport's.
    const snapshotInsets: TownStageSafeInsets = { top: 10, right: 0, bottom: 20, left: 0 };
    expect(resolveSafeInsets(PHONE, { ...snapshotOn(front), safeInsets: snapshotInsets })).toEqual(snapshotInsets);
  });

  it('centres the safe rectangle on the camera axis and still draws the whole canvas', () => {
    const camera = new THREE.PerspectiveCamera(50, 1, 0.1, 100);
    camera.position.set(0, 0, 10);
    camera.lookAt(0, 0, 0);
    camera.updateMatrixWorld();
    const insets = resolveSafeInsets(PHONE, null);
    frameCameraInSafeArea(camera, PHONE, insets);
    const safeHeight = PHONE.height - insets.top - insets.bottom;
    expect(camera.aspect).toBeCloseTo(PHONE.width / safeHeight);
    const centre = screenOf(new THREE.Vector3(0, 0, 0), camera, PHONE);
    expect(centre.x).toBeCloseTo(PHONE.width / 2);
    expect(centre.y).toBeCloseTo(insets.top + safeHeight / 2);
    frameCameraInSafeArea(camera, PHONE, NO_SAFE_INSETS);
    expect(camera.view?.enabled ?? false).toBe(false);
    expect(screenOf(new THREE.Vector3(0, 0, 0), camera, PHONE).y).toBeCloseTo(PHONE.height / 2);
  });

  for (const [name, viewport] of [['phone 393x852', PHONE], ['desktop 1280x800', DESKTOP]] as const) {
    it(`on a ${name}, Abuela's whole head in the window is below the porch roof and inside the safe area`, async () => {
      const { live } = await mountStage(
        front,
        snapshotOn(front, {
          actors: [playerOn(front), npc('abuela', front, 'abuela_window_a1')],
          apertures: [{ id: FRONT_WINDOW_APERTURE_ID, open: true, highlighted: false }],
          camera: { mode: 'follow', actorId: 'player' },
        }),
        viewport,
      );
      const abuela = live.actors.get('abuela');
      if (abuela === undefined) throw new Error('Abuela is not in the window');
      const body = new THREE.Box3().setFromObject(abuela.rig.root);
      // The top of her head, and a hand's breadth of margin over it.
      const head = new THREE.Vector3(abuela.position.x, body.max.y + 0.05, abuela.position.z);
      const camera = live.camera;
      camera.updateMatrixWorld();
      // Nothing of the roof (all that is above the door head) stands between the camera and it.
      const caster = new THREE.Raycaster(
        camera.position.clone(), head.clone().sub(camera.position).normalize(), 0, camera.position.distanceTo(head),
      );
      const blockers: string[] = [];
      live.builtScene.group.traverse((node) => {
        if (!isMesh(node) || !node.visible) return;
        const box = new THREE.Box3().setFromObject(node);
        if (box.isEmpty() || box.min.y < 2.6) return;
        if (caster.intersectObject(node, false).length > 0) blockers.push(node.name || node.uuid);
      });
      expect(blockers).toEqual([]);
      const insets = resolveSafeInsets(viewport, null);
      const top = screenOf(head, camera, viewport);
      expect(top.y).toBeGreaterThan(insets.top);
      expect(top.y).toBeLessThan(viewport.height - insets.bottom);
      expect(top.x).toBeGreaterThan(0);
      expect(top.x).toBeLessThan(viewport.width);
    });
  }

  it('indoors the picture still fills the canvas edge to edge', async () => {
    const { live } = await mountStage(living, snapshotOn(living), PHONE);
    const camera = live.camera;
    const insets = resolveSafeInsets(PHONE, null);
    expect(camera.view?.enabled).toBe(true);
    expect(camera.view?.offsetY).toBe(-insets.top);
    expect(camera.view?.width).toBe(PHONE.width);
    expect(camera.view?.height).toBe(PHONE.height);
  });

  it('on the live stage, dynamic items move and re-pick at explicit anchorId / spotId and preserve 3D contact height', async () => {
    const tableAnchor = living.interactionAnchors?.['living_table']?.contact;
    const mamaSpot = living.spots['mama_spot']?.position;
    if (tableAnchor === undefined || mamaSpot === undefined) throw new Error('living room missing table anchor or mama_spot');

    const { stage, live } = await mountStage(
      living,
      snapshotOn(living, {
        items: [{ id: 'living_empty_glass', position: null, state: 'highlighted' }],
      }),
      PHONE,
    );
    const initialProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' });
    expect(initialProj).not.toBeNull();

    // Move living_empty_glass to explicit anchorId 'living_table' — must move off the sofa and preserve table Y height!
    stage.apply(snapshotOn(living, {
      items: [{ id: 'living_empty_glass', anchorId: 'living_table', position: null, state: 'highlighted' }],
    }));
    stage.stepFrameForTest(2032);
    const onTable = live.dynamicItems.get('living_empty_glass');
    expect(onTable?.position.x).toBeCloseTo(tableAnchor.x, 2);
    expect(onTable?.position.y).toBeCloseTo(tableAnchor.y, 2);
    expect(onTable?.position.z).toBeCloseTo(tableAnchor.z, 2);
    const tableProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' });
    expect(tableProj).not.toBeNull();
    if (initialProj && tableProj) {
      expect(Math.hypot(tableProj.x - initialProj.x, tableProj.y - initialProj.y)).toBeGreaterThan(20);
      expect(stage.pickTargetAtScreenPos(tableProj.x, tableProj.y)).toEqual({ kind: 'item', id: 'living_empty_glass' });
    }

    // Move living_empty_glass to explicit spotId 'mama_spot' — must move & pick there too!
    stage.apply(snapshotOn(living, {
      items: [{ id: 'living_empty_glass', spotId: 'mama_spot', position: null, state: 'highlighted' }],
    }));
    stage.stepFrameForTest(2064);
    const atSpot = live.dynamicItems.get('living_empty_glass');
    expect(atSpot?.position.x).toBeCloseTo(mamaSpot.x, 2);
    expect(atSpot?.position.z).toBeCloseTo(mamaSpot.z, 2);
    const spotProj = stage.projectTargetToScreen({ kind: 'item', id: 'living_empty_glass' });
    expect(spotProj).not.toBeNull();
    if (spotProj) {
      expect(stage.pickTargetAtScreenPos(spotProj.x, spotProj.y)).toEqual({ kind: 'item', id: 'living_empty_glass' });
    }

    // A separately named cup on the porch chair preserves the chair seat contact height Y (not deck floor Y).
    const chairContact = front.interactionAnchors?.['porch_chair_empty_glass_on_chair']?.contact;
    if (chairContact === undefined) throw new Error('front porch missing chair glass anchor');
    const porchMount = await mountStage(
      front,
      snapshotOn(front, {
        items: [{ id: 'custom_cup', anchorId: 'porch_chair_empty_glass_on_chair', position: null, state: 'normal' }],
      }),
      PHONE,
    );
    const cup = porchMount.live.dynamicItems.get('custom_cup');
    expect(cup?.position.x).toBeCloseTo(chairContact.x, 2);
    expect(cup?.position.y).toBeCloseTo(chairContact.y, 2);
    expect(cup?.position.z).toBeCloseTo(chairContact.z, 2);
    expect(chairContact.y).toBeGreaterThan(0.3);
  });

  it('highlighting the front window via snapshot.apertures alone raises hit priority and guides without a duplicate item', async () => {
    const { stage, live } = await mountStage(
      front,
      snapshotOn(front, {
        items: [],
        apertures: [{ id: FRONT_WINDOW_APERTURE_ID, open: false, highlighted: true }],
      }),
      PHONE,
    );
    const winProp = live.builtScene.propsById.get('front_window');
    if (winProp === undefined) throw new Error('front_window prop missing');
    expect(winProp.hitProxy.userData['hitPriority']).toBe(5);
    const proj = stage.projectTargetToScreen({ kind: 'item', id: 'ta_fh_front_window' });
    expect(proj).not.toBeNull();
  });
});
