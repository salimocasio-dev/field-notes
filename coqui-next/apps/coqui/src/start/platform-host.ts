import { Capacitor } from '@capacitor/core';
import { Mulberry32, type AppInfo, type Haptics } from '@coqui/contracts';
import {
  createAppLifecycle,
  createAudioCoordinator,
  createMemoryCredentialStore,
  createNativeBackupFileSaver,
  createNativeBookFileStore,
  createNativeCredentialStore,
  createNativeHttpGet,
  createNativeRestoreJournal,
  createNativeTextFileSaver,
  createNativeWebPageFetcher,
  createNativeYouTubePlayerBridge,
  createWebBackupFileSaver,
  createWebBookFileStore,
  createWebRestoreJournal,
  isNativeHost,
  openNativeStorage,
  openWebStorage,
} from '@coqui/platform';

import { createIndexedDbMediaStore } from '../media/store.ts';
import { createInputBackupFilePicker, createInputFilePicker } from './file-pickers.ts';
import type { CallSupport, Host, OptionalMediaHost } from './host.ts';
import type { WindowChannel } from './presence.ts';
import { fetchingReadExactText, fetchingReadText, holdingReadText } from './read-text.ts';
import { createPackStageFactory } from './town-stage.ts';

function appInfoOf(native: boolean, callsAllowed: boolean): AppInfo {
  const platform = Capacitor.getPlatform();
  const agent = navigator.userAgent;
  return {
    build: __COQUI_BUILD__,
    isWeb: !native,
    isIos: native ? platform === 'ios' : /iPad|iPhone|iPod/u.test(agent),
    isAndroid: native ? platform === 'android' : /Android/u.test(agent),
    installed: native || window.matchMedia('(display-mode: standalone)').matches,
    callsAllowed,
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

/** The optional packs come from the app's own origin and from nowhere else. */
function optionalMediaOf(base: string): OptionalMediaHost {
  const origin = new URL(base).origin;
  return {
    enabled: __COQUI_OPTIONAL_MEDIA__,
    openStore: () => createIndexedDbMediaStore(),
    fetchBytes: async (url) => {
      if (new URL(url).origin !== origin) throw new Error('A pack comes from the app itself only.');
      const response = await fetch(url);
      if (!response.ok) throw new Error(`${url}: ${String(response.status)}`);
      return new Uint8Array(await response.arrayBuffer());
    },
  };
}

export function createPlatformHost(): Host {
  const native = isNativeHost();
  const base = new URL('./', document.baseURI).href;
  // There is no Firebase client in the app: nothing here can say who the learner is or prove that
  // this is our app, so calls stay off whatever server the build names.
  const createCallSupport = (): CallSupport | null => null;
  const callTokenUrl = __COQUI_CALL_TOKEN_URL__;
  const appInfo = appInfoOf(native, callTokenUrl !== null && createCallSupport() !== null);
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
    readText: holdingReadText(fetchingReadText(base), __COQUI_AUDIO_INDEXES__),
    readExactText: fetchingReadExactText(base),
    // Without the starter pack there is no model to ask for: the stage draws plain shapes.
    createStageFactory: (pack, installedModels) =>
      createPackStageFactory(pack, __COQUI_MODELS__ || installedModels),
    callTokenUrl,
    createCallSupport,
    optionalMedia: optionalMediaOf(base),
    build: {
      starterPack: __COQUI_STARTER__,
      checkRecordings: __COQUI_CHECK_AUDIO__,
      pipelineNotices: __COQUI_NOTICES__,
    },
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
    createFilePicker: () => createInputFilePicker(),
    createBackupFilePicker: () => createInputBackupFilePicker(),
    // A browser may not fetch other sites' pages or keep a file under its own name: a phone does.
    ...(native
      ? {
          createWebPageFetcher: () => createNativeWebPageFetcher(),
          createNativeHttpGet: () => createNativeHttpGet(),
          createDictionaryFileSaver: () => createNativeTextFileSaver(),
          createYouTubeBridge: () => createNativeYouTubePlayerBridge(),
        }
      : {}),
  };
}
