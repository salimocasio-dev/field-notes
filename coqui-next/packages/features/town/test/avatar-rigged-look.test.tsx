import type * as TownStageModule from '@coqui/town-stage';
import type { CharacterAppearance, TownStageAssetResolver } from '@coqui/contracts';
import {
  buildFallbackCharacter,
  buildRiggedCharacter,
  GlbAssetLoader,
  resolveGarmentColor,
  resolveSkinToneColor,
} from '@coqui/town-stage';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AvatarPreviewScene, DEFAULT_KID_APPEARANCE, toStageAppearance } from '../src/index.ts';

vi.mock('@coqui/town-stage', async (importOriginal) => {
  const actual = await importOriginal<typeof TownStageModule>();
  return {
    ...actual,
    buildRiggedCharacter: vi.fn((...args: Parameters<typeof actual.buildRiggedCharacter>) =>
      actual.buildRiggedCharacter(...args),
    ),
    buildFallbackCharacter: vi.fn((...args: Parameters<typeof actual.buildFallbackCharacter>) =>
      actual.buildFallbackCharacter(...args),
    ),
  };
});

function gltfOf(root: THREE.Group): GLTF {
  return { scene: root, scenes: [root], animations: [], cameras: [], asset: { version: '2.0' }, userData: {} } as unknown as GLTF;
}

/** Bone chain as the room's rig (Head at y 1.24), a 1.5m body so verts sit above the head, and a textured material so the stage tints it. */
function makeBodyGltf(): GLTF {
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
  const tex = new THREE.DataTexture(new Uint8Array([255, 255, 255, 255]), 1, 1);
  tex.needsUpdate = true;
  const body = new THREE.Mesh(
    new THREE.BoxGeometry(0.3, 1.5, 0.2).translate(0, 0.75, 0),
    new THREE.MeshStandardMaterial({ map: tex }),
  );
  root.add(hips, body);
  return gltfOf(root);
}

function makeHairGltf(): GLTF {
  const root = new THREE.Group();
  root.add(new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.22, 0.28), new THREE.MeshStandardMaterial()));
  return gltfOf(root);
}

function stubRenderer() {
  const render = vi.fn();
  const renderer = {
    render,
    setPixelRatio: vi.fn(),
    setSize: vi.fn(),
    dispose: vi.fn(),
    forceContextLoss: vi.fn(),
    setClearAlpha: vi.fn(),
    toneMapping: 0,
    toneMappingExposure: 1,
  } as unknown as THREE.WebGLRenderer;
  return { renderer, render };
}

const assets: TownStageAssetResolver = (id) => `/models/${id}.glb`;
const LOOK: CharacterAppearance = { ...DEFAULT_KID_APPEARANCE, bodyId: 'body_child', gearIds: [] };

async function settle(): Promise<void> {
  for (let i = 0; i < 8; i += 1) await Promise.resolve();
}

function fakeLoader(): void {
  const store = new Map<string, GLTF>();
  vi.spyOn(GlbAssetLoader.prototype, 'preload').mockImplementation((ids) => {
    for (const id of ids) store.set(id, id.startsWith('hair_') ? makeHairGltf() : makeBodyGltf());
    return Promise.resolve();
  });
  vi.spyOn(GlbAssetLoader.prototype, 'get').mockImplementation((id) => store.get(id) ?? null);
  vi.spyOn(GlbAssetLoader.prototype, 'has').mockImplementation((id) => store.has(id));
  vi.spyOn(GlbAssetLoader.prototype, 'hasFailed').mockImplementation(() => false);
}

function drawnScene(render: ReturnType<typeof vi.fn>): THREE.Scene {
  const call = render.mock.calls.at(-1);
  if (call === undefined) throw new Error('nothing drawn');
  return call[0] as THREE.Scene;
}

interface TintUniforms {
  readonly skinTint: { value: THREE.Color };
  readonly clothTint: { value: THREE.Color };
  readonly bottomTint: { value: THREE.Color };
  readonly enabledTints: { value: THREE.Vector3 };
}

/** Runs the body material's compile hook and returns the tint uniforms the stage installed. */
function tintUniforms(scene: THREE.Scene, renderer: THREE.WebGLRenderer): TintUniforms {
  const textured: THREE.MeshStandardMaterial[] = [];
  scene.traverse((object) => {
    if (!(object instanceof THREE.Mesh)) return;
    const material = object.material as unknown;
    if (material instanceof THREE.MeshStandardMaterial && material.map !== null) textured.push(material);
  });
  const body = textured[0];
  if (body === undefined) throw new Error('no textured body mesh drawn');
  const shader = { uniforms: {} as Record<string, unknown>, vertexShader: '#include <begin_vertex>', fragmentShader: '#include <map_fragment>' };
  body.onBeforeCompile(shader as never, renderer);
  return shader.uniforms as unknown as TintUniforms;
}

