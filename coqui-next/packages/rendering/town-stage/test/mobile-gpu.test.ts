// @vitest-environment jsdom
import {
  MOBILE_TOWN_STAGE_QUALITY,
  TOWN_TIME_BLOCKS,
  type TownStageEvent,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  createTownStageFactory,
  GlbAssetLoader,
  MOBILE_STAGE_LIMITS,
  resolveAtmosphereLighting,
  resolveBeaconColors,
  resolveGarmentColor,
  resolveHairColor,
  resolveMaterialColor,
  resolveSkinToneColor,
  type StageAtmospherePreset,
  type StageMaterialPreset,
} from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeMockGltf(): GLTF {
  const scene = new THREE.Group();
  const geo = new THREE.BoxGeometry(0.5, 0.5, 0.5);
  const tex = new THREE.DataTexture(new Uint8Array([255, 255, 255, 255]), 1, 1);
  tex.anisotropy = 8;
  const mat = new THREE.MeshStandardMaterial({ map: tex });
  const mesh = new THREE.Mesh(geo, mat);
  scene.add(mesh);
  return {
    scene,
    scenes: [scene],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

describe('Mobile GPU hardening and zero-leak guarantees', () => {
  it('enforces DPR <= 1.5, adaptive step-down to 1.25 on slow frames, and recovery on fast frames', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot(),
      viewport: { width: 390, height: 844, devicePixelRatio: 3 },
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    expect(stage.getStats().pixelRatio).toBe(1.5);

    // Simulate 20 sustained slow frames (32ms each) -> steps down to 1.25
    let now = 100;
    for (let i = 0; i < 20; i += 1) {
      now += 32;
      stage.stepFrameForTest(now);
    }
    expect(stage.getStats().pixelRatio).toBe(1.25);

    // Simulate 52 fast frames (8ms each) -> recovers to 1.5
    for (let i = 0; i < 52; i += 1) {
      now += 8;
      stage.stepFrameForTest(now);
    }
    expect(stage.getStats().pixelRatio).toBe(1.5);

    stage.dispose();
  });

  it('disables dynamic shadow maps and float PMREM and keeps draw calls <= 60 and triangles <= 50k', async () => {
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

    const stats = stage.getStats();
    expect(stats.shadowMapEnabled).toBe(false);
    expect(stats.floatPmremEnabled).toBe(false);
    expect(stats.draws).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxDrawCalls);
    expect(stats.triangles).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxVisibleTriangles);

    stage.dispose();
  });

  it('caps GlbAssetLoader concurrency <= 6 across 24 simultaneous loads, deduplicates, handles failures, and disposes', async () => {
    let inFlight = 0;
    let peak = 0;
    const loadedUrls: string[] = [];

    const loader = new GlbAssetLoader({
      assets: (id) => `/models/${id}.glb`,
      maxConcurrentGlbs: 6,
      loadGltf: async (url) => {
        if (url.includes('broken')) {
          throw new Error('404 Not Found');
        }
        inFlight += 1;
        peak = Math.max(peak, inFlight);
        loadedUrls.push(url);
        await new Promise((resolve) => setTimeout(resolve, 10));
        inFlight -= 1;
        return makeMockGltf();
      },
    });

    const errors: string[] = [];
    const ids = Array.from({ length: 24 }, (_, i) => `prop_${String(i)}`);
    // Duplicate some IDs and include a failing one
    await loader.preload([...ids, 'prop_0', 'prop_1', 'broken_prop'], (assetId) => {
      errors.push(assetId);
    });

    expect(peak).toBe(6);
    expect(loadedUrls.length).toBe(24);
    expect(errors).toEqual(['broken_prop']);
    expect(loader.cachedCount).toBe(24);

    const sample = loader.get('prop_0');
    expect(sample).not.toBeNull();
    sample?.scene.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj.material instanceof THREE.MeshStandardMaterial) {
        expect(obj.material.map?.anisotropy).toBe(1);
      }
    });

    loader.dispose();
    expect(loader.cachedCount).toBe(0);
  });

  it('reports 0 GPU memory leaks across 20 consecutive room switches and full 0 on dispose()', async () => {
    const mock = createMockRendererHandle();
    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });

    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'room_0' }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => id,
    });

    const events: TownStageEvent[] = [];
    stage.subscribe((e) => events.push(e));
    await flushMicrotasks();

    const baselineGeos = mock.stats.activeGeometries.size;
    const baselineMats = mock.stats.activeMaterials.size;
    const baselineTexs = mock.stats.activeTextures.size;

    for (let i = 1; i <= 20; i += 1) {
      stage.apply(makeTestSnapshot({ sceneId: `room_${String(i)}` }));
      await flushMicrotasks();
    }

    expect(stage.getStats().roomSwitches).toBe(20);
    expect(mock.stats.activeGeometries.size).toBe(baselineGeos);
    expect(mock.stats.activeMaterials.size).toBe(baselineMats);
    expect(mock.stats.activeTextures.size).toBe(baselineTexs);

    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);
  });

  it('never generates red hues across all Noche-derived scene, atmosphere, beacon, and character palettes', () => {
    const assertNotRed = (color: THREE.Color, label: string): void => {
      const hsl = { h: 0, s: 0, l: 0 };
      color.getHSL(hsl);
      const deg = ((hsl.h * 360) % 360 + 360) % 360;
      if (hsl.s >= 0.24 && hsl.l >= 0.1) {
        expect(deg >= 15 && deg < 345, `${label} hue ${deg.toFixed(1)} is red`).toBe(true);
      }
    };

    const presets: StageMaterialPreset[] = [
      'terracotta_tile', 'interior_plaster', 'bedroom_plaster', 'bath_mosaic_floor', 'bath_wet_wall',
      'mahogany', 'mahogany_trim', 'mahogany_shuttered', 'cream_trim', 'white_plaster', 'plinth_stone',
      'cedar_rafters', 'wrought_iron', 'brass', 'warm_amber_glass', 'window_glow', 'linen_curtain',
      'sheer_curtain', 'caribbean_rug', 'bedroom_rug', 'azulejo_backsplash', 'quartz_counter',
      'butcher_block', 'shower_glass', 'adoquines_street', 'sidewalk_stone', 'porch_tile',
      'navy_zocalo', 'ochre_stucco', 'pastel_coral_wall', 'pastel_mint_wall', 'terracotta_roof',
      'patio_coral_pavers', 'patio_stucco', 'home_wood_floor', 'home_kitchen_tile', 'shop_terrazzo',
      'shop_mint_wall', 'plaza_stone_pavers', 'park_meadow_grass', 'sandstone_path', 'beach_sand',
      'coastal_water', 'asphalt_street',
    ];
    for (const p of presets) {
      assertNotRed(resolveMaterialColor(p), p);
    }

    const atmospheres: StageAtmospherePreset[] = [
      'old_san_juan_day', 'old_san_juan_golden_hour', 'coqui_pueblo_golden_hour',
      'warm_interior_day', 'cool_bath_interior', 'courtyard_sunlight',
      'tropical_park_day', 'coastal_breeze_day', 'commercial_interior_day',
    ];
    for (const a of atmospheres) {
      for (const t of TOWN_TIME_BLOCKS) {
        const l = resolveAtmosphereLighting(a, t);
        assertNotRed(l.hemiSky, `${a}:${t}:hemiSky`);
        assertNotRed(l.hemiGround, `${a}:${t}:hemiGround`);
        assertNotRed(l.keyColor, `${a}:${t}:keyColor`);
        assertNotRed(l.fillColor, `${a}:${t}:fillColor`);
        assertNotRed(l.backdropTop, `${a}:${t}:backdropTop`);
        assertNotRed(l.backdropBottom, `${a}:${t}:backdropBottom`);
      }
    }

    const beacon = resolveBeaconColors();
    assertNotRed(beacon.diamond, 'beacon.diamond');
    assertNotRed(beacon.innerHalo, 'beacon.innerHalo');
    assertNotRed(beacon.pulseRing, 'beacon.pulseRing');

    assertNotRed(resolveSkinToneColor('skin_warm'), 'skin_warm');
    assertNotRed(resolveHairColor('hair_auburn'), 'hair_auburn');
    assertNotRed(resolveGarmentColor('shirt_plum'), 'shirt_plum');
  });
});
