export const WINDOWS_1252_HIGH: Readonly<Record<number, number>> = {
  0x80: 0x20ac,
  0x82: 0x201a,
  0x83: 0x0192,
  0x84: 0x201e,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x88: 0x02c6,
  0x89: 0x2030,
  0x8a: 0x0160,
  0x8b: 0x2039,
  0x8c: 0x0152,
  0x8e: 0x017d,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201c,
  0x94: 0x201d,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x98: 0x02dc,
  0x99: 0x2122,
  0x9a: 0x0161,
  0x9b: 0x203a,
  0x9c: 0x0153,
  0x9e: 0x017e,
  0x9f: 0x0178,
};

const PDF_DOC_HIGH: Readonly<Record<number, number>> = {
  0x18: 0x02d8,
  0x19: 0x02c7,
  0x1a: 0x02c6,
  0x1b: 0x02d9,
  0x1c: 0x02dd,
  0x1d: 0x02db,
  0x1e: 0x02da,
  0x1f: 0x02dc,
  0x80: 0x2022,
  0x81: 0x2020,
  0x82: 0x2021,
  0x83: 0x2026,
  0x84: 0x2014,
  0x85: 0x2013,
  0x86: 0x0192,
  0x87: 0x2044,
  0x88: 0x2039,
  0x89: 0x203a,
  0x8a: 0x2212,
  0x8b: 0x2030,
  0x8c: 0x201e,
  0x8d: 0x201c,
  0x8e: 0x201d,
  0x8f: 0x2018,
  0x90: 0x2019,
  0x91: 0x201a,
  0x92: 0x2122,
  0x93: 0xfb01,
  0x94: 0xfb02,
  0x95: 0x0141,
  0x96: 0x0152,
  0x97: 0x0160,
  0x98: 0x0178,
  0x99: 0x017d,
  0x9a: 0x0131,
  0x9b: 0x0142,
  0x9c: 0x0153,
  0x9d: 0x0161,
  0x9e: 0x017e,
  0x9f: 0xfffd,
};

export function pdfDocCodePoint(byte: number): number {
  return PDF_DOC_HIGH[byte] ?? byte;
}

const MAC_ROMAN_HIGH: readonly number[] = [
  0x00c4, 0x00c5, 0x00c7, 0x00c9, 0x00d1, 0x00d6, 0x00dc, 0x00e1,
  0x00e0, 0x00e2, 0x00e4, 0x00e3, 0x00e5, 0x00e7, 0x00e9, 0x00e8,
  0x00ea, 0x00eb, 0x00ed, 0x00ec, 0x00ee, 0x00ef, 0x00f1, 0x00f3,
  0x00f2, 0x00f4, 0x00f6, 0x00f5, 0x00fa, 0x00f9, 0x00fb, 0x00fc,
  0x2020, 0x00b0, 0x00a2, 0x00a3, 0x00a7, 0x2022, 0x00b6, 0x00df,
  0x00ae, 0x00a9, 0x2122, 0x00b4, 0x00a8, 0x2260, 0x00c6, 0x00d8,
  0x221e, 0x00b1, 0x2264, 0x2265, 0x00a5, 0x00b5, 0x2202, 0x2211,
  0x220f, 0x03c0, 0x222b, 0x00aa, 0x00ba, 0x03a9, 0x00e6, 0x00f8,
  0x00bf, 0x00a1, 0x00ac, 0x221a, 0x0192, 0x2248, 0x2206, 0x00ab,
  0x00bb, 0x2026, 0x00a0, 0x00c0, 0x00c3, 0x00d5, 0x0152, 0x0153,
  0x2013, 0x2014, 0x201c, 0x201d, 0x2018, 0x2019, 0x00f7, 0x25ca,
  0x00ff, 0x0178, 0x2044, 0x00a4, 0x2039, 0x203a, 0xfb01, 0xfb02,
  0x2021, 0x00b7, 0x201a, 0x201e, 0x2030, 0x00c2, 0x00ca, 0x00c1,
  0x00cb, 0x00c8, 0x00cd, 0x00ce, 0x00cf, 0x00cc, 0x00d3, 0x00d4,
  0xf8ff, 0x00d2, 0x00da, 0x00db, 0x00d9, 0x0131, 0x02c6, 0x02dc,
  0x00af, 0x02d8, 0x02d9, 0x02da, 0x00b8, 0x02dd, 0x02db, 0x02c7,
];

