import { createHash } from "node:crypto";
import { closeSync, createReadStream, fstatSync, lstatSync, openSync, readdirSync, readSync } from "node:fs";
import { join } from "node:path";
import { Readable, Writable } from "node:stream";
import { pipeline } from "node:stream/promises";
import { createGzip } from "node:zlib";
import { expect, safePath } from "./io.ts";

export const maxStarterBytes = 140_000_000;
export const archiveFormat = "ustar+gzip-level-9";

export function checkBudget(bytes: number): void {
  expect(Number.isSafeInteger(bytes) && bytes > 0 && bytes <= maxStarterBytes,
    `Compressed starter is ${String(bytes)} bytes, limit ${String(maxStarterBytes)} bytes`);
}

function octal(header: Buffer, value: number, offset: number, width: number): void {
  const text = value.toString(8);
  expect(text.length < width, "File is too large for ustar");
  header.write(text.padStart(width - 1, "0"), offset, width - 1, "ascii");
}

function tarHeader(path: string, size: number): Buffer {
  const header = Buffer.alloc(512);
  safePath(path);
  let name = path;
  if (name.length > 100) {
    const split = path.lastIndexOf("/", 155);
    expect(split > 0 && path.length - split - 1 <= 100, `Path too long for ustar: ${path}`);
    header.write(path.slice(0, split), 345, 155, "ascii");
    name = path.slice(split + 1);
  }
  header.write(name, 0, 100, "ascii");
  octal(header, 0o644, 100, 8);
  octal(header, 0, 108, 8);
  octal(header, 0, 116, 8);
  octal(header, size, 124, 12);
  octal(header, 0, 136, 12);
  header.fill(0x20, 148, 156);
  header.write("0", 156, 1, "ascii");
  header.write("ustar\0", 257, 6, "ascii");
  header.write("00", 263, 2, "ascii");
  const checksum = header.reduce((total, byte) => total + byte, 0);
  octal(header, checksum, 148, 7);
  return header;
}

interface ArchiveEntry {
  path: string;
  size: number;
  data: Buffer | string;
}

async function* tar(entries: ArchiveEntry[]) {
  for (const { path, size, data } of entries) {
    yield tarHeader(path, size);
    let consumed = 0;
    // Buffer and file contents use the same framing and compression.
    const input = typeof data === "string" ? createReadStream(data) : [data];
    for await (const part of input) {
      expect(Buffer.isBuffer(part), `Unexpected archive input: ${path}`);
      consumed += part.length;
      yield part;
    }
    expect(consumed === size, `File size changed while archiving: ${path}`);
    yield Buffer.alloc((512 - size % 512) % 512);
  }
  yield Buffer.alloc(1024);
}

export async function compress(entries: ArchiveEntry[], retain = false) {
  expect(entries.length > 0, "Cannot measure an empty starter");
  const ordered = [...entries].sort((a, b) => a.path < b.path ? -1 : Number(a.path > b.path));
  expect(new Set(ordered.map(({ path }) => path)).size === entries.length, "Duplicate archive path");
  const sha256 = createHash("sha256");
  const chunks: Buffer[] = [];
  let compressedBytes = 0;
  const sink = new Writable({
    write(chunk: unknown, _encoding, done) {
      try {
        expect(Buffer.isBuffer(chunk), "Expected compressed bytes");
        compressedBytes += chunk.length;
        checkBudget(compressedBytes);
        sha256.update(chunk);
        if (retain) chunks.push(chunk);
        done();
      } catch (error) {
        done(error instanceof Error ? error : new Error("Archive compression failed"));
      }
    },
  });
  await pipeline(Readable.from(tar(ordered)), createGzip({ level: 9 }), sink);
  checkBudget(compressedBytes);
  return { compressedBytes, sha256: sha256.digest("hex"), archive: Buffer.concat(chunks) };
}

export function stagedEntries(root: string, parent = ""): ArchiveEntry[] {
  expect(lstatSync(root).isDirectory(), "Expected a starter staging directory");
  return readdirSync(join(root, parent)).flatMap((file) => {
    const path = safePath(parent ? `${parent}/${file}` : file);
    const data = join(root, path);
    const stat = lstatSync(data);
    if (stat.isDirectory()) return stagedEntries(root, path);
    expect(stat.isFile(), `Staged entry must be a regular file: ${path}`);
    return [{ path, size: stat.size, data }];
  });
}

export function artifactBytes(path: string): number {
  expect(lstatSync(path).isFile(), "Expected a regular compressed starter artifact");
  const fd = openSync(path, "r");
  try {
    const { size } = fstatSync(fd);
    checkBudget(size);
    expect(size >= 22, "Truncated release ZIP artifact");
    const marker = Buffer.alloc(4);
    expect(readSync(fd, marker, 0, 4, 0) === 4 && marker.readUInt32LE(0) === 0x04034b50,
      "Expected an APK, IPA or ZIP release artifact");
    const tail = Buffer.alloc(Math.min(size, 22 + 0xffff));
    expect(readSync(fd, tail, 0, tail.length, size - tail.length) === tail.length, "Truncated release artifact");
    for (let offset = tail.length - 22; offset >= 0; offset--) {
      if (tail.readUInt32LE(offset) !== 0x06054b50 || offset + 22 + tail.readUInt16LE(offset + 20) !== tail.length) continue;
      const count = tail.readUInt16LE(offset + 10);
      const length = tail.readUInt32LE(offset + 12);
      const central = tail.readUInt32LE(offset + 16);
      expect(count > 0 && count === tail.readUInt16LE(offset + 8) && tail.readUInt32LE(offset + 4) === 0 &&
        central > 0 && length >= 46 && central + length === size - tail.length + offset,
      "Invalid ZIP central directory");
      expect(readSync(fd, marker, 0, 4, central) === 4 && marker.readUInt32LE(0) === 0x02014b50,
        "Missing ZIP central directory");
      return size;
    }
    throw new Error("Missing end of ZIP central directory");
  } finally {
    closeSync(fd);
  }
}

export async function verifyPack(path: string, sha256: string): Promise<void> {
  expect(/^[a-fA-F0-9]{64}$/.test(sha256), "A trusted 64-digit SHA-256 is required");
  const stat = lstatSync(path);
  expect(stat.isFile() && stat.size > 0, "Expected a nonempty media pack file");
  const hash = createHash("sha256");
  await pipeline(createReadStream(path), hash);
  expect(hash.digest("hex") === sha256.toLowerCase(), "Media pack SHA-256 mismatch");
}
