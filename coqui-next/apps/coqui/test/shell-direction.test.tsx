// The page takes the course language's direction and code. The English interface (the shell and its
// tab bar) stays left to right, as in the Flutter app.
import { openWebStorage } from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import { FakeClock } from '@coqui/testing';
import { act, cleanup, render } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { createHashRouter } from '../src/nav/hash-router.ts';
import { App } from '../src/shell/App.tsx';
import { createRunController } from '../src/start/controller.ts';
import { fakeHost, MemoryStorage } from './fake-host.ts';
import { SEED_NOW } from './helpers.ts';

const close: (() => void)[] = [];

beforeEach(() => {
  window.history.replaceState(null, '', '#/town');
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(393);
  vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(852);
});

afterEach(() => {
  cleanup();
  for (const stop of close.splice(0)) stop();
  document.documentElement.removeAttribute('dir');
  document.documentElement.removeAttribute('lang');
  vi.restoreAllMocks();
});

const root = () => document.querySelector('[data-noche-root]');

async function chosen(code: string): Promise<MemoryStorage> {
  const memory = new MemoryStorage();
  const stores = new ProgressStores(openWebStorage(memory).progress, new FakeClock(SEED_NOW));
  stores.currentLanguageCode = code;
  await stores.flush();
  stores.dispose();
  return memory;
}

function open(storage: MemoryStorage | undefined, { start = true } = {}) {
  const { host } = fakeHost(storage === undefined ? {} : { storage });
  const router = createHashRouter(window, () => true);
  const controller = createRunController(host, { navigator: router.navigator });
  close.push(() => {
    router.dispose();
    const state = controller.get();
    if (state.phase === 'ready') void state.run.dispose();
  });
  render(<App host={host} controller={controller} router={router} modules={[]} />);
  if (start) {
    act(() => {
      controller.start();
    });
  }
  return controller;
}

const ready = (controller: ReturnType<typeof createRunController>, code: string) =>
  vi.waitFor(
    () => {
      const state = controller.get();
      if (state.phase !== 'ready' || state.run.services.language.code !== code) throw new Error('not ready');
      return state.run;
    },
    { timeout: 10_000 },
  );

describe('the page direction', { timeout: 30_000 }, () => {
  it('is left to right while the course loads', () => {
    document.documentElement.dir = 'rtl';
    document.documentElement.lang = 'ar';
    open(undefined, { start: false });
    expect(root()?.getAttribute('dir')).toBe('ltr');
    // Loading leaves whatever the page has.
    expect(document.documentElement.dir).toBe('rtl');
    expect(document.documentElement.lang).toBe('ar');
  });

  it('follows an Arabic course, with the English shell left to right, and back to Spanish', async () => {
    const controller = open(await chosen('ar'));
    const arabic = await ready(controller, 'ar');
    await vi.waitFor(() => {
      expect(root()?.getAttribute('dir')).toBe('rtl');
    });
    expect(arabic.services.language.direction).toBe('rtl');
    expect(document.documentElement.dir).toBe('rtl');
    expect(document.documentElement.lang).toBe('ar');
    expect(document.querySelector('.coqui-interface')?.getAttribute('dir')).toBe('ltr');
    expect(document.querySelector('.coqui-interface')?.getAttribute('lang')).toBe('en');
    // The welcome is still asked: its sheet sits beside the shell, inside the same left-to-right boundary.
    await vi.waitFor(() => {
      expect(document.querySelector('dialog')).not.toBeNull();
    });
    const welcome = document.querySelector('dialog');
    expect(welcome?.closest('[dir]')?.className).toBe('coqui-interface');
    expect(welcome?.closest('[dir]')?.getAttribute('dir')).toBe('ltr');
    expect(getComputedStyle(welcome as Element).direction).toBe('ltr');
    expect(document.querySelector('.coqui-shell')?.closest('[dir]')?.getAttribute('dir')).toBe('ltr');

    act(() => {
      arabic.extras.progressStores.currentLanguageCode = 'es';
    });
    await ready(controller, 'es');
    await vi.waitFor(() => {
      expect(root()?.getAttribute('dir')).toBe('ltr');
    });
    expect(document.documentElement.dir).toBe('ltr');
    expect(document.documentElement.lang).toBe('es');
    expect(document.querySelector('.coqui-interface')?.getAttribute('dir')).toBe('ltr');
    expect(document.querySelector('.coqui-interface')?.getAttribute('lang')).toBe('en');
  });
});