const STANDARD_HIGH: Readonly<Record<number, number>> = {
  0xa1: 0x00a1,
  0xa2: 0x00a2,
  0xa3: 0x00a3,
  0xa4: 0x2044,
  0xa5: 0x00a5,
  0xa6: 0x0192,
  0xa7: 0x00a7,
  0xa8: 0x00a4,
  0xa9: 0x0027,
  0xaa: 0x201c,
  0xab: 0x00ab,
  0xac: 0x2039,
  0xad: 0x203a,
  0xae: 0xfb01,
  0xaf: 0xfb02,
  0xb1: 0x2013,
  0xb2: 0x2020,
  0xb3: 0x2021,
  0xb4: 0x00b7,
  0xb6: 0x00b6,
  0xb7: 0x2022,
  0xb8: 0x201a,
  0xb9: 0x201e,
  0xba: 0x201d,
  0xbb: 0x00bb,
  0xbc: 0x2026,
  0xbd: 0x2030,
  0xbf: 0x00bf,
  0xc1: 0x0060,
  0xc2: 0x00b4,
  0xc3: 0x02c6,
  0xc4: 0x02dc,
  0xc5: 0x00af,
  0xc6: 0x02d8,
  0xc7: 0x02d9,
  0xc8: 0x00a8,
  0xca: 0x02da,
  0xcb: 0x00b8,
  0xcd: 0x02dd,
  0xce: 0x02db,
  0xcf: 0x02c7,
  0xd0: 0x2014,
  0xe1: 0x00c6,
  0xe3: 0x00aa,
  0xe8: 0x0141,
  0xe9: 0x00d8,
  0xea: 0x0152,
  0xeb: 0x00ba,
  0xf1: 0x00e6,
  0xf5: 0x0131,
  0xf8: 0x0142,
  0xf9: 0x00f8,
  0xfa: 0x0153,
  0xfb: 0x00df,
};

function ascii(code: number): string | null {
  return code >= 0x20 && code <= 0x7e ? String.fromCharCode(code) : null;
}

export const WIN_ANSI_ENCODING: readonly (string | null)[] = Array.from(
  { length: 256 },
  (_, code) => {
    if (code < 0x80) return ascii(code);
    if (code === 0xad) return "-";
    if (code >= 0xa0) return String.fromCharCode(code);
    const mapped = WINDOWS_1252_HIGH[code];
    return mapped === undefined ? null : String.fromCharCode(mapped);
  },
);

export const MAC_ROMAN_ENCODING: readonly (string | null)[] = Array.from(
  { length: 256 },
  (_, code) =>
    code < 0x80
      ? ascii(code)
      : String.fromCharCode(MAC_ROMAN_HIGH[code - 0x80] ?? 0xfffd),
);

export const STANDARD_ENCODING: readonly (string | null)[] = Array.from(
  { length: 256 },
  (_, code) => {
    if (code === 0x27) return "’";
    if (code === 0x60) return "‘";
    if (code < 0x80) return ascii(code);
    const mapped = STANDARD_HIGH[code];
    return mapped === undefined ? null : String.fromCharCode(mapped);
  },
);

const ASCII_NAMES =
  "space exclam quotedbl numbersign dollar percent ampersand quotesingle " +
  "parenleft parenright asterisk plus comma hyphen period slash zero one two " +
  "three four five six seven eight nine colon semicolon less equal greater " +
  "question at A B C D E F G H I J K L M N O P Q R S T U V W X Y Z " +
  "bracketleft backslash bracketright asciicircum underscore grave a b c d e " +
  "f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright " +
  "asciitilde";

const LATIN1_NAMES =
  "nbspace exclamdown cent sterling currency yen brokenbar section dieresis " +
  "copyright ordfeminine guillemotleft logicalnot sfthyphen registered " +
  "macron degree plusminus twosuperior threesuperior acute mu paragraph " +
  "periodcentered cedilla onesuperior ordmasculine guillemotright " +
  "onequarter onehalf threequarters questiondown Agrave Aacute Acircumflex " +
  "Atilde Adieresis Aring AE Ccedilla Egrave Eacute Ecircumflex Edieresis " +
  "Igrave Iacute Icircumflex Idieresis Eth Ntilde Ograve Oacute Ocircumflex " +
  "Otilde Odieresis multiply Oslash Ugrave Uacute Ucircumflex Udieresis " +
  "Yacute Thorn germandbls agrave aacute acircumflex atilde adieresis aring " +
  "ae ccedilla egrave eacute ecircumflex edieresis igrave iacute icircumflex " +
  "idieresis eth ntilde ograve oacute ocircumflex otilde odieresis divide " +
  "oslash ugrave uacute ucircumflex udieresis yacute thorn ydieresis";

