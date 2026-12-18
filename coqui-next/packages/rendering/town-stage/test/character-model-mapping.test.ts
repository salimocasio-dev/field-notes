// @vitest-environment jsdom
import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import {
  buildFamilyHouseBathroomScene, buildFamilyHouseBedroomScene, buildFamilyHouseFrontScene,
  buildFamilyHouseKitchenScene, buildFamilyHouseLivingScene, buildFamilyHousePatioScene,
} from '@coqui/town-scenes';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { describe, expect, it } from 'vitest';
import {
  buildRiggedCharacter,
  buildSceneFromDescriptor,
  CHARACTER_BODY_MODEL_MAP,
  CHARACTER_HAIR_MODEL_MAP,
  createTownStageFactory,
  DisposableRegistry,
  GlbAssetLoader,
  MOBILE_STAGE_LIMITS,
  resolveCharacterBodyModelId,
  resolveCharacterHairModelId,
  resolveGarmentColor,
  type StageSceneDescriptor,
} from '../src/index.ts';
import {
  type ActorState,
  collectSceneAssetIds,
  reconcileActorsState,
} from '../src/stage-helpers.ts';
import {
  createMockRendererHandle,
  DEFAULT_APPEARANCE,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
} from './helpers.ts';

function makeRigGltf(skullRadiusX: number, skullHeight: number): GLTF {
  const root = new THREE.Group();
  const hips = new THREE.Bone();
  hips.name = 'Hips';
  hips.position.set(0, 0.72, 0);

  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.24, 0);
  hips.add(spine);

  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.28, 0);
  spine.add(head);

  const torsoGeo = new THREE.BoxGeometry(0.3, 1.24, 0.2);
  torsoGeo.translate(0, 0.62, 0);
  const torsoMesh = new THREE.Mesh(torsoGeo, new THREE.MeshStandardMaterial());

  // Skull mesh sitting strictly above Head bone (world y = 1.24)
  const skullGeo = new THREE.BoxGeometry(skullRadiusX * 2, skullHeight, skullRadiusX * 1.8);
  skullGeo.translate(0, 1.24 + skullHeight * 0.5, 0);
  const skullMesh = new THREE.Mesh(skullGeo, new THREE.MeshStandardMaterial());

  root.add(hips, torsoMesh, skullMesh);
  return {
    scene: root,
    scenes: [root],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

function makeHairGltf(): GLTF {
  const root = new THREE.Group();
  const geo = new THREE.BoxGeometry(0.28, 0.22, 0.28);
  geo.translate(0, 0.11, 0);
  root.add(new THREE.Mesh(geo, new THREE.MeshStandardMaterial()));
  return {
    scene: root,
    scenes: [root],
    animations: [],
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

describe('Character model ID resolution, skull-fitted hair, and grounding AO (#1794)', () => {
  it('maps saved appearance body IDs to shipped *_walking GLBs in collectSceneAssetIds and reconcileActorsState with 0 raw /models/body_child.glb requests', async () => {
    const bodyCases: ReadonlyArray<readonly [string, string]> = [
      ['body_child', 'body_child_walking'],
      ['body_kid_overalls', 'body_kid_overalls_walking'],
      ['body_kid_dress', 'body_kid_dress_walking'],
      ['body_kid_hoodie', 'body_kid_hoodie_walking'],
      ['body_toddler', 'body_child_walking'],
      ['body_casual_skirt', 'body_casual_skirt_walking'],
      ['body_work_shirt', 'body_work_shirt_walking'],
      ['body_cardigan', 'body_cardigan_walking'],
      ['body_apron', 'body_apron_walking'],
      ['body_casual_tee', 'body_work_shirt_walking'],
      ['body_hoodie', 'body_cardigan_walking'],
      ['default', 'body_child_walking'],
      ['kid_default', 'body_child_walking'],
      ['adult_default', 'body_work_shirt_walking'],
    ];

    for (const [rawBodyId, expectedModelId] of bodyCases) {
      expect(resolveCharacterBodyModelId(rawBodyId)).toBe(expectedModelId);
      expect(CHARACTER_BODY_MODEL_MAP[rawBodyId]).toBe(expectedModelId);
    }
    expect(resolveCharacterBodyModelId('body_child_walking')).toBe('body_child_walking');
    expect(resolveCharacterBodyModelId('body_woman_casual')).toBe('body_woman_casual');

    const requestedUrls: string[] = [];
    const loader = new GlbAssetLoader({
      assets: (id) => `/models/${id}.glb`,
      loadGltf: (url) => {
        requestedUrls.push(url);
        if (url.includes('/hair_')) return Promise.resolve(makeHairGltf());
        return Promise.resolve(makeRigGltf(0.14, 0.28));
      },
    });

    const reg = new DisposableRegistry();
    const descriptor: StageSceneDescriptor = {
      ...makeTestSceneDescriptor('living'),
      npcs: [
        {
          id: 'mama',
          npcId: 'mama',
          bodyModelId: 'body_woman_casual',
          hairModelId: 'default',
          hairTokenId: 'hair_espresso',
          position: { x: -1, y: 0, z: -1 },
          rotationY: 0,
          walkTo: { x: -1, y: 0, z: 0 },
          spotId: 'mama_spot',
          interactive: true,
        },
      ],
    };
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);

    for (const [rawBodyId, expectedModelId] of bodyCases) {
      const snap = makeTestSnapshot({
        actors: [
          {
            id: 'player',
            kind: 'player',
            position: { x: 108, y: 281 },
            heading: 0,
            animation: 'idle',
            appearance: {
              ...DEFAULT_APPEARANCE,
              bodyId: rawBodyId,
              hairId: 'default',
            },
          },
          {
            id: 'mama',
            kind: 'npc',
            position: { x: 64, y: 240 },
            heading: 0,
            animation: 'idle',
            appearance: null,
          },
        ],
      });

      const assetIds = collectSceneAssetIds(descriptor, snap);
      expect(assetIds).toContain(expectedModelId);
      expect(assetIds).toContain('hair_short_messy');
      expect(assetIds).toContain('body_woman_casual');
      expect(assetIds).not.toContain('body_child');
      expect(assetIds).not.toContain('default');

      await loader.preload(assetIds);
      const scene = new THREE.Scene();
      const actors = new Map<string, ActorState>();
      const reconciled = reconcileActorsState(
        scene,
        built,
        descriptor,
        snap,
        actors,
        loader,
        0,
        true,
        () => undefined,
      );
      expect(reconciled.missingAssetIds).toEqual([]);
      const playerActor = actors.get('player');
      expect(playerActor?.rig.isFallback).toBe(false);
      const npcActor = actors.get('mama');
      expect(npcActor?.rig.isFallback).toBe(false);

      for (const actor of actors.values()) {
        actor.registry.disposeAll();
      }
      actors.clear();
    }

    expect(requestedUrls).not.toContain('/models/body_child.glb');
    expect(requestedUrls).not.toContain('/models/default.glb');
    expect(requestedUrls).toContain('/models/body_child_walking.glb');

    loader.dispose();
    reg.disposeAll();
  });

  it.each([
    buildFamilyHouseFrontScene(), buildFamilyHouseLivingScene(), buildFamilyHouseKitchenScene(),
    buildFamilyHouseBathroomScene(), buildFamilyHouseBedroomScene(), buildFamilyHousePatioScene(),
  ])('preloads and builds visiting family members in $id', async (descriptor) => {
    const cast = {
      spouse_f: ['body_casual_skirt_walking', 'hair_wavy_mid'],
      spouse_m: ['body_work_shirt_walking', 'hair_wavy_mid'],
      mama: ['body_casual_skirt_walking', 'hair_wavy_mid'],
      papa: ['body_work_shirt_walking', 'hair_side_part'],
      abuela: [descriptor.id === 'family_house_kitchen' ? 'body_apron_walking' : 'body_cardigan_walking', 'hair_bun'],
      hermana: ['body_child_walking', 'hair_ponytail'],
      abuelo: ['body_cardigan_walking', 'hair_side_part'],
    };
    const snapshot = makeTestSnapshot({
      actors: Object.keys(cast).map((id) => ({
        id, kind: 'npc', position: { x: 100, y: 240 }, appearance: null, heading: 0, animation: 'idle',
      })),
    });
    const loader = new GlbAssetLoader({
      assets: (id) => id,
      loadGltf: (id) => Promise.resolve(id.startsWith('hair_') ? makeHairGltf() : makeRigGltf(0.14, 0.28)),
    });
    const assets = collectSceneAssetIds(descriptor, snapshot);
    expect(assets).toEqual(expect.arrayContaining([...new Set(Object.values(cast).flat())]));
    await loader.preload(assets.filter((id) => id.startsWith('body_') || id.startsWith('hair_')));
    const registry = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, registry);
    const actors = new Map<string, ActorState>();
    reconcileActorsState(new THREE.Scene(), built, descriptor, snapshot, actors, loader, 0, true, () => undefined);
    for (const [id, models] of Object.entries(cast)) {
      const actor = actors.get(id);
      expect(actor?.rig.isFallback, id).toBe(false);
      expect(actor?.rigSignature).toContain(`glb:${models.join(':')}:`);
      actor?.registry.disposeAll();
    }
    registry.disposeAll();
    loader.dispose();
  });

  it('shares the shipped folders model with clipboard placements', async () => {
    const requested: string[] = [];
    const loader = new GlbAssetLoader({
      assets: (id) => id,
      loadGltf: (id) => {
        requested.push(id);
        return Promise.resolve(makeHairGltf());
      },
    });
    await loader.preload(['prop_clipboard', 'prop_folders']);
    expect(requested).toEqual(['prop_folders']);
    expect(loader.get('prop_clipboard')).toBe(loader.get('prop_folders'));
    loader.dispose();
  });

  it('resolves hair aliases while preserving all 9 starter hair IDs', () => {
    expect(CHARACTER_HAIR_MODEL_MAP['default']).toBe('hair_short_messy');
    expect(CHARACTER_HAIR_MODEL_MAP['hair_long_straight']).toBe('hair_wavy_mid');
    expect(resolveCharacterHairModelId('default')).toBe('hair_short_messy');
    expect(resolveCharacterHairModelId('hair_long_straight')).toBe('hair_wavy_mid');

    const starterHairIds = [
      'hair_short_messy',
      'hair_curly_afro',
      'hair_ponytail',
      'hair_bun',
      'hair_bob',
      'hair_wavy_mid',
      'hair_side_part',
      'hair_fade',
      'hair_braids',
    ];
    for (const hairId of starterHairIds) {
      expect(resolveCharacterHairModelId(hairId)).toBe(hairId);
    }
  });

  it('adapts hair scale and crown position to measured skull vertices above the Head bone', () => {
    const reg = new DisposableRegistry();
    const hairGltf = makeHairGltf();

    const narrowSkullBody = makeRigGltf(0.11, 0.24);
    const wideSkullBody = makeRigGltf(0.24, 0.42);

    const narrowRig = buildRiggedCharacter(narrowSkullBody, hairGltf, 'hair_short_messy', null, reg);
    const wideRig = buildRiggedCharacter(wideSkullBody, hairGltf, 'hair_short_messy', null, reg);

    const narrowHairGroup = narrowRig.headBone?.getObjectByName('hair_hair_short_messy');
    const wideHairGroup = wideRig.headBone?.getObjectByName('hair_hair_short_messy');
    expect(narrowHairGroup).toBeDefined();
    expect(wideHairGroup).toBeDefined();

    const narrowHairClone = narrowHairGroup?.children[0];
    const wideHairClone = wideHairGroup?.children[0];
    expect(narrowHairClone).toBeDefined();
    expect(wideHairClone).toBeDefined();
    if (narrowHairGroup && wideHairGroup && narrowHairClone && wideHairClone) {
      expect(wideHairClone.scale.x).toBeGreaterThan(narrowHairClone.scale.x * 1.4);
      expect(wideHairClone.scale.z).toBeGreaterThan(narrowHairClone.scale.z * 1.4);
      narrowRig.root.updateMatrixWorld(true);
      wideRig.root.updateMatrixWorld(true);
      const narrowHairBox = new THREE.Box3().setFromObject(narrowHairGroup);
      const wideHairBox = new THREE.Box3().setFromObject(wideHairGroup);
      expect(wideHairBox.max.y).toBeGreaterThan(narrowHairBox.max.y);
      // The lowest fringe stays above eye level even on the widest skull.
      expect(wideHairBox.min.y).toBeGreaterThan(1.24 + 0.42 * 0.35);
      expect(wideHairBox.max.y).toBeGreaterThan(1.24 + 0.42);
      expect(wideHairBox.min.x).toBeLessThan(-0.24);
      expect(wideHairBox.max.x).toBeGreaterThan(0.24);
    }

    reg.disposeAll();
  });

  // Representative sRGB bytes from the walking GLBs' shared base-color atlases.
  // Exercise the compiled material inputs without requiring the external models in CI.
  it.each([
    { bodyId: 'body_apron', cloth: [42, 115, 74], untouched: [[222, 143, 97]] },
    { bodyId: 'body_casual_skirt', cloth: [239, 92, 83], untouched: [[192, 116, 66], [191, 114, 65]] },
    { bodyId: 'body_child', cloth: [233, 189, 27], untouched: [[220, 138, 83], [190, 132, 58], [143, 97, 54], [175, 131, 44]] },
    { bodyId: 'body_kid_dress', cloth: [203, 67, 63], untouched: [[189, 120, 68]] },
    { bodyId: 'body_kid_hoodie', cloth: [96, 116, 93], untouched: [[205, 130, 73]] },
    { bodyId: 'body_kid_overalls', cloth: [34, 84, 153], untouched: [[198, 132, 79]] },
    { bodyId: 'body_work_shirt', cloth: [14, 32, 74], untouched: [[217, 126, 70]] },
    {
      bodyId: 'body_cardigan', cloth: [214, 142, 27],
      untouched: [[214, 135, 92], [215, 138, 98], [101, 55, 27], [82, 46, 20], [79, 48, 15]],
    },
    { bodyId: 'body_hoodie', cloth: [211, 139, 34], untouched: [[215, 138, 93], [81, 46, 19]] },
  ])('tints only the garment on the $bodyId atlas', ({ bodyId, cloth, untouched }) => {
    const source = makeRigGltf(0.2, 0.4);
    const mesh = source.scene.children[1] as THREE.Mesh<THREE.BufferGeometry, THREE.MeshStandardMaterial>;
    mesh.name = 'char1';
    mesh.material.map = new THREE.Texture();
    const reg = new DisposableRegistry();
    const rig = buildRiggedCharacter(source, null, 'hair_short_messy', null, reg, false, {
      ...DEFAULT_APPEARANCE, bodyId, primaryColorId: 'shirt_teal',
    });
    const body = rig.root.getObjectByName(mesh.name) as typeof mesh;
    const shader = {
      uniforms: {}, vertexShader: '#include <begin_vertex>', fragmentShader: '#include <map_fragment>',
    } as THREE.WebGLProgramParametersWithUniforms;
    const renderer = Object.create(THREE.WebGLRenderer.prototype) as THREE.WebGLRenderer;
    body.material.onBeforeCompile(shader, renderer);
    expect(shader.fragmentShader).toContain('smoothstep(clothMatch.x, clothMatch.y, error)');
    expect(shader.fragmentShader).toContain('step(clothMatch.z, strength)');
    const sample = shader.uniforms['clothSource']?.value as THREE.Color;
    const match = shader.uniforms['clothMatch']?.value as THREE.Vector3;
    const reference = new THREE.Vector3(sample.r, sample.g, sample.b);
    const mask = (rgb: number[]): number => {
      const color = new THREE.Color().fromArray(rgb).multiplyScalar(1 / 255).convertSRGBToLinear();
      const texel = new THREE.Vector3(color.r, color.g, color.b);
      if (texel.length() / reference.length() < match.z) return 0;
      const error = texel.normalize().distanceTo(reference.clone().normalize());
      return 1 - THREE.MathUtils.smoothstep(error, match.x, match.y);
    };
    expect(mask(cloth)).toBe(1);
    for (const rgb of untouched) expect(mask(rgb), rgb.join(',')).toBe(0);
    reg.disposeAll();
  });

  it.each([
    { bodyId: 'body_kid_hoodie', pants: [60, 60, 65], skin: [200, 125, 65], shoes: [220, 160, 50] },
    { bodyId: 'body_child', pants: [40, 95, 195], skin: [215, 135, 85], shoes: [185, 55, 50] },
    { bodyId: 'body_kid_dress', pants: [35, 50, 95], skin: [190, 120, 70], shoes: [230, 235, 235] },
    { bodyId: 'body_kid_overalls', pants: [35, 85, 155], skin: [195, 125, 75], shoes: [170, 30, 20] },
  ])('separates both swatches on the $bodyId walking atlas', ({ bodyId, pants, skin, shoes }) => {
    const source = makeRigGltf(0.2, 0.4);
    const mesh = source.scene.children[1] as THREE.Mesh<THREE.BufferGeometry, THREE.MeshStandardMaterial>;
    mesh.name = 'geometry_0';
    mesh.material.map = new THREE.Texture();
    const reg = new DisposableRegistry();
    const rig = buildRiggedCharacter(source, null, 'hair_short_messy', null, reg, false, {
      ...DEFAULT_APPEARANCE, bodyId, primaryColorId: 'shirt_teal', accentColorId: 'accent_plum',
    });
    const body = rig.root.getObjectByName(mesh.name) as typeof mesh;
    const shader = {
      uniforms: {}, vertexShader: '#include <begin_vertex>', fragmentShader: '#include <map_fragment>',
    } as THREE.WebGLProgramParametersWithUniforms;
    body.material.onBeforeCompile(shader, Object.create(THREE.WebGLRenderer.prototype) as THREE.WebGLRenderer);
    expect(shader.vertexShader).toContain('restHeight = position.y');
    expect(shader.fragmentShader).toContain('bottom ? bottomTint : clothTint');
    expect(shader.uniforms['clothTint']?.value).toEqual(resolveGarmentColor('shirt_teal'));
    expect(shader.uniforms['bottomTint']?.value).toEqual(resolveGarmentColor('accent_plum'));
    const waist = shader.uniforms['waist']?.value as number;
    expect(waist).toBeGreaterThan(0.35);
    expect(waist).toBeLessThan(0.55);
    const sample = shader.uniforms['bottomSource']?.value as THREE.Color;
    const match = shader.uniforms['clothMatch']?.value as THREE.Vector3;
    const reference = new THREE.Vector3(sample.r, sample.g, sample.b).normalize();
    const distance = (rgb: number[]) => {
      const c = new THREE.Color().fromArray(rgb).multiplyScalar(1 / 255).convertSRGBToLinear();
      return new THREE.Vector3(c.r, c.g, c.b).normalize().distanceTo(reference);
    };
    expect(distance(pants)).toBeLessThan(match.x);
    expect(distance(skin)).toBeGreaterThan(match.y);
    expect(distance(shoes)).toBeGreaterThan(match.y);
    reg.disposeAll();
  });

  it('tints a cloned shirt independently of skin and the cached body', () => {
    const source = makeRigGltf(0.2, 0.4);
    const shirt = source.scene.children[1] as THREE.Mesh<THREE.BufferGeometry, THREE.MeshStandardMaterial>;
    const face = source.scene.children[2] as THREE.Mesh;
    shirt.name = 'Shirt';
    face.name = 'Face';
    shirt.material.userData['isSharedGlbAsset'] = true;
    const reg = new DisposableRegistry();
    for (const primaryColorId of ['shirt_teal', 'shirt_indigo']) {
      const rig = buildRiggedCharacter(source, null, 'hair_short_messy', null, reg, false, {
        ...DEFAULT_APPEARANCE, bodyId: 'body_child', primaryColorId,
      });
      const top = rig.root.getObjectByName('Shirt') as typeof shirt;
      expect(top.material).not.toBe(shirt.material);
      expect(top.material.color).toEqual(resolveGarmentColor(primaryColorId));
      expect(top.material.userData['isSharedGlbAsset']).toBe(false);
      expect((rig.root.getObjectByName('Face') as THREE.Mesh).material).toBe(face.material);
    }
    expect(shirt.material.color).toEqual(new THREE.Color());
    reg.disposeAll();
  });

  it('adds floor-wall AO strips and batched prop contact shadows within mobile GPU draw budgets and 0 leaks', async () => {
    const mock = createMockRendererHandle();
    const descriptor = makeTestSceneDescriptor('ao_shadow_room');

    const reg = new DisposableRegistry();
    const built = buildSceneFromDescriptor(descriptor, () => null, reg);
    const northWall = built.cutawayWalls.find((w) => w.side === 'north');
    expect(northWall?.object.getObjectByName('wall_ao_north')).toBeDefined();
    expect(built.group.getObjectByName('prop_contact_shadows')).toBeDefined();
    reg.disposeAll();

    const factory = createTownStageFactory({
      createRenderer: mock.createRenderer,
      sceneResolver: (id) => makeTestSceneDescriptor(id),
    });
    const mount = document.createElement('div');
    const stage = await factory.create(mount, {
      initial: makeTestSnapshot({ sceneId: 'room_0', reducedMotion: true }),
      viewport: DEFAULT_VIEWPORT,
      quality: MOBILE_TOWN_STAGE_QUALITY,
      assets: (id) => `/models/${id}.glb`,
    });
    await flushMicrotasks();

    const stats = stage.getStats();
    expect(stats.shadowMapEnabled).toBe(false);
    expect(stats.floatPmremEnabled).toBe(false);
    expect(stats.draws).toBeLessThanOrEqual(MOBILE_STAGE_LIMITS.maxDrawCalls);

    const baseGeos = mock.stats.activeGeometries.size;
    const baseMats = mock.stats.activeMaterials.size;
    const baseTexs = mock.stats.activeTextures.size;

    for (let i = 1; i <= 6; i += 1) {
      stage.apply(makeTestSnapshot({ sceneId: `room_${String(i)}`, reducedMotion: true }));
      await flushMicrotasks();
    }
    expect(mock.stats.activeGeometries.size).toBe(baseGeos);
    expect(mock.stats.activeMaterials.size).toBe(baseMats);
    expect(mock.stats.activeTextures.size).toBe(baseTexs);

    const canvas = mount.querySelector('canvas');
    mock.stats.contextLost = true;
    canvas?.dispatchEvent(new Event('webglcontextlost', { cancelable: true }));
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);

    mock.stats.contextLost = false;
    canvas?.dispatchEvent(new Event('webglcontextrestored'));
    expect(mock.stats.activeGeometries.size).toBe(baseGeos);
    expect(mock.stats.activeMaterials.size).toBe(baseMats);
    expect(mock.stats.activeTextures.size).toBe(baseTexs);

    stage.dispose();
    expect(mock.stats.activeGeometries.size).toBe(0);
    expect(mock.stats.activeMaterials.size).toBe(0);
    expect(mock.stats.activeTextures.size).toBe(0);
  });
});

