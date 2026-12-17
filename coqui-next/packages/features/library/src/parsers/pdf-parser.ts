import { LibraryWording } from "../wording.ts";
import {
  ImportFailure,
  type PlainTextBlockNode,
  type PlainTextChapterAst,
  type PlainTextDocumentAst,
} from "./document-ast.ts";
import {
  PDF_MAX_INTERPRETED_BYTES,
  PDF_MAX_MAP_ENTRIES,
  PDF_MAX_STREAM_BYTES,
  PDF_MAX_TOTAL_BYTES,
  PdfContentInterpreter,
  PdfFont,
  type PdfContext,
  type PdfDict,
  type PdfLine,
  PdfReader,
  type PdfStream,
  type PdfValue,
  buildPdfFont,
  decodeAscii85,
  decodeAsciiHex,
  decodeFlate,
  decodeLzw,
  decodePdfTextString,
  decodeRunLength,
  indexOfWord,
  isPdfArray,
  isPdfDict,
  isPdfDigit,
  isPdfKeyword,
  isPdfName,
  isPdfRef,
  isPdfRegular,
  isPdfSpace,
  isPdfStream,
  matchesAt,
  throwInvalidPdf,
  unpredict,
} from "./pdf-content.ts";
import { deriveBookTitleFromFileName, parsePlainTextParagraphs } from "./text-parser.ts";

const PDF_MAX_PAGE_TREE_DEPTH = 64;
const PDF_MAX_NAME_TREE_DEPTH = 32;
const PDF_MAX_REF_CHAIN = 32;
const PDF_MAX_PAGES = 20_000;
const PDF_MAX_XREF_SECTIONS = 512;
const PDF_MAX_XREF_ENTRIES = 2_000_000;
const PDF_MAX_OBJECTS_PER_STREAM = 100_000;
const PDF_MAX_OUTLINE_ITEMS = 10_000;

type XrefEntry =
  | { readonly kind: 0 }
  | { readonly kind: 1; readonly position: number }
  | { readonly kind: 2; readonly position: number; readonly index: number };

interface ObjectStream {
  readonly data: Uint8Array;
  readonly first: number;
  readonly entries: readonly { readonly number: number; readonly offset: number }[];
}

interface PageNode {
  readonly number: number | null;
  readonly dict: PdfDict;
  readonly resources: PdfDict | null;
}

class PdfDocument implements PdfContext {
  private readonly xref = new Map<number, XrefEntry>();
  readonly trailer: PdfDict = new Map();
  private readonly cache = new Map<number, PdfValue>();
  private readonly loading = new Set<number>();
  private readonly objectStreams = new Map<number, ObjectStream | null>();
  private readonly fonts = new Map<object | number, PdfFont>();
  private readonly bytes: Uint8Array;
  private decodedTotal = 0;
  private interpretedTotal = 0;

  constructor(bytes: Uint8Array) {
    this.bytes = bytes;
  }

  load(): void {
    const read = this.readCrossReference();
    if (read) {
      this.checkEncryption();
      if (this.dictOf(this.trailer.get("Root")) !== null) return;
    }
    this.rebuild();
    if (this.dictOf(this.trailer.get("Root")) === null) throwInvalidPdf();
  }

  private checkEncryption(): void {
    if (this.trailer.get("Encrypt") !== undefined) {
      throw new ImportFailure(LibraryWording.errorProtectedPdf, true);
    }
  }

  private readCrossReference(): boolean {
    try {
      let at = this.bytes.length - 9;
      while (at >= 0 && !matchesAt(this.bytes, at, "startxref")) at -= 1;
      if (at < 0) return false;
      let next = new PdfReader(this.bytes, at + 9).readUnsigned();
      const visited = new Set<number>();
      while (next !== null) {
        if (visited.has(next) || visited.size >= PDF_MAX_XREF_SECTIONS) break;
        visited.add(next);
        const section = this.readSection(next);
        if (section === null) return false;
        for (const [k, v] of section.entries) {
          if (!this.xref.has(k)) this.xref.set(k, v);
        }
        for (const [k, v] of section.trailer) {
          if (!this.trailer.has(k)) this.trailer.set(k, v);
        }
        const previous = section.trailer.get("Prev");
        next = typeof previous === "number" && Number.isInteger(previous) ? previous : null;
      }
      if (this.xref.size === 0 || this.trailer.get("Root") === undefined) return false;
      for (const [number, entry] of this.xref) {
        if (entry.kind === 1 && !this.isObjectAt(entry.position, number)) {
          return false;
        }
      }
      return true;
    } catch (err: unknown) {
      if (err instanceof ImportFailure) throw err;
      return false;
    }
  }

