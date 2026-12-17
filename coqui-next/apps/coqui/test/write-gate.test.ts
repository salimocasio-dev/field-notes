// @vitest-environment node
// What the gate remembers of the writes the storage has not confirmed.
import { describe, expect, it, vi } from 'vitest';

import { createWriteGate, type SpaceOfStorage } from '../src/start/write-gate.ts';

/** A storage whose writes finish when told to, and that can keep nothing of one. */
function fakeStore() {
  const values = new Map<string, string>();
  const finishers: ((verdict: 'keep' | 'lose' | 'fail') => void)[] = [];
  const store: SpaceOfStorage = {
    prefix: 'coqui.',
    read: (key) => values.get(key) ?? null,
    keys: () => [...values.keys()],
    write: (key, value) =>
      new Promise<void>((resolve, reject) => {
        finishers.push((verdict) => {
          if (verdict === 'fail') reject(new Error('refused'));
          else {
            if (verdict === 'keep') values.set(key, value);
            resolve();
          }
        });
      }),
    delete: (key) =>
      new Promise<void>((resolve) => {
        finishers.push((verdict) => {
          if (verdict === 'keep') values.delete(key);
          resolve();
        });
      }),
  };
  return { store, values, finish: (index: number, verdict: 'keep' | 'lose' | 'fail') => finishers[index]?.(verdict) };
}

const open = () => createWriteGate({ sharedWithOtherTabs: false, onStale: () => undefined });
const tick = () => new Promise((done) => setTimeout(done, 0));

describe('the gate remembers what the storage has not confirmed', () => {
  it('from the request until the storage gives the text back', async () => {
    const { store, finish } = fakeStore();
    const gate = open();
    const request = gate.wrap(store).write('a', 'one');
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'one']]));
    finish(0, 'keep');
    await request;
    expect(gate.unsaved().size).toBe(0);
  });

  it.each([
    ['refuses', 'fail'],
    ['drops', 'lose'],
  ] as const)('after a storage that %s the write', async (_name, verdict) => {
    const { store, finish } = fakeStore();
    const gate = open();
    const request = gate.wrap(store).write('a', 'one');
    finish(0, verdict);
    await request.catch(() => undefined);
    await tick();
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'one']]));
  });

  it('keeps a delete as null until the key is gone', async () => {
    const { store, values, finish } = fakeStore();
    values.set('a', 'one');
    const gate = open();
    const request = gate.wrap(store).delete('a');
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', null]]));
    finish(0, 'keep');
    await request;
    expect(gate.unsaved().size).toBe(0);
  });

  it('keeps the newest text, and an older write finishing late clears nothing', async () => {
    const { store, finish } = fakeStore();
    const gate = open();
    const wrapped = gate.wrap(store);
    const older = wrapped.write('a', 'one');
    const newer = wrapped.write('a', 'two');
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'two']]));
    finish(1, 'keep');
    await newer;
    // The storage now holds "two"; the older write lands last and is not what was asked for last.
    finish(0, 'lose');
    await older;
    expect(gate.unsaved().size).toBe(0);
  });

  it('does not clear the newer request when the older one is the one that is read back', async () => {
    const { store, values, finish } = fakeStore();
    const gate = open();
    const wrapped = gate.wrap(store);
    const older = wrapped.write('a', 'one');
    const newer = wrapped.write('a', 'two');
    finish(0, 'keep');
    await older;
    expect(values.get('a')).toBe('one');
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'two']]));
    finish(1, 'fail');
    await newer.catch(() => undefined);
    await tick();
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'two']]));
  });

  it('records a write that is held while a replace runs', async () => {
    const { store } = fakeStore();
    const gate = open();
    let release = (): void => undefined;
    const replacing = gate.replacing(
      () =>
        new Promise<void>((done) => {
          release = done;
        }),
      () => true,
    );
    void gate.wrap(store).write('a', 'one');
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'one']]));
    release();
    await replacing;
    // The replace succeeded: the run is over and storage is the truth.
    expect(gate.retired).toBe(true);
    expect(gate.unsaved().size).toBe(0);
  });

  it('forgets everything when retired, and records nothing afterwards', async () => {
    const { store } = fakeStore();
    const gate = open();
    const wrapped = gate.wrap(store);
    void wrapped.write('a', 'one');
    gate.retire();
    expect(gate.unsaved().size).toBe(0);
    await wrapped.write('b', 'two');
    expect(gate.unsaved().size).toBe(0);
  });
});

