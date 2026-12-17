import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';

import { installGateC } from './gate-c.ts';
import { APP_MODULES, checkModules, moduleFor } from './modules/registry.ts';
import { createHashRouter } from './nav/hash-router.ts';
import { HOME_ROUTE } from './nav/routes.ts';
import { installNativeBack } from './native-back.ts';
import { App } from './shell/App.tsx';
import { createRunController } from './start/controller.ts';
import { createPlatformHost } from './start/platform-host.ts';
import { releaseNativePlayers } from './start/youtube-bridge.ts';

// Everything with a life of its own is made once, outside React: a double mount starts nothing twice.
checkModules(APP_MODULES);
const host = createPlatformHost();
const router = createHashRouter(window, (route) => moduleFor(route, APP_MODULES) !== null);
const controller = createRunController(host, {
  navigator: router.navigator,
  beforeRestart: () => {
    router.navigator.go(HOME_ROUTE);
  },
});
installNativeBack(window, router.navigator, () => controller.get().phase === 'ready');
if (import.meta.env.DEV) {
  installGateC(window, () => {
    const state = controller.get();
    return state.phase === 'ready' ? state.run.extras.audio : null;
  });
}

const root = document.getElementById('root');
if (root === null) throw new Error('index.html has no #root');
createRoot(root).render(
  <StrictMode>
    <App host={host} controller={controller} router={router} modules={APP_MODULES} />
  </StrictMode>,
);
void releaseNativePlayers(host);
controller.start();
