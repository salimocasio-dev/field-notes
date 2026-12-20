import type { Language } from '@coqui/contracts';
import { WelcomeGate } from '@coqui/feature-profile';
import { NocheScreen, typeClass } from '@coqui/ui';
import { CoquiProvider } from '@coqui/wiring';
import { useEffect, useMemo, useSyncExternalStore } from 'react';

import { ModuleHost } from '../modules/ModuleHost.tsx';
import { chromeFor, moduleFor } from '../modules/registry.ts';
import type { AppModule, ModuleContext } from '../modules/types.ts';
import { requestedPack } from '../nav/addresses.ts';
import type { HashRouter } from '../nav/hash-router.ts';
import {
  HOME_ROUTE,
  HOME_TAB,
  isTabId,
  MAP_TAB,
  tabRoute,
  type ShellRoute,
  type TabId,
} from '../nav/routes.ts';
import type { Host } from '../start/host.ts';
import type { CoquiRun } from '../start/start.ts';
import { tryNormalizeTownPackCode } from '../start/town-packs.ts';
import { MissingPart } from './states.tsx';
import { TabBar } from './TabBar.tsx';
import { WORDS } from './wording.ts';

/** The tab shown selected: the Town, the map and every place are the centre one. */
function tabOf(route: ShellRoute): TabId | null {
  if (route.type === 'placeRoute') return MAP_TAB;
  if (route.type !== 'tabRoute') return null;
  if (route.tab === HOME_TAB) return MAP_TAB;
  return isTabId(route.tab) ? route.tab : null;
}

/** `#/town?pack=…` chooses the language once, then the address is the Town's. */
function useRequestedPack(run: CoquiRun, router: HashRouter): void {
  useEffect(
    // Every address, not every screen: the pack can change while the Town stays.
    () =>
      router.addresses((address) => {
        const raw = requestedPack(address);
        if (raw === null) return;
        router.navigator.go(HOME_ROUTE);
        window.history.replaceState(null, '', '#/town');
        const code = tryNormalizeTownPackCode(raw);
        if (code !== null) run.extras.progressStores.currentLanguageCode = code;
      }),
    [run, router],
  );
}

export interface ShellProps {
  readonly run: CoquiRun;
  readonly host: Host;
  readonly router: HashRouter;
  readonly modules: readonly AppModule[];
}

export function Shell({ run, host, router, modules }: ShellProps) {
  const route = useSyncExternalStore(router.subscribe, router.get);
  const language: Language = run.services.language;
  const homeName = run.shellNames.town(language);
  const module = moduleFor(route, modules);
  const tab = tabOf(route);
  const bar = chromeFor(route, module) === 'tabBar';
  const unsaved = useSyncExternalStore(
    run.engine.saveFailed.subscribe,
    run.engine.saveFailed.get,
  );
  // A language the learner chose that the app kept out of, because the device is not saving.
  const languageKept = useSyncExternalStore(
    run.languageRefused.subscribe,
    run.languageRefused.get,
  );
  // One context for the run: a part is made from it once, when its address first shows.
  const context = useMemo<ModuleContext>(
    () => ({ run, host, navigator: router.navigator }),
    [run, host, router],
  );
  useRequestedPack(run, router);

  const goHome = () => {
    router.navigator.go(HOME_ROUTE);
  };

  return (
    <CoquiProvider services={run.services}>
      <div className="coqui-interface" dir="ltr" lang="en">
        <WelcomeGate services={run.services} levelCheckAvailable={run.extras.check.levelCheck !== null}>
          <div className="coqui-shell">
            {module !== null ? (
              <main
                className="coqui-screen"
                data-bar={bar ? 'true' : 'false'}
                data-above={module.layout?.aboveBar === true ? 'true' : undefined}
                data-bleed={module.layout?.bleed === true ? 'true' : undefined}
                data-margins={module.layout?.sideMargins === true ? 'true' : undefined}
              >
                <ModuleHost key={module.id} module={module} context={context} route={route} onHome={goHome} />
              </main>
            ) : tab === null ? null : (
              <NocheScreen as="main" className="coqui-screen" data-bar={bar ? 'true' : 'false'}>
                <MissingPart
                  title={language.tabNames[tab]}
                  lang={language.code}
                  dir={language.direction}
                  script={language.script}
                  onHome={goHome}
                />
              </NocheScreen>
            )}
            {/* One quiet line at most: the language that did not change says why, and so more. */}
            {bar && languageKept ? (
              <p className={`${typeClass('bodySmall')} town-unsaved`} role="status">
                {WORDS.languageKept}
              </p>
            ) : unsaved && module?.id === 'town' ? (
              <p className={`${typeClass('bodySmall')} town-unsaved`} role="status">
                {WORDS.saveFailed}
              </p>
            ) : null}
            {bar ? (
              <TabBar
                selected={tab}
                language={language}
                homeName={homeName}
                onSelect={(next) => {
                  run.services.haptics.tick();
                  router.navigator.go(next === MAP_TAB ? HOME_ROUTE : tabRoute(next));
                }}
              />
            ) : null}
          </div>
        </WelcomeGate>
      </div>
    </CoquiProvider>
  );
}
