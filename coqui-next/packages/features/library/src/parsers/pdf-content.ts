import { inflatePdfFlate, InflateLimitError } from "./inflate.ts";
import {
  MAC_ROMAN_ENCODING,
  STANDARD_ENCODING,
  WIN_ANSI_ENCODING,
  expandLigatures,
  glyphText,
  pdfDocCodePoint,
} from "./text-encodings.ts";

export const PDF_MAX_STREAM_BYTES = 16 * 1024 * 1024;
export const PDF_MAX_TOTAL_BYTES = 64 * 1024 * 1024;
export const PDF_MAX_INTERPRETED_BYTES = 256 * 1024 * 1024;
export const PDF_MAX_SYNTAX_DEPTH = 64;
export const PDF_MAX_FORM_DEPTH = 8;
export const PDF_MAX_MAP_ENTRIES = 200_000;

export class PdfFormatError extends Error {
  override readonly name = "PdfFormatError";
  constructor(message = "Invalid PDF structure.") {
    super(message);
  }
}

export function throwInvalidPdf(): never {
  throw new PdfFormatError();
}

export interface PdfName {
  readonly kind: "name";
  readonly value: string;
}

export interface PdfRef {
  readonly kind: "ref";
  readonly number: number;
}

export interface PdfStr {
  readonly kind: "str";
  readonly bytes: Uint8Array;
}

export interface PdfKeyword {
  readonly kind: "keyword";
  readonly value: string;
}

export type PdfDict = Map<string, PdfValue>;

export interface PdfStream {
  readonly kind: "stream";
  readonly dict: PdfDict;
  readonly start: number;
  decoded: Uint8Array | null;
  unreadable: boolean;
}

export type PdfValue =
  | PdfName
  | PdfRef
  | PdfStr
  | PdfKeyword
  | PdfDict
  | readonly PdfValue[]
  | PdfStream
  | number
  | boolean
  | null;

export const PDF_END_KEYWORD: PdfKeyword = { kind: "keyword", value: "" };

export function isPdfSpace(c: number): boolean {
  return c === 0x20 || c === 0x0a || c === 0x0d || c === 0x09 || c === 0x0c || c === 0x00;
}

export function isPdfDelimiter(c: number): boolean {
  return (
    c === 0x28 ||
    c === 0x29 ||
    c === 0x3c ||
    c === 0x3e ||
    c === 0x5b ||
    c === 0x5d ||
    c === 0x7b ||
    c === 0x7d ||
    c === 0x2f ||
    c === 0x25
  );
}

export function isPdfRegular(c: number): boolean {
  return !isPdfSpace(c) && !isPdfDelimiter(c);
}

export function isPdfDigit(c: number): boolean {
  return c >= 0x30 && c <= 0x39;
}