  private isObjectAt(offset: number, number: number): boolean {
    if (offset < 0 || offset >= this.bytes.length) return false;
    const reader = new PdfReader(this.bytes, offset);
    return (
      reader.readUnsigned() === number &&
      reader.readUnsigned() !== null &&
      reader.matchKeyword("obj")
    );
  }

  private readSection(
    offset: number,
    hybrid = false,
  ): { readonly entries: Map<number, XrefEntry>; readonly trailer: PdfDict } | null {
    if (offset < 0 || offset >= this.bytes.length) return null;
    const reader = new PdfReader(this.bytes, offset);
    const entries = new Map<number, XrefEntry>();
    if (!hybrid && reader.matchKeyword("xref")) {
      let firstSubsection = true;
      while (!reader.matchKeyword("trailer")) {
        const listedStart = reader.readUnsigned();
        const count = reader.readUnsigned();
        if (listedStart === null || count === null || count > PDF_MAX_XREF_ENTRIES) {
          return null;
        }
        let start = listedStart;
        for (let i = 0; i < count; i += 1) {
          const position = reader.readUnsigned();
          const generation = reader.readUnsigned();
          const kind = reader.readRegular();
          if (position === null || generation === null || kind.length === 0) return null;
          if (
            i === 0 &&
            firstSubsection &&
            start === 1 &&
            kind === "f" &&
            generation === 65535
          ) {
            start = 0;
          }
          entries.set(
            start + i,
            kind === "n" && position > 0 ? { kind: 1, position } : { kind: 0 },
          );
        }
        firstSubsection = false;
        if (entries.size > PDF_MAX_XREF_ENTRIES) return null;
      }
      const dict = reader.readObject();
      if (!isPdfDict(dict)) return null;
      const extra = dict.get("XRefStm");
      if (typeof extra === "number" && Number.isInteger(extra)) {
        const stream = this.readSection(extra, true);
        if (stream !== null) {
          for (const [number, entry] of stream.entries) {
            const listed = entries.get(number);
            if (listed === undefined || listed.kind === 0) entries.set(number, entry);
          }
        }
      }
      return { entries, trailer: dict };
    }

    const parsed = this.parseObjectAt(offset);
    const stream = parsed?.value;
    if (!isPdfStream(stream) || this.nameOf(stream.dict.get("Type")) !== "XRef") {
      return null;
    }
    const data = this.decode(stream);
    const widths = stream.dict.get("W");
    const size = stream.dict.get("Size");
    if (
      data === null ||
      !isPdfArray(widths) ||
      widths.length < 3 ||
      typeof size !== "number" ||
      !Number.isInteger(size)
    ) {
      return null;
    }
    const w = widths.slice(0, 3).map((v) => (typeof v === "number" && Number.isInteger(v) ? v : -1));
    if (w.some((v) => v < 0 || v > 8)) return null;
    const w0 = w[0] ?? -1;
    const w1 = w[1] ?? -1;
    const w2 = w[2] ?? -1;
    const rowLength = w0 + w1 + w2;
    if (rowLength <= 0) return null;

    const rawIndex = stream.dict.get("Index");
    const index: readonly PdfValue[] = isPdfArray(rawIndex) ? rawIndex : [0, size];
    let at = 0;
    const readField = (width: number): number => {
      let value = 0;
      for (let i = 0; i < width; i += 1) {
        value = value * 256 + (data[at] ?? 0);
        at += 1;
      }
      return value;
    };

    for (let pair = 0; pair + 1 < index.length; pair += 2) {
      const start = index[pair];
      const count = index[pair + 1];
      if (
        typeof start !== "number" ||
        !Number.isInteger(start) ||
        typeof count !== "number" ||
        !Number.isInteger(count)
      ) {
        return null;
      }
      for (let i = 0; i < count && at + rowLength <= data.length; i += 1) {
        const kind = w0 === 0 ? 1 : readField(w0);
        const second = readField(w1);
        const third = readField(w2);
        entries.set(
          start + i,
          kind === 1
            ? { kind: 1, position: second }
            : kind === 2
              ? { kind: 2, position: second, index: third }
              : { kind: 0 },
        );
        if (entries.size > PDF_MAX_XREF_ENTRIES) return null;
      }
    }
    return { entries, trailer: stream.dict };
  }

