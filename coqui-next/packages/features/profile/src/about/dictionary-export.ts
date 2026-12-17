import type {
  DictionaryExportSource,
  DictionaryFileSaver,
  ExportedTextFile,
} from "../types.ts";

export const DICTIONARY_TSV_FILE_NAME = "es-en.tsv";
export const DICTIONARY_NOTICE_FILE_NAME = "NOTICE.md";
export const DICTIONARY_TSV_MIME = "text/tab-separated-values;charset=utf-8";
export const DICTIONARY_NOTICE_MIME = "text/markdown;charset=utf-8";
export const DICTIONARY_BLOB_REVOKE_AFTER_MS = 60_000;
export const WEB_DOWNLOADS_PLACE = "your downloads";

export interface SavedDictionaryFile {
  readonly fileName: string;
  readonly place: string;
}

export type DictionaryExportStatus =
  | "complete"
  | "partial"
  | "cancelled"
  | "failed"
  | "unavailable";

export interface DictionaryExportResult {
  readonly status: DictionaryExportStatus;
  readonly saved: readonly SavedDictionaryFile[];
  readonly missing: readonly ExportedTextFile[];
  readonly reason?: "cancelled" | "failed" | undefined;
}

export interface WebDownloadHost {
  readonly document: Document;
  readonly URL: {
    createObjectURL(blob: Blob): string;
    revokeObjectURL(url: string): void;
  };
  setTimeout(handler: () => void, ms: number): unknown;
}

export interface ExportDictionaryBundleParams {
  readonly source: DictionaryExportSource;
  readonly dictionaryFileSaver?: DictionaryFileSaver | undefined;
  readonly isWeb?: boolean | undefined;
  readonly fallbackWebDownload?: ((file: ExportedTextFile) => string | null) | undefined;
  readonly webDownloadHost?: WebDownloadHost | undefined;
}

export interface SaveSingleDictionaryFileParams {
  readonly file: ExportedTextFile;
  readonly dictionaryFileSaver?: DictionaryFileSaver | undefined;
  readonly isWeb?: boolean | undefined;
  readonly fallbackWebDownload?: ((file: ExportedTextFile) => string | null) | undefined;
  readonly webDownloadHost?: WebDownloadHost | undefined;
}

export type SingleDictionaryFileResult =
  | { readonly status: "saved"; readonly saved: SavedDictionaryFile }
  | { readonly status: "cancelled" }
  | { readonly status: "failed" }
  | { readonly status: "unavailable" };

function downloadViaBrowserBlob(file: ExportedTextFile, host?: WebDownloadHost): string | null {
  const win: WebDownloadHost | undefined =
    host ?? (typeof window !== "undefined" ? window : undefined);
  if (
    win === undefined ||
    typeof win.document === "undefined" ||
    typeof Blob === "undefined" ||
    typeof win.URL === "undefined" ||
    typeof win.URL.createObjectURL !== "function"
  ) {
    return null;
  }
  const blob = new Blob([file.text], { type: file.mimeType });
  const objectUrl = win.URL.createObjectURL(blob);
  let anchor: HTMLAnchorElement | null = null;
  try {
    anchor = win.document.createElement("a");
    anchor.href = objectUrl;
    anchor.download = file.fileName;
    anchor.style.display = "none";
    win.document.body.append(anchor);
    anchor.click();
  } catch (error) {
    if (typeof win.URL.revokeObjectURL === "function") {
      win.URL.revokeObjectURL(objectUrl);
    }
    throw error;
  } finally {
    anchor?.remove();
  }
  if (typeof win.URL.revokeObjectURL === "function") {
    win.setTimeout(() => {
      win.URL.revokeObjectURL(objectUrl);
    }, DICTIONARY_BLOB_REVOKE_AFTER_MS);
  }
  return WEB_DOWNLOADS_PLACE;
}

/**
 * Saves one verbatim dictionary file via `dictionaryFileSaver` (when provided)
 * or via a single user-initiated browser Blob download on web. Never routes
 * through `backupFileSaver`.
 */
