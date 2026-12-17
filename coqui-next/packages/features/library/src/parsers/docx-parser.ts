import { LibraryWording } from "../wording.ts";
import {
  ImportFailure,
  type PlainTextBlockNode,
  type PlainTextChapterAst,
  type PlainTextDocumentAst,
} from "./document-ast.ts";
import {
  type SafeXmlElement,
  attrLocal,
  childrenLocal,
  descendantsLocal,
  innerTextOf,
  parseSafeXml,
} from "./safe-xml.ts";
import { SafeZipArchive, normalizeSafeZipPath } from "./safe-zip.ts";
import { decodeXmlBytes } from "./text-encodings.ts";
import { deriveBookTitleFromFileName } from "./text-parser.ts";

const OLE2_MAGIC = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1] as const;

const HEADING_NAME_RE = /^heading\s*[1-6]$/i;
const HEADING_STYLE_ID_FALLBACK_RE = /^(?:heading\s*[1-6]|h[1-6])$/i;

const SKIPPED_PARAGRAPH_CHILDREN = new Set([
  "pPr",
  "rPr",
  "del",
  "delText",
  "instrText",
  "footnoteReference",
  "endnoteReference",
  "commentReference",
  "commentRangeStart",
  "commentRangeEnd",
  "bookmarkStart",
  "bookmarkEnd",
  "proofErr",
  "moveFrom",
  "moveFromRangeStart",
  "moveFromRangeEnd",
  "Fallback",
]);

const SKIPPED_BODY_CONTAINERS = new Set([
  "sectPr",
  "tblPr",
  "tblGrid",
  "trPr",
  "tcPr",
  "sdtPr",
  "sdtEndPr",
  "del",
  "moveFrom",
  "Fallback",
]);

function cleanText(raw: string): string {
  return raw.replace(/[\s\u00a0]+/g, " ").trim();
}

function startsWithOle2Magic(bytes: Uint8Array): boolean {
  if (bytes.length < OLE2_MAGIC.length) return false;
  return OLE2_MAGIC.every((b, i) => bytes[i] === b);
}

function dirOf(normalizedPath: string): string {
  const slash = normalizedPath.lastIndexOf("/");
  return slash < 0 ? "" : normalizedPath.slice(0, slash);
}

function resolveRelTarget(baseDir: string, target: string): string {
  const trimmed = target.trim();
  if (trimmed.startsWith("/")) return normalizeSafeZipPath(trimmed);
  return normalizeSafeZipPath(baseDir.length === 0 ? trimmed : `${baseDir}/${trimmed}`);
}

function resolvePackageRels(zip: SafeZipArchive): {
  readonly documentPath: string;
  readonly corePropsPath: string;
} {
  let documentPath = "word/document.xml";
  let corePropsPath = "docProps/core.xml";
  const relsBytes = zip.readBytes("_rels/.rels");
  if (relsBytes === null) return { documentPath, corePropsPath };

  let relsDoc: SafeXmlElement;
  try {
    relsDoc = parseSafeXml(decodeXmlBytes(relsBytes));
  } catch {
    return { documentPath, corePropsPath };
  }

  for (const rel of descendantsLocal(relsDoc, "Relationship")) {
    const type = attrLocal(rel, "Type")?.trim() ?? "";
    const target = attrLocal(rel, "Target")?.trim() ?? "";
    if (target.length === 0) continue;
    if (type.endsWith("/officeDocument")) {
      const candidate = resolveRelTarget("", target);
      if (candidate.length > 0) documentPath = candidate;
    } else if (type.endsWith("/core-properties")) {
      const candidate = resolveRelTarget("", target);
      if (candidate.length > 0) corePropsPath = candidate;
    }
  }
  return { documentPath, corePropsPath };
}

function resolveStylesPath(zip: SafeZipArchive, documentPath: string): string {
  const docDir = dirOf(documentPath);
  const docBaseName = documentPath.split("/").pop() ?? "document.xml";
  const docRelsPath =
    docDir.length === 0 ? `_rels/${docBaseName}.rels` : `${docDir}/_rels/${docBaseName}.rels`;
  const relsBytes = zip.readBytes(docRelsPath);
  if (relsBytes !== null) {
    try {
      const relsDoc = parseSafeXml(decodeXmlBytes(relsBytes));
      for (const rel of descendantsLocal(relsDoc, "Relationship")) {
        const type = attrLocal(rel, "Type")?.trim() ?? "";
        const target = attrLocal(rel, "Target")?.trim() ?? "";
        if (target.length > 0 && type.endsWith("/styles")) {
          const candidate = resolveRelTarget(docDir, target);
          if (candidate.length > 0) return candidate;
        }
      }
    } catch {
      // Fall back to default styles.xml location.
    }
  }
  return docDir.length === 0 ? "styles.xml" : `${docDir}/styles.xml`;
}

