import type { AppRoute } from '@coqui/contracts';

import { HOME_ROUTE, tabRoute } from '../nav/routes.ts';
import type { AppModule } from './types.ts';

/** The parts in this build. Story M37 fills this with `import('@coqui/feature-…')`. */
export const APP_MODULES: readonly AppModule[] = [];

// One address of every kind, to find two parts claiming the same one when the app starts.
const PROBES: readonly AppRoute[] = [
  HOME_ROUTE,
  tabRoute('library'),
  tabRoute('words'),
  tabRoute('speak'),
  tabRoute('me'),
  { type: 'storyRoute', id: 'a', listen: false },
  { type: 'reviewRoute', practice: false },
  { type: 'levelCheckRoute' },
  { type: 'bookRoute', id: 'a' },
  { type: 'callRoute', placeId: 'a', callId: null },
  { type: 'voiceTestRoute' },
  { type: 'languagesRoute' },
  { type: 'plansRoute' },
  { type: 'importRoute' },
  { type: 'addWordRoute' },
  { type: 'placeRoute', placeId: 'a' },
  { type: 'videosRoute' },
  { type: 'videoRoute', videoId: 'aaaaaaaaaaa', playlistId: null },
  { type: 'playlistRoute', playlistId: 'a' },
];

/** The part that owns `route`, or null. Two owners of one address is a mistake in the app. */
export function moduleFor(route: AppRoute, modules: readonly AppModule[]): AppModule | null {
  const owners = modules.filter((module) => module.owns(route));
  if (owners.length > 1) {
    const ids = owners.map((module) => module.id).join(' and ');
    throw new Error(`${ids} both own the ${route.type} address.`);
  }
  return owners[0] ?? null;
}

export function checkModules(modules: readonly AppModule[]): void {
  for (const route of PROBES) moduleFor(route, modules);
}

/** Whether the tab bar shows with `route`. */
export function chromeFor(route: AppRoute, module: AppModule | null): 'tabBar' | 'full' {
  return (
    module?.chrome ?? (route.type === 'tabRoute' || route.type === 'placeRoute' ? 'tabBar' : 'full')
  );
}