  private rebuild(): void {
    this.xref.clear();
    this.trailer.clear();
    this.cache.clear();
    this.objectStreams.clear();

    const found: { readonly number: number; readonly offset: number }[] = [];
    for (let i = 0; i + 3 <= this.bytes.length; i += 1) {
      if (this.bytes[i] !== 0x6f || !matchesAt(this.bytes, i, "obj")) continue;
      if (i + 3 < this.bytes.length && isPdfRegular(this.bytes[i + 3] ?? 0)) continue;
      let k = i - 1;
      const back = (test: (c: number) => boolean): boolean => {
        const from = k;
        while (k >= 0 && test(this.bytes[k] ?? 0)) k -= 1;
        return k !== from;
      };
      if (!back(isPdfSpace) || !back(isPdfDigit) || !back(isPdfSpace)) continue;
      const numberEnd = k + 1;
      if (!back(isPdfDigit) || numberEnd - (k + 1) > 10) continue;
      if (k >= 0 && isPdfRegular(this.bytes[k] ?? 0)) continue;
      let numStr = "";
      for (let idx = k + 1; idx < numberEnd; idx += 1) {
        numStr += String.fromCharCode(this.bytes[idx] ?? 0);
      }
      const number = Number.parseInt(numStr, 10);
      found.push({ number, offset: k + 1 });
      if (found.length > PDF_MAX_XREF_ENTRIES) throwInvalidPdf();
    }
    for (const object of found) {
      this.xref.set(object.number, { kind: 1, position: object.offset });
    }

    const trailers: { readonly position: number; readonly dict: PdfDict }[] = [];
    let at = indexOfWord(this.bytes, "trailer", 0);
    while (at >= 0) {
      try {
        const dict = new PdfReader(this.bytes, at + 7).readObject();
        if (isPdfDict(dict)) trailers.push({ position: at, dict });
      } catch {
        // Ignore invalid trailer candidate.
      }
      at = indexOfWord(this.bytes, "trailer", at + 7);
    }

    const objStreams: { readonly number: number; readonly offset: number }[] = [];
    for (const object of found) {
      let value: PdfValue;
      try {
        value = this.parseObjectAt(object.offset)?.value ?? null;
      } catch {
        continue;
      }
      if (!isPdfStream(value)) continue;
      const type = value.dict.get("Type");
      if (!isPdfName(type)) continue;
      if (type.value === "XRef" && value.dict.get("Root") !== undefined) {
        trailers.push({ position: object.offset, dict: value.dict });
      } else if (type.value === "ObjStm") {
        objStreams.push(object);
      }
    }

    trailers.sort((a, b) => a.position - b.position);
    for (const t of trailers) {
      for (const key of ["Root", "Info", "Encrypt"]) {
        const val = t.dict.get(key);
        if (val !== undefined) this.trailer.set(key, val);
      }
    }
    this.checkEncryption();

    const definedAt = new Map<number, number>(found.map((o) => [o.number, o.offset]));
    for (const stream of objStreams) {
      const winner = this.xref.get(stream.number);
      if (winner?.kind !== 1 || winner.position !== stream.offset) continue;
      const contents = this.objectStream(stream.number);
      if (contents === null) continue;
      for (let i = 0; i < contents.entries.length; i += 1) {
        const entry = contents.entries[i];
        if (entry === undefined) continue;
        if ((definedAt.get(entry.number) ?? -1) > stream.offset) continue;
        definedAt.set(entry.number, stream.offset);
        this.xref.set(entry.number, { kind: 2, position: stream.number, index: i });
        this.cache.delete(entry.number);
      }
    }
  }

  private parseObjectAt(offset: number): { readonly number: number; readonly value: PdfValue } | null {
    const reader = new PdfReader(this.bytes, offset);
    const number = reader.readUnsigned();
    if (number === null || reader.readUnsigned() === null || !reader.matchKeyword("obj")) {
      return null;
    }
    let value = reader.readObject();
    if (isPdfKeyword(value)) value = null;
    if (isPdfDict(value) && reader.matchKeyword("stream")) {
      let start = reader.pos;
      if (start < this.bytes.length && this.bytes[start] === 0x0d) start += 1;
      if (start < this.bytes.length && this.bytes[start] === 0x0a) start += 1;
      value = { kind: "stream", dict: value, start, decoded: null, unreadable: false };
    }
    return { number, value };
  }

  private loadObject(number: number): PdfValue {
    if (this.cache.has(number)) return this.cache.get(number) ?? null;
    const entry = this.xref.get(number);
    if (entry === undefined || entry.kind === 0) return null;
    if (this.loading.has(number)) return null;
    this.loading.add(number);
    try {
      let value: PdfValue = null;
      if (entry.kind === 1) {
        const parsed = this.parseObjectAt(entry.position);
        if (parsed !== null && parsed.number === number) value = parsed.value;
      } else {
        value = this.loadFromStream(entry, number);
      }
      this.cache.set(number, value);
      return value;
    } finally {
      this.loading.delete(number);
    }
  }

