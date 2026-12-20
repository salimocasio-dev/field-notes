import path from "node:path";
import { pathToFileURL } from "node:url";
import type { Transferable as WorkerThreadTransferable } from "node:worker_threads";
import { deflateRawSync, deflateSync } from "node:zlib";
import { describe, expect, it, vi } from "vitest";
import { SPANISH } from "@coqui/contracts";
import {
  ImportFailure,
  LibraryWording,
  WorkerPolicyViolationError,
  WorkerUnavailableError,
  assertPlainTextDocumentAst,
  astToParsedBook,
  createDefaultDocumentParser,
  createInProcessIsolatedDocumentParser,
  createWebWorkerDocumentParser,
  installRestrictiveWorkerPolicy,
  parseDocumentRequest,
  parseWebPageAddress,
  sharedWebAddress,
} from "../src/index.ts";
import { PDF_MAX_STREAM_BYTES } from "../src/parsers/pdf-content.ts";
import { ZIP_LIMITS } from "../src/parsers/safe-zip.ts";
import { decodeHtmlEntities } from "../src/parsers/text-encodings.ts";
import { parsePastedToAst, parseTxtToAst } from "../src/parsers/text-parser.ts";

const UTF8 = new TextEncoder();

interface ZipFixtureEntry {
  readonly name: string;
  readonly data: Uint8Array;
  readonly compress?: boolean;
  readonly flags?: number;
  readonly spoofUncompressedSize?: number;
}

function buildZip(entries: readonly ZipFixtureEntry[]): Uint8Array {
  const localParts: Uint8Array[] = [];
  const centralParts: Uint8Array[] = [];
  let offset = 0;

  for (const entry of entries) {
    const nameBytes = UTF8.encode(entry.name);
    const payload = entry.compress ? deflateRawSync(entry.data) : entry.data;
    const method = entry.compress ? 8 : 0;
    const flags = entry.flags ?? 0;
    const uncompSize = entry.spoofUncompressedSize ?? entry.data.length;

    const local = new Uint8Array(30 + nameBytes.length + payload.length);
    const lv = new DataView(local.buffer);
    lv.setUint32(0, 0x04034b50, true);
    lv.setUint16(4, 20, true);
    lv.setUint16(6, flags, true);
    lv.setUint16(8, method, true);
    lv.setUint32(18, payload.length, true);
    lv.setUint32(22, uncompSize, true);
    lv.setUint16(26, nameBytes.length, true);
    local.set(nameBytes, 30);
    local.set(payload, 30 + nameBytes.length);
    localParts.push(local);

    const central = new Uint8Array(46 + nameBytes.length);
    const cv = new DataView(central.buffer);
    cv.setUint32(0, 0x02014b50, true);
    cv.setUint16(4, 20, true);
    cv.setUint16(6, 20, true);
    cv.setUint16(8, flags, true);
    cv.setUint16(10, method, true);
    cv.setUint32(20, payload.length, true);
    cv.setUint32(24, uncompSize, true);
    cv.setUint16(28, nameBytes.length, true);
    cv.setUint32(42, offset, true);
    central.set(nameBytes, 46);
    centralParts.push(central);

    offset += local.length;
  }

  const centralSize = centralParts.reduce((sum, p) => sum + p.length, 0);
  const eocd = new Uint8Array(22);
  const ev = new DataView(eocd.buffer);
  ev.setUint32(0, 0x06054b50, true);
  ev.setUint16(8, entries.length, true);
  ev.setUint16(10, entries.length, true);
  ev.setUint32(12, centralSize, true);
  ev.setUint32(16, offset, true);

  const total = offset + centralSize + eocd.length;
  const out = new Uint8Array(total);
  let pos = 0;
  for (const part of [...localParts, ...centralParts, eocd]) {
    out.set(part, pos);
    pos += part.length;
  }
  return out;
}

