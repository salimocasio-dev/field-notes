// @vitest-environment node
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import {
  SPANISH_DICTIONARY_NOTICE_PATH,
  SPANISH_DICTIONARY_PATH,
  type ReadText,
} from '@coqui/content';
import { FEATURES, UNAVAILABLE_CALL_SESSION } from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { SPANISH } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { PINS_PATH } from '../src/media/pins.ts';
import { callSetupOf, createCallSessionFor } from '../src/start/call-session.ts';
import { createDictionaryExport } from '../src/start/dictionary-export.ts';
import { readPipelineNotices } from '../src/start/licence-notices.ts';
import { fetchingReadExactText, fetchingReadText } from '../src/start/read-text.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { parseVoiceTest, VOICE_TEST_PATH } from '../src/start/voice-test.ts';
import { createWelcomeOnce, WELCOME_SETTING_KEY, welcomeFinished } from '../src/start/welcome-once.ts';
import { releaseNativePlayers } from '../src/start/youtube-bridge.ts';
import { fakeBrowser, fakeHost, fakeNavigator } from './fake-host.ts';
import { encodeSave, makeSave, readRepo, repoRoot } from './helpers.ts';
import { bytesOf, makeArchive, pinsText } from './media-archive.ts';

const intents = { take: () => () => undefined, close: () => undefined };
const runs: CoquiRun[] = [];

async function started(seed: Parameters<typeof fakeHost>[0] = {}) {
  const made = fakeHost(seed);
  const run = await startCoqui(made.host, {
    navigator: fakeNavigator,
    intents,
    restart: () => undefined,
  });
  runs.push(run);
  return { ...made, run };
}

afterEach(async () => {
  for (const run of runs.splice(0)) await run.dispose();
});

const support = {
  credentials: { credential: () => Promise.resolve('tester') },
  appCheck: { limitedUseToken: () => Promise.resolve('token') },
};
const TOKEN_URL = 'https://calls.example.test/v1/call-token';

describe('the storage spaces of the features', () => {
  it('give one store per name, in the space the Flutter app used', async () => {
    const { run, memory } = await started();
    const { storageSpace } = run.extras;
    for (const name of ['feature_check', 'biblioteca', 'leer', 'yo', 'video', 'hablaprueba', 'speak', 'review']) {
      expect(storageSpace(name)).toBe(storageSpace(name));
      await storageSpace(name).write('probe', name);
      expect(memory.getItem(`coqui.${name}.probe`)).toBe(name);
    }
    expect(storageSpace('yo')).not.toBe(storageSpace('video'));
  });

  it('give the Town space of the pack that is on, and take its save through the engine', async () => {
    const { run, memory } = await started();
    const town = run.extras.storageSpace('town');
    const key = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
    await town.write('some_pref', 'x');
    expect(memory.getItem(`coqui.${townPackStorageSpace('es')}.some_pref`)).toBe('x');
    expect(town.read('some_pref')).toBe('x');
    // The save is the engine's record: a write of it is taken in, not stored aside.
    await town.write(TOWN_SAVE_KEY, encodeSave(makeSave({ flags: { 'room.mark': 'kept' } })));
    await run.engine.flushWrites();
    expect(run.engine.exportSave().worldFlags['room.mark']).toBe('kept');
    expect(memory.getItem(key)).toContain('room.mark');
  });
});

describe('the welcome', () => {
  const stores = () => {
    const progress = new ProgressStores(new FakeKeyValueStore(), new FakeClock(0));
    return { es: progress.forLanguage(SPANISH), other: progress.forLanguage({ ...SPANISH, code: 'fr' }) };
  };

  it('is finished when the setting is any truth', () => {
    const { es } = stores();
    expect(welcomeFinished(es)).toBe(false);
    es.setSetting(WELCOME_SETTING_KEY, 0);
    expect(welcomeFinished(es)).toBe(false);
    es.setSetting(WELCOME_SETTING_KEY, 1);
    expect(welcomeFinished(es)).toBe(true);
  });

  it('is asked once per app: a language that comes after a finished one is finished too', () => {
    const { es, other } = stores();
    const once = createWelcomeOnce();
    once(es);
    es.setSetting(WELCOME_SETTING_KEY, 1);
    once(other);
    expect(welcomeFinished(other)).toBe(true);
  });

  it('is not taken from one language to another that has not seen it either', () => {
    const { es, other } = stores();
    const once = createWelcomeOnce();
    once(es);
    once(other);
    expect(welcomeFinished(other)).toBe(false);
    once(other);
    expect(welcomeFinished(other)).toBe(false);
  });

  it('does not carry the setting across a reset', () => {
    const { es, other } = stores();
    const once = createWelcomeOnce();
    once(es);
    es.setSetting(WELCOME_SETTING_KEY, 1);
    once.reset();
    once(other);
    expect(welcomeFinished(other)).toBe(false);
  });

  it('is asked of the first language of a run when it was never finished', async () => {
    const { run } = await started();
    expect(welcomeFinished(run.services.progressStore)).toBe(false);
  });
});

