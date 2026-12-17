// The optional media archives, as the build pins them in `packs/optional-media.json` (written by the
// asset pipeline's `packs` command): the archive's size and SHA-256, and every file in it.

/** The only two packs the app takes. */
export const MEDIA_PACK_IDS = ['town_extended', 'town_audio'] as const;
export type MediaPackId = (typeof MEDIA_PACK_IDS)[number];

export const PINS_PATH = 'packs/optional-media.json';

export interface PinnedFile {
  readonly path: string;
  readonly bytes: number;
  readonly sha256: string;
}

export interface MediaPin {
  readonly id: MediaPackId;
  /** Where the archive is, under the app's own folder: `packs/<filename>`. */
  readonly filename: string;
  readonly compressedBytes: number;
  readonly sha256: string;
  readonly files: readonly PinnedFile[];
}

const SHA256 = /^[a-f0-9]{64}$/u;

export const isMediaPackId = (id: string): id is MediaPackId =>
  (MEDIA_PACK_IDS as readonly string[]).includes(id);

function record(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

/** A path inside an archive: plain names under folders, never leaving them. */
export function isSafeMediaPath(path: string): boolean {
  return (
    path !== '' &&
    path.split('/').every((part) => /^[\w.-]+$/u.test(part) && part !== '.' && part !== '..')
  );
}

function pinOf(id: MediaPackId, value: unknown): MediaPin | null {
  const row = record(value);
  if (row === null) return null;
  const { filename, compressedBytes, sha256, files } = row;
  if (
    filename !== `${id}.tar.gz` ||
    typeof compressedBytes !== 'number' ||
    !Number.isSafeInteger(compressedBytes) ||
    compressedBytes < 1 ||
    typeof sha256 !== 'string' ||
    !SHA256.test(sha256) ||
    !Array.isArray(files) ||
    files.length === 0
  ) {
    return null;
  }
  const pinned: PinnedFile[] = [];
  const seen = new Set<string>();
  for (const entry of files as readonly unknown[]) {
    const file = record(entry);
    const path = file?.['path'];
    const bytes = file?.['bytes'];
    const digest = file?.['sha256'];
    if (
      typeof path !== 'string' ||
      !isSafeMediaPath(path) ||
      seen.has(path) ||
      typeof bytes !== 'number' ||
      !Number.isSafeInteger(bytes) ||
      bytes < 0 ||
      typeof digest !== 'string' ||
      !SHA256.test(digest)
    ) {
      return null;
    }
    seen.add(path);
    pinned.push({ path, bytes, sha256: digest });
  }
  return { id, filename, compressedBytes, sha256, files: pinned };
}

/**
 * The pins of the file's text, by pack id. A pack whose row is wrong is left out, and so is any
 * other id: nothing else is ever installed. Text that is not the file gives no pin at all.
 */
export function parsePins(text: string): ReadonlyMap<MediaPackId, MediaPin> {
  const pins = new Map<MediaPackId, MediaPin>();
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return pins;
  }
  const root = record(parsed);
  if (root === null || root['schemaVersion'] !== 1 || !Array.isArray(root['packs'])) return pins;
  for (const value of root['packs'] as readonly unknown[]) {
    const id = record(value)?.['id'];
    if (typeof id !== 'string' || !isMediaPackId(id) || pins.has(id)) continue;
    const pin = pinOf(id, value);
    if (pin !== null) pins.set(id, pin);
  }
  return pins;
}
