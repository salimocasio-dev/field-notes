export class InflateLimitError extends Error {
  override readonly name = "InflateLimitError";
  constructor(message = "Compressed stream exceeded maximum output bytes.") {
    super(message);
  }
}

export class InflateFormatError extends Error {
  override readonly name = "InflateFormatError";
  constructor(message = "Invalid deflate or zlib stream.") {
    super(message);
  }
}

const LENGTH_BASE = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67,
  83, 99, 115, 131, 163, 195, 227, 258,
];
const LENGTH_EXTRA = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5,
  5, 5, 0,
];
const DIST_BASE = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
  1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const DIST_EXTRA = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11,
  11, 12, 12, 13, 13,
];
const CODE_LENGTH_ORDER = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
];

interface HuffmanTable {
  readonly counts: Int32Array;
  readonly symbols: Int32Array;
}

const MAX_BITS = 15;

function buildHuffman(lengths: readonly number[]): HuffmanTable {
  const counts = new Int32Array(MAX_BITS + 1);
  for (const len of lengths) {
    if (len < 0 || len > MAX_BITS) {
      throw new InflateFormatError("Invalid Huffman code length.");
    }
    counts[len] = (counts[len] ?? 0) + 1;
  }
  counts[0] = 0;
  const symbols = new Int32Array(lengths.length);
  const offsets = new Int32Array(MAX_BITS + 1);
  let left = 1;
  for (let len = 1; len <= MAX_BITS; len += 1) {
    left <<= 1;
    left -= counts[len] ?? 0;
    if (left < 0) {
      throw new InflateFormatError("Oversubscribed Huffman tree.");
    }
    offsets[len] = (offsets[len - 1] ?? 0) + (counts[len - 1] ?? 0);
  }
  for (let sym = 0; sym < lengths.length; sym += 1) {
    const len = lengths[sym] ?? 0;
    if (len !== 0) {
      const idx = offsets[len] ?? 0;
      symbols[idx] = sym;
      offsets[len] = idx + 1;
    }
  }
  return { counts, symbols };
}

const FIXED_LIT_TABLE = (() => {
  const lengths = new Array<number>(288);
  for (let i = 0; i <= 143; i += 1) lengths[i] = 8;
  for (let i = 144; i <= 255; i += 1) lengths[i] = 9;
  for (let i = 256; i <= 279; i += 1) lengths[i] = 7;
  for (let i = 280; i <= 287; i += 1) lengths[i] = 8;
  return buildHuffman(lengths);
})();

const FIXED_DIST_TABLE = (() => {
  const lengths = new Array<number>(32).fill(5);
  return buildHuffman(lengths);
})();

class BitReader {
  private readonly data: Uint8Array;
  private bitBuf = 0;
  private bitCount = 0;
  private bytePos = 0;

  constructor(data: Uint8Array) {
    this.data = data;
  }

  readBits(n: number): number {
    while (this.bitCount < n) {
      if (this.bytePos >= this.data.length) {
        throw new InflateFormatError("Unexpected end of compressed data.");
      }
      const nextByte = this.data[this.bytePos] ?? 0;
      this.bitBuf |= nextByte << this.bitCount;
      this.bitCount += 8;
      this.bytePos += 1;
    }
    const result = this.bitBuf & ((1 << n) - 1);
    this.bitBuf >>>= n;
    this.bitCount -= n;
    return result;
  }

  alignToByte(): void {
    this.bytePos -= Math.floor(this.bitCount / 8);
    this.bitBuf = 0;
    this.bitCount = 0;
  }

  readByteUnaligned(): number {
    if (this.bytePos >= this.data.length) {
      throw new InflateFormatError("Unexpected end of stored block.");
    }
    const val = this.data[this.bytePos] ?? 0;
    this.bytePos += 1;
    return val;
  }

  readBytes(len: number): Uint8Array {
    if (this.bytePos + len > this.data.length) {
      throw new InflateFormatError("Unexpected end of stored block payload.");
    }
    const slice = this.data.subarray(this.bytePos, this.bytePos + len);
    this.bytePos += len;
    return slice;
  }