export function hexValue(c: number): number {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

export function matchesAt(data: Uint8Array, at: number, word: string): boolean {
  if (at < 0 || at + word.length > data.length) return false;
  for (let i = 0; i < word.length; i += 1) {
    if (data[at + i] !== word.charCodeAt(i)) return false;
  }
  return true;
}

export function indexOfWord(data: Uint8Array, word: string, from: number): number {
  const first = word.charCodeAt(0);
  for (let i = from; i + word.length <= data.length; i += 1) {
    if (data[i] === first && matchesAt(data, i, word)) return i;
  }
  return -1;
}

function bytesToAscii(data: Uint8Array, start: number, end: number): string {
  const chars: string[] = [];
  for (let i = start; i < end; i += 1) {
    chars.push(String.fromCharCode(data[i] ?? 0));
  }
  return chars.join("");
}

export class PdfReader {
  readonly data: Uint8Array;
  pos: number;
  readonly allowRefs: boolean;

  constructor(data: Uint8Array, pos = 0, allowRefs = true) {
    this.data = data;
    this.pos = pos;
    this.allowRefs = allowRefs;
  }

  get atEnd(): boolean {
    return this.pos >= this.data.length;
  }

  skipSpace(): void {
    while (this.pos < this.data.length) {
      const c = this.data[this.pos] ?? 0;
      if (isPdfSpace(c)) {
        this.pos += 1;
      } else if (c === 0x25) {
        while (
          this.pos < this.data.length &&
          this.data[this.pos] !== 0x0a &&
          this.data[this.pos] !== 0x0d
        ) {
          this.pos += 1;
        }
      } else {
        return;
      }
    }
  }

  readUnsigned(): number | null {
    this.skipSpace();
    const start = this.pos;
    let value = 0;
    while (
      this.pos < this.data.length &&
      isPdfDigit(this.data[this.pos] ?? 0) &&
      this.pos - start < 15
    ) {
      value = value * 10 + ((this.data[this.pos] ?? 0) - 0x30);
      this.pos += 1;
    }
    return this.pos === start ? null : value;
  }

  readRegular(): string {
    this.skipSpace();
    const start = this.pos;
    while (this.pos < this.data.length && isPdfRegular(this.data[this.pos] ?? 0)) {
      this.pos += 1;
    }
    return bytesToAscii(this.data, start, this.pos);
  }

  matchKeyword(word: string): boolean {
    this.skipSpace();
    if (!matchesAt(this.data, this.pos, word)) return false;
    const after = this.pos + word.length;
    if (after < this.data.length && isPdfRegular(this.data[after] ?? 0)) return false;
    this.pos = after;
    return true;
  }

  readObject(depth = 0): PdfValue {
    if (depth > PDF_MAX_SYNTAX_DEPTH) throwInvalidPdf();
    this.skipSpace();
    if (this.atEnd) return PDF_END_KEYWORD;
    const c = this.data[this.pos] ?? 0;
    if (c === 0x2f) return this.readName();
    if (c === 0x28) return this.readLiteralString();
    if (c === 0x3c) {
      if (this.pos + 1 < this.data.length && this.data[this.pos + 1] === 0x3c) {
        this.pos += 2;
        return this.readDictionary(depth);
      }
      return this.readHexString();
    }
    if (c === 0x5b) {
      this.pos += 1;
      return this.readArray(depth);
    }
    if (c === 0x3e) {
      if (this.pos + 1 < this.data.length && this.data[this.pos + 1] === 0x3e) {
        this.pos += 2;
        return { kind: "keyword", value: ">>" };
      }
      this.pos += 1;
      return { kind: "keyword", value: ">" };
    }
    if (c === 0x29 || c === 0x5d || c === 0x7b || c === 0x7d) {
      this.pos += 1;
      return { kind: "keyword", value: String.fromCharCode(c) };
    }
    if (isPdfDigit(c) || c === 0x2b || c === 0x2d || c === 0x2e) {
      return this.readNumberOrRef();
    }
    const word = this.readRegular();
    if (word === "true") return true;
    if (word === "false") return false;
    if (word === "null") return null;
    return { kind: "keyword", value: word };
  }

  private readNumberOrRef(): number | PdfRef {
    const start = this.pos;
    let plain = true;
    while (this.pos < this.data.length) {
      const c = this.data[this.pos] ?? 0;
      if (isPdfDigit(c)) {
        this.pos += 1;
      } else if (c === 0x2b || c === 0x2d || c === 0x2e) {
        plain = false;
        this.pos += 1;
      } else {
        break;
      }
    }
    const text = bytesToAscii(this.data, start, this.pos);
    let value: number;
    if (plain && /^\d+$/.test(text)) {
      const parsedInt = Number.parseInt(text, 10);
      value = Number.isSafeInteger(parsedInt) ? parsedInt : Number.parseFloat(text);
    } else {
      const cleaned = text.replace(/^[+-]+(?=[+-])/, "");
      const parsed = Number.parseFloat(cleaned);
      value = Number.isFinite(parsed) ? parsed : 0;
    }

    if (this.allowRefs && plain && Number.isInteger(value)) {
      const save = this.pos;
      if (this.readUnsigned() !== null && this.matchKeyword("R")) {
        return { kind: "ref", number: value };
      }
      this.pos = save;
    }
    return value;
  }

  private readName(): PdfName {
    this.pos += 1;
    const out: number[] = [];
    while (this.pos < this.data.length && isPdfRegular(this.data[this.pos] ?? 0)) {
      const c = this.data[this.pos] ?? 0;
      if (c === 0x23 && this.pos + 2 < this.data.length) {
        const high = hexValue(this.data[this.pos + 1] ?? 0);
        const low = hexValue(this.data[this.pos + 2] ?? 0);
        if (high >= 0 && low >= 0) {
          out.push(high * 16 + low);
          this.pos += 3;
          continue;
        }
      }
      out.push(c);
      this.pos += 1;
    }
    return { kind: "name", value: String.fromCharCode(...out) };
  }

  private readLiteralString(): PdfStr {
    this.pos += 1;
    const out: number[] = [];
    let depth = 1;
    while (this.pos < this.data.length) {
      const c = this.data[this.pos] ?? 0;
      this.pos += 1;
      if (c === 0x5c) {
        if (this.atEnd) break;
        const e = this.data[this.pos] ?? 0;
        this.pos += 1;
        if (e === 0x6e) out.push(0x0a);
        else if (e === 0x72) out.push(0x0d);
        else if (e === 0x74) out.push(0x09);
        else if (e === 0x62) out.push(0x08);
        else if (e === 0x66) out.push(0x0c);
        else if (e === 0x0d) {
          if (this.pos < this.data.length && this.data[this.pos] === 0x0a) this.pos += 1;
        } else if (e === 0x0a) {
          // escaped newline
        } else if (e >= 0x30 && e <= 0x37) {
          let value = e - 0x30;
          for (let i = 0; i < 2; i += 1) {
            if (this.pos >= this.data.length) break;
            const d = this.data[this.pos] ?? 0;
            if (d < 0x30 || d > 0x37) break;
            value = value * 8 + (d - 0x30);
            this.pos += 1;
          }
          out.push(value & 0xff);
        } else {
          out.push(e);
        }
        continue;
      }
      if (c === 0x28) {
        depth += 1;
      } else if (c === 0x29) {
        depth -= 1;
        if (depth === 0) break;
      } else if (c === 0x0d) {
        if (!this.atEnd && this.data[this.pos] === 0x0a) this.pos += 1;
        out.push(0x0a);
        continue;
      }
      out.push(c);
    }
    return { kind: "str", bytes: Uint8Array.from(out) };
  }

  private readHexString(): PdfStr {
    this.pos += 1;
    const out: number[] = [];
    let high = -1;
    while (this.pos < this.data.length) {
      const c = this.data[this.pos] ?? 0;
      this.pos += 1;
      if (c === 0x3e) break;
      const value = hexValue(c);
      if (value < 0) continue;
      if (high < 0) {
        high = value;
      } else {
        out.push(high * 16 + value);
        high = -1;
      }
    }
    if (high >= 0) out.push(high * 16);
    return { kind: "str", bytes: Uint8Array.from(out) };
  }

  private readArray(depth: number): PdfValue[] {
    const out: PdfValue[] = [];
    for (;;) {
      const value = this.readObject(depth + 1);
      if (isPdfKeyword(value)) {
        if (value.value === "]" || value === PDF_END_KEYWORD) return out;
        continue;
      }
      out.push(value);
    }
  }

  private readDictionary(depth: number): PdfDict {
    const out = new Map<string, PdfValue>();
    for (;;) {
      const key = this.readObject(depth + 1);
      if (isPdfKeyword(key)) {
        if (key.value === ">>" || key === PDF_END_KEYWORD) return out;
        continue;
      }
      if (!isPdfName(key)) continue;
      const value = this.readObject(depth + 1);
      if (isPdfKeyword(value)) {
        if (value.value === ">>" || value === PDF_END_KEYWORD) return out;
        continue;
      }
      out.set(key.value, value);
    }
  }
}

function isTaggedPdfObject(value: PdfValue | undefined): value is PdfName | PdfRef | PdfStr | PdfKeyword | PdfStream {
  return (
    value !== null &&
    value !== undefined &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    !(value instanceof Map) &&
    "kind" in value
  );
}

export function isPdfName(value: PdfValue | undefined): value is PdfName {
  return isTaggedPdfObject(value) && value.kind === "name";
}

export function isPdfRef(value: PdfValue | undefined): value is PdfRef {
  return isTaggedPdfObject(value) && value.kind === "ref";
}

export function isPdfStr(value: PdfValue | undefined): value is PdfStr {
  return isTaggedPdfObject(value) && value.kind === "str";
}

export function isPdfKeyword(value: PdfValue | undefined): value is PdfKeyword {
  return isTaggedPdfObject(value) && value.kind === "keyword";
}

export function isPdfStream(value: PdfValue | undefined): value is PdfStream {
  return isTaggedPdfObject(value) && value.kind === "stream";
}

export function isPdfDict(value: PdfValue | undefined): value is PdfDict {
  return value instanceof Map;
}

export function isPdfArray(value: PdfValue | undefined): value is readonly PdfValue[] {
  return Array.isArray(value);
}

// ---------------------------------------------------------------------------
// Filters
// ---------------------------------------------------------------------------

function checkStreamSize(length: number): void {
  if (length > PDF_MAX_STREAM_BYTES) throwInvalidPdf();
}

export function decodeFlate(data: Uint8Array): Uint8Array | null {
  try {
    return inflatePdfFlate(data, PDF_MAX_STREAM_BYTES);
  } catch (err: unknown) {
    if (err instanceof InflateLimitError) throwInvalidPdf();
    return null;
  }
}

export function decodeAsciiHex(data: Uint8Array): Uint8Array {
  const bytes: number[] = [];
  let high = -1;
  for (const c of data) {
    if (c === 0x3e) break;
    const value = hexValue(c);
    if (value < 0) continue;
    if (high < 0) {
      high = value;
    } else {
      bytes.push(high * 16 + value);
      high = -1;
    }
  }
  if (high >= 0) bytes.push(high * 16);
  return Uint8Array.from(bytes);
}

export function decodeAscii85(data: Uint8Array): Uint8Array {
  const out: number[] = [];
  let i = 0;
  while (i < data.length && isPdfSpace(data[i] ?? 0)) i += 1;
  if (matchesAt(data, i, "<~")) i += 2;
  let value = 0;
  let count = 0;
  const emit = (bytes: number): void => {
    let divisor = 16777216;
    for (let k = 0; k < bytes; k += 1) {
      out.push(Math.floor(value / divisor) % 256);
      divisor = Math.floor(divisor / 256);
    }
    checkStreamSize(out.length);
  };
  for (; i < data.length; i += 1) {
    const c = data[i] ?? 0;
    if (c === 0x7e) break;
    if (c === 0x7a && count === 0) {
      value = 0;
      emit(4);
      continue;
    }
    if (c < 0x21 || c > 0x75) continue;
    value = value * 85 + (c - 0x21);
    count += 1;
    if (count === 5) {
      emit(4);
      value = 0;
      count = 0;
    }
  }
  if (count > 1) {
    for (let k = count; k < 5; k += 1) value = value * 85 + 84;
    emit(count - 1);
  }
  return Uint8Array.from(out);
}

export function decodeRunLength(data: Uint8Array): Uint8Array {
  const out: number[] = [];
  let i = 0;
  while (i < data.length) {
    const length = data[i] ?? 128;
    i += 1;
    if (length === 128) break;
    if (length < 128) {
      const end = Math.min(i + length + 1, data.length);
      for (let k = i; k < end; k += 1) out.push(data[k] ?? 0);
      i = end;
    } else {
      if (i >= data.length) break;
      const byte = data[i] ?? 0;
      i += 1;
      for (let k = 0; k < 257 - length; k += 1) out.push(byte);
    }
    checkStreamSize(out.length);
  }
  return Uint8Array.from(out);
}

export function decodeLzw(data: Uint8Array, earlyChange: number): Uint8Array | null {
  const prefix = new Int32Array(4096);
  const suffix = new Uint8Array(4096);
  const first = new Uint8Array(4096);
  for (let i = 0; i < 256; i += 1) {
    suffix[i] = i;
    first[i] = i;
    prefix[i] = -1;
  }
  const out: number[] = [];
  const reversed: number[] = [];
  const write = (code: number): void => {
    reversed.length = 0;
    for (let c = code; c >= 0; c = prefix[c] ?? -1) {
      reversed.push(suffix[c] ?? 0);
    }
    for (let i = reversed.length - 1; i >= 0; i -= 1) {
      out.push(reversed[i] ?? 0);
    }
    checkStreamSize(out.length);
  };

  let next = 258;
  let width = 9;
  let previous = -1;
  let buffer = 0;
  let bits = 0;
  let at = 0;
  for (;;) {
    while (bits < width && at < data.length) {
      buffer = ((buffer << 8) | (data[at] ?? 0)) & 0xffffff;
      at += 1;
      bits += 8;
    }
    if (bits < width) break;
    const code = (buffer >> (bits - width)) & ((1 << width) - 1);
    bits -= width;
    if (code === 256) {
      next = 258;
      width = 9;
      previous = -1;
      continue;
    }
    if (code === 257) break;
    if (previous < 0) {
      if (code > 255) return null;
      write(code);
      previous = code;
      continue;
    }
    if (code > next || (code === next && next >= 4096)) return null;
    if (next < 4096) {
      prefix[next] = previous;
      first[next] = first[previous] ?? 0;
      suffix[next] = code === next ? (first[previous] ?? 0) : (first[code] ?? 0);
      next += 1;
    }
    write(code);
    previous = code;
    if (next + earlyChange >= 1 << width && width < 12) width += 1;
  }
  return Uint8Array.from(out);
}

export function unpredict(
  data: Uint8Array,
  options: {
    readonly predictor: number;
    readonly colors: number;
    readonly bitsPerComponent: number;
    readonly columns: number;
  },
): Uint8Array | null {
  const { predictor, colors, bitsPerComponent, columns } = options;
  if (predictor <= 1) return data;
  if (
    colors < 1 ||
    colors > 32 ||
    columns < 1 ||
    columns > 1 << 20 ||
    ![1, 2, 4, 8, 16].includes(bitsPerComponent)
  ) {
    return null;
  }
  const rowBytes = Math.floor((colors * bitsPerComponent * columns + 7) / 8);
  const pixelBytes = Math.floor((colors * bitsPerComponent + 7) / 8);
  if (rowBytes > PDF_MAX_STREAM_BYTES) return null;

  if (predictor === 2) {
    if (bitsPerComponent !== 8 && bitsPerComponent !== 16) return null;
    const out = data.slice();
    for (let row = 0; row < out.length; row += rowBytes) {
      const end = Math.min(row + rowBytes, out.length);
      if (bitsPerComponent === 8) {
        for (let i = row + colors; i < end; i += 1) {
          out[i] = ((out[i] ?? 0) + (out[i - colors] ?? 0)) & 0xff;
        }
      } else {
        for (let i = row + colors * 2; i + 1 < end; i += 2) {
          const j = i - colors * 2;
          const value =
            ((out[i] ?? 0) * 256 +
              (out[i + 1] ?? 0) +
              (out[j] ?? 0) * 256 +
              (out[j + 1] ?? 0)) &
            0xffff;
          out[i] = value >> 8;
          out[i + 1] = value & 0xff;
        }
      }
    }
    return out;
  }
  if (predictor < 10) return null;

  const out: number[] = [];
  let previous = new Uint8Array(rowBytes);
  for (let at = 0; at < data.length; at += rowBytes + 1) {
    const type = data[at] ?? 0;
    const length = Math.min(rowBytes, data.length - at - 1);
    const row = new Uint8Array(rowBytes);
    for (let i = 0; i < length; i += 1) {
      const left = i >= pixelBytes ? (row[i - pixelBytes] ?? 0) : 0;
      const up = previous[i] ?? 0;
      const upLeft = i >= pixelBytes ? (previous[i - pixelBytes] ?? 0) : 0;
      let guess = 0;
      if (type === 1) guess = left;
      else if (type === 2) guess = up;
      else if (type === 3) guess = (left + up) >> 1;
      else if (type === 4) {
        const p = left + up - upLeft;
        const pa = Math.abs(p - left);
        const pb = Math.abs(p - up);
        const pc = Math.abs(p - upLeft);
        guess = pa <= pb && pa <= pc ? left : pb <= pc ? up : upLeft;
      }
      row[i] = ((data[at + 1 + i] ?? 0) + guess) & 0xff;
    }
    for (let i = 0; i < length; i += 1) out.push(row[i] ?? 0);
    previous = row;
  }
  return Uint8Array.from(out);
}

// ---------------------------------------------------------------------------
// Fonts and CMaps
// ---------------------------------------------------------------------------

export interface CodeRange {
  readonly length: number;
  readonly low: number;
  readonly high: number;
}

interface CMap {
  readonly unicode: Map<number, string>;
  readonly codeSpace: CodeRange[];
}

function codeOf(bytes: Uint8Array, start = 0, length?: number): number {
  let value = 0;
  const end = Math.min(bytes.length, start + (length ?? bytes.length));
  for (let i = start; i < end; i += 1) {
    value = value * 256 + (bytes[i] ?? 0);
  }
  return value;
}

export function utf16Units(bytes: Uint8Array): number[] {
  if (bytes.length === 1) return [bytes[0] ?? 0];
  const out: number[] = [];
  for (let i = 0; i + 1 < bytes.length; i += 2) {
    out.push((bytes[i] ?? 0) * 256 + (bytes[i + 1] ?? 0));
  }
  return out;
}

function parseCMap(data: Uint8Array): CMap {
  const unicode = new Map<number, string>();
  const codeSpace: CodeRange[] = [];
  const reader = new PdfReader(data, 0, false);
  const operands: PdfValue[] = [];

  const target = (value: PdfValue | undefined): string | null => {
    if (isPdfStr(value)) return unitsToString(utf16Units(value.bytes));
    if (isPdfName(value)) return glyphText(value.value);
    return null;
  };

  const put = (code: number, text: string | null): void => {
    if (text !== null && unicode.size < PDF_MAX_MAP_ENTRIES) {
      unicode.set(code, text);
    }
  };

  for (;;) {
    const value = reader.readObject();
    if (value === PDF_END_KEYWORD) break;
    if (!isPdfKeyword(value)) {
      if (operands.length < PDF_MAX_MAP_ENTRIES) operands.push(value);
      continue;
    }
    if (value.value === "endcodespacerange") {
      for (let i = 0; i + 1 < operands.length; i += 2) {
        const low = operands[i];
        const high = operands[i + 1];
        if (
          isPdfStr(low) &&
          isPdfStr(high) &&
          low.bytes.length > 0 &&
          low.bytes.length <= 4 &&
          codeSpace.length < 256
        ) {
          codeSpace.push({
            length: low.bytes.length,
            low: codeOf(low.bytes),
            high: codeOf(high.bytes),
          });
        }
      }
    } else if (value.value === "endbfchar") {
      for (let i = 0; i + 1 < operands.length; i += 2) {
        const source = operands[i];
        if (isPdfStr(source)) {
          put(codeOf(source.bytes), target(operands[i + 1]));
        }
      }
    } else if (value.value === "endbfrange") {
      for (let i = 0; i + 2 < operands.length; i += 3) {
        const low = operands[i];
        const high = operands[i + 1];
        const destination = operands[i + 2];
        if (!isPdfStr(low) || !isPdfStr(high)) continue;
        const first = codeOf(low.bytes);
        const count = Math.min(codeOf(high.bytes) - first + 1, 65536);
        if (isPdfArray(destination)) {
          for (let k = 0; k < count && k < destination.length; k += 1) {
            put(first + k, target(destination[k]));
          }
        } else if (isPdfStr(destination)) {
          const units = utf16Units(destination.bytes);
          if (units.length === 0) continue;
          const last = units[units.length - 1] ?? 0;
          for (let k = 0; k < count; k += 1) {
            if (unicode.size >= PDF_MAX_MAP_ENTRIES) break;
            units[units.length - 1] = (last + k) & 0xffff;
            put(first + k, String.fromCharCode(...units));
          }
        }
      }
    }
    operands.length = 0;
  }

  return { unicode, codeSpace };
}

function unitsToString(units: readonly number[]): string {
  return String.fromCharCode(...units);
}

export class PdfFont {
  static readonly fallback = new PdfFont({
    composite: false,
    table: STANDARD_ENCODING,
  });

  readonly composite: boolean;
  readonly toUnicode: Map<number, string> | null;
  readonly table: readonly (string | null)[];
  readonly widths: Map<number, number>;
  readonly widthRanges: readonly { readonly first: number; readonly last: number; readonly width: number }[];
  readonly codeSpace: readonly CodeRange[];
  readonly defaultWidth: number;
  readonly widthScale: number;

  constructor(options: {
    readonly composite: boolean;
    readonly toUnicode?: Map<number, string> | null;
    readonly table?: readonly (string | null)[];
    readonly widths?: Map<number, number>;
    readonly widthRanges?: readonly { readonly first: number; readonly last: number; readonly width: number }[];
    readonly codeSpace?: readonly CodeRange[];
    readonly defaultWidth?: number;
    readonly widthScale?: number;
  }) {
    this.composite = options.composite;
    this.toUnicode = options.toUnicode ?? null;
    this.table = options.table ?? [];
    this.widths = options.widths ?? new Map<number, number>();
    this.widthRanges = options.widthRanges ?? [];
    this.codeSpace = options.codeSpace ?? [];
    this.defaultWidth = options.defaultWidth ?? 500;
    this.widthScale = options.widthScale ?? 1;
  }

  private widthOf(code: number): number {
    const listed = this.widths.get(code);
    if (listed !== undefined) return listed * this.widthScale;
    for (const range of this.widthRanges) {
      if (code >= range.first && code <= range.last) {
        return range.width * this.widthScale;
      }
    }
    return this.defaultWidth;
  }

  private codeLength(bytes: Uint8Array, at: number): number {
    let value = 0;
    for (let length = 1; length <= 4 && at + length <= bytes.length; length += 1) {
      value = value * 256 + (bytes[at + length - 1] ?? 0);
      for (const range of this.codeSpace) {
        if (range.length === length && value >= range.low && value <= range.high) {
          return length;
        }
      }
    }
    return 2;
  }

  glyphs(
    bytes: Uint8Array,
    emit: (text: string | null, width: number, wordSpace: boolean) => void,
  ): void {
    if (!this.composite) {
      for (const code of bytes) {
        emit(
          this.toUnicode?.get(code) ?? this.table[code] ?? null,
          this.widthOf(code),
          code === 32,
        );
      }
      return;
    }
    let at = 0;
    while (at < bytes.length) {
      const length = this.codeSpace.length === 0 ? 2 : this.codeLength(bytes, at);
      const code = codeOf(bytes, at, length);
      at += length;
      emit(this.toUnicode?.get(code) ?? null, this.widthOf(code), length === 1 && code === 32);
    }
  }
}

function namedEncoding(name: string | null): readonly (string | null)[] | null {
  if (name === "WinAnsiEncoding") return WIN_ANSI_ENCODING;
  if (name === "MacRomanEncoding") return MAC_ROMAN_ENCODING;
  if (name === "StandardEncoding") return STANDARD_ENCODING;
  return null;
}

export interface PdfContext {
  resolve(value: PdfValue | undefined): PdfValue;
  dictOf(value: PdfValue | undefined): PdfDict | null;
  arrayOf(value: PdfValue | undefined): readonly PdfValue[] | null;
  nameOf(value: PdfValue | undefined): string | null;
  intOf(value: PdfValue | undefined): number | null;
  doubleOf(value: PdfValue | undefined): number | null;
  decode(stream: PdfStream): Uint8Array | null;
  font(reference: PdfValue | undefined): PdfFont;
  countInterpreted(length: number): void;
}

export function buildPdfFont(doc: PdfContext, dict: PdfDict): PdfFont {
  const subtype = doc.nameOf(dict.get("Subtype"));
  const unicodeStream = doc.resolve(dict.get("ToUnicode"));
  const unicodeData = isPdfStream(unicodeStream) ? doc.decode(unicodeStream) : null;
  const cmap = unicodeData !== null ? parseCMap(unicodeData) : null;
  const toUnicode = cmap !== null && cmap.unicode.size > 0 ? cmap.unicode : null;
  const encoding = doc.resolve(dict.get("Encoding"));

  if (subtype === "Type0") {
    let codeSpace: readonly CodeRange[] = [];
    if (isPdfStream(encoding)) {
      const data = doc.decode(encoding);
      if (data !== null) codeSpace = parseCMap(data).codeSpace;
    } else if (!isPdfName(encoding) || !encoding.value.startsWith("Identity")) {
      codeSpace = cmap?.codeSpace ?? [];
    }
    const descendants = doc.arrayOf(dict.get("DescendantFonts"));
    const descendant =
      descendants !== null && descendants.length > 0 ? doc.dictOf(descendants[0]) : null;
    const widths = new Map<number, number>();
    const ranges: { readonly first: number; readonly last: number; readonly width: number }[] = [];
    const listed = doc.arrayOf(descendant?.get("W")) ?? [];
    let i = 0;
    while (i + 1 < listed.length && widths.size < PDF_MAX_MAP_ENTRIES) {
      const first = doc.intOf(listed[i]);
      const second = doc.resolve(listed[i + 1]);
      if (isPdfArray(second)) {
        for (let k = 0; k < second.length; k += 1) {
          const width = doc.doubleOf(second[k]);
          if (first !== null && width !== null) widths.set(first + k, width);
        }
        i += 2;
      } else {
        const last = doc.intOf(second);
        const width = i + 2 < listed.length ? doc.doubleOf(listed[i + 2]) : null;
        if (first !== null && last !== null && width !== null) {
          ranges.push({ first, last, width });
        }
        i += 3;
      }
    }
    return new PdfFont({
      composite: true,
      toUnicode,
      codeSpace,
      widths,
      widthRanges: ranges,
      defaultWidth: doc.doubleOf(descendant?.get("DW")) ?? 1000,
    });
  }

  const baseFont = (doc.nameOf(dict.get("BaseFont")) ?? "").split("+").pop() ?? "";
  const pictorial = baseFont === "Symbol" || baseFont === "ZapfDingbats";
  let table: readonly (string | null)[] = pictorial
    ? []
    : subtype === "TrueType"
      ? WIN_ANSI_ENCODING
      : STANDARD_ENCODING;

  if (isPdfName(encoding)) {
    table = namedEncoding(encoding.value) ?? table;
  } else if (isPdfDict(encoding)) {
    const base =
      namedEncoding(doc.nameOf(encoding.get("BaseEncoding"))) ??
      (pictorial ? [] : STANDARD_ENCODING);
    const changed = Array.from({ length: 256 }, (_, idx) => base[idx] ?? null);
    let code = 0;
    for (const item of doc.arrayOf(encoding.get("Differences")) ?? []) {
      const value = doc.resolve(item);
      if (typeof value === "number" && Number.isInteger(value)) {
        code = value;
      } else if (isPdfName(value)) {
        if (code >= 0 && code < 256) changed[code] = glyphText(value.value);
        code += 1;
      }
    }
    table = changed;
  }

  const widths = new Map<number, number>();
  const firstChar = doc.intOf(dict.get("FirstChar")) ?? 0;
  const listed = doc.arrayOf(dict.get("Widths")) ?? [];
  for (let i = 0; i < listed.length && i < 256; i += 1) {
    const width = doc.doubleOf(listed[i]);
    if (width !== null) widths.set(firstChar + i, width);
  }
  let scale = 1.0;
  if (subtype === "Type3") {
    const matrix = doc.arrayOf(dict.get("FontMatrix"));
    const across =
      matrix !== null && matrix.length > 0 ? doc.doubleOf(matrix[0]) : null;
    if (across !== null) scale = Math.abs(across) * 1000;
  }

  return new PdfFont({
    composite: false,
    toUnicode,
    table,
    widths,
    widthScale: scale,
  });
}

// ---------------------------------------------------------------------------
// Content Stream Interpreter
// ---------------------------------------------------------------------------

class Matrix {
  static readonly identity = new Matrix(1, 0, 0, 1, 0, 0);
  readonly a: number;
  readonly b: number;
  readonly c: number;
  readonly d: number;
  readonly e: number;
  readonly f: number;

  constructor(a: number, b: number, c: number, d: number, e: number, f: number) {
    this.a = a;
    this.b = b;
    this.c = c;
    this.d = d;
    this.e = e;
    this.f = f;
  }

  mul(m: Matrix): Matrix {
    return new Matrix(
      this.a * m.a + this.b * m.c,
      this.a * m.b + this.b * m.d,
      this.c * m.a + this.d * m.c,
      this.c * m.b + this.d * m.d,
      this.e * m.a + this.f * m.c + this.e,
      this.e * m.b + this.f * m.d + this.f,
    );
  }

  moved(x: number, y: number): Matrix {
    return new Matrix(1, 0, 0, 1, x, y).mul(this);
  }
}

class GraphicsState {
  ctm: Matrix = Matrix.identity;
  font: PdfFont | null = null;
  size = 0;
  charSpace = 0;
  wordSpace = 0;
  horizontal = 1;
  leading = 0;
  rise = 0;

  copy(): GraphicsState {
    const next = new GraphicsState();
    next.ctm = this.ctm;
    next.font = this.font;
    next.size = this.size;
    next.charSpace = this.charSpace;
    next.wordSpace = this.wordSpace;
    next.horizontal = this.horizontal;
    next.leading = this.leading;
    next.rise = this.rise;
    return next;
  }
}

export interface PdfLine {
  readonly text: string;
  readonly y: number;
  readonly startX: number;
  readonly endX: number;
}

const SPACES_RE = /[\s\u00a0]+/g;

function stripControlChars(raw: string): string {
  let out = "";
  for (let i = 0; i < raw.length; i += 1) {
    const c = raw.charCodeAt(i);
    if (
      (c >= 0 && c <= 0x08) ||
      (c >= 0x0e && c <= 0x1f) ||
      (c >= 0x7f && c <= 0x84) ||
      (c >= 0x86 && c <= 0x9f) ||
      c === 0xfffd
    ) {
      continue;
    }
    out += raw.charAt(i);
  }
  return out;
}

function cleanLine(raw: string): string {
  let text = stripControlChars(expandLigatures(raw)).trim();
  if (text.endsWith("\u00ad")) {
    text = `${text.slice(0, -1)}-`;
  }
  return text.replace(/\u00ad/g, "").replace(SPACES_RE, " ").trim();
}

class TextCollector {
  private readonly lines: PdfLine[] = [];
  private text: string[] = [];
  private open = false;
  private endsWithSpace = false;
  private y = 0;
  private size = 0;
  private startX = 0;
  private endX = 0;
  spaceBefore = false;

  add(text: string, x0: number, x1: number, y: number, size: number): void {
    if (this.open && Math.abs(y - this.y) < 0.5 * Math.max(size, this.size)) {
      if (
        (this.spaceBefore || x0 - this.endX > 0.15 * size) &&
        !this.endsWithSpace &&
        !/^[\s\u00a0]/.test(text)
      ) {
        this.text.push(" ");
      }
      this.startX = Math.min(this.startX, x0);
    } else {
      this.close();
      this.open = true;
      this.startX = x0;
    }
    this.text.push(text);
    this.endsWithSpace = text.endsWith(" ") || text.endsWith("\u00a0");
    this.y = y;
    this.size = size;
    this.endX = x1;
    this.spaceBefore = false;
  }

  private close(): void {
    if (!this.open) return;
    const cleaned = cleanLine(this.text.join(""));
    if (cleaned.length > 0) {
      this.lines.push({ text: cleaned, y: this.y, startX: this.startX, endX: this.endX });
    }
    this.text.length = 0;
    this.open = false;
    this.endsWithSpace = false;
  }

  finish(): PdfLine[] {
    this.close();
    return this.lines;
  }
}

export class PdfContentInterpreter {
  readonly collector = new TextCollector();
  private readonly doc: PdfContext;
  drawsImage = false;
  damaged = false;

  constructor(doc: PdfContext) {
    this.doc = doc;
  }

  run(
    content: Uint8Array,
    resources: PdfDict | null,
    initial: GraphicsState = new GraphicsState(),
    depth = 0,
  ): void {
    this.doc.countInterpreted(content.length);
    const reader = new PdfReader(content, 0, false);
    const saved: GraphicsState[] = [];
    const operands: PdfValue[] = [];
    let state = initial;
    let textMatrix = Matrix.identity;
    let lineMatrix = Matrix.identity;

    const numbers = (count: number): number[] | null => {
      if (operands.length < count) return null;
      const out: number[] = [];
      for (const value of operands.slice(operands.length - count)) {
        if (typeof value !== "number") return null;
        out.push(value);
      }
      return out;
    };

    const number = (): number | null => numbers(1)?.[0] ?? null;

    const nextLine = (x: number, y: number): void => {
      lineMatrix = lineMatrix.moved(x, y);
      textMatrix = lineMatrix;
    };

    const show = (value: PdfValue | undefined): void => {
      if (!isPdfStr(value)) return;
      const buffer: string[] = [];
      let advance = 0;
      (state.font ?? PdfFont.fallback).glyphs(value.bytes, (text, width, space) => {
        advance +=
          ((width / 1000) * state.size +
            state.charSpace +
            (space ? state.wordSpace : 0)) *
          state.horizontal;
        if (text !== null) buffer.push(text);
      });
      const before = textMatrix.mul(state.ctm);
      textMatrix = textMatrix.moved(advance, 0);
      const after = textMatrix.mul(state.ctm);
      if (buffer.length === 0) return;

      let ux = before.a;
      let uy = before.b;
      const length = Math.sqrt(ux * ux + uy * uy);
      if (length > 0) {
        ux /= length;
        uy /= length;
      } else {
        ux = 1;
        uy = 0;
      }
      const x0 = before.c * state.rise + before.e;
      const y0 = before.d * state.rise + before.f;
      const x1 = after.c * state.rise + after.e;
      const y1 = after.d * state.rise + after.f;
      let size = Math.abs(state.size) * Math.sqrt(before.c * before.c + before.d * before.d);
      if (!(size > 0)) size = 1;
      this.collector.add(
        buffer.join(""),
        x0 * ux + y0 * uy,
        x1 * ux + y1 * uy,
        y0 * ux - x0 * uy,
        size,
      );
    };

    for (;;) {
      const value = reader.readObject();
      if (value === PDF_END_KEYWORD) break;
      if (!isPdfKeyword(value)) {
        if (operands.length >= 100) operands.length = 0;
        operands.push(value);
        continue;
      }
      const op = value.value;
      if (op === "q") {
        if (saved.length < 512) saved.push(state.copy());
      } else if (op === "Q") {
        const popped = saved.pop();
        if (popped !== undefined) state = popped;
      } else if (op === "cm") {
        const m = numbers(6);
        if (m !== null) {
          state.ctm = new Matrix(
            m[0] ?? 1,
            m[1] ?? 0,
            m[2] ?? 0,
            m[3] ?? 1,
            m[4] ?? 0,
            m[5] ?? 0,
          ).mul(state.ctm);
        }
      } else if (op === "BT") {
        textMatrix = Matrix.identity;
        lineMatrix = Matrix.identity;
      } else if (op === "Tf") {
        if (operands.length >= 2) {
          const name = operands[operands.length - 2];
          const size = number();
          if (isPdfName(name) && size !== null) {
            const fonts = this.doc.dictOf(resources?.get("Font"));
            state.font = this.doc.font(fonts?.get(name.value));
            state.size = size;
          }
        }
      } else if (op === "Tm") {
        const m = numbers(6);
        if (m !== null) {
          lineMatrix = new Matrix(
            m[0] ?? 1,
            m[1] ?? 0,
            m[2] ?? 0,
            m[3] ?? 1,
            m[4] ?? 0,
            m[5] ?? 0,
          );
          textMatrix = lineMatrix;
        }
      } else if (op === "Td") {
        const m = numbers(2);
        if (m !== null) nextLine(m[0] ?? 0, m[1] ?? 0);
      } else if (op === "TD") {
        const m = numbers(2);
        if (m !== null) {
          state.leading = -(m[1] ?? 0);
          nextLine(m[0] ?? 0, m[1] ?? 0);
        }
      } else if (op === "T*") {
        nextLine(0, -state.leading);
      } else if (op === "TL") {
        state.leading = number() ?? state.leading;
      } else if (op === "Tc") {
        state.charSpace = number() ?? state.charSpace;
      } else if (op === "Tw") {
        state.wordSpace = number() ?? state.wordSpace;
      } else if (op === "Tz") {
        const scale = number();
        if (scale !== null) state.horizontal = scale / 100;
      } else if (op === "Ts") {
        state.rise = number() ?? state.rise;
      } else if (op === "Tj") {
        show(operands[operands.length - 1]);
      } else if (op === "'") {
        nextLine(0, -state.leading);
        show(operands[operands.length - 1]);
      } else if (op === '"') {
        if (operands.length >= 3) {
          const wordSpace = operands[operands.length - 3];
          const charSpace = operands[operands.length - 2];
          if (typeof wordSpace === "number" && typeof charSpace === "number") {
            state.wordSpace = wordSpace;
            state.charSpace = charSpace;
            nextLine(0, -state.leading);
            show(operands[operands.length - 1]);
          }
        }
      } else if (op === "TJ") {
        const parts = operands[operands.length - 1];
        if (isPdfArray(parts)) {
          for (const part of parts) {
            if (typeof part === "number") {
              textMatrix = textMatrix.moved(
                (-part / 1000) * state.size * state.horizontal,
                0,
              );
              if (part <= -200) this.collector.spaceBefore = true;
            } else {
              show(part);
            }
          }
        }
      } else if (op === "Do") {
        const name = operands[operands.length - 1];
        if (isPdfName(name)) this.draw(name.value, resources, state, depth);
      } else if (op === "BI") {
        this.skipInlineImage(reader);
        this.drawsImage = true;
      }
      operands.length = 0;
    }
  }

  private draw(
    name: string,
    resources: PdfDict | null,
    state: GraphicsState,
    depth: number,
  ): void {
    const objects = this.doc.dictOf(resources?.get("XObject"));
    const stream = this.doc.resolve(objects?.get(name));
    if (!isPdfStream(stream)) return;
    const subtype = this.doc.nameOf(stream.dict.get("Subtype"));
    if (subtype === "Image") {
      this.drawsImage = true;
      return;
    }
    if (subtype !== "Form") return;
    if (depth >= PDF_MAX_FORM_DEPTH) throwInvalidPdf();
    const content = this.doc.decode(stream);
    if (content === null) {
      this.damaged = true;
      return;
    }
    const inner = state.copy();
    const matrix = this.doc.arrayOf(stream.dict.get("Matrix"));
    if (matrix !== null && matrix.length >= 6) {
      const m = matrix.map((v) => this.doc.doubleOf(v) ?? 0);
      inner.ctm = new Matrix(
        m[0] ?? 1,
        m[1] ?? 0,
        m[2] ?? 0,
        m[3] ?? 1,
        m[4] ?? 0,
        m[5] ?? 0,
      ).mul(state.ctm);
    }
    this.run(content, this.doc.dictOf(stream.dict.get("Resources")) ?? resources, inner, depth + 1);
  }

  private skipInlineImage(reader: PdfReader): void {
    const parameters = new Map<string, PdfValue>();
    for (;;) {
      const value = reader.readObject();
      if (value === PDF_END_KEYWORD) return;
      if (isPdfKeyword(value)) {
        if (value.value === "ID") break;
        continue;
      }
      if (isPdfName(value)) parameters.set(value.value, reader.readObject());
    }
    const data = reader.data;
    if (reader.pos < data.length && isPdfSpace(data[reader.pos] ?? 0)) {
      const wasReturn = data[reader.pos] === 0x0d;
      reader.pos += 1;
      if (wasReturn && reader.pos < data.length && data[reader.pos] === 0x0a) reader.pos += 1;
    }

    const either = (longKey: string, shortKey: string): PdfValue | undefined =>
      parameters.get(longKey) ?? parameters.get(shortKey);
    if (either("Filter", "F") === undefined) {
      const width = either("Width", "W");
      const height = either("Height", "H");
      const mask = either("ImageMask", "IM") === true;
      const bits = mask ? 1 : either("BitsPerComponent", "BPC");
      const space = either("ColorSpace", "CS");
      const spaceName = isPdfName(space) ? space.value : null;
      const colors = mask
        ? 1
        : spaceName === "DeviceGray" || spaceName === "G"
          ? 1
          : spaceName === "DeviceRGB" || spaceName === "RGB"
            ? 3
            : spaceName === "DeviceCMYK" || spaceName === "CMYK"
              ? 4
              : null;
      if (
        typeof width === "number" &&
        Number.isInteger(width) &&
        typeof height === "number" &&
        Number.isInteger(height) &&
        typeof bits === "number" &&
        Number.isInteger(bits) &&
        colors !== null
      ) {
        const length = Math.floor((width * colors * bits + 7) / 8) * height;
        if (length >= 0 && reader.pos + length <= data.length) {
          const after = new PdfReader(data, reader.pos + length, false);
          if (after.matchKeyword("EI")) {
            reader.pos = after.pos;
            return;
          }
        }
      }
    }

    const readsAsContent = (from: number): boolean => {
      for (let i = from; i < from + 6 && i < data.length; i += 1) {
        const c = data[i] ?? 0;
        if (!isPdfSpace(c) && (c < 0x20 || c > 0x7e)) return false;
      }
      return true;
    };

    for (let i = reader.pos; i + 1 < data.length; i += 1) {
      if (
        data[i] === 0x45 &&
        data[i + 1] === 0x49 &&
        (i === reader.pos || isPdfSpace(data[i - 1] ?? 0)) &&
        (i + 2 >= data.length || !isPdfRegular(data[i + 2] ?? 0)) &&
        readsAsContent(i + 2)
      ) {
        reader.pos = i + 2;
        return;
      }
    }
    reader.pos = data.length;
  }
}

export function decodePdfTextString(value: PdfValue | undefined): string | null {
  if (!isPdfStr(value)) return null;
  const b = value.bytes;
  let raw: string;
  if (b.length >= 2 && b[0] === 0xfe && b[1] === 0xff) {
    raw = unitsToString(utf16Units(b.subarray(2)));
  } else if (b.length >= 3 && b[0] === 0xef && b[1] === 0xbb && b[2] === 0xbf) {
    raw = new TextDecoder("utf-8", { fatal: false }).decode(b.subarray(3));
  } else {
    const chars: string[] = [];
    for (const c of b) chars.push(String.fromCharCode(pdfDocCodePoint(c)));
    raw = chars.join("");
  }
  const cleaned = stripControlChars(expandLigatures(raw)).replace(SPACES_RE, " ").trim();
  return cleaned.length === 0 ? null : cleaned;
}
