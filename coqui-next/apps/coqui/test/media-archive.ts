import { createHash } from 'node:crypto';
import { gzipSync } from 'node:zlib';

import type { MediaPin, PinnedFile } from '../src/media/pins.ts';

const BLOCK = 512;

export interface TarEntry {
  readonly path: string;
  readonly bytes: Uint8Array;
  /** The type flag; a plain file by default. */
  readonly type?: string;
}

const sha = (bytes: Uint8Array): string => createHash('sha256').update(bytes).digest('hex');

function header(entry: TarEntry): Uint8Array {
  const block = new Uint8Array(BLOCK);
  const put = (text: string, at: number) => {
    block.set(new TextEncoder().encode(text), at);
  };
  put(entry.path, 0);
  put('0000644\0', 100);
  put('0000000\0', 108);
  put('0000000\0', 116);
  put(`${entry.bytes.byteLength.toString(8).padStart(11, '0')}\0`, 124);
  put('00000000000\0', 136);
  put('        ', 148);
  put(entry.type ?? '0', 156);
  put('ustar\0', 257);
  put('00', 263);
  let sum = 0;
  for (const byte of block) sum += byte;
  put(`${sum.toString(8).padStart(6, '0')}\0 `, 148);
  return block;
}

export function makeTar(entries: readonly TarEntry[]): Uint8Array {
  const parts: Uint8Array[] = [];
  for (const entry of entries) {
    parts.push(header(entry));
    const padded = new Uint8Array(Math.ceil(entry.bytes.byteLength / BLOCK) * BLOCK);
    padded.set(entry.bytes);
    parts.push(padded);
  }
  parts.push(new Uint8Array(2 * BLOCK));
  const out = new Uint8Array(parts.reduce((sum, part) => sum + part.byteLength, 0));
  let at = 0;
  for (const part of parts) {
    out.set(part, at);
    at += part.byteLength;
  }
  return out;
}

export interface MadeArchive {
  readonly archive: Uint8Array;
  readonly pin: MediaPin;
}

/** An archive of `entries`, and the pin that describes it. `pinned` says what the pin lists. */
export function makeArchive(
  id: 'town_extended' | 'town_audio',
  entries: readonly TarEntry[],
  pinned: readonly PinnedFile[] = entries.map((entry) => ({
    path: entry.path,
    bytes: entry.bytes.byteLength,
    sha256: sha(entry.bytes),
  })),
): MadeArchive {
  const archive = new Uint8Array(gzipSync(makeTar(entries)));
  return {
    archive,
    pin: {
      id,
      filename: `${id}.tar.gz`,
      compressedBytes: archive.byteLength,
      sha256: sha(archive),
      files: pinned,
    },
  };
}

export const bytesOf = (text: string): Uint8Array => new TextEncoder().encode(text);

export function pinsText(pins: readonly MediaPin[]): string {
  return JSON.stringify({
    schemaVersion: 1,
    packs: pins.map((pin) => ({
      id: pin.id,
      filename: pin.filename,
      compressedBytes: pin.compressedBytes,
      sha256: pin.sha256,
      files: pin.files,
    })),
  });
}

export { sha as sha256Of };
