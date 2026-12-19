// navigator_test.dart, and the history rules of navigator.dart it reaches through the app's tests.
import type { AppRoute } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { createHashRouter } from '../src/nav/hash-router.ts';
import { ShellNavigator } from '../src/nav/navigator.ts';
import { HOME_ROUTE, tabRoute, type ShellRoute } from '../src/nav/routes.ts';
import { installNativeBack } from '../src/native-back.ts';
import { FakeWindow } from './fake-window.ts';

const video: AppRoute = { type: 'videoRoute', videoId: 'dQw4w9WgXcQ', playlistId: null };
const videos: AppRoute = { type: 'videosRoute' };
const words = tabRoute('words');
const me = tabRoute('me');
const review: AppRoute = { type: 'reviewRoute', practice: false };

beforeEach(() => {
  vi.useFakeTimers();
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => {
  vi.useRealTimers();
});

const open = (at = '', answers: (route: ShellRoute) => boolean = () => true) => {
  const win = new FakeWindow(at);
  const router = createHashRouter(win, answers);
  return { win, router, nav: router.navigator };
};
// Past the browser's answer and the time the navigator waits for it.
const land = () => vi.advanceTimersByTimeAsync(1000);
const go = async (nav: ShellNavigator, route: AppRoute) => {
  nav.go(route);
  await land();
};

describe('ShellNavigator', () => {
  it('starts on the Town', () => {
    const { router, win } = open();
    expect(router.get()).toEqual(HOME_ROUTE);
    expect(win.backs).toBe(0);
  });

  it('a video over the Videos page over a tab: three steps to home', async () => {
    const { nav, win } = open('#/town');
    await go(nav, words);
    await go(nav, videos);
    await go(nav, video);
    expect(win.shown).toEqual(['#/town', '#/tab/words', '#/videos', '#/video/dQw4w9WgXcQ']);
    await go(nav, tabRoute('map'));
    expect(nav.current).toEqual(HOME_ROUTE);
    expect(win.backs).toBe(3);
    expect(win.shown).toEqual(['#/town']);
  });

  it('back at home does nothing; back from a tab is home', async () => {
    const { nav, win } = open('#/town');
    nav.back();
    await land();
    expect(win.backs).toBe(0);
    await go(nav, words);
    await go(nav, me);
    expect(win.shown).toEqual(['#/town', '#/tab/me']);
    nav.back();
    await land();
    expect(nav.current).toEqual(HOME_ROUTE);
    expect(win.shown).toEqual(['#/town']);
  });

  it("a tab opened by its address takes home's place going home", async () => {
    const { nav, win } = open('#/tab/words');
    nav.back();
    await land();
    expect(nav.current).toEqual(HOME_ROUTE);
    expect(win.backs).toBe(0);
    expect(win.shown).toEqual(['#/town']);
  });

  it('a tab touched while the way home is in flight is where it ends', async () => {
    const { nav, win, router } = open('#/town');
    await go(nav, words);
    nav.go(HOME_ROUTE);
    nav.go(me);
    await land();
    expect(nav.current).toEqual(me);
    expect(router.get()).toEqual(me);
    expect(win.shown).toEqual(['#/town', '#/tab/me']);
  });

  it('a screen no part answers shows what it was asked from', async () => {
    const { nav, win, router } = open('#/town', () => false);
    await go(nav, words);
    await go(nav, review);
    expect(nav.current).toEqual(words);
    // typed into the address bar
    win.history.pushState(null, '', '#/libro/nada');
    router.navigator.arrive({ type: 'bookRoute', id: 'nada' });
    await land();
    expect(nav.current).toEqual(words);
    expect(win.stack[win.index]).toBe('#/tab/words');
  });

  it('an address asked about twice leaves a lesson once', async () => {
    const { nav, win } = open('#/town');
    await go(nav, words);
    await go(nav, videos);
    await go(nav, video);
    nav.back();
    await land();
    expect(nav.current).toEqual(videos);
    expect(nav.arrive(videos)).toEqual(videos);
    expect(win.backs).toBe(1);
    expect(win.shown).toEqual(['#/town', '#/tab/words', '#/videos']);
  });

  it('a video with a playlist opened by its address goes back to the playlist, Videos, home', async () => {
    const { nav, win } = open('#/video/dQw4w9WgXcQ?list=easy-spanish');
    for (const address of ['#/playlist/easy-spanish', '#/videos', '#/town']) {
      nav.back();
      await land();
      expect(win.stack[win.index]).toBe(address);
    }
  });

  it('the add-word sheet goes back to Palabras wherever it opened from', async () => {
    const { nav, win } = open('#/town');
    await go(nav, me);
    await go(nav, { type: 'addWordRoute' });
    nav.back();
    await land();
    expect(nav.current).toEqual(words);
    expect(win.shown).toEqual(['#/town', '#/tab/words']);
  });

  it("the browser's own back does the same as the app's", async () => {
    const { nav, win, router } = open('#/town');
    await go(nav, words);
    win.history.back();
    await land();
    expect(router.get()).toEqual(HOME_ROUTE);
  });

  it('a lesson after a lesson keeps where the first began', async () => {
    const { nav } = open('#/town');
    await go(nav, words);
    await go(nav, review);
    await go(nav, { type: 'levelCheckRoute' });
    nav.back();
    await land();
    expect(nav.current).toEqual(words);
  });

  it('canonicalizes unknown or malformed hashes to #/town while keeping #/town?pack=...', () => {
    const unknown = open('#/unknown-route');
    expect(unknown.router.get()).toEqual(HOME_ROUTE);
    expect(unknown.win.location.hash).toBe('#/town');

    const malformed = open('#/%E0%A4%A');
    expect(malformed.router.get()).toEqual(HOME_ROUTE);
    expect(malformed.win.location.hash).toBe('#/town');

    const withPack = open('#/town?pack=fr');
    expect(withPack.router.get()).toEqual(HOME_ROUTE);
    expect(withPack.win.location.hash).toBe('#/town?pack=fr');
  });

  it('pops duplicate #/agregar history entries immediately without waiting for the back guard', async () => {
    const { nav, win, router } = open('#/town');
    await go(nav, me);
    await go(nav, { type: 'addWordRoute' });
    // Duplicate #/agregar entry in browser history.
    win.history.pushState(null, '', '#/agregar');
    nav.back();
    // Advance less than BACK_GUARD_MS (800ms): popstate settles immediately.
    await vi.advanceTimersByTimeAsync(10);
    expect(nav.current).toEqual(words);
    expect(router.get()).toEqual(words);
    expect(win.location.hash).toBe('#/tab/words');
    expect(win.backs).toBe(1);
  });

  it('a phone build: no history, the same places', () => {
    let shown = '';
    const nav: ShellNavigator = new ShellNavigator({
      push: (address) => {
        shown = address;
      },
      replace: (address) => {
        shown = address;
      },
      back: null,
    });
    nav.arrive(HOME_ROUTE);
    nav.go(words);
    nav.arrive(words);
    nav.back();
    expect(shown).toBe('/town');
  });
});

describe("Android's back", () => {
  it('leaves the app at home and while nothing shows, else goes back', async () => {
    const { nav } = open('#/town');
    const target: Pick<Window, 'coquiNativeBack'> = {};
    let ready = false;
    installNativeBack(target, nav, () => ready);
    expect(target.coquiNativeBack?.()).toBe(false);
    ready = true;
    expect(target.coquiNativeBack?.()).toBe(false);
    await go(nav, words);
    expect(target.coquiNativeBack?.()).toBe(true);
    await land();
    expect(nav.current).toEqual(HOME_ROUTE);
    expect(target.coquiNativeBack?.()).toBe(false);
  });
});
