// @vitest-environment node
import { afterEach, describe, expect, it, vi } from 'vitest';

import { MediaArchiveError, readTar, unpackPinned } from '../src/media/archive.ts';
import { createMediaManager, type MediaManager } from '../src/media/manager.ts';
import { isSafeMediaPath, parsePins, type MediaPackId, type MediaPin } from '../src/media/pins.ts';
import { MemoryMediaStore } from './fake-media.ts';
import { bytesOf, makeArchive, makeTar, pinsText, sha256Of } from './media-archive.ts';

const models = [
  { path: 'models/cat.glb', bytes: bytesOf('cat model') },
  { path: 'models/dog.glb', bytes: bytesOf('dog model') },
];

describe('the pins file', () => {
  const { pin } = makeArchive('town_extended', models);

  it('reads the pin of each of the two packs', () => {
    const voices = makeArchive('town_audio', [{ path: 'clips/a.mp3', bytes: bytesOf('a') }]).pin;
    const pins = parsePins(pinsText([pin, voices]));
    expect([...pins.keys()]).toEqual(['town_extended', 'town_audio']);
    expect(pins.get('town_extended')).toEqual(pin);
  });

  it('leaves out any other pack, a wrong row and a pack named twice', () => {
    const text = JSON.parse(pinsText([pin])) as { packs: Record<string, unknown>[] };
    const [row] = text.packs;
    const body = (packs: unknown[]) => JSON.stringify({ schemaVersion: 1, packs });
    expect(parsePins(body([{ ...row, id: 'town_other' }])).size).toBe(0);
    expect(parsePins(body([{ ...row, filename: 'elsewhere/town_extended.tar.gz' }])).size).toBe(0);
    expect(parsePins(body([{ ...row, sha256: 'abc' }])).size).toBe(0);
    expect(parsePins(body([{ ...row, files: [{ path: '../x', bytes: 1, sha256: pin.sha256 }] }])).size).toBe(0);
    expect(parsePins(body([row, { ...row, compressedBytes: 1 }])).get('town_extended')).toEqual(pin);
  });

  it('gives no pin for text that is not the file', () => {
    expect(parsePins('not json').size).toBe(0);
    expect(parsePins('[]').size).toBe(0);
    expect(parsePins(JSON.stringify({ schemaVersion: 2, packs: [] })).size).toBe(0);
  });

  it('takes plain paths only', () => {
    expect(isSafeMediaPath('models/cat.glb')).toBe(true);
    for (const bad of ['', '/abs', '../x', 'a/../x', 'a//b', 'a/./b', 'a\\b', 'a b']) {
      expect(isSafeMediaPath(bad)).toBe(false);
    }
  });
});

