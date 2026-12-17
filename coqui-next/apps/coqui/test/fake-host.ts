import type { AppNavigator, BookFileStore, ListableBookFileStore } from '@coqui/contracts';
import {
  createMemoryCredentialStore,
  createMemoryRestoreJournal,
  openWebStorage,
  type AppIntent,
  type AppState,
  type AudioCoordinator,
  type AudioCoordinatorOptions,
  type IsolatedYouTubePlayerBridge,
} from '@coqui/platform';
import {
  FakeAudioCoordinator,
  FakeClipPlayer,
  FakeClock,
  FakePhoneVoice,
  FakeSpeechListener,
  FakeTownStageFactory,
} from '@coqui/testing';
import { Mulberry32 } from '@coqui/contracts';
import { vi } from 'vitest';

import type { BuildFacts, CallSupport, Host } from '../src/start/host.ts';
import type { WindowChannel } from '../src/start/presence.ts';
import { MemoryMediaStore } from './fake-media.ts';
import { readRepo, SEED_NOW } from './helpers.ts';

/** A browser's storage that stays in memory. */
export class MemoryStorage implements Storage {
  readonly values = new Map<string, string>();

  get length(): number {
    return this.values.size;
  }

  clear(): void {
    this.values.clear();
  }

  getItem(key: string): string | null {
    return this.values.get(key) ?? null;
  }

  key(index: number): string | null {
    return [...this.values.keys()][index] ?? null;
  }

  removeItem(key: string): void {
    this.values.delete(key);
  }

  setItem(key: string, value: string): void {
    this.values.set(key, value);
  }
}

export class MemoryBooks implements BookFileStore, ListableBookFileStore {
  readonly bodies = new Map<string, string>();

  writeBook(id: string, content: string): Promise<void> {
    this.bodies.set(id, content);
    return Promise.resolve();
  }

  readBook(id: string): Promise<string | null> {
    return Promise.resolve(this.bodies.get(id) ?? null);
  }

  deleteBook(id: string): Promise<void> {
    this.bodies.delete(id);
    return Promise.resolve();
  }

  bookIds(): Promise<readonly string[]> {
    return Promise.resolve([...this.bodies.keys()]);
  }
}

export function fakeLifecycle(launch: AppIntent | null = null) {
  const stateListeners = new Set<(state: AppState) => void>();
  const intentListeners = new Set<(intent: AppIntent) => void>();
  let state: AppState = 'active';
  return {
    current: () => state,
    onStateChange(listener: (next: AppState) => void) {
      stateListeners.add(listener);
      return () => {
        stateListeners.delete(listener);
      };
    },
    onNewIntent(listener: (intent: AppIntent) => void) {
      intentListeners.add(listener);
      return () => {
        intentListeners.delete(listener);
      };
    },
    launchIntent: () => Promise.resolve(launch),
    move(next: AppState): void {
      state = next;
      for (const listener of stateListeners) listener(next);
    },
    send(intent: AppIntent): void {
      for (const listener of intentListeners) listener(intent);
    },
  };
}

export const fakeNavigator: AppNavigator = {
  go: () => undefined,
  back: () => undefined,
};

type StorageListener = (key: string | null) => void;

/** One tab's view of the browser's storage: the other tabs hear what it changes. */
class TabStorage implements Storage {
  constructor(
    private readonly memory: MemoryStorage,
    private readonly changed: (key: string | null) => void,
  ) {}

  get length(): number {
    return this.memory.length;
  }

  key(index: number): string | null {
    return this.memory.key(index);
  }

  getItem(key: string): string | null {
    return this.memory.getItem(key);
  }

  setItem(key: string, value: string): void {
    const before = this.memory.getItem(key);
    this.memory.setItem(key, value);
    if (before !== value) this.changed(key);
  }

  removeItem(key: string): void {
    const before = this.memory.getItem(key);
    this.memory.removeItem(key);
    if (before !== null) this.changed(key);
  }

