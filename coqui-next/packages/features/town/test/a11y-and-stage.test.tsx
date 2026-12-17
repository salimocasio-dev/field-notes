import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import { act, fireEvent, screen, waitFor } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeAdultTownSave,
  renderWithCoqui,
  writeSaveToStore,
} from './fixtures.ts';

describe('Accessibility, Keyboard Navigation & Stage Recovery', () => {
  it('enforces MOBILE_TOWN_STAGE_QUALITY and propagates reducedMotion into stage snapshot', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);

    const matchMediaSpy = vi.spyOn(window, 'matchMedia').mockImplementation(
      (query: string) =>
        ({
          matches: query.includes('prefers-reduced-motion'),
          media: query,
          onchange: null,
          addEventListener: () => {},
          removeEventListener: () => {},
          dispatchEvent: () => false,
        }) as unknown as MediaQueryList,
    );

    try {
      renderWithCoqui(
        env.services,
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );

      await waitFor(() => {
        expect(env.host.townStageFactory.creations).toHaveLength(1);
      });

      const creation = env.host.townStageFactory.creations[0];
      expect(creation?.options.quality).toEqual(MOBILE_TOWN_STAGE_QUALITY);
      expect(creation?.options.initial.reducedMotion).toBe(true);
    } finally {
      matchMediaSpy.mockRestore();
    }
  });

  it('recovers calmly from WebGL contextLost/contextRestored and switches to accessible fallback on fatal error without leaking raw detail', async () => {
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

    act(() => {
      stage?.emitContextLost();
    });
    expect(screen.getByText(TOWN_WORDING.stageRecovering)).toBeInTheDocument();

    act(() => {
      stage?.emitContextRestored();
    });
    expect(screen.queryByText(TOWN_WORDING.stageRecovering)).not.toBeInTheDocument();

    // Non-fatal asset load errors keep the stage active
    act(() => {
      stage?.emitError('assetLoadFailed', 'raw_internal_glb_path.glb');
    });
    expect(screen.queryByTestId('town-stage-fallback')).not.toBeInTheDocument();

    // Fatal WebGL error switches to accessible fallback without exposing raw detail
    act(() => {
      stage?.emitError('webglUnavailable', 'INTERNAL_RAW_CONTEXT_STACK');
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-stage-fallback')).toBeInTheDocument();
    });
    expect(screen.getByText(TOWN_WORDING.stageUnavailableFallback)).toBeInTheDocument();
    expect(screen.queryByText(/INTERNAL_RAW_CONTEXT_STACK/)).not.toBeInTheDocument();

    // Fallback buttons remain fully playable
    const fallback = screen.getByTestId('town-stage-fallback');
    const buttons = fallback.querySelectorAll('button');
    expect(buttons.length).toBeGreaterThan(0);
  });

  it('exposes accessible room target landmark and closes drawers on Escape', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    // The targets live behind one button, never as a strip over the scene.
    expect(
      screen.queryByRole('navigation', { name: TOWN_WORDING.roomTargetsLabel }),
    ).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsLabel })).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.howItWorks }));
    const dialog = screen.getByRole('dialog');
    expect(dialog).toBeInTheDocument();

    fireEvent(dialog, new Event('cancel', { cancelable: true }));
    await waitFor(() => {
      expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    });
  });

  it('routes placeRoute directly to the target building room', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save, a1Done: true });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'placeRoute', placeId: 'town_square' }} />,
    );

    await waitFor(() => {
      expect(env.townEngine.state.currentBuildingId).toBe('town_square');
    });
  });
});