describe('an archive', () => {
  it('unpacks to exactly the pinned files', async () => {
    const { archive, pin } = makeArchive('town_extended', models);
    const files = await unpackPinned(archive, pin);
    expect(files.map((file) => file.path)).toEqual(['models/cat.glb', 'models/dog.glb']);
    expect(new TextDecoder().decode(files[0]?.bytes)).toBe('cat model');
  });

  it('is refused when its size is not the pinned one, before it is unpacked', async () => {
    const { archive, pin } = makeArchive('town_extended', models);
    await expect(unpackPinned(archive, { ...pin, compressedBytes: pin.compressedBytes + 1 })).rejects.toThrow(
      /size/u,
    );
  });

  it('is refused when its hash is not the pinned one', async () => {
    const { archive, pin } = makeArchive('town_extended', models);
    const other = archive.slice();
    other[other.length - 5] = (other[other.length - 5] ?? 0) ^ 1;
    await expect(unpackPinned(other, pin)).rejects.toBeInstanceOf(MediaArchiveError);
  });

  it('is refused when it holds a file that is not pinned', async () => {
    const extra = [...models, { path: 'models/extra.glb', bytes: bytesOf('extra') }];
    const { archive, pin } = makeArchive('town_extended', extra, makeArchive('town_extended', models).pin.files);
    // Either what it holds is more than the pins have room for, or it is not the pinned set.
    await expect(unpackPinned(archive, pin)).rejects.toThrow(/more than|pinned files/u);
  });

  it('is refused when a pinned file is missing from it', async () => {
    const { archive, pin } = makeArchive(
      'town_extended',
      models.slice(0, 1),
      makeArchive('town_extended', models).pin.files,
    );
    await expect(unpackPinned(archive, pin)).rejects.toThrow(/pinned files/u);
  });

  it('is refused when a file has the pinned name but not the pinned bytes', async () => {
    const pinned = makeArchive('town_extended', models).pin.files;
    const swapped = [models[0], { path: 'models/dog.glb', bytes: bytesOf('dog modeL') }].filter(
      (entry) => entry !== undefined,
    );
    const { archive, pin } = makeArchive('town_extended', swapped, pinned);
    await expect(unpackPinned(archive, pin)).rejects.toThrow(/not the one that was pinned/u);
  });

  it('is refused when a file is pinned at another size', async () => {
    const pinned = makeArchive('town_extended', models).pin.files.map((file) => ({ ...file, bytes: file.bytes + 1 }));
    const { archive, pin } = makeArchive('town_extended', models, pinned);
    await expect(unpackPinned(archive, pin)).rejects.toThrow(/pinned files/u);
  });

  it('is refused when it unpacks to more than its pin allows', async () => {
    const big = [{ path: 'models/cat.glb', bytes: new Uint8Array(200_000) }];
    const { archive, pin } = makeArchive('town_extended', big, [
      { path: 'models/cat.glb', bytes: 10, sha256: sha256Of(bytesOf('x')) },
    ]);
    await expect(unpackPinned(archive, pin)).rejects.toThrow(/more than/u);
  });

  it('is refused for a path that leaves its folder, a link and a path twice', () => {
    expect(() => readTar(makeTar([{ path: '../escape.glb', bytes: bytesOf('x') }]))).toThrow(/unsafe/u);
    expect(() => readTar(makeTar([{ path: '/abs.glb', bytes: bytesOf('x') }]))).toThrow(/unsafe/u);
    expect(() => readTar(makeTar([{ path: 'link.glb', bytes: new Uint8Array(0), type: '2' }]))).toThrow(
      /plain files/u,
    );
    expect(() =>
      readTar(
        makeTar([
          { path: 'a.glb', bytes: bytesOf('1') },
          { path: 'a.glb', bytes: bytesOf('2') },
        ]),
      ),
    ).toThrow(/twice/u);
  });

  it('is refused when it is cut short', () => {
    const tar = makeTar(models);
    expect(() => readTar(tar.subarray(0, 700))).toThrow(/too soon/u);
  });
});

