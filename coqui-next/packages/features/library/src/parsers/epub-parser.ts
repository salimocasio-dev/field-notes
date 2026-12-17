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

const IDPF_FONT_OBFUSCATION_ALGORITHM = "http://www.idpf.org/2008/embedding";
const ADOBE_FONT_OBFUSCATION_ALGORITHM = "http://ns.adobe.com/pdf/enc#RC";
const FONT_EXTENSIONS = [".ttf", ".otf", ".woff", ".woff2"] as const;

const SKIPPED_HTML_ELEMENTS = new Set([
  "head",
  "script",
  "style",
  "noscript",
  "svg",
  "math",
  "iframe",
  "rt",
  "rp",
]);

const HEADING_ELEMENTS = new Set(["h1", "h2", "h3", "h4", "h5", "h6"]);

const BLOCK_ELEMENTS = new Set([
  "p",
  "h1",
  "h2",
  "h3",
  "h4",
  "h5",
  "h6",
  "li",
  "blockquote",
  "pre",
  "dt",
  "dd",
  "figcaption",
  "tr",
  "td",
  "th",
  "div",
  "section",
  "article",
  "aside",
  "main",
  "header",
  "footer",
  "nav",
  "ul",
  "ol",
  "dl",
  "table",
  "thead",
  "tbody",
  "tfoot",
  "figure",
  "hr",
  "address",
]);

const TOC_NAV_TOKENS = new Set([
  "toc",
  "landmarks",
  "page-list",
  "doc-toc",
  "doc-landmarks",
  "doc-pagelist",
]);

function cleanText(raw: string): string {
  return raw.replace(/[\s\u00a0]+/g, " ").trim();
}

function normalizeForMatch(raw: string): string {
  return cleanText(raw).toLowerCase();
}

function decodePathSegments(rawPath: string): string {
  const posix = rawPath.replace(/\\/g, "/");
  return posix
    .split("/")
    .map((segment) => {
      try {
        return decodeURIComponent(segment);
      } catch {
        return segment;
      }
    })
    .join("/");
}

function dirOf(normalizedPath: string): string {
  const slash = normalizedPath.lastIndexOf("/");
  return slash < 0 ? "" : normalizedPath.slice(0, slash);
}

function resolveHref(
  baseDir: string,
  href: string,
  currentDocPath?: string,
): { readonly path: string; readonly rawPath: string; readonly fragment: string | null } {
  let working = href.trim();
  let fragment: string | null = null;
  const hashIdx = working.indexOf("#");
  if (hashIdx >= 0) {
    const rawFrag = working.slice(hashIdx + 1).trim();
    if (rawFrag.length > 0) fragment = rawFrag;
    working = working.slice(0, hashIdx);
  }
  const queryIdx = working.indexOf("?");
  if (queryIdx >= 0) {
    working = working.slice(0, queryIdx);
  }
  working = working.trim();

  if (working.length === 0 && currentDocPath !== undefined) {
    const norm = normalizeSafeZipPath(currentDocPath);
    return { path: norm, rawPath: norm, fragment };
  }

  const isRootRelative = working.startsWith("/");
  const rawCombined =
    isRootRelative || baseDir.length === 0 ? working : `${baseDir}/${working}`;
  const decodedCombined =
    isRootRelative || baseDir.length === 0
      ? decodePathSegments(working)
      : `${baseDir}/${decodePathSegments(working)}`;

  return {
    path: normalizeSafeZipPath(decodedCombined),
    rawPath: normalizeSafeZipPath(rawCombined),
    fragment,
  };
}

function isFontOnlyObfuscation(algorithm: string | null, uri: string | null): boolean {
  if (
    algorithm !== IDPF_FONT_OBFUSCATION_ALGORITHM &&
    algorithm !== ADOBE_FONT_OBFUSCATION_ALGORITHM
  ) {
    return false;
  }
  if (uri === null || uri.trim().length === 0) return false;
  const stripped = (uri.split("#")[0] ?? "").split("?")[0]?.trim().toLowerCase() ?? "";
  return FONT_EXTENSIONS.some((ext) => stripped.endsWith(ext));
}

