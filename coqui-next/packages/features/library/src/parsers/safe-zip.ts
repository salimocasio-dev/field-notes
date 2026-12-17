import { inflateRaw, InflateLimitError } from "./inflate.ts";

export const ZIP_LIMITS = {
  maxArchiveBytes: 50 * 1024 * 1024,
  maxEntries: 4096,
  maxEntryBytes: 16 * 1024 * 1024,
  maxTotalBytes: 50 * 1024 * 1024,
  maxCompressionRatio: 100,
  ratioCheckMinBytes: 64 * 1024,
} as const;

export class SafeZipError extends Error {
  override readonly name = "SafeZipError";
}

interface ZipEntryRecord {
  readonly normalizedName: string;
  readonly method: number;
  readonly flags: number;
  readonly compressedSize: number;
  readonly uncompressedSize: number;
  readonly localHeaderOffset: number;
}

function readU16LE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] ?? 0) | ((bytes[offset + 1] ?? 0) << 8);
}

function readU32LE(bytes: Uint8Array, offset: number): number {
  return (
    ((bytes[offset] ?? 0) |
      ((bytes[offset + 1] ?? 0) << 8) |
      ((bytes[offset + 2] ?? 0) << 16) |
      ((bytes[offset + 3] ?? 0) << 24)) >>>
    0
  );
}

export function normalizeSafeZipPath(rawPath: string): string {
  const posix = rawPath.replace(/\\/g, "/").trim();
  const segments: string[] = [];
  for (const segment of posix.split("/")) {
    if (segment.length === 0 || segment === ".") continue;
    if (segment === "..") {
      if (segments.length > 0) segments.pop();
      continue;
    }
    segments.push(segment);
  }
  return segments.join("/");
}

function validateZipEntryName(rawName: string): string {
  if (rawName.includes("\u0000")) {
    throw new SafeZipError("ZIP entry path contains NUL byte.");
  }
  const posix = rawName.replace(/\\/g, "/").trim();
  if (posix.startsWith("/") || /^[A-Za-z]:/.test(posix)) {
    throw new SafeZipError(`Unsafe absolute ZIP entry path: ${rawName}`);
  }
  const segments = posix.split("/");
  for (const seg of segments) {
    if (seg === "..") {
      throw new SafeZipError(`Path traversal detected in ZIP entry: ${rawName}`);
    }
  }
  return normalizeSafeZipPath(posix);
}

function findEocdOffset(bytes: Uint8Array): number {
  const minOffset = Math.max(0, bytes.length - 65535 - 22);
  for (let i = bytes.length - 22; i >= minOffset; i -= 1) {
    if (
      bytes[i] === 0x50 &&
      bytes[i + 1] === 0x4b &&
      bytes[i + 2] === 0x05 &&
      bytes[i + 3] === 0x06
    ) {
      const commentLen = readU16LE(bytes, i + 20);
      if (i + 22 + commentLen === bytes.length) {
        return i;
      }
    }
  }
  return -1;
}

const utf8Decoder = new TextDecoder("utf-8", { fatal: false });

export class SafeZipArchive {
  private readonly exact = new Map<string, ZipEntryRecord>();
  private readonly lower = new Map<string, ZipEntryRecord>();
  private readonly cache = new Map<string, Uint8Array>();
  private readonly bytes: Uint8Array;
  private totalExtractedBytes = 0;

  private constructor(
    bytes: Uint8Array,
    records: readonly ZipEntryRecord[],
  ) {
    this.bytes = bytes;
    for (const rec of records) {
      if (!this.exact.has(rec.normalizedName)) {
        this.exact.set(rec.normalizedName, rec);
      }
      const lc = rec.normalizedName.toLowerCase();
      if (!this.lower.has(lc)) {
        this.lower.set(lc, rec);
      }
    }
  }

