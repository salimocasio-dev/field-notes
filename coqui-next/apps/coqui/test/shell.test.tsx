import { LEGACY_PALABRAS_KEY, type AppRoute } from '@coqui/contracts';
import { openWebStorage } from '@coqui/platform';
import { FakeTownStageFactory } from '@coqui/testing';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { StrictMode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { checkModules, chromeFor, moduleFor } from '../src/modules/registry.ts';
import type { AppModule } from '../src/modules/types.ts';
import { createHashRouter } from '../src/nav/hash-router.ts';
import { tabRoute } from '../src/nav/routes.ts';
import { App } from '../src/shell/App.tsx';
import { createRunController } from '../src/start/controller.ts';
import type { Host } from '../src/start/host.ts';
import { fakeHost, MemoryStorage } from './fake-host.ts';

const close: (() => void)[] = [];
/** What React and the app reported: a test that means to cause some takes them out. */
const errors: unknown[][] = [];

beforeEach(() => {
  vi.spyOn(console, 'error').mockImplementation((...said) => {
    errors.push(said);
  });
  window.history.replaceState(null, '', '#/town');
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(393);
  vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(852);
});

afterEach(() => {
  cleanup();
  for (const stop of close.splice(0)) stop();
  expect(errors.splice(0)).toEqual([]);
});

const settle = () =>
  act(async () => {
    await new Promise((done) => setTimeout(done, 0));
  });

async function open(modules: readonly AppModule[] = []) {
  const made = fakeHost();
  const stages = new FakeTownStageFactory<HTMLElement>();
  const host = { ...made.host, stageFactory: stages };
  const router = createHashRouter(window, (route) => moduleFor(route, modules) !== null);
  const controller = createRunController(host, { navigator: router.navigator });
  close.push(() => {
    router.dispose();
    const state = controller.get();
    if (state.phase === 'ready') void state.run.dispose();
  });
  render(
    <StrictMode>
      <App host={host} controller={controller} router={router} modules={modules} />
    </StrictMode>,
  );
  expect(screen.getByRole('status').textContent).toBe('Getting your course');
  act(() => {
    controller.start();
  });
  await vi.waitFor(async () => {
    await settle();
    expect(screen.getByRole('tablist')).toBeTruthy();
  });
  await settle();
  const live = () => stages.creations.map(({ stage }) => stage).filter((stage) => !stage.disposed);
  return { ...made, router, controller, stages, live };
}

const tab = (name: string) => screen.getByRole('tab', { name });
const press = async (name: string) => {
  act(() => {
    fireEvent.click(tab(name));
  });
  await settle();
};

describe('shell', () => {
  it('opens on the Town: one live room behind the bar, the map tab chosen', async () => {
    const { live } = await open();
    const tabs = screen.getAllByRole('tab');
    expect(tabs.map((one) => one.getAttribute('data-tab'))).toEqual([
      'library',
      'words',
      'map',
      'speak',
      'me',
    ]);
    expect(tabs.map((one) => one.getAttribute('aria-selected'))).toEqual([
      'false',
      'false',
      'true',
      'false',
      'false',
    ]);
    expect(live()).toHaveLength(1);
    expect(live()[0]?.active).toBe(true);
    expect(screen.queryByRole('heading')).toBeNull();
  });

  it('says a part is missing, and goes back to the Town that paused', async () => {
    const { live, stages } = await open();
    await press('Palabras');
    expect(screen.getByRole('heading').textContent).toBe('Palabras');
    expect(screen.getByText('This part is not in this build yet.')).toBeTruthy();
    expect(live()[0]?.active).toBe(false);
    const made = stages.creations.length;
    act(() => {
      fireEvent.click(screen.getByRole('button', { name: 'Back to Town' }));
    });
    await vi.waitFor(async () => {
      await settle();
      expect(window.location.hash).toBe('#/town');
      expect(screen.queryByRole('heading')).toBeNull();
    });
    expect(live()[0]?.active).toBe(true);
    expect(stages.creations).toHaveLength(made);
  });

  it('pauses the room when the app leaves the screen', async () => {
    const { live, lifecycle } = await open();
    act(() => {
      lifecycle.move('background');
    });
    expect(live()[0]?.active).toBe(false);
  });

  it('walks to a tapped floor point and pulses a tapped thing', async () => {
    const { live } = await open();
    const stage = live()[0];
    const npc = stage?.snapshot.actors.find((actor) => actor.kind === 'player');
    act(() => {
      const floor = npc?.position ?? { x: 0, y: 0 };
      stage?.emitTap({ kind: 'point', point: floor }, floor);
      stage?.emitTap({ kind: 'actor', id: 'player' }, { x: 0, y: 0 });
    });
    expect(stage?.commands.map((command) => command.type)).toEqual(['walkTo', 'pulse']);
  });

  it('keeps the bar when the room cannot be drawn, and tries again', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    const { live } = await open();
    act(() => {
      live()[0]?.emitError('webglUnavailable', 'gone');
    });
    expect(screen.getByRole('alert').textContent).toBe(
      'The Town could not load.',
    );
    expect(screen.getByRole('tablist')).toBeTruthy();
    act(() => {
      fireEvent.click(screen.getByRole('button', { name: 'Try again' }));
    });
    await settle();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(live()).toHaveLength(1);
  });

  it('moves focus along the bar with the arrow keys, never mirrored', async () => {
    await open();
    const map = screen.getAllByRole('tab')[2];
    map?.focus();
    fireEvent.keyDown(map as HTMLElement, { key: 'ArrowRight' });
    expect(document.activeElement?.getAttribute('data-tab')).toBe('speak');
    fireEvent.keyDown(document.activeElement as Element, { key: 'End' });
    fireEvent.keyDown(document.activeElement as Element, { key: 'ArrowRight' });
    expect(document.activeElement?.getAttribute('data-tab')).toBe('library');
    fireEvent.keyDown(document.activeElement as Element, { key: 'ArrowLeft' });
    expect(document.activeElement?.getAttribute('data-tab')).toBe('me');
  });
});