describe('calls', () => {
  it('are on only when the build names a server AND the host gives the learner and the proof', () => {
    expect(callSetupOf({ callTokenUrl: null, createCallSupport: () => support })).toBeNull();
    expect(callSetupOf({ callTokenUrl: TOKEN_URL, createCallSupport: () => null })).toBeNull();
    expect(callSetupOf({ callTokenUrl: TOKEN_URL, createCallSupport: () => support })).toEqual({
      tokenUrl: TOKEN_URL,
      support,
    });
  });

  it('give the session that says "not available" when they are off', () => {
    const audio = { call: {} } as never;
    expect(createCallSessionFor(null, 'es', audio, 'http://localhost/')).toBe(UNAVAILABLE_CALL_SESSION);
  });

  it('are off in a run whose build names no server, and its plan is the course', async () => {
    const { run } = await started({ callSupport: support });
    expect(run.services.callSession).toBe(UNAVAILABLE_CALL_SESSION);
    expect(run.extras.callSession).toBe(UNAVAILABLE_CALL_SESSION);
    expect(run.services.appInfo.callsAllowed).toBe(false);
    expect(run.services.entitlements.plan).toBe('course');
    expect(run.services.entitlements.has('calls')).toBe(false);
    for (const feature of FEATURES.filter((one) => one !== 'calls')) {
      expect(run.services.entitlements.has(feature)).toBe(true);
    }
  });

  it('are off in a run whose host has no learner or proof, even with a server named', async () => {
    const { run } = await started({ callTokenUrl: TOKEN_URL });
    expect(run.services.callSession).toBe(UNAVAILABLE_CALL_SESSION);
    expect(run.services.appInfo.callsAllowed).toBe(false);
    expect(run.services.entitlements.plan).toBe('course');
  });

  it('are on, with the plan of the course and calls, when both are there', async () => {
    const { run } = await started({ callTokenUrl: TOKEN_URL, callSupport: support });
    expect(run.services.callSession).not.toBe(UNAVAILABLE_CALL_SESSION);
    expect(run.extras.callSession).toBe(run.services.callSession);
    expect(run.services.appInfo.callsAllowed).toBe(true);
    expect(run.services.entitlements.plan).toBe('courseAndCalls');
    expect(run.services.entitlements.has('calls')).toBe(true);
  });

  it('are not reached by a call that the plan does not hold: the session refuses to start', async () => {
    const { run } = await started();
    await expect(run.services.callSession?.start({} as never, {})).rejects.toThrow(/off|unavailable/iu);
  });
});

describe('the optional media never changes the plan', () => {
  const plan = (run: CoquiRun) => ({
    plan: run.services.entitlements.plan,
    has: FEATURES.map((feature) => run.services.entitlements.has(feature)),
  });

  it('whether it is not offered, installed, missing or broken', async () => {
    const none = await started();
    const offered = await started({ optionalMedia: true });
    const before = plan(none.run);
    expect(plan(offered.run)).toEqual(before);
    // Nothing is installed: the pack rows say it, and the plan does not.
    expect(offered.run.extras.media.packs.every((pack) => pack.status !== 'installed')).toBe(true);
    expect(plan(offered.run)).toEqual(before);
  });
});