  decodeSymbol(table: HuffmanTable): number {
    let code = 0;
    let first = 0;
    let index = 0;
    for (let len = 1; len <= MAX_BITS; len += 1) {
      code |= this.readBits(1);
      const count = table.counts[len] ?? 0;
      if (code - count < first) {
        return table.symbols[index + (code - first)] ?? 0;
      }
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw new InflateFormatError("Invalid Huffman symbol.");
  }
}

class BoundedOutput {
  private readonly maxOutputBytes: number;
  private buf: Uint8Array;
  private length = 0;

  constructor(maxOutputBytes: number) {
    if (!Number.isInteger(maxOutputBytes) || maxOutputBytes < 0) {
      throw new InflateLimitError("Invalid maxOutputBytes limit.");
    }
    this.maxOutputBytes = maxOutputBytes;
    this.buf = new Uint8Array(Math.min(4096, Math.max(64, maxOutputBytes)));
  }

  private ensureCapacity(extra: number): void {
    const needed = this.length + extra;
    if (needed > this.maxOutputBytes) {
      throw new InflateLimitError(
        `Inflate output exceeded limit of ${String(this.maxOutputBytes)} bytes.`,
      );
    }
    if (needed <= this.buf.length) return;
    let nextCap = this.buf.length;
    while (nextCap < needed) {
      nextCap = Math.min(this.maxOutputBytes, nextCap * 2);
      if (nextCap === this.buf.length) break;
    }
    if (nextCap < needed) nextCap = needed;
    const next = new Uint8Array(nextCap);
    next.set(this.buf.subarray(0, this.length));
    this.buf = next;
  }

  pushByte(b: number): void {
    this.ensureCapacity(1);
    this.buf[this.length] = b;
    this.length += 1;
  }

  pushSlice(slice: Uint8Array): void {
    this.ensureCapacity(slice.length);
    this.buf.set(slice, this.length);
    this.length += slice.length;
  }

  copyBack(distance: number, len: number): void {
    if (distance <= 0 || distance > this.length) {
      throw new InflateFormatError("Invalid back-reference distance.");
    }
    this.ensureCapacity(len);
    for (let i = 0; i < len; i += 1) {
      this.buf[this.length] = this.buf[this.length - distance] ?? 0;
      this.length += 1;
    }
  }

