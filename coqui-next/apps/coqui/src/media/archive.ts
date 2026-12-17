// An optional media archive: `ustar` inside gzip. It is checked against its pin before anything is
// unpacked, and what is unpacked must be exactly what the pin lists.
import { isSafeMediaPath, type MediaPin, type PinnedFile } from './pins.ts';

export class MediaArchiveError extends Error {
  override readonly name = 'MediaArchiveError';
}

const BLOCK = 512;

export interface ArchiveFile {
  readonly path: string;
  readonly bytes: Uint8Array;
  readonly sha256: string;
}

export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const copy = new Uint8Array(bytes);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', copy));
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

/** Whether this browser or WebView has what installing needs. */
export function canUnpackArchives(): boolean {
  return (
    typeof DecompressionStream === 'function' &&
    typeof crypto !== 'undefined' &&
    typeof (crypto as Partial<Crypto>).subtle?.digest === 'function'
  );
}

/** The gunzipped bytes, refusing to grow past `limit`. */
async function gunzip(archive: Uint8Array, limit: number): Promise<Uint8Array> {
  const stream = new Blob([new Uint8Array(archive)])
    .stream()
    .pipeThrough(new DecompressionStream('gzip'));
  const reader = stream.getReader();
  const parts: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > limit) {
      await reader.cancel();
      throw new MediaArchiveError('The archive unpacks to more than its pin allows.');
    }
    parts.push(value);
  }
  const bytes = new Uint8Array(total);
  let at = 0;
  for (const part of parts) {
    bytes.set(part, at);
    at += part.byteLength;
  }
  return bytes;
}

function field(header: Uint8Array, offset: number, length: number): string {
  const end = header.indexOf(0, offset);
  const stop = end === -1 || end > offset + length ? offset + length : end;
  return new TextDecoder('utf-8', { fatal: true }).decode(header.subarray(offset, stop));
}

function octal(header: Uint8Array, offset: number, length: number): number {
  const text = field(header, offset, length).trim();
  if (!/^[0-7]+$/u.test(text)) throw new MediaArchiveError('The archive has a bad header.');
  return parseInt(text, 8);
}

function checksumOk(header: Uint8Array): boolean {
  let sum = 0;
  for (let i = 0; i < BLOCK; i += 1) {
    sum += i >= 148 && i < 156 ? 0x20 : (header[i] ?? 0);
  }
  return sum === octal(header, 148, 8);
}

/** The files of a tar, refusing everything but plain files at safe paths. */
export function readTar(tar: Uint8Array): ArchiveFile[] {
  const files: { path: string; bytes: Uint8Array }[] = [];
  const seen = new Set<string>();
  let at = 0;
  for (;;) {
    if (at + BLOCK > tar.byteLength) throw new MediaArchiveError('The archive ends too soon.');
    const header = tar.subarray(at, at + BLOCK);
    if (header.every((byte) => byte === 0)) break;
    if (!checksumOk(header)) throw new MediaArchiveError('The archive has a bad header.');
    const type = String.fromCharCode(header[156] ?? 0);
    if (type !== '0' && type !== '\0') {
      throw new MediaArchiveError('The archive holds more than plain files.');
    }
    const prefix = field(header, 345, 155);
    const name = field(header, 0, 100);
    const path = prefix === '' ? name : `${prefix}/${name}`;
    if (!isSafeMediaPath(path)) throw new MediaArchiveError('The archive has an unsafe path.');
    if (seen.has(path)) throw new MediaArchiveError('The archive has a path twice.');
    seen.add(path);
    const size = octal(header, 124, 12);
    const start = at + BLOCK;
    if (start + size > tar.byteLength) throw new MediaArchiveError('The archive ends too soon.');
    files.push({ path, bytes: tar.subarray(start, start + size) });
    at = start + Math.ceil(size / BLOCK) * BLOCK;
  }
  return files.map(({ path, bytes }) => ({ path, bytes: new Uint8Array(bytes), sha256: '' }));
}

const room = (files: readonly PinnedFile[]): number =>
  files.reduce((sum, file) => sum + Math.ceil(file.bytes / BLOCK) * BLOCK + BLOCK, 0) + 2 * BLOCK;

/**
 * Checks `archive` against `pin` (its size and SHA-256) before unpacking it, then returns the files:
 * exactly the pinned paths, each with its pinned size and SHA-256.
 */
export async function unpackPinned(archive: Uint8Array, pin: MediaPin): Promise<ArchiveFile[]> {
  if (archive.byteLength !== pin.compressedBytes) {
    throw new MediaArchiveError('The archive is not the size that was pinned.');
  }
  if ((await sha256Hex(archive)) !== pin.sha256) {
    throw new MediaArchiveError('The archive is not the one that was pinned.');
  }
  const files = readTar(await gunzip(archive, room(pin.files)));
  if (files.length !== pin.files.length) {
    throw new MediaArchiveError('The archive does not hold the pinned files.');
  }
  const pinned = new Map(pin.files.map((file) => [file.path, file]));
  const checked: ArchiveFile[] = [];
  for (const file of files) {
    const expected = pinned.get(file.path);
    if (expected === undefined || expected.bytes !== file.bytes.byteLength) {
      throw new MediaArchiveError('The archive does not hold the pinned files.');
    }
    const sha256 = await sha256Hex(file.bytes);
    if (sha256 !== expected.sha256) {
      throw new MediaArchiveError('A file of the archive is not the one that was pinned.');
    }
    checked.push({ ...file, sha256 });
  }
  return checked;
}
