import { routeOf } from './addresses.ts';
import { ShellNavigator } from './navigator.ts';
import { HOME_ROUTE, sameRoute, type ShellRoute } from './routes.ts';

/** The window parts the router uses. */
export interface RouterWindow {
  readonly location: { readonly hash: string };
  readonly history: {
    pushState(data: unknown, unused: string, url: string): void;
    replaceState(data: unknown, unused: string, url: string): void;
    back(): void;
  };
  addEventListener(type: 'popstate' | 'hashchange', listener: () => void): void;
  removeEventListener(type: 'popstate' | 'hashchange', listener: () => void): void;
}

export interface HashRouter {
  readonly navigator: ShellNavigator;
  /** The route on screen. */
  readonly get: () => ShellRoute;
  readonly subscribe: (listener: () => void) => () => void;
  /**
   * Hears the address now, and then every address the router handles, also one that names the
   * route already on screen. Returns the unsubscribe.
   */
  readonly addresses: (listener: (address: string) => void) => () => void;
  readonly dispose: () => void;
}

/** Hash addresses: the same files work from a web folder and from a Capacitor host. */
export function createHashRouter(
  win: RouterWindow,
  answers: (route: ShellRoute) => boolean,
): HashRouter {
  const listeners = new Set<() => void>();
  const heard = new Set<(address: string) => void>();
  let route: ShellRoute = HOME_ROUTE;
  let lastPopHash: string | null = null;

  const sync = (): void => {
    const parsed = routeOf(win.location.hash);
    if (parsed === null && win.location.hash !== '') {
      win.history.replaceState(null, '', '#/town');
    }
    const next = navigator.arrive(parsed ?? HOME_ROUTE);
    if (!sameRoute(next, route)) {
      route = next;
      for (const listener of [...listeners]) listener();
    }
    for (const listener of [...heard]) listener(win.location.hash);
  };
  const onPopstate = (): void => {
    sync();
    lastPopHash = win.location.hash;
  };
  const onHashchange = (): void => {
    if (lastPopHash === win.location.hash) {
      lastPopHash = null;
      return;
    }
    lastPopHash = null;
    sync();
  };
  const navigator = new ShellNavigator({
    push(address) {
      lastPopHash = null;
      if (win.location.hash !== `#${address}`) win.history.pushState(null, '', `#${address}`);
      sync();
    },
    replace(address) {
      lastPopHash = null;
      win.history.replaceState(null, '', `#${address}`);
      sync();
    },
    back: () => {
      win.history.back();
    },
  });
  navigator.answers = answers;
  win.addEventListener('popstate', onPopstate);
  win.addEventListener('hashchange', onHashchange);
  sync();

  return {
    navigator,
    get: () => route,
    subscribe(listener) {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    addresses(listener) {
      heard.add(listener);
      listener(win.location.hash);
      return () => {
        heard.delete(listener);
      };
    },
    dispose() {
      win.removeEventListener('popstate', onPopstate);
      win.removeEventListener('hashchange', onHashchange);
      navigator.dispose();
      listeners.clear();
      heard.clear();
    },
  };
}
