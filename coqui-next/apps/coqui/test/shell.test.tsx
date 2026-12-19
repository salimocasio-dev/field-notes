import { languageProgressKey, LEGACY_PALABRAS_KEY } from '@coqui/contracts';
import { openWebStorage } from '@coqui/platform';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { StrictMode, useEffect } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { checkModules, chromeFor, moduleFor } from '../src/modules/registry.ts';
import type { AppModule } from '../src/modules/types.ts';
import { createHashRouter } from '../src/nav/hash-router.ts';
import { tabRoute, type ShellRoute } from '../src/nav/routes.ts';
import { App } from '../src/shell/App.tsx';
import { createRunController } from '../src/start/controller.ts';
import type { Host } from '../src/start/host.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { fakeHost, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';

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

/** What the Town part of these tests did: it is a stand-in, so that the shell alone is under test. */
const townLog = { mounts: 0, unmounts: 0 };

function TownStandIn() {
  useEffect(() => {
    townLog.mounts += 1;
    return () => {
      townLog.unmounts += 1;
    };
  }, []);
  return <p>the town part</p>;
}

const townStandIn: AppModule = {
  id: 'town',
  chrome: 'tabBar',
  owns: (route) =>
    route.type === 'placeRoute' ||
    (route.type === 'tabRoute' && (route.tab === 'town' || route.tab === 'map')),
  load: () => Promise.resolve({ Screen: TownStandIn }),
};

async function open(
  modules: readonly AppModule[] = [townStandIn],
  seed: Parameters<typeof fakeHost>[0] = {},
  { welcomed = true }: { welcomed?: boolean } = {},
) {
  townLog.mounts = 0;
  townLog.unmounts = 0;
  const made = fakeHost(seed);
  const { host } = made;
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
  if (welcomed) {
    // The welcome is asked once per app: these tests are about the shell behind it.
    const finished = await vi.waitFor(() => {
      const state = controller.get();
      if (state.phase !== 'ready') throw new Error('not started');
      return state.run.services.progressStore;
    }, { timeout: 5000 });
    act(() => {
      finished.setSetting('bienvenida', 1);
    });
  }
  // A whole start reads every file of the course: slower than the default five seconds' third.
  await vi.waitFor(
    async () => {
      await settle();
      expect(screen.getByRole('tablist')).toBeTruthy();
    },
    { timeout: 5000 },
  );
  await settle();
  return { ...made, router, controller };
}

const tab = (name: string) => screen.getByRole('tab', { name });
const press = async (name: string) => {
  act(() => {
    fireEvent.click(tab(name));
  });
  await settle();
};