  private objectStream(streamNumber: number): ObjectStream | null {
    if (this.objectStreams.has(streamNumber)) {
      return this.objectStreams.get(streamNumber) ?? null;
    }
    const stream = this.loadObject(streamNumber);
    if (!isPdfStream(stream)) return null;
    const data = this.decode(stream);
    const count = this.intOf(stream.dict.get("N"));
    const first = this.intOf(stream.dict.get("First"));
    let result: ObjectStream | null = null;
    if (
      data !== null &&
      count !== null &&
      first !== null &&
      count >= 0 &&
      count <= PDF_MAX_OBJECTS_PER_STREAM &&
      first >= 0 &&
      first <= data.length
    ) {
      const reader = new PdfReader(data);
      const entries: { readonly number: number; readonly offset: number }[] = [];
      for (let i = 0; i < count; i += 1) {
        const number = reader.readUnsigned();
        const offset = reader.readUnsigned();
        if (number === null || offset === null) break;
        entries.push({ number, offset });
      }
      result = { data, first, entries };
    }
    this.objectStreams.set(streamNumber, result);
    return result;
  }

  private loadFromStream(
    entry: { readonly kind: 2; readonly position: number; readonly index: number },
    number: number,
  ): PdfValue {
    const stream = this.objectStream(entry.position);
    if (stream === null) return null;
    const indexed = stream.entries[entry.index];
    const listed =
      indexed !== undefined && indexed.number === number
        ? indexed
        : stream.entries.find((e) => e.number === number);
    if (listed === undefined) return null;
    const at = stream.first + listed.offset;
    if (at < 0 || at >= stream.data.length) return null;
    const value = new PdfReader(stream.data, at).readObject();
    return isPdfKeyword(value) ? null : value;
  }

  resolve(value: PdfValue | undefined): PdfValue {
    let current: PdfValue = value ?? null;
    for (let i = 0; isPdfRef(current); i += 1) {
      if (i >= PDF_MAX_REF_CHAIN) return null;
      current = this.loadObject(current.number);
    }
    return current;
  }

  dictOf(value: PdfValue | undefined): PdfDict | null {
    const resolved = this.resolve(value);
    if (isPdfDict(resolved)) return resolved;
    if (isPdfStream(resolved)) return resolved.dict;
    return null;
  }

  arrayOf(value: PdfValue | undefined): readonly PdfValue[] | null {
    const resolved = this.resolve(value);
    return isPdfArray(resolved) ? resolved : null;
  }

  nameOf(value: PdfValue | undefined): string | null {
    const resolved = this.resolve(value);
    return isPdfName(resolved) ? resolved.value : null;
  }

  intOf(value: PdfValue | undefined): number | null {
    const resolved = this.resolve(value);
    return typeof resolved === "number" && Number.isFinite(resolved)
      ? Math.trunc(resolved)
      : null;
  }

  doubleOf(value: PdfValue | undefined): number | null {
    const resolved = this.resolve(value);
    return typeof resolved === "number" ? resolved : null;
  }

  private rawBytes(stream: PdfStream): Uint8Array {
    const start = Math.min(stream.start, this.bytes.length);
    const length = this.intOf(stream.dict.get("Length"));
    if (length !== null && length >= 0 && start + length <= this.bytes.length) {
      let after = start + length;
      while (after < this.bytes.length && isPdfSpace(this.bytes[after] ?? 0)) after += 1;
      if (matchesAt(this.bytes, after, "endstream")) {
        return this.bytes.subarray(start, start + length);
      }
    }
    let end = indexOfWord(this.bytes, "endstream", start);
    if (end < 0) end = this.bytes.length;
    if (end > start && this.bytes[end - 1] === 0x0a) end -= 1;
    if (end > start && this.bytes[end - 1] === 0x0d) end -= 1;
    return this.bytes.subarray(start, end);
  }

