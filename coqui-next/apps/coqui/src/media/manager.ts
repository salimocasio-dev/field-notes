// The optional media packs as the Offline packs sheet sees them, and the installed files as the
// Town sees them. Only the two pinned packs exist; the bytes come from the app's own origin and are
// checked against the build's pins before anything is stored.
import type { OfflinePackInfo, OfflinePackManager } from '@coqui/feature-profile';
import { DEFAULT_STARTER_PACK } from '@coqui/feature-profile';

import { canUnpackArchives, sha256Hex, unpackPinned } from './archive.ts';
import { MEDIA_PACK_IDS, type MediaPackId, type MediaPin } from './pins.ts';
import type { MediaBlobStore, StoredMediaPack } from './store.ts';

const PACK_TEXT: Readonly<Record<MediaPackId, { name: string; description: string }>> = {
  town_extended: {
    name: 'Town models',
    description: 'Extra 3D models for the Town: people, animals and places beyond the family house.',
  },
  town_audio: {
    name: 'Town voices',
    description: 'Recorded Spanish lines for the whole Town.',
  },
};

/** How long a replaced file's address stays valid, so a clip or model still loading is not cut off. */
const REVOKE_AFTER_MS = 60_000;

export interface MediaManagerOptions {
  readonly pins: ReadonlyMap<MediaPackId, MediaPin>;
  readonly store: MediaBlobStore;
  /** The build offers downloads from the app's own origin. */
  readonly offer: boolean;
  /** The build holds the starter pack. */
  readonly starterBundled: boolean;
  /** The folder the app's files are served from, ending in a slash. */
  readonly base: string;
  fetchBytes(url: string): Promise<Uint8Array>;
  /** Whether this browser can check and unpack an archive. Defaults to what the browser has. */
  readonly canUnpack?: boolean;
  readonly createObjectUrl?: (bytes: Uint8Array, path: string) => string;
  readonly revokeObjectUrl?: (url: string) => void;
  readonly schedule?: (action: () => void, ms: number) => void;
}

/** The optional packs: the Offline packs manager, and where an installed file can be read from. */
export interface MediaManager extends OfflinePackManager {
  /** Reads what is stored. Run once before the Town opens; a stored pack that no longer matches its pin is not used. */
  open(): Promise<void>;
  /** The address of an installed file, or null when no installed pack holds it. */
  urlFor(path: string): string | null;
  /** Ends the run: revokes every address handed out and stops anything still downloading from storing. */
  dispose(): void;
}

interface Installed {
  readonly stored: StoredMediaPack;
  readonly byPath: ReadonlyMap<string, Uint8Array>;
}

function matchesPin(stored: StoredMediaPack, pin: MediaPin): boolean {
  if (stored.archiveBytes !== pin.compressedBytes || stored.archiveSha256 !== pin.sha256) return false;
  if (stored.files.length !== pin.files.length) return false;
  const held = new Map(stored.files.map((file) => [file.path, file]));
  return pin.files.every((file) => {
    const mine = held.get(file.path);
    return mine?.sha256 === file.sha256 && mine.bytes.byteLength === file.bytes;
  });
}

/** Whether `value` has the shape of a stored pack: storage hands back whatever was written there. */
function isStoredPack(value: unknown): value is StoredMediaPack {
  if (typeof value !== 'object' || value === null) return false;
  const { files } = value as { files?: unknown };
  if (!Array.isArray(files)) return false;
  return files.every((file: unknown) => {
    if (typeof file !== 'object' || file === null) return false;
    const { path, sha256, bytes } = file as { path?: unknown; sha256?: unknown; bytes?: unknown };
    return typeof path === 'string' && typeof sha256 === 'string' && bytes instanceof Uint8Array;
  });
}

/**
 * Whether what is stored is the pinned pack: the shape of the record first (it is data from
 * storage, and not trusted to have one), the stored text of each digest and each length next, then
 * the SHA-256 of the real bytes against the pin. The stored digests are only text that any write
 * could have left behind; the bytes are what is served. A record of another shape, a digest
 * function that is missing, or a check that throws, is a pack that is not trusted.
 */
async function holdsPinnedBytes(stored: unknown, pin: MediaPin): Promise<boolean> {
  try {
    if (!isStoredPack(stored) || !matchesPin(stored, pin)) return false;
    const pinned = new Map(pin.files.map((file) => [file.path, file.sha256]));
    for (const file of stored.files) {
      if ((await sha256Hex(file.bytes)) !== pinned.get(file.path)) return false;
    }
    return true;
  } catch {
    return false;
  }
}

