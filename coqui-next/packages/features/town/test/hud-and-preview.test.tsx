import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { CoquiProvider } from '@coqui/wiring';
import type * as THREE from 'three';
import { StrictMode } from 'react';
import { describe, expect, it, vi } from 'vitest';
import {
  AvatarPreview3D,
  AvatarPreviewScene,
  DEFAULT_ADULT_APPEARANCE,
  DEFAULT_KID_APPEARANCE,
  directionFromYaw,
  TOWN_WORDING,
  TownEntryScreen,
} from '../src/index.ts';
import { FAMILY_HOUSE_QUEST_DEFS, resolveQuestCues } from '../src/labels.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeAdultTownSave,
  makeKidTownSave,
  openRoomTargets,
  tapRoomTarget,
  renderWithCoqui,
  writeSaveToStore,
} from './fixtures.ts';

interface StubRenderer {
  readonly renderer: THREE.WebGLRenderer;
  readonly render: ReturnType<typeof vi.fn>;
  readonly setPixelRatio: ReturnType<typeof vi.fn>;
  readonly setSize: ReturnType<typeof vi.fn>;
  readonly dispose: ReturnType<typeof vi.fn>;
  readonly forceContextLoss: ReturnType<typeof vi.fn>;
}

function stubRenderer(): StubRenderer {
  const render = vi.fn();
  const setPixelRatio = vi.fn();
  const setSize = vi.fn();
  const dispose = vi.fn();
  const forceContextLoss = vi.fn();
  const renderer = {
    render,
    setPixelRatio,
    setSize,
    dispose,
    forceContextLoss,
    setClearAlpha: vi.fn(),
    toneMapping: 0,
    toneMappingExposure: 1,
  } as unknown as THREE.WebGLRenderer;
  return { renderer, render, setPixelRatio, setSize, dispose, forceContextLoss };
}

describe('Room targets sheet', () => {
  it('shows no target chips over the scene until the sheet is opened', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    expect(
      screen.queryByRole('navigation', { name: TOWN_WORDING.roomTargetsLabel }),
    ).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /^Talk to / })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /^Tap / })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /^Go to / })).not.toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: TOWN_WORDING.roomTargetsLabel })).toHaveLength(1);
  });

  it('lists the targets as full rows, and choosing one closes the sheet and acts', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    const dialog = openRoomTargets();
    const rows = within(dialog).getAllByRole('button', { name: /^(Talk to|Tap|Go to|Return)/ });
    expect(rows.length).toBeGreaterThan(3);
    for (const row of rows) {
      expect(row).toHaveClass('town-target-row');
    }
    expect(within(dialog).getByRole('button', { name: /Talk to Mami/ })).toBeInTheDocument();

    fireEvent.click(within(dialog).getByRole('button', { name: /Talk to Mami/ }));
    await waitFor(() => {
      expect(
        screen.queryByRole('dialog', { name: TOWN_WORDING.roomTargetsLabel }),
      ).not.toBeInTheDocument();
    });
    await waitFor(() => {
      expect(env.townEngine.familyHouse?.canSpeak).toBe(true);
    });
  });

  it('closes the sheet with its close button without acting', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    const dialog = openRoomTargets();
    fireEvent.click(within(dialog).getByRole('button', { name: TOWN_WORDING.closeLabel }));
    await waitFor(() => {
      expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    });
  });
});

describe('HUD parts', () => {
  it('draws the needs ring as a picture that names the open needs, or says all are met', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    const ring = document.querySelector('.town-needs-ring');
    expect(ring).not.toBeNull();
    expect(ring?.tagName).not.toBe('BUTTON');
    expect(ring).toHaveAttribute('role', 'img');
    expect(ring).toHaveAttribute('aria-label', TOWN_WORDING.needsAllMet);
    expect(ring).toHaveAttribute('data-open', '0');
    expect(document.querySelectorAll('.town-need-pill')).toHaveLength(0);
  });

  it('names the open needs in the ring label', () => {
    expect(TOWN_WORDING.needsRingSemantic([])).toBe(TOWN_WORDING.needsAllMet);
    expect(TOWN_WORDING.needsRingSemantic(['hungry', 'tired'])).toBe(
      `${TOWN_WORDING.needVisualSemantic('hungry')}, ${TOWN_WORDING.needVisualSemantic('tired')}`,
    );
  });

  it('opens the quest sheet from the goal ring', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    const prompt = await screen.findByRole('button', { name: /^Goal:/ });
    expect(prompt).toHaveClass('town-goal-ring');
    // The ring draws the step count only; the goal's sentence is read out, never drawn.
    expect(prompt.textContent).toMatch(/^\d+\/\d+$/);
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    fireEvent.click(prompt);
    expect(screen.getByRole('dialog')).toBeInTheDocument();
  });

  it('keeps the house map pill name the journey waits on', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    expect(
      await screen.findByRole('button', { name: /^House map, currently in / }),
    ).toBeInTheDocument();
  });
});

