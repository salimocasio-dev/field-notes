import { Capacitor } from '@capacitor/core';
import { Mulberry32, type AppInfo, type Haptics } from '@coqui/contracts';
import {
  createAppLifecycle,
  createAudioCoordinator,
  createMemoryCredentialStore,
  createNativeBackupFileSaver,
  createNativeBookFileStore,
  createNativeCredentialStore,
  createNativeRestoreJournal,
  createWebBackupFileSaver,
  createWebBookFileStore,
  createWebRestoreJournal,
  isNativeHost,
  openNativeStorage,
  openWebStorage,
} from '@coqui/platform';
import { getTownScene } from '@coqui/town-scenes';
import { createTownStageFactory } from '@coqui/town-stage';

import type { Host } from './host.ts';
import type { WindowChannel } from './presence.ts';
import { fetchingReadText } from './read-text.ts';

function appInfoOf(native: boolean): AppInfo {
  const platform = Capacitor.getPlatform();
  const agent = navigator.userAgent;
  return {
    build: __COQUI_BUILD__,
    isWeb: !native,
    isIos: native ? platform === 'ios' : /iPad|iPhone|iPod/u.test(agent),
    isAndroid: native ? platform === 'android' : /Android/u.test(agent),
    installed: native || window.matchMedia('(display-mode: standalone)').matches,
    // No calls until there is a token server.
    callsAllowed: false,
  };
}

// app_info.dart: WebHaptics. A phone build has no haptics plugin, and vibrating from the WebView
// would need a permission of its own, so it stays still.
function hapticsOf(info: AppInfo): Haptics {
  return {
    tick() {
      if (!info.isWeb || info.isIos || !('vibrate' in navigator)) return;
      navigator.vibrate(8);
    },
    unlock() {
      // Nothing to unlock.
    },
  };
}

/**
 * The other windows of the app, over one channel for the page. A page does not hear its own
 * messages. Without a channel nothing is announced, and a restore then waits for the others to
 * close and gives up.
 */
function windowChannel(): WindowChannel {
  const channel = typeof BroadcastChannel === 'function' ? new BroadcastChannel('coqui.run') : null;
  return {
    announce: () => {
      channel?.postMessage('step-aside');
    },
    listen: (listener) => {
      if (channel === null) return () => undefined;
      const heard = (): void => {
        listener();
      };
      channel.addEventListener('message', heard);
      return () => {
        channel.removeEventListener('message', heard);
      };
    },
  };
}

export function createPlatformHost(): Host {
  const native = isNativeHost();
  const appInfo = appInfoOf(native);
  const base = new URL('./', document.baseURI).href;
  return {
    appInfo,
    base,
    lifecycle: createAppLifecycle(),
    clock: { nowMs: () => Date.now() },
    rng: new Mulberry32(Date.now()),
    haptics: hapticsOf(appInfo),
    openExternal: (url) => {
      const web = /^https?:\/\//iu.test(url);
      if (web) window.open(url, '_blank', 'noopener,noreferrer');
      return Promise.resolve(web);
    },
    readText: fetchingReadText(base),
    stageFactory: createTownStageFactory({
      sceneResolver: getTownScene,
      // Without the starter pack there is no model to ask for: the stage draws plain shapes.
      ...(__COQUI_MODELS__
        ? {}
        : { loadGltf: () => Promise.reject(new Error('no models in this build')) }),
    }),
    stageAssets: (assetId) => new URL(`models/${assetId}.glb`, base).href,
    ...(native ? {} : { windows: windowChannel() }),
    openStorage: async () => (native ? openNativeStorage() : openWebStorage()),
    onOtherTabChange: (listener) => {
      // Only another tab's changes arrive here, those of `sessionStorage` among them.
      const heard = (event: StorageEvent) => {
        if (event.storageArea === window.localStorage) listener(event.key);
      };
      window.addEventListener('storage', heard);
      return () => {
        window.removeEventListener('storage', heard);
      };
    },
    createBooks: () => (native ? createNativeBookFileStore() : createWebBookFileStore()),
    createRestoreJournal: () => (native ? createNativeRestoreJournal() : createWebRestoreJournal()),
    createCredentials: () => (native ? createNativeCredentialStore() : createMemoryCredentialStore()),
    createBackupSaver: () => {
      if (!native) return { saver: createWebBackupFileSaver() };
      const saver = createNativeBackupFileSaver();
      return { saver, staging: saver };
    },
    createAudio: createAudioCoordinator,
  };
}