export async function saveSingleDictionaryFile(
  params: SaveSingleDictionaryFileParams,
): Promise<SingleDictionaryFileResult> {
  const { file, dictionaryFileSaver, isWeb = true, fallbackWebDownload, webDownloadHost } = params;

  if (dictionaryFileSaver !== undefined) {
    try {
      const place = await dictionaryFileSaver.save(file);
      if (place === null) return { status: "cancelled" };
      return { status: "saved", saved: { fileName: file.fileName, place } };
    } catch {
      return { status: "failed" };
    }
  }

  if (!isWeb) {
    return { status: "unavailable" };
  }

  try {
    const webSave =
      fallbackWebDownload ??
      ((target: ExportedTextFile) => downloadViaBrowserBlob(target, webDownloadHost));
    const place = webSave(file);
    if (place === null) return { status: "unavailable" };
    return { status: "saved", saved: { fileName: file.fileName, place } };
  } catch {
    return { status: "failed" };
  }
}

/**
 * Exports the offline dictionary bundle (`es-en.tsv` + `NOTICE.md`) verbatim
 * without trimming, altering, `.json` mangling, or restricting access.
 *
 * When using a native `dictionaryFileSaver`, saves `es-en.tsv` then `NOTICE.md`
 * and reports partial results if the second file is cancelled or fails.
 * When using the web browser download fallback, triggers only ONE download
 * (`es-en.tsv`) so `NOTICE.md` is downloaded on an explicit follow-up click.
 */
export async function exportDictionaryBundle(
  params: ExportDictionaryBundleParams,
): Promise<DictionaryExportResult> {
  const { source, dictionaryFileSaver, isWeb = true, fallbackWebDownload, webDownloadHost } = params;

  if (dictionaryFileSaver === undefined && !isWeb) {
    return { status: "unavailable", saved: [], missing: [] };
  }

  let tsvText: string;
  let noticeText: string;
  try {
    tsvText = await source.readTsv();
    noticeText = await source.readNotice();
  } catch {
    return { status: "failed", saved: [], missing: [], reason: "failed" };
  }
  if (tsvText === "" || noticeText === "") {
    return { status: "failed", saved: [], missing: [], reason: "failed" };
  }

  const tsvFile: ExportedTextFile = {
    fileName: DICTIONARY_TSV_FILE_NAME,
    mimeType: DICTIONARY_TSV_MIME,
    text: tsvText,
  };
  const noticeFile: ExportedTextFile = {
    fileName: DICTIONARY_NOTICE_FILE_NAME,
    mimeType: DICTIONARY_NOTICE_MIME,
    text: noticeText,
  };

  if (dictionaryFileSaver === undefined) {
    const tsvOutcome = await saveSingleDictionaryFile({
      file: tsvFile,
      isWeb,
      fallbackWebDownload,
      webDownloadHost,
    });
    if (tsvOutcome.status === "saved") {
      return {
        status: "partial",
        saved: [tsvOutcome.saved],
        missing: [noticeFile],
      };
    }
    if (tsvOutcome.status === "unavailable") {
      return { status: "unavailable", saved: [], missing: [tsvFile, noticeFile] };
    }
    return { status: "failed", saved: [], missing: [tsvFile, noticeFile], reason: "failed" };
  }

  const tsvOutcome = await saveSingleDictionaryFile({ file: tsvFile, dictionaryFileSaver });
  if (tsvOutcome.status === "cancelled") {
    return {
      status: "cancelled",
      saved: [],
      missing: [tsvFile, noticeFile],
      reason: "cancelled",
    };
  }
  if (tsvOutcome.status === "failed" || tsvOutcome.status === "unavailable") {
    return {
      status: "failed",
      saved: [],
      missing: [tsvFile, noticeFile],
      reason: "failed",
    };
  }

  const noticeOutcome = await saveSingleDictionaryFile({ file: noticeFile, dictionaryFileSaver });
  if (noticeOutcome.status === "saved") {
    return {
      status: "complete",
      saved: [tsvOutcome.saved, noticeOutcome.saved],
      missing: [],
    };
  }
  if (noticeOutcome.status === "cancelled") {
    return {
      status: "partial",
      saved: [tsvOutcome.saved],
      missing: [noticeFile],
      reason: "cancelled",
    };
  }
  return {
    status: "partial",
    saved: [tsvOutcome.saved],
    missing: [noticeFile],
    reason: "failed",
  };
}
