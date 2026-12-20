import { LibraryWording } from "../wording.ts";
import {
  ImportFailure,
  type PlainTextBlockNode,
  type PlainTextDocumentAst,
} from "./document-ast.ts";

export interface RawTextFileInput {
  readonly name: string;
  readonly bytes: Uint8Array;
}

export const LOCKED_STORE_EXTENSIONS = new Set(["azw", "azw3", "kfx", "acsm"]);

const BLANK_LINE_SPLIT_RE = /\n[ \t]*\n+/;
const HORIZONTAL_SPACES_RE = /[ \t]+/g;
const WHITESPACE_SPLIT_RE = /\s+/;
const PATH_SEPARATOR_RE = /[/\\]/;
const LEXICAL_LETTER_RE = /\p{L}/u;

export function hasLexicalText(paragraphs: readonly string[]): boolean {
  return paragraphs.some((p) => LEXICAL_LETTER_RE.test(p));
}

export function extensionOfFileName(fileName: string): string {
  let base = fileName.trim();
  const slash = Math.max(base.lastIndexOf("/"), base.lastIndexOf("\\"));
  if (slash >= 0 && slash + 1 < base.length) {
    base = base.slice(slash + 1);
  }
  const dot = base.lastIndexOf(".");
  if (dot <= 0 || dot === base.length - 1) return "";
  return base.slice(dot + 1).toLowerCase();
}

export function parsePlainTextParagraphs(rawText: string): string[] {
  let normalized = rawText.startsWith("\ufeff") ? rawText.slice(1) : rawText;
  normalized = normalized.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  const blocks = normalized.split(BLANK_LINE_SPLIT_RE);
  const paragraphs: string[] = [];
  for (const block of blocks) {
    const lines: string[] = [];
    for (const rawLine of block.split("\n")) {
      const cleaned = rawLine.trim().replace(HORIZONTAL_SPACES_RE, " ");
      if (cleaned.length > 0) lines.push(cleaned);
    }
    if (lines.length > 0) {
      paragraphs.push(lines.join(" "));
    }
  }
  return paragraphs;
}

export function deriveBookTitleFromFileName(fileName: string): string {
  let name = fileName.trim();
  const slash = Math.max(name.lastIndexOf("/"), name.lastIndexOf("\\"));
  if (slash >= 0 && slash + 1 < name.length) {
    name = name.slice(slash + 1).trim();
  }
  const lower = name.toLowerCase();
  for (const suffix of [".txt", ".epub", ".docx", ".pdf"]) {
    if (lower.endsWith(suffix)) {
      name = name.slice(0, name.length - suffix.length).trim();
      break;
    }
  }
  return name.length === 0 ? LibraryWording.untitledBook : name;
}

export function deriveBookTitleFromText(
  explicitTitle: string | null | undefined,
  paragraphs: readonly string[],
): string {
  const trimmedExplicit = explicitTitle?.trim() ?? "";
  if (trimmedExplicit.length > 0) return trimmedExplicit;
  const firstRaw = paragraphs[0]?.trim() ?? "";
  if (firstRaw.length === 0) return LibraryWording.untitledBook;

  const words = firstRaw.split(WHITESPACE_SPLIT_RE);
  const picked: string[] = [];
  let charCount = 0;
  for (const word of words) {
    if (word.length === 0) continue;
    if (picked.length >= 6) break;
    const nextLen = picked.length === 0 ? word.length : charCount + 1 + word.length;
    if (nextLen > 48) {
      if (picked.length === 0) {
        return Array.from(word).slice(0, 48).join("").trim();
      }
      break;
    }
    picked.push(word);
    charCount = nextLen;
  }
  const derived = picked.join(" ").trim();
  return derived.length === 0 ? LibraryWording.untitledBook : derived;
}

export function decodeTxtBytes(file: RawTextFileInput): string {
  const ext = extensionOfFileName(file.name);
  if (LOCKED_STORE_EXTENSIONS.has(ext)) {
    throw new ImportFailure(LibraryWording.errorLockedBook, true);
  }
  if (ext !== "txt") {
    throw new ImportFailure(
      LibraryWording.errorUnsupportedFormat([
        LibraryWording.formatEpub,
        LibraryWording.formatPdf,
        LibraryWording.formatTxt,
        LibraryWording.formatWord,
      ]),
    );
  }
  if (file.bytes.includes(0)) {
    throw new ImportFailure(LibraryWording.errorInvalidText);
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(file.bytes);
  } catch {
    throw new ImportFailure(LibraryWording.errorInvalidText);
  }
}

function paragraphsToBlocks(paragraphs: readonly string[]): PlainTextBlockNode[] {
  return paragraphs.map((text) => ({ kind: "paragraph", text }));
}

export function parseTxtToAst(file: RawTextFileInput): PlainTextDocumentAst {
  const decoded = decodeTxtBytes(file);
  const paragraphs = parsePlainTextParagraphs(decoded);
  if (paragraphs.length === 0 || !hasLexicalText(paragraphs)) {
    throw new ImportFailure(LibraryWording.errorEmptyText);
  }
  const title = deriveBookTitleFromFileName(file.name);
  return {
    kind: "plain-text-document",
    format: "TXT",
    title,
    author: null,
    chapters: [{ label: null, title, blocks: paragraphsToBlocks(paragraphs) }],
    byteSize: file.bytes.byteLength,
    skippedScannedPages: 0,
    scannedPageIndexes: [],
  };
}

export function parsePastedToAst(
  rawText: string,
  title?: string | null,
): PlainTextDocumentAst {
  const paragraphs = parsePlainTextParagraphs(rawText);
  if (paragraphs.length === 0 || !hasLexicalText(paragraphs)) {
    throw new ImportFailure(LibraryWording.errorEmptyText);
  }
  const resolvedTitle = deriveBookTitleFromText(title, paragraphs);
  const byteSize = new TextEncoder().encode(rawText).byteLength;
  return {
    kind: "plain-text-document",
    format: "Text",
    title: resolvedTitle,
    author: null,
    chapters: [{ label: null, title: resolvedTitle, blocks: paragraphsToBlocks(paragraphs) }],
    byteSize,
    skippedScannedPages: 0,
    scannedPageIndexes: [],
  };
}

export function hasPathSeparator(name: string): boolean {
  return PATH_SEPARATOR_RE.test(name);
}