export function createMediaManager(options: MediaManagerOptions): MediaManager {
  const canUnpack = options.canUnpack ?? canUnpackArchives();
  const createUrl =
    options.createObjectUrl ?? ((bytes, path) => URL.createObjectURL(new Blob([new Uint8Array(bytes)], { type: path.endsWith('.mp3') ? 'audio/mpeg' : 'model/gltf-binary' })));
  const revokeUrl = options.revokeObjectUrl ?? ((url) => { URL.revokeObjectURL(url); });
  const schedule = options.schedule ?? ((action, ms) => { setTimeout(action, ms); });
  const listeners = new Set<() => void>();
  const installed = new Map<MediaPackId, Installed>();
  const urls = new Map<string, string>();
  const busy = new Map<MediaPackId, 'downloading' | 'verifying'>();
  const failed = new Map<MediaPackId, string>();
  const state = { disposed: false };
  // A function, so that a check after an `await` is not read as always false.
  const isDisposed = (): boolean => state.disposed;

  const changed = (): void => {
    for (const listener of [...listeners]) listener();
  };

  /** Takes a pack's addresses out of use now and revokes them after a grace period. */
  const retire = (id: MediaPackId): void => {
    const stale: string[] = [];
    for (const [key, url] of urls) {
      if (!key.startsWith(`${id}/`)) continue;
      stale.push(url);
      urls.delete(key);
    }
    if (stale.length === 0) return;
    schedule(() => {
      for (const url of stale) revokeUrl(url);
    }, REVOKE_AFTER_MS);
  };

  const info = (id: MediaPackId, pin: MediaPin): OfflinePackInfo | null => {
    const text = PACK_TEXT[id];
    const base = {
      id,
      name: text.name,
      description: text.description,
      languageCode: 'es',
      sizeBytes: pin.compressedBytes,
      entryCount: pin.files.length,
      removable: true,
    };
    const working = busy.get(id);
    if (working !== undefined) return { ...base, status: working };
    if (installed.has(id)) return { ...base, status: 'installed' };
    const message = failed.get(id);
    if (options.offer && canUnpack) {
      return message === undefined
        ? { ...base, status: 'available' }
        : { ...base, status: 'error', errorMessage: message };
    }
    return null;
  };

  const listPacks = (): readonly OfflinePackInfo[] => {
    const packs: OfflinePackInfo[] = options.starterBundled ? [DEFAULT_STARTER_PACK] : [];
    for (const id of MEDIA_PACK_IDS) {
      const pin = options.pins.get(id);
      const row = pin === undefined ? null : info(id, pin);
      if (row !== null) packs.push(row);
    }
    return packs;
  };

  const pinOf = (packId: string): { id: MediaPackId; pin: MediaPin } => {
    const id = MEDIA_PACK_IDS.find((candidate) => candidate === packId);
    const pin = id === undefined ? undefined : options.pins.get(id);
    if (id === undefined || pin === undefined) throw new Error('That pack is not part of this build.');
    return { id, pin };
  };

  const hold = (stored: StoredMediaPack): Installed => ({
    stored,
    byPath: new Map(stored.files.map((file) => [file.path, file.bytes])),
  });

  const manager: MediaManager = {
    get packs() {
      return listPacks();
    },
    changes: {
      subscribe(listener) {
        listeners.add(listener);
        return () => {
          listeners.delete(listener);
        };
      },
    },
    async open() {
      // Each pack stands alone: one that cannot be read or does not check out leaves the other, and
      // the start, as they were. It is not served, and stays in storage.
      for (const id of MEDIA_PACK_IDS) {
        const pin = options.pins.get(id);
        if (pin === undefined) continue;
        const stored = await options.store.read(id).catch(() => null);
        if (isDisposed()) return;
        if (!isStoredPack(stored) || !(await holdsPinnedBytes(stored, pin))) continue;
        if (isDisposed()) return;
        installed.set(id, hold(stored));
      }
      changed();
    },
    urlFor(path) {
      if (isDisposed()) return null;
      for (const [id, held] of installed) {
        const bytes = held.byPath.get(path);
        if (bytes === undefined) continue;
        const key = `${id}/${path}`;
        let url = urls.get(key);
        if (url === undefined) {
          url = createUrl(bytes, path);
          urls.set(key, url);
        }
        return url;
      }
      return null;
    },
    dispose() {
      state.disposed = true;
      for (const url of urls.values()) revokeUrl(url);
      urls.clear();
      installed.clear();
      listeners.clear();
    },
  };

  if (options.offer && canUnpack) {
    manager.install = async (packId) => {
      const { id, pin } = pinOf(packId);
      if (busy.has(id)) return;
      failed.delete(id);
      busy.set(id, 'downloading');
      changed();
      try {
        const archive = await options.fetchBytes(`${options.base}packs/${pin.filename}`);
        if (isDisposed()) return;
        busy.set(id, 'verifying');
        changed();
        const files = await unpackPinned(archive, pin);
        if (isDisposed()) return;
        const stored: StoredMediaPack = {
          id,
          archiveBytes: archive.byteLength,
          archiveSha256: pin.sha256,
          files: files.map((file) => ({ path: file.path, bytes: file.bytes, sha256: file.sha256 })),
        };
        await options.store.replace(stored);
        if (isDisposed()) return;
        retire(id);
        installed.set(id, hold(stored));
      } catch (error) {
        if (!installed.has(id)) failed.set(id, 'The download did not check out. Try again.');
        throw error;
      } finally {
        busy.delete(id);
        if (!isDisposed()) changed();
      }
    };
  }

  manager.remove = async (packId) => {
    const { id } = pinOf(packId);
    await options.store.remove(id);
    if (isDisposed()) return;
    installed.delete(id);
    failed.delete(id);
    retire(id);
    changed();
  };

  manager.verify = async (packId) => {
    if (packId === DEFAULT_STARTER_PACK.id && options.starterBundled) return true;
    const { id, pin } = pinOf(packId);
    busy.set(id, 'verifying');
    changed();
    try {
      const stored = await options.store.read(id).catch(() => null);
      const ok = await holdsPinnedBytes(stored, pin);
      // A pack that fails its check is no longer served, whatever it was before.
      if (!ok && !isDisposed() && installed.delete(id)) retire(id);
      return ok;
    } finally {
      busy.delete(id);
      if (!isDisposed()) changed();
    }
  };

  return manager;
}