const LATIN_EXTENDED_NAMES =
  "Amacron amacron Abreve abreve Aogonek aogonek Cacute cacute Ccircumflex " +
  "ccircumflex Cdotaccent cdotaccent Ccaron ccaron Dcaron dcaron Dcroat " +
  "dcroat Emacron emacron Ebreve ebreve Edotaccent edotaccent Eogonek " +
  "eogonek Ecaron ecaron Gcircumflex gcircumflex Gbreve gbreve Gdotaccent " +
  "gdotaccent Gcommaaccent gcommaaccent Hcircumflex hcircumflex Hbar hbar " +
  "Itilde itilde Imacron imacron Ibreve ibreve Iogonek iogonek Idotaccent " +
  "dotlessi IJ ij Jcircumflex jcircumflex Kcommaaccent kcommaaccent " +
  "kgreenlandic Lacute lacute Lcommaaccent lcommaaccent Lcaron lcaron Ldot " +
  "ldot Lslash lslash Nacute nacute Ncommaaccent ncommaaccent Ncaron ncaron " +
  "napostrophe Eng eng Omacron omacron Obreve obreve Ohungarumlaut " +
  "ohungarumlaut OE oe Racute racute Rcommaaccent rcommaaccent Rcaron " +
  "rcaron Sacute sacute Scircumflex scircumflex Scedilla scedilla Scaron " +
  "scaron Tcommaaccent tcommaaccent Tcaron tcaron Tbar tbar Utilde utilde " +
  "Umacron umacron Ubreve ubreve Uring uring Uhungarumlaut uhungarumlaut " +
  "Uogonek uogonek Wcircumflex wcircumflex Ycircumflex ycircumflex " +
  "Ydieresis Zacute zacute Zdotaccent zdotaccent Zcaron zcaron longs";

const OTHER_GLYPH_NAMES: Readonly<Record<string, number>> = {
  iexclam: 0x00a1,
  softhyphen: 0x00ad,
  middot: 0x00b7,
  Tcedilla: 0x0162,
  tcedilla: 0x0163,
  florin: 0x0192,
  circumflex: 0x02c6,
  caron: 0x02c7,
  breve: 0x02d8,
  dotaccent: 0x02d9,
  ring: 0x02da,
  ogonek: 0x02db,
  tilde: 0x02dc,
  hungarumlaut: 0x02dd,
  figuredash: 0x2012,
  endash: 0x2013,
  emdash: 0x2014,
  horizontalbar: 0x2015,
  quoteleft: 0x2018,
  quoteright: 0x2019,
  quotesinglbase: 0x201a,
  quotereversed: 0x201b,
  quotedblleft: 0x201c,
  quotedblright: 0x201d,
  quotedblbase: 0x201e,
  dagger: 0x2020,
  daggerdbl: 0x2021,
  bullet: 0x2022,
  ellipsis: 0x2026,
  perthousand: 0x2030,
  minute: 0x2032,
  second: 0x2033,
  guilsinglleft: 0x2039,
  guilsinglright: 0x203a,
  fraction: 0x2044,
  Euro: 0x20ac,
  trademark: 0x2122,
  minus: 0x2212,
};

const LIGATURE_NAMES: Readonly<Record<string, string>> = {
  ff: "ff",
  fi: "fi",
  fl: "fl",
  ffi: "ffi",
  ffl: "ffl",
};

const GLYPH_NAMES: Readonly<Record<string, string>> = (() => {
  const out: Record<string, string> = {};
  const addRun = (names: string, first: number): void => {
    let code = first;
    for (const name of names.split(" ")) {
      out[name] = String.fromCharCode(code);
      code += 1;
    }
  };
  addRun(ASCII_NAMES, 0x20);
  addRun(LATIN1_NAMES, 0xa0);
  addRun(LATIN_EXTENDED_NAMES, 0x100);
  for (const [key, code] of Object.entries(OTHER_GLYPH_NAMES)) {
    out[key] = String.fromCharCode(code);
  }
  for (const [key, val] of Object.entries(LIGATURE_NAMES)) {
    out[key] = val;
  }
  return out;
})();

