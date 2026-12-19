import type { AppRoute } from '@coqui/contracts';
import { createCheckModule } from '@coqui/feature-check';
import { ownsLibraryRoute } from '@coqui/feature-library';
import { ownsProfileRoute } from '@coqui/feature-profile';
import { createSpeakingModule } from '@coqui/feature-speaking';
import { ownsTownRoute } from '@coqui/feature-town';
import { ownsVideoRoute } from '@coqui/feature-video';
import { wordsModule } from '@coqui/feature-words';
import { act, cleanup, render, screen } from '@testing-library/react';
import { CoquiProvider } from '@coqui/wiring';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { ModuleHost } from '../src/modules/ModuleHost.tsx';
import { APP_MODULES, checkModules, moduleFor } from '../src/modules/registry.ts';
import type { ModuleContext } from '../src/modules/types.ts';
import { HOME_ROUTE, tabRoute, type ShellRoute } from '../src/nav/routes.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { fakeHost, fakeNavigator } from './fake-host.ts';

/** One address of every route type, and the tabs that the parts own, and one that none does. */
const ROUTES: readonly ShellRoute[] = [
  tabRoute('town'),
  tabRoute('map'),
  tabRoute('library'),
  tabRoute('words'),
  tabRoute('speak'),
  tabRoute('me'),
  tabRoute('nowhere'),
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

const intents = { take: () => () => undefined, close: () => undefined };
const runs: CoquiRun[] = [];

async function started() {
  const made = fakeHost();
  const run = await startCoqui(made.host, { navigator: fakeNavigator, intents, restart: () => undefined });
  runs.push(run);
  return { ...made, run };
}

beforeEach(() => {
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(393);
  vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(852);
});

afterEach(async () => {
  cleanup();
  for (const run of runs.splice(0)) await run.dispose();
});

const idsOwning = (route: ShellRoute) =>
  APP_MODULES.filter((module) => module.owns(route)).map((module) => module.id);

describe('the parts of the app', () => {
  it('are the eight features, in order', () => {
    expect(APP_MODULES.map((module) => module.id)).toEqual([
      'library',
      'words',
      'speak',
      'me',
      'check',
      'review',
      'town',
      'video',
    ]);
    expect(() => {
      checkModules(APP_MODULES);
    }).not.toThrow();
  });

  // The story address is in the router's vocabulary and in no part's, as in the Flutter app:
  // addresses.dart sends it to the Town's path.
  it('own every kind of address once, bar the story and a tab that does not exist', () => {
    for (const route of ROUTES) {
      const owners = idsOwning(route);
      const unowned =
        route.type === 'storyRoute' || (route.type === 'tabRoute' && route.tab === 'nowhere');
      if (unowned) expect(owners).toEqual([]);
      else expect({ route, owners: owners.length }).toEqual({ route, owners: 1 });
    }
  });

  it('own the addresses that each feature says it owns, and no others', async () => {
    const { run } = await started();
    const speaking = createSpeakingModule({
      callSession: run.extras.callSession,
      speakStorage: run.extras.storageSpace('speak'),
      voiceTestStorage: run.extras.storageSpace('hablaprueba'),
      ...(run.extras.voiceTest === null ? {} : { voiceTest: run.extras.voiceTest }),
      shortCallsEnabled: true,
    });
    const check = createCheckModule();
    const features: Readonly<Record<string, (route: AppRoute) => boolean>> = {
      library: ownsLibraryRoute,
      words: (route) => wordsModule.owns(route),
      speak: (route) => speaking.owns(route),
      me: ownsProfileRoute,
      check: (route) => check.owns(route),
      review: (route) => route.type === 'reviewRoute',
      town: ownsTownRoute,
      video: ownsVideoRoute,
    };
    for (const module of APP_MODULES) {
      const feature = features[module.id];
      if (feature === undefined) throw new Error(`no feature for ${module.id}`);
      for (const route of ROUTES) {
        if (route.type === 'stageExamRoute') continue;
        expect({ part: module.id, route, owns: module.owns(route) }).toEqual({
          part: module.id,
          route,
          owns: feature(route),
        });
      }
    }
  });

  it('ask the shell for room where the part needs it, and bleed on wide-designed parts', () => {
    const layouts = Object.fromEntries(APP_MODULES.map((module) => [module.id, module.layout]));
    expect(layouts).toEqual({
      library: { aboveBar: true, sideMargins: true },
      words: undefined,
      speak: { bleed: true },
      me: { bleed: true },
      check: { bleed: true },
      review: { bleed: true },
      town: { bleed: true },
      video: { bleed: true },
    });
  });

  it('give the stage exam to the check part alone', () => {
    expect(idsOwning({ type: 'stageExamRoute', stage: 'c2' })).toEqual(['check']);
    expect(moduleFor({ type: 'stageExamRoute', stage: 'a1' }, APP_MODULES)?.id).toBe('check');
  });
});

describe('opening each part with the real app modules', { timeout: 30000 }, () => {
  const open = async (route: ShellRoute) => {
    const { run, host } = await started();
    const go = vi.fn<(route: ShellRoute) => void>();
    const context: ModuleContext = { run, host, navigator: { go, back: () => undefined } };
    const module = moduleFor(route, APP_MODULES);
    if (module === null) throw new Error('no part owns the address');
    render(
      <CoquiProvider services={run.services}>
        <ModuleHost module={module} context={context} route={route} onHome={() => {
            go(HOME_ROUTE);
          }} />
      </CoquiProvider>,
    );
    await vi.waitFor(
      async () => {
        await act(async () => {
          await new Promise((done) => setTimeout(done, 0));
        });
        expect(screen.queryByRole('status', { name: 'Loading' })).toBeNull();
      },
      { timeout: 5000 },
    );
    return { go };
  };

  const OPENED: readonly ShellRoute[] = [
    tabRoute('library'),
    tabRoute('words'),
    tabRoute('speak'),
    tabRoute('me'),
    tabRoute('town'),
    { type: 'reviewRoute', practice: false },
    { type: 'levelCheckRoute' },
    { type: 'stageExamRoute', stage: 'a1' },
    { type: 'videosRoute' },
    { type: 'voiceTestRoute' },
    { type: 'languagesRoute' },
    { type: 'plansRoute' },
  ];

  for (const route of OPENED) {
    it(`shows the part of the ${route.type === 'tabRoute' ? route.tab : route.type} address, not a failure`, async () => {
      const warn = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
      const error = vi.spyOn(console, 'error').mockImplementation(() => undefined);
      await open(route);
      expect(screen.queryByText("That didn't load.")).toBeNull();
      expect(screen.queryByRole('alert')?.textContent ?? null).toBeNull();
      expect(warn.mock.calls.filter((call) => String(call[0]).includes('did not load'))).toEqual([]);
      expect(error).not.toHaveBeenCalled();
      expect(document.body.textContent.length).toBeGreaterThan(0);
    });
  }
});