function checkDrm(zip: SafeZipArchive): void {
  if (!zip.contains("META-INF/encryption.xml")) return;
  const bytes = zip.readBytes("META-INF/encryption.xml");
  if (bytes === null) return;

  let doc: SafeXmlElement;
  try {
    doc = parseSafeXml(decodeXmlBytes(bytes, true));
  } catch {
    throw new ImportFailure(LibraryWording.errorLockedBook, true);
  }

  for (const encrypted of descendantsLocal(doc, "EncryptedData")) {
    const method = descendantsLocal(encrypted, "EncryptionMethod")[0];
    const algorithm = method !== undefined ? attrLocal(method, "Algorithm") : null;
    const cipherRef = descendantsLocal(encrypted, "CipherReference")[0];
    const uri = cipherRef !== undefined ? attrLocal(cipherRef, "URI") : null;
    if (!isFontOnlyObfuscation(algorithm, uri)) {
      throw new ImportFailure(LibraryWording.errorLockedBook, true);
    }
  }
}

interface ManifestItem {
  readonly id: string;
  readonly path: string;
  readonly rawPath: string;
  readonly mediaType: string;
  readonly properties: ReadonlySet<string>;
}

interface TocEntry {
  readonly title: string;
  readonly path: string;
  readonly rawPath: string;
  readonly fragment: string | null;
}

interface ExtractedParagraph {
  readonly text: string;
  readonly isHeading: boolean;
  readonly headingLevel: number;
  readonly anchors: ReadonlySet<string>;
}

function resolveOpfPath(zip: SafeZipArchive): string {
  const containerBytes = zip.readBytes("META-INF/container.xml");
  if (containerBytes === null) {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }
  let containerDoc: SafeXmlElement;
  try {
    containerDoc = parseSafeXml(decodeXmlBytes(containerBytes));
  } catch {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }

  let fallbackPath: string | null = null;
  for (const rootfile of descendantsLocal(containerDoc, "rootfile")) {
    const fullPath = attrLocal(rootfile, "full-path")?.trim() ?? "";
    if (fullPath.length === 0) continue;
    const mediaType = attrLocal(rootfile, "media-type")?.trim().toLowerCase() ?? "";
    if (mediaType === "application/oebps-package+xml") {
      return fullPath;
    }
    fallbackPath ??= fullPath;
  }
  if (fallbackPath === null) {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }
  return fallbackPath;
}

function parseMetadata(
  opfDoc: SafeXmlElement,
  fileName: string,
): { readonly title: string; readonly author: string | null } {
  const metadata = descendantsLocal(opfDoc, "metadata")[0];
  if (metadata === undefined) {
    return { title: deriveBookTitleFromFileName(fileName), author: null };
  }

  const mainTitleIds = new Set<string>();
  for (const meta of descendantsLocal(metadata, "meta")) {
    const prop = attrLocal(meta, "property")?.trim().toLowerCase() ?? "";
    if (prop !== "title-type") continue;
    if (cleanText(innerTextOf(meta)).toLowerCase() !== "main") continue;
    const refines = attrLocal(meta, "refines")?.trim() ?? "";
    if (refines.length > 0) {
      mainTitleIds.add(refines.startsWith("#") ? refines.slice(1) : refines);
    }
  }

  let firstTitle: string | null = null;
  let mainTitle: string | null = null;
  for (const titleEl of descendantsLocal(metadata, "title")) {
    const text = cleanText(innerTextOf(titleEl));
    if (text.length === 0) continue;
    firstTitle ??= text;
    const id = attrLocal(titleEl, "id")?.trim() ?? "";
    if (id.length > 0 && mainTitleIds.has(id)) {
      mainTitle ??= text;
    }
  }

  const creators: string[] = [];
  const seenCreators = new Set<string>();
  for (const creatorEl of descendantsLocal(metadata, "creator")) {
    const text = cleanText(innerTextOf(creatorEl));
    if (text.length > 0 && !seenCreators.has(text)) {
      seenCreators.add(text);
      creators.push(text);
    }
  }

  return {
    title: mainTitle ?? firstTitle ?? deriveBookTitleFromFileName(fileName),
    author: creators.length === 0 ? null : creators.join(", "),
  };
}

function isSkippedNav(element: SafeXmlElement): boolean {
  if (element.localName.toLowerCase() !== "nav") return false;
  const epubType = attrLocal(element, "type")?.toLowerCase() ?? "";
  const role = attrLocal(element, "role")?.toLowerCase() ?? "";
  for (const tok of `${epubType} ${role}`.split(/\s+/)) {
    if (TOC_NAV_TOKENS.has(tok)) return true;
  }
  return false;
}