describe('the pins of the optional media', () => {
  const asked = async (seed: Parameters<typeof fakeHost>[0]) => {
    const made = fakeHost(seed);
    const read = vi.spyOn(made.host, 'readText');
    const run = await startCoqui(made.host, { navigator: fakeNavigator, intents, restart: () => undefined });
    runs.push(run);
    return { run, paths: read.mock.calls.map(([path]) => path) };
  };

  it('are not asked for by a build without the starter pack: it has none to ask', async () => {
    const { paths, run } = await asked({ optionalMedia: true });
    expect(paths).not.toContain(PINS_PATH);
    expect(run.extras.media.packs).toEqual([]);
  });

  it('are read from a starter build, which offers the packs they pin', async () => {
    const { pin } = makeArchive('town_extended', [{ path: 'models/a.glb', bytes: bytesOf('a') }]);
    const { paths, run } = await asked({
      build: { starterPack: true },
      optionalMedia: true,
      files: new Map([[PINS_PATH, pinsText([pin])]]),
    });
    expect(paths).toContain(PINS_PATH);
    expect(run.extras.media.packs.map((pack) => pack.id)).toContain('town_extended');
  });

  it('give no optional pack to a starter build whose pins file is missing', async () => {
    const { paths, run } = await asked({ build: { starterPack: true }, optionalMedia: true, files: new Map() });
    expect(paths).toContain(PINS_PATH);
    expect(run.extras.media.packs.every((pack) => pack.id !== 'town_extended')).toBe(true);
  });
});

describe('the dictionary export', () => {
  const served = (bytes: Uint8Array): ((url: string) => Promise<Response>) => {
    return () => Promise.resolve(new Response(bytes.slice(), { status: 200, headers: { 'content-type': 'text/plain' } }));
  };
  const BOM = [0xef, 0xbb, 0xbf];

  it('gives the repository files byte for byte', async () => {
    const read: ReadText = async (path) => {
      const bytes = new Uint8Array(readFileSync(resolve(repoRoot, path)));
      return fetchingReadExactText('http://localhost/', served(bytes))(path);
    };
    const source = createDictionaryExport(read);
    for (const [path, text] of [
      [SPANISH_DICTIONARY_PATH, await source.readTsv()],
      [SPANISH_DICTIONARY_NOTICE_PATH, await source.readNotice()],
    ] as const) {
      expect(Buffer.from(text, 'utf8').equals(readFileSync(resolve(repoRoot, path)))).toBe(true);
    }
  });

  it('keeps a leading byte-order mark, the line endings and the last newline', async () => {
    const body = new TextEncoder().encode('é\tx\r\nb\ty\r\n\r\n');
    const bytes = new Uint8Array([...BOM, ...body]);
    const exact = await fetchingReadExactText('http://localhost/', served(bytes))('a.tsv');
    expect(exact).toBe('﻿é\tx\r\nb\ty\r\n\r\n');
    // The ordinary reader drops the mark: why the export has a reader of its own.
    const plain = await fetchingReadText('http://localhost/', served(bytes))('a.tsv');
    expect(plain.startsWith('﻿')).toBe(false);
  });

  it('refuses a missing file and the page a server sends in its place', async () => {
    const missing = fetchingReadExactText('http://localhost/', () =>
      Promise.resolve(new Response('', { status: 404 })),
    );
    await expect(missing('a.tsv')).rejects.toThrow('a.tsv');
    const page = fetchingReadExactText('http://localhost/', () =>
      Promise.resolve(new Response('<!doctype html><html></html>', { headers: { 'content-type': 'text/html' } })),
    );
    await expect(page('a.tsv')).rejects.toThrow(/not found/u);
  });

  it('refuses bytes that are not UTF-8, rather than changing them', async () => {
    const read = fetchingReadExactText('http://localhost/', served(new Uint8Array([0xff, 0xfe, 0x41])));
    await expect(read('a.tsv')).rejects.toThrow();
  });
});