const UNI_NAME_RE = /^uni((?:[0-9A-Fa-f]{4})+)$/;
const U_NAME_RE = /^u([0-9A-Fa-f]{4,6})$/;

export function glyphText(name: string): string | null {
  const known = Object.hasOwn(GLYPH_NAMES, name) ? GLYPH_NAMES[name] : undefined;
  if (known !== undefined) return known;

  const uni = UNI_NAME_RE.exec(name);
  if (uni?.[1] !== undefined) {
    const hex = uni[1];
    const codes: number[] = [];
    for (let i = 0; i < hex.length; i += 4) {
      codes.push(Number.parseInt(hex.slice(i, i + 4), 16));
    }
    return String.fromCharCode(...codes);
  }

  const u = U_NAME_RE.exec(name);
  if (u?.[1] !== undefined) {
    const code = Number.parseInt(u[1], 16);
    return code <= 0x10ffff ? String.fromCodePoint(code) : null;
  }

  const dot = name.indexOf(".");
  if (dot > 0) return glyphText(name.slice(0, dot));
  if (name.includes("_")) {
    const parts: string[] = [];
    for (const part of name.split("_")) {
      const mapped = Object.hasOwn(GLYPH_NAMES, part) ? GLYPH_NAMES[part] : undefined;
      if (mapped === undefined) return null;
      parts.push(mapped);
    }
    return parts.join("");
  }
  return null;
}

const LIGATURES = ["ff", "fi", "fl", "ffi", "ffl", "st", "st"] as const;
const LIGATURE_RE = /[\ufb00-\ufb06]/g;

export function expandLigatures(text: string): string {
  return text.replace(
    LIGATURE_RE,
    (match) => LIGATURES[match.charCodeAt(0) - 0xfb00] ?? match,
  );
}

const HTML5_NAMED_ENTITIES: Readonly<Record<string, string>> = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: "\u00a0",
  ensp: "\u2002",
  emsp: "\u2003",
  thinsp: "\u2009",
  zwnj: "\u200c",
  zwj: "\u200d",
  iexcl: "¡",
  iquest: "¿",
  cent: "¢",
  pound: "£",
  curren: "¤",
  yen: "¥",
  brvbar: "¦",
  sect: "§",
  uml: "¨",
  copy: "©",
  ordf: "ª",
  laquo: "«",
  not: "¬",
  shy: "\u00ad",
  reg: "®",
  macr: "¯",
  deg: "°",
  plusmn: "±",
  sup2: "²",
  sup3: "³",
  acute: "´",
  micro: "µ",
  para: "¶",
  middot: "·",
  cedil: "¸",
  sup1: "¹",
  ordm: "º",
  raquo: "»",
  frac14: "¼",
  frac12: "½",
  frac34: "¾",
  times: "×",
  divide: "÷",
  ndash: "–",
  mdash: "—",
  lsquo: "‘",
  rsquo: "’",
  sbquo: "‚",
  ldquo: "“",
  rdquo: "”",
  bdquo: "„",
  dagger: "†",
  Dagger: "‡",
  bull: "•",
  hellip: "…",
  permil: "‰",
  prime: "′",
  Prime: "″",
  lsaquo: "‹",
  rsaquo: "›",
  euro: "€",
  trade: "™",
  Agrave: "À",
  Aacute: "Á",
  Acirc: "Â",
  Atilde: "Ã",
  Auml: "Ä",
  Aring: "Å",
  AElig: "Æ",
  Ccedil: "Ç",
  Egrave: "È",
  Eacute: "É",
  Ecirc: "Ê",
  Euml: "Ë",
  Igrave: "Ì",
  Iacute: "Í",
  Icirc: "Î",
  Iuml: "Ï",
  ETH: "Ð",
  Ntilde: "Ñ",
  Ograve: "Ò",
  Oacute: "Ó",
  Ocirc: "Ô",
  Otilde: "Õ",
  Ouml: "Ö",
  Oslash: "Ø",
  Ugrave: "Ù",
  Uacute: "Ú",
  Ucirc: "Û",
  Uuml: "Ü",
  Yacute: "Ý",
  THORN: "Þ",
  szlig: "ß",
  agrave: "à",
  aacute: "á",
  acirc: "â",
  atilde: "ã",
  auml: "ä",
  aring: "å",
  aelig: "æ",
  ccedil: "ç",
  egrave: "è",
  eacute: "é",
  ecirc: "ê",
  euml: "ë",
  igrave: "ì",
  iacute: "í",
  icirc: "î",
  iuml: "ï",
  eth: "ð",
  ntilde: "ñ",
  ograve: "ò",
  oacute: "ó",
  ocirc: "ô",
  otilde: "õ",
  ouml: "ö",
  oslash: "ø",
  ugrave: "ù",
  uacute: "ú",
  ucirc: "û",
  uuml: "ü",
  yacute: "ý",
  thorn: "þ",
  yuml: "ÿ",
  OElig: "Œ",
  oelig: "œ",
  Scaron: "Š",
  scaron: "š",
  Yuml: "Ÿ",
};

