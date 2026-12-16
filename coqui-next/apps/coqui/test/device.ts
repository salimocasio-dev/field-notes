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

export function device(kind: DeviceKind, seed: Readonly<Record<string, string>>) {
  if (kind === 'browser') {
    // Without Web Locks a browser restores nothing.
    vi.stubGlobal('navigator', {
      locks: { request: (_name: string, _how: unknown, work: () => unknown) => work() },
    });
    const memory = new MemoryStorage();
    for (const [key, value] of Object.entries(seed)) memory.setItem(key, value);
    const fake = fakeHost({ browser: fakeBrowser(memory) });
    return { ...fake, stored: () => Object.fromEntries(memory.values) };
  }
  const entries = new Map(Object.entries(seed));
  const plugin = {
    prefsGetAll: () => Promise.resolve({ entries: Object.fromEntries(entries) }),
    prefsKeys: () => Promise.resolve({ keys: [...entries.keys()] }),
    prefsSet: ({ key, value }: { key: string; value: string }) => {
      entries.set(key, value);
      return Promise.resolve();
    },
    prefsRemove: ({ key }: { key: string }) => {
      entries.delete(key);
      return Promise.resolve();
    },
    prefsFlush: () => Promise.resolve(),
  } as unknown as NativeStoragePlugin;
  const fake = fakeHost();
  const host: Host = { ...fake.host, openStorage: () => openNativeStorage(plugin) };
  return { ...fake, host, stored: () => Object.fromEntries(entries) };
}