function parseCoreProperties(
  zip: SafeZipArchive,
  corePropsPath: string,
  fileName: string,
): { readonly title: string; readonly author: string | null } {
  const bytes = zip.readBytes(corePropsPath);
  if (bytes === null) {
    return { title: deriveBookTitleFromFileName(fileName), author: null };
  }
  let doc: SafeXmlElement;
  try {
    doc = parseSafeXml(decodeXmlBytes(bytes));
  } catch {
    return { title: deriveBookTitleFromFileName(fileName), author: null };
  }

  let title: string | null = null;
  for (const el of descendantsLocal(doc, "title")) {
    const cleaned = cleanText(innerTextOf(el));
    if (cleaned.length > 0) {
      title = cleaned;
      break;
    }
  }

  const creators: string[] = [];
  const seen = new Set<string>();
  for (const el of descendantsLocal(doc, "creator")) {
    const cleaned = cleanText(innerTextOf(el));
    if (cleaned.length > 0 && !seen.has(cleaned)) {
      seen.add(cleaned);
      creators.push(cleaned);
    }
  }

  return {
    title: title ?? deriveBookTitleFromFileName(fileName),
    author: creators.length === 0 ? null : creators.join(", "),
  };
}

interface StyleDef {
  readonly styleId: string;
  readonly name: string | null;
  readonly basedOn: string | null;
  readonly outlineLvl: number | null;
}

function parseHeadingStyleIds(zip: SafeZipArchive, documentPath: string): Set<string> {
  const stylesPath = resolveStylesPath(zip, documentPath);
  const bytes = zip.readBytes(stylesPath);
  if (bytes === null) return new Set();
  let doc: SafeXmlElement;
  try {
    doc = parseSafeXml(decodeXmlBytes(bytes));
  } catch {
    return new Set();
  }

  const defs = new Map<string, StyleDef>();
  for (const style of descendantsLocal(doc, "style")) {
    const type = attrLocal(style, "type")?.trim().toLowerCase() ?? "";
    if (type.length > 0 && type !== "paragraph") continue;
    const styleId = attrLocal(style, "styleId")?.trim() ?? "";
    if (styleId.length === 0) continue;

    const nameEl = childrenLocal(style, "name")[0];
    const styleName = nameEl !== undefined ? (attrLocal(nameEl, "val")?.trim() ?? null) : null;
    const basedOnEl = childrenLocal(style, "basedOn")[0];
    const basedOn =
      basedOnEl !== undefined ? (attrLocal(basedOnEl, "val")?.trim() ?? null) : null;

    let outlineLvl: number | null = null;
    const pPr = childrenLocal(style, "pPr")[0];
    if (pPr !== undefined) {
      const outlineEl = childrenLocal(pPr, "outlineLvl")[0];
      const rawLvl = outlineEl !== undefined ? (attrLocal(outlineEl, "val")?.trim() ?? "") : "";
      if (/^\d+$/.test(rawLvl)) {
        outlineLvl = Number.parseInt(rawLvl, 10);
      }
    }

    defs.set(styleId, { styleId, name: styleName, basedOn, outlineLvl });
  }

  const memo = new Map<string, boolean>();
  const isHeadingStyle = (styleId: string, visiting: Set<string>): boolean => {
    const cached = memo.get(styleId);
    if (cached !== undefined) return cached;
    if (visiting.has(styleId)) return false;
    visiting.add(styleId);

    const def = defs.get(styleId);
    let result = false;
    if (def !== undefined) {
      if (def.name !== null && HEADING_NAME_RE.test(def.name)) {
        result = true;
      } else if (def.outlineLvl !== null) {
        result = def.outlineLvl >= 0 && def.outlineLvl <= 5;
      } else if (def.basedOn !== null && def.basedOn.length > 0) {
        result = isHeadingStyle(def.basedOn, visiting);
      }
    }
    visiting.delete(styleId);
    memo.set(styleId, result);
    return result;
  };

  const headingIds = new Set<string>();
  for (const id of defs.keys()) {
    if (isHeadingStyle(id, new Set())) headingIds.add(id);
  }
  return headingIds;
}

function isHeadingParagraph(p: SafeXmlElement, headingStyleIds: ReadonlySet<string>): boolean {
  const pPr = childrenLocal(p, "pPr")[0];
  if (pPr === undefined) return false;

  const outlineEl = childrenLocal(pPr, "outlineLvl")[0];
  if (outlineEl !== undefined) {
    const raw = attrLocal(outlineEl, "val")?.trim() ?? "";
    if (/^\d+$/.test(raw)) {
      const lvl = Number.parseInt(raw, 10);
      return lvl >= 0 && lvl <= 5;
    }
  }

  const styleEl = childrenLocal(pPr, "pStyle")[0];
  if (styleEl !== undefined) {
    const styleId = attrLocal(styleEl, "val")?.trim() ?? "";
    if (styleId.length > 0) {
      if (headingStyleIds.has(styleId) || HEADING_STYLE_ID_FALLBACK_RE.test(styleId)) {
        return true;
      }
    }
  }
  return false;
}