describe('the optional packs manager', () => {
  const base = 'https://app.test/';
  const extended = makeArchive('town_extended', models);
  const voices = makeArchive('town_audio', [{ path: 'clips/a.mp3', bytes: bytesOf('a clip') }]);

  const made = (
    over: {
      pins?: readonly MediaPin[];
      store?: MemoryMediaStore;
      offer?: boolean;
      downloads?: Map<string, Uint8Array>;
      canUnpack?: boolean;
    } = {},
  ) => {
    const store = over.store ?? new MemoryMediaStore();
    const downloads = over.downloads ?? new Map<string, Uint8Array>();
    const requested: string[] = [];
    const scheduled: { action: () => void; ms: number }[] = [];
    const revoked: string[] = [];
    let counter = 0;
    const manager = createMediaManager({
      pins: new Map((over.pins ?? [extended.pin, voices.pin]).map((pin) => [pin.id, pin])),
      store,
      offer: over.offer ?? true,
      starterBundled: false,
      base,
      canUnpack: over.canUnpack ?? true,
      fetchBytes: (url) => {
        requested.push(url);
        const bytes = downloads.get(url);
        return bytes === undefined ? Promise.reject(new Error('no such file')) : Promise.resolve(bytes);
      },
      createObjectUrl: (_bytes, path) => {
        counter += 1;
        return `blob:${path}#${String(counter)}`;
      },
      revokeObjectUrl: (url) => revoked.push(url),
      schedule: (action, ms) => scheduled.push({ action, ms }),
    });
    return { manager, store, downloads, requested, scheduled, revoked };
  };
  const serve = (downloads: Map<string, Uint8Array>) => {
    downloads.set(`${base}packs/town_extended.tar.gz`, extended.archive);
    downloads.set(`${base}packs/town_audio.tar.gz`, voices.archive);
  };
  const statusOf = (manager: MediaManager, id: MediaPackId) =>
    manager.packs.find((pack) => pack.id === id)?.status;

  it('offers a download of each pinned pack from the app’s own origin, and nothing else', async () => {
    const { manager, downloads, requested } = made();
    serve(downloads);
    expect(manager.packs.map((pack) => [pack.id, pack.status])).toEqual([
      ['town_extended', 'available'],
      ['town_audio', 'available'],
    ]);
    await manager.install?.('town_extended');
    expect(requested).toEqual([`${base}packs/town_extended.tar.gz`]);
    await expect(manager.install?.('somewhere_else')).rejects.toThrow(/not part of this build/u);
  });

  it('offers none when the build does not, or when this browser cannot unpack', () => {
    for (const over of [{ offer: false }, { canUnpack: false }]) {
      const { manager } = made(over);
      expect(manager.packs).toEqual([]);
      expect('install' in manager).toBe(false);
    }
  });

  it('installs a good archive, and serves its files from addresses of its own', async () => {
    const { manager, downloads, store } = made();
    serve(downloads);
    const seen: string[] = [];
    manager.changes?.subscribe(() => seen.push(statusOf(manager, 'town_extended') ?? 'none'));
    await manager.install?.('town_extended');
    expect(statusOf(manager, 'town_extended')).toBe('installed');
    expect(seen).toContain('downloading');
    expect(seen).toContain('verifying');
    expect(store.packs.get('town_extended')?.files.map((file) => file.path)).toEqual([
      'models/cat.glb',
      'models/dog.glb',
    ]);
    const url = manager.urlFor('models/cat.glb');
    expect(url).toMatch(/^blob:/u);
    expect(manager.urlFor('models/cat.glb')).toBe(url);
    expect(manager.urlFor('models/none.glb')).toBeNull();
  });

  it('keeps the previous install when a download fails, a hash is wrong or the store refuses', async () => {
    const { manager, downloads, store } = made();
    serve(downloads);
    await manager.install?.('town_extended');
    const first = manager.urlFor('models/cat.glb');

    downloads.delete(`${base}packs/town_extended.tar.gz`);
    await expect(manager.install?.('town_extended')).rejects.toThrow();
    expect(manager.urlFor('models/cat.glb')).toBe(first);
    expect(statusOf(manager, 'town_extended')).toBe('installed');

    const wrong = extended.archive.slice();
    wrong[wrong.length - 6] = (wrong[wrong.length - 6] ?? 0) ^ 1;
    downloads.set(`${base}packs/town_extended.tar.gz`, wrong);
    await expect(manager.install?.('town_extended')).rejects.toBeInstanceOf(MediaArchiveError);
    expect(manager.urlFor('models/cat.glb')).toBe(first);

    downloads.set(`${base}packs/town_extended.tar.gz`, extended.archive);
    store.failWrites = true;
    await expect(manager.install?.('town_extended')).rejects.toThrow(/full/u);
    expect(manager.urlFor('models/cat.glb')).toBe(first);
    expect(store.packs.get('town_extended')?.files).toHaveLength(2);
  });

  it('shows a failed first install as an error that can be tried again', async () => {
    const { manager, downloads } = made();
    await expect(manager.install?.('town_audio')).rejects.toThrow();
    const row = manager.packs.find((pack) => pack.id === 'town_audio');
    expect(row?.status).toBe('error');
    serve(downloads);
    await manager.install?.('town_audio');
    expect(statusOf(manager, 'town_audio')).toBe('installed');
  });

  it('opens what is stored, and no longer uses a stored pack that does not match the pins', async () => {
    const first = made();
    serve(first.downloads);
    await first.manager.install?.('town_extended');
    const stored = first.store.packs.get('town_extended');
    if (stored === undefined) throw new Error('nothing stored');

    const again = made({ store: first.store });
    await again.manager.open();
    expect(again.manager.urlFor('models/dog.glb')).not.toBeNull();

    // The build now pins other bytes: the stored pack is another one's, and is not served.
    const changed = makeArchive('town_extended', [{ path: 'models/cat.glb', bytes: bytesOf('a new cat') }]);
    const later = made({ store: first.store, pins: [changed.pin] });
    await later.manager.open();
    expect(later.manager.urlFor('models/cat.glb')).toBeNull();
    expect(statusOf(later.manager, 'town_extended')).toBe('available');
  });

  it('verifies a stored pack against its pins, byte by byte', async () => {
    const { manager, downloads, store } = made();
    serve(downloads);
    expect(await manager.verify?.('town_extended')).toBe(false);
    await manager.install?.('town_extended');
    expect(await manager.verify?.('town_extended')).toBe(true);
    const stored = store.packs.get('town_extended');
    if (stored === undefined) throw new Error('nothing stored');
    const [cat, ...rest] = stored.files;
    if (cat === undefined) throw new Error('no file');
    store.packs.set('town_extended', { ...stored, files: [{ ...cat, bytes: bytesOf('cat modeL') }, ...rest] });
    expect(await manager.verify?.('town_extended')).toBe(false);
  });

  describe('a stored pack whose bytes are not the pinned ones', () => {
    afterEach(() => {
      vi.unstubAllGlobals();
    });

    /** Both packs installed, then the cat model's bytes changed to others of the same length. */
    const tampered = async () => {
      const first = made();
      serve(first.downloads);
      await first.manager.install?.('town_extended');
      await first.manager.install?.('town_audio');
      const stored = first.store.packs.get('town_extended');
      const [cat, ...rest] = stored?.files ?? [];
      if (stored === undefined || cat === undefined) throw new Error('nothing stored');
      // The same length, and the stored digests are still the pinned ones.
      first.store.packs.set('town_extended', { ...stored, files: [{ ...cat, bytes: bytesOf('cat modeL') }, ...rest] });
      return first;
    };

    it('is not served when reopened; the other pack still is, and the stored one is kept', async () => {
      const first = await tampered();
      const again = made({ store: first.store });
      await again.manager.open();
      expect(again.manager.urlFor('models/cat.glb')).toBeNull();
      expect(again.manager.urlFor('models/dog.glb')).toBeNull();
      expect(again.manager.urlFor('clips/a.mp3')).not.toBeNull();
      expect(statusOf(again.manager, 'town_extended')).toBe('available');
      expect(statusOf(again.manager, 'town_audio')).toBe('installed');
      expect(first.store.packs.has('town_extended')).toBe(true);
    });

    it('is not installed again by a download that is offered', async () => {
      const first = await tampered();
      const again = made({ store: first.store });
      serve(again.downloads);
      await again.manager.open();
      await again.manager.install?.('town_extended');
      expect(statusOf(again.manager, 'town_extended')).toBe('installed');
      expect(again.manager.urlFor('models/cat.glb')).not.toBeNull();
    });

    it('does not stop the other pack, or the start, when one pack cannot be read', async () => {
      const first = made();
      serve(first.downloads);
      await first.manager.install?.('town_extended');
      await first.manager.install?.('town_audio');
      const read = first.store.read.bind(first.store);
      first.store.read = (id) => (id === 'town_extended' ? Promise.reject(new Error('unreadable')) : read(id));
      const again = made({ store: first.store });
      await again.manager.open();
      expect(again.manager.urlFor('models/cat.glb')).toBeNull();
      expect(again.manager.urlFor('clips/a.mp3')).not.toBeNull();
    });

    it('is not trusted when this browser has no digest function', async () => {
      const first = made();
      serve(first.downloads);
      await first.manager.install?.('town_extended');
      vi.stubGlobal('crypto', {});
      const again = made({ store: first.store });
      await expect(again.manager.open()).resolves.toBeUndefined();
      expect(again.manager.urlFor('models/cat.glb')).toBeNull();
      expect(statusOf(again.manager, 'town_extended')).toBe('available');
      expect(first.store.packs.has('town_extended')).toBe(true);
    });

    it('is not trusted when the check throws', async () => {
      const first = made();
      serve(first.downloads);
      await first.manager.install?.('town_extended');
      vi.stubGlobal('crypto', { subtle: { digest: () => Promise.reject(new Error('no digest')) } });
      const again = made({ store: first.store });
      await again.manager.open();
      expect(again.manager.urlFor('models/cat.glb')).toBeNull();
    });

    it('installs nothing when the run ends during the check', async () => {
      const first = made();
      serve(first.downloads);
      await first.manager.install?.('town_extended');
      const real = globalThis.crypto.subtle.digest.bind(globalThis.crypto.subtle);
      let letGo = (): void => undefined;
      const held = new Promise<void>((done) => {
        letGo = done;
      });
      vi.stubGlobal('crypto', {
        subtle: { digest: async (algorithm: AlgorithmIdentifier, data: BufferSource) => (await held, real(algorithm, data)) },
      });
      const again = made({ store: first.store });
      const opening = again.manager.open();
      await new Promise((done) => setTimeout(done, 0));
      again.manager.dispose();
      letGo();
      await opening;
      expect(statusOf(again.manager, 'town_extended')).not.toBe('installed');
      expect(again.manager.urlFor('models/cat.glb')).toBeNull();
    });

    it('stops being served when a check of an installed pack fails', async () => {
      const { manager, downloads, store, scheduled } = made();
      serve(downloads);
      await manager.install?.('town_extended');
      const address = manager.urlFor('models/cat.glb');
      expect(address).not.toBeNull();
      const stored = store.packs.get('town_extended');
      const [cat, ...rest] = stored?.files ?? [];
      if (stored === undefined || cat === undefined) throw new Error('nothing stored');
      store.packs.set('town_extended', { ...stored, files: [{ ...cat, bytes: bytesOf('cat modeL') }, ...rest] });
      expect(await manager.verify?.('town_extended')).toBe(false);
      expect(manager.urlFor('models/cat.glb')).toBeNull();
      expect(statusOf(manager, 'town_extended')).toBe('available');
      // Its old address is revoked after the grace period, and the stored pack is not deleted.
      expect(scheduled.map((one) => one.ms)).toEqual([60_000]);
      expect(store.packs.has('town_extended')).toBe(true);
    });
  });

  it('revokes the addresses of a pack once it is replaced or removed, and all of them at the end', async () => {
    const { manager, downloads, scheduled, revoked } = made();
    serve(downloads);
    await manager.install?.('town_extended');
    const old = manager.urlFor('models/cat.glb');
    await manager.install?.('town_extended');
    // The old address is no longer handed out, and is revoked only after a grace period.
    expect(manager.urlFor('models/cat.glb')).not.toBe(old);
    expect(revoked).toEqual([]);
    expect(scheduled.map((one) => one.ms)).toEqual([60_000]);
    scheduled[0]?.action();
    expect(revoked).toEqual([old]);

    await manager.install?.('town_audio');
    const clip = manager.urlFor('clips/a.mp3');
    await manager.remove?.('town_audio');
    expect(manager.urlFor('clips/a.mp3')).toBeNull();
    scheduled[1]?.action();
    expect(revoked).toContain(clip);

    const live = manager.urlFor('models/dog.glb');
    manager.dispose();
    expect(revoked).toContain(live);
    expect(manager.urlFor('models/dog.glb')).toBeNull();
  });

  it('stores nothing from a download that ends after the run did', async () => {
    const { manager, downloads, store } = made();
    serve(downloads);
    const installing = manager.install?.('town_extended');
    manager.dispose();
    await installing;
    expect(store.packs.size).toBe(0);
  });

  it('counts the starter pack as installed when the build holds it', async () => {
    const manager = createMediaManager({
      pins: new Map(),
      store: new MemoryMediaStore(),
      offer: false,
      starterBundled: true,
      base,
      canUnpack: true,
      fetchBytes: () => Promise.reject(new Error('none')),
    });
    expect(manager.packs.map((pack) => pack.status)).toEqual(['bundled']);
    expect(await manager.verify?.(manager.packs[0]?.id ?? '')).toBe(true);
  });
});