describe('3D character preview', () => {
  it('flips the right arrow and changes the facing for each arrow', async () => {
    const pack = await loadActiveSpanishTownPack();
    const { services } = createTownTestEnv({ pack });
    renderWithCoqui(services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);

    const left = screen.getByRole('button', { name: TOWN_WORDING.turnLeft });
    const right = screen.getByRole('button', { name: TOWN_WORDING.turnRight });
    expect(left.closest('.town-creator-turn--left')).not.toBeNull();
    expect(right.closest('.town-creator-turn--right')).not.toBeNull();
    expect(left.closest('.town-creator-turn--right')).toBeNull();

    const preview = (): Element | null => document.querySelector('.town-avatar-preview');
    expect(preview()).toHaveAttribute('data-direction', 'front');
    fireEvent.click(left);
    expect(preview()).toHaveAttribute('data-direction', 'right');
    fireEvent.click(right);
    fireEvent.click(right);
    expect(preview()).toHaveAttribute('data-direction', 'left');
    fireEvent.click(right);
    expect(preview()).toHaveAttribute('data-direction', 'back');
  });

  it('renders a quiet placeholder with the same label when WebGL is missing', () => {
    render(
      <AvatarPreview3D
        appearance={DEFAULT_KID_APPEARANCE}
        direction="front"
        pose="idle"
      />,
    );
    const preview = screen.getByRole('img', {
      name: TOWN_WORDING.previewDescription('front', 'idle'),
    });
    expect(preview).toHaveAttribute('data-fallback', 'true');
    expect(preview).toHaveAttribute('data-body', DEFAULT_KID_APPEARANCE.bodyId);
    expect(preview.querySelector('canvas')).toBeNull();
  });

  it('mounts a canvas, draws with the stubbed renderer, and cleans up on unmount', () => {
    const stub = stubRenderer();
    const create = (): THREE.WebGLRenderer => stub.renderer;
    const view = render(
      <AvatarPreview3D
        appearance={DEFAULT_KID_APPEARANCE}
        direction="front"
        pose="idle"
        createRenderer={create}
      />,
    );
    const preview = screen.getByRole('img', {
      name: TOWN_WORDING.previewDescription('front', 'idle'),
    });
    expect(preview).not.toHaveAttribute('data-fallback');
    expect(preview.querySelector('canvas')).not.toBeNull();
    expect(stub.render).toHaveBeenCalled();

    view.rerender(
      <AvatarPreview3D
        appearance={{ ...DEFAULT_KID_APPEARANCE, hairId: 'hair_bun' }}
        direction="left"
        pose="walk"
        createRenderer={create}
      />,
    );
    expect(screen.getByRole('img')).toHaveAttribute('data-hair', 'hair_bun');
    expect(screen.getByRole('img')).toHaveAttribute('data-direction', 'left');

    expect(stub.dispose).not.toHaveBeenCalled();
    view.unmount();
    expect(stub.dispose).toHaveBeenCalledTimes(1);
    expect(stub.forceContextLoss).toHaveBeenCalledTimes(1);
  });

  it('keeps the preview scene API safe: rebuilds, caps pixel ratio, pauses and disposes', () => {
    const stub = stubRenderer();
    const canvas = document.createElement('canvas');
    const scene = new AvatarPreviewScene({
      canvas,
      createRenderer: () => stub.renderer,
      reducedMotion: false,
    });
    expect(scene.hasRenderer).toBe(true);
    scene.setAppearance(DEFAULT_KID_APPEARANCE);
    scene.setAppearance({ ...DEFAULT_KID_APPEARANCE, hairId: 'hair_bun' });
    scene.setDirection('back');
    scene.setPose('walk');
    scene.rotateBy(0.4);
    scene.resize(300, 400, 3);
    expect(stub.setPixelRatio).toHaveBeenLastCalledWith(2);
    expect(stub.setSize).toHaveBeenLastCalledWith(300, 400, false);

    scene.setActive(false);
    const drawn = stub.render.mock.calls.length;
    scene.setPose('idle');
    expect(stub.render.mock.calls.length).toBe(drawn);
    scene.setActive(true);
    expect(stub.render.mock.calls.length).toBeGreaterThan(drawn);

    scene.dispose();
    scene.dispose();
    expect(stub.dispose).toHaveBeenCalledTimes(1);
    expect(stub.forceContextLoss).toHaveBeenCalledTimes(1);
    const afterDispose = stub.render.mock.calls.length;
    scene.setAppearance(DEFAULT_KID_APPEARANCE);
    scene.resize(10, 10, 1);
    expect(stub.render.mock.calls.length).toBe(afterDispose);
  });

  it('reports no renderer when WebGL cannot start', () => {
    const scene = new AvatarPreviewScene({
      canvas: document.createElement('canvas'),
      createRenderer: () => null,
    });
    expect(scene.hasRenderer).toBe(false);
    scene.setAppearance(DEFAULT_KID_APPEARANCE);
    scene.dispose();
  });

  it('maps yaw angles to the nearest cardinal direction', () => {
    expect(directionFromYaw(0)).toBe('front');
    expect(directionFromYaw(Math.PI / 2)).toBe('right');
    expect(directionFromYaw(Math.PI)).toBe('back');
    expect(directionFromYaw(-Math.PI)).toBe('back');
    expect(directionFromYaw(-Math.PI / 2)).toBe('left');
    expect(directionFromYaw(3 * Math.PI)).toBe('back');
    expect(directionFromYaw(-3 * Math.PI / 2)).toBe('right');
    expect(directionFromYaw(2 * Math.PI - 0.05)).toBe('front');
    expect(directionFromYaw(Number.NaN)).toBe('front');
  });

  it('updates preview description after a drag ends and reflects shown pose under reduced motion', () => {
    const original = window.matchMedia.bind(window);
    let reduced = true;
    const listeners = new Set<() => void>();
    window.matchMedia = ((query: string) =>
      ({
        get matches() {
          return reduced;
        },
        media: query,
        addEventListener: (_: string, listener: () => void) => listeners.add(listener),
        removeEventListener: (_: string, listener: () => void) => listeners.delete(listener),
        dispatchEvent: () => false,
      }) as unknown as MediaQueryList);
    try {
      const stub = stubRenderer();
      const create = (): THREE.WebGLRenderer => stub.renderer;
      const view = render(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="front"
          pose="walk"
          createRenderer={create}
        />,
      );
      const preview = screen.getByRole('img');
      expect(preview).toHaveAttribute(
        'aria-label',
        TOWN_WORDING.previewDescription('front', 'idle'),
      );
      expect(preview).toHaveAttribute('data-direction', 'front');
      expect(preview).toHaveAttribute('data-pose', 'idle');

      const canvas = preview.querySelector('canvas');
      if (canvas === null) throw new Error('expected preview canvas');

      dispatchPointer(canvas, 'pointerdown', 1, 0);
      dispatchPointer(canvas, 'pointermove', 1, 286);
      expect(preview).toHaveAttribute(
        'aria-label',
        TOWN_WORDING.previewDescription('front', 'idle'),
      );

      dispatchPointer(canvas, 'pointerup', 1, 286);
      expect(preview).toHaveAttribute(
        'aria-label',
        TOWN_WORDING.previewDescription('back', 'idle'),
      );
      expect(preview).toHaveAttribute('data-direction', 'back');
      expect(preview).toHaveAttribute('data-pose', 'idle');

      reduced = false;
      act(() => {
        listeners.forEach((listener) => {
          listener();
        });
      });
      expect(preview).toHaveAttribute(
        'aria-label',
        TOWN_WORDING.previewDescription('back', 'walk'),
      );
      expect(preview).toHaveAttribute('data-direction', 'back');

      view.rerender(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="left"
          pose="walk"
          createRenderer={create}
        />,
      );
      expect(preview).toHaveAttribute(
        'aria-label',
        TOWN_WORDING.previewDescription('left', 'walk'),
      );
      expect(preview).toHaveAttribute('data-direction', 'left');
    } finally {
      window.matchMedia = original;
    }
  });

  it('ignores zero-movement taps and avoids snapping on echoed onDirectionChange', () => {
    const stub = stubRenderer();
    const create = (): THREE.WebGLRenderer => stub.renderer;
    const onDirectionChange = vi.fn();
    const setDirectionSpy = vi.spyOn(AvatarPreviewScene.prototype, 'setDirection');
    try {
      const view = render(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="front"
          pose="idle"
          onDirectionChange={onDirectionChange}
          createRenderer={create}
        />,
      );
      const preview = screen.getByRole('img');
      const canvas = preview.querySelector('canvas');
      if (canvas === null) throw new Error('expected preview canvas');

      setDirectionSpy.mockClear();

      dispatchPointer(canvas, 'pointerdown', 1, 50);
      dispatchPointer(canvas, 'pointerup', 1, 50);
      expect(onDirectionChange).not.toHaveBeenCalled();
      expect(preview).toHaveAttribute('data-direction', 'front');

      dispatchPointer(canvas, 'pointerdown', 2, 0);
      dispatchPointer(canvas, 'pointermove', 2, 286);
      dispatchPointer(canvas, 'pointerup', 2, 286);
      expect(onDirectionChange).toHaveBeenCalledTimes(1);
      expect(onDirectionChange).toHaveBeenLastCalledWith('back');

      view.rerender(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="back"
          pose="idle"
          onDirectionChange={onDirectionChange}
          createRenderer={create}
        />,
      );
      expect(setDirectionSpy).not.toHaveBeenCalled();

      view.rerender(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="left"
          pose="idle"
          onDirectionChange={onDirectionChange}
          createRenderer={create}
        />,
      );
      expect(setDirectionSpy).toHaveBeenCalledTimes(1);
      expect(setDirectionSpy).toHaveBeenLastCalledWith('left');
    } finally {
      setDirectionSpy.mockRestore();
    }
  });

  it('uses the shown idle pose in fallback mode when reduced motion is on and walk is selected', () => {
    const original = window.matchMedia.bind(window);
    window.matchMedia = ((query: string) =>
      ({
        matches: true,
        media: query,
        addEventListener: () => {},
        removeEventListener: () => {},
        dispatchEvent: () => false,
      }) as unknown as MediaQueryList);
    try {
      render(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="front"
          pose="walk"
        />,
      );
      const preview = screen.getByRole('img', {
        name: TOWN_WORDING.previewDescription('front', 'idle'),
      });
      expect(preview).toHaveAttribute('data-fallback', 'true');
      expect(preview).toHaveAttribute('data-pose', 'idle');
    } finally {
      window.matchMedia = original;
    }
  });
});