describe('a key another tab has deleted', () => {
  it('is overtaken, so an old unsaved record of this run is not laid over it', async () => {
    const values = new Map<string, string>([['a', 'old']]);
    const store: SpaceOfStorage = {
      prefix: 'coqui.',
      read: (key) => values.get(key) ?? null,
      keys: () => [...values.keys()],
      write: () => Promise.reject(new Error('refused')),
      delete: () => Promise.resolve(),
    };
    const gate = createWriteGate({ sharedWithOtherTabs: true, onStale: () => undefined });
    const wrapped = gate.wrap(store);
    expect(wrapped.read('a')).toBe('old');
    await wrapped.write('a', 'new').catch(() => undefined);
    await tick();
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'new']]));
    // Another tab deletes the record: start over, or a restore of a file that does not hold it.
    values.delete('a');
    expect(gate.overtaken('coqui.a')).toBe(true);
    expect(gate.unsaved().size).toBe(0);
  });

  it('is not overtaken when this run never read the key through the gate', () => {
    const gate = createWriteGate({ sharedWithOtherTabs: true, onStale: () => undefined });
    expect(gate.overtaken('coqui.never')).toBe(false);
  });
});

/** A storage that takes a write at once, unless `refusing`. */
function plainStore(refusing: { on: boolean }, initial: Record<string, string> = {}) {
  const values = new Map(Object.entries(initial));
  const writes: string[] = [];
  const store: SpaceOfStorage = {
    prefix: 'coqui.',
    read: (key) => values.get(key) ?? null,
    keys: () => [...values.keys()],
    write: (key, value) => {
      writes.push(`${key}=${value}`);
      if (refusing.on) return Promise.reject(new Error('refused'));
      values.set(key, value);
      return Promise.resolve();
    },
    delete: (key) => {
      writes.push(`${key}=`);
      if (!refusing.on) values.delete(key);
      return Promise.resolve();
    },
  };
  return { store, values, writes };
}

describe('asking again for what the storage did not take', () => {
  it.each([false, true])('writes the newest text of a refused key once there is room (shared: %s)', async (shared) => {
    const refusing = { on: true };
    const { store, values } = plainStore(refusing);
    const gate = createWriteGate({ sharedWithOtherTabs: shared, onStale: () => undefined });
    const wrapped = gate.wrap(store);
    await wrapped.write('a', 'one').catch(() => undefined);
    await wrapped.write('a', 'two').catch(() => undefined);
    await tick();
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'two']]));

    refusing.on = false;
    await gate.rewriteUnsaved(() => true);
    expect(values.get('a')).toBe('two');
    expect(gate.unsaved().size).toBe(0);
  });

  it('asks again for a delete that was refused', async () => {
    const refusing = { on: true };
    const { store, values } = plainStore(refusing, { a: 'one' });
    const gate = createWriteGate({ sharedWithOtherTabs: false, onStale: () => undefined });
    await gate.wrap(store).delete('a');
    await tick();
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', null]]));
    refusing.on = false;
    await gate.rewriteUnsaved(() => true);
    expect(values.has('a')).toBe(false);
    expect(gate.unsaved().size).toBe(0);
  });

  it('keeps what it could not write for the next time', async () => {
    const refusing = { on: true };
    const { store, values } = plainStore(refusing);
    const gate = createWriteGate({ sharedWithOtherTabs: false, onStale: () => undefined });
    await gate.wrap(store).write('a', 'one').catch(() => undefined);
    await tick();
    await gate.rewriteUnsaved(() => true);
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'one']]));
    refusing.on = false;
    await gate.rewriteUnsaved(() => true);
    expect(values.get('a')).toBe('one');
  });

  it('never writes over what another tab saved since', async () => {
    const refusing = { on: true };
    const { store, values, writes } = plainStore(refusing, { a: 'old' });
    const stale = vi.fn();
    const gate = createWriteGate({ sharedWithOtherTabs: true, onStale: stale });
    const wrapped = gate.wrap(store);
    expect(wrapped.read('a')).toBe('old');
    await wrapped.write('a', 'mine').catch(() => undefined);
    await tick();
    // Another tab saves its own text under the key.
    values.set('a', 'theirs');
    refusing.on = false;
    const before = writes.length;
    await gate.rewriteUnsaved(() => true);
    expect(writes.length).toBe(before);
    expect(values.get('a')).toBe('theirs');
    expect(gate.unsaved().size).toBe(0);
  });

  it('writes nothing once retired', async () => {
    const refusing = { on: true };
    const { store, values } = plainStore(refusing);
    const gate = createWriteGate({ sharedWithOtherTabs: false, onStale: () => undefined });
    await gate.wrap(store).write('a', 'one').catch(() => undefined);
    gate.retire();
    refusing.on = false;
    await gate.rewriteUnsaved(() => true);
    expect(values.has('a')).toBe(false);
  });

  it('is held while a replace runs, like any write', async () => {
    const refusing = { on: true };
    const { store, values } = plainStore(refusing);
    const gate = createWriteGate({ sharedWithOtherTabs: false, onStale: () => undefined });
    await gate.wrap(store).write('a', 'one').catch(() => undefined);
    await tick();
    refusing.on = false;
    let letGo = (): void => undefined;
    const replacing = gate.replacing(
      () => new Promise<void>((done) => { letGo = done; }),
      () => true,
    ).catch(() => undefined);
    const again = gate.rewriteUnsaved(() => true);
    await tick();
    expect(values.has('a')).toBe(false);
    letGo();
    await replacing;
    await again;
    // The replace ended the run: its held write is dropped, never laid over what replaced it.
    expect(values.has('a')).toBe(false);
  });
});

