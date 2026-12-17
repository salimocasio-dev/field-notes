// A phone and a browser that keep what they are given from one start to the next.
import { openNativeStorage, type NativeStoragePlugin } from '@coqui/platform';
import { vi } from 'vitest';

import type { Host } from '../src/start/host.ts';
import type { IntentInbox } from '../src/start/intents.ts';
import type { StartOptions } from '../src/start/start.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';

export const DEVICES = ['phone', 'browser'] as const;
export type DeviceKind = (typeof DEVICES)[number];

const intents: IntentInbox = { take: () => () => undefined, close: () => undefined };
export const startOptions: StartOptions = {
  navigator: fakeNavigator,
  intents,
  restart: () => undefined,
};

/** What a device does with one write: refuses it, or takes it and keeps nothing. */
export type Fault = (write: {
  readonly key: string;
  readonly value: string;
  /** The characters stored now, and under this key. */
  readonly total: number;
  readonly before: number;
}) => 'reject' | 'drop' | null;

/** A browser storage that can be made to refuse or lose a write, as a full one does. */
class FaultyStorage extends MemoryStorage {
  fault: Fault | null = null;

  override setItem(key: string, value: string): void {
    const total = [...this.values.values()].reduce((sum, text) => sum + text.length, 0);
    const before = this.values.get(key)?.length ?? 0;
    const verdict = this.fault?.({ key, value, total, before }) ?? null;
    if (verdict === 'reject') throw new Error('QuotaExceededError');
    if (verdict === null) super.setItem(key, value);
  }
}

/** `pause` is waited for before each write a phone makes. */
export function device(
  kind: DeviceKind,
  seed: Readonly<Record<string, string>>,
  pause?: () => Promise<void>,
) {
  if (kind === 'browser') {
    // Without Web Locks a browser restores nothing.
    vi.stubGlobal('navigator', {
      locks: { request: (_name: string, _how: unknown, work: () => unknown) => work() },
    });
    const memory = new FaultyStorage();
    for (const [key, value] of Object.entries(seed)) memory.setItem(key, value);
    const fake = fakeHost({ browser: fakeBrowser(memory) });
    return {
      ...fake,
      stored: () => Object.fromEntries(memory.values),
      setFault: (fault: Fault | null) => {
        memory.fault = fault;
      },
      /** A browser writes at once: there is nothing to hold. */
      holdWrites: () => () => undefined,
    };
  }
  const entries = new Map(Object.entries(seed));
  let fault: Fault | null = null;
  let held: Promise<void> | null = null;
  const plugin = {
    prefsGetAll: () => Promise.resolve({ entries: Object.fromEntries(entries) }),
    prefsKeys: () => Promise.resolve({ keys: [...entries.keys()] }),
    prefsSet: async ({ key, value }: { key: string; value: string }) => {
      await pause?.();
      if (held !== null) await held;
      const total = [...entries.values()].reduce((sum, text) => sum + text.length, 0);
      const verdict = fault?.({ key, value, total, before: entries.get(key)?.length ?? 0 }) ?? null;
      if (verdict === 'reject') throw new Error('the preferences are full');
      if (verdict === null) entries.set(key, value);
    },
    prefsRemove: ({ key }: { key: string }) => {
      entries.delete(key);
      return Promise.resolve();
    },
    prefsFlush: () => Promise.resolve(),
  } as unknown as NativeStoragePlugin;
  const fake = fakeHost();
  const host: Host = { ...fake.host, openStorage: () => openNativeStorage(plugin) };
  return {
    ...fake,
    host,
    stored: () => Object.fromEntries(entries),
    setFault: (next: Fault | null) => {
      fault = next;
    },
    /** Holds every write on the phone until the returned function is called. */
    holdWrites: () => {
      let release = (): void => undefined;
      held = new Promise<void>((done) => {
        release = done;
      });
      return release;
    },
  };
}