  clear(): void {
    this.memory.clear();
    this.changed(null);
  }
}

/**
 * One browser: its tabs share the storage, the books and the restore journal. As in a browser, a
 * tab hears of another's change later: here, when `deliver` is called.
 */
export function fakeBrowser(memory = new MemoryStorage()) {
  const books = new MemoryBooks();
  const journal = createMemoryRestoreJournal();
  const tabs = new Set<Set<StorageListener>>();
  let waiting: (() => void)[] = [];
  // The channel the windows tell each other to step aside over, a tab not hearing its own.
  const callers = new Set<Set<() => void>>();
  let heldMessages = false;
  let delayed: (() => void)[] = [];
  return {
    memory,
    books,
    journal,
    /** Hands every waiting storage event to the tabs that did not make the change. */
    deliver(): void {
      const events = waiting;
      waiting = [];
      for (const event of events) event();
    },
    /** From now on a message between windows waits until `releaseMessages`. */
    holdMessages(): void {
      heldMessages = true;
    },
    /** Hands over every message that waits, and lets later ones through at once. */
    releaseMessages(): void {
      heldMessages = false;
      const late = delayed;
      delayed = [];
      for (const send of late) send();
    },
    /** Hands over the message at `index` of those waiting. */
    deliverOneMessage(index: number): void {
      const [send] = delayed.splice(index, 1);
      send?.();
    },
    /** How many messages between windows wait. */
    waitingMessages: (): number => delayed.length,
    /** How many storage events wait. */
    waitingEvents: (): number => waiting.length,
    /** Hands over the event at `index` of those waiting. */
    deliverOne(index: number): void {
      const [event] = waiting.splice(index, 1);
      event?.();
    },
    open() {
      const listeners = new Set<StorageListener>();
      tabs.add(listeners);
      const storage = new TabStorage(memory, (key) => {
        waiting.push(() => {
          for (const tab of tabs) {
            if (tab !== listeners) for (const listener of tab) listener(key);
          }
        });
      });
      const calls = new Set<() => void>();
      callers.add(calls);
      const windows: WindowChannel = {
        announce: () => {
          const send = () => {
            for (const other of callers) {
              if (other !== calls) for (const listener of [...other]) listener();
            }
          };
          if (heldMessages) delayed.push(send);
          else setTimeout(send, 0);
        },
        listen: (listener) => {
          calls.add(listener);
          return () => {
            calls.delete(listener);
          };
        },
      };
      return { storage, listeners, windows };
    },
  };
}

export type FakeBrowser = ReturnType<typeof fakeBrowser>;

