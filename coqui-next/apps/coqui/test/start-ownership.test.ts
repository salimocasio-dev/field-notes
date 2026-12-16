// @vitest-environment node
// Who may write: nothing of a run lands on a restored or erased progress, and a failed start
// leaves no second owner of the storage.
import { languageProgressKey, SPANISH } from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { describe, expect, it, vi } from 'vitest';

import { createRunController } from '../src/start/controller.ts';
import type { IntentInbox } from '../src/start/intents.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { AppTownEngine, TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { fakeHost, fakeNavigator, MemoryStorage, type MemoryBooks } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';

const intents: IntentInbox = { take: () => () => undefined, close: () => undefined };
const options = (restart: () => void = () => undefined) => ({
  navigator: fakeNavigator,
  intents,
  restart,
});
const saveKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const settle = () => new Promise((done) => setTimeout(done, 0));

const seeded = (money: number): MemoryStorage => {
  const memory = new MemoryStorage();
  memory.setItem(saveKey, encodeSave(makeSave({ money })));
  return memory;
};

const contents = (memory: MemoryStorage) => Object.fromEntries(memory.values);

/** Holds the next listing of the books, which a restore and an erase make while they work. */
function holdBooks(books: MemoryBooks) {
  const list = books.bookIds.bind(books);
  const spy = vi.spyOn(books, 'bookIds');
  let finish: (failed: boolean) => void = () => undefined;
  const reached = new Promise<void>((arrived) => {
    spy.mockImplementationOnce(
      () =>
        new Promise((resolve, reject) => {
          finish = (failed) => {
            if (failed) reject(new Error('the books cannot be listed'));
            else resolve(list());
          };
          arrived();
        }),
    );
  });
  return {
    reached,
    succeed: () => {
      finish(false);
    },
    /** This listing and every later one fails. */
    fail: () => {
      spy.mockRejectedValue(new Error('the books cannot be listed'));
      finish(true);
    },
  };
}

/** Writes through everything of a run that can write. */
function play(run: CoquiRun, word: string): void {
  run.engine.dispatch({ type: 'setQuietMode', enabled: true });
  run.extras.progressStores.forLanguage(SPANISH).markMet(word);
  void run.services.keyValueStore.write('note', word);
}

/** A run whose money is 1, with a backup file in which it is 40. */
async function runAndBackup() {
  const memory = seeded(40);
  const restart = vi.fn();
  const fake = fakeHost({ storage: memory });
  const first = await startCoqui(fake.host, options());
  const file = await first.extras.progressBackup.makeFile();
  const restored = contents(memory);
  await first.dispose();
  memory.setItem(saveKey, encodeSave(makeSave({ money: 1 })));
  const run = await startCoqui(fake.host, options(restart));
  return { ...fake, run, restart, file, restored };
}

describe('writes during a restore', () => {
  it('are dropped when it succeeds, as are all later ones', async () => {
    const { run, restart, file, restored, memory, books, lifecycle } = await runAndBackup();
    const held = holdBooks(books);
    const restoring = run.extras.progressBackup.restore(file);
    await held.reached;
    play(run, 'perro');
    held.succeed();
    await restoring;
    expect(restart).toHaveBeenCalledOnce();
    expect(contents(memory)).toEqual(restored);

    // After the run was told to start again, before and while it closes.
    play(run, 'gato');
    lifecycle.move('background');
    await run.flush();
    await run.dispose();
    await settle();
    expect(contents(memory)).toEqual(restored);
  });

  it('go through in order when it fails, and the run carries on', async () => {
    const { run, restart, file, memory, books } = await runAndBackup();
    const before = contents(memory);
    const held = holdBooks(books);
    const restoring = run.extras.progressBackup.restore(file);
    const refused = expect(restoring).rejects.toMatchObject({ name: 'BackupFileError' });
    await held.reached;
    play(run, 'perro');
    void run.services.keyValueStore.write('note', 'last');
    await settle();
    expect(contents(memory)).toEqual(before);

    held.fail();
    await refused;
    await run.flush();
    expect(restart).not.toHaveBeenCalled();
    expect(memory.getItem(saveKey)).toBe(encodeSave(run.engine.exportSave()));
    expect(memory.getItem(wordsKey)).toContain('perro');
    expect(memory.getItem('coqui.app.note')).toBe('last');
    expect(run.engine.saveFailed.get()).toBe(false);

    play(run, 'gato');
    await run.flush();
    expect(memory.getItem(wordsKey)).toContain('gato');
    await run.dispose();
  });

  it('do not keep a run from closing', async () => {
    const { run, file, restored, memory, books } = await runAndBackup();
    const held = holdBooks(books);
    const restoring = run.extras.progressBackup.restore(file);
    await held.reached;
    play(run, 'perro');
    const closing = run.dispose();
    held.succeed();
    await Promise.all([restoring, closing]);
    expect(contents(memory)).toEqual(restored);
  });

  it('are written by a run that closes while the restore fails', async () => {
    const { run, file, memory, books } = await runAndBackup();
    const held = holdBooks(books);
    const refused = expect(run.extras.progressBackup.restore(file)).rejects.toThrow();
    await held.reached;
    play(run, 'perro');
    const closing = run.dispose();
    held.fail();
    await Promise.all([refused, closing]);
    expect(memory.getItem(wordsKey)).toContain('perro');
  });
});

