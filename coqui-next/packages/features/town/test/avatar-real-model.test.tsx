import type * as TownStageModule from '@coqui/town-stage';
import type { CharacterAppearance, TownStageAssetResolver } from '@coqui/contracts';
import { buildFallbackCharacter, buildRiggedCharacter, GlbAssetLoader } from '@coqui/town-stage';
import { screen } from '@testing-library/react';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { AvatarPreviewScene, DEFAULT_KID_APPEARANCE, TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import { createTownTestEnv, loadActiveSpanishTownPack, renderWithCoqui } from './fixtures.ts';

const loaderOptions: { readonly assets: TownStageAssetResolver }[] = [];

vi.mock('@coqui/town-stage', async (importOriginal) => {
  const actual = await importOriginal<typeof TownStageModule>();
  class RecordingLoader extends actual.GlbAssetLoader {
    constructor(options: ConstructorParameters<typeof actual.GlbAssetLoader>[0]) {
      super(options);
      loaderOptions.push(options);
    }
  }
  return {
    ...actual,
    GlbAssetLoader: RecordingLoader,
    buildRiggedCharacter: vi.fn((...args: Parameters<typeof actual.buildRiggedCharacter>) =>
      actual.buildRiggedCharacter(...args),
    ),
    buildFallbackCharacter: vi.fn((...args: Parameters<typeof actual.buildFallbackCharacter>) =>
      actual.buildFallbackCharacter(...args),
    ),
  };
});

function makeRigGltf(): GLTF {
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
  const torso = new THREE.Mesh(new THREE.BoxGeometry(0.3, 1.24, 0.2), new THREE.MeshStandardMaterial());
  root.add(hips, torso);
  return { scene: root, scenes: [root], animations: [], cameras: [], asset: { version: '2.0' }, userData: {} } as unknown as GLTF;
}

function makeHairGltf(): GLTF {
  const root = new THREE.Group();
  root.add(new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.22, 0.28), new THREE.MeshStandardMaterial()));
  return { scene: root, scenes: [root], animations: [], cameras: [], asset: { version: '2.0' }, userData: {} } as unknown as GLTF;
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

const KID_LONG_HAIR: CharacterAppearance = {
  ...DEFAULT_KID_APPEARANCE,
  bodyId: 'body_child',
  hairId: 'hair_long_straight',
};
const assets: TownStageAssetResolver = (id) => `/models/${id}.glb`;

interface Deferred {
  readonly promise: Promise<void>;
  readonly resolve: () => void;
}

function deferred(): Deferred {
  let resolve: () => void = () => {};
  const promise = new Promise<void>((done) => {
    resolve = done;
  });
  return { promise, resolve };
}

async function settle(): Promise<void> {
  for (let i = 0; i < 8; i += 1) await Promise.resolve();
}

/** Replaces the loader's network side with an in-memory store the test controls. */
function fakeLoader(options: { readonly fail?: ReadonlySet<string>; readonly gate?: Deferred } = {}) {
  const store = new Map<string, GLTF>();
  const failed = new Set<string>();
  const preloaded: string[][] = [];
  vi.spyOn(GlbAssetLoader.prototype, 'preload').mockImplementation(async (ids) => {
    preloaded.push([...ids]);
    await options.gate?.promise;
    for (const id of ids) {
      if (options.fail?.has(id) === true) failed.add(id);
      else store.set(id, id.startsWith('hair_') ? makeHairGltf() : makeRigGltf());
    }
  });
  vi.spyOn(GlbAssetLoader.prototype, 'get').mockImplementation((id) => store.get(id) ?? null);
  vi.spyOn(GlbAssetLoader.prototype, 'has').mockImplementation((id) => store.has(id));
  vi.spyOn(GlbAssetLoader.prototype, 'hasFailed').mockImplementation((id) => failed.has(id));
  return { preloaded };
}

function drawnScene(render: ReturnType<typeof vi.fn>): THREE.Scene | null {
  const call = render.mock.calls.at(-1);
  return call === undefined ? null : (call[0] as THREE.Scene);
}

beforeEach(() => {
  loaderOptions.length = 0;
  vi.mocked(buildRiggedCharacter).mockClear();
  vi.mocked(buildFallbackCharacter).mockClear();
});

