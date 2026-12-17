import { decodeHtmlEntities } from "./text-encodings.ts";

export const XML_MAX_DEPTH = 256;
export const XML_MAX_NODES = 250_000;

export class SafeXmlError extends Error {
  override readonly name = "SafeXmlError";
}

export interface SafeXmlText {
  readonly kind: "text";
  readonly value: string;
}

export interface SafeXmlAttribute {
  readonly name: string;
  readonly localName: string;
  readonly value: string;
}

export interface SafeXmlElement {
  readonly kind: "element";
  readonly name: string;
  readonly localName: string;
  readonly attributes: readonly SafeXmlAttribute[];
  readonly children: SafeXmlNode[];
}

export type SafeXmlNode = SafeXmlElement | SafeXmlText;

function localOf(name: string): string {
  const colon = name.indexOf(":");
  return colon >= 0 ? name.slice(colon + 1) : name;
}

function isSpace(c: number): boolean {
  return c === 0x20 || c === 0x0a || c === 0x0d || c === 0x09;
}

function isNameChar(c: number): boolean {
  return !isSpace(c) && c !== 0x3d && c !== 0x3e && c !== 0x2f && c !== 0x3c;
}

function skipDoctype(xml: string, start: number): number {
  let i = start + 2;
  let inQuote: string | null = null;
  let bracketDepth = 0;
  while (i < xml.length) {
    const ch = xml.charAt(i);
    if (inQuote !== null) {
      if (ch === inQuote) inQuote = null;
    } else if (ch === '"' || ch === "'") {
      inQuote = ch;
    } else if (ch === "[") {
      bracketDepth += 1;
    } else if (ch === "]") {
      if (bracketDepth > 0) bracketDepth -= 1;
    } else if (ch === ">" && bracketDepth === 0) {
      return i + 1;
    }
    i += 1;
  }
  return xml.length;
}