function dispatchPointer(
  target: Element,
  type: 'pointerdown' | 'pointermove' | 'pointerup' | 'pointercancel',
  pointerId: number,
  clientX: number,
): void {
  const event = new MouseEvent(type, { bubbles: true, clientX });
  Object.defineProperty(event, 'pointerId', { value: pointerId });
  act(() => {
    target.dispatchEvent(event);
  });
}

function drawnScene(stub: StubRenderer): THREE.Scene {
  const call = stub.render.mock.calls.at(-1) as [THREE.Scene] | undefined;
  if (call === undefined) throw new Error('nothing drawn');
  return call[0];
}

function partSummary(scene: THREE.Scene): { names: string[]; meshes: number } {
  const names: string[] = [];
  let meshes = 0;
  scene.traverse((obj) => {
    if (/^(hair|outfit|gear):/.test(obj.name)) names.push(`${obj.name}#${String(obj.children.length)}`);
    if ((obj as { isMesh?: boolean }).isMesh === true) meshes += 1;
  });
  return { names: names.sort(), meshes };
}

function previewParts(appearance: typeof DEFAULT_KID_APPEARANCE) {
  const stub = stubRenderer();
  const scene = new AvatarPreviewScene({
    canvas: document.createElement('canvas'),
    createRenderer: () => stub.renderer,
    reducedMotion: false,
  });
  scene.setAppearance(appearance);
  const summary = partSummary(drawnScene(stub));
  scene.dispose();
  return summary;
}