const XML_ENTITY_RE = /&(#[xX][0-9A-Fa-f]{1,8}|#[0-9]{1,8}|[A-Za-z][A-Za-z0-9]{0,31});/g;

export function decodeHtmlEntities(raw: string, htmlMode = true): string {
  if (!raw.includes("&")) return raw;
  return raw.replace(XML_ENTITY_RE, (full, body: string) => {
    if (!body.startsWith("#")) {
      if (htmlMode) {
        return Object.hasOwn(HTML5_NAMED_ENTITIES, body)
          ? (HTML5_NAMED_ENTITIES[body] ?? full)
          : full;
      }
      if (body === "amp") return "&";
      if (body === "lt") return "<";
      if (body === "gt") return ">";
      if (body === "quot") return '"';
      if (body === "apos") return "'";
      return full;
    }
    const hex = body.startsWith("#x") || body.startsWith("#X");
    let code = Number.parseInt(body.slice(hex ? 2 : 1), hex ? 16 : 10);
    if (!Number.isFinite(code)) return full;
    code = WINDOWS_1252_HIGH[code] ?? code;
    const valid =
      code > 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff);
    return valid ? String.fromCodePoint(code) : "\ufffd";
  });
}

export function decodeCharset(bytes: Uint8Array, charset: string | null): string {
  let text: string;
  if (charset === "iso-8859-1" || charset === "iso_8859-1" || charset === "latin1") {
    text = decodeLatin1(bytes);
  } else if (charset === "windows-1252" || charset === "cp1252") {
    const out: string[] = [];
    for (const b of bytes) {
      out.push(String.fromCharCode(WINDOWS_1252_HIGH[b] ?? b));
    }
    text = out.join("");
  } else if (charset === "us-ascii" || charset === "ascii") {
    const out: string[] = [];
    for (const b of bytes) {
      out.push(b < 0x80 ? String.fromCharCode(b) : "\ufffd");
    }
    text = out.join("");
  } else {
    text = new TextDecoder("utf-8", { fatal: false }).decode(bytes);
  }
  return text.startsWith("\ufeff") ? text.slice(1) : text;
}

export function decodeLatin1(bytes: Uint8Array): string {
  const chunks: string[] = [];
  for (let i = 0; i < bytes.length; i += 8192) {
    const slice = bytes.subarray(i, Math.min(bytes.length, i + 8192));
    chunks.push(String.fromCharCode(...slice));
  }
  return chunks.join("");
}

export function decodeXmlBytes(data: Uint8Array, strictUtf8 = false): string {
  if (data.length >= 2 && data[0] === 0xff && data[1] === 0xfe) {
    const units: number[] = [];
    for (let i = 2; i + 1 < data.length; i += 2) {
      units.push((data[i] ?? 0) | ((data[i + 1] ?? 0) << 8));
    }
    return String.fromCharCode(...units);
  }
  if (data.length >= 2 && data[0] === 0xfe && data[1] === 0xff) {
    const units: number[] = [];
    for (let i = 2; i + 1 < data.length; i += 2) {
      units.push(((data[i] ?? 0) << 8) | (data[i + 1] ?? 0));
    }
    return String.fromCharCode(...units);
  }
  let text: string;
  try {
    text = new TextDecoder("utf-8", { fatal: true }).decode(data);
  } catch (err: unknown) {
    if (strictUtf8) throw err;
    text = decodeLatin1(data);
  }
  return text.startsWith("\ufeff") ? text.slice(1) : text;
}