describe('a start that fails', () => {
  const failedWith = async (breaks: Partial<Host>) => {
    const controller = createRunController(
      { ...fakeHost().host, ...breaks },
      { navigator: { go: () => undefined, back: () => undefined } },
    );
    const router = createHashRouter(window, () => false);
    close.push(() => {
      router.dispose();
    });
    render(<App host={fakeHost().host} controller={controller} router={router} modules={[]} />);
    act(() => {
      controller.start();
    });
    await vi.waitFor(async () => {
      await settle();
      expect(screen.getByRole('button', { name: 'Try again' })).toBeTruthy();
    });
    expect(errors.splice(0)).toHaveLength(1);
    return screen.getByRole('alert').textContent;
  };

  it('says the course could not load', async () => {
    const offline = () => Promise.reject(new Error('offline'));
    expect(await failedWith({ readText: offline })).toBe(
      'Coquí could not load. Check your connection.',
    );
  });

  it('says so when the old progress could not be copied', async () => {
    // A browser storage that holds the old save and takes nothing new.
    const memory = new MemoryStorage();
    memory.values.set(LEGACY_PALABRAS_KEY, '{"v":1}');
    memory.setItem = () => {
      throw new DOMException('the storage is full', 'QuotaExceededError');
    };
    const openStorage = () => Promise.resolve(openWebStorage(memory));
    expect(await failedWith({ openStorage })).toBe(
      'Your saved progress could not be opened. Nothing was lost. ' +
        'Check that this device has free space.',
    );
  });
});

describe('a pack asked for in the address', () => {
  const inFrench = async (controller: ReturnType<typeof createRunController>) => {
    await vi.waitFor(async () => {
      await settle();
      const state = controller.get();
      expect(state.phase === 'ready' && state.run.services.language.code).toBe('fr');
      expect(screen.getByRole('tablist')).toBeTruthy();
    });
    expect(window.location.hash).toBe('#/town');
  };

  it('is chosen on a cold start', async () => {
    window.history.replaceState(null, '', '#/town?pack=fr');
    const { controller } = await open();
    await inFrench(controller);
  });

  it('is chosen when the address changes on the Town', async () => {
    const { controller } = await open();
    act(() => {
      window.location.hash = '#/town?pack=fr';
    });
    await inFrench(controller);
  });

  it('is left alone, and taken out of the address, when unknown', async () => {
    const { controller } = await open();
    act(() => {
      window.location.hash = '#/town?pack=xx';
    });
    await vi.waitFor(async () => {
      await settle();
      expect(window.location.hash).toBe('#/town');
    });
    const state = controller.get();
    expect(state.phase === 'ready' && state.number).toBe(1);
  });
});

describe('modules', () => {
  const owns = (tabName: string) => (route: AppRoute) =>
    route.type === 'tabRoute' && route.tab === tabName;

  it('shows the part that owns the address', async () => {
    const words: AppModule = {
      id: 'words',
      owns: owns('words'),
      load: () => Promise.resolve({ Screen: () => <p>the words part</p> }),
    };
    await open([words]);
    await press('Palabras');
    expect(screen.getByText('the words part')).toBeTruthy();
    expect(screen.getByRole('tablist')).toBeTruthy();
  });

  it('keeps a failing part inside its own screen', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    let loads = 0;
    const words: AppModule = {
      id: 'words',
      owns: owns('words'),
      load: () => {
        loads += 1;
        if (loads === 1) return Promise.reject(new Error('offline'));
        return Promise.resolve({
          Screen: () => {
            throw new Error('broken screen');
          },
        });
      },
    };
    await open([words]);
    await press('Palabras');
    expect(screen.getByRole('alert')).toBeTruthy();
    const before = loads;
    act(() => {
      fireEvent.click(screen.getByRole('button', { name: 'Try again' }));
    });
    await settle();
    expect(loads).toBeGreaterThan(before);
    expect(screen.getByRole('alert')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Back to Town' })).toBeTruthy();
    expect(screen.getByRole('tablist')).toBeTruthy();
    // The failures this test causes, and nothing else.
    const caused = (said: unknown[]) => said.some((one) => /offline|broken screen/.test(String(one)));
    expect(errors.splice(0).filter((said) => !caused(said))).toEqual([]);
  });

  it('refuses two owners of one address', () => {
    const one = (id: string): AppModule => ({
      id,
      owns: owns('me'),
      load: () => Promise.reject(new Error('unused')),
    });
    expect(() => {
      checkModules([one('a'), one('b')]);
    }).toThrow('a and b both own the tabRoute address.');
  });

  it('keeps the bar under tabs, and gives other screens the whole window', () => {
    expect(chromeFor(tabRoute('me'), null)).toBe('tabBar');
    expect(chromeFor({ type: 'videosRoute' }, null)).toBe('full');
  });
});