function recordElementAnchors(element: SafeXmlElement, anchors: Set<string>): void {
  const id = attrLocal(element, "id")?.trim() ?? "";
  if (id.length > 0) anchors.add(id);
  if (element.localName.toLowerCase() === "a") {
    const name = attrLocal(element, "name")?.trim() ?? "";
    if (name.length > 0) anchors.add(name);
  }
}

function collectInlineText(
  node: SafeXmlElement | { readonly kind: "text"; readonly value: string },
  buffer: string[],
  pendingAnchors: Set<string>,
): void {
  if (node.kind === "text") {
    buffer.push(node.value);
    return;
  }
  const local = node.localName.toLowerCase();
  if (SKIPPED_HTML_ELEMENTS.has(local) || isSkippedNav(node)) return;
  recordElementAnchors(node, pendingAnchors);
  if (local === "br") {
    buffer.push(" ");
    return;
  }
  for (const child of node.children) {
    collectInlineText(child, buffer, pendingAnchors);
  }
}

function parseNavToc(zip: SafeZipArchive, navItem: ManifestItem): TocEntry[] {
  const bytes = zip.readBytesAny([navItem.path, navItem.rawPath]);
  if (bytes === null) return [];
  let doc: SafeXmlElement;
  try {
    doc = parseSafeXml(decodeXmlBytes(bytes), { htmlEntities: true });
  } catch {
    return [];
  }

  let tocNav: SafeXmlElement | null = null;
  let firstNav: SafeXmlElement | null = null;
  for (const nav of descendantsLocal(doc, "nav")) {
    firstNav ??= nav;
    const epubType = attrLocal(nav, "type")?.toLowerCase() ?? "";
    const role = attrLocal(nav, "role")?.toLowerCase() ?? "";
    const tokens = new Set([...epubType.split(/\s+/), ...role.split(/\s+/)]);
    if (tokens.has("toc") || tokens.has("doc-toc")) {
      tocNav = nav;
      break;
    }
  }
  const targetNav = tocNav ?? firstNav;
  if (targetNav === null) return [];

  const navDir = dirOf(navItem.path);
  const entries: TocEntry[] = [];

  const walkList = (listEl: SafeXmlElement): void => {
    for (const li of childrenLocal(listEl, "li")) {
      let anchor: SafeXmlElement | null = null;
      for (const child of li.children) {
        if (child.kind !== "element") continue;
        const local = child.localName.toLowerCase();
        if (local === "ol" || local === "ul") break;
        if (local === "a") {
          anchor = child;
          break;
        }
        const nestedAnchor = descendantsLocal(child, "a")[0];
        if (nestedAnchor !== undefined) {
          anchor = nestedAnchor;
          break;
        }
      }

      if (anchor !== null) {
        const href = attrLocal(anchor, "href")?.trim() ?? "";
        const titleBuf: string[] = [];
        collectInlineText(anchor, titleBuf, new Set<string>());
        const title = cleanText(titleBuf.join(""));
        if (title.length > 0 && href.length > 0) {
          const resolved = resolveHref(navDir, href, navItem.path);
          entries.push({
            title,
            path: resolved.path,
            rawPath: resolved.rawPath,
            fragment: resolved.fragment,
          });
        }
      }

      for (const child of li.children) {
        if (child.kind !== "element") continue;
        const local = child.localName.toLowerCase();
        if (local === "ol" || local === "ul") {
          walkList(child);
        }
      }
    }
  };

  for (const child of targetNav.children) {
    if (child.kind !== "element") continue;
    const local = child.localName.toLowerCase();
    if (local === "ol" || local === "ul") {
      walkList(child);
    }
  }
  return entries;
}