it('keeps the frog hairless, grounded and independently pickable before and after preload', async () => {
  const room = buildFamilyHousePatioScene();
  const loader = new GlbAssetLoader({ assets: (id) => id, loadGltf: () => Promise.resolve(makeHairGltf()) });
  const registry = new DisposableRegistry();
  const built = buildSceneFromDescriptor(room, () => null, registry);
  const scene = new THREE.Scene();
  const actors = new Map<string, ActorState>();
  const visitors = ['coqui_mascota', 'spouse_f', 'spouse_m'];
  const snapshot = makeTestSnapshot({
    actors: visitors.map((id) => ({
      id, kind: 'npc', position: { x: 100, y: 240 }, heading: 0, animation: 'idle', appearance: null,
    })),
  });
  const update = () => reconcileActorsState(scene, built, room, snapshot, actors, loader, 0, true, () => undefined);
  const ids = collectSceneAssetIds(room, snapshot);
  expect(ids).toContain('ani_coqui');
  expect(ids).not.toContain('none');
  expect(collectSceneAssetIds(room, { ...snapshot, actors: snapshot.actors.map((view) => ({
    ...view, appearance: { ...DEFAULT_APPEARANCE, bodyId: 'ani_coqui' },
  })) })).not.toContain(DEFAULT_APPEARANCE.hairId);
  for (const loaded of [false, true]) {
    if (loaded) await loader.preload(ids);
    update();
    for (const actor of actors.values()) {
      expect(actor.rig.fallbackLimbs).toBeNull();
      expect(actor.rig.isFallback).toBe(!loaded);
    }
    const frog = actors.get('coqui_mascota');
    if (!frog) throw new Error('No frog');
    expect(frog.rig.headBone).toBeNull();
    expect(new THREE.Box3().setFromObject(frog.hitProxy).getSize(new THREE.Vector3()).y).toBeCloseTo(0.34);
    const box = new THREE.Box3();
    frog.rig.root.traverse((child) => {
      if (child instanceof THREE.Mesh && !child.userData['hitDisabled'] && child !== frog.hitProxy) {
        box.expandByObject(child, true);
      }
    });
    expect(box.min.y).toBeCloseTo(frog.position.y);
    expect(box.max.y - box.min.y).toBeCloseTo(0.29);
  }
  for (const actor of actors.values()) actor.registry.disposeAll();
  registry.disposeAll();
  loader.dispose();
});

