import { describe, expect, it } from 'vitest';
import {
  createAppLifecycle,
  createMemoryCredentialStore,
  createNativeBackupFileSaver,
  createNativeCredentialStore,
  createNativeHttpGet,
  createWebBackupFileSaver,
  isNativeHost,
  type NativeHttpRequest,
  type NativeIntent,
  type NativeLifecyclePlugin,
  type WebDownloadHost,
} from '../src/index';
import { pluginError } from './fakes';

const purgeStaging = (): Promise<{ remaining: string[] }> => Promise.resolve({ remaining: [] });

const fileName = 'coqui-progress-2026-12-08.json';

describe('backup file saver', () => {
  function host(): {
    host: WebDownloadHost;
    log: string[];
    blobs: Blob[];
    timers: (() => void)[];
    fail: { click: boolean };
  } {
    const log: string[] = [];
    const blobs: Blob[] = [];
    const timers: (() => void)[] = [];
    const fail = { click: false };
    const anchor = {
      href: '',
      download: '',
      style: { display: '' },
      click: () => {
        if (fail.click) throw new Error('blocked');
        log.push(`click ${anchor.download} ${anchor.href} ${anchor.style.display}`);
      },
      remove: () => log.push('remove'),
    };
    return {
      log,
      blobs,
      timers,
      fail,
      host: {
        document: {
          createElement: () => anchor,
          body: { append: () => log.push('append') },
        } as unknown as Document,
        URL: {
          createObjectURL: (blob) => {
            blobs.push(blob);
            return 'blob:1';
          },
          revokeObjectURL: (url) => log.push(`revoke ${url}`),
        },
        setTimeout: (handler) => timers.push(handler),
      },
    };
  }

  it('downloads the text and revokes the address later', async () => {
    const web = host();
    await expect(createWebBackupFileSaver(web.host).save(fileName, '{"ñ":1}')).resolves.toBe(
      'your downloads',
    );
    expect(web.log).toEqual(['append', `click ${fileName} blob:1 none`, 'remove']);
    expect(web.blobs[0]?.type).toBe('application/json');
    expect(await web.blobs[0]?.text()).toBe('{"ñ":1}');
    web.timers[0]?.();
    expect(web.log.at(-1)).toBe('revoke blob:1');
  });

  it('a failed download rejects and cleans up', async () => {
    const web = host();
    web.fail.click = true;
    await expect(createWebBackupFileSaver(web.host).save(fileName, 'x')).rejects.toThrow('blocked');
    expect(web.log).toEqual(['append', 'revoke blob:1', 'remove']);
  });

  it.each(['', 'a/b', 'a\\b', '..', '.', '.x'])('refuses the file name "%s"', async (bad) => {
    let calls = 0;
    const saver = createNativeBackupFileSaver(
      { save: () => Promise.resolve({ location: String(++calls) }), purgeStaging },
      () => 'android',
    );
    await expect(saver.save(bad, 'x')).rejects.toThrow(TypeError);
    await expect(createWebBackupFileSaver(host().host).save(bad, 'x')).rejects.toThrow(TypeError);
    expect(calls).toBe(0);
  });

  it.each([
    ['android', 'the folder you picked'],
    ['ios', 'the Files app'],
  ])('on %s resolves the place, and null on cancel', async (platform, place) => {
    const seen: unknown[] = [];
    let location: string | null = 'somewhere';
    const saver = createNativeBackupFileSaver(
      {
        save: (options) => {
          seen.push(options);
          return Promise.resolve({ location });
        },
        purgeStaging,
      },
      () => platform,
    );
    await expect(saver.save(fileName, 'text')).resolves.toBe(place);
    location = null;
    await expect(saver.save(fileName, 'text')).resolves.toBeNull();
    expect(seen[0]).toEqual({ fileName, text: 'text' });
  });

  it('a native failure rejects', async () => {
    const saver = createNativeBackupFileSaver(
      { save: () => Promise.reject(pluginError('IO', 'no')), purgeStaging },
      () => 'android',
    );
    await expect(saver.save(fileName, 'x')).rejects.toThrow('no');
  });
});

describe('the native backup saver staging', () => {
  it('purges through the plugin and names what stays', async () => {
    const saver = createNativeBackupFileSaver(
      {
        save: () => Promise.resolve({}),
        purgeStaging: () => Promise.resolve({ remaining: ['pending.json'] }),
      },
      () => 'android',
    );
    await expect(saver.purgeStaging()).resolves.toEqual(['pending.json']);
  });
});

describe('credentials', () => {
  it('checks names in both stores', async () => {
    const native = createNativeCredentialStore({
      get: () => Promise.resolve({}),
      set: () => Promise.resolve(),
      delete: () => Promise.resolve(),
    });
    for (const store of [native, createMemoryCredentialStore()]) {
      for (const name of ['', 'A', 'a b', 'a/b', 'x'.repeat(65)]) {
        await expect(store.get(name)).rejects.toThrow(TypeError);
        await expect(store.set(name, 'v')).rejects.toThrow(TypeError);
        await expect(store.delete(name)).rejects.toThrow(TypeError);
      }
      await expect(store.get('a_b.c-1')).resolves.toBeNull();
    }
  });

  it('the memory store deletes', async () => {
    const store = createMemoryCredentialStore();
    await store.set('k', 'v');
    await store.delete('k');
    await expect(store.get('k')).resolves.toBeNull();
  });
});