function parseNcxToc(zip: SafeZipArchive, ncxItem: ManifestItem): TocEntry[] {
  const bytes = zip.readBytesAny([ncxItem.path, ncxItem.rawPath]);
  if (bytes === null) return [];
  let doc: SafeXmlElement;
  try {
    doc = parseSafeXml(decodeXmlBytes(bytes), { htmlEntities: true });
  } catch {
    return [];
  }

  const navMap = descendantsLocal(doc, "navMap")[0];
  if (navMap === undefined) return [];

  const ncxDir = dirOf(ncxItem.path);
  const entries: TocEntry[] = [];

  const walkNavPoint = (navPoint: SafeXmlElement): void => {
    const label = childrenLocal(navPoint, "navLabel")[0];
    const textEl = label !== undefined ? childrenLocal(label, "text")[0] : undefined;
    const content = childrenLocal(navPoint, "content")[0];
    const title = textEl !== undefined ? cleanText(innerTextOf(textEl)) : "";
    const src = content !== undefined ? (attrLocal(content, "src")?.trim() ?? "") : "";
    if (title.length > 0 && src.length > 0) {
      const resolved = resolveHref(ncxDir, src, ncxItem.path);
      entries.push({
        title,
        path: resolved.path,
        rawPath: resolved.rawPath,
        fragment: resolved.fragment,
      });
    }
    for (const child of childrenLocal(navPoint, "navPoint")) {
      walkNavPoint(child);
    }
  };

  for (const navPoint of childrenLocal(navMap, "navPoint")) {
    walkNavPoint(navPoint);
  }
  return entries;
}

function hasBlockChild(element: SafeXmlElement): boolean {
  for (const child of element.children) {
    if (child.kind === "element" && BLOCK_ELEMENTS.has(child.localName.toLowerCase())) {
      return true;
    }
  }
  return false;
}

function extractXhtmlParagraphs(doc: SafeXmlElement): ExtractedParagraph[] {
  const body = descendantsLocal(doc, "body")[0] ?? doc;
  const paragraphs: ExtractedParagraph[] = [];
  const pendingAnchors = new Set<string>();

  const emitText = (raw: string, isHeading: boolean, headingLevel: number): void => {
    const cleaned = cleanText(raw);
    if (cleaned.length === 0) return;
    paragraphs.push({
      text: cleaned,
      isHeading,
      headingLevel,
      anchors: new Set(pendingAnchors),
    });
    pendingAnchors.clear();
  };

  const walkContainer = (container: SafeXmlElement): void => {
    const inlineBuf: string[] = [];
    const flushInline = (): void => {
      if (inlineBuf.length === 0) return;
      emitText(inlineBuf.join(""), false, 0);
      inlineBuf.length = 0;
    };

    for (const child of container.children) {
      if (child.kind === "text") {
        inlineBuf.push(child.value);
        continue;
      }
      const local = child.localName.toLowerCase();
      if (SKIPPED_HTML_ELEMENTS.has(local) || isSkippedNav(child)) continue;

      if (BLOCK_ELEMENTS.has(local)) {
        flushInline();
        recordElementAnchors(child, pendingAnchors);
        if (hasBlockChild(child)) {
          walkContainer(child);
        } else {
          const blockBuf: string[] = [];
          for (const grandChild of child.children) {
            collectInlineText(grandChild, blockBuf, pendingAnchors);
          }
          const isHeading = HEADING_ELEMENTS.has(local);
          const headingLevel = isHeading ? Number.parseInt(local.slice(1), 10) : 0;
          emitText(blockBuf.join(""), isHeading, headingLevel);
        }
      } else {
        collectInlineText(child, inlineBuf, pendingAnchors);
      }
    }
    flushInline();
  };

  recordElementAnchors(body, pendingAnchors);
  walkContainer(body);
  return paragraphs;
}

export function parseEpubToAst(options: {
  readonly fileName: string;
  readonly bytes: Uint8Array;
  readonly onPageProgress?: ((done: number, total: number) => void) | undefined;
}): PlainTextDocumentAst {
  try {
    return parseEpubToAstInner(options);
  } catch (err: unknown) {
    if (err instanceof ImportFailure) throw err;
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }
}

