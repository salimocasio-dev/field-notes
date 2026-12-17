export interface PlainTextHeadingNode {
  readonly kind: "heading";
  readonly level: number;
  readonly text: string;
}

export interface PlainTextParagraphNode {
  readonly kind: "paragraph";
  readonly text: string;
}

export type PlainTextBlockNode = PlainTextHeadingNode | PlainTextParagraphNode;

export interface PlainTextChapterAst {
  readonly label?: string | null | undefined;
  readonly title: string;
  readonly blocks: readonly PlainTextBlockNode[];
}

export type PlainTextDocumentFormat =
  | "EPUB"
  | "PDF"
  | "TXT"
  | "Word"
  | "Text"
  | "Web page";

export interface PlainTextDocumentAst {
  readonly kind: "plain-text-document";
  readonly format: PlainTextDocumentFormat;
  readonly title: string;
  readonly author?: string | null | undefined;
  readonly chapters: readonly PlainTextChapterAst[];
  readonly byteSize: number;
  readonly skippedScannedPages: number;
  readonly scannedPageIndexes: readonly number[];
}

export class ImportFailure extends Error {
  override readonly name: string = "ImportFailure";
  readonly reason: string;
  readonly locked: boolean;

  constructor(reason: string, locked = false) {
    super(reason);
    this.reason = reason;
    this.locked = locked;
  }
}

const VALID_FORMATS = new Set<string>(["EPUB", "PDF", "TXT", "Word", "Text", "Web page"]);
const FORBIDDEN_KEYS = new Set<string>(["__proto__", "constructor", "prototype"]);

function assertSafeObjectGraph(value: unknown, depth = 0): void {
  if (depth > 64) {
    throw new Error("AST exceeds maximum nesting depth.");
  }
  if (value === null || typeof value !== "object") return;
  if (Array.isArray(value)) {
    for (const item of value) {
      assertSafeObjectGraph(item, depth + 1);
    }
    return;
  }
  const proto: unknown = Object.getPrototypeOf(value);
  if (proto !== Object.prototype && proto !== null) {
    throw new Error("AST contains unexpected prototype.");
  }
  for (const key of Object.keys(value)) {
    if (FORBIDDEN_KEYS.has(key)) {
      throw new Error(`AST contains forbidden key: ${key}`);
    }
    assertSafeObjectGraph(Reflect.get(value, key), depth + 1);
  }
}

export function assertPlainTextDocumentAst(raw: unknown): PlainTextDocumentAst {
  assertSafeObjectGraph(raw);
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new Error("Invalid document AST: expected an object.");
  }
  const rec = raw as Record<string, unknown>;
  if (rec["kind"] !== "plain-text-document") {
    throw new Error("Invalid document AST: invalid kind.");
  }
  const format = rec["format"];
  if (typeof format !== "string" || !VALID_FORMATS.has(format)) {
    throw new Error("Invalid document AST: unsupported format.");
  }
  const title = rec["title"];
  if (typeof title !== "string") {
    throw new Error("Invalid document AST: missing title.");
  }
  const author = rec["author"];
  if (author !== undefined && author !== null && typeof author !== "string") {
    throw new Error("Invalid document AST: invalid author.");
  }
  const byteSize = rec["byteSize"];
  if (typeof byteSize !== "number" || !Number.isInteger(byteSize) || byteSize < 0) {
    throw new Error("Invalid document AST: invalid byteSize.");
  }
  const skippedScannedPages = rec["skippedScannedPages"];
  if (
    typeof skippedScannedPages !== "number" ||
    !Number.isInteger(skippedScannedPages) ||
    skippedScannedPages < 0
  ) {
    throw new Error("Invalid document AST: invalid skippedScannedPages.");
  }
  const rawScanned = rec["scannedPageIndexes"];
  if (!Array.isArray(rawScanned)) {
    throw new Error("Invalid document AST: invalid scannedPageIndexes.");
  }
  const scannedPageIndexes: number[] = [];
  for (const idx of rawScanned) {
    if (typeof idx !== "number" || !Number.isInteger(idx) || idx < 0) {
      throw new Error("Invalid document AST: invalid scannedPageIndex entry.");
    }
    scannedPageIndexes.push(idx);
  }

  const rawChapters = rec["chapters"];
  if (!Array.isArray(rawChapters)) {
    throw new Error("Invalid document AST: invalid chapters.");
  }
  const chapters: PlainTextChapterAst[] = [];
  for (const ch of rawChapters) {
    if (ch === null || typeof ch !== "object" || Array.isArray(ch)) {
      throw new Error("Invalid document AST: invalid chapter.");
    }
    const chRec = ch as Record<string, unknown>;
    const chTitle = chRec["title"];
    const chLabel = chRec["label"];
    const chBlocks = chRec["blocks"];
    if (typeof chTitle !== "string") {
      throw new Error("Invalid document AST: invalid chapter title.");
    }
    if (chLabel !== undefined && chLabel !== null && typeof chLabel !== "string") {
      throw new Error("Invalid document AST: invalid chapter label.");
    }
    if (!Array.isArray(chBlocks)) {
      throw new Error("Invalid document AST: invalid chapter blocks.");
    }
    const blocks: PlainTextBlockNode[] = [];
    for (const block of chBlocks) {
      if (block === null || typeof block !== "object" || Array.isArray(block)) {
        throw new Error("Invalid document AST: invalid block.");
      }
      const bRec = block as Record<string, unknown>;
      const bKind = bRec["kind"];
      const bText = bRec["text"];
      if (typeof bText !== "string") {
        throw new Error("Invalid document AST: invalid block text.");
      }
      if (bKind === "heading") {
        const level = bRec["level"];
        if (typeof level !== "number" || !Number.isInteger(level) || level < 1 || level > 6) {
          throw new Error("Invalid document AST: invalid heading level.");
        }
        blocks.push({ kind: "heading", level, text: bText });
      } else if (bKind === "paragraph") {
        blocks.push({ kind: "paragraph", text: bText });
      } else {
        throw new Error("Invalid document AST: unknown block kind.");
      }
    }
    chapters.push({
      label: chLabel ?? null,
      title: chTitle,
      blocks,
    });
  }

  return {
    kind: "plain-text-document",
    format: format as PlainTextDocumentFormat,
    title,
    author: author ?? null,
    chapters,
    byteSize,
    skippedScannedPages,
    scannedPageIndexes,
  };
}
