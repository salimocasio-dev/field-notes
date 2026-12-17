// @vitest-environment node
// A feature handles its own failed write: the run's flush replays the app's own records only. The
// library's index is the feature's, so a refused add or remove is never written again by a flush.
import { ReadingStore } from '@coqui/feature-library';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { device, DEVICES, startOptions, type DeviceKind } from './device.ts';
import { stubWebLocks } from './web-locks.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

const indexKey = `coqui.${ReadingStore.space}.texts`;
const readingOf = (run: CoquiRun) =>
  new ReadingStore(run.extras.storageSpace(ReadingStore.space), run.services.bookFileStore);
const BOOK = { now: 100, title: 'Mi libro', body: 'Hola casa.', generated: false, isNew: true } as const;

/** Every way the run flushes: the learner's, the app going away, an export and the run ending. */
const FLUSHES: readonly (readonly [string, (kind: DeviceKind) => (run: CoquiRun, host: ReturnType<typeof device>) => Promise<void>])[] = [
  ['a flush', () => (run) => run.flush()],
  [
    'the app going to the background',
    () => async (run, phone) => {
      phone.lifecycle.move('background');
      await run.flush();
    },
  ],
  [
    'an export',
    () => async (run) => {
      await run.extras.progressBackup.makeFile();
    },
  ],
  ['the run ending', () => (run) => run.dispose()],
];

describe.each(DEVICES)('a library write the device refused, on a %s', (kind) => {
  describe.each(FLUSHES)('then %s', (_name, flushWith) => {
    it('leaves no index entry without its book after a refused add', async () => {
      stubWebLocks();
      const phone = device(kind, {});
      const run = await startCoqui(phone.host, startOptions);
      phone.setFault((write) => (write.key === indexKey ? 'reject' : null));
      await expect(readingOf(run).add(BOOK)).rejects.toThrow();
      expect(readingOf(run).texts()).toHaveLength(0);

      phone.setFault(null);
      await flushWith(kind)(run, phone);
      const next = await startCoqui(phone.host, startOptions);
      const store = readingOf(next);
      expect(await store.loadTexts()).toHaveLength(0);
      expect(phone.stored()[indexKey] ?? '[]').toBe('[]');
      await next.dispose();
      if (_name !== 'the run ending') await run.dispose();
    });

    it('keeps the entry and its book after a refused remove', async () => {
      stubWebLocks();
      const phone = device(kind, {});
      const run = await startCoqui(phone.host, startOptions);
      const added = await readingOf(run).add(BOOK);
      await run.flush();
      phone.setFault((write) => (write.key === indexKey ? 'reject' : null));
      await expect(readingOf(run).remove(added.id)).rejects.toThrow();

      phone.setFault(null);
      await flushWith(kind)(run, phone);
      const next = await startCoqui(phone.host, startOptions);
      const store = readingOf(next);
      expect((await store.loadTexts()).map((text) => text.id)).toEqual([added.id]);
      expect(await next.services.bookFileStore.readBook(added.id)).toBe(BOOK.body);
      await next.dispose();
      if (_name !== 'the run ending') await run.dispose();
    });
  });
});
