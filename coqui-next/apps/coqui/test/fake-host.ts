import type { AppNavigator, BookFileStore, ListableBookFileStore } from '@coqui/contracts';
import {
  createMemoryCredentialStore,
  createMemoryRestoreJournal,
  openWebStorage,
  type AppIntent,
  type AppState,
  type AudioCoordinator,
  type AudioCoordinatorOptions,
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

import type { Host } from '../src/start/host.ts';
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

export function fakeHost(seed: { readonly storage?: MemoryStorage } = {}) {
  const memory = seed.storage ?? new MemoryStorage();
  const books = new MemoryBooks();
  const journal = createMemoryRestoreJournal();
  const lifecycle = fakeLifecycle();
  const audioDispose = vi.fn();
  const audioOptions: AudioCoordinatorOptions[] = [];
  const coordinator = new FakeAudioCoordinator();
  const host: Host = {
    appInfo: {
      build: 'test',
      isWeb: false,
      isIos: false,
      isAndroid: true,
      installed: true,
      callsAllowed: false,
    },
    lifecycle,
    clock: new FakeClock(SEED_NOW),
    rng: new Mulberry32(1),
    haptics: { tick: () => undefined, unlock: () => undefined },
    openExternal: () => Promise.resolve(false),
    base: 'http://localhost/',
    readText: readRepo,
    stageFactory: new FakeTownStageFactory<HTMLElement>(),
    stageAssets: (assetId) => `models/${assetId}.glb`,
    openStorage: () => Promise.resolve(openWebStorage(memory)),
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
        dispose: audioDispose,
      } as unknown as AudioCoordinator;
    },
  };
  return { host, memory, books, journal, lifecycle, audioDispose, audioOptions };
}