function buildValidEpub(options: { hostile?: boolean; drmLocked?: boolean } = {}): Uint8Array {
  const xhtmlBody = options.hostile
    ? `<!DOCTYPE foo [
        <!ENTITY xxe SYSTEM "file:///etc/passwd">
        <!ENTITY lol "lol">
        <!ENTITY lol2 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">
        <!ENTITY lol3 "&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;">
      ]>
      <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Evil</title><script>fetch("https://evil.invalid"); window.evil = true;</script></head><body><h1>Capítulo Seguro</h1><p onclick="Android.steal()"><img src="x" onerror="fetch('https://evil.invalid/img')"/><svg onload="Capacitor.Plugins.Steal.run()"><script>alert(1)</script></svg>Hola &xxe; &lol3; mundo.</p><iframe srcdoc="&lt;script&gt;alert(2)&lt;/script&gt;"></iframe></body></html>`
    : `<html xmlns="http://www.w3.org/1999/xhtml"><body><h1>Capítulo Uno</h1><p>El café está caliente.</p><p>Mañana vamos al parque.</p></body></html>`;

  const entries: ZipFixtureEntry[] = [
    {
      name: "mimetype",
      data: UTF8.encode("application/epub+zip"),
    },
    {
      name: "META-INF/container.xml",
      data: UTF8.encode(
        `<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>`,
      ),
    },
    {
      name: "OEBPS/content.opf",
      data: UTF8.encode(
        `<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Libro Prueba</dc:title><dc:creator>Autor</dc:creator></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="ch1"/></spine></package>`,
      ),
    },
    {
      name: "OEBPS/nav.xhtml",
      data: UTF8.encode(
        `<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol><li><a href="ch1.xhtml">Capítulo Uno</a></li></ol></nav></body></html>`,
      ),
    },
    {
      name: "OEBPS/ch1.xhtml",
      data: UTF8.encode(xhtmlBody),
      compress: true,
    },
  ];
  if (options.drmLocked) {
    entries.push({
      name: "META-INF/encryption.xml",
      data: UTF8.encode(
        `<encryption><EncryptedData><EncryptionMethod Algorithm="http://ns.adobe.com/adept"/></EncryptedData></encryption>`,
      ),
    });
  }
  return buildZip(entries);
}

function buildValidDocx(options: { hostile?: boolean } = {}): Uint8Array {
  const rels = `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>`;
  const core = `<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Documento Word</dc:title><dc:creator>Elena</dc:creator></cp:coreProperties>`;
  const styles = `<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style></w:styles>`;
  const hostileFragment = options.hostile
    ? `<w:del><w:r><w:delText>BORRADO </w:delText></w:r></w:del><w:r><w:instrText>MACROBUTTON evilMacro javascript:fetch('https://evil.invalid')</w:instrText></w:r><w:r><w:t>&lt;script&gt;fetch('https://evil.invalid')&lt;/script&gt; &xxe; Texto Word seguro.</w:t></w:r>`
    : `<w:r><w:t>Primer párrafo en español.</w:t></w:r>`;
  const doctype = options.hostile
    ? `<!DOCTYPE foo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>`
    : "";
  const documentXml = `${doctype}<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Inicio</w:t></w:r></w:p><w:p>${hostileFragment}</w:p></w:body></w:document>`;

  return buildZip([
    { name: "_rels/.rels", data: UTF8.encode(rels), compress: true },
    { name: "docProps/core.xml", data: UTF8.encode(core), compress: true },
    { name: "word/styles.xml", data: UTF8.encode(styles), compress: true },
    { name: "word/document.xml", data: UTF8.encode(documentXml), compress: true },
  ]);
}

