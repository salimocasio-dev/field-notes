import type { AppRoute } from '@coqui/contracts';

import { routeOf } from './addresses.ts';
import { ShellNavigator } from './navigator.ts';
import { HOME_ROUTE, sameRoute } from './routes.ts';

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
  readonly get: () => AppRoute;
  readonly subscribe: (listener: () => void) => () => void;
  readonly dispose: () => void;
}

/** Hash addresses: the same files work from a web folder and from a Capacitor host. */
export function createHashRouter(
  win: RouterWindow,
  answers: (route: AppRoute) => boolean,
): HashRouter {
  const listeners = new Set<() => void>();
  let route: AppRoute = HOME_ROUTE;

  const sync = (): void => {
    const next = navigator.arrive(routeOf(win.location.hash) ?? HOME_ROUTE);
    if (sameRoute(next, route)) return;
    route = next;
    for (const listener of [...listeners]) listener();
  };
  const navigator = new ShellNavigator({
    push(address) {
      if (win.location.hash !== `#${address}`) win.history.pushState(null, '', `#${address}`);
      sync();
    },
    replace(address) {
      win.history.replaceState(null, '', `#${address}`);
      sync();
    },
    back: () => {
      win.history.back();
    },
  });
  navigator.answers = answers;
  win.addEventListener('popstate', sync);
  win.addEventListener('hashchange', sync);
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
    dispose() {
      win.removeEventListener('popstate', sync);
      win.removeEventListener('hashchange', sync);
      navigator.dispose();
      listeners.clear();
    },
  };
}
