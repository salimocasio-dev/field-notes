import type { AppRoute } from '@coqui/contracts';

import { jsonEqual } from '../start/json-equal.ts';

export type TabRoute = Extract<AppRoute, { readonly type: 'tabRoute' }>;

/** The five tab ids, in the tab bar's order. `map` is its centre. */
export const TAB_IDS = ['library', 'words', 'map', 'speak', 'me'] as const;
export type TabId = (typeof TAB_IDS)[number];
export const MAP_TAB: TabId = 'map';

/** The Town's tab id: where the app starts, and where an unknown address goes. */
export const HOME_TAB = 'town';

export const tabRoute = (tab: string): TabRoute => ({ type: 'tabRoute', tab });

export const HOME_ROUTE: TabRoute = tabRoute(HOME_TAB);

export const isTabId = (id: string): id is TabId => (TAB_IDS as readonly string[]).includes(id);

/** The same screen: route objects are compared by value. */
export const sameRoute = (a: AppRoute | null, b: AppRoute | null): boolean => jsonEqual(a, b);

export const isHome = (route: AppRoute): boolean => sameRoute(route, HOME_ROUTE);
