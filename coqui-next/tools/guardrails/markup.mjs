// These scanners preserve source offsets and keep quoted content out of tag and CSS structure.
export function decodeEntities(text) {
  const names = { nbsp: " ", amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", ntilde: "ñ", Ntilde: "Ñ" };
  return text.replace(/&(#x[\da-f]+|#\d+|[a-z]+);/gi, (match, name) => {
    if (name[0] !== "#") return Object.hasOwn(names, name) ? names[name] : match;
    const code = name[1].toLowerCase() === "x" ? parseInt(name.slice(2), 16) : Number(name.slice(1));
    return code <= 0x10ffff ? String.fromCodePoint(code) : match;
  });
}

export function* htmlTokens(text) {
  const scan = /<!--[\s\S]*?(?:-->|$)|<![^>]*>|<\/?[a-z][\w:-]*(?:[^<>"']|"[^"]*"|'[^']*')*>|[^<]+|</gi;
  let raw;
  let templateDepth = 0;
  for (const match of text.matchAll(scan)) {
    const value = match[0];
    const matchTag = /^<(\/?)([a-z][\w:-]*)/i.exec(value);
    const tag = matchTag?.[2].toLowerCase();
    const closing = Boolean(matchTag?.[1]);
    if (raw) {
      if (closing && tag === raw.tag) {
        if (tag === "style") yield { tag, closing, attributes: new Map(), text: "",
          css: text.slice(raw.start, match.index), offset: raw.start };
        if (tag === "script" && raw.inline) yield { tag, closing, attributes: new Map(), text: "",
          script: text.slice(raw.start, match.index), offset: raw.start };
        raw = undefined;
      }
      continue;
    }
    if (!closing && ["script", "style", "textarea", "title", "xmp", "iframe", "noembed", "noscript", "noframes"].includes(tag))
      raw = { tag, start: match.index + value.length };
    if (tag === "template") templateDepth += closing ? -Number(templateDepth > 0) : 1;
    if (templateDepth || value.startsWith("<!") || (value.startsWith("<") && !tag)) continue;
    const attributes = new Map();
    if (tag && !closing) {
      const attr = /([^\s=<>/"']+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s<>]+)))?/g;
      for (const [, name, double, single, bare] of value.slice(matchTag[0].length, -1).matchAll(attr)) {
        const key = name.toLowerCase();
        // HTML uses the first duplicate attribute.
        if (!attributes.has(key)) attributes.set(key, decodeEntities(double ?? single ?? bare ?? ""));
      }
    }
    if (raw && tag === "script") {
      const type = (attributes.get("type") ?? "").split(";")[0].trim();
      raw.inline = !attributes.has("src") && /^(?:|module|(?:text|application)\/(?:x-)?(?:java|ecma)script)$/i.test(type);
    }
    yield { tag, closing, attributes, text: tag ? "" : decodeEntities(value), offset: match.index };
  }
}

export function* htmlStyles(text) {
  for (const { attributes, css, offset } of htmlTokens(text)) {
    if (css !== undefined) yield { css, offset };
    if (attributes.has("style")) yield { css: attributes.get("style"), offset };
  }
}

export function* cssDeclarations(text) {
  const scopes = [];
  const masked = text.replace(/\/\*[\s\S]*?(?:\*\/|$)|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g,
    (match) => match.startsWith("/*") ? match.replace(/[^\r\n]/g, " ") : match);
  const tokens = /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\\.|[{};()[\]]/g;
  let start = 0;
  let nested = 0;
  function declaration(end) {
    const chunk = masked.slice(start, end);
    const property = /^\s*([-\w]+)\s*:\s*/.exec(chunk);
    if (!property) return undefined;
    return {
      property: property[1].toLowerCase(),
      value: chunk.slice(property[0].length).trim(),
      offset: start + chunk.search(/\S/),
      scopes: [...scopes],
    };
  }
  for (const match of masked.matchAll(tokens)) {
    const token = match[0];
    if (token === "(" || token === "[") nested++;
    if (token === ")" || token === "]") nested--;
    if (nested) continue;
    if (token === "{") scopes.push(masked.slice(start, match.index).trim());
    if (token === ";" || token === "}") {
      const rule = declaration(match.index);
      if (rule) yield rule;
      if (token === "}") scopes.pop();
    }
    if (token === "{" || token === "}" || token === ";") start = match.index + 1;
  }
  const rule = declaration(masked.length);
  if (rule) yield rule;
}