describe('shell', { timeout: 30000 }, () => {
  it('opens on the Town part, the map tab chosen', async () => {
    await open();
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
    expect(screen.getByText('the town part')).toBeTruthy();
    expect(screen.queryByRole('heading')).toBeNull();
  });

  it('says a part is missing, and goes back to the Town that was put away', async () => {
    await open();
    // Strict mode mounts it twice at first.
    const first = townLog.mounts - townLog.unmounts;
    expect(first).toBe(1);
    await press('Palabras');
    expect(screen.getByRole('heading').textContent).toBe('Palabras');
    expect(screen.getByText('This part is not in this build yet.')).toBeTruthy();
    // The Town is not kept running under another screen: its state is the engine's.
    expect(screen.queryByText('the town part')).toBeNull();
    expect(townLog.mounts - townLog.unmounts).toBe(0);
    act(() => {
      fireEvent.click(screen.getByRole('button', { name: 'Back to Town' }));
    });
    await vi.waitFor(async () => {
      await settle();
      expect(window.location.hash).toBe('#/town');
      expect(screen.queryByRole('heading')).toBeNull();
    });
    expect(screen.getByText('the town part')).toBeTruthy();
    expect(townLog.mounts - townLog.unmounts).toBe(1);
  });

  it('shows the centre tab chosen on the map and on a place, and sends it to the Town', async () => {
    await open();
    await press('Palabras');
    await press('Pueblo');
    expect(window.location.hash).toBe('#/town');
    act(() => {
      window.location.hash = '#/map';
    });
    await vi.waitFor(async () => {
      await settle();
      expect(screen.getAllByRole('tab')[2]?.getAttribute('aria-selected')).toBe('true');
    });
    expect(screen.getByText('the town part')).toBeTruthy();
  });

  it('passes the layout of a part to its screen, and nothing when it asks for none', async () => {
    const asking: AppModule = { ...townStandIn, layout: { aboveBar: true, bleed: true, sideMargins: true } };
    await open([asking]);
    const screen = document.querySelector('main.coqui-screen');
    expect(screen?.getAttribute('data-above')).toBe('true');
    expect(screen?.getAttribute('data-bleed')).toBe('true');
    expect(screen?.getAttribute('data-margins')).toBe('true');
    cleanup();
    await open();
    const plain = document.querySelector('main.coqui-screen');
    expect(plain?.getAttribute('data-bar')).toBe('true');
    expect(plain?.hasAttribute('data-above')).toBe(false);
    expect(plain?.hasAttribute('data-bleed')).toBe(false);
    expect(plain?.hasAttribute('data-margins')).toBe(false);
  });

  it('says progress is not being saved over the Town, and over nothing else', async () => {
    const memory = new MemoryStorage();
    memory.setItem(
      `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`,
      encodeSave(makeSave()),
    );
    const { controller } = await open([townStandIn], { storage: memory });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('the run is not ready');
    expect(screen.queryByRole('status', { name: '' })).toBeNull();
    memory.setItem = () => {
      throw new DOMException('the storage is full', 'QuotaExceededError');
    };
    await act(async () => {
      state.run.engine.dispatch({ type: 'travelTo', buildingId: 'grocery_store', roomId: null });
      await state.run.engine.flushWrites();
    });
    expect(screen.getByText('Progress is not being saved on this device.')).toBeTruthy();
    await press('Palabras');
    expect(screen.queryByText('Progress is not being saved on this device.')).toBeNull();
  });

  it('keeps the language, and says so on every tab, when a pack link meets a device that is not saving', async () => {
    const memory = new MemoryStorage();
    const townKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
    memory.setItem(townKey, encodeSave(makeSave()));
    const { controller } = await open([townStandIn], { storage: memory });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('the run is not ready');
    const { run } = state;
    const take = memory.setItem.bind(memory);
    memory.setItem = (key, value) => {
      if (key === languageProgressKey('es') || key === townKey) {
        throw new DOMException('the storage is full', 'QuotaExceededError');
      }
      take(key, value);
    };
    await act(async () => {
      run.extras.progressStores.forLanguage(run.services.language).markMet('perro');
      run.engine.dispatch({ type: 'travelTo', buildingId: 'grocery_store', roomId: null });
      await run.engine.flushWrites();
    });
    expect(screen.getByText('Progress is not being saved on this device.')).toBeTruthy();

    act(() => {
      window.location.hash = '#/town?pack=fr';
    });
    const kept = 'The language did not change. Your progress is not being saved on this device.';
    await vi.waitFor(async () => {
      await settle();
      expect(screen.getByText(kept)).toBeTruthy();
    });
    // The one line, in place of the plain one, and the run is still Spanish.
    expect(document.querySelectorAll('.town-unsaved')).toHaveLength(1);
    expect(screen.queryByText('Progress is not being saved on this device.')).toBeNull();
    expect(run.services.language.code).toBe('es');
    expect(run.extras.progressStores.currentLanguageCode).toBe('es');
    expect(controller.get()).toMatchObject({ phase: 'ready', number: 1 });
    await press('Palabras');
    expect(screen.getByText(kept)).toBeTruthy();
    expect(document.querySelectorAll('.town-unsaved')).toHaveLength(1);
    await press('Yo');
    expect(screen.getByText(kept)).toBeTruthy();

    // The device takes writes again: the next choice switches, and the line is gone with the run.
    memory.setItem = take;
    act(() => {
      window.location.hash = '#/town?pack=fr';
    });
    await vi.waitFor(async () => {
      await settle();
      const next = controller.get();
      expect(next.phase === 'ready' && next.run.services.language.code).toBe('fr');
    });
    expect(screen.queryByText(kept)).toBeNull();
  });

  it('walks to the Town from the centre tab however far away', async () => {
    await open();
    await press('Yo');
    await press('Pueblo');
    expect(window.location.hash).toBe('#/town');
    expect(screen.getByText('the town part')).toBeTruthy();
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

describe('a start that fails', { timeout: 30000 }, () => {
  const failedWith = async (breaks: Partial<Host>) => {
    const controller = createRunController(
      { ...fakeHost().host, ...breaks },
      { navigator: { go: () => undefined, back: () => undefined } },
    );
    const router = createHashRouter(window, () => false);
    close.push(() => {
      router.dispose();
    });
    render(<App host={fakeHost().host} controller={controller} router={router} modules={[townStandIn]} />);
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

describe('a pack asked for in the address', { timeout: 30000 }, () => {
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

describe('modules', { timeout: 30000 }, () => {
  const owns = (tabName: string) => (route: ShellRoute) =>
    route.type === 'tabRoute' && route.tab === tabName;

  it('shows the part that owns the address', async () => {
    const words: AppModule = {
      id: 'words',
      owns: owns('words'),
      load: () => Promise.resolve({ Screen: () => <p>the words part</p> }),
    };
    await open([townStandIn, words]);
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
    await open([townStandIn, words]);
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

  it('canonicalizes unknown or malformed hashes to #/town in the shell', async () => {
    window.history.replaceState(null, '', '#/unknown-route');
    await open();
    expect(window.location.hash).toBe('#/town');
    expect(screen.getByText('the town part')).toBeTruthy();

    act(() => {
      window.location.hash = '#/%E0%A4%A';
    });
    await vi.waitFor(async () => {
      await settle();
      expect(window.location.hash).toBe('#/town');
    });
  });

  it('centers PartLoading inside a .state-screen wrapper while a part loads', async () => {
    let resolveLoad!: (loaded: { Screen: () => null }) => void;
    const slow: AppModule = {
      id: 'words',
      owns: owns('words'),
      load: () =>
        new Promise((resolve) => {
          resolveLoad = resolve;
        }),
    };
    await open([townStandIn, slow]);
    await press('Palabras');
    const status = screen.getByRole('status', { name: 'Loading' });
    expect(status.closest('.state-screen')).not.toBeNull();
    resolveLoad({ Screen: () => null });
    await settle();
  });

  it('keeps the bar under tabs, and gives other screens the whole window', () => {
    expect(chromeFor(tabRoute('me'), null)).toBe('tabBar');
    expect(chromeFor({ type: 'videosRoute' }, null)).toBe('full');
  });
});
