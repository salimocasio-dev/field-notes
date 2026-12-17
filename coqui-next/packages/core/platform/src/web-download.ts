// The browser download and the places the saved-file savers name, shared by the backup and the
// text file savers.

export const WEB_PLACE = 'your downloads';
export const IOS_PLACE = 'the Files app';
export const ANDROID_PLACE = 'the folder you picked';

// Safari needs the address for a while after the click.
export const REVOKE_AFTER_MS = 60_000;

/** The parts of `window` a download uses. */
export interface WebDownloadHost {
  readonly document: Document;
  readonly URL: {
    createObjectURL(blob: Blob): string;
    revokeObjectURL(url: string): void;
  };
  setTimeout(handler: () => void, ms: number): unknown;
}

/** Clicks a hidden link to a Blob of `text` and frees the address a minute later. */
export function downloadViaAnchor(
  host: WebDownloadHost | undefined,
  fileName: string,
  text: string,
  mimeType: string,
): void {
  const win: WebDownloadHost = host ?? globalThis.window;
  let url: string | null = null;
  let anchor: HTMLAnchorElement | null = null;
  try {
    url = win.URL.createObjectURL(new Blob([text], { type: mimeType }));
    anchor = win.document.createElement('a');
    anchor.href = url;
    anchor.download = fileName;
    anchor.style.display = 'none';
    win.document.body.append(anchor);
    anchor.click();
  } catch (error) {
    if (url !== null) win.URL.revokeObjectURL(url);
    throw error;
  } finally {
    anchor?.remove();
  }
  const done = url;
  win.setTimeout(() => {
    win.URL.revokeObjectURL(done);
  }, REVOKE_AFTER_MS);
}