describe('Character Creator preview draws the real Meshy model', () => {
  it('resolves body and hair ids, preloads the resolved ids and builds the same rig the room stage builds', async () => {
    const { preloaded } = fakeLoader();
    const { renderer, render } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance(KID_LONG_HAIR);
    await settle();

    expect(preloaded).toEqual([['body_child_walking', 'hair_wavy_mid']]);
    expect(preloaded.flat()).not.toContain('body_child');
    expect(preloaded.flat()).not.toContain('hair_long_straight');
    expect(buildRiggedCharacter).toHaveBeenCalledTimes(1);
    const args = vi.mocked(buildRiggedCharacter).mock.calls[0];
    expect(args?.[0]).toBeDefined();
    expect(args?.[1]).not.toBeNull();
    expect(args?.[2]).toBe('hair_wavy_mid');
    expect(args?.[3]).toBeInstanceOf(THREE.Color);
    // The look goes with it, as in the room, so the stage gives the top its picked colour: the
    // preview's shirt is the colour of the ticked swatch, not the one the model was drawn with.
    expect(args?.[6]).toMatchObject({
      bodyId: KID_LONG_HAIR.bodyId,
      primaryColorId: KID_LONG_HAIR.primaryColorId,
    });
    expect(buildFallbackCharacter).not.toHaveBeenCalled();
    expect(drawnScene(render)?.getObjectByName('Hips')).toBeDefined();
    scene.setPose('walk');
    scene.setDirection('right');
    scene.dispose();
  });

  it('builds from the loader cache without a second preload once the models are loaded', async () => {
    const { preloaded } = fakeLoader();
    const { renderer } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance(KID_LONG_HAIR);
    await settle();
    scene.setAppearance({ ...KID_LONG_HAIR, hairColorId: 'hair_auburn' });
    expect(preloaded).toHaveLength(1);
    expect(buildRiggedCharacter).toHaveBeenCalledTimes(2);
    expect(buildFallbackCharacter).not.toHaveBeenCalled();
    scene.dispose();
  });

  it('shows no figure while the models load, then installs only the latest look', async () => {
    const gate = deferred();
    fakeLoader({ gate });
    const { renderer, render } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance({ ...KID_LONG_HAIR, hairId: 'hair_short_messy' });
    scene.setAppearance(KID_LONG_HAIR);
    await settle();

    expect(buildRiggedCharacter).not.toHaveBeenCalled();
    expect(buildFallbackCharacter).not.toHaveBeenCalled();
    expect(drawnScene(render)?.getObjectByName('Hips')).toBeUndefined();
    let meshes = 0;
    drawnScene(render)?.traverse((object) => {
      if (object instanceof THREE.Mesh) meshes += 1;
    });
    expect(meshes).toBe(0);

    gate.resolve();
    await settle();
    expect(buildRiggedCharacter).toHaveBeenCalledTimes(1);
    expect(vi.mocked(buildRiggedCharacter).mock.calls[0]?.[2]).toBe('hair_wavy_mid');
    expect(drawnScene(render)?.getObjectByName('Hips')).toBeDefined();
    scene.dispose();
  });

  it('falls back to the plain figure only when the body model genuinely fails', async () => {
    fakeLoader({ fail: new Set(['body_child_walking']) });
    const { renderer, render } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance(KID_LONG_HAIR);
    await settle();

    expect(buildRiggedCharacter).not.toHaveBeenCalled();
    expect(buildFallbackCharacter).toHaveBeenCalledTimes(1);
    expect(drawnScene(render)?.getObjectByName('Hips')).toBeUndefined();
    scene.dispose();
  });

  it('keeps the real body when only the hair model fails', async () => {
    fakeLoader({ fail: new Set(['hair_wavy_mid']) });
    const { renderer, render } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance(KID_LONG_HAIR);
    await settle();

    expect(buildFallbackCharacter).not.toHaveBeenCalled();
    expect(buildRiggedCharacter).toHaveBeenCalledTimes(1);
    const args = vi.mocked(buildRiggedCharacter).mock.calls[0];
    expect(args?.[1]).toBeNull();
    expect(args?.[2]).toBe('hair_wavy_mid');
    expect(drawnScene(render)?.getObjectByName('Hips')).toBeDefined();
    scene.dispose();
  });

  it('without assets it makes no loader, no request, and draws the plain figure', async () => {
    const preload = vi.spyOn(GlbAssetLoader.prototype, 'preload');
    const { renderer } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance(KID_LONG_HAIR);
    await settle();

    expect(loaderOptions).toHaveLength(0);
    expect(preload).not.toHaveBeenCalled();
    expect(buildFallbackCharacter).toHaveBeenCalledTimes(1);
    expect(buildRiggedCharacter).not.toHaveBeenCalled();
    scene.dispose();
  });

  it('draws the plain figure and makes no request for a body id that resolves to nothing', async () => {
    const preload = vi.spyOn(GlbAssetLoader.prototype, 'preload');
    const { renderer } = stubRenderer();
    const scene = new AvatarPreviewScene({ canvas: document.createElement('canvas'), assets, createRenderer: () => renderer, reducedMotion: true });
    scene.setAppearance({ ...KID_LONG_HAIR, bodyId: '  ' });
    await settle();

    expect(preload).not.toHaveBeenCalled();
    expect(buildFallbackCharacter).toHaveBeenCalledTimes(1);
    scene.dispose();
  });
});

describe('TownEntryScreen loads the preview models only when asked to', () => {
  beforeEach(() => {
    // A canvas that claims WebGL2, so the preview builds its scene (and its loader) in jsdom.
    vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(((kind: string) =>
      kind === 'webgl2' ? { getExtension: () => null } : null) as never);
  });

  async function renderCreator(props: {
    readonly assets?: TownStageAssetResolver;
    readonly previewModels?: boolean;
  }): Promise<void> {
    const pack = await loadActiveSpanishTownPack();
    const env = createTownTestEnv({ pack });
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} {...props} />,
    );
    expect(screen.getByRole('heading', { name: TOWN_WORDING.creatorTitle })).toBeInTheDocument();
  }

  it('loads models when previewModels is on and a resolver is passed', async () => {
    await renderCreator({ assets, previewModels: true });
    expect(loaderOptions.length).toBeGreaterThan(0);
    expect(loaderOptions.every((entry) => entry.assets === assets)).toBe(true);
  });

  it('makes no model request when the build does not hold the model files', async () => {
    await renderCreator({});
    expect(loaderOptions).toHaveLength(0);
  });

  it('makes no model request when previewModels is false, even with a resolver', async () => {
    await renderCreator({ assets, previewModels: false });
    expect(loaderOptions).toHaveLength(0);
  });
});