describe('Plain-figure preview parts', () => {
  it('gives every hair style a different set of parts', () => {
    const ids = [
      'hair_short_messy',
      'hair_side_part',
      'hair_fade',
      'hair_curly_afro',
      'hair_bob',
      'hair_wavy_mid',
      'hair_long_straight',
      'hair_bun',
      'hair_braids',
    ];
    const seen = new Set<string>();
    for (const hairId of ids) {
      const { names } = previewParts({ ...DEFAULT_KID_APPEARANCE, hairId });
      expect(names.some((name) => name.startsWith(`hair:${hairId}#`))).toBe(true);
      seen.add(names.join(','));
    }
    expect(seen.size).toBe(ids.length);
  });

  it('gives every body a different outfit and each gear piece its own group', () => {
    const bodies = [
      'body_child',
      'body_kid_overalls',
      'body_kid_dress',
      'body_kid_hoodie',
      'body_toddler',
      'body_casual_tee',
      'body_hoodie',
      'body_casual_skirt',
      'body_work_shirt',
      'body_cardigan',
    ];
    for (const bodyId of bodies) {
      const { names } = previewParts({ ...DEFAULT_ADULT_APPEARANCE, bodyId, gearIds: [] });
      expect(names.some((name) => name.startsWith(`outfit:${bodyId}#`))).toBe(true);
    }
    const bare = previewParts({ ...DEFAULT_ADULT_APPEARANCE, gearIds: [] });
    const geared = previewParts({
      ...DEFAULT_ADULT_APPEARANCE,
      gearIds: ['acc_glasses_round', 'acc_cap', 'acc_backpack'],
    });
    expect(geared.meshes).toBeGreaterThan(bare.meshes);
    expect(geared.names).toEqual(
      expect.arrayContaining([
        expect.stringMatching(/^gear:acc_glasses_round#/),
        expect.stringMatching(/^gear:acc_cap#/),
        expect.stringMatching(/^gear:acc_backpack#/),
      ]),
    );
  });

  it('disposes the parts with the figure when the look changes', () => {
    const stub = stubRenderer();
    const scene = new AvatarPreviewScene({
      canvas: document.createElement('canvas'),
      createRenderer: () => stub.renderer,
      reducedMotion: false,
    });
    scene.setAppearance({ ...DEFAULT_KID_APPEARANCE, hairId: 'hair_bun' });
    const first = drawnScene(stub);
    scene.setAppearance({ ...DEFAULT_KID_APPEARANCE, hairId: 'hair_bob' });
    const hair = partSummary(first).names.filter((name) => name.startsWith('hair:'));
    expect(hair).toEqual([expect.stringMatching(/^hair:hair_bob#/)]);
    scene.dispose();
  });
});

describe('Preview lifecycle', () => {
  it('follows reduced motion without rebuilding the scene', () => {
    const original = window.matchMedia.bind(window);
    let reduced = false;
    const listeners = new Set<() => void>();
    window.matchMedia = ((query: string) =>
      ({
        get matches() {
          return reduced;
        },
        media: query,
        addEventListener: (_: string, listener: () => void) => listeners.add(listener),
        removeEventListener: (_: string, listener: () => void) => listeners.delete(listener),
        dispatchEvent: () => false,
      }) as unknown as MediaQueryList);
    const setReduced = vi.spyOn(AvatarPreviewScene.prototype, 'setReducedMotion');
    const disposed = vi.spyOn(AvatarPreviewScene.prototype, 'dispose');
    try {
      const stub = stubRenderer();
      const create = vi.fn((): THREE.WebGLRenderer => stub.renderer);
      render(
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="front"
          pose="idle"
          createRenderer={create}
        />,
      );
      expect(create).toHaveBeenCalledTimes(1);
      const canvas = document.querySelector('canvas');
      reduced = true;
      act(() => {
        listeners.forEach((listener) => {
          listener();
        });
      });
      expect(setReduced).toHaveBeenLastCalledWith(true);
      expect(create).toHaveBeenCalledTimes(1);
      expect(disposed).not.toHaveBeenCalled();
      expect(stub.forceContextLoss).not.toHaveBeenCalled();
      expect(document.querySelector('canvas')).toBe(canvas);
    } finally {
      setReduced.mockRestore();
      disposed.mockRestore();
      window.matchMedia = original;
    }
  });

  it('gives every scene its own canvas, including the Strict Mode replay and a remount', () => {
    const canvases: HTMLCanvasElement[] = [];
    const create = (canvas: HTMLCanvasElement): THREE.WebGLRenderer => {
      canvases.push(canvas);
      return stubRenderer().renderer;
    };
    const first = render(
      <StrictMode>
        <AvatarPreview3D
          appearance={DEFAULT_KID_APPEARANCE}
          direction="front"
          pose="idle"
          createRenderer={create}
        />
      </StrictMode>,
    );
    expect(canvases.length).toBeGreaterThanOrEqual(2);
    expect(new Set(canvases).size).toBe(canvases.length);
    expect(document.querySelectorAll('canvas')).toHaveLength(1);
    first.unmount();
    expect(document.querySelectorAll('canvas')).toHaveLength(0);

    const before = canvases.length;
    render(
      <AvatarPreview3D
        appearance={DEFAULT_KID_APPEARANCE}
        direction="front"
        pose="idle"
        createRenderer={create}
      />,
    );
    expect(canvases.length).toBe(before + 1);
    expect(new Set(canvases).size).toBe(canvases.length);
  });
});

describe('Adult home HUD', () => {
  it('keeps the map button last in the top row and moves closet and items to the second row', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({ ownedHomeItems: ['item_water'] });
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);

    const map = await screen.findByRole('button', { name: TOWN_WORDING.townMapButton });
    const actions = map.closest('.town-hud-actions');
    expect(actions).not.toBeNull();
    expect(actions?.lastElementChild?.contains(map)).toBe(true);

    const closet = screen.getByRole('button', { name: TOWN_WORDING.closetButton });
    const items = screen.getByRole('button', { name: TOWN_WORDING.homeItemsButton });
    for (const button of [closet, items]) {
      expect(button.closest('.town-hud-actions')).toBeNull();
      expect(button.closest('.town-hud-quest-row')).not.toBeNull();
    }
  });
});

describe('Active prop', () => {
  it('pauses the stage and the beat audio while inactive, and resumes when active again', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);

    const view = renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} active={false} />,
    );

    await waitFor(() => {
      expect(env.host.townStageFactory.creations).toHaveLength(1);
    });
    const stage = env.host.townStageFactory.creations[0]?.stage;
    await waitFor(() => {
      expect(stage?.active).toBe(false);
    });
    expect(env.host.clipPlayer.calls.some((call) => call.kind === 'stop')).toBe(true);

    // A line started while paused makes no sound and does not advance until the screen is active.
    tapRoomTarget(/Talk to Mami/i);
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 50));
    });
    const plays = (): number =>
      env.host.clipPlayer.calls.filter((call) => call.kind === 'play').length;
    expect(plays()).toBe(0);

    view.rerender(
      <CoquiProvider services={env.services}>
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} active={true} />
      </CoquiProvider>,
    );
    await waitFor(() => {
      expect(stage?.active).toBe(true);
    });
    await waitFor(() => {
      expect(env.host.clipPlayer.calls.filter((call) => call.kind === 'play').length).toBeGreaterThan(0);
    });
  });

  it('pauses the stage when the page goes to the background', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await waitFor(() => {
      expect(env.host.townStageFactory.creations).toHaveLength(1);
    });
    const stage = env.host.townStageFactory.creations[0]?.stage;
    await waitFor(() => {
      expect(stage?.active).toBe(true);
    });

    const hidden = vi.spyOn(document, 'hidden', 'get').mockReturnValue(true);
    act(() => {
      document.dispatchEvent(new Event('visibilitychange'));
    });
    await waitFor(() => {
      expect(stage?.active).toBe(false);
    });
    hidden.mockReturnValue(false);
    act(() => {
      document.dispatchEvent(new Event('visibilitychange'));
    });
    await waitFor(() => {
      expect(stage?.active).toBe(true);
    });
    hidden.mockRestore();
  });

  it('lists the targets for an adult save too', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    const dialog = openRoomTargets();
    expect(within(dialog).getAllByRole('button').length).toBeGreaterThan(1);
  });

  it('never starts the mic when the screen went inactive during the availability check', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
    });
    const env = createTownTestEnv({ pack, initialSave: save, a1Done: false });
    await writeSaveToStore(env.townSpaceStore, save);
    const listener = env.host.speechListener;
    let release: (value: boolean) => void = () => {};
    const availability = vi.spyOn(listener, 'available').mockImplementation(
      () =>
        new Promise<boolean>((resolve) => {
          release = resolve;
        }),
    );

    const view = renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} active={true} />,
    );
    act(() => {
      env.townEngine.startSpeakingChallenge({
        targetWordId: 'item_water',
        promptText: '¿Qué quieres?',
      });
    });
    // The house on this screen asks the device once for itself; the mic press asks one more time.
    const mic = await screen.findByRole('button', { name: /Microphone/i });
    const askedBefore = availability.mock.calls.length;
    fireEvent.click(mic);
    expect(availability).toHaveBeenCalledTimes(askedBefore + 1);

    view.rerender(
      <CoquiProvider services={env.services}>
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} active={false} />
      </CoquiProvider>,
    );
    await act(async () => {
      release(true);
      await new Promise((resolve) => setTimeout(resolve, 20));
    });
    expect(listener.calls).toHaveLength(0);
  });
});

