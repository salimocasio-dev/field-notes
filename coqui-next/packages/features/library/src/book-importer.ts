import {
  BookStorageFullError,
  type Clock,
  type Language,
  type ProgressStore,
  type WebPageFetcher,
} from "@coqui/contracts";
import { type BookCoverage, coverageOfText } from "./book-coverage.ts";
import {
  type PickedImportFile,
  type ScannedPageReader,
  isWebPageBlockedError,
} from "./contracts.ts";
import {
  type ParsedBook,
  astToParsedBook,
} from "./parsers/ast-to-book.ts";
import {
  ImportFailure,
  type PlainTextDocumentAst,
} from "./parsers/document-ast.ts";
import { decodeCharset } from "./parsers/text-encodings.ts";
import { LOCKED_STORE_EXTENSIONS, extensionOfFileName } from "./parsers/text-parser.ts";
import {
  MAX_WEB_PAGE_BYTES,
  headerCharset,
  webContentKind,
  webFileName,
} from "./parsers/web-page-parser.ts";
import { ReadingStorageFullError, type ReadingStore, type ReadingText } from "./reading.ts";
import { LibraryWording } from "./wording.ts";
import {
  type DocumentImportWorkerClient,
  createDefaultDocumentParser,
} from "./worker/document-import-client.ts";

export const SUPPORTED_IMPORT_FORMATS: readonly string[] = [
  LibraryWording.formatEpub,
  LibraryWording.formatPdf,
  LibraryWording.formatTxt,
  LibraryWording.formatWord,
];

export const SUPPORTED_IMPORT_EXTENSIONS: readonly string[] = [
  "epub",
  "pdf",
  "txt",
  "docx",
];

export interface ImportJobState {
  readonly id: string;
  readonly fileName: string;
  readonly byteSize: number;
  readonly step: number;
  readonly stepProgress: number;
  readonly pagesDone?: number | null | undefined;
  readonly pagesTotal?: number | null | undefined;
  readonly webPage?: boolean | undefined;
  readonly scannedPages?: boolean | undefined;
}

export function asWebPageJobState(state: ImportJobState, host: string): ImportJobState {
  return {
    ...state,
    fileName: host,
    webPage: true,
  };
}

export interface ImportErrorItem {
  readonly id: string;
  readonly fileName: string;
  readonly reason: string;
  readonly locked?: boolean | undefined;
}

export interface ImportBookResult {
  readonly book: ReadingText;
  readonly coverage: BookCoverage;
  readonly skippedScannedPages: number;
}

export interface BookImporterOptions {
  readonly store: ReadingStore;
  readonly progress: ProgressStore;
  readonly language: Language;
  readonly clock: Clock;
  readonly scannedPageReader?: ScannedPageReader | null | undefined;
  readonly isWeb?: boolean | undefined;
  readonly documentParser?: DocumentImportWorkerClient | null | undefined;
  readonly stepYield?: (() => Promise<void>) | undefined;
}

function defaultYield(): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, 0);
  });
}

export class BookImporter {
  readonly store: ReadingStore;
  readonly progress: ProgressStore;
  readonly language: Language;
  readonly clock: Clock;
  readonly scannedPageReader: ScannedPageReader | null;
  readonly isWeb: boolean;
  private readonly documentParser: DocumentImportWorkerClient;
  private readonly stepYield: () => Promise<void>;

  constructor(options: BookImporterOptions) {
    this.store = options.store;
    this.progress = options.progress;
    this.language = options.language;
    this.clock = options.clock;
    this.scannedPageReader = options.scannedPageReader ?? null;
    this.isWeb = options.isWeb ?? false;
    this.documentParser = options.documentParser ?? createDefaultDocumentParser();
    this.stepYield = options.stepYield ?? defaultYield;
  }