describe('native HTTP GET', () => {
  it('asks for text and drops Origin and Cookie in any case', async () => {
    const seen: unknown[] = [];
    const get = createNativeHttpGet({
      get: (options) => {
        seen.push(options);
        return Promise.resolve({ status: 200, headers: { a: 'b' }, data: 'body' });
      },
    });
    const request: NativeHttpRequest = {
      url: 'https://example.com/x',
      headers: { ORIGIN: 'o', cookie: 'c', CoOkIe: 'd', 'User-Agent': 'u' },
      connectTimeout: 1,
      readTimeout: 2,
      responseType: 'text',
    };
    await expect(get(request)).resolves.toEqual({ status: 200, headers: { a: 'b' }, data: 'body' });
    expect(seen).toEqual([{ ...request, headers: { 'User-Agent': 'u' } }]);
  });
});

class FakeDocument extends EventTarget {
  visibilityState: DocumentVisibilityState = 'visible';
}

function lifecyclePlugin(): {
  plugin: NativeLifecyclePlugin;
  emit: (event: string, value: unknown) => void;
  count: () => number;
  intent: { value: NativeIntent | null; error: Error | null };
} {
  const listeners = new Map<string, Set<(value: never) => void>>();
  const intent: { value: NativeIntent | null; error: Error | null } = { value: null, error: null };
  return {
    intent,
    emit: (event, value) => {
      for (const listener of listeners.get(event) ?? []) listener(value as never);
    },
    count: () => [...listeners.values()].reduce((sum, set) => sum + set.size, 0),
    plugin: {
      addListener: (event: string, listener: (value: never) => void) => {
        const set = listeners.get(event) ?? new Set();
        listeners.set(event, set.add(listener));
        return Promise.resolve({ remove: () => Promise.resolve(void set.delete(listener)) });
      },
      launchIntent: () =>
        intent.error === null
          ? Promise.resolve({ intent: intent.value })
          : Promise.reject(intent.error),
    },
  };
}

const settle = (): Promise<void> => new Promise((resolve) => setTimeout(resolve, 0));

describe('app lifecycle', () => {
  function setup(): ReturnType<typeof lifecyclePlugin> & {
    doc: FakeDocument;
    win: EventTarget;
    lifecycle: ReturnType<typeof createAppLifecycle>;
  } {
    const native = lifecyclePlugin();
    const doc = new FakeDocument();
    const win = new EventTarget();
    const lifecycle = createAppLifecycle({
      plugin: native.plugin,
      doc: doc as unknown as Document,
      win: win as unknown as Window,
    });
    return { ...native, doc, win, lifecycle };
  }

  it('merges native and web events and only reports changes', () => {
    const { emit, doc, win, lifecycle } = setup();
    const seen: string[] = [];
    lifecycle.onStateChange((s) => seen.push(s));
    emit('appStateChange', { state: 'active' });
    expect(seen).toEqual([]);
    emit('appStateChange', { state: 'background' });
    doc.visibilityState = 'hidden';
    doc.dispatchEvent(new Event('visibilitychange'));
    win.dispatchEvent(new Event('pagehide'));
    expect(seen).toEqual(['background']);
    doc.visibilityState = 'visible';
    win.dispatchEvent(new Event('pageshow'));
    doc.dispatchEvent(new Event('visibilitychange'));
    emit('appStateChange', { state: 'active' });
    expect(seen).toEqual(['background', 'active']);
  });

  it('says the current state, also before anyone subscribes', () => {
    const { doc, lifecycle } = setup();
    expect(lifecycle.current()).toBe('active');
    doc.visibilityState = 'hidden';
    expect(lifecycle.current()).toBe('background');
    doc.visibilityState = 'visible';
    expect(lifecycle.current()).toBe('active');
  });

  it('unsubscribe removes every listener it added', async () => {
    const { emit, doc, win, count, lifecycle } = setup();
    const seen: unknown[] = [];
    const offState = lifecycle.onStateChange((s) => seen.push(s));
    const offIntent = lifecycle.onNewIntent((i) => seen.push(i));
    await settle();
    expect(count()).toBe(2);
    offState();
    offIntent();
    await settle();
    expect(count()).toBe(0);
    doc.visibilityState = 'hidden';
    doc.dispatchEvent(new Event('visibilitychange'));
    win.dispatchEvent(new Event('pagehide'));
    emit('newIntent', {});
    expect(seen).toEqual([]);
  });

  it('removes a native listener unsubscribed before it was added', async () => {
    const { count, lifecycle } = setup();
    lifecycle.onStateChange(() => undefined)();
    await settle();
    expect(count()).toBe(0);
  });

  it('reports intents with every field', async () => {
    const { emit, intent, lifecycle } = setup();
    const seen: unknown[] = [];
    lifecycle.onNewIntent((i) => seen.push(i));
    emit('newIntent', { action: 'android.intent.action.SEND', text: 'hola' });
    expect(seen).toEqual([
      { action: 'android.intent.action.SEND', data: null, type: null, text: 'hola' },
    ]);
    await expect(lifecycle.launchIntent()).resolves.toBeNull();
    intent.value = { data: 'coqui://x' };
    await expect(lifecycle.launchIntent()).resolves.toEqual({
      action: null,
      data: 'coqui://x',
      type: null,
      text: null,
    });
    intent.error = pluginError('UNIMPLEMENTED');
    await expect(lifecycle.launchIntent()).resolves.toBeNull();
    intent.error = pluginError('OTHER', 'bad');
    await expect(lifecycle.launchIntent()).rejects.toThrow('bad');
  });
});

describe('native host', () => {
  it('asks Capacitor', () => {
    expect(isNativeHost({ isNativePlatform: () => true })).toBe(true);
    expect(isNativeHost()).toBe(false);
  });
});