function extractParagraphInlineText(node: SafeXmlElement, buffer: string[]): void {
  const local = node.localName;
  if (SKIPPED_PARAGRAPH_CHILDREN.has(local)) return;
  if (local === "t") {
    buffer.push(innerTextOf(node));
    return;
  }
  if (local === "tab" || local === "br" || local === "cr") {
    buffer.push(" ");
    return;
  }
  if (local === "noBreakHyphen") {
    buffer.push("-");
    return;
  }
  if (local === "softHyphen") {
    return;
  }
  for (const child of node.children) {
    if (child.kind === "element") {
      extractParagraphInlineText(child, buffer);
    }
  }
}

interface DocxParagraph {
  readonly text: string;
  readonly isHeading: boolean;
}

function extractBodyParagraphs(
  body: SafeXmlElement,
  headingStyleIds: ReadonlySet<string>,
): DocxParagraph[] {
  const paragraphs: DocxParagraph[] = [];

  const walk = (container: SafeXmlElement): void => {
    for (const child of container.children) {
      if (child.kind !== "element") continue;
      const local = child.localName;
      if (SKIPPED_BODY_CONTAINERS.has(local)) continue;
      if (local === "p") {
        const buf: string[] = [];
        for (const pChild of child.children) {
          if (pChild.kind === "element") extractParagraphInlineText(pChild, buf);
        }
        const text = cleanText(buf.join(""));
        if (text.length > 0) {
          paragraphs.push({
            text,
            isHeading: isHeadingParagraph(child, headingStyleIds),
          });
        }
      } else {
        walk(child);
      }
    }
  };

  walk(body);
  return paragraphs;
}

export function parseDocxToAst(options: {
  readonly fileName: string;
  readonly bytes: Uint8Array;
}): PlainTextDocumentAst {
  try {
    return parseDocxToAstInner(options);
  } catch (err: unknown) {
    if (err instanceof ImportFailure) throw err;
    throw new ImportFailure(LibraryWording.errorInvalidDocx);
  }
}

function parseDocxToAstInner(options: {
  readonly fileName: string;
  readonly bytes: Uint8Array;
}): PlainTextDocumentAst {
  if (options.bytes.length < 4 || startsWithOle2Magic(options.bytes)) {
    throw new ImportFailure(LibraryWording.errorInvalidDocx);
  }
  let zip: SafeZipArchive;
  try {
    zip = SafeZipArchive.decode(options.bytes);
  } catch {
    throw new ImportFailure(LibraryWording.errorInvalidDocx);
  }

  const rels = resolvePackageRels(zip);
  const docPath = zip.contains(rels.documentPath) ? rels.documentPath : "word/document.xml";
  const docBytes = zip.readBytes(docPath);
  if (docBytes === null) {
    throw new ImportFailure(LibraryWording.errorInvalidDocx);
  }

  let docXml: SafeXmlElement;
  try {
    docXml = parseSafeXml(decodeXmlBytes(docBytes));
  } catch {
    throw new ImportFailure(LibraryWording.errorInvalidDocx);
  }

  const bodyEl = descendantsLocal(docXml, "body")[0];
  if (bodyEl === undefined) {
    throw new ImportFailure(LibraryWording.errorInvalidDocx);
  }

  const meta = parseCoreProperties(zip, rels.corePropsPath, options.fileName);
  const headingStyleIds = parseHeadingStyleIds(zip, docPath);
  const rawParagraphs = extractBodyParagraphs(bodyEl, headingStyleIds);

  if (rawParagraphs.length === 0) {
    throw new ImportFailure(LibraryWording.errorEmptyText);
  }

  const preamble: string[] = [];
  const headingChapters: { readonly title: string; readonly paragraphs: string[] }[] = [];
  let current: { readonly title: string; readonly paragraphs: string[] } | null = null;

  for (const para of rawParagraphs) {
    if (para.isHeading) {
      current = { title: para.text, paragraphs: [] };
      headingChapters.push(current);
    } else if (current === null) {
      preamble.push(para.text);
    } else {
      current.paragraphs.push(para.text);
    }
  }

  const nonEmptyHeadingChapters: PlainTextChapterAst[] = [];
  for (const ch of headingChapters) {
    if (ch.paragraphs.length > 0) {
      nonEmptyHeadingChapters.push({
        label: null,
        title: ch.title,
        blocks: ch.paragraphs.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
      });
    }
  }

  let chapters: PlainTextChapterAst[];
  if (nonEmptyHeadingChapters.length > 0) {
    chapters = [];
    if (preamble.length > 0) {
      chapters.push({
        label: null,
        title: meta.title,
        blocks: preamble.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
      });
    }
    chapters.push(...nonEmptyHeadingChapters);
  } else {
    chapters = [
      {
        label: null,
        title: meta.title,
        blocks: rawParagraphs.map((p): PlainTextBlockNode => ({ kind: "paragraph", text: p.text })),
      },
    ];
  }

  return {
    kind: "plain-text-document",
    format: "Word",
    title: meta.title,
    author: meta.author,
    chapters,
    byteSize: options.bytes.byteLength,
    skippedScannedPages: 0,
    scannedPageIndexes: [],
  };
}