function parseEpubToAstInner(options: {
  readonly fileName: string;
  readonly bytes: Uint8Array;
  readonly onPageProgress?: ((done: number, total: number) => void) | undefined;
}): PlainTextDocumentAst {
  let zip: SafeZipArchive;
  try {
    zip = SafeZipArchive.decode(options.bytes);
  } catch {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }
  checkDrm(zip);

  const rawOpfPath = resolveOpfPath(zip);
  const decodedOpfPath = normalizeSafeZipPath(decodePathSegments(rawOpfPath));
  const normalizedRawOpfPath = normalizeSafeZipPath(rawOpfPath);
  const opfBytes = zip.readBytesAny([decodedOpfPath, normalizedRawOpfPath]);
  if (opfBytes === null) {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }
  const opfPath = zip.contains(decodedOpfPath) ? decodedOpfPath : normalizedRawOpfPath;
  const opfDir = dirOf(opfPath);

  let opfDoc: SafeXmlElement;
  try {
    opfDoc = parseSafeXml(decodeXmlBytes(opfBytes));
  } catch {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }

  const meta = parseMetadata(opfDoc, options.fileName);
  const manifestEl = descendantsLocal(opfDoc, "manifest")[0];
  if (manifestEl === undefined) {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }

  const manifest = new Map<string, ManifestItem>();
  let navItem: ManifestItem | null = null;
  let ncxByMediaType: ManifestItem | null = null;
  for (const itemEl of descendantsLocal(manifestEl, "item")) {
    const id = attrLocal(itemEl, "id")?.trim() ?? "";
    const href = attrLocal(itemEl, "href")?.trim() ?? "";
    if (id.length === 0 || href.length === 0) continue;
    const mediaType = attrLocal(itemEl, "media-type")?.trim() ?? "";
    const propsRaw = attrLocal(itemEl, "properties")?.trim() ?? "";
    const properties = new Set(
      propsRaw.length === 0 ? [] : propsRaw.split(/\s+/).filter((s) => s.length > 0),
    );
    const resolved = resolveHref(opfDir, href);
    const item: ManifestItem = {
      id,
      path: resolved.path,
      rawPath: resolved.rawPath,
      mediaType,
      properties,
    };
    manifest.set(id, item);
    if (navItem === null && properties.has("nav")) navItem = item;
    if (
      ncxByMediaType === null &&
      mediaType.toLowerCase() === "application/x-dtbncx+xml"
    ) {
      ncxByMediaType = item;
    }
  }

  const spineEl = descendantsLocal(opfDoc, "spine")[0];
  if (spineEl === undefined) {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }
  const spineTocId = attrLocal(spineEl, "toc")?.trim() ?? null;

  const allSpineRefs: { readonly item: ManifestItem; readonly linear: boolean }[] = [];
  for (const itemref of descendantsLocal(spineEl, "itemref")) {
    const idref = attrLocal(itemref, "idref")?.trim() ?? "";
    if (idref.length === 0) continue;
    const item = manifest.get(idref);
    if (item === undefined) continue;
    const linear = (attrLocal(itemref, "linear")?.trim().toLowerCase() ?? "") !== "no";
    allSpineRefs.push({ item, linear });
  }
  const linearItems = allSpineRefs.filter((r) => r.linear).map((r) => r.item);
  const spineItems =
    linearItems.length > 0 ? linearItems : allSpineRefs.map((r) => r.item);
  if (spineItems.length === 0) {
    throw new ImportFailure(LibraryWording.errorInvalidEpub);
  }

  let tocEntries = navItem !== null ? parseNavToc(zip, navItem) : [];
  if (tocEntries.length === 0) {
    const bySpine = spineTocId !== null ? manifest.get(spineTocId) : undefined;
    const ncxItem = bySpine ?? ncxByMediaType;
    if (ncxItem !== null) {
      tocEntries = parseNcxToc(zip, ncxItem);
    }
  }

  const allParagraphs: ExtractedParagraph[] = [];
  const firstIndexByPath = new Map<string, number>();
  const firstIndexByPathLower = new Map<string, number>();
  const anchorsByPath = new Map<string, Map<string, number>>();
  const anchorsByPathLower = new Map<string, Map<string, number>>();

  for (let i = 0; i < spineItems.length; i += 1) {
    const item = spineItems[i];
    if (item === undefined) continue;
    const xhtmlBytes = zip.readBytesAny([item.path, item.rawPath]);
    if (xhtmlBytes === null) {
      throw new ImportFailure(LibraryWording.errorInvalidEpub);
    }
    let xhtmlDoc: SafeXmlElement;
    try {
      xhtmlDoc = parseSafeXml(decodeXmlBytes(xhtmlBytes), { htmlEntities: true });
    } catch {
      throw new ImportFailure(LibraryWording.errorInvalidEpub);
    }

    const startIndex = allParagraphs.length;
    const extracted = extractXhtmlParagraphs(xhtmlDoc);
    const anchorMap = new Map<string, number>();
    for (let j = 0; j < extracted.length; j += 1) {
      const globalIndex = startIndex + j;
      const para = extracted[j];
      if (para === undefined) continue;
      for (const anchor of para.anchors) {
        if (!anchorMap.has(anchor)) anchorMap.set(anchor, globalIndex);
      }
      allParagraphs.push(para);
    }

    for (const key of new Set([item.path, item.rawPath])) {
      if (!firstIndexByPath.has(key)) firstIndexByPath.set(key, startIndex);
      if (!firstIndexByPathLower.has(key.toLowerCase())) {
        firstIndexByPathLower.set(key.toLowerCase(), startIndex);
      }
      if (!anchorsByPath.has(key)) anchorsByPath.set(key, anchorMap);
      if (!anchorsByPathLower.has(key.toLowerCase())) {
        anchorsByPathLower.set(key.toLowerCase(), anchorMap);
      }
    }

    options.onPageProgress?.(i + 1, spineItems.length);
  }

  if (allParagraphs.length === 0) {
    throw new ImportFailure(LibraryWording.errorEmptyText);
  }

  const matchedToc: { readonly title: string; readonly startIndex: number; readonly order: number }[] = [];
  for (let i = 0; i < tocEntries.length; i += 1) {
    const entry = tocEntries[i];
    if (entry === undefined) continue;
    const baseStart =
      firstIndexByPath.get(entry.path) ??
      firstIndexByPath.get(entry.rawPath) ??
      firstIndexByPathLower.get(entry.path.toLowerCase()) ??
      firstIndexByPathLower.get(entry.rawPath.toLowerCase());
    if (baseStart === undefined) continue;

    let startIndex = baseStart;
    const fragment = entry.fragment;
    if (fragment !== null && fragment.length > 0) {
      const anchorMap =
        anchorsByPath.get(entry.path) ??
        anchorsByPath.get(entry.rawPath) ??
        anchorsByPathLower.get(entry.path.toLowerCase()) ??
        anchorsByPathLower.get(entry.rawPath.toLowerCase());
      if (anchorMap !== undefined) {
        let decodedFragment: string | null;
        try {
          decodedFragment = decodeURIComponent(fragment);
        } catch {
          decodedFragment = null;
        }
        const anchorIdx =
          anchorMap.get(fragment) ??
          (decodedFragment !== null ? anchorMap.get(decodedFragment) : undefined);
        if (anchorIdx !== undefined) {
          startIndex = anchorIdx;
        }
      }
    }
    matchedToc.push({ title: entry.title, startIndex, order: i });
  }

  matchedToc.sort((a, b) =>
    a.startIndex !== b.startIndex ? a.startIndex - b.startIndex : a.order - b.order,
  );

  let chapters: PlainTextChapterAst[] | null = null;
  if (matchedToc.length > 0) {
    const built: PlainTextChapterAst[] = [];
    const firstStart = matchedToc[0]?.startIndex ?? 0;
    if (firstStart > 0) {
      const preamble: PlainTextBlockNode[] = allParagraphs
        .slice(0, firstStart)
        .map((p) => ({ kind: "paragraph", text: p.text }));
      if (preamble.length > 0) {
        built.push({ label: null, title: meta.title, blocks: preamble });
      }
    }

    for (let i = 0; i < matchedToc.length; i += 1) {
      const current = matchedToc[i];
      if (current === undefined) continue;
      const endIndex =
        i + 1 < matchedToc.length
          ? (matchedToc[i + 1]?.startIndex ?? allParagraphs.length)
          : allParagraphs.length;
      if (endIndex <= current.startIndex) continue;

      const slice = allParagraphs.slice(current.startIndex, endIndex);
      if (slice.length === 0) continue;

      const firstPara = slice[0];
      const dropLeadingHeading =
        slice.length > 1 &&
        firstPara !== undefined &&
        firstPara.isHeading &&
        normalizeForMatch(firstPara.text) === normalizeForMatch(current.title);

      const blocks: PlainTextBlockNode[] = [];
      for (let j = dropLeadingHeading ? 1 : 0; j < slice.length; j += 1) {
        const para = slice[j];
        if (para === undefined) continue;
        blocks.push({ kind: "paragraph", text: para.text });
      }
      if (blocks.length === 0) continue;

      built.push({ label: null, title: current.title, blocks });
    }

    if (built.length > 0) {
      chapters = built;
    }
  }

  if (chapters === null) {
    chapters = [
      {
        label: null,
        title: meta.title,
        blocks: allParagraphs.map((p) => ({ kind: "paragraph", text: p.text })),
      },
    ];
  }

  return {
    kind: "plain-text-document",
    format: "EPUB",
    title: meta.title,
    author: meta.author,
    chapters,
    byteSize: options.bytes.byteLength,
    skippedScannedPages: 0,
    scannedPageIndexes: [],
  };
}