describe('where the dictionary is saved', () => {
  it('is the phone’s own saver, and never the backup saver', async () => {
    const phone = await started();
    expect(phone.native.dictionarySaver).toHaveBeenCalledTimes(1);
    expect(phone.run.extras.dictionaryFileSaver).not.toBeNull();
    expect(phone.run.extras.dictionaryFileSaver).not.toBe(phone.run.extras.backupFileSaver);
    expect(phone.run.extras.dictionaryFileSaver).not.toBe(phone.run.services.backupFileSaver);
  });

  it('is nothing in a browser: the export is not offered, and does not fall back to the backup saver', async () => {
    const browser = await started({ browser: fakeBrowser() });
    expect(browser.run.extras.dictionaryFileSaver).toBeNull();
    expect(browser.run.extras.backupFileSaver).toBeDefined();
  });
});

describe('the notices of the pipeline', () => {
  const files = new Map([
    ['notices/README.md', 'See [the models](models.txt) and [the software](software.md).\n[again](models.txt)'],
    ['notices/software.md', 'Software. [MIT](MIT.txt)'],
    ['notices/native-software.md', 'Native software.'],
    ['notices/models.txt', 'The models licence.'],
    ['notices/MIT.txt', 'MIT text.'],
  ]);
  const read: ReadText = (path) => {
    const text = files.get(path);
    return text === undefined ? Promise.reject(new Error(`${path}: 404`)) : Promise.resolve(text);
  };

  it('are three entries, each with the licence texts it links to once', async () => {
    const entries = await readPipelineNotices(read);
    expect(entries.map((entry) => entry.id)).toEqual([
      'asset-notices',
      'software-notices',
      'native-software-notices',
    ]);
    expect(entries[0]?.noticeFiles.map((file) => file.fileName)).toEqual(['README.md', 'models.txt']);
    expect(entries[1]?.noticeFiles.map((file) => file.fileName)).toEqual(['software.md', 'MIT.txt']);
    expect(entries[2]?.noticeFiles.map((file) => file.fileName)).toEqual(['native-software.md']);
  });

  it('leave out a file that cannot be read, with a warning, and keep the rest', async () => {
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    files.delete('notices/software.md');
    files.delete('notices/models.txt');
    const entries = await readPipelineNotices(read);
    expect(entries.map((entry) => entry.id)).toEqual(['asset-notices', 'native-software-notices']);
    expect(entries[0]?.noticeFiles.map((file) => file.fileName)).toEqual(['README.md']);
    expect(warn).toHaveBeenCalled();
  });

  it('are read at run time only when the build holds them', async () => {
    const bare = await started();
    expect(bare.run.extras.licenseNotices.map((entry) => entry.id)).not.toContain('asset-notices');
    const held = await started({
      build: { pipelineNotices: true },
      files: new Map([['notices/README.md', 'The assets.']]),
    });
    expect(held.run.extras.licenseNotices.map((entry) => entry.id)).toContain('asset-notices');
    // The pipeline's notices come besides the ones the app carries, not instead of them.
    expect(held.run.extras.licenseNotices.length).toBeGreaterThan(1);
  });
});

describe('the voice test', () => {
  it('reads the repository’s own file', async () => {
    const content = parseVoiceTest(await readRepo(VOICE_TEST_PATH));
    expect(content.lines.length).toBeGreaterThan(0);
    expect(content.labels.listening).not.toBe('');
  });

  it('refuses a file that is not in its shape', () => {
    expect(() => parseVoiceTest('{}')).toThrow(TypeError);
    expect(() => parseVoiceTest('{"lines":[{"t":1,"g":[]}],"labels":{}}')).toThrow(TypeError);
  });

  it('is in the run, so that its address opens', async () => {
    const { run } = await started();
    expect(run.extras.voiceTest).not.toBeNull();
  });
});

describe('the video players of the phone', () => {
  it('are released once, when the app starts', async () => {
    const { host, native } = fakeHost();
    await releaseNativePlayers(host);
    expect(native.destroyAll).toHaveBeenCalledTimes(1);
  });

  it('are not touched in a browser, and a failure to release is only a warning', async () => {
    const browser = fakeHost({ browser: fakeBrowser() });
    await expect(releaseNativePlayers(browser.host)).resolves.toBeUndefined();
    expect(browser.native.destroyAll).not.toHaveBeenCalled();
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    const phone = fakeHost();
    phone.native.destroyAll.mockRejectedValueOnce(new Error('gone'));
    await expect(releaseNativePlayers(phone.host)).resolves.toBeUndefined();
    expect(warn).toHaveBeenCalled();
  });
});
