import type { BackupFileSaver } from "@coqui/contracts";
import type {
  DictionaryExportSource,
  DictionaryFileSaver,
  ExportedTextFile,
} from "../types.ts";

export const DICTIONARY_TSV_FILE_NAME = "es-en.tsv";
export const DICTIONARY_NOTICE_FILE_NAME = "NOTICE.md";
export const DICTIONARY_TSV_MIME = "text/tab-separated-values;charset=utf-8";
export const DICTIONARY_NOTICE_MIME = "text/markdown;charset=utf-8";

export interface DictionaryExportResult {
  readonly exported: boolean;
  readonly cancelled: boolean;
  readonly unavailable: boolean;
  readonly places: readonly string[];
}

export interface ExportDictionaryBundleParams {
  readonly source: DictionaryExportSource;
  readonly dictionaryFileSaver?: DictionaryFileSaver | undefined;
  readonly backupFileSaver?: BackupFileSaver | undefined;
  readonly fallbackWebDownload?: ((file: ExportedTextFile) => string | null) | undefined;
}

function downloadViaBrowserBlob(file: ExportedTextFile): string | null {
  if (
    typeof document === "undefined" ||
    typeof Blob === "undefined" ||
    typeof URL === "undefined" ||
    typeof URL.createObjectURL !== "function"
  ) {
    return null;
  }
  const blob = new Blob([file.text], { type: file.mimeType });
  const objectUrl = URL.createObjectURL(blob);
  try {
    const anchor = document.createElement("a");
    anchor.href = objectUrl;
    anchor.download = file.fileName;
    anchor.style.display = "none";
    document.body.appendChild(anchor);
    anchor.click();
    anchor.remove();
    return file.fileName;
  } finally {
    if (typeof URL.revokeObjectURL === "function") {
      URL.revokeObjectURL(objectUrl);
    }
  }
}

/**
 * Exports the offline dictionary bundle (`es-en.tsv` + `NOTICE.md`) verbatim
 * without trimming, altering, or restricting access.
 */
export async function exportDictionaryBundle(
  params: ExportDictionaryBundleParams,
): Promise<DictionaryExportResult> {
  const { source, dictionaryFileSaver, backupFileSaver, fallbackWebDownload } = params;
  const tsvText = await source.readTsv();
  const noticeText = await source.readNotice();
  if (tsvText === "" || noticeText === "") {
    throw new Error("Offline dictionary files cannot be empty.");
  }

  const files: readonly ExportedTextFile[] = [
    { fileName: DICTIONARY_TSV_FILE_NAME, mimeType: DICTIONARY_TSV_MIME, text: tsvText },
    { fileName: DICTIONARY_NOTICE_FILE_NAME, mimeType: DICTIONARY_NOTICE_MIME, text: noticeText },
  ];

  const places: string[] = [];

  if (dictionaryFileSaver !== undefined) {
    for (const file of files) {
      const place = await dictionaryFileSaver.save(file);
      if (place === null) {
        return { exported: false, cancelled: true, unavailable: false, places };
      }
      places.push(place);
    }
    return { exported: true, cancelled: false, unavailable: false, places };
  }

  if (backupFileSaver !== undefined) {
    for (const file of files) {
      const place = await backupFileSaver.save(file.fileName, file.text);
      if (place === null) {
        return { exported: false, cancelled: true, unavailable: false, places };
      }
      places.push(place);
    }
    return { exported: true, cancelled: false, unavailable: false, places };
  }

  const webSave = fallbackWebDownload ?? downloadViaBrowserBlob;
  for (const file of files) {
    const place = webSave(file);
    if (place === null) {
      return { exported: false, cancelled: false, unavailable: true, places };
    }
    places.push(place);
  }
  return { exported: true, cancelled: false, unavailable: false, places };
}