  toUint8Array(): Uint8Array {
    return this.buf.slice(0, this.length);
  }
}

function decodeDynamicTables(reader: BitReader): {
  readonly lit: HuffmanTable;
  readonly dist: HuffmanTable;
} {
  const hlit = reader.readBits(5) + 257;
  const hdist = reader.readBits(5) + 1;
  const hclen = reader.readBits(4) + 4;
  if (hlit > 286 || hdist > 30) {
    throw new InflateFormatError("Invalid dynamic Huffman header.");
  }

  const codeLengths = new Array<number>(19).fill(0);
  for (let i = 0; i < hclen; i += 1) {
    const slot = CODE_LENGTH_ORDER[i];
    if (slot !== undefined) {
      codeLengths[slot] = reader.readBits(3);
    }
  }
  const codeTable = buildHuffman(codeLengths);

  const total = hlit + hdist;
  const allLengths = new Array<number>(total).fill(0);
  let idx = 0;
  while (idx < total) {
    const sym = reader.decodeSymbol(codeTable);
    if (sym < 16) {
      allLengths[idx] = sym;
      idx += 1;
    } else if (sym === 16) {
      if (idx === 0) throw new InflateFormatError("Repeat code at start.");
      const prev = allLengths[idx - 1] ?? 0;
      const repeat = 3 + reader.readBits(2);
      if (idx + repeat > total) throw new InflateFormatError("Code length overflow.");
      for (let r = 0; r < repeat; r += 1) {
        allLengths[idx] = prev;
        idx += 1;
      }
    } else if (sym === 17) {
      const repeat = 3 + reader.readBits(3);
      if (idx + repeat > total) throw new InflateFormatError("Code length overflow.");
      idx += repeat;
    } else if (sym === 18) {
      const repeat = 11 + reader.readBits(7);
      if (idx + repeat > total) throw new InflateFormatError("Code length overflow.");
      idx += repeat;
    } else {
      throw new InflateFormatError("Invalid code length symbol.");
    }
  }

  return {
    lit: buildHuffman(allLengths.slice(0, hlit)),
    dist: buildHuffman(allLengths.slice(hlit)),
  };
}

export function inflateRaw(data: Uint8Array, maxOutputBytes: number): Uint8Array {
  const reader = new BitReader(data);
  const out = new BoundedOutput(maxOutputBytes);
  let bfinal: number;

  do {
    bfinal = reader.readBits(1);
    const btype = reader.readBits(2);
    if (btype === 0) {
      reader.alignToByte();
      const len = reader.readByteUnaligned() | (reader.readByteUnaligned() << 8);
      const nlen = reader.readByteUnaligned() | (reader.readByteUnaligned() << 8);
      if ((len ^ 0xffff) !== nlen) {
        throw new InflateFormatError("Invalid stored block length.");
      }
      out.pushSlice(reader.readBytes(len));
    } else if (btype === 1 || btype === 2) {
      const tables =
        btype === 1
          ? { lit: FIXED_LIT_TABLE, dist: FIXED_DIST_TABLE }
          : decodeDynamicTables(reader);
      for (;;) {
        const sym = reader.decodeSymbol(tables.lit);
        if (sym < 256) {
          out.pushByte(sym);
        } else if (sym === 256) {
          break;
        } else {
          const lenIdx = sym - 257;
          const baseLen = LENGTH_BASE[lenIdx];
          const extraLenBits = LENGTH_EXTRA[lenIdx];
          if (baseLen === undefined || extraLenBits === undefined) {
            throw new InflateFormatError("Invalid length symbol.");
          }
          const len = baseLen + (extraLenBits > 0 ? reader.readBits(extraLenBits) : 0);

          const distSym = reader.decodeSymbol(tables.dist);
          const baseDist = DIST_BASE[distSym];
          const extraDistBits = DIST_EXTRA[distSym];
          if (baseDist === undefined || extraDistBits === undefined) {
            throw new InflateFormatError("Invalid distance symbol.");
          }
          const dist = baseDist + (extraDistBits > 0 ? reader.readBits(extraDistBits) : 0);
          out.copyBack(dist, len);
        }
      }
    } else {
      throw new InflateFormatError("Reserved deflate block type.");
    }
  } while (bfinal === 0);

  return out.toUint8Array();
}

function adler32(data: Uint8Array): number {
  let a = 1;
  let b = 0;
  for (const byte of data) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  return ((b << 16) | a) >>> 0;
}

export function inflateZlib(data: Uint8Array, maxOutputBytes: number): Uint8Array {
  if (data.length < 6) {
    throw new InflateFormatError("Truncated zlib stream.");
  }
  const cmf = data[0] ?? 0;
  const flg = data[1] ?? 0;
  if ((cmf & 0x0f) !== 8 || (cmf >> 4) > 7 || ((cmf * 256 + flg) % 31) !== 0) {
    throw new InflateFormatError("Invalid zlib header.");
  }
  const fdict = (flg & 0x20) !== 0;
  const start = fdict ? 6 : 2;
  if (data.length < start + 4) {
    throw new InflateFormatError("Truncated zlib payload.");
  }
  const raw = inflateRaw(data.subarray(start, data.length - 4), maxOutputBytes);
  const tailOffset = data.length - 4;
  const expected =
    (((data[tailOffset] ?? 0) << 24) |
      ((data[tailOffset + 1] ?? 0) << 16) |
      ((data[tailOffset + 2] ?? 0) << 8) |
      (data[tailOffset + 3] ?? 0)) >>>
    0;
  if (adler32(raw) !== expected) {
    throw new InflateFormatError("Zlib Adler-32 checksum mismatch.");
  }
  return raw;
}

export function inflatePdfFlate(data: Uint8Array, maxOutputBytes: number): Uint8Array | null {
  try {
    return inflateZlib(data, maxOutputBytes);
  } catch (err: unknown) {
    if (err instanceof InflateLimitError) throw err;
  }
  if (data.length <= 2) return null;
  try {
    const out = inflateRaw(data.subarray(2), maxOutputBytes);
    return out.length === 0 ? null : out;
  } catch (err: unknown) {
    if (err instanceof InflateLimitError) throw err;
    return null;
  }
}