function buildPdf(options: {
  flate?: boolean;
  flateBomb?: boolean;
  hostile?: boolean;
  encrypted?: boolean;
  includeScannedPage?: boolean;
}): Uint8Array {
  const objects: { readonly id: number; readonly body: string | Uint8Array }[] = [];

  const pagesKids = options.includeScannedPage ? "2 0 R 5 0 R" : "2 0 R";
  const hostileActions = options.hostile
    ? "/OpenAction << /S /JavaScript /JS (app.alert('xss'); fetch('https://evil.invalid')) >> /AA << /O << /S /Launch /F (/bin/sh) >> >> /Names << /JavaScript << /Names [(evil) << /S /URI /URI (https://evil.invalid) >>] >> >>"
    : "";
  objects.push({
    id: 1,
    body: `<< /Type /Catalog /Pages 6 0 R ${hostileActions} >>`,
  });
  objects.push({
    id: 2,
    body: `<< /Type /Page /Parent 6 0 R /Resources << /Font << /F1 4 0 R >> >> /Contents 3 0 R /Annots [<< /Type /Annot /Subtype /Link /A << /S /URI /URI (https://evil.invalid) >> >>] >>`,
  });

  const textStream = options.hostile
    ? "BT /F1 12 Tf 72 720 Td (<script>webkit.messageHandlers.x.postMessage(1)</script> Texto seguro.) Tj ET"
    : "BT /F1 12 Tf 72 720 Td (Hola \\(caf\\351\\) desde PDF.) Tj ET";
  const rawStreamBytes = options.flateBomb
    ? new Uint8Array(PDF_MAX_STREAM_BYTES + 64 * 1024)
    : UTF8.encode(textStream);
  if (options.flate || options.flateBomb) {
    const compressed = deflateSync(rawStreamBytes);
    const header = UTF8.encode(`<< /Length ${String(compressed.length)} /Filter /FlateDecode >>\nstream\n`);
    const footer = UTF8.encode("\nendstream");
    const combined = new Uint8Array(header.length + compressed.length + footer.length);
    combined.set(header, 0);
    combined.set(compressed, header.length);
    combined.set(footer, header.length + compressed.length);
    objects.push({ id: 3, body: combined });
  } else {
    objects.push({
      id: 3,
      body: `<< /Length ${String(rawStreamBytes.length)} >>\nstream\n${textStream}\nendstream`,
    });
  }

  objects.push({
    id: 4,
    body: `<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>`,
  });

  if (options.includeScannedPage) {
    objects.push({
      id: 5,
      body: `<< /Type /Page /Parent 6 0 R /Resources << /XObject << /Im1 7 0 R >> >> /Contents 8 0 R >>`,
    });
  }

  objects.push({
    id: 6,
    body: `<< /Type /Pages /Count ${options.includeScannedPage ? "2" : "1"} /Kids [${pagesKids}] >>`,
  });

  if (options.includeScannedPage) {
    objects.push({
      id: 7,
      body: `<< /Type /XObject /Subtype /Image /Width 10 /Height 10 /Length 4 >>\nstream\n1234\nendstream`,
    });
    const scanStream = "q 100 0 0 100 0 0 cm /Im1 Do Q";
    objects.push({
      id: 8,
      body: `<< /Length ${String(scanStream.length)} >>\nstream\n${scanStream}\nendstream`,
    });
  }

  const infoId = 9;
  objects.push({
    id: infoId,
    body: `<< /Title (Libro PDF) /Author (Coqui) >>`,
  });

  objects.sort((a, b) => a.id - b.id);

  const chunks: Uint8Array[] = [UTF8.encode("%PDF-1.4\n")];
  const offsets = new Map<number, number>();
  let pos = chunks[0]?.length ?? 0;

  for (const obj of objects) {
    offsets.set(obj.id, pos);
    const open = UTF8.encode(`${String(obj.id)} 0 obj\n`);
    const bodyBytes = typeof obj.body === "string" ? UTF8.encode(obj.body) : obj.body;
    const close = UTF8.encode("\nendobj\n");
    chunks.push(open, bodyBytes, close);
    pos += open.length + bodyBytes.length + close.length;
  }

  const xrefPos = pos;
  const maxId = Math.max(...objects.map((o) => o.id));
  const xrefLines = [`xref\n0 ${String(maxId + 1)}\n0000000000 65535 f \n`];
  for (let id = 1; id <= maxId; id += 1) {
    const off = offsets.get(id);
    if (off !== undefined) {
      xrefLines.push(`${String(off).padStart(10, "0")} 00000 n \n`);
    } else {
      xrefLines.push("0000000000 65535 f \n");
    }
  }
  const trailer = `trailer\n<< /Size ${String(maxId + 1)} /Root 1 0 R /Info ${String(infoId)} 0 R ${options.encrypted ? "/Encrypt << /Filter /Standard >>" : ""} >>\nstartxref\n${String(xrefPos)}\n%%EOF`;
  chunks.push(UTF8.encode(xrefLines.join("") + trailer));

  const out = new Uint8Array(chunks.reduce((s, c) => s + c.length, 0));
  let writePos = 0;
  for (const c of chunks) {
    out.set(c, writePos);
    writePos += c.length;
  }
  return out;
}

