// @vitest-environment node
// A backup whose snapshot was taken, and whose books were still being read, while a save of this
// run went through: the file holds what the learner has, not the older text of the snapshot.
import { languageProgressKey, SPANISH } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { device, DEVICES, startOptions, type DeviceKind } from './device.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

const wordsKey = languageProgressKey(SPANISH.code);
const language = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;

type Device = ReturnType<typeof device>;

/** The next `count` book reads wait for `release`; `reached` says the first has been made. */
function holdBookReads(fake: Device, count = 1) {
  const original = fake.books.readBook.bind(fake.books);
  let release = (): void => undefined;
  let reach = (): void => undefined;
  const reached = new Promise<void>((done) => {
    reach = done;
  });
  const gate = new Promise<void>((done) => {
    release = done;
  });
  let left = count;
  fake.books.readBook = async (id) => {
    if (left > 0) {
      left -= 1;
      reach();
      await gate;
    }
    return original(id);
  };
  return { reached, release };
}

/** A device with one book, a started run, and a cold start from `file`. */
async function started(kind: DeviceKind) {
  const fake = device(kind, {});
  await fake.books.writeBook('libro', 'a body');
  const run = await startCoqui(fake.host, startOptions);
  return { fake, run };
}

async function coldFrom(kind: DeviceKind, file: string): Promise<CoquiRun> {
  const fresh = device(kind, {});
  const run = await startCoqui(fresh.host, startOptions);
  await run.extras.progressBackup.restore(file);
  await run.dispose();
  return startCoqui(fresh.host, startOptions);
}

describe.each(DEVICES)('a backup on a %s whose save went through during the export', (kind) => {
  it('holds the second hearing that a later retry saved', async () => {
    const { fake, run } = await started(kind);
    language(run).markMet('perro');
    language(run).heard('perro');
    await run.flush();
    language(run).heard('perro');
    fake.setFault((write) => (write.key === wordsKey ? 'reject' : null));
    const hold = holdBookReads(fake);
    const made = run.extras.progressBackup.makeFile();
    await hold.reached;
    fake.setFault(null);
    fake.lifecycle.move('background');
    await vi.waitFor(() => {
      expect(fake.stored()[wordsKey]).toContain('"oida":2');
    });
    hold.release();
    const file = await made;
    const cold = await coldFrom(kind, file);
    expect(language(cold).word('perro')?.oida).toBe(2);
    await cold.dispose();
    await run.dispose();
  });

  it('holds all 31 words when room is made during the export', async () => {
    const { fake, run } = await started(kind);
    for (let n = 0; n < 3; n += 1) language(run).markMet(`palabra${String(n)}`);
    await run.flush();
    const room = fake.stored()[wordsKey]?.length ?? 0;
    fake.setFault((write) =>
      write.key === wordsKey && write.value.length > room ? 'reject' : null,
    );
    for (let n = 3; n < 31; n += 1) language(run).markMet(`palabra${String(n)}`);
    const hold = holdBookReads(fake);
    const made = run.extras.progressBackup.makeFile();
    await hold.reached;
    fake.setFault(null);
    fake.lifecycle.move('background');
    await vi.waitFor(() => {
      expect(fake.stored()[wordsKey]).toContain('palabra30');
    });
    hold.release();
    const file = await made;
    const cold = await coldFrom(kind, file);
    expect(Array.from(language(cold).words)).toHaveLength(31);
    await cold.dispose();
    await run.dispose();
  });

  it('is refused when the progress changes on every attempt, and works later', async () => {
    const { fake, run } = await started(kind);
    language(run).markMet('perro');
    await run.flush();
    let changing = true;
    const original = fake.books.readBook.bind(fake.books);
    let reads = 0;
    fake.books.readBook = async (id) => {
      const body = await original(id);
      if (changing) {
        reads += 1;
        language(run).addMinutes(1);
        await run.flush();
      }
      return body;
    };
    await expect(run.extras.progressBackup.makeFile()).rejects.toThrow(/progress kept changing/);
    expect(reads).toBe(5);
    changing = false;
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)[wordsKey]).toContain('perro');
    expect(run.extras.progressBackup.inspect(file).totalMinutes).toBe(5);
    await run.dispose();
  });
});
