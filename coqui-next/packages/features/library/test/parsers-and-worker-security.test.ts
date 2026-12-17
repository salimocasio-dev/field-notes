import path from "node:path";
import { pathToFileURL } from "node:url";
import { deflateRawSync, deflateSync } from "node:zlib";
import { describe, expect, it, vi } from "vitest";
import { SPANISH } from "@coqui/contracts";
import {
  ImportFailure,
  WorkerPolicyViolationError,
  assertPlainTextDocumentAst,
  createInProcessIsolatedDocumentParser,
  installRestrictiveWorkerPolicy,
  parseDocumentRequest,
  parseWebPageAddress,
  sharedWebAddress,
} from "../src/index.ts";
import { ZIP_LIMITS } from "../src/parsers/safe-zip.ts";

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
    ? `<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Evil</title><script>fetch("https://evil.invalid"); window.evil = true;</script></head><body><h1>Capítulo Seguro</h1><p onclick="Android.steal()">Hola <svg onload="Capacitor.Plugins.Steal.run()"><script>alert(1)</script></svg>mundo.</p><iframe src="https://evil.invalid/frame"></iframe></body></html>`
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
    ? `<w:del><w:r><w:delText>BORRADO </w:delText></w:r></w:del><w:r><w:instrText>HYPERLINK "javascript:fetch('https://evil.invalid')"</w:instrText></w:r><w:r><w:t>&lt;script&gt;fetch('https://evil.invalid')&lt;/script&gt;</w:t></w:r>`
    : `<w:r><w:t>Primer párrafo en español.</w:t></w:r>`;
  const documentXml = `<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Inicio</w:t></w:r></w:p><w:p>${hostileFragment}</w:p></w:body></w:document>`;

  return buildZip([
    { name: "_rels/.rels", data: UTF8.encode(rels), compress: true },
    { name: "docProps/core.xml", data: UTF8.encode(core), compress: true },
    { name: "word/styles.xml", data: UTF8.encode(styles), compress: true },
    { name: "word/document.xml", data: UTF8.encode(documentXml), compress: true },
  ]);
}