export function fakeHost(
  seed: {
    readonly storage?: MemoryStorage;
    readonly browser?: FakeBrowser;
    /** A window of an older build: it holds no place and hears no one. */
    readonly unaware?: boolean;
    /** The call server the build names (`COQUI_CALL_TOKEN_URL`). */
    readonly callTokenUrl?: string;
    /** Who the learner is and the proof that this is our app: a host that has them. */
    readonly callSupport?: CallSupport;
    /** What the build holds. */
    readonly build?: Partial<BuildFacts>;
    /** The build offers the optional packs from its own origin. */
    readonly optionalMedia?: boolean;
    /** The files of the app that are not in the repository: the pins and the packs. */
    readonly files?: ReadonlyMap<string, string>;
    /** What a download of `url` gives. */
    readonly downloads?: ReadonlyMap<string, Uint8Array>;
  } = {},
) {
  // A tab of a browser, or else a phone.
  const tab = seed.browser?.open();
  const memory = seed.browser?.memory ?? seed.storage ?? new MemoryStorage();
  const books = seed.browser?.books ?? new MemoryBooks();
  const journal = seed.browser?.journal ?? createMemoryRestoreJournal();
  const lifecycle = fakeLifecycle();
  const audioDispose = vi.fn();
  const audioOptions: AudioCoordinatorOptions[] = [];
  const coordinator = new FakeAudioCoordinator();
  const stages = new FakeTownStageFactory<HTMLElement>();
  const mediaStore = new MemoryMediaStore();
  const downloads: string[] = [];
  const stageRequests: { installedModels: boolean }[] = [];
  const pickers = { files: vi.fn(() => Promise.resolve(null)), backups: vi.fn(() => Promise.resolve(null)) };
  const native = {
    webPages: vi.fn(() => ({ fetch: () => Promise.reject(new Error('no pages')) })),
    http: vi.fn(() => () => Promise.reject(new Error('no http'))),
    dictionarySaver: vi.fn(() => ({ save: () => Promise.resolve(null) })),
    destroyAll: vi.fn(() => Promise.resolve()),
  };
  const readFile: Host['readText'] = (path) => {
    const own = seed.files?.get(path);
    return own === undefined ? readRepo(path) : Promise.resolve(own);
  };
  const host: Host = {
    appInfo: {
      build: 'test',
      isWeb: tab !== undefined,
      isIos: false,
      isAndroid: tab === undefined,
      installed: tab === undefined,
      callsAllowed: false,
    },
    lifecycle,
    clock: new FakeClock(SEED_NOW),
    rng: new Mulberry32(1),
    haptics: { tick: () => undefined, unlock: () => undefined },
    openExternal: () => Promise.resolve(false),
    base: 'http://localhost/',
    readText: readFile,
    readExactText: readFile,
    createStageFactory: (_pack, installedModels) => {
      stageRequests.push({ installedModels });
      return stages;
    },
    callTokenUrl: seed.callTokenUrl ?? null,
    createCallSupport: () => seed.callSupport ?? null,
    optionalMedia: {
      enabled: seed.optionalMedia ?? false,
      openStore: () => mediaStore,
      fetchBytes: (url) => {
        downloads.push(url);
        const bytes = seed.downloads?.get(url);
        return bytes === undefined ? Promise.reject(new Error(`${url}: 404`)) : Promise.resolve(bytes);
      },
    },
    build: {
      starterPack: false,
      checkRecordings: false,
      pipelineNotices: false,
      ...seed.build,
    },
    stageAssets: (assetId) => `models/${assetId}.glb`,
    ...(tab === undefined || seed.unaware === true ? {} : { windows: tab.windows }),
    openStorage: () => Promise.resolve(openWebStorage(tab?.storage ?? memory)),
    onOtherTabChange: (listener) => {
      tab?.listeners.add(listener);
      return () => {
        tab?.listeners.delete(listener);
      };
    },
    createBooks: () => books,
    createRestoreJournal: () => journal,
    createCredentials: createMemoryCredentialStore,
    createBackupSaver: () => ({ saver: { save: () => Promise.resolve(null) } }),
    createAudio: (options) => {
      audioOptions.push(options);
      return {
        clips: new FakeClipPlayer(coordinator),
        speech: new FakeSpeechListener(coordinator),
        voice: new FakePhoneVoice(coordinator),
        mic: { start: () => Promise.reject(new Error('no microphone')) },
        call: { start: () => Promise.reject(new Error('no call audio')) },
        dispose: audioDispose,
      } as unknown as AudioCoordinator;
    },
    createFilePicker: () => ({ pick: pickers.files }),
    createBackupFilePicker: () => ({ pickJson: pickers.backups }),
    // A phone only.
    ...(tab === undefined
      ? {
          createWebPageFetcher: native.webPages,
          createNativeHttpGet: native.http,
          createDictionaryFileSaver: native.dictionarySaver,
          createYouTubeBridge: () => ({ destroyAll: native.destroyAll }) as unknown as IsolatedYouTubePlayerBridge,
        }
      : {}),
  };
  return {
    host,
    memory,
    books,
    journal,
    lifecycle,
    audioDispose,
    audioOptions,
    tab,
    stages,
    mediaStore,
    downloads,
    stageRequests,
    pickers,
    native,
  };
}
