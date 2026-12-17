import { LibraryWording } from "../wording.ts";
import {
  ImportFailure,
  type PlainTextBlockNode,
  type PlainTextChapterAst,
  type PlainTextDocumentAst,
} from "./document-ast.ts";
import { decodeCharset, decodeHtmlEntities, decodeLatin1 } from "./text-encodings.ts";

export const MAX_WEB_PAGE_BYTES = 20 * 1024 * 1024;
const MAX_HTML_DEPTH = 256;
const MAX_HTML_NODES = 250_000;
const MAX_WORDS_BESIDE_LINK = 30;

const ANY_SPACE_RE = /\s/;
const MANY_SPACES_RE = /[\s\u00a0]+/g;
const SCHEME_RE = /^[A-Za-z][A-Za-z0-9+.-]*:(?!\d)/;
const HTTP_ADDRESS_RE = /https?:\/\/[^\s<>"]+/gi;
const WORD_RE = /[\p{L}\p{N}]/u;

export function parseWebPageAddress(typed: string): URL | null {
  const trimmed = typed.trim();
  if (trimmed.length === 0 || ANY_SPACE_RE.test(trimmed)) return null;
  let url: URL;
  try {
    url = new URL(SCHEME_RE.test(trimmed) ? trimmed : `https://${trimmed}`);
  } catch {
    return null;
  }
  if (url.protocol !== "http:" && url.protocol !== "https:") return null;
  const host = url.hostname;
  if (host.length === 0 || host.includes("%")) return null;
  if (host !== "localhost") {
    const labels = host.split(".");
    if (labels.length < 2 || labels.some((l) => l.length === 0)) return null;
  }
  return url;
}

export function sharedWebAddress(text: string): string | null {
  const trimmed = text.trim();
  HTTP_ADDRESS_RE.lastIndex = 0;
  const matches = [...trimmed.matchAll(HTTP_ADDRESS_RE)];
  if (matches.length !== 1) return null;
  const match = matches[0];
  if (match === undefined) return null;
  let address = match[0];
  const countChar = (ch: string): number => {
    let n = 0;
    for (const c of address) {
      if (c === ch) n += 1;
    }
    return n;
  };
  while (address.length > 0) {
    const last = address.charAt(address.length - 1);
    const trailing =
      ".,;:!?'»”’".includes(last) ||
      (last === ")" && countChar(")") > countChar("(")) ||
      (last === "]" && countChar("]") > countChar("[")) ||
      (last === "}" && countChar("}") > countChar("{"));
    if (!trailing) break;
    address = address.slice(0, -1);
  }
  const start = match.index;
  const rest = trimmed.slice(0, start) + " " + trimmed.slice(start + address.length);
  const words = rest.split(MANY_SPACES_RE).filter((part) => WORD_RE.test(part)).length;
  return words <= MAX_WORDS_BESIDE_LINK ? address : null;
}

export function webFileName(urlInput: string | URL, extension: string): string {
  let url: URL | null;
  if (urlInput instanceof URL) {
    url = urlInput;
  } else {
    try {
      url = new URL(urlInput);
    } catch {
      url = null;
    }
  }
  let segment: string | null = null;
  if (url !== null) {
    const parts = url.pathname
      .split("/")
      .map((s) => {
        try {
          return decodeURIComponent(s);
        } catch {
          return s;
        }
      })
      .filter((s) => s.trim().length > 0);
    segment = parts[parts.length - 1] ?? null;
  }
  const base = segment ?? url?.hostname ?? "page";
  return base.toLowerCase().endsWith(`.${extension}`) ? base : `${base}.${extension}`;
}

export type WebContentKind = "pdf" | "text" | "html" | "unsupported";

export function webContentKind(
  contentType: string | null,
  bytes: Uint8Array,
): WebContentKind {
  const type = (contentType ?? "").split(";")[0]?.trim().toLowerCase() ?? "";
  const head = decodeLatin1(bytes.subarray(0, Math.min(bytes.length, 2048))).toLowerCase();
  if (type === "application/pdf" || head.startsWith("%pdf-")) {
    return "pdf";
  }
  if (type === "text/plain") return "text";
  if (
    type === "text/html" ||
    type === "application/xhtml+xml" ||
    head.includes("<html") ||
    head.includes("<!doctype html")
  ) {
    return "html";
  }
  return "unsupported";
}

const HEADER_CHARSET_RE = /charset\s*=\s*["']?\s*([A-Za-z0-9_.:-]+)/i;
const META_CHARSET_RE = /<meta\s[^>]*?charset\s*=\s*["']?\s*([A-Za-z0-9_.:-]+)/i;

export function headerCharset(contentType: string | null): string | null {
  if (contentType === null) return null;
  return HEADER_CHARSET_RE.exec(contentType)?.[1]?.toLowerCase() ?? null;
}

function decodeHtmlBytes(bytes: Uint8Array, contentType: string | null): string {
  let charset = headerCharset(contentType);
  if (charset === null) {
    const head = decodeLatin1(bytes.subarray(0, Math.min(bytes.length, 2048)));
    charset = META_CHARSET_RE.exec(head)?.[1]?.toLowerCase() ?? null;
  }
  return decodeCharset(bytes, charset);
}

interface HtmlTextNode {
  readonly kind: "text";
  readonly text: string;
}

interface HtmlElementNode {
  readonly kind: "element";
  readonly name: string;
  readonly attributes: Map<string, string>;
  readonly children: HtmlNode[];
}

type HtmlNode = HtmlTextNode | HtmlElementNode;

const VOID_ELEMENTS = new Set([
  "area",
  "base",
  "br",
  "col",
  "command",
  "embed",
  "frame",
  "hr",
  "img",
  "input",
  "keygen",
  "link",
  "meta",
  "param",
  "source",
  "track",
  "wbr",
]);

const RAW_TEXT_ELEMENTS = new Set(["script", "style", "textarea", "title"]);
const HEADING_ELEMENTS = new Set(["h1", "h2", "h3", "h4", "h5", "h6"]);
const BLOCK_ELEMENTS = new Set([
  "address",
  "article",
  "aside",
  "blockquote",
  "body",
  "caption",
  "center",
  "dd",
  "details",
  "div",
  "dl",
  "dt",
  "fieldset",
  "figcaption",
  "figure",
  "footer",
  "header",
  "hr",
  "html",
  "legend",
  "li",
  "main",
  "menu",
  "nav",
  "ol",
  "p",
  "section",
  "summary",
  "table",
  "tbody",
  "td",
  "tfoot",
  "th",
  "thead",
  "tr",
  "ul",
]);
const PARAGRAPH_BOUNDARIES = new Set([...BLOCK_ELEMENTS].filter((name) => name !== "p"));
const HEAD_ELEMENTS = new Set([
  "base",
  "head",
  "html",
  "link",
  "meta",
  "noscript",
  "script",
  "style",
  "template",
  "title",
]);
const REMOVED_ELEMENTS = new Set([
  "head",
  "title",
  "script",
  "style",
  "noscript",
  "template",
  "svg",
  "math",
  "iframe",
  "nav",
  "header",
  "footer",
  "aside",
  "form",
  "button",
  "select",
]);
const REMOVED_ROLES = new Set([
  "navigation",
  "banner",
  "contentinfo",
  "complementary",
]);

function isLetter(c: number): boolean {
  return (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);
}

function isHtmlSpace(c: number): boolean {
  return c === 0x20 || c === 0x0a || c === 0x0d || c === 0x09 || c === 0x0c;
}

function parseHtml(html: string): HtmlElementNode {
  const root: HtmlElementNode = {
    kind: "element",
    name: "#root",
    attributes: new Map(),
    children: [],
  };
  const stack: HtmlElementNode[] = [root];
  const length = html.length;
  let nodeCount = 0;

  const addText = (text: string): void => {
    if (text.length === 0 || nodeCount >= MAX_HTML_NODES) return;
    nodeCount += 1;
    const top = stack[stack.length - 1];
    if (top !== undefined) top.children.push({ kind: "text", text });
  };

  const closeOpen = (names: ReadonlySet<string>, boundaries: ReadonlySet<string>): void => {
    for (let i = stack.length - 1; i > 0; i -= 1) {
      const frame = stack[i];
      if (frame === undefined) continue;
      if (names.has(frame.name)) {
        stack.length = i;
        return;
      }
      if (boundaries.has(frame.name)) return;
    }
  };

  const openElement = (element: HtmlElementNode, selfClosing: boolean): void => {
    const name = element.name;
    if (!HEAD_ELEMENTS.has(name)) closeOpen(new Set(["head"]), new Set());
    if (BLOCK_ELEMENTS.has(name) || HEADING_ELEMENTS.has(name)) {
      closeOpen(new Set(["p"]), PARAGRAPH_BOUNDARIES);
    }
    if (name === "li") closeOpen(new Set(["li"]), new Set(["ul", "ol", "menu"]));
    else if (name === "dt" || name === "dd") closeOpen(new Set(["dt", "dd"]), new Set(["dl"]));
    else if (name === "tr") closeOpen(new Set(["tr"]), new Set(["table"]));
    else if (name === "td" || name === "th") {
      closeOpen(new Set(["td", "th"]), new Set(["tr", "table"]));
    }

    if (nodeCount >= MAX_HTML_NODES) return;
    nodeCount += 1;
    const top = stack[stack.length - 1];
    if (top !== undefined) top.children.push(element);
    if (!selfClosing && !VOID_ELEMENTS.has(name) && stack.length < MAX_HTML_DEPTH) {
      stack.push(element);
    }
  };

  const pastTag = (from: number): number => {
    const end = html.indexOf(">", from);
    return end < 0 ? length : end + 1;
  };

  const endsName = (c: number): boolean => isHtmlSpace(c) || c === 0x2f || c === 0x3e;

  let i = 0;
  while (i < length && nodeCount < MAX_HTML_NODES) {
    const less = html.indexOf("<", i);
    if (less < 0) {
      addText(decodeHtmlEntities(html.slice(i), true));
      break;
    }
    if (less > i) addText(decodeHtmlEntities(html.slice(i, less), true));
    if (html.startsWith("<!--", less)) {
      const end = html.indexOf("-->", less + 2);
      i = end < 0 ? length : end + 3;
      continue;
    }
    if (html.startsWith("<![CDATA[", less)) {
      const end = html.indexOf("]]>", less + 9);
      addText(html.slice(less + 9, end < 0 ? length : end));
      i = end < 0 ? length : end + 3;
      continue;
    }
    const next = less + 1 < length ? html.charCodeAt(less + 1) : 0;
    if (next === 0x21 || next === 0x3f) {
      i = pastTag(less + 1);
      continue;
    }
    let at = less + 1;
    const closing = next === 0x2f;
    if (closing) at += 1;
    if (at >= length || !isLetter(html.charCodeAt(at))) {
      if (closing) {
        i = pastTag(at);
      } else {
        addText("<");
        i = less + 1;
      }
      continue;
    }
    const nameStart = at;
    while (at < length && !endsName(html.charCodeAt(at))) at += 1;
    const name = html.slice(nameStart, at).toLowerCase();
    if (closing) {
      if (name !== "body" && name !== "html") {
        closeOpen(new Set([name]), new Set());
      }
      i = pastTag(at);
      continue;
    }

    const attributes = new Map<string, string>();
    let selfClosing = false;
    while (at < length) {
      const c = html.charCodeAt(at);
      if (c === 0x3e) break;
      if (isHtmlSpace(c) || c === 0x2f) {
        selfClosing = c === 0x2f;
        at += 1;
        continue;
      }
      selfClosing = false;
      const keyStart = at;
      at += 1;
      while (at < length && !endsName(html.charCodeAt(at)) && html.charCodeAt(at) !== 0x3d) {
        at += 1;
      }
      const key = html.slice(keyStart, at).toLowerCase();
      while (at < length && isHtmlSpace(html.charCodeAt(at))) at += 1;
      let value = "";
      if (at < length && html.charCodeAt(at) === 0x3d) {
        at += 1;
        while (at < length && isHtmlSpace(html.charCodeAt(at))) at += 1;
        if (at < length && (html.charCodeAt(at) === 0x22 || html.charCodeAt(at) === 0x27)) {
          const quote = html.charAt(at);
          const end = html.indexOf(quote, at + 1);
          value = html.slice(at + 1, end < 0 ? length : end);
          at = end < 0 ? length : end + 1;
        } else {
          const valueStart = at;
          while (at < length && !isHtmlSpace(html.charCodeAt(at)) && html.charCodeAt(at) !== 0x3e) {
            at += 1;
          }
          value = html.slice(valueStart, at);
        }
      }
      if (!attributes.has(key)) {
        attributes.set(key, decodeHtmlEntities(value, true));
      }
    }
    i = at < length ? at + 1 : length;

    const element: HtmlElementNode = {
      kind: "element",
      name,
      attributes,
      children: [],
    };
    openElement(element, selfClosing);
    if (RAW_TEXT_ELEMENTS.has(name) && !selfClosing) {
      const closeRe = new RegExp(`</${name}(?=[\\s/>])`, "i");
      const closeMatch = closeRe.exec(html.slice(i));
      const end = closeMatch !== null ? i + closeMatch.index : length;
      const raw = html.slice(i, end);
      if (name === "title" || name === "textarea") {
        element.children.push({ kind: "text", text: decodeHtmlEntities(raw, true) });
      }
      if (stack[stack.length - 1] === element) stack.pop();
      i = end < length ? pastTag(end) : length;
    }
  }
  return root;
}

function isRemoved(element: HtmlElementNode): boolean {
  if (REMOVED_ELEMENTS.has(element.name)) return true;
  if (element.attributes.has("hidden")) return true;
  if (element.attributes.get("aria-hidden")?.trim().toLowerCase() === "true") return true;
  const role = element.attributes.get("role")?.trim().toLowerCase() ?? "";
  return REMOVED_ROLES.has(role);
}

function stripInvisibleChars(raw: string): string {
  let out = "";
  for (let i = 0; i < raw.length; i += 1) {
    const c = raw.charCodeAt(i);
    if (
      (c >= 0 && c <= 0x08) ||
      (c >= 0x0e && c <= 0x1f) ||
      (c >= 0x7f && c <= 0x9f) ||
      c === 0x00ad ||
      c === 0x200b ||
      c === 0xfeff
    ) {
      continue;
    }
    out += raw.charAt(i);
  }
  return out;
}

function collapseText(raw: string): string {
  return stripInvisibleChars(raw).replace(MANY_SPACES_RE, " ").trim();
}

function collectElements(
  from: HtmlElementNode,
  skip: (el: HtmlElementNode) => boolean,
): HtmlElementNode[] {
  const out: HtmlElementNode[] = [];
  const stack: HtmlElementNode[] = [];
  for (let i = from.children.length - 1; i >= 0; i -= 1) {
    const c = from.children[i];
    if (c !== undefined && c.kind === "element" && !skip(c)) stack.push(c);
  }
  while (stack.length > 0) {
    const el = stack.pop();
    if (el === undefined) continue;
    out.push(el);
    for (let i = el.children.length - 1; i >= 0; i -= 1) {
      const c = el.children[i];
      if (c !== undefined && c.kind === "element" && !skip(c)) stack.push(c);
    }
  }
  return out;
}

function collectText(element: HtmlElementNode, out: string[], lineBreak: string): void {
  for (const child of element.children) {
    if (child.kind === "text") {
      out.push(child.text);
      continue;
    }
    if (isRemoved(child)) continue;
    if (child.name === "br") {
      out.push(lineBreak);
      continue;
    }
    const isBlock = BLOCK_ELEMENTS.has(child.name);
    if (isBlock) out.push(lineBreak);
    collectText(child, out, lineBreak);
    if (isBlock) out.push(lineBreak);
  }
}

function textOf(element: HtmlElementNode): string {
  const out: string[] = [];
  collectText(element, out, " ");
  return collapseText(out.join(""));
}

interface HtmlBlock {
  readonly text: string;
  readonly heading: number;
}

function extractBlocks(root: HtmlElementNode): HtmlBlock[] {
  const out: HtmlBlock[] = [];
  const buffer: string[] = [];

  const add = (raw: string, heading = 0): void => {
    const text = collapseText(raw);
    if (text.length > 0) out.push({ text, heading });
  };

  const flush = (): void => {
    if (buffer.length > 0) {
      add(buffer.join(""));
      buffer.length = 0;
    }
  };

  const walk = (element: HtmlElementNode): void => {
    for (const child of element.children) {
      if (child.kind === "text") {
        buffer.push(child.text);
        continue;
      }
      if (isRemoved(child)) continue;
      if (child.name === "br") {
        buffer.push(" ");
      } else if (HEADING_ELEMENTS.has(child.name)) {
        flush();
        add(textOf(child), Number.parseInt(child.name.slice(1), 10));
      } else if (child.name === "pre") {
        flush();
        const lines: string[] = [];
        collectText(child, lines, "\n");
        for (const line of lines.join("").split("\n")) add(line);
      } else if (BLOCK_ELEMENTS.has(child.name)) {
        flush();
        walk(child);
        flush();
      } else {
        walk(child);
      }
    }
  };

  if (HEADING_ELEMENTS.has(root.name)) {
    add(textOf(root), Number.parseInt(root.name.slice(1), 10));
  } else {
    walk(root);
  }
  flush();
  return out;
}

function contentRoot(document: HtmlElementNode): HtmlElementNode {
  const visible = collectElements(document, isRemoved);
  let article: HtmlElementNode | null = null;
  let longest = 0;
  for (const el of visible) {
    if (el.name !== "article") continue;
    const len = textOf(el).length;
    if (len > longest) {
      article = el;
      longest = len;
    }
  }
  return (
    article ??
    visible.find((e) => e.name === "main") ??
    visible.find((e) => e.attributes.get("role")?.trim().toLowerCase() === "main") ??
    visible.find((e) => e.name === "body") ??
    document
  );
}

export function parseHtmlToAst(options: {
  readonly bytes: Uint8Array;
  readonly contentType: string | null;
  readonly url: string;
}): PlainTextDocumentAst {
  const document = parseHtml(decodeHtmlBytes(options.bytes, options.contentType));
  const everything = collectElements(
    document,
    (e) => e.name === "svg" || e.name === "math" || e.name === "template",
  );

  const meta = (key: string, attributes: readonly string[]): string | null => {
    for (const el of everything) {
      if (el.name !== "meta") continue;
      if (!attributes.some((a) => el.attributes.get(a)?.trim().toLowerCase() === key)) {
        continue;
      }
      const content = collapseText(el.attributes.get("content") ?? "");
      if (content.length > 0) return content;
    }
    return null;
  };

  const firstText = (name: string): string | null => {
    for (const el of everything) {
      if (el.name !== name) continue;
      const t = textOf(el);
      if (t.length > 0) return t;
    }
    return null;
  };

  let hostFallback: string;
  try {
    hostFallback = new URL(options.url).hostname || "Web page";
  } catch {
    hostFallback = "Web page";
  }

  const title =
    meta("og:title", ["property", "name"]) ??
    firstText("title") ??
    firstText("h1") ??
    hostFallback;
  const author = meta("author", ["name"]);

  const root = contentRoot(document);
  const titleKey = title.toLowerCase();
  const blocks = extractBlocks(root).filter(
    (b) => !(b.heading === 1 && b.text.toLowerCase() === titleKey),
  );
  if (blocks.length === 0) {
    throw new ImportFailure(LibraryWording.errorWebPageNoText);
  }

  const startsChapter = (b: HtmlBlock): boolean => b.heading === 2 || b.heading === 3;
  let chapters: PlainTextChapterAst[] | null = null;
  if (blocks.filter(startsChapter).length >= 2) {
    const preamble: string[] = [];
    const headed: { readonly title: string; readonly paragraphs: string[] }[] = [];
    for (const block of blocks) {
      if (startsChapter(block)) {
        headed.push({ title: block.text, paragraphs: [] });
      } else if (headed.length === 0) {
        preamble.push(block.text);
      } else {
        headed[headed.length - 1]?.paragraphs.push(block.text);
      }
    }
    const filled: PlainTextChapterAst[] = [];
    for (const ch of headed) {
      if (ch.paragraphs.length > 0) {
        filled.push({
          label: null,
          title: ch.title,
          blocks: ch.paragraphs.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
        });
      }
    }
    if (filled.length >= 2) {
      chapters = [];
      if (preamble.length > 0) {
        chapters.push({
          label: null,
          title,
          blocks: preamble.map((text): PlainTextBlockNode => ({ kind: "paragraph", text })),
        });
      }
      chapters.push(...filled);
    }
  }

  if (chapters === null) {
    chapters = [
      {
        label: null,
        title,
        blocks: blocks.map((b): PlainTextBlockNode => ({ kind: "paragraph", text: b.text })),
      },
    ];
  }

  return {
    kind: "plain-text-document",
    format: "Web page",
    title,
    author,
    chapters,
    byteSize: options.bytes.byteLength,
    skippedScannedPages: 0,
    scannedPageIndexes: [],
  };
}