export function parseSafeXml(
  xml: string,
  options: { readonly htmlEntities?: boolean } = {},
): SafeXmlElement {
  const htmlEntities = options.htmlEntities ?? false;
  const root: SafeXmlElement = {
    kind: "element",
    name: "#document",
    localName: "#document",
    attributes: [],
    children: [],
  };
  const stack: SafeXmlElement[] = [root];
  let nodeCount = 0;
  const len = xml.length;
  let pos = 0;

  const countNode = (): void => {
    nodeCount += 1;
    if (nodeCount > XML_MAX_NODES) {
      throw new SafeXmlError("XML exceeds maximum node limit.");
    }
  };

  const pushText = (raw: string, decode: boolean): void => {
    if (raw.length === 0) return;
    countNode();
    const current = stack[stack.length - 1];
    if (current !== undefined) {
      current.children.push({
        kind: "text",
        value: decode ? decodeHtmlEntities(raw, htmlEntities) : raw,
      });
    }
  };

  while (pos < len) {
    const lt = xml.indexOf("<", pos);
    if (lt < 0) {
      pushText(xml.slice(pos), true);
      break;
    }
    if (lt > pos) {
      pushText(xml.slice(pos, lt), true);
    }

    if (xml.startsWith("<!--", lt)) {
      const end = xml.indexOf("-->", lt + 4);
      if (end < 0) throw new SafeXmlError("Unterminated XML comment.");
      pos = end + 3;
      continue;
    }
    if (xml.startsWith("<![CDATA[", lt)) {
      const end = xml.indexOf("]]>", lt + 9);
      if (end < 0) throw new SafeXmlError("Unterminated XML CDATA section.");
      pushText(xml.slice(lt + 9, end), false);
      pos = end + 3;
      continue;
    }
    if (xml.startsWith("<?", lt)) {
      const end = xml.indexOf("?>", lt + 2);
      if (end < 0) throw new SafeXmlError("Unterminated XML processing instruction.");
      pos = end + 2;
      continue;
    }
    if (xml.startsWith("<!", lt)) {
      pos = skipDoctype(xml, lt);
      continue;
    }

    let at = lt + 1;
    const isClosing = at < len && xml.charCodeAt(at) === 0x2f;
    if (isClosing) at += 1;

    const nameStart = at;
    while (at < len && isNameChar(xml.charCodeAt(at))) {
      at += 1;
    }
    const name = xml.slice(nameStart, at);
    if (name.length === 0) {
      throw new SafeXmlError("Empty XML tag name.");
    }

    if (isClosing) {
      while (at < len && isSpace(xml.charCodeAt(at))) at += 1;
      if (at >= len || xml.charCodeAt(at) !== 0x3e) {
        throw new SafeXmlError(`Malformed closing tag </${name}>.`);
      }
      pos = at + 1;
      if (stack.length <= 1) {
        throw new SafeXmlError(`Unexpected closing tag </${name}>.`);
      }
      const top = stack.pop();
      if (top === undefined || top.name !== name) {
        throw new SafeXmlError(
          `Mismatched closing tag </${name}> (expected </${top?.name ?? ""}>).`,
        );
      }
      continue;
    }

    const attributes: SafeXmlAttribute[] = [];
    let selfClosing = false;
    while (at < len) {
      const c = xml.charCodeAt(at);
      if (isSpace(c)) {
        at += 1;
        continue;
      }
      if (c === 0x2f) {
        if (at + 1 >= len || xml.charCodeAt(at + 1) !== 0x3e) {
          throw new SafeXmlError(`Malformed self-closing tag <${name}>.`);
        }
        selfClosing = true;
        at += 2;
        break;
      }
      if (c === 0x3e) {
        at += 1;
        break;
      }
      const attrStart = at;
      while (at < len && isNameChar(xml.charCodeAt(at))) at += 1;
      const attrName = xml.slice(attrStart, at);
      if (attrName.length === 0) {
        throw new SafeXmlError(`Malformed attribute in <${name}>.`);
      }
      while (at < len && isSpace(xml.charCodeAt(at))) at += 1;
      if (at >= len || xml.charCodeAt(at) !== 0x3d) {
        throw new SafeXmlError(`Expected '=' after attribute ${attrName}.`);
      }
      at += 1;
      while (at < len && isSpace(xml.charCodeAt(at))) at += 1;
      if (at >= len) {
        throw new SafeXmlError(`Missing attribute value for ${attrName}.`);
      }
      const quote = xml.charAt(at);
      if (quote !== '"' && quote !== "'") {
        throw new SafeXmlError(`Unquoted attribute value for ${attrName}.`);
      }
      at += 1;
      const valStart = at;
      const valEnd = xml.indexOf(quote, valStart);
      if (valEnd < 0) {
        throw new SafeXmlError(`Unterminated attribute value for ${attrName}.`);
      }
      const rawVal = xml.slice(valStart, valEnd);
      attributes.push({
        name: attrName,
        localName: localOf(attrName),
        value: decodeHtmlEntities(rawVal, htmlEntities),
      });
      at = valEnd + 1;
    }
    pos = at;

    countNode();
    const element: SafeXmlElement = {
      kind: "element",
      name,
      localName: localOf(name),
      attributes,
      children: [],
    };
    const parent = stack[stack.length - 1];
    if (parent !== undefined) {
      parent.children.push(element);
    }
    if (!selfClosing) {
      if (stack.length >= XML_MAX_DEPTH) {
        throw new SafeXmlError("XML exceeds maximum element depth.");
      }
      stack.push(element);
    }
  }

  if (stack.length !== 1) {
    throw new SafeXmlError("Unclosed XML elements at end of document.");
  }

  const rootElement = root.children.find(
    (child): child is SafeXmlElement => child.kind === "element",
  );
  if (rootElement === undefined) {
    throw new SafeXmlError("XML document has no root element.");
  }
  return rootElement;
}

export function attrLocal(element: SafeXmlElement, localName: string): string | null {
  for (const attr of element.attributes) {
    if (attr.localName === localName) return attr.value;
  }
  return null;
}

export function childrenLocal(
  element: SafeXmlElement,
  localName: string,
): SafeXmlElement[] {
  const out: SafeXmlElement[] = [];
  for (const child of element.children) {
    if (child.kind === "element" && child.localName === localName) {
      out.push(child);
    }
  }
  return out;
}

export function descendantsLocal(
  root: SafeXmlElement,
  localName: string,
): SafeXmlElement[] {
  const out: SafeXmlElement[] = [];
  const stack: SafeXmlElement[] = [...root.children.filter((c): c is SafeXmlElement => c.kind === "element")].reverse();
  while (stack.length > 0) {
    const el = stack.pop();
    if (el === undefined) continue;
    if (el.localName === localName) {
      out.push(el);
    }
    for (let i = el.children.length - 1; i >= 0; i -= 1) {
      const child = el.children[i];
      if (child !== undefined && child.kind === "element") {
        stack.push(child);
      }
    }
  }
  return out;
}

export function innerTextOf(element: SafeXmlElement): string {
  const parts: string[] = [];
  const stack: SafeXmlNode[] = [...element.children].reverse();
  while (stack.length > 0) {
    const node = stack.pop();
    if (node === undefined) continue;
    if (node.kind === "text") {
      parts.push(node.value);
    } else {
      for (let i = node.children.length - 1; i >= 0; i -= 1) {
        const child = node.children[i];
        if (child !== undefined) stack.push(child);
      }
    }
  }
  return parts.join("");
}
