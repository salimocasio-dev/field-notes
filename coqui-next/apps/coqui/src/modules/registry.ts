import { HOME_ROUTE, tabRoute, type ShellRoute } from '../nav/routes.ts';
import { checkModule } from './parts/check.tsx';
import { libraryModule } from './parts/library.tsx';
import { meModule } from './parts/me.tsx';
import { reviewModule } from './parts/review.tsx';
import { speakModule } from './parts/speak.tsx';
import { townModule } from './parts/town.tsx';
import { videoModule } from './parts/video.tsx';
import { wordsModule } from './parts/words.tsx';
import type { AppModule } from './types.ts';

/** The parts of the app, in the order that decides a tie. Town, Me and the rest are one each. */
export const APP_MODULES: readonly AppModule[] = [
  libraryModule,
  wordsModule,
  speakModule,
  meModule,
  checkModule,
  reviewModule,
  townModule,
  videoModule,
];

// One address of every kind, to find two parts claiming the same one when the app starts.
const PROBES: readonly ShellRoute[] = [
  HOME_ROUTE,
  tabRoute('library'),
  tabRoute('words'),
  tabRoute('speak'),
  tabRoute('me'),
  tabRoute('map'),
  { type: 'storyRoute', id: 'a', listen: false },
  { type: 'reviewRoute', practice: false },
  { type: 'levelCheckRoute' },
  { type: 'stageExamRoute', stage: 'a1' },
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
export function moduleFor(route: ShellRoute, modules: readonly AppModule[]): AppModule | null {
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
export function chromeFor(route: ShellRoute, module: AppModule | null): 'tabBar' | 'full' {
  return (
    module?.chrome ?? (route.type === 'tabRoute' || route.type === 'placeRoute' ? 'tabBar' : 'full')
  );
}
