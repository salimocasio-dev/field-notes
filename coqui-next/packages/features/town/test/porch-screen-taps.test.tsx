// @vitest-environment jsdom
import type * as TownScenes from '@coqui/town-scenes';
import { MOBILE_TOWN_STAGE_QUALITY, TOWN_STAGE_CONTRACT_VERSION, type TownPoint, type TownStageSnapshot } from '@coqui/contracts';
import { getTownScene, worldPointToLayout, type ScenePropPlacement } from '@coqui/town-scenes';
import {
  createTownStageFactory,
  type ThreeTownStageController,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import { act, waitFor } from '@testing-library/react';
import * as THREE from 'three';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { BOUND_PROP_TAP_MARGIN, boundPropAtPoint } from '../src/bound-prop-tap.ts';
import { FAMILY_HOUSE_FRONT_PORCH_BINDINGS } from '../src/porch-bindings.ts';
import { TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { porchMode, type PorchMode } from './porch-scene-modes.ts';

vi.mock('@coqui/town-scenes', async (importOriginal) => {
  const original = await importOriginal<typeof TownScenes>();
  const modes = await import('./porch-scene-modes.ts');
  return {
    ...original,
    getTownScene: (roomId: string) => modes.applyPorchMode(original.getTownScene(roomId)),
  };
});

afterEach(() => {
  porchMode.value = 'floor';
});

/**
 * Projected SCREEN taps on the authored `family_house_front` scene, through the real town-stage
 * camera and pick path (`createTownStageFactory` with a renderer that draws nothing): the spawn
 * follow camera at a phone (393x852) and a desktop (1280x800) size. A tap on the visible body of a
 * prop that is not interactive lands on the FLOOR behind it (the camera ray cut with the floor), so
 * this is the path the learner's finger really takes.
 */

const VIEWPORTS = [
  { width: 393, height: 852 },
  { width: 1280, height: 800 },
] as const;

const ROOM = 'family_house_front';
const BASE = 0.05;
const MIDDLE = 0.5;
const TOP = 0.98;
const GROUND_RING_METRES = 1.5;

const renderNothing: ThreeTownStageRendererFactory = (canvas) => ({
  domElement: canvas,
  shadowMap: { enabled: false },
  toneMapping: THREE.NoToneMapping,
  toneMappingExposure: 1,
  info: { render: { calls: 0, triangles: 0 }, memory: { geometries: 0, textures: 0 } },
  setPixelRatio() {},
  getPixelRatio: () => 1,
  setSize() {},
  getContext: () => ({ isContextLost: () => false }),
  render() {},
  dispose() {},
});

interface Bound {
  readonly bindingId: string;
  readonly stageId: string;
  readonly anchor: ScenePropPlacement;
}

function boundProps(): readonly Bound[] {
  const scene = getTownScene(ROOM);
  if (scene === null) throw new Error('no front scene');
  return FAMILY_HOUSE_FRONT_PORCH_BINDINGS.map((binding) => {
    const anchor = scene.props.find((prop) => prop.id === binding.sceneAnchorPropId);
    if (anchor === undefined) throw new Error(`no anchor for ${binding.id}`);
    return { bindingId: binding.id, stageId: anchor.touchAreaId ?? anchor.id, anchor };
  });
}

function snapshotFor(
  state: 'normal' | 'highlighted',
  position: TownPoint,
): TownStageSnapshot {
  return {
    version: TOWN_STAGE_CONTRACT_VERSION,
    sceneId: ROOM,
    buildingId: 'family_house',
    roomId: ROOM,
    timeBlock: 'morning',
    actors: [
      {
        id: 'player',
        kind: 'player',
        position,
        heading: 0,
        animation: 'idle',
        appearance: {
          sex: 'female',
          bodyId: 'body_kid_overalls_walking',
          skinToneId: 'skin_warm',
          hairId: 'hair_curly_afro',
          hairColorId: 'hair_dark_brown',
          primaryColorId: 'shirt_teal',
          accentColorId: 'accent_gold',
          gearIds: [],
        },
      },
    ],
    items: boundProps().map((entry) => ({ id: entry.stageId, position: null, state })),
    doorways: [],
    camera: { mode: 'follow', actorId: 'player' },
    reducedMotion: true,
  };
}

interface Rig {
  readonly stage: ThreeTownStageController;
  readonly width: number;
  readonly height: number;
  /** Screen position of a world point under the stage's own camera. */
  project(x: number, y: number, z: number): { readonly x: number; readonly y: number };
  /** The floor point (layout space) a screen tap resolves to, or the non-point target it hits. */
  tap(screen: { readonly x: number; readonly y: number }): ReturnType<ThreeTownStageController['pickTargetAtScreenPos']>;
}

async function buildRig(width: number, height: number): Promise<Rig> {
  const scene = getTownScene(ROOM);
  if (scene === null) throw new Error('no front scene');
  const spawn = worldPointToLayout(scene.floorSpace, scene.spawn);
  const stage = (await createTownStageFactory({
    createRenderer: renderNothing,
    sceneResolver: (id) => getTownScene(id),
  }).create(document.createElement('div'), {
    initial:
      porchMode.value === 'floor'
        ? { ...snapshotFor('normal', spawn), items: [] }
        : snapshotFor('normal', spawn),
    viewport: { width, height, devicePixelRatio: 1 },
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: (id) => id,
  })) as ThreeTownStageController;
  await new Promise((resolve) => setTimeout(resolve, 50));
  const state = stage.getCameraState();
  const camera = new THREE.PerspectiveCamera(scene.camera.fov, width / height, 0.1, 120);
  camera.position.set(state.position.x, state.position.y, state.position.z);
  camera.lookAt(state.target.x, state.target.y, state.target.z);
  camera.updateMatrixWorld(true);
  camera.updateProjectionMatrix();
  const project = (x: number, y: number, z: number) => {
    const v = new THREE.Vector3(x, y, z).project(camera);
    return { x: (v.x * 0.5 + 0.5) * width, y: (-v.y * 0.5 + 0.5) * height };
  };
  // The reconstructed camera must agree with the stage's own projection of a floor point.
  const floor = stage.projectTargetToScreen({
    kind: 'point',
    point: worldPointToLayout(scene.floorSpace, { x: 0, z: 0 }),
  });
  const mine = project(0, 0.16, 0);
  expect(Math.abs((floor?.x ?? -99) - mine.x)).toBeLessThan(1.5);
  expect(Math.abs((floor?.y ?? -99) - mine.y)).toBeLessThan(1.5);
  return {
    stage,
    width,
    height,
    project,
    tap: (screen) => stage.pickTargetAtScreenPos(screen.x, screen.y),
  };
}

/** A screen point on a prop's body at a fraction of its height (box centre in x/z). */
function bodyPoint(rig: Rig, anchor: ScenePropPlacement, fraction: number) {
  const { bounds3d } = anchor;
  return rig.project(
    (bounds3d.minX + bounds3d.maxX) / 2,
    bounds3d.minY + fraction * (bounds3d.maxY - bounds3d.minY),
    (bounds3d.minZ + bounds3d.maxZ) / 2,
  );
}

function worldDistance(a: { x: number; z: number }, b: { x: number; z: number }): number {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

describe('porch props: projected screen taps, floor-tap fixture (props not interactive)', () => {
  for (const viewport of VIEWPORTS) {
    const label = `${String(viewport.width)}x${String(viewport.height)}`;

    it(`${label}: a tap on the base, middle or top of an asked-for prop acts on it`, async () => {
      porchMode.value = 'floor';
      const rig = await buildRig(viewport.width, viewport.height);
      const scene = getTownScene(ROOM);
      if (scene === null) throw new Error('no scene');
      const spawn = worldPointToLayout(scene.floorSpace, scene.spawn);
      const highlighted = snapshotFor('highlighted', spawn);
      for (const entry of boundProps()) {
        expect(entry.anchor.interactive).toBe(false);
        for (const [name, fraction] of [['base', BASE], ['middle', MIDDLE], ['top', TOP]] as const) {
          const hit = rig.tap(bodyPoint(rig, entry.anchor, fraction));
          expect(hit?.kind, `${entry.bindingId} ${name}: the stage reports the floor`).toBe('point');
          if (hit?.kind !== 'point') continue;
          expect(
            boundPropAtPoint(highlighted, hit.point),
            `${label} ${entry.bindingId} ${name}`,
          ).toBe(entry.stageId);
        }
      }
      rig.stage.dispose();
    });

    it(`${label}: a prop that is not asked for keeps the tight footprint (its top is a walk)`, async () => {
      porchMode.value = 'floor';
      const rig = await buildRig(viewport.width, viewport.height);
      const scene = getTownScene(ROOM);
      if (scene === null) throw new Error('no scene');
      const normal = snapshotFor('normal', worldPointToLayout(scene.floorSpace, scene.spawn));
      for (const entry of boundProps()) {
        const base = rig.tap(bodyPoint(rig, entry.anchor, BASE));
        if (base?.kind !== 'point') throw new Error('base tap is not a floor point');
        expect(boundPropAtPoint(normal, base.point), `${entry.bindingId} base`).toBe(entry.stageId);
        const top = rig.tap(bodyPoint(rig, entry.anchor, TOP));
        if (top?.kind !== 'point') throw new Error('top tap is not a floor point');
        expect(boundPropAtPoint(normal, top.point), `${entry.bindingId} top`).toBeNull();
      }
      rig.stage.dispose();
    });

    it(`${label}: empty ground at least ${String(GROUND_RING_METRES)} m from every prop still walks`, async () => {
      porchMode.value = 'floor';
      const rig = await buildRig(viewport.width, viewport.height);
      const scene = getTownScene(ROOM);
      if (scene === null) throw new Error('no scene');
      const highlighted = snapshotFor('highlighted', worldPointToLayout(scene.floorSpace, scene.spawn));
      const props = boundProps();
      // The screen box each prop covers (all eight corners of its box, one finger-slack margin wider
      // on the floor): ground that projects inside it is on the prop, not empty ground.
      const covered = props.map((entry) => {
        const { bounds3d: b } = entry.anchor;
        const m = BOUND_PROP_TAP_MARGIN;
        const corners = [b.minX - m, b.maxX + m].flatMap((x) =>
          [b.minY, b.maxY].flatMap((y) => [b.minZ - m, b.maxZ + m].map((z) => rig.project(x, y, z))),
        );
        return {
          minX: Math.min(...corners.map((c) => c.x)),
          maxX: Math.max(...corners.map((c) => c.x)),
          minY: Math.min(...corners.map((c) => c.y)),
          maxY: Math.max(...corners.map((c) => c.y)),
        };
      });
      for (const entry of props) {
        let checked = 0;
        for (let step = 0; step < 24; step += 1) {
          const angle = (step / 24) * Math.PI * 2;
          const ground = {
            x: entry.anchor.position.x + Math.cos(angle) * GROUND_RING_METRES,
            z: entry.anchor.position.z + Math.sin(angle) * GROUND_RING_METRES,
          };
          const floor = scene.floorSpace;
          if (ground.x < floor.minWx || ground.x > floor.maxWx || ground.z < floor.minWz || ground.z > floor.maxWz) continue;
          if (props.some((other) => worldDistance(ground, other.anchor.position) < GROUND_RING_METRES - 1e-6)) continue;
          const screen = rig.project(ground.x, entry.anchor.bounds3d.minY, ground.z);
          if (screen.x < 0 || screen.x > rig.width || screen.y < 0 || screen.y > rig.height) continue;
          if (covered.some((box) => screen.x >= box.minX && screen.x <= box.maxX && screen.y >= box.minY && screen.y <= box.maxY)) continue;
          const hit = rig.tap(screen);
          if (hit?.kind !== 'point') continue;
          expect(
            boundPropAtPoint(highlighted, hit.point),
            `${label} ground ${angle.toFixed(2)} rad from ${entry.bindingId}`,
          ).toBeNull();
          checked += 1;
        }
        expect(checked, `ground samples around ${entry.bindingId}`).toBeGreaterThanOrEqual(6);
      }
      rig.stage.dispose();
    });
  }

  async function mountQ5() {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: ROOM,
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        a1Stage: 'a1_1',
        'quest.family_house': {
          questNumber: 5,
          heldItemId: 'item_water',
          scriptState: {
            scriptVersion: 4,
            step: 'q5WaterBig',
            headlessPhase: 'task',
            headlessBeats: [],
            heldItemId: 'item_water',
          },
        },
      },
    });
    const env = createTownTestEnv({ pack, initialSave: save });
    const wrapped = new WrappedAppTownEngine(env.townEngine, save);
    renderWithCoqui(
      { ...env.services, townEngine: wrapped },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await act(async () => {
      await Promise.resolve();
    });
    const ui = env.host.townStageFactory.creations[0]?.stage;
    expect(ui).toBeDefined();
    const step = () => {
      const flag = wrapped.exportSave().worldFlags['quest.family_house'];
      return (flag as { scriptState?: { step?: string } } | undefined)?.scriptState?.step;
    };
    const walks = () =>
      ui?.commands.filter((cmd) => cmd.type === 'walkTo' && cmd.actorId === 'player').length ?? 0;
    return { ui, step, walks };
  }

  it('off-floor picks walk and never advance Q5 (screen taps far left and right of the porch, 1280x800)', async () => {
    porchMode.value = 'floor';
    const rig = await buildRig(1280, 800);
    const { ui, step, walks } = await mountQ5();
    expect(step()).toBe('q5WaterBig');
    const scene = getTownScene(ROOM);
    if (scene === null) throw new Error('no scene');
    let tapped = 0;
    for (const screen of [
      { x: 100, y: 345 },
      { x: 1160, y: 445 },
    ]) {
      const hit = rig.tap(screen);
      if (hit?.kind !== 'point') throw new Error('expected a floor point');
      // The pick is well outside the room's floor layout.
      expect(hit.point.x < scene.floorSpace.minLx || hit.point.x > scene.floorSpace.maxLx).toBe(true);
      const before = walks();
      act(() => {
        ui?.emitTap({ kind: 'point', point: hit.point }, hit.point);
      });
      tapped += 1;
      expect(walks(), `screen (${String(screen.x)},${String(screen.y)}) walks`).toBe(before + 1);
      expect(step()).toBe('q5WaterBig');
    }
    expect(tapped).toBe(2);
    rig.stage.dispose();
  });

  it('the quest action fires from the projected taps (Q5: big planter middle, small planter top), and empty ground walks', async () => {
    porchMode.value = 'floor';
    const rig = await buildRig(393, 852);
    const scene = getTownScene(ROOM);
    if (scene === null) throw new Error('no scene');
    const { ui, step, walks } = await mountQ5();
    const props = boundProps();
    const big = props.find((entry) => entry.bindingId === 'plant_big_planter');
    const small = props.find((entry) => entry.bindingId === 'plant_small_pot_1');
    if (big === undefined || small === undefined) throw new Error('missing bound props');

    const bigHit = rig.tap(bodyPoint(rig, big.anchor, MIDDLE));
    if (bigHit?.kind !== 'point') throw new Error('expected a floor point');
    act(() => {
      ui?.emitTap({ kind: 'point', point: bigHit.point }, bigHit.point);
    });
    await waitFor(() => {
      expect(step()).toBe('q5TapSmall');
    });
    // The child walks up to the planter first (one walk), then waters it.
    expect(walks()).toBe(1);

    const smallHit = rig.tap(bodyPoint(rig, small.anchor, TOP));
    if (smallHit?.kind !== 'point') throw new Error('expected a floor point');
    act(() => {
      ui?.emitTap({ kind: 'point', point: smallHit.point }, smallHit.point);
    });
    await waitFor(() => {
      expect(step()).toBe('q5PickWater2');
    });
    expect(walks()).toBe(2);

    // Empty ground, well clear of every prop, walks.
    const clearHit = rig.tap(rig.project(1.2, 0, 1.6));
    if (clearHit?.kind !== 'point') throw new Error('expected a floor point');
    act(() => {
      ui?.emitTap({ kind: 'point', point: clearHit.point }, clearHit.point);
    });
    expect(walks()).toBe(3);
    rig.stage.dispose();
  });
});

describe('porch props: projected screen taps, interactive scene (the town-scenes flip)', () => {
  for (const viewport of VIEWPORTS) {
    const label = `${String(viewport.width)}x${String(viewport.height)}`;
    const mode: PorchMode = 'interactive';
    it(`${label}: the stage itself reports the prop on a base, middle or top tap`, async () => {
      porchMode.value = mode;
      const rig = await buildRig(viewport.width, viewport.height);
      const scene = getTownScene(ROOM);
      if (scene === null) throw new Error('no scene');
      const highlighted = snapshotFor('highlighted', worldPointToLayout(scene.floorSpace, scene.spawn));
      for (const entry of boundProps()) {
        expect(entry.anchor.interactive).toBe(true);
        expect(entry.anchor.touchAreaId).not.toBeNull();
        for (const fraction of [BASE, MIDDLE, TOP]) {
          const hit = rig.tap(bodyPoint(rig, entry.anchor, fraction));
          expect(hit, `${entry.bindingId} at ${String(fraction)}`).toEqual({
            kind: 'item',
            id: entry.stageId,
          });
          // The interim floor-tap path never claims an interactive prop.
          const floor = worldPointToLayout(scene.floorSpace, entry.anchor.position);
          expect(boundPropAtPoint(highlighted, floor)).toBeNull();
        }
      }
      rig.stage.dispose();
    });
  }
});

describe('porch props: authored scene smoke test (follows the scene\'s actual flags)', () => {
  it('acts through the floor-tap path if the authored props are not interactive, through item taps if they are', async () => {
    porchMode.value = 'authored';
    const rig = await buildRig(393, 852);
    const scene = getTownScene(ROOM);
    if (scene === null) throw new Error('no scene');
    const highlighted = snapshotFor('highlighted', worldPointToLayout(scene.floorSpace, scene.spawn));
    for (const entry of boundProps()) {
      for (const fraction of [BASE, MIDDLE, TOP]) {
        const hit = rig.tap(bodyPoint(rig, entry.anchor, fraction));
        if (entry.anchor.interactive) {
          expect(hit, `${entry.bindingId} interactive`).toEqual({ kind: 'item', id: entry.stageId });
        } else {
          expect(hit?.kind).toBe('point');
          if (hit?.kind !== 'point') continue;
          expect(boundPropAtPoint(highlighted, hit.point), `${entry.bindingId} floor`).toBe(entry.stageId);
        }
      }
    }
    rig.stage.dispose();
  });
});