  decode(stream: PdfStream): Uint8Array | null {
    if (stream.decoded !== null) return stream.decoded;
    if (stream.unreadable) return null;

    const rawFilter = this.resolve(stream.dict.get("Filter"));
    const filters: readonly PdfValue[] = isPdfArray(rawFilter)
      ? rawFilter
      : rawFilter === null
        ? []
        : [rawFilter];
    const rawParms = this.resolve(stream.dict.get("DecodeParms") ?? stream.dict.get("DP"));

    let data: Uint8Array | null = this.rawBytes(stream);
    for (let i = 0; i < filters.length && data !== null; i += 1) {
      const parms = isPdfArray(rawParms)
        ? this.dictOf(rawParms[i])
        : this.dictOf(rawParms);
      const param = (key: string, fallback: number): number =>
        this.intOf(parms?.get(key)) ?? fallback;
      const predicted = (decoded: Uint8Array | null): Uint8Array | null =>
        decoded === null
          ? null
          : unpredict(decoded, {
              predictor: param("Predictor", 1),
              colors: param("Colors", 1),
              bitsPerComponent: param("BitsPerComponent", 8),
              columns: param("Columns", 1),
            });

      const filterName = this.nameOf(filters[i]);
      if (filterName === "FlateDecode" || filterName === "Fl") {
        data = predicted(decodeFlate(data));
      } else if (filterName === "LZWDecode" || filterName === "LZW") {
        data = predicted(decodeLzw(data, param("EarlyChange", 1)));
      } else if (filterName === "ASCIIHexDecode" || filterName === "AHx") {
        data = decodeAsciiHex(data);
      } else if (filterName === "ASCII85Decode" || filterName === "A85") {
        data = decodeAscii85(data);
      } else if (filterName === "RunLengthDecode" || filterName === "RL") {
        data = decodeRunLength(data);
      } else if (filterName === "Crypt") {
        // leave data as-is
      } else {
        data = null;
      }

      if (data !== null && data.length > PDF_MAX_STREAM_BYTES) throwInvalidPdf();
    }

    if (data === null) {
      stream.unreadable = true;
      return null;
    }
    if (data.length > PDF_MAX_STREAM_BYTES) throwInvalidPdf();
    this.decodedTotal += data.length;
    if (this.decodedTotal > PDF_MAX_TOTAL_BYTES) throwInvalidPdf();
    stream.decoded = data;
    return data;
  }

  countInterpreted(length: number): void {
    this.interpretedTotal += Math.max(length, 64);
    if (this.interpretedTotal > PDF_MAX_INTERPRETED_BYTES) throwInvalidPdf();
  }

  pageNodes(): PageNode[] {
    const root = this.dictOf(this.trailer.get("Root"));
    const top = root?.get("Pages");
    if (this.dictOf(top) === null) throwInvalidPdf();
    const out: PageNode[] = [];
    const visited = new Set<number>();

    const walk = (node: PdfValue | undefined, inherited: PdfDict | null, depth: number): void => {
      if (depth > PDF_MAX_PAGE_TREE_DEPTH) throwInvalidPdf();
      if (isPdfRef(node)) {
        if (visited.has(node.number)) return;
        visited.add(node.number);
      }
      const dict = this.dictOf(node);
      if (dict === null) return;
      const resources = this.dictOf(dict.get("Resources")) ?? inherited;
      const type = this.nameOf(dict.get("Type"));
      const kids = this.arrayOf(dict.get("Kids"));
      if (type === "Page" || (kids === null && type !== "Pages")) {
        out.push({ number: isPdfRef(node) ? node.number : null, dict, resources });
        if (out.length > PDF_MAX_PAGES) throwInvalidPdf();
        return;
      }
      for (const kid of kids ?? []) {
        walk(kid, resources, depth + 1);
      }
    };

    walk(top, null, 0);
    return out;
  }

  readPage(node: PageNode): PdfPageData {
    const contents = this.resolve(node.dict.get("Contents"));
    const parts = isPdfArray(contents) ? contents : [contents];
    const chunks: Uint8Array[] = [];
    let totalLen = 0;
    let failed = false;
    for (const part of parts) {
      const stream = this.resolve(part);
      if (!isPdfStream(stream)) continue;
      const data = this.decode(stream);
      if (data === null) {
        failed = true;
        continue;
      }
      totalLen += data.length + 1;
      if (totalLen > PDF_MAX_TOTAL_BYTES) throwInvalidPdf();
      chunks.push(data);
    }
    const joined = new Uint8Array(totalLen);
    let offset = 0;
    for (const chunk of chunks) {
      joined.set(chunk, offset);
      offset += chunk.length;
      joined[offset] = 0x0a;
      offset += 1;
    }

    const interpreter = new PdfContentInterpreter(this);
    interpreter.run(joined, node.resources);
    const lines = interpreter.collector.finish();
    return {
      lines,
      drawsImage: interpreter.drawsImage,
      damaged: failed || interpreter.damaged,
    };
  }

  font(reference: PdfValue | undefined): PdfFont {
    const dict = this.dictOf(reference);
    if (dict === null) return PdfFont.fallback;
    const key: object | number = isPdfRef(reference) ? reference.number : dict;
    const existing = this.fonts.get(key);
    if (existing !== undefined) return existing;
    const built = buildPdfFont(this, dict);
    this.fonts.set(key, built);
    return built;
  }
}