describe('only the keys asked for are written again', () => {
  it('leaves a key that is not its own to its writer', async () => {
    const refusing = { on: true };
    const { store, values } = plainStore(refusing);
    const gate = open();
    const wrapped = gate.wrap(store);
    await wrapped.write('own', 'one').catch(() => undefined);
    await wrapped.write('theirs', 'two').catch(() => undefined);
    await tick();
    refusing.on = false;
    await gate.rewriteUnsaved((key) => key === 'coqui.own');
    expect(values.get('own')).toBe('one');
    expect(values.has('theirs')).toBe(false);
    expect(gate.unsaved()).toEqual(new Map([['coqui.theirs', 'two']]));
  });
});

describe('a phone that answers without keeping the write', () => {
  /** A store that says it took each write, keeps it in a cache, and holds on the device what `keeps` says. */
  function echoing() {
    const cache = new Map<string, string>();
    const device = new Map<string, string>();
    const keeps = { on: false };
    const store: SpaceOfStorage = {
      prefix: 'coqui.',
      read: (key) => cache.get(key) ?? null,
      keys: () => [...cache.keys()],
      write: (key, value) => {
        cache.set(key, value);
        if (keeps.on) device.set(key, value);
        return Promise.resolve();
      },
      delete: (key) => {
        cache.delete(key);
        if (keeps.on) device.delete(key);
        return Promise.resolve();
      },
    };
    /** What a read of the whole device does: the cache is what the device holds. */
    const reload = (): void => {
      cache.clear();
      for (const [key, value] of device) cache.set(key, value);
    };
    return { store, cache, device, keeps, reload };
  }
  const own = (key: string): boolean => key === 'coqui.a';

  it('holds a key the device does not have after it is read back, and clears it once it does', async () => {
    const { store, keeps, reload } = echoing();
    const gate = open();
    await gate.wrap(store).write('a', 'one');
    await tick();
    // The echo looks saved.
    expect(gate.unsaved().size).toBe(0);
    reload();
    expect(gate.confirmAgainstStorage(own, true)).toBe(1);
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'one']]));
    expect(gate.waitsForDevice()).toBe(true);

    // Asking again while the device still drops it is no proof.
    await gate.rewriteUnsaved(own);
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', 'one']]));

    keeps.on = true;
    await gate.rewriteUnsaved(own);
    reload();
    expect(gate.confirmAgainstStorage(own, true)).toBe(0);
    expect(gate.unsaved().size).toBe(0);
    expect(gate.waitsForDevice()).toBe(false);
  });

  it('counts a delete the device did not keep, and a key that is not its own not at all', async () => {
    const { store, device, reload } = echoing();
    device.set('a', 'old');
    reload();
    const gate = open();
    const wrapped = gate.wrap(store);
    await wrapped.delete('a');
    await wrapped.write('b', 'two');
    await tick();
    reload();
    expect(gate.confirmAgainstStorage(own, true)).toBe(1);
    expect(gate.unsaved()).toEqual(new Map([['coqui.a', null]]));
  });

  it('counts every key it asked for when the device could not be read', async () => {
    const { store, keeps, reload } = echoing();
    keeps.on = true;
    const gate = open();
    await gate.wrap(store).write('a', 'one');
    await tick();
    reload();
    expect(gate.confirmAgainstStorage(own, false)).toBe(1);
    expect(gate.unsaved().size).toBe(1);
    expect(gate.confirmAgainstStorage(own, true)).toBe(0);
    expect(gate.unsaved().size).toBe(0);
  });

  it('knows nothing of a browser, whose reads are its storage', async () => {
    const { store, reload } = echoing();
    const gate = createWriteGate({ sharedWithOtherTabs: true, onStale: () => undefined });
    await gate.wrap(store).write('a', 'one');
    reload();
    expect(gate.confirmAgainstStorage(own, true)).toBe(0);
  });

  it('knows nothing once retired', async () => {
    const { store, reload } = echoing();
    const gate = open();
    await gate.wrap(store).write('a', 'one');
    reload();
    gate.retire();
    expect(gate.confirmAgainstStorage(own, true)).toBe(0);
    expect(gate.waitsForDevice()).toBe(false);
  });
});