  async importFile(
    file: PickedImportFile,
    options: {
      readonly jobId: string;
      readonly onProgress?: ((state: ImportJobState) => void) | undefined;
    },
  ): Promise<ImportBookResult> {
    const { jobId, onProgress } = options;
    const byteSize = file.bytes.byteLength;

    onProgress?.({
      id: jobId,
      fileName: file.name,
      byteSize,
      step: 1,
      stepProgress: 0.5,
    });
    await this.stepYield();

    const ext = extensionOfFileName(file.name);
    if (LOCKED_STORE_EXTENSIONS.has(ext)) {
      throw new ImportFailure(LibraryWording.errorLockedBook, true);
    }

    let ast: PlainTextDocumentAst;
    if (ext === "txt") {
      onProgress?.({
        id: jobId,
        fileName: file.name,
        byteSize,
        step: 2,
        stepProgress: 0.5,
      });
      await this.stepYield();
      ast = await this.documentParser.parse({
        kind: "txt",
        fileName: file.name,
        bytes: file.bytes,
      });
    } else if (ext === "epub") {
      onProgress?.({
        id: jobId,
        fileName: file.name,
        byteSize,
        step: 2,
        stepProgress: 0.5,
      });
      await this.stepYield();
      ast = await this.documentParser.parse(
        {
          kind: "epub",
          fileName: file.name,
          bytes: file.bytes,
        },
        {
          onProgress: (done, total) => {
            onProgress?.({
              id: jobId,
              fileName: file.name,
              byteSize,
              step: 2,
              stepProgress: total > 0 ? done / total : 1.0,
              pagesDone: done,
              pagesTotal: total,
            });
          },
        },
      );
    } else if (ext === "docx") {
      onProgress?.({
        id: jobId,
        fileName: file.name,
        byteSize,
        step: 2,
        stepProgress: 0.5,
      });
      await this.stepYield();
      ast = await this.documentParser.parse({
        kind: "docx",
        fileName: file.name,
        bytes: file.bytes,
      });
    } else if (ext === "pdf") {
      ast = await this.readPdf(file, jobId, onProgress);
    } else {
      throw new ImportFailure(LibraryWording.errorUnsupportedFormat(SUPPORTED_IMPORT_FORMATS));
    }

    const parsed = astToParsedBook(ast, this.language);
    return this.checkAndSave({
      parsed,
      jobId,
      displayName: file.name,
      onProgress,
    });
  }

  private async readPdf(
    file: PickedImportFile,
    jobId: string,
    onProgress?: (state: ImportJobState) => void,
  ): Promise<PlainTextDocumentAst> {
    const byteSize = file.bytes.byteLength;
    const step2 = (
      stepProgress: number,
      extra: { done?: number; total?: number; scanned?: boolean } = {},
    ): void => {
      onProgress?.({
        id: jobId,
        fileName: file.name,
        byteSize,
        step: 2,
        stepProgress,
        pagesDone: extra.done ?? null,
        pagesTotal: extra.total ?? null,
        scannedPages: extra.scanned ?? false,
      });
    };

    step2(0.5);
    await this.stepYield();

    const firstPass = await this.documentParser.parse(
      {
        kind: "pdf",
        fileName: file.name,
        bytes: file.bytes,
      },
      {
        onProgress: (done, total) => {
          step2(total > 0 ? done / total : 1.0, { done, total });
        },
      },
    );

    const scanned = firstPass.scannedPageIndexes;
    const hasTextPages = firstPass.chapters.length > 0;
    const reader = this.scannedPageReader;

    if (scanned.length === 0 || (reader === null && hasTextPages)) {
      return firstPass;
    }

    if (reader === null) {
      throw new ImportFailure(
        this.isWeb
          ? LibraryWording.errorScannedOnWeb
          : LibraryWording.errorScannedUnavailable,
      );
    }

    let reading = true;
    const scannedProgress = (done: number): void => {
      const count = Math.max(0, Math.min(scanned.length, done));
      step2(count / scanned.length, {
        done: count,
        total: scanned.length,
        scanned: true,
      });
    };

    scannedProgress(0);
    await this.stepYield();

    let texts: readonly string[];
    try {
      texts = await reader.readPages(file.bytes, scanned, (done) => {
        if (reading) scannedProgress(done);
      });
    } catch {
      throw new ImportFailure(LibraryWording.errorScannedFailed);
    } finally {
      reading = false;
    }

    if (texts.length !== scanned.length) {
      throw new ImportFailure(LibraryWording.errorScannedFailed);
    }

    const scannedText: Record<number, string> = {};
    for (let i = 0; i < scanned.length; i += 1) {
      const pageIdx = scanned[i];
      const text = texts[i];
      if (pageIdx !== undefined && text !== undefined) {
        scannedText[pageIdx] = text;
      }
    }

    return this.documentParser.parse({
      kind: "pdf",
      fileName: file.name,
      bytes: file.bytes,
      scannedText,
    });
  }