describe("Document parsers, worker policy & isolation security", () => {
  it("parses valid EPUB, DOCX, PDF (with FlateDecode & mixed scanned pages), HTML, TXT, and pasted text into PlainTextDocumentAst", async () => {
    const parser = createInProcessIsolatedDocumentParser();

    const epubAst = assertPlainTextDocumentAst(
      await parser.parse({ kind: "epub", fileName: "book.epub", bytes: buildValidEpub() }),
    );
    expect(epubAst.title).toBe("Libro Prueba");
    expect(epubAst.chapters[0]?.blocks.some((b) => b.text.includes("café"))).toBe(true);

    const docxAst = assertPlainTextDocumentAst(
      await parser.parse({ kind: "docx", fileName: "notes.docx", bytes: buildValidDocx() }),
    );
    expect(docxAst.title).toBe("Documento Word");
    expect(docxAst.chapters[0]?.blocks.some((b) => b.text.includes("Primer párrafo"))).toBe(true);

    const pdfAst = assertPlainTextDocumentAst(
      await parser.parse({
        kind: "pdf",
        fileName: "doc.pdf",
        bytes: buildPdf({ flate: true, includeScannedPage: true }),
      }),
    );
    expect(pdfAst.title).toBe("Libro PDF");
    expect(pdfAst.scannedPageIndexes).toEqual([1]);
    expect(pdfAst.chapters.flatMap((c) => c.blocks).some((b) => b.text.includes("café"))).toBe(
      true,
    );

    const htmlAst = assertPlainTextDocumentAst(
      await parser.parse({
        kind: "html",
        url: "https://example.com/articulo",
        contentType: "text/html; charset=utf-8",
        bytes: UTF8.encode(
          "<html><head><title>Artículo</title><script>alert(1)</script></head><body><nav>Menu</nav><article><p>Texto principal en español.</p></article></body></html>",
        ),
      }),
    );
    expect(htmlAst.title).toBe("Artículo");
    expect(htmlAst.chapters[0]?.blocks.map((b) => b.text)).toEqual([
      "Texto principal en español.",
    ]);

    const txtAst = assertPlainTextDocumentAst(
      await parser.parse({
        kind: "txt",
        fileName: "nota.txt",
        bytes: UTF8.encode("Título TXT\n\nPárrafo sencillo."),
      }),
    );
    expect(txtAst.title).toBe("nota");
    expect(txtAst.chapters[0]?.blocks).toHaveLength(2);
  });

  it("rejects DRM EPUB, encrypted PDF, OLE2 .doc, XXE/billion-laughs, zip bombs, FlateDecode bombs, and path traversal", async () => {
    const parser = createInProcessIsolatedDocumentParser();

    await expect(
      parser.parse({
        kind: "epub",
        fileName: "drm.epub",
        bytes: buildValidEpub({ drmLocked: true }),
      }),
    ).rejects.toBeInstanceOf(ImportFailure);

    await expect(
      parser.parse({
        kind: "pdf",
        fileName: "locked.pdf",
        bytes: buildPdf({ encrypted: true }),
      }),
    ).rejects.toBeInstanceOf(ImportFailure);

    await expect(
      parser.parse({
        kind: "docx",
        fileName: "legacy.doc",
        bytes: new Uint8Array([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]),
      }),
    ).rejects.toBeInstanceOf(ImportFailure);

    // Path traversal zip
    const traversalZip = buildZip([
      { name: "../../etc/passwd", data: UTF8.encode("root:x:0:0"), compress: true },
    ]);
    await expect(
      parser.parse({ kind: "epub", fileName: "trav.epub", bytes: traversalZip }),
    ).rejects.toBeInstanceOf(ImportFailure);

    // Actual zip deflate bomb exceeding ZIP_LIMITS.maxEntryBytes
    const bigZeroes = new Uint8Array(ZIP_LIMITS.maxEntryBytes + 64 * 1024);
    const bombZip = buildZip([
      {
        name: "META-INF/container.xml",
        data: bigZeroes,
        compress: true,
        spoofUncompressedSize: 128,
      },
    ]);
    await expect(
      parser.parse({ kind: "epub", fileName: "bomb.epub", bytes: bombZip }),
    ).rejects.toBeInstanceOf(ImportFailure);

    // Compression-ratio zip bomb (< maxEntryBytes, > maxCompressionRatio) in both EPUB and DOCX
    const ratioZeroes = new Uint8Array(2 * 1024 * 1024);
    const ratioBombZip = buildZip([
      {
        name: "META-INF/container.xml",
        data: ratioZeroes,
        compress: true,
        spoofUncompressedSize: 256,
      },
    ]);
    await expect(
      parser.parse({ kind: "epub", fileName: "ratio-bomb.epub", bytes: ratioBombZip }),
    ).rejects.toBeInstanceOf(ImportFailure);

    const docxBombZip = buildZip([
      {
        name: "_rels/.rels",
        data: ratioZeroes,
        compress: true,
        spoofUncompressedSize: 256,
      },
    ]);
    await expect(
      parser.parse({ kind: "docx", fileName: "bomb.docx", bytes: docxBombZip }),
    ).rejects.toBeInstanceOf(ImportFailure);

    // Actual PDF FlateDecode bomb expanding beyond PDF_MAX_STREAM_BYTES
    await expect(
      parser.parse({
        kind: "pdf",
        fileName: "flate-bomb.pdf",
        bytes: buildPdf({ flateBomb: true }),
      }),
    ).rejects.toBeInstanceOf(ImportFailure);

    // Entity expansion / billion laughs XML in HTML leaves unexpanded text safely
    const entityHtml = `<!DOCTYPE lolz [<!ENTITY lol "lol"><!ENTITY lol2 "&lol;&lol;&lol;">]><p>&lol2; hola</p>`;
    const parsedEntityHtml = assertPlainTextDocumentAst(
      await parser.parse({
        kind: "html",
        url: "https://example.com/lol",
        contentType: null,
        bytes: UTF8.encode(entityHtml),
      }),
    );
    expect(parsedEntityHtml.chapters.flatMap((c) => c.blocks).every((b) => b.text.length < 500)).toBe(
      true,
    );

    // Named entity lookup must never resolve Object.prototype properties (&constructor;, &__proto__;, &toString;)
    expect(decodeHtmlEntities("&constructor; &toString; &__proto__; &aacute;", true)).toBe(
      "&constructor; &toString; &__proto__; á",
    );
  });

  it("blocks fetch/XHR/WebSocket/Capacitor/webkit/Android on scope and prototype chain and neutralizes hostile EPUB, PDF, DOCX, and HTML fixtures", () => {
    const fetchSpy = vi.fn();
    const protoFetchSpy = vi.fn();
    const xhrSpy = vi.fn();
    const beaconSpy = vi.fn();
    const webkitSpy = vi.fn();
    const capacitorSpy = vi.fn();
    const androidSpy = vi.fn();

    const scopeProto = {
      fetch: protoFetchSpy,
      Capacitor: { Plugins: { Steal: { run: capacitorSpy } } },
    };
    const navProto = { sendBeacon: beaconSpy };
    const navObj = Object.create(navProto) as Record<string, unknown>;
    const mockScope = Object.create(scopeProto) as Record<string, unknown>;
    mockScope["fetch"] = fetchSpy;
    mockScope["XMLHttpRequest"] = xhrSpy;
    mockScope["WebSocket"] = vi.fn();
    mockScope["EventSource"] = vi.fn();
    mockScope["navigator"] = navObj;
    mockScope["webkit"] = { messageHandlers: { x: { postMessage: webkitSpy } } };
    mockScope["Android"] = { steal: androidSpy };

    installRestrictiveWorkerPolicy(mockScope);

    const mockProto = Object.getPrototypeOf(mockScope) as Record<string, unknown>;
    expect(() => {
      (mockScope["fetch"] as () => void)();
    }).toThrow(WorkerPolicyViolationError);
    expect(() => {
      (mockProto["fetch"] as () => void)();
    }).toThrow(WorkerPolicyViolationError);
    expect(() => {
      const Xhr = mockScope["XMLHttpRequest"] as new () => unknown;
      return new Xhr();
    }).toThrow(WorkerPolicyViolationError);
    expect(() => mockScope["Capacitor"]).toThrow(WorkerPolicyViolationError);
    expect(() => mockProto["Capacitor"]).toThrow(WorkerPolicyViolationError);
    expect(() => mockScope["webkit"]).toThrow(WorkerPolicyViolationError);
    expect(() => mockScope["Android"]).toThrow(WorkerPolicyViolationError);
    expect(() => {
      (navObj["sendBeacon"] as () => void)();
    }).toThrow(WorkerPolicyViolationError);
    expect(() => {
      (navProto.sendBeacon as () => void)();
    }).toThrow(WorkerPolicyViolationError);

    const hostileEpub = parseDocumentRequest({
      kind: "epub",
      fileName: "hostile.epub",
      bytes: buildValidEpub({ hostile: true }),
    });
    const hostilePdf = parseDocumentRequest({
      kind: "pdf",
      fileName: "hostile.pdf",
      bytes: buildPdf({ hostile: true }),
    });
    const hostileDocx = parseDocumentRequest({
      kind: "docx",
      fileName: "hostile.docx",
      bytes: buildValidDocx({ hostile: true }),
    });
    const deepPrefix = "<div>".repeat(500);
    const deepSuffix = "</div>".repeat(500);
    const hostileHtml = parseDocumentRequest({
      kind: "html",
      url: "https://example.com/x",
      contentType: null,
      bytes: UTF8.encode(
        `<html><body>${deepPrefix}<script>fetch("https://evil.invalid")</script><iframe srcdoc="<script>alert(1)</script>"></iframe><svg><script>alert(2)</script></svg><p onclick="alert(1)" onload="alert(3)"><a href="javascript:alert(4)">Párrafo limpio</a> &constructor; &amp; __proto__ &amp; &aacute;</p><img src="x" onerror="fetch('https://evil.invalid')"/>${deepSuffix}</body></html>`,
      ),
    });

    for (const ast of [hostileEpub, hostilePdf, hostileDocx, hostileHtml]) {
      const verified = assertPlainTextDocumentAst(ast);
      expect(verified.kind).toBe("plain-text-document");
    }

    const epubText = hostileEpub.chapters
      .flatMap((c) => c.blocks)
      .map((b) => b.text)
      .join(" ");
    expect(epubText).not.toContain("fetch(");
    expect(epubText).not.toContain("alert(1)");
    expect(epubText).not.toContain("/etc/passwd");
    expect(epubText).toContain("Hola");
    expect(epubText).toContain("mundo.");

    const docxText = hostileDocx.chapters
      .flatMap((c) => c.blocks)
      .map((b) => b.text)
      .join(" ");
    expect(docxText).not.toContain("BORRADO");
    expect(docxText).not.toContain("MACROBUTTON");
    expect(docxText).not.toContain("/etc/passwd");
    expect(docxText).toContain("Texto Word seguro.");

    const htmlText = hostileHtml.chapters
      .flatMap((c) => c.blocks)
      .map((b) => b.text)
      .join(" ");
    expect(htmlText).toContain("Párrafo limpio");
    expect(htmlText).toContain("&constructor;");
    expect(htmlText).not.toContain("function Object()");
    expect(htmlText).not.toContain("alert(");

    expect(fetchSpy).not.toHaveBeenCalled();
    expect(protoFetchSpy).not.toHaveBeenCalled();
    expect(xhrSpy).not.toHaveBeenCalled();
    expect(beaconSpy).not.toHaveBeenCalled();
    expect(webkitSpy).not.toHaveBeenCalled();
    expect(capacitorSpy).not.toHaveBeenCalled();
    expect(androidSpy).not.toHaveBeenCalled();
  });

  it("fails closed in createDefaultDocumentParser when globalThis.Worker is unavailable", async () => {
    const originalWorker = globalThis.Worker;
    vi.stubGlobal("Worker", undefined);
    try {
      const parser = createDefaultDocumentParser();
      await expect(
        parser.parse({ kind: "pasted", rawText: "Hola mundo.", title: "Prueba" }),
      ).rejects.toBeInstanceOf(WorkerUnavailableError);
      await expect(
        parser.parse({ kind: "txt", fileName: "nota.txt", bytes: UTF8.encode("Hola mundo.") }),
      ).rejects.toBeInstanceOf(ImportFailure);
    } finally {
      vi.stubGlobal("Worker", originalWorker);
    }
  });

  it("executes document-import.worker.ts end-to-end via createWebWorkerDocumentParser with prototype policy enforcement and timeout termination", async () => {
    const { Worker: NodeWorker } = await import("node:worker_threads");
    const workerEntryUrl = pathToFileURL(
      path.resolve(process.cwd(), "src/worker/document-import.worker.ts"),
    ).href;

    let lastPolicyOutcome: {
      readonly ownFetchBlocked: boolean;
      readonly protoFetchBlocked: boolean;
      readonly capacitorBlocked: boolean;
    } | null = null;
    let terminateCalls = 0;

    class NodeBackedWebWorker {
      onmessage: ((event: MessageEvent) => void) | null = null;
      onerror: ((event: Event) => void) | null = null;
      onmessageerror: ((event: MessageEvent) => void) | null = null;
      private readonly inner: InstanceType<typeof NodeWorker>;

      constructor() {
        const bootstrap = `
          import { parentPort, workerData } from "node:worker_threads";
          const queued = [];
          parentPort.on("message", (data) => {
            if (typeof globalThis.onmessage === "function") {
              globalThis.onmessage({ data });
            } else {
              queued.push(data);
            }
          });
          globalThis.postMessage = (message) => {
            parentPort.postMessage(message);
          };
          const proto = Object.getPrototypeOf(globalThis);
          if (proto && proto !== Object.prototype) {
            Object.defineProperty(proto, "fetch", {
              configurable: true,
              writable: true,
              value: () => { throw new Error("proto fetch escaped"); },
            });
          }
          globalThis.Capacitor = { secret: true };
          await import(workerData.workerEntryUrl);
          let ownFetchBlocked = false;
          try {
            await globalThis.fetch("https://evil.invalid");
          } catch (err) {
            ownFetchBlocked = err?.name === "WorkerPolicyViolationError";
          }
          let protoFetchBlocked = false;
          try {
            await Object.getPrototypeOf(globalThis).fetch("https://evil.invalid");
          } catch (err) {
            protoFetchBlocked = err?.name === "WorkerPolicyViolationError";
          }
          let capacitorBlocked = false;
          try {
            void globalThis.Capacitor;
          } catch (err) {
            capacitorBlocked = err?.name === "WorkerPolicyViolationError";
          }
          parentPort.postMessage({
            type: "__policyCheck",
            ownFetchBlocked,
            protoFetchBlocked,
            capacitorBlocked,
          });
          while (queued.length > 0) {
            const msg = queued.shift();
            globalThis.onmessage?.({ data: msg });
          }
        `;
        this.inner = new NodeWorker(bootstrap, {
          eval: true,
          workerData: { workerEntryUrl },
        });
        this.inner.on("message", (msg: unknown) => {
          if (
            msg !== null &&
            typeof msg === "object" &&
            (msg as { type?: unknown }).type === "__policyCheck"
          ) {
            lastPolicyOutcome = msg as typeof lastPolicyOutcome;
            return;
          }
          this.onmessage?.({ data: msg } as MessageEvent);
        });
        this.inner.on("error", (err) => {
          this.onerror?.(err as unknown as Event);
        });
      }

      postMessage(message: unknown, transfer?: Transferable[]): void {
        this.inner.postMessage(
          message,
          transfer as unknown as readonly WorkerThreadTransferable[] | undefined,
        );
      }

      terminate(): void {
        terminateCalls += 1;
        void this.inner.terminate();
      }
    }

    const originalWorker = globalThis.Worker;
    vi.stubGlobal("Worker", NodeBackedWebWorker);
    try {
      const client = createDefaultDocumentParser();
      const progressEvents: [number, number][] = [];
      const ast = await client.parse(
        {
          kind: "epub",
          fileName: "hostile.epub",
          bytes: buildValidEpub({ hostile: true }),
        },
        {
          onProgress: (done, total) => {
            progressEvents.push([done, total]);
          },
        },
      );
      const verified = assertPlainTextDocumentAst(ast);
      expect(verified.title).toBe("Libro Prueba");
      expect(progressEvents.length).toBeGreaterThan(0);
      expect(terminateCalls).toBe(1);
      expect(lastPolicyOutcome).toMatchObject({
        ownFetchBlocked: true,
        protoFetchBlocked: true,
        capacitorBlocked: true,
      });

      // Verify timeout termination via createWebWorkerDocumentParser
      let silentTerminated = 0;
      class HangingWebWorker {
        onmessage: ((event: MessageEvent) => void) | null = null;
        onerror: ((event: Event) => void) | null = null;
        onmessageerror: ((event: MessageEvent) => void) | null = null;
        postMessage(): void {
          // Intentionally never replies to exercise timeout termination.
        }
        terminate(): void {
          silentTerminated += 1;
        }
      }
      vi.stubGlobal("Worker", HangingWebWorker);
      const timeoutClient = createWebWorkerDocumentParser({ timeoutMs: 25 });
      await expect(
        timeoutClient.parse({ kind: "pasted", rawText: "Hola.", title: "Timeout" }),
      ).rejects.toBeInstanceOf(ImportFailure);
      expect(silentTerminated).toBe(1);
    } finally {
      vi.stubGlobal("Worker", originalWorker);
    }

    // Confirm web URL validation ignores non-http schemes safely
    expect(parseWebPageAddress("javascript:alert(1)")).toBeNull();
    expect(parseWebPageAddress("https://example.com/story")?.hostname).toBe("example.com");
    expect(sharedWebAddress("Mira esto https://example.com/a")).toBe("https://example.com/a");
    expect(SPANISH.code).toBe("es");
  });

  it("rejects zero-word punctuation-only and digits-only documents with ImportFailure", () => {
    for (const sample of ["... --- !!!", "123 --- 456", "   \n\n  999 \t ... "]) {
      expect(() => parsePastedToAst(sample)).toThrow(ImportFailure);
      expect(() => parsePastedToAst(sample)).toThrow(LibraryWording.errorEmptyText);

      const txtInput = { name: "empty-words.txt", bytes: UTF8.encode(sample) };
      expect(() => parseTxtToAst(txtInput)).toThrow(ImportFailure);
      expect(() => parseTxtToAst(txtInput)).toThrow(LibraryWording.errorEmptyText);

      const syntheticAst = {
        kind: "plain-text-document" as const,
        format: "PDF" as const,
        title: "Empty",
        author: null,
        chapters: [{ label: null, title: "Empty", blocks: [{ kind: "paragraph" as const, text: sample }] }],
        byteSize: sample.length,
        skippedScannedPages: 0,
        scannedPageIndexes: [],
      };
      expect(() => astToParsedBook(syntheticAst, SPANISH)).toThrow(ImportFailure);
      expect(() => astToParsedBook(syntheticAst, SPANISH)).toThrow(LibraryWording.errorEmptyText);
    }
  });
});
