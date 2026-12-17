import { NocheRoot } from '@coqui/ui';
import { useLayoutEffect, useSyncExternalStore } from 'react';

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
  const language = state.phase === 'ready' ? state.run.services.language : null;
  const direction = language?.direction;
  const code = language?.code;
  // The page takes the course language's direction and code; the English interface stays left to
  // right inside the shell. Loading and failed phases leave whatever the page has.
  useLayoutEffect(() => {
    if (direction === undefined || code === undefined) return;
    document.documentElement.dir = direction;
    document.documentElement.lang = code;
  }, [direction, code]);
  return (
    <NocheRoot className="coqui-app" dir={direction ?? 'ltr'}>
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