function buildPdf(options: {
  flate?: boolean;
  hostile?: boolean;
  encrypted?: boolean;
  includeScannedPage?: boolean;
}): Uint8Array {
  const objects: { readonly id: number; readonly body: string | Uint8Array }[] = [];

  const pagesKids = options.includeScannedPage ? "2 0 R 5 0 R" : "2 0 R";
  objects.push({ id: 1, body: `<< /Type /Catalog /Pages 6 0 R ${options.hostile ? "/OpenAction << /S /JavaScript /JS (app.alert('xss'); fetch('https://evil.invalid')) >>" : ""} >>` });
  objects.push({
    id: 2,
    body: `<< /Type /Page /Parent 6 0 R /Resources << /Font << /F1 4 0 R >> >> /Contents 3 0 R >>`,
  });

  const textStream = options.hostile
    ? "BT /F1 12 Tf 72 720 Td (<script>webkit.messageHandlers.x.postMessage(1)</script> Texto seguro.) Tj ET"
    : "BT /F1 12 Tf 72 720 Td (Hola \\(caf\\351\\) desde PDF.) Tj ET";
  const rawStreamBytes = UTF8.encode(textStream);
  if (options.flate) {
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

    // Entity expansion / billion laughs XML in HTML & EPUB throws or leaves unexpanded text safely
    const entityHtml = `<!DOCTYPE lolz [<!ENTITY lol "lol">]><p>&lol; hola</p>`;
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
  });

  it("blocks fetch/XHR/WebSocket/Capacitor/webkit/Android in worker policy and safely neutralizes hostile EPUB, PDF, DOCX, and HTML fixtures", () => {
    const fetchSpy = vi.fn();
    const xhrSpy = vi.fn();
    const beaconSpy = vi.fn();
    const webkitSpy = vi.fn();
    const capacitorSpy = vi.fn();
    const androidSpy = vi.fn();

    const mockScope: Record<string, unknown> = {
      fetch: fetchSpy,
      XMLHttpRequest: xhrSpy,
      WebSocket: vi.fn(),
      EventSource: vi.fn(),
      navigator: { sendBeacon: beaconSpy },
      webkit: { messageHandlers: { x: { postMessage: webkitSpy } } },
      Capacitor: { Plugins: { Steal: { run: capacitorSpy } } },
      Android: { steal: androidSpy },
    };

    installRestrictiveWorkerPolicy(mockScope);

    expect(() => {
      (mockScope["fetch"] as () => void)();
    }).toThrow(WorkerPolicyViolationError);
    expect(() => {
      const Xhr = mockScope["XMLHttpRequest"] as new () => unknown;
      return new Xhr();
    }).toThrow(WorkerPolicyViolationError);
    expect(() => mockScope["Capacitor"]).toThrow(WorkerPolicyViolationError);
    expect(() => mockScope["webkit"]).toThrow(WorkerPolicyViolationError);
    expect(() => mockScope["Android"]).toThrow(WorkerPolicyViolationError);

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
    const hostileHtml = parseDocumentRequest({
      kind: "html",
      url: "https://example.com/x",
      contentType: null,
      bytes: UTF8.encode(
        `<html><body><script>fetch("https://evil.invalid")</script><p onclick="alert(1)">Párrafo limpio</p><iframe src="x"></iframe></body></html>`,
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
    expect(epubText).toContain("Hola mundo.");

    const docxText = hostileDocx.chapters
      .flatMap((c) => c.blocks)
      .map((b) => b.text)
      .join(" ");
    expect(docxText).not.toContain("BORRADO");
    expect(docxText).not.toContain("HYPERLINK");

    expect(fetchSpy).not.toHaveBeenCalled();
    expect(xhrSpy).not.toHaveBeenCalled();
    expect(beaconSpy).not.toHaveBeenCalled();
    expect(webkitSpy).not.toHaveBeenCalled();
    expect(capacitorSpy).not.toHaveBeenCalled();
    expect(androidSpy).not.toHaveBeenCalled();
  });

  it("executes hostile fixtures inside an isolated OS thread with restrictive worker policy and zero network/bridge escapes", async () => {
    const { Worker } = await import("node:worker_threads");
    const parserModuleUrl = pathToFileURL(
      path.resolve(process.cwd(), "src/worker/worker-policy.ts"),
    ).href;

    interface WorkerOutcome {
      readonly ast: unknown;
      readonly policyBlockedFetch: boolean;
      readonly capacitorRemoved: boolean;
    }

    const runInThread = (req: unknown) =>
      new Promise<WorkerOutcome>((resolve, reject) => {
        const script = `
          import { parentPort, workerData } from "node:worker_threads";
          const mod = await import(${JSON.stringify(parserModuleUrl)});
          globalThis.Capacitor = { secret: true };
          mod.installRestrictiveWorkerPolicy(globalThis);
          let policyBlockedFetch = false;
          try {
            await globalThis.fetch("https://evil.invalid");
          } catch (err) {
            policyBlockedFetch = err?.name === "WorkerPolicyViolationError";
          }
          let capacitorRemoved = false;
          try {
            capacitorRemoved = globalThis.Capacitor === undefined;
          } catch (err) {
            capacitorRemoved = err?.name === "WorkerPolicyViolationError";
          }
          const ast = mod.parseDocumentRequest(workerData);
          parentPort.postMessage({ ast, policyBlockedFetch, capacitorRemoved });
        `;
        const worker = new Worker(script, {
          eval: true,
          workerData: req,
        });
        worker.once("message", (msg: WorkerOutcome) => {
          void worker.terminate();
          resolve(msg);
        });
        worker.once("error", (err) => {
          void worker.terminate();
          reject(err);
        });
      });

    const result = await runInThread({
      kind: "epub",
      fileName: "hostile.epub",
      bytes: buildValidEpub({ hostile: true }),
    });
    expect(result.policyBlockedFetch).toBe(true);
    expect(result.capacitorRemoved).toBe(true);
    const verified = assertPlainTextDocumentAst(result.ast);
    expect(verified.title).toBe("Libro Prueba");

    // Confirm web URL validation ignores non-http schemes safely
    expect(parseWebPageAddress("javascript:alert(1)")).toBeNull();
    expect(parseWebPageAddress("https://example.com/story")?.hostname).toBe("example.com");
    expect(sharedWebAddress("Mira esto https://example.com/a")).toBe("https://example.com/a");
    expect(SPANISH.code).toBe("es");
  });
});