describe('a stored pack of an unknown shape', () => {
  const extended = makeArchive('town_extended', models);
  const voices = makeArchive('town_audio', [{ path: 'clips/a.mp3', bytes: bytesOf('a clip') }]);
  const base = 'https://app.test/';

  const withStored = (broken: unknown) => {
    const store = new MemoryMediaStore();
    store.packs.set('town_audio', {
      id: 'town_audio',
      archiveBytes: voices.pin.compressedBytes,
      archiveSha256: voices.pin.sha256,
      files: voices.pin.files.map((file) => ({ path: file.path, bytes: bytesOf('a clip'), sha256: file.sha256 })),
    });
    // What is read from storage is unknown: it is put where the first pack is.
    store.packs.set('town_extended', broken as never);
    const manager = createMediaManager({
      pins: new Map([extended.pin, voices.pin].map((pin) => [pin.id, pin])),
      store,
      offer: true,
      starterBundled: false,
      base,
      canUnpack: true,
      fetchBytes: () => Promise.reject(new Error('none')),
      createObjectUrl: (_bytes, path) => `blob:${path}`,
    });
    return manager;
  };
  const good = { archiveBytes: extended.pin.compressedBytes, archiveSha256: extended.pin.sha256 };

  it.each([
    ['files: null', { id: 'town_extended', ...good, files: null }],
    ['a file without bytes', { id: 'town_extended', ...good, files: extended.pin.files.map((file) => ({ path: file.path, sha256: file.sha256 })) }],
    ['a file without a digest', { id: 'town_extended', ...good, files: extended.pin.files.map((file) => ({ path: file.path, bytes: bytesOf('x') })) }],
    ['a file that is not an object', { id: 'town_extended', ...good, files: [null, 5] }],
    ['a record that is not an object', 'not a pack'],
    ['null', null],
  ])('does not stop the next pack when it holds %s', async (_name, broken) => {
    const manager = withStored(broken);
    await expect(manager.open()).resolves.toBeUndefined();
    expect(manager.urlFor('models/cat.glb')).toBeNull();
    expect(manager.urlFor('clips/a.mp3')).not.toBeNull();
    expect(manager.packs.find((pack) => pack.id === 'town_extended')?.status).toBe('available');
  });

  it('is not verified, and the next pack still is', async () => {
    const manager = withStored({ id: 'town_extended', ...good, files: null });
    expect(await manager.verify?.('town_extended')).toBe(false);
    expect(await manager.verify?.('town_audio')).toBe(true);
  });
});
