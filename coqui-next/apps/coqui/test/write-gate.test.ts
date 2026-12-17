// @vitest-environment node
// What the gate remembers of the writes the storage has not confirmed.
import { describe, expect, it } from 'vitest';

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