function gearNames(scene: THREE.Scene): string[] {
  const names: string[] = [];
  scene.traverse((object) => {
    if (object.name.startsWith('gear:')) names.push(object.name);
  });
  return names.sort();
}

async function loaded(look: CharacterAppearance) {
  fakeLoader();
  const { renderer, render } = stubRenderer();
  const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
  scene.setAppearance(look);
  await settle();
  return { scene, renderer, render };
}

beforeEach(() => {
  vi.mocked(buildRiggedCharacter).mockClear();
  vi.mocked(buildFallbackCharacter).mockClear();
});
afterEach(() => {
  vi.restoreAllMocks();
});

describe('Character Creator preview dresses the real body with the picked look', () => {
  it('tints the skin with the picked tone', async () => {
    const { scene, renderer, render } = await loaded({ ...LOOK, skinToneId: 'skin_light' });
    const light = tintUniforms(drawnScene(render), renderer);
    expect(light.skinTint.value.getHex()).toBe(resolveSkinToneColor('skin_light').getHex());
    expect(light.enabledTints.value.x).toBe(1);
    const lightHex = light.skinTint.value.getHex();
    scene.setAppearance({ ...LOOK, skinToneId: 'skin_deep' });
    const deep = tintUniforms(drawnScene(render), renderer);
    expect(deep.skinTint.value.getHex()).toBe(resolveSkinToneColor('skin_deep').getHex());
    expect(deep.skinTint.value.getHex()).not.toBe(lightHex);
    expect(deep.enabledTints.value.x).toBe(1);
    scene.dispose();
  });

  it('maps skin_brown to the stage id exactly as the room does', async () => {
    const look = { ...LOOK, skinToneId: 'skin_brown' };
    const { scene, renderer, render } = await loaded(look);
    const uniforms = tintUniforms(drawnScene(render), renderer);
    expect(toStageAppearance(look).skinToneId).toBe('skin_caramel');
    expect(uniforms.skinTint.value.getHex()).toBe(resolveSkinToneColor('skin_caramel').getHex());
    expect(vi.mocked(buildRiggedCharacter).mock.calls[0]?.[6]).toMatchObject({ skinToneId: 'skin_caramel' });
    scene.dispose();
  });

  it('tints the top with the primary colour', async () => {
    const { scene, renderer, render } = await loaded({ ...LOOK, primaryColorId: 'shirt_teal' });
    const teal = tintUniforms(drawnScene(render), renderer).clothTint.value.getHex();
    expect(teal).toBe(resolveGarmentColor('shirt_teal').getHex());
    scene.setAppearance({ ...LOOK, primaryColorId: 'shirt_coral' });
    const coral = tintUniforms(drawnScene(render), renderer).clothTint.value.getHex();
    expect(coral).toBe(resolveGarmentColor('shirt_coral').getHex());
    expect(coral).not.toBe(teal);
    scene.dispose();
  });

  it('tints the bottoms with the accent colour', async () => {
    const { scene, renderer, render } = await loaded({ ...LOOK, accentColorId: 'accent_navy' });
    const navy = tintUniforms(drawnScene(render), renderer).bottomTint.value.getHex();
    expect(navy).toBe(resolveGarmentColor('accent_navy').getHex());
    scene.setAppearance({ ...LOOK, accentColorId: 'accent_khaki' });
    const khaki = tintUniforms(drawnScene(render), renderer).bottomTint.value.getHex();
    expect(khaki).toBe(resolveGarmentColor('accent_khaki').getHex());
    expect(khaki).not.toBe(navy);
    scene.dispose();
  });

  it('attaches and removes the picked gear on the real body', async () => {
    const { scene, render } = await loaded({ ...LOOK, gearIds: [] });
    expect(gearNames(drawnScene(render))).toEqual([]);
    scene.setAppearance({ ...LOOK, gearIds: ['acc_backpack', 'acc_cap', 'acc_glasses_round'] });
    expect(gearNames(drawnScene(render))).toEqual(['gear:acc_backpack', 'gear:acc_cap', 'gear:acc_glasses']);
    scene.setAppearance({ ...LOOK, gearIds: [] });
    expect(gearNames(drawnScene(render))).toEqual([]);
    scene.dispose();
  });

  it('keeps the plain figure on the raw appearance', async () => {
    const preload = vi.spyOn(GlbAssetLoader.prototype, 'preload');
    const { renderer } = stubRenderer();
    const look = { ...LOOK, skinToneId: 'skin_brown' };
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance(look);
    await settle();
    expect(preload).not.toHaveBeenCalled();
    expect(buildRiggedCharacter).not.toHaveBeenCalled();
    expect(buildFallbackCharacter).toHaveBeenCalledTimes(1);
    const passed = vi.mocked(buildFallbackCharacter).mock.calls[0]?.[0];
    expect(passed?.skinToneId).toBe('skin_brown');
    expect(passed).toEqual(look);
    scene.dispose();
  });
});
