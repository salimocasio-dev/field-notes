import { NocheRoot } from '@coqui/ui';
import { useSyncExternalStore } from 'react';

import type { AppModule } from '../modules/types.ts';
import type { HashRouter } from '../nav/hash-router.ts';
import type { RunController } from '../start/controller.ts';
import type { Host } from '../start/host.ts';
import { Shell } from './Shell.tsx';
import { BootLoading, LoadFailed } from './states.tsx';
import { WORDS } from './wording.ts';
import '../app.css';

export interface AppProps {
  readonly host: Host;
  readonly controller: RunController;
  readonly router: HashRouter;
  readonly modules: readonly AppModule[];
}

export function App({ host, controller, router, modules }: AppProps) {
  const state = useSyncExternalStore(controller.subscribe, controller.get);
  return (
    <NocheRoot className="coqui-app">
      {state.phase === 'loading' ? (
        <BootLoading />
      ) : state.phase === 'failed' ? (
        <LoadFailed
          line={state.reason === 'progress' ? WORDS.progressNotOpened : WORDS.couldNotLoad}
          onRetry={controller.retry}
        />
      ) : (
        <Shell key={state.number} run={state.run} host={host} router={router} modules={modules} />
      )}
    </NocheRoot>
  );
}