function houseQuestSave(step: string, questNumber: number) {
  return makeKidTownSave({
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber,
        scriptState: { scriptVersion: 4, step, headlessPhase: 'task', headlessBeats: [] },
      },
    },
  });
}

describe('Calm room HUD', () => {
  it('shows only the room plate and the goal ring while a house quest is played (Day 1)', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    const view = renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    const ring = await screen.findByRole('button', { name: /^Goal:/ });
    const top = view.container.querySelector('.town-hud-top');
    if (!(top instanceof HTMLElement)) throw new Error('no top bar');
    expect(top).toHaveAttribute('data-mode', 'scripted');

    // Where you are, and how far along the goal is.
    const plate = within(top).getByRole('button', { name: /^House map, currently in / });
    expect(plate).toHaveClass('town-room-plate');
    expect(plate.textContent.length).toBeGreaterThan(3);
    expect(ring.textContent).toMatch(/^\d+\/\d+$/);

    // No clock, no needs ring, no map button, no coins, no wide goal sentence, no second row.
    expect(top.textContent).not.toContain(TOWN_WORDING.dayLabel(save.townDay));
    expect(top.textContent).not.toMatch(/Morning/);
    expect(top.querySelector('.town-needs-ring')).toBeNull();
    expect(within(top).queryByRole('button', { name: TOWN_WORDING.townMapButton })).toBeNull();
    expect(top.querySelector('.town-hud-quest-row')).toBeNull();
    expect(top.querySelector('.town-quest-prompt')).toBeNull();
    // The goal's sentence is read out by the ring, never drawn in the bar.
    const sentence = (ring.getAttribute('aria-label') ?? '').replace(/^Goal:\s*/, '');
    expect(sentence.length).toBeGreaterThan(3);
    expect(top.textContent).not.toContain(sentence);

    // The list of what is in the room is still there for the keyboard, drawn off screen.
    const search = within(top).getByRole('button', { name: TOWN_WORDING.roomTargetsLabel });
    expect(search.closest('.town-hud-chip--quiet')).not.toBeNull();
    // Only the two things draw: every other control in the bar is in the off-screen chip.
    const drawn = within(top)
      .getAllByRole('button')
      .filter((button) => button.closest('.town-hud-chip--quiet') === null);
    expect(drawn).toEqual([plate, ring]);
  });

  it('reaches the list of what is in the room by touch through the list of rooms', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    fireEvent.click(await screen.findByRole('button', { name: /^House map, currently in / }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsOpenButton }));
    const sheet = screen.getByRole('dialog', { name: TOWN_WORDING.roomTargetsLabel });
    expect(within(sheet).getAllByRole('button', { name: /^Tap / }).length).toBeGreaterThan(0);
  });

  it('shows the free-roam chrome once no house quest is being played', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({ ownedHomeItems: ['item_water'] });
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);
    const view = renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await screen.findByRole('button', { name: TOWN_WORDING.townMapButton });
    const top = view.container.querySelector('.town-hud-top');
    if (!(top instanceof HTMLElement)) throw new Error('no top bar');
    expect(top).toHaveAttribute('data-mode', 'free');
    expect(top.querySelector('.town-room-plate')).not.toBeNull();
    expect(top.querySelector('.town-needs-ring')).not.toBeNull();
    expect(within(top).getByRole('button', { name: TOWN_WORDING.closetButton })).toBeInTheDocument();
    expect(within(top).getByRole('button', { name: TOWN_WORDING.homeItemsButton })).toBeInTheDocument();
    // The clock pill is gone here too, and nothing in the bar is the orange map disc.
    expect(top.querySelector('.town-clock-pill')).toBeNull();
    expect(top.querySelector('.noche-map-disc')).toBeNull();
  });
});