it('rebuilds for skin and gear alone, anchors all gear to bones and disposes it on removal', async () => {
  const room = makeTestSceneDescriptor();
  const loader = new GlbAssetLoader({ assets: (id) => id, loadGltf: () => Promise.resolve(makeRigGltf(0.16, 0.3)) });
  const registry = new DisposableRegistry();
  const scene = new THREE.Scene();
  const built = buildSceneFromDescriptor(room, () => null, registry);
  const actors = new Map<string, ActorState>();
  const update = (skinToneId: string, gearIds: string[]) => {
    const snapshot = makeTestSnapshot({ actors: [{
      kind: 'player', id: 'player', heading: 0, animation: 'idle', position: { x: 100, y: 240 },
      appearance: { ...DEFAULT_APPEARANCE, skinToneId, gearIds, hairId: 'none' },
    }] });
    const { missingAssetIds } = reconcileActorsState(scene, built, room, snapshot, actors, loader, 0, true, () => undefined);
    expect(missingAssetIds).toEqual([]);
    return actors.get('player')?.rig;
  };
  await loader.preload([DEFAULT_APPEARANCE.bodyId]);
  const first = update('skin_light', []);
  const second = update('skin_deep', []);
  expect(second).not.toBe(first);
  const ids = ['acc_glasses', 'acc_cap', 'acc_backpack'];
  const equipped = update('skin_deep', ids);
  expect(equipped).not.toBe(second);
  expect(update('skin_deep', ids)).toBe(equipped);
  let disposed = 0;
  for (const id of ids) {
    const mesh = equipped?.root.getObjectByName('gear:' + id);
    if (!(mesh instanceof THREE.Mesh) || !(mesh.material instanceof THREE.Material) ||
        !(mesh.geometry instanceof THREE.BufferGeometry)) throw new Error(id);
    expect(mesh.parent).toBe(id === 'acc_backpack' ? equipped?.spineBone : equipped?.headBone);
    expect(mesh.userData['hitDisabled']).toBe(true);
    mesh.geometry.addEventListener('dispose', () => { disposed++; });
    mesh.material.addEventListener('dispose', () => { disposed++; });
  }
  update('skin_deep', []);
  expect(disposed).toBe(6);
  for (const actor of actors.values()) actor.registry.disposeAll();
  loader.dispose();
  registry.disposeAll();
});