const LETTER_RE = /\p{L}/u;

interface PdfPageData {
  readonly lines: readonly PdfLine[];
  readonly drawsImage: boolean;
  readonly damaged: boolean;
}

function pageHasLetters(page: PdfPageData): boolean {
  return page.lines.some((l) => LETTER_RE.test(l.text));
}

function isPageScanned(page: PdfPageData): boolean {
  return !pageHasLetters(page) && page.drawsImage;
}

const WORD_PREFIX_RE = /^Microsoft Word - /i;
const TITLE_EXTENSION_RE = /\.(?:docx?|pdf|odt|txt)$/i;
const PAGE_NUMBER_RE =
  /^(?:(?:page|p[aá]gina)\s*)?[-–—]?\s*(?:\d{1,6}|(?=[ivxl])(?:xl|l?x{0,3})(?:ix|iv|v?i{0,3}))\s*[-–—]?$/i;
const SENTENCE_END_RE = /[.!?:»"”…]$/;
const BROKEN_WORD_RE = /\p{L}[-‐]$/u;
const LOWER_START_RE = /^\p{Ll}/u;

function extractMetadata(
  doc: PdfDocument,
  fileName: string,
): { readonly title: string; readonly author: string | null } {
  const info = doc.dictOf(doc.trailer.get("Info"));
  let title = decodePdfTextString(doc.resolve(info?.get("Title"))) ?? "";
  title = title.replace(WORD_PREFIX_RE, "").replace(TITLE_EXTENSION_RE, "").trim();
  return {
    title: title.length === 0 ? deriveBookTitleFromFileName(fileName) : title,
    author: decodePdfTextString(doc.resolve(info?.get("Author"))),
  };
}

function extractOutline(
  doc: PdfDocument,
  pages: readonly PageNode[],
): { readonly title: string; readonly page: number }[] {
  const root = doc.dictOf(doc.trailer.get("Root"));
  const pageByObject = new Map<number, number>();
  for (let i = 0; i < pages.length; i += 1) {
    const num = pages[i]?.number ?? null;
    if (num !== null) pageByObject.set(num, i);
  }

  let named: Map<string, PdfValue> | null = null;
  const namedDestinations = (): Map<string, PdfValue> => {
    if (named !== null) return named;
    const out = new Map<string, PdfValue>();
    const rootDests = doc.dictOf(root?.get("Dests"));
    if (rootDests !== null) {
      for (const [k, v] of rootDests) out.set(k, v);
    }
    const visited = new Set<number>();
    const walk = (node: PdfValue | undefined, depth: number): void => {
      if (depth > PDF_MAX_NAME_TREE_DEPTH) throwInvalidPdf();
      if (isPdfRef(node)) {
        if (visited.has(node.number)) return;
        visited.add(node.number);
      }
      const dict = doc.dictOf(node);
      if (dict === null) return;
      const names = doc.arrayOf(dict.get("Names")) ?? [];
      for (let i = 0; i + 1 < names.length; i += 2) {
        const key = decodePdfTextString(doc.resolve(names[i]));
        const destVal = names[i + 1];
        if (key !== null && destVal !== undefined && out.size < PDF_MAX_MAP_ENTRIES && !out.has(key)) {
          out.set(key, destVal);
        }
      }
      for (const kid of doc.arrayOf(dict.get("Kids")) ?? []) {
        walk(kid, depth + 1);
      }
    };
    const namesDict = doc.dictOf(root?.get("Names"));
    walk(namesDict?.get("Dests"), 0);
    named = out;
    return out;
  };

  const pageOf = (destination: PdfValue | undefined, depth: number): number | null => {
    if (depth > 4) return null;
    const value = doc.resolve(destination);
    if (isPdfArray(value) && value.length > 0) {
      const first = value[0];
      if (isPdfRef(first)) return pageByObject.get(first.number) ?? null;
      if (typeof first === "number" && Number.isInteger(first) && first >= 0 && first < pages.length) {
        return first;
      }
      return null;
    }
    if (isPdfDict(value)) return pageOf(value.get("D"), depth + 1);
    const name = isPdfName(value) ? value.value : decodePdfTextString(value);
    if (name === null) return null;
    return pageOf(namedDestinations().get(name), depth + 1);
  };

  const out: { readonly title: string; readonly page: number }[] = [];
  const visited = new Set<number>();
  const outlinesDict = doc.dictOf(root?.get("Outlines"));
  let item: PdfValue | undefined = outlinesDict?.get("First");
  for (let i = 0; item !== undefined && item !== null && i < PDF_MAX_OUTLINE_ITEMS; i += 1) {
    if (isPdfRef(item)) {
      if (visited.has(item.number)) break;
      visited.add(item.number);
    }
    const dict = doc.dictOf(item);
    if (dict === null) break;
    let destination = dict.get("Dest");
    if (destination === undefined) {
      const action = doc.dictOf(dict.get("A"));
      if (doc.nameOf(action?.get("S")) === "GoTo") destination = action?.get("D");
    }
    const title = decodePdfTextString(doc.resolve(dict.get("Title")));
    const page = pageOf(destination, 0);
    if (title !== null && page !== null) out.push({ title, page });
    item = dict.get("Next");
  }
  return out;
}

function joinBrokenWord(first: string, second: string): string {
  if (BROKEN_WORD_RE.test(first) && LOWER_START_RE.test(second)) {
    return `${first.slice(0, -1)}${second}`;
  }
  return `${first} ${second}`;
}

function linesToParagraphs(lines: readonly PdfLine[]): string[] {
  const firstLine = lines[0];
  if (firstLine === undefined) return [];
  const gaps: number[] = [];
  for (let i = 1; i < lines.length; i += 1) {
    const prev = lines[i - 1];
    const curr = lines[i];
    if (prev !== undefined && curr !== undefined && prev.y - curr.y > 0) {
      gaps.push(prev.y - curr.y);
    }
  }
  gaps.sort((a, b) => a - b);
  const median = gaps.length === 0 ? 0 : (gaps[Math.floor((gaps.length - 1) / 2)] ?? 0);
  let left = firstLine.startX;
  let right = firstLine.endX;
  for (const line of lines) {
    left = Math.min(left, line.startX);
    right = Math.max(right, line.endX);
  }

  const out: string[] = [];
  let current = firstLine.text;
  for (let i = 1; i < lines.length; i += 1) {
    const prev = lines[i - 1];
    const line = lines[i];
    if (prev === undefined || line === undefined) continue;
    const apart = median > 0 && Math.abs(prev.y - line.y) > 1.4 * median;
    const endedShort =
      prev.endX - left < 0.75 * (right - left) && SENTENCE_END_RE.test(prev.text);
    if (apart || endedShort) {
      out.push(current);
      current = line.text;
    } else {
      current = joinBrokenWord(current, line.text);
    }
  }
  out.push(current);
  return out;
}

function bodyLines(pages: readonly PdfPageData[]): PdfLine[][] {
  const out: PdfLine[][] = pages.map((page) =>
    pageHasLetters(page) ? page.lines.filter((l) => !PAGE_NUMBER_RE.test(l.text)) : [],
  );
  if (pages.length < 4) return out;

  const repeated = (edges: readonly string[]): Set<string> => {
    const counts = new Map<string, number>();
    for (const text of edges) counts.set(text, (counts.get(text) ?? 0) + 1);
    const result = new Set<string>();
    for (const [text, count] of counts) {
      if (count * 2 >= pages.length) result.add(text);
    }
    return result;
  };

  const headers = repeated(
    out.filter((lines) => lines.length > 0).map((lines) => lines[0]?.text ?? ""),
  );
  const footers = repeated(
    out
      .filter((lines) => lines.length > 0)
      .map((lines) => lines[lines.length - 1]?.text ?? ""),
  );
  for (const lines of out) {
    const last = lines[lines.length - 1];
    if (last !== undefined && footers.has(last.text)) lines.pop();
    const first = lines[0];
    if (first !== undefined && headers.has(first.text)) lines.shift();
  }
  return out;
}

function joinPages(
  pages: readonly (readonly string[])[],
  from: number,
  to: number,
): string[] {
  const out: string[] = [];
  let previousPage = -2;
  for (let i = from; i < to; i += 1) {
    const paragraphs = pages[i];
    if (paragraphs === undefined || paragraphs.length === 0) continue;
    let start = 0;
    const lastOut = out[out.length - 1];
    const firstInPage = paragraphs[0];
    if (
      lastOut !== undefined &&
      firstInPage !== undefined &&
      previousPage === i - 1 &&
      !SENTENCE_END_RE.test(lastOut) &&
      LOWER_START_RE.test(firstInPage)
    ) {
      out[out.length - 1] = joinBrokenWord(lastOut, firstInPage);
      start = 1;
    }
    out.push(...paragraphs.slice(start));
    previousPage = i;
  }
  return out;
}

export function parsePdfToAst(options: {
  readonly fileName: string;
  readonly bytes: Uint8Array;
  readonly scannedText?: Readonly<Record<number, string>> | undefined;
  readonly allowAllScanned?: boolean | undefined;
  readonly onPageProgress?: ((done: number, total: number) => void) | undefined;
}): PlainTextDocumentAst {
  const { bytes } = options;
  const head = bytes.subarray(0, Math.min(bytes.length, 1024));
  if (indexOfWord(head, "%PDF-", 0) < 0) {
    throw new ImportFailure(LibraryWording.errorInvalidPdf);
  }

  let doc: PdfDocument;
  let nodes: PageNode[];
  const pages: PdfPageData[] = [];
  try {
    doc = new PdfDocument(bytes);
    doc.load();
    nodes = doc.pageNodes();
    for (let i = 0; i < nodes.length; i += 1) {
      const node = nodes[i];
      if (node !== undefined) {
        pages.push(doc.readPage(node));
      }
      options.onPageProgress?.(i + 1, nodes.length);
    }
  } catch (err: unknown) {
    if (err instanceof ImportFailure) throw err;
    throw new ImportFailure(LibraryWording.errorInvalidPdf);
  }

  const scannedPageIndexes: number[] = [];
  for (let i = 0; i < pages.length; i += 1) {
    const p = pages[i];
    if (p !== undefined && isPageScanned(p)) scannedPageIndexes.push(i);
  }
  const hasTextPages = pages.some(pageHasLetters);

  if (
    scannedPageIndexes.length > 0 &&
    !hasTextPages &&
    options.scannedText === undefined &&
    options.allowAllScanned !== true
  ) {
    // Let BookImporter decide whether to run OCR or report scanned-pages error,
    // by returning AST with empty chapters and scannedPageIndexes populated.
    const meta = extractMetadata(doc, options.fileName);
    return {
      kind: "plain-text-document",
      format: "PDF",
      title: meta.title,
      author: meta.author,
      chapters: [],
      byteSize: bytes.byteLength,
      skippedScannedPages: scannedPageIndexes.length,
      scannedPageIndexes,
    };
  }

  const lines = bodyLines(pages);
  const byPage: string[][] = lines.map((pageLines, idx) => {
    const ocrText = options.scannedText?.[idx];
    if (ocrText !== undefined) return parsePlainTextParagraphs(ocrText);
    return linesToParagraphs(pageLines);
  });

  const all = joinPages(byPage, 0, byPage.length);
  if (all.length === 0) {
    if (pages.some((p) => p.damaged)) {
      throw new ImportFailure(LibraryWording.errorInvalidPdf);
    }
    throw new ImportFailure(LibraryWording.errorEmptyText);
  }

  const meta = extractMetadata(doc, options.fileName);
  const listed = extractOutline(doc, nodes);
  const indexed = listed.map((item, order) => ({ order, item }));
  indexed.sort((a, b) =>
    a.item.page !== b.item.page ? a.item.page - b.item.page : a.order - b.order,
  );
  const starts: { readonly title: string; readonly page: number }[] = [];
  for (const entry of indexed) {
    const last = starts[starts.length - 1];
    if (last !== undefined && last.page === entry.item.page) starts.pop();
    starts.push(entry.item);
  }

  let chapters: PlainTextChapterAst[] | null = null;
  if (starts.length >= 2) {
    const built: PlainTextChapterAst[] = [];
    for (let i = 0; i < starts.length; i += 1) {
      const start = starts[i];
      if (start === undefined) continue;
      const end = i + 1 < starts.length ? (starts[i + 1]?.page ?? byPage.length) : byPage.length;
      const paragraphs = joinPages(byPage, start.page, end);
      if (paragraphs.length === 0) continue;
      built.push({
        label: null,
        title: start.title,
        blocks: paragraphs.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
      });
    }
    if (built.length >= 2) {
      const firstStartPage = starts[0]?.page ?? 0;
      const preamble = joinPages(byPage, 0, firstStartPage);
      chapters = [];
      if (preamble.length > 0) {
        chapters.push({
          label: null,
          title: meta.title,
          blocks: preamble.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
        });
      }
      chapters.push(...built);
    }
  }

  if (chapters === null) {
    chapters = [
      {
        label: null,
        title: meta.title,
        blocks: all.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
      },
    ];
  }

  const skippedScannedPages =
    options.scannedText !== undefined ? 0 : scannedPageIndexes.length;

  return {
    kind: "plain-text-document",
    format: "PDF",
    title: meta.title,
    author: meta.author,
    chapters,
    byteSize: bytes.byteLength,
    skippedScannedPages,
    scannedPageIndexes,
  };
}