describe('Progressive quest sheet', () => {
  for (const { step, quest } of [
    { step: 'q0SayMami', quest: 0 },
    { step: 'q5WaterBig', quest: 5 },
  ]) {
    it(`lists only quests 0 to ${String(quest)} at quest ${String(quest)}`, async () => {
      const pack = await loadActiveSpanishTownPack();
      const save = houseQuestSave(step, quest);
      const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
      await writeSaveToStore(env.townSpaceStore, save);
      renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
      fireEvent.click(await screen.findByRole('button', { name: /^Goal:/ }));
      const sheet = screen.getByRole('dialog');
      const cards = [...sheet.querySelectorAll('.town-quest-card')];
      expect(cards).toHaveLength(quest + 1);
      // The one in play comes first and is the only one marked as the current task.
      expect(cards[0]).toHaveAttribute('data-active', 'true');
      expect(cards.filter((card) => card.getAttribute('data-active') === 'true')).toHaveLength(1);
      expect(cards.filter((card) => card.getAttribute('data-done') === 'true')).toHaveLength(quest);
      expect(within(sheet).getAllByText(TOWN_WORDING.questCardActiveLabel)).toHaveLength(1);
      expect(within(sheet).queryAllByText(TOWN_WORDING.questCardDoneLabel)).toHaveLength(quest);
      // The two controls: tips on or off, and how the room works.
      expect(within(sheet).getByRole('switch', { name: TOWN_WORDING.tipsWhilePlaying })).toBeChecked();
      fireEvent.click(within(sheet).getByRole('button', { name: TOWN_WORDING.howItWorks }));
      expect(sheet.querySelectorAll('.town-quest-instructions li').length).toBeGreaterThan(3);
      expect(sheet.querySelector('.town-quest-card')).toBeNull();
    });
  }

  it('shows each reached quest its prop cues in the pack’s words, and none of a later quest', async () => {
    const pack = await loadActiveSpanishTownPack();
    const quest = 5;
    const save = houseQuestSave('q5WaterBig', quest);
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    fireEvent.click(await screen.findByRole('button', { name: /^Goal:/ }));
    const sheet = screen.getByRole('dialog');
    const cards = [...sheet.querySelectorAll('.town-quest-card')];
    // The one in play first, then the finished ones, newest first.
    const reached = [5, 4, 3, 2, 1, 0].map((number) => {
      const def = FAMILY_HOUSE_QUEST_DEFS.find((entry) => entry.questNumber === number);
      if (def === undefined) throw new Error(`no quest ${String(number)}`);
      return def;
    });
    expect(cards).toHaveLength(reached.length);
    const cuesOf = (root: Element): HTMLElement[] => [
      ...root.querySelectorAll<HTMLElement>('[data-testid="town-quest-cue"]'),
    ];

    reached.forEach((def, index) => {
      const card = cards[index];
      if (card === undefined) throw new Error('missing card');
      const cues = cuesOf(card);
      // Every cue is a thing or word of this quest, named the way the pack names it.
      expect(def.iconItemIds.length).toBeGreaterThan(0);
      expect(cues.map((cue) => cue.getAttribute('data-item'))).toEqual(def.iconItemIds);
      expect(cues.map((cue) => cue.textContent)).toEqual(
        def.iconItemIds.map((itemId) => pack.items[itemId]?.lemma),
      );
      expect(resolveQuestCues(pack, def).map((cue) => cue.itemId)).toEqual(def.iconItemIds);
      for (const cue of cues) {
        // Course text, never translated by the browser.
        const word = cue.querySelector('[translate="no"]');
        expect(word).not.toBeNull();
        expect(word).toHaveAttribute('lang', pack.language.code);
        // A plain label: not a button, so it needs no touch box and is never a dead tap.
        expect(cue.querySelector('button, [role="button"], [tabindex]')).toBeNull();
        expect(cue.closest('button')).toBeNull();
      }
      // The words to tap are still the sentence's own, in the kit's 48 px word buttons.
      expect(card.querySelectorAll('.town-quest-card__caption button').length).toBeGreaterThan(0);
      expect(
        within(card as HTMLElement).getByRole('list', { name: TOWN_WORDING.questCardCuesSemantic }),
      ).toBeInTheDocument();
    });

    // Quest 5 itself: the two sizes its planters are told apart by.
    const active = cards[0];
    if (active === undefined) throw new Error('no active card');
    expect(active).toHaveAttribute('data-active', 'true');
    expect(cuesOf(active).map((cue) => cue.textContent)).toEqual(['grande', 'pequeña']);

    // Nothing of a quest the story has not reached: no card, and no cue of its own.
    const reachedItems = new Set(reached.flatMap((def) => def.iconItemIds));
    const laterOnly = FAMILY_HOUSE_QUEST_DEFS.filter((def) => def.questNumber > quest)
      .flatMap((def) => def.iconItemIds)
      .filter((itemId) => !reachedItems.has(itemId));
    expect(laterOnly).toContain('phrase_please');
    expect(laterOnly).toContain('item_soap');
    const shown = cuesOf(sheet);
    expect(shown).toHaveLength(reached.reduce((sum, def) => sum + def.iconItemIds.length, 0));
    for (const itemId of laterOnly) {
      expect(shown.some((cue) => cue.getAttribute('data-item') === itemId), itemId).toBe(false);
    }
    expect(shown.some((cue) => cue.textContent === 'por favor')).toBe(false);
    expect(shown.some((cue) => cue.textContent === 'jabón')).toBe(false);
  });

  it('at the first quest the only cue is Mamá', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = houseQuestSave('q0SayMami', 0);
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    fireEvent.click(await screen.findByRole('button', { name: /^Goal:/ }));
    const sheet = screen.getByRole('dialog');
    const cues = [...sheet.querySelectorAll('[data-testid="town-quest-cue"]')];
    expect(cues.map((cue) => cue.textContent)).toEqual(['mamá']);
  });

  it('gives no cue for an item the pack does not have', async () => {
    const pack = await loadActiveSpanishTownPack();
    const def = {
      id: 'quest_probe',
      questNumber: 0,
      labelKey: 'q00_1_u1',
      iconItemIds: ['item_door', 'item_not_in_pack', 'item_door'],
      stepsTotal: 1,
    };
    expect(resolveQuestCues(pack, def)).toEqual([{ itemId: 'item_door', word: 'puerta' }]);
  });
});