  async importWebPage(
    url: URL,
    options: {
      readonly fetcher: WebPageFetcher;
      readonly jobId: string;
      readonly onProgress?: ((state: ImportJobState) => void) | undefined;
    },
  ): Promise<ImportBookResult> {
    const { fetcher, jobId, onProgress } = options;
    const host = url.hostname;
    const report = (step: number, byteSize: number): void => {
      onProgress?.({
        id: jobId,
        fileName: host,
        byteSize,
        step,
        stepProgress: 0.5,
        webPage: true,
      });
    };

    report(1, 0);
    await this.stepYield();

    let page;
    try {
      page = await fetcher.fetch(url.toString());
    } catch (err: unknown) {
      if (isWebPageBlockedError(err)) {
        throw new ImportFailure(LibraryWording.errorWebPageOnWeb);
      }
      throw new ImportFailure(LibraryWording.errorWebPageCouldNotOpen);
    }

    if (page.bytes.byteLength > MAX_WEB_PAGE_BYTES) {
      throw new ImportFailure(LibraryWording.errorWebPageCouldNotOpen);
    }

    const fileProgress = (state: ImportJobState): void => {
      onProgress?.(asWebPageJobState(state, host));
    };

    const kind = webContentKind(page.contentType, page.bytes);
    if (kind === "pdf") {
      return this.importFile(
        { name: webFileName(page.url, "pdf"), bytes: page.bytes },
        { jobId, onProgress: fileProgress },
      );
    }
    if (kind === "text") {
      const charset = headerCharset(page.contentType);
      const bytes =
        charset === null || charset === "utf-8" || charset === "utf8"
          ? page.bytes
          : new TextEncoder().encode(decodeCharset(page.bytes, charset));
      return this.importFile(
        { name: webFileName(page.url, "txt"), bytes },
        { jobId, onProgress: fileProgress },
      );
    }
    if (kind === "html") {
      report(2, page.bytes.byteLength);
      await this.stepYield();
      const ast = await this.documentParser.parse({
        kind: "html",
        url: page.url,
        contentType: page.contentType,
        bytes: page.bytes,
      });
      const parsed = astToParsedBook(ast, this.language);
      return this.checkAndSave({
        parsed,
        jobId,
        displayName: host,
        onProgress,
      });
    }
    throw new ImportFailure(LibraryWording.errorWebPageUnsupported);
  }

  async importPastedText(options: {
    readonly rawText: string;
    readonly title?: string | null | undefined;
    readonly jobId: string;
    readonly onProgress?: ((state: ImportJobState) => void) | undefined;
  }): Promise<ImportBookResult> {
    const { rawText, title, jobId, onProgress } = options;
    const byteSize = new TextEncoder().encode(rawText).byteLength;
    const initialName =
      title !== undefined && title !== null && title.trim().length > 0
        ? title.trim()
        : LibraryWording.pasteTextTile;

    onProgress?.({
      id: jobId,
      fileName: initialName,
      byteSize,
      step: 1,
      stepProgress: 0.5,
    });
    await this.stepYield();

    onProgress?.({
      id: jobId,
      fileName: initialName,
      byteSize,
      step: 2,
      stepProgress: 0.5,
    });
    await this.stepYield();

    const ast = await this.documentParser.parse({
      kind: "pasted",
      rawText,
      title: title ?? null,
    });
    const parsed = astToParsedBook(ast, this.language);
    return this.checkAndSave({
      parsed,
      jobId,
      displayName: parsed.title,
      onProgress,
    });
  }

  private async checkAndSave(options: {
    readonly parsed: ParsedBook;
    readonly jobId: string;
    readonly displayName: string;
    readonly onProgress?: ((state: ImportJobState) => void) | undefined;
  }): Promise<ImportBookResult> {
    const { parsed, jobId, displayName, onProgress } = options;
    onProgress?.({
      id: jobId,
      fileName: displayName,
      byteSize: parsed.byteSize,
      step: 3,
      stepProgress: 0.5,
    });
    await this.stepYield();

    const now = this.clock.nowMs();
    let book: ReadingText;
    try {
      book = await this.store.add({
        now,
        title: parsed.title,
        author: parsed.author ?? null,
        body: parsed.body,
        chapters: parsed.chapters ?? null,
        generated: false,
        format: parsed.format,
        byteSize: parsed.byteSize,
        importedAt: now,
        estimatedPages: parsed.estimatedPages,
        skippedScannedPages: parsed.skippedScannedPages,
      });
    } catch (err: unknown) {
      if (
        err instanceof ReadingStorageFullError ||
        err instanceof BookStorageFullError
      ) {
        throw new ImportFailure(LibraryWording.errorStorageFull);
      }
      throw new ImportFailure(LibraryWording.errorStorageFull);
    }

    const cov = coverageOfText(book, this.progress.words, this.language);
    return {
      book,
      coverage: cov,
      skippedScannedPages: parsed.skippedScannedPages,
    };
  }
}
