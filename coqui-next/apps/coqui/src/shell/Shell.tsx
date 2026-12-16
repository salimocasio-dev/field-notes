import type { AppRoute, Language } from '@coqui/contracts';
import { NocheScreen } from '@coqui/ui';
import { CoquiProvider } from '@coqui/wiring';
import { useEffect, useState, useSyncExternalStore } from 'react';

import { ModuleHost } from '../modules/ModuleHost.tsx';
import { chromeFor, moduleFor } from '../modules/registry.ts';
import type { AppModule } from '../modules/types.ts';
import { requestedPack } from '../nav/addresses.ts';
import type { HashRouter } from '../nav/hash-router.ts';
import { HOME_ROUTE, HOME_TAB, isTabId, MAP_TAB, tabRoute, type TabId } from '../nav/routes.ts';
import type { Host } from '../start/host.ts';
import type { CoquiRun } from '../start/start.ts';
import { tryNormalizeTownPackCode } from '../start/town-packs.ts';
import { MissingPart } from './states.tsx';
import { TabBar } from './TabBar.tsx';
import { TownHome } from './TownHome.tsx';
import { useForeground } from './use-app-state.ts';

function tabOf(route: AppRoute): TabId | null {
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
  const foreground = useForeground(host.lifecycle);
  const language: Language = run.services.language;
  const homeName = run.shellNames.town(language);
  const module = moduleFor(route, modules);
  const tab = tabOf(route);
  const town = module === null && tab === MAP_TAB;
  const bar = chromeFor(route, module) === 'tabBar';
  // The Town is made when it first shows, and then kept: it pauses while another screen is up.
  const [visited, setVisited] = useState(town);
  if (town && !visited) setVisited(true);
  useRequestedPack(run, router);

  const goHome = () => {
    router.navigator.go(HOME_ROUTE);
  };

  return (
    <CoquiProvider services={run.services}>
      <div className="coqui-shell">
        {visited ? (
          <TownHome
            run={run}
            assets={host.stageAssets}
            shown={town}
            foreground={foreground}
          />
        ) : null}
        {module !== null ? (
          <main className="coqui-screen" data-bar={bar ? 'true' : 'false'}>
            <ModuleHost key={module.id} module={module} route={route} onHome={goHome} />
          </main>
        ) : town || tab === null ? null : (
          <NocheScreen as="main" className="coqui-screen">
            <MissingPart
              title={language.tabNames[tab]}
              lang={language.code}
              dir={language.direction}
              script={language.script}
              onHome={goHome}
            />
          </NocheScreen>
        )}
        {bar ? (
          <TabBar
            selected={tab}
            language={language}
            homeName={homeName}
            onSelect={(next) => {
              run.services.haptics.tick();
              router.navigator.go(tabRoute(next));
            }}
          />
        ) : null}
      </div>
    </CoquiProvider>
  );
}