  static decode(bytes: Uint8Array): SafeZipArchive {
    if (bytes.length < 22) {
      throw new SafeZipError("ZIP archive too small.");
    }
    if (bytes.length > ZIP_LIMITS.maxArchiveBytes) {
      throw new SafeZipError("ZIP archive exceeds maximum archive size.");
    }

    const eocdOffset = findEocdOffset(bytes);
    if (eocdOffset < 0) {
      throw new SafeZipError("Missing ZIP End of Central Directory.");
    }

    const diskNumber = readU16LE(bytes, eocdOffset + 4);
    const cdDisk = readU16LE(bytes, eocdOffset + 6);
    if (diskNumber !== 0 || cdDisk !== 0) {
      throw new SafeZipError("Multi-disk ZIP archives are not supported.");
    }

    const entryCount = readU16LE(bytes, eocdOffset + 10);
    if (entryCount > ZIP_LIMITS.maxEntries) {
      throw new SafeZipError("ZIP archive exceeds maximum entry count.");
    }

    const cdSize = readU32LE(bytes, eocdOffset + 12);
    const cdOffset = readU32LE(bytes, eocdOffset + 16);
    if (cdOffset + cdSize > eocdOffset) {
      throw new SafeZipError("Corrupt ZIP central directory bounds.");
    }

    const records: ZipEntryRecord[] = [];
    let pos = cdOffset;
    const cdEnd = cdOffset + cdSize;
    for (let i = 0; i < entryCount; i += 1) {
      if (pos + 46 > cdEnd) {
        throw new SafeZipError("Truncated ZIP central directory header.");
      }
      const sig = readU32LE(bytes, pos);
      if (sig !== 0x02014b50) {
        throw new SafeZipError("Invalid ZIP central directory signature.");
      }
      const flags = readU16LE(bytes, pos + 8);
      const method = readU16LE(bytes, pos + 10);
      const compressedSize = readU32LE(bytes, pos + 20);
      const uncompressedSize = readU32LE(bytes, pos + 24);
      const nameLen = readU16LE(bytes, pos + 28);
      const extraLen = readU16LE(bytes, pos + 30);
      const commentLen = readU16LE(bytes, pos + 32);
      const localHeaderOffset = readU32LE(bytes, pos + 42);

      const nextPos = pos + 46 + nameLen + extraLen + commentLen;
      if (nextPos > cdEnd) {
        throw new SafeZipError("Truncated ZIP central directory entry.");
      }

      const rawName = utf8Decoder.decode(bytes.subarray(pos + 46, pos + 46 + nameLen));
      const isDirectory = rawName.endsWith("/") || rawName.endsWith("\\");
      if (!isDirectory) {
        const normalizedName = validateZipEntryName(rawName);
        if (normalizedName.length > 0) {
          records.push({
            normalizedName,
            method,
            flags,
            compressedSize,
            uncompressedSize,
            localHeaderOffset,
          });
        }
      }
      pos = nextPos;
    }

    if (records.length === 0) {
      throw new SafeZipError("ZIP archive contains no file entries.");
    }
    return new SafeZipArchive(bytes, records);
  }

  private lookup(path: string): ZipEntryRecord | undefined {
    const normalized = normalizeSafeZipPath(path);
    if (normalized.length === 0) return undefined;
    return this.exact.get(normalized) ?? this.lower.get(normalized.toLowerCase());
  }

  contains(path: string): boolean {
    return this.lookup(path) !== undefined;
  }

  readBytes(path: string): Uint8Array | null {
    const entry = this.lookup(path);
    if (entry === undefined) return null;

    const cached = this.cache.get(entry.normalizedName);
    if (cached !== undefined) return cached;

    if ((entry.flags & 0x01) !== 0) {
      throw new SafeZipError("Encrypted ZIP entries are not supported.");
    }

    const remainingBudget = ZIP_LIMITS.maxTotalBytes - this.totalExtractedBytes;
    const entryBudget = Math.min(ZIP_LIMITS.maxEntryBytes, remainingBudget);
    if (entryBudget <= 0) {
      throw new SafeZipError("ZIP archive exceeded total extracted size budget.");
    }

    const localOffset = entry.localHeaderOffset;
    if (localOffset + 30 > this.bytes.length) {
      throw new SafeZipError("Invalid ZIP local file header offset.");
    }
    if (readU32LE(this.bytes, localOffset) !== 0x04034b50) {
      throw new SafeZipError("Invalid ZIP local file header signature.");
    }
    const localFlags = readU16LE(this.bytes, localOffset + 6);
    if ((localFlags & 0x01) !== 0) {
      throw new SafeZipError("Encrypted ZIP entries are not supported.");
    }
    const localNameLen = readU16LE(this.bytes, localOffset + 26);
    const localExtraLen = readU16LE(this.bytes, localOffset + 28);
    const dataStart = localOffset + 30 + localNameLen + localExtraLen;
    const dataEnd = dataStart + entry.compressedSize;
    if (dataStart > this.bytes.length || dataEnd > this.bytes.length) {
      throw new SafeZipError("ZIP entry compressed data out of bounds.");
    }

    const compressed = this.bytes.subarray(dataStart, dataEnd);
    let data: Uint8Array;
    if (entry.method === 0) {
      if (compressed.length > entryBudget) {
        throw new SafeZipError("Stored ZIP entry exceeds size limit.");
      }
      data = compressed.slice();
    } else if (entry.method === 8) {
      const ratioBudget = Math.max(
        ZIP_LIMITS.ratioCheckMinBytes,
        Math.max(1, compressed.length) * ZIP_LIMITS.maxCompressionRatio,
      );
      const liveBudget = Math.min(entryBudget, ratioBudget);
      try {
        data = inflateRaw(compressed, liveBudget);
      } catch (err: unknown) {
        if (err instanceof InflateLimitError) {
          throw new SafeZipError(
            ratioBudget < entryBudget
              ? "ZIP entry compression ratio exceeds safety threshold."
              : "ZIP entry exceeded live decompressed size limit.",
          );
        }
        throw new SafeZipError("Failed to inflate ZIP entry.");
      }
      if (
        data.length > ZIP_LIMITS.ratioCheckMinBytes &&
        data.length > Math.max(1, compressed.length) * ZIP_LIMITS.maxCompressionRatio
      ) {
        throw new SafeZipError("ZIP entry compression ratio exceeds safety threshold.");
      }
    } else {
      throw new SafeZipError(`Unsupported ZIP compression method: ${String(entry.method)}`);
    }

    this.totalExtractedBytes += data.length;
    this.cache.set(entry.normalizedName, data);
    return data;
  }

  readBytesAny(candidates: readonly string[]): Uint8Array | null {
    for (const candidate of candidates) {
      const data = this.readBytes(candidate);
      if (data !== null) return data;
    }
    return null;
  }
}
