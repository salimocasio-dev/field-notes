// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import {
  buildSceneFromDescriptor,
  createTownStageFactory,
  DisposableRegistry,
  HITBOX_LAYER,
  OcclusionManager,
  suggestCornerForPlayer,
  type TownRoomCorner,
} from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

describe('4-corner diorama camera, hysteresis, orbit lock, and active occlusion', () => {
  it('places the camera in 4 distinct quadrants and hides front-facing cutaway walls per corner', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    const expected: Record<
      TownRoomCorner,
      { signX: number; signZ: number; hidden: string[]; visible: string[] }
    > = {
      se: { signX: 1, signZ: 1, hidden: ['south', 'east'], visible: ['north', 'west'] },
      sw: { signX: -1, signZ: 1, hidden: ['south', 'west'], visible: ['north', 'east'] },
      nw: { signX: -1, signZ: -1, hidden: ['north', 'west'], visible: ['south', 'east'] },
      ne: { signX: 1, signZ: -1, hidden: ['north', 'east'], visible: ['south', 'west'] },
    };

    for (const corner of ['se', 'sw', 'nw', 'ne'] as const) {
      stage.setCorner(corner);
      const cam = stage.getCameraState();
      const spec = expected[corner];
      expect(Math.sign(cam.position.x - cam.target.x)).toBe(spec.signX);
      expect(Math.sign(cam.position.z - cam.target.z)).toBe(spec.signZ);

      const occ = stage.getOcclusionState();
      expect([...occ.hiddenWalls].sort()).toEqual([...spec.hidden].sort());
      expect([...occ.visibleWalls].sort()).toEqual([...spec.visible].sort());
    }

    stage.dispose();
  });

  it('supports 2 zoom steps and portrait framing boost', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    // Zoom step 2 (close/follow) vs Zoom step 1 (overview)
    const camClose = stage.getCameraState();
    expect(camClose.zoomStep).toBe(2);
    const closeDist = Math.hypot(
      camClose.position.x - camClose.target.x,
      camClose.position.y - camClose.target.y,
      camClose.position.z - camClose.target.z,
    );

    stage.setZoomStep(1);
    const camOverview = stage.getCameraState();
    expect(camOverview.zoomStep).toBe(1);
    const overviewDist = Math.hypot(
      camOverview.position.x - camOverview.target.x,
      camOverview.position.y - camOverview.target.y,
      camOverview.position.z - camOverview.target.z,
    );
    expect(overviewDist).toBeGreaterThan(closeDist);

    // Portrait framing pulls camera back for narrow aspect ratio
    stage.resize({ width: 390, height: 844, devicePixelRatio: 2 });
    const camPortrait = stage.getCameraState();
    const portraitDist = Math.hypot(
      camPortrait.position.x - camPortrait.target.x,
      camPortrait.position.y - camPortrait.target.y,
      camPortrait.position.z - camPortrait.target.z,
    );
    expect(portraitDist).toBeGreaterThan(overviewDist);

    stage.dispose();
  });

  it('prevents center dead-zone flicker, applies quarter-turn fade, and supports smooth_turn mode', async () => {
    const bounds = { minX: -3, maxX: 3, minZ: -3, maxZ: 3 };
    // Inside center dead-zone (|nx| < 0.42, |nz| < 0.42) -> stays in current corner
    expect(suggestCornerForPlayer(0.8, 0.8, bounds, 'se')).toBe('se');
    expect(suggestCornerForPlayer(-0.8, -0.8, bounds, 'se')).toBe('se');
    // Crossing threshold (nx >= 0.52) -> switches to sw, then hysteresis keeps sw at nx = 0.2
    expect(suggestCornerForPlayer(1.8, 0, bounds, 'se')).toBe('sw');
    expect(suggestCornerForPlayer(0.6, 0, bounds, 'sw')).toBe('sw');

    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
      turnMode: 'quarter_turn_fade',
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ reducedMotion: false }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    // 2-phase quarter-turn fade dips fadeOpacity/opacity/exposure while staying on old corner,
    // snaps to SW at midpoint (75ms), then restores to 1 / 1.04
    const canvas = mount.querySelector('canvas');
    expect(canvas).not.toBeNull();
    stage.setCorner('sw');
    stage.stepFrameForTest(40);
    const phase1 = stage.getCameraState();
    expect(phase1.fadeOpacity).toBeLessThan(1);
    expect(Number(canvas?.style.opacity)).toBeLessThan(1);
    expect(mock.getAdapter()?.toneMappingExposure ?? 0).toBeLessThan(1.04);
    expect(Math.sign(phase1.position.x - phase1.target.x)).toBe(1); // still on SE side during fade-down

    stage.stepFrameForTest(90); // past 75ms midpoint -> snaps corner to SW while fading up
    const phase2 = stage.getCameraState();
    expect(Math.sign(phase2.position.x - phase2.target.x)).toBe(-1); // snapped to SW side

    let now = 90;
    for (let i = 0; i < 10; i += 1) {
      now += 20;
      stage.stepFrameForTest(now);
    }
    expect(stage.getCameraState().fadeOpacity).toBe(1);
    expect(canvas?.style.opacity).toBe('1');
    expect(mock.getAdapter()?.toneMappingExposure).toBeCloseTo(1.04, 3);

    // Smooth-turn mode interpolates yaw without fade dip or exposure drop
    stage.setTurnMode('smooth_turn');
    stage.setCorner('nw');
    const midState = stage.getCameraState();
    expect(midState.fadeOpacity).toBe(1);
    expect(canvas?.style.opacity).toBe('1');
    expect(mock.getAdapter()?.toneMappingExposure).toBeCloseTo(1.04, 3);
    now += 32;
    stage.stepFrameForTest(now);
    const interpState = stage.getCameraState();
    expect(interpState.fadeOpacity).toBe(1);
    expect(interpState.yawRadians).not.toBeCloseTo(-Math.PI / 4, 2);

    // Under reducedMotion: true, quarter-turn fade keeps fadeOpacity === 1 and exposure === 1.04
    stage.setTurnMode('quarter_turn_fade');
    stage.apply(makeTestSnapshot({ reducedMotion: true }));
    stage.setCorner('ne');
    expect(stage.getCameraState().fadeOpacity).toBe(1);
    expect(canvas?.style.opacity).toBe('1');
    expect(mock.getAdapter()?.toneMappingExposure).toBeCloseTo(1.04, 3);

    stage.dispose();
  });

  it('orbits by default, clamps drag, resets on room change, and honors the orbit lock', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    const canvas = mount.querySelector('canvas');
    expect(canvas).not.toBeNull();
    const before = stage.getCameraState();
    expect(before.freeOrbitEnabled).toBe(true);
    let taps = 0;
    stage.subscribe((event) => { if (event.type === 'tap') taps += 1; });
    const drag = (clientX: number, clientY: number): void => {
      canvas?.dispatchEvent(new MouseEvent('pointerdown', { clientX: 100, clientY: 100 }));
      window.dispatchEvent(new MouseEvent('pointermove', { clientX, clientY }));
      window.dispatchEvent(new MouseEvent('pointerup', { clientX, clientY }));
    };
    drag(180, 120);
    const after = stage.getCameraState();
    expect(after.orbitYawOffset).toBeCloseTo(-0.36);
    expect(after.orbitPitchOffset).toBeCloseTo(0.06);
    expect(after.position.x).not.toBeCloseTo(before.position.x);
    expect(after.position.y).not.toBeCloseTo(before.position.y);
    drag(900, 900);
    expect(stage.getCameraState()).toMatchObject({ orbitYawOffset: -0.65, orbitPitchOffset: 0.35 });
    drag(-800, -800);
    expect(stage.getCameraState()).toMatchObject({ orbitYawOffset: 0.65, orbitPitchOffset: -0.25 });
    expect(taps).toBe(0);

    stage.apply(makeTestSnapshot({ sceneId: 'another', reducedMotion: true }));
    await flushMicrotasks();
    expect(stage.getCameraState()).toMatchObject({ orbitYawOffset: 0, orbitPitchOffset: 0 });
    stage.setFreeOrbitEnabled(false);
    drag(180, 120);
    expect(stage.getCameraState()).toMatchObject({ orbitYawOffset: 0, orbitPitchOffset: 0 });

    stage.dispose();
  });

  it('fades tall foreground props occluding the camera-to-player ray and restores opacity when clear', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        reducedMotion: true,
        actors: [
          {
            id: 'player',
            kind: 'player',
            // Behind tall_pillar (at x: 1.2, z: 1.2) from SE camera (+X, +Z)
            position: { x: 108, y: 268 },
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
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    await flushMicrotasks();

    stage.setCorner('se');
    // Move player directly behind tall_pillar (world x=0.4, z=0.4) along SE ray
    stage.send({
      type: 'walkTo',
      requestId: 'behind-pillar',
      actorId: 'player',
      to: { x: 118, y: 294 },
    });

    const fadedMat = Array.from(mock.stats.activeMaterials).find(
      (m) => m.transparent && m.opacity < 0.32 && m.opacity > 0,
    );
    expect(fadedMat).toBeDefined();
    expect(fadedMat?.opacity).toBeCloseTo(0.28, 2);

    // Switch to NW corner so tall_pillar is behind the player instead of blocking camera ray
    stage.setCorner('nw');
    expect(fadedMat?.opacity).toBe(1);

    stage.dispose();
  });

  it('hides foreground south doorway visuals when south wall is cut away while keeping Layer-1 doorway picking working', async () => {
    const southExitDoorway = {
      id: 'south_exit',
      targetKind: 'townMap' as const,
      targetRoomId: null,
      direction: 'exit' as const,
      labelKey: null,
      position: { x: 0, y: 0, z: 2.9 },
      rotationY: 0,
      walkTo: { x: 0, y: 0, z: 2.1 },
      arrival: { x: 0, y: 0, z: 2.1 },
      hitBox: { minX: -0.6, minY: 0, minZ: 2.75, maxX: 0.6, maxY: 2.1, maxZ: 3.05 },
    };

    // 1. Unit check: doorway visualGroup hides on SE/SW and reappears on NW/NE
    const base = makeTestSceneDescriptor('south_doorway_test');
    const descriptor = {
      ...base,
      doorways: [southExitDoorway],
    };
    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);
    const doorEntry = built.doorwaysById.get('south_exit');
    expect(doorEntry).toBeDefined();
    expect(doorEntry?.wallSide).toBe('south');
    expect(doorEntry?.hitProxy.layers.isEnabled(HITBOX_LAYER)).toBe(true);

    const occ = new OcclusionManager();
    occ.configureRoom({ x: 0, y: 0, z: 0 }, built.cutawayWalls, built.occludableProps, built.doorwayWallVisuals);
    const cam = new THREE.PerspectiveCamera(44, 1.33, 0.1, 100);

    cam.position.set(6, 5, 6); // SE
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(doorEntry?.visualGroup.visible).toBe(false);

    cam.position.set(-6, 5, 6); // SW
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(doorEntry?.visualGroup.visible).toBe(false);

    cam.position.set(-6, 5, -6); // NW
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(doorEntry?.visualGroup.visible).toBe(true);

    cam.position.set(6, 5, -6); // NE
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(doorEntry?.visualGroup.visible).toBe(true);

    occ.dispose();
    reg.disposeAll();

    // 2. Stage integration: south_exit remains 100% pickable from every corner including SE and SW
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => ({
        ...makeTestSceneDescriptor(id),
        props: [],
        doorways: [southExitDoorway],
      }),
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({
        reducedMotion: true,
        doorways: [{ id: 'south_exit', open: false, highlighted: false }],
      }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    stage.setZoomStep(1);

    for (const corner of ['se', 'sw', 'nw', 'ne'] as const) {
      stage.setCorner(corner);
      const proj = stage.projectTargetToScreen({ kind: 'doorway', id: 'south_exit' });
      expect(proj).not.toBeNull();
      if (proj) {
        expect(stage.pickTargetAtScreenPos(proj.x, proj.y)).toEqual({
          kind: 'doorway',
          id: 'south_exit',
        });
      }
    }
    stage.dispose();
  });

  it('keeps outdoor south exit doorway visuals visible at default SE camera when no south cutaway wall exists', () => {
    const southExitDoorway = {
      id: 'outdoor_south_exit',
      targetKind: 'townMap' as const,
      targetRoomId: null,
      direction: 'exit' as const,
      labelKey: null,
      position: { x: 0, y: 0, z: 2.9 },
      rotationY: 0,
      walkTo: { x: 0, y: 0, z: 2.1 },
      arrival: { x: 0, y: 0, z: 2.1 },
      hitBox: { minX: -0.6, minY: 0, minZ: 2.75, maxX: 0.6, maxY: 2.1, maxZ: 3.05 },
    };

    const base = makeTestSceneDescriptor('outdoor_patio');
    const outdoorDescriptor = {
      ...base,
      shell: {
        ...base.shell,
        kind: 'outdoor' as const,
        outdoorKind: 'plaza' as const,
        atmosphere: 'courtyard_sunlight' as const,
      },
      doorways: [southExitDoorway],
    };

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(outdoorDescriptor, () => null, reg);
    expect(built.cutawayWalls.some((w) => w.side === 'south')).toBe(false);

    const doorEntry = built.doorwaysById.get('outdoor_south_exit');
    expect(doorEntry).toBeDefined();

    const occ = new OcclusionManager();
    occ.configureRoom({ x: 0, y: 0, z: 0 }, built.cutawayWalls, built.occludableProps, built.doorwayWallVisuals);
    const cam = new THREE.PerspectiveCamera(44, 1.33, 0.1, 100);

    cam.position.set(6, 5, 6); // default SE
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(doorEntry?.visualGroup.visible).toBe(true);

    cam.position.set(-6, 5, 6); // SW
    occ.update(cam, { x: 0, y: 0, z: 1.6 });
    expect(doorEntry?.visualGroup.visible).toBe(true);

    occ.dispose();
    reg.disposeAll();
  });
});
