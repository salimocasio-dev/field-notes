import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { CoquiProvider } from '@coqui/wiring';
import type * as THREE from 'three';
import { describe, expect, it, vi } from 'vitest';
import {
  AvatarPreview3D,
  AvatarPreviewScene,
  DEFAULT_KID_APPEARANCE,
  TOWN_WORDING,
  TownEntryScreen,
} from '../src/index.ts';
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

  it('opens the quest sheet from the quest prompt under the room pill', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    await writeSaveToStore(env.townSpaceStore, save);
    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    const prompt = await screen.findByRole('button', { name: /^Goal:/ });
    expect(prompt).toHaveClass('town-quest-prompt');
    expect(prompt.querySelector('[translate="no"]')).not.toBeNull();
    expect(prompt.textContent).toMatch(/\d+\/\d+/);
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
});
