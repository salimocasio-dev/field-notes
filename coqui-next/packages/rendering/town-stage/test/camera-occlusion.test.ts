// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  createTownStageFactory,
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

  it('disables free orbit by default and enables bounded drag only when setFreeOrbitEnabled(true)', async () => {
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
    expect(stage.getCameraState().freeOrbitEnabled).toBe(false);

    // Drag with freeOrbitEnabled = false does not mutate orbit offsets
    canvas?.dispatchEvent(new MouseEvent('pointerdown', { clientX: 100, clientY: 100 }));
    window.dispatchEvent(new MouseEvent('pointermove', { clientX: 180, clientY: 120 }));
    window.dispatchEvent(new MouseEvent('pointerup', { clientX: 180, clientY: 120 }));
    expect(stage.getCameraState().orbitYawOffset).toBe(0);

    // Enable free orbit and drag again
    stage.setFreeOrbitEnabled(true);
    canvas?.dispatchEvent(new MouseEvent('pointerdown', { clientX: 100, clientY: 100 }));
    window.dispatchEvent(new MouseEvent('pointermove', { clientX: 180, clientY: 120 }));
    window.dispatchEvent(new MouseEvent('pointerup', { clientX: 180, clientY: 120 }));
    expect(stage.getCameraState().orbitYawOffset).not.toBe(0);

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
});