describe('writes during an erase', () => {
  const erasing = async () => {
    const memory = seeded(7);
    const restart = vi.fn();
    const fake = fakeHost({ storage: memory });
    const run = await startCoqui(fake.host, options(restart));
    const held = holdBooks(fake.books);
    const erased = run.extras.progressBackup.eraseAll();
    return { ...fake, run, restart, held, erased };
  };
  const ownKeys = (memory: MemoryStorage) =>
    [...memory.values.keys()].filter((key) => key.startsWith('coqui.'));

  it('are dropped when it succeeds, as are all later ones', async () => {
    const { run, restart, held, erased, memory } = await erasing();
    await held.reached;
    play(run, 'perro');
    held.succeed();
    await erased;
    expect(restart).toHaveBeenCalledOnce();
    play(run, 'gato');
    await run.flush();
    await run.dispose();
    await settle();
    expect(ownKeys(memory)).toEqual([]);
  });

  // What is stored no longer matches what the run holds: it starts again from storage.
  it('are dropped when it fails part way, and the run starts again', async () => {
    const { run, restart, held, erased, memory } = await erasing();
    const refused = expect(erased).rejects.toMatchObject({ name: 'BackupFileError' });
    await held.reached;
    play(run, 'perro');
    held.fail();
    await refused;
    expect(restart).toHaveBeenCalledOnce();
    play(run, 'gato');
    await run.flush();
    await run.dispose();
    await settle();
    expect([...memory.values.values()].join()).not.toMatch(/perro|gato/);
  });
});

describe('a start that fails', () => {
  const quiet = () => vi.spyOn(console, 'error').mockImplementation(() => undefined);

  it('closes what it made, writes nothing afterwards, and can be tried again', async () => {
    quiet();
    const memory = seeded(40);
    const written = vi.spyOn(memory, 'setItem');
    const { host, lifecycle } = fakeHost({ storage: memory });
    let fail = true;
    const flaky = {
      ...host,
      readText: (path: string) => {
        if (!fail || !path.startsWith('historia/')) return host.readText(path);
        fail = false;
        return Promise.reject(new Error('offline'));
      },
    };
    const closed = vi.spyOn(ProgressStores.prototype, 'dispose');
    const controller = createRunController(flaky, { navigator: fakeNavigator });
    controller.start();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('failed');
    });
    expect(closed).toHaveBeenCalledOnce();
    written.mockClear();
    lifecycle.move('background');
    await settle();
    expect(written).not.toHaveBeenCalled();

    controller.retry();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('ready');
    });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    expect(state.run.engine.state.money).toBe(40);
    await state.run.dispose();
  });

  it('closes the Town engine when the audio cannot be made', async () => {
    const { host } = fakeHost({ storage: seeded(40) });
    const engine = vi.spyOn(AppTownEngine.prototype, 'dispose');
    const stores = vi.spyOn(ProgressStores.prototype, 'dispose');
    const silent = {
      ...host,
      createAudio: () => {
        throw new Error('no audio');
      },
    };
    await expect(startCoqui(silent, options())).rejects.toThrow('no audio');
    expect(engine).toHaveBeenCalledOnce();
    expect(stores).toHaveBeenCalledOnce();
  });

  it('closes the audio too when a later step fails', async () => {
    const { host, audioDispose } = fakeHost({ storage: seeded(40) });
    const engine = vi.spyOn(AppTownEngine.prototype, 'dispose');
    const deaf = {
      ...host,
      lifecycle: {
        ...host.lifecycle,
        onStateChange: () => {
          throw new Error('no lifecycle');
        },
      },
    };
    await expect(startCoqui(deaf, options())).rejects.toThrow('no lifecycle');
    expect(audioDispose).toHaveBeenCalledOnce();
    expect(engine).toHaveBeenCalledOnce();
  });
});
