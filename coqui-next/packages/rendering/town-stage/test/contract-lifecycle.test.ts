// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownStageEvent,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import { createTownStageFactory } from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

describe('ThreeTownStage contract lifecycle', () => {
  it('validates snapshots and emits ready on create() and scene switch apply()', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const invalidSnapshot = makeTestSnapshot({ sceneId: '' });
    await expect(
      factory.create(mount, {
        initial: invalidSnapshot,
        viewport: DEFAULT_VIEWPORT,
        quality: MOBILE_TOWN_STAGE_QUALITY,
        assets: (id) => `/models/${id}.glb`,
      }),
    ).rejects.toThrow(/empty sceneId/);

    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'test_living' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => {
      events.push(e);
    });
    await flushMicrotasks();

    expect(events).toContainEqual({ type: 'ready', sceneId: 'test_living' });
    expect(() => {
      stage.apply(makeTestSnapshot({ sceneId: '' }));
    }).toThrow(/empty sceneId/);

    stage.apply(makeTestSnapshot({ sceneId: 'test_kitchen' }));
    await flushMicrotasks();
    expect(events).toContainEqual({ type: 'ready', sceneId: 'test_kitchen' });

    stage.dispose();
  });

  it('guarantees one reply for all 5 commands and rejects unknownActor, unknownTarget, unreachable, and disposed', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => {
      events.push(e);
    });
    await flushMicrotasks();
    events.length = 0;

    // 1. turnTo, focusCamera, playAnimation, pulse -> completed
    stage.send({ type: 'turnTo', requestId: 'r1', actorId: 'player', target: { kind: 'item', id: 'sofa' } });
    stage.send({ type: 'focusCamera', requestId: 'r2', target: { kind: 'doorway', id: 'door_to_kitchen' } });
    stage.send({ type: 'playAnimation', requestId: 'r3', actorId: 'player', animation: 'wave' });
    stage.send({ type: 'pulse', requestId: 'r4', target: { kind: 'point', point: { x: 108, y: 281 } } });

    expect(events).toEqual([
      { type: 'completed', requestId: 'r1' },
      { type: 'completed', requestId: 'r2' },
      { type: 'completed', requestId: 'r3' },
      { type: 'completed', requestId: 'r4' },
    ]);

    events.length = 0;

    // 2. walkTo completes across stepped frames
    stage.send({ type: 'walkTo', requestId: 'walk-ok', actorId: 'player', to: { x: 120, y: 281 } });
    for (let ms = 16; ms <= 800; ms += 16) {
      stage.stepFrameForTest(ms);
    }
    expect(events.filter((e) => 'requestId' in e && e.requestId === 'walk-ok')).toEqual([
      { type: 'completed', requestId: 'walk-ok' },
    ]);

    // 3. Rejections: unknownActor, unknownTarget, unreachable
    events.length = 0;
    stage.send({ type: 'playAnimation', requestId: 'bad-actor', actorId: 'ghost', animation: 'talk' });
    stage.send({ type: 'focusCamera', requestId: 'bad-target', target: { kind: 'item', id: 'missing' } });
    stage.send({ type: 'turnTo', requestId: 'bad-point', actorId: 'player', target: { kind: 'point', point: { x: NaN, y: 0 } } });
    stage.send({ type: 'walkTo', requestId: 'bad-walk', actorId: 'player', to: { x: 108, y: 243 } }); // inside obstacle

    expect(events).toEqual([
      { type: 'rejected', requestId: 'bad-actor', reason: 'unknownActor' },
      { type: 'rejected', requestId: 'bad-target', reason: 'unknownTarget' },
      { type: 'rejected', requestId: 'bad-point', reason: 'unknownTarget' },
      { type: 'rejected', requestId: 'bad-walk', reason: 'unreachable' },
    ]);

    // 4. In-flight walkTo rejected with disposed on dispose(), and post-dispose commands rejected with disposed
    events.length = 0;
    stage.send({ type: 'walkTo', requestId: 'walk-inflight', actorId: 'player', to: { x: 60, y: 320 } });
    stage.dispose();
    stage.send({ type: 'pulse', requestId: 'after-dispose', target: { kind: 'actor', id: 'player' } });

    expect(events).toContainEqual({ type: 'rejected', requestId: 'walk-inflight', reason: 'disposed' });
    expect(events).toContainEqual({ type: 'rejected', requestId: 'after-dispose', reason: 'disposed' });
  });

  it('emits sceneMissing when sceneResolver returns null and webglUnavailable when WebGL2 is absent', async () => {
    const mock = createMockRendererHandle();
    const missingFactory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: () => null,
    });
    const mount1 = document.createElement('div');
    const missingStage = await missingFactory.create(mount1, {
      initial: makeTestSnapshot({ sceneId: 'unknown_room' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    const missingEvents: TownStageEvent[] = [];
    missingStage.subscribe((e) => missingEvents.push(e));
    await flushMicrotasks();
    expect(missingEvents.some((e) => e.type === 'error' && e.code === 'sceneMissing')).toBe(true);
    missingStage.dispose();

    // No createRenderer in jsdom -> WebGL2 unavailable error emitted cleanly without crashing
    const noGlFactory = createTownStageFactory({
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount2 = document.createElement('div');
    const noGlStage = await noGlFactory.create(mount2, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });
    const noGlEvents: TownStageEvent[] = [];
    noGlStage.subscribe((e) => noGlEvents.push(e));
    await flushMicrotasks();
    expect(noGlEvents.some((e) => e.type === 'error' && e.code === 'webglUnavailable')).toBe(true);
    noGlStage.dispose();
  });

  it('handles setActive(false), resize(), and webglcontextlost / webglcontextrestored events', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => {
      events.push(e);
    });
    await flushMicrotasks();

    stage.setActive(false);
    const rendersBeforeInactive = mock.stats.renderCount;
    stage.resize({ width: 390, height: 844, devicePixelRatio: 3 });
    expect(stage.getStats().pixelRatio).toBe(1.5);
    expect(mock.stats.renderCount).toBe(rendersBeforeInactive);

    stage.apply(makeTestSnapshot({ timeBlock: 'afternoon' }));
    expect(mock.stats.renderCount).toBe(rendersBeforeInactive);

    stage.setActive(true);
    expect(mock.stats.renderCount).toBe(rendersBeforeInactive + 1);

    const canvas = mount.querySelector('canvas');
    expect(canvas).not.toBeNull();
    mock.stats.contextLost = true;
    canvas?.dispatchEvent(new Event('webglcontextlost', { cancelable: true }));
    expect(events).toContainEqual({ type: 'contextLost' });
    expect(stage.getStats().contextLostCount).toBe(1);

    mock.stats.contextLost = false;
    canvas?.dispatchEvent(new Event('webglcontextrestored'));
    expect(events).toContainEqual({ type: 'contextRestored' });

    stage.dispose();
    expect(mock.stats.forceContextLostCalled).toBe(true);
  });

  it('discards superseded async scene loads (A -> B -> C) and reconciles same-scene apply() arriving mid-preload', async () => {
    const mock = createMockRendererHandle();
    const deferredByAsset = new Map<string, () => void>();

    const makeBoxGltf = (): GLTF => {
      const scene = new THREE.Group();
      scene.add(new THREE.Mesh(new THREE.BoxGeometry(0.4, 0.4, 0.4), new THREE.MeshStandardMaterial()));
      return {
        scene,
        scenes: [scene],
        animations: [],
        cameras: [],
        asset: { version: '2.0' },
        userData: {},
      } as unknown as GLTF;
    };

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => {
        const desc = makeTestSceneDescriptor(id);
        if (id === 'room_a') return desc;
        return {
          ...desc,
          props: [
            {
              ...desc.props[0],
              id: `prop_${id}`,
              itemId: `prop_${id}`,
              touchAreaId: null,
              modelId: `glb_${id}`,
              displayKind: 'glb',
              position: { x: 0, y: 0, z: 0 },
              rotationY: 0,
              bounds3d: { minX: -0.3, minY: 0, minZ: -0.3, maxX: 0.3, maxY: 0.6, maxZ: 0.3 },
              hitBox: { minX: -0.3, minY: 0, minZ: -0.3, maxX: 0.3, maxY: 0.7, maxZ: 0.3 },
              walkTo: null,
              faceTarget: { x: 0, y: 0.3, z: 0 },
              interactive: true,
            },
          ],
          doorways: desc.doorways,
        };
      },
      loadGltf: (url) =>
        new Promise<GLTF>((resolve) => {
          const match = /glb_(room_[a-z]+)/.exec(url);
          const key = match ? match[1] : url;
          if (key === 'room_b') {
            deferredByAsset.set(key, () => {
              resolve(makeBoxGltf());
            });
            return;
          }
          resolve(makeBoxGltf());
        }),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'room_a' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    const events: TownStageEvent[] = [];
    stage.subscribe((e) => events.push(e));
    await flushMicrotasks();
    events.length = 0;

    // A -> B (blocked on glb_room_b) -> C (resolves cleanly)
    stage.apply(makeTestSnapshot({ sceneId: 'room_b' }));
    stage.apply(makeTestSnapshot({ sceneId: 'room_c' }));
    await flushMicrotasks();
    await flushMicrotasks();

    // Now unblock stale B preload
    deferredByAsset.get('room_b')?.();
    await flushMicrotasks();
    await flushMicrotasks();

    expect(stage.getStats().currentSceneId).toBe('room_c');
    expect(stage.getStats().roomSwitches).toBe(1);
    const readyScenes = events.filter((e) => e.type === 'ready').map((e) => e.sceneId);
    expect(readyScenes).toEqual(['room_c']);

    // Now switch C -> room_b (deferred) and apply same-scene room_b update mid-preload
    events.length = 0;
    stage.apply(makeTestSnapshot({ sceneId: 'room_b' }));
    stage.apply(
      makeTestSnapshot({
        sceneId: 'room_b',
        doorways: [{ id: 'door_to_kitchen', open: true, highlighted: true }],
      }),
    );
    deferredByAsset.get('room_b')?.();
    await flushMicrotasks();
    await flushMicrotasks();

    expect(stage.getStats().currentSceneId).toBe('room_b');
    expect(events.filter((e) => e.type === 'ready').map((e) => e.sceneId)).toEqual(['room_b']);

    // Verify doorway highlight/open from mid-preload same-scene apply() took effect cleanly
    const openDoorwayHighlighted = Array.from(mock.stats.activeMaterials).some(
      (mat) =>
        mat instanceof THREE.MeshStandardMaterial &&
        mat.emissiveIntensity > 0.1 &&
        mat.emissive.r + mat.emissive.g + mat.emissive.b > 0.05,
    );
    expect(openDoorwayHighlighted).toBe(true);

    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
  });

  it('rejects mid-walk actor removal once and settles active walks on reducedMotion or matchMedia change', async () => {
    const mock = createMockRendererHandle();
    const mediaListeners = new Set<() => void>();
    let systemReduced = false;
    const origMatchMediaDescriptor = Object.getOwnPropertyDescriptor(window, 'matchMedia');
    Object.defineProperty(window, 'matchMedia', {
      configurable: true,
      writable: true,
      value: (query: string) => ({
        matches: query.includes('prefers-reduced-motion') ? systemReduced : false,
        media: query,
        onchange: null,
        addEventListener: (_type: string, fn: () => void) => {
          mediaListeners.add(fn);
        },
        removeEventListener: (_type: string, fn: () => void) => {
          mediaListeners.delete(fn);
        },
        dispatchEvent: () => true,
      }),
    });

    try {
      const factory = createTownStageFactory({
        createRenderer: mock.createRenderer,
        sceneResolver: (id) => makeTestSceneDescriptor(id),
      });
      const mount = document.createElement('div');
      const stage = await factory.create(mount, {
        initial: makeTestSnapshot({ reducedMotion: false }),
        viewport: DEFAULT_VIEWPORT,
        quality: MOBILE_TOWN_STAGE_QUALITY,
        assets: (id) => id,
      });
      const events: TownStageEvent[] = [];
      const allEvents: TownStageEvent[] = [];
      stage.subscribe((e) => {
        events.push(e);
        allEvents.push(e);
      });
      await flushMicrotasks();
      events.length = 0;

      // 1. Mid-walk actor removal emits rejected:unreachable once and not again on dispose
      stage.send({ type: 'walkTo', requestId: 'npc-walk', actorId: 'mama', to: { x: 140, y: 280 } });
      stage.stepFrameForTest(32);
      const baseSnap = makeTestSnapshot({ reducedMotion: false });
      stage.apply({
        ...baseSnap,
        actors: baseSnap.actors.filter((a) => a.id !== 'mama'),
      });
      expect(events.filter((e) => 'requestId' in e && e.requestId === 'npc-walk')).toEqual([
        { type: 'rejected', requestId: 'npc-walk', reason: 'unreachable' },
      ]);

      // 2. Enabling reducedMotion via apply() settles active walk with completed exactly once
      events.length = 0;
      stage.send({ type: 'walkTo', requestId: 'p-walk-1', actorId: 'player', to: { x: 150, y: 290 } });
      stage.stepFrameForTest(48);
      stage.apply({
        ...baseSnap,
        actors: baseSnap.actors.filter((a) => a.id !== 'mama'),
        reducedMotion: true,
      });
      expect(events.filter((e) => 'requestId' in e && e.requestId === 'p-walk-1')).toEqual([
        { type: 'completed', requestId: 'p-walk-1' },
      ]);

      // 3. Re-enable motion, start walk, then toggle OS matchMedia reduce -> settles cleanly
      stage.apply({
        ...baseSnap,
        actors: baseSnap.actors.filter((a) => a.id !== 'mama'),
        reducedMotion: false,
      });
      events.length = 0;
      stage.send({ type: 'walkTo', requestId: 'p-walk-2', actorId: 'player', to: { x: 90, y: 270 } });
      stage.stepFrameForTest(64);
      systemReduced = true;
      for (const listener of [...mediaListeners]) {
        listener();
      }
      expect(events.filter((e) => 'requestId' in e && e.requestId === 'p-walk-2')).toEqual([
        { type: 'completed', requestId: 'p-walk-2' },
      ]);

      stage.dispose();
      expect(allEvents.filter((e) => 'requestId' in e && e.requestId === 'npc-walk').length).toBe(1);
      expect(events.filter((e) => 'requestId' in e && e.requestId === 'p-walk-2').length).toBe(1);
      expect(mediaListeners.size).toBe(0);
    } finally {
      if (origMatchMediaDescriptor) {
        Object.defineProperty(window, 'matchMedia', origMatchMediaDescriptor);
      }
    }
  });

  it('queues initial assetLoadFailed, restores omitted items/doorways, and honors mobile antialias defaults', async () => {
    // 1. Initial assetLoadFailed is queued and delivered on subscribe()
    const mockFail = createMockRendererHandle();
    const failFactory = createTownStageFactory({
      createRenderer: mockFail.createRenderer,
      sceneResolver: (id) => ({
        ...makeTestSceneDescriptor(id),
        npcs: [
          {
            id: 'mama',
            npcId: 'mama',
            bodyModelId: 'missing_mama_body',
            hairModelId: null,
            hairTokenId: 'hair_dark_brown',
            position: { x: -1, y: 0, z: -1 },
            rotationY: 0,
            walkTo: { x: -1, y: 0, z: 0 },
            spotId: 's',
            interactive: true,
          },
        ],
      }),
      loadGltf: () => Promise.reject(new Error('network error')),
    });
    const mount1 = document.createElement('div');
    const stageFail = await failFactory.create(mount1, {
      initial: makeTestSnapshot(),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    expect(mockFail.stats.lastAntialiasOption).toBe(false);
    const startupEvents: TownStageEvent[] = [];
    stageFail.subscribe((e) => startupEvents.push(e));
    await flushMicrotasks();
    expect(startupEvents.some((e) => e.type === 'error' && e.code === 'assetLoadFailed')).toBe(true);
    expect(startupEvents.some((e) => e.type === 'ready')).toBe(true);
    stageFail.dispose();

    // 2. Omitted items/doorways reset back to authored defaults + maxPixelRatio > 1.5 enables antialias
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount2 = document.createElement('div');
    const stage = await factory.create(mount2, {
      initial: makeTestSnapshot({ reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: { maxPixelRatio: 2, shadows: false, floatEnvironmentMaps: false },
      assets: (id) => id,
    });
    expect(mock.stats.lastAntialiasOption).toBe(true);

    stage.setCorner('sw');
    stage.setZoomStep(1);
    stage.apply(
      makeTestSnapshot({
        reducedMotion: true,
        items: [{ id: 'sofa', position: { x: 50, y: 330 }, state: 'hidden' }],
        doorways: [{ id: 'door_to_kitchen', open: true, highlighted: true }],
      }),
    );
    const activeEmissiveMat = Array.from(mock.stats.activeMaterials).find(
      (m): m is THREE.MeshStandardMaterial =>
        m instanceof THREE.MeshStandardMaterial && Math.abs(m.emissiveIntensity - 0.45) < 0.01,
    );
    expect(activeEmissiveMat).toBeDefined();
    expect(
      (activeEmissiveMat?.emissive.r ?? 0) +
        (activeEmissiveMat?.emissive.g ?? 0) +
        (activeEmissiveMat?.emissive.b ?? 0),
    ).toBeGreaterThan(0.05);

    const hiddenSofaProj = stage.projectTargetToScreen({ kind: 'item', id: 'sofa' });
    expect(hiddenSofaProj).not.toBeNull();
    if (hiddenSofaProj) {
      expect(stage.pickTargetAtScreenPos(hiddenSofaProj.x, hiddenSofaProj.y)?.kind).not.toBe('item');
    }

    // Next apply omits both -> item returns visible and pickable at authored pos, doorway resets emissiveIntensity to 0
    stage.apply(makeTestSnapshot({ reducedMotion: true, items: [], doorways: [] }));
    expect(activeEmissiveMat?.emissiveIntensity).toBe(0);
    const restoredSofaProj = stage.projectTargetToScreen({ kind: 'item', id: 'sofa' });
    expect(restoredSofaProj).not.toBeNull();
    if (restoredSofaProj) {
      expect(stage.pickTargetAtScreenPos(restoredSofaProj.x, restoredSofaProj.y)).toEqual({
        kind: 'item',
        id: 'sofa',
      });
    }
    stage.dispose();
  });

  it('rejects walkTo sent during async room switch preload with unreachable once', async () => {
    const mock = createMockRendererHandle();
    const roomBResolver: { fn: (() => void) | null } = { fn: null };
    const makeBoxGltf = (): GLTF => {
      const scene = new THREE.Group();
      scene.add(new THREE.Mesh(new THREE.BoxGeometry(0.4, 0.4, 0.4), new THREE.MeshStandardMaterial()));
      return {
        scene,
        scenes: [scene],
        animations: [],
        cameras: [],
        asset: { version: '2.0' },
        userData: {},
      } as unknown as GLTF;
    };

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => {
        const base = makeTestSceneDescriptor(id);
        if (id === 'room_a') return base;
        return {
          ...base,
          props: [
            {
              id: 'b_prop',
              touchAreaId: null,
              itemId: 'b_prop',
              modelId: 'glb_b_only',
              displayKind: 'glb',
              position: { x: 0, y: 0, z: 0 },
              rotationY: 0,
              bounds3d: { minX: -0.3, minY: 0, minZ: -0.3, maxX: 0.3, maxY: 0.6, maxZ: 0.3 },
              hitBox: { minX: -0.3, minY: 0, minZ: -0.3, maxX: 0.3, maxY: 0.7, maxZ: 0.3 },
              walkTo: null,
              faceTarget: { x: 0, y: 0.3, z: 0 },
              interactive: true,
            },
          ],
        };
      },
      loadGltf: (url) =>
        new Promise<GLTF>((resolve) => {
          if (url.includes('glb_b_only')) {
            roomBResolver.fn = () => {
              resolve(makeBoxGltf());
            };
            return;
          }
          resolve(makeBoxGltf());
        }),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'room_a' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    const events: TownStageEvent[] = [];
    stage.subscribe((e) => events.push(e));
    await flushMicrotasks();
    events.length = 0;

    stage.apply(makeTestSnapshot({ sceneId: 'room_b' }));
    stage.send({ type: 'walkTo', requestId: 'mid-load-walk', actorId: 'player', to: { x: 120, y: 280 } });

    roomBResolver.fn?.();
    await flushMicrotasks();
    await flushMicrotasks();

    expect(events.filter((e) => 'requestId' in e && e.requestId === 'mid-load-walk')).toEqual([
      { type: 'rejected', requestId: 'mid-load-walk', reason: 'unreachable' },
    ]);
    stage.dispose();
  });

  it('caches failed actor GLBs so repeated apply() calls do not retry 404 assets until a new valid asset arrives', async () => {
    const mock = createMockRendererHandle();
    const loadAttempts = new Map<string, number>();

    const makeRigGltf = (): GLTF => {
      const root = new THREE.Group();
      const hips = new THREE.Bone();
      hips.name = 'Hips';
      const head = new THREE.Bone();
      head.name = 'Head';
      hips.add(head);
      const geo = new THREE.BoxGeometry(0.3, 1.0, 0.2);
      const mesh = new THREE.Mesh(geo, new THREE.MeshStandardMaterial());
      root.add(hips, mesh);
      return {
        scene: root,
        scenes: [root],
        animations: [],
        cameras: [],
        asset: { version: '2.0' },
        userData: {},
      } as unknown as GLTF;
    };

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
      loadGltf: (url) => {
        loadAttempts.set(url, (loadAttempts.get(url) ?? 0) + 1);
        if (url.includes('hair_404')) {
          return Promise.reject(new Error('404 Not Found'));
        }
        return Promise.resolve(makeRigGltf());
      },
    });

    const baseSnap = makeTestSnapshot();
    const playerBase = baseSnap.actors[0];
    if (!playerBase?.appearance) {
      throw new Error('Expected test player appearance');
    }
    const failingHairSnap = {
      ...baseSnap,
      actors: [
        {
          ...playerBase,
          appearance: {
            ...playerBase.appearance,
            hairId: 'hair_404',
          },
        },
      ],
    };

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: failingHairSnap,
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    const events: TownStageEvent[] = [];
    stage.subscribe((e) => events.push(e));
    await flushMicrotasks();

    for (let i = 0; i < 5; i += 1) {
      stage.apply(failingHairSnap);
    }
    await flushMicrotasks();
    await flushMicrotasks();

    expect(loadAttempts.get('/models/hair_404.glb')).toBe(1);
    const failedEvents = events.filter((e) => e.type === 'error' && e.code === 'assetLoadFailed');
    expect(failedEvents.length).toBe(1);

    // Switching to a valid new hair ID loads once and succeeds
    stage.apply({
      ...baseSnap,
      actors: [
        {
          ...playerBase,
          appearance: {
            ...playerBase.appearance,
            hairId: 'hair_valid_new',
          },
        },
      ],
    });
    await flushMicrotasks();
    await flushMicrotasks();

    expect(loadAttempts.get('/models/hair_valid_new.glb')).toBe(1);
    expect(loadAttempts.get('/models/hair_404.glb')).toBe(1);
    expect(events.filter((e) => e.type === 'error' && e.code === 'assetLoadFailed').length).toBe(1);
    stage.dispose();
  });
});
