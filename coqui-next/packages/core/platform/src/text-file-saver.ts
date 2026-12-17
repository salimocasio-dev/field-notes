// A typed text file saver: the dictionary export (`es-en.tsv`, `NOTICE.md`) keeps its own name
// and MIME type. Structurally the same as `DictionaryFileSaver` in `@coqui/feature-profile`,
// which this package must not import.
import { Capacitor } from '@capacitor/core';
import { nativeBackupFilePlugin, type NativeBackupFilePlugin } from './plugins';
import {
  ANDROID_PLACE,
  IOS_PLACE,
  WEB_PLACE,
  downloadViaAnchor,
  type WebDownloadHost,
} from './web-download';

export interface SavedTextFile {
  readonly fileName: string;
  readonly mimeType: string;
  readonly text: string;
}

export interface TextFileSaver {
  /** Resolves the place to tell the learner, or null when they cancel. */
  save(file: SavedTextFile): Promise<string | null>;
}

const MAX_FILE_NAME_UNITS = 255;
const TOKEN = '[A-Za-z0-9!#$&^_.+-]+';
const QUOTED = '"(?:[^"\\\\]|\\\\.)*"';
const PARAM = `[ \\t]*;[ \\t]*${TOKEN}[ \\t]*=[ \\t]*(?:${TOKEN}|${QUOTED})`;
const MIME = new RegExp(`^(${TOKEN})/(${TOKEN})((?:${PARAM})*)$`);
const PARAM_PARTS = new RegExp(`;[ \\t]*(${TOKEN})[ \\t]*=[ \\t]*(${TOKEN}|${QUOTED})`, 'g');

function hasControlCharacter(text: string): boolean {
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return false;
}

/** Same rules as the backup file name, and no control characters or more than 255 units. */
export function checkTextFileName(name: string): void {
  if (
    name === '' ||
    name.includes('/') ||
    name.includes('\\') ||
    name.startsWith('.') ||
    hasControlCharacter(name) ||
    name.length > MAX_FILE_NAME_UNITS
  ) {
    throw new TypeError(`fileName "${name}": not a plain file name`);
  }
}

/**
 * The lower-case `type/subtype` of a text MIME type. Only `text/*` and `application/json`, and
 * only UTF-8, because the text is always written as UTF-8.
 */
export function textMimeEssence(mimeType: string): string {
  const match = MIME.exec(mimeType);
  if (match === null || hasControlCharacter(mimeType)) {
    throw new TypeError(`mimeType "${mimeType}": not a MIME type`);
  }
  const essence = `${match[1] ?? ''}/${match[2] ?? ''}`.toLowerCase();
  if (!essence.startsWith('text/') && essence !== 'application/json') {
    throw new TypeError(`mimeType "${mimeType}": not a text type`);
  }
  for (const param of (match[3] ?? '').matchAll(PARAM_PARTS)) {
    if ((param[1] ?? '').toLowerCase() !== 'charset') continue;
    const raw = param[2] ?? '';
    const value = raw.startsWith('"') ? raw.slice(1, -1).replace(/\\(.)/g, '$1') : raw;
    if (value.toLowerCase() !== 'utf-8') {
      throw new TypeError(`mimeType "${mimeType}": text is always saved as UTF-8`);
    }
  }
  return essence;
}

function checkTextFile(file: SavedTextFile): void {
  checkTextFileName(file.fileName);
  textMimeEssence(file.mimeType);
}

/** A browser download of the exact name and MIME type. Never resolves null. */
export function createWebTextFileSaver(host?: WebDownloadHost): TextFileSaver {
  return {
    save(file) {
      return new Promise((resolve) => {
        checkTextFile(file);
        downloadViaAnchor(host, file.fileName, file.text, file.mimeType);
        resolve(WEB_PLACE);
      });
    },
  };
}

/**
 * Android: the system "create document" screen, given the MIME essence. iOS: the app's
 * Documents folder, shown in Files. Resolves the place to tell the learner, or null on cancel.
 */
export function createNativeTextFileSaver(
  plugin: Pick<NativeBackupFilePlugin, 'saveText'> = nativeBackupFilePlugin,
  platform: () => string = () => Capacitor.getPlatform(),
): TextFileSaver {
  return {
    async save(file) {
      checkTextFile(file);
      const { location } = await plugin.saveText({
        fileName: file.fileName,
        mimeType: file.mimeType,
        text: file.text,
      });
      if (location === undefined || location === null) return null;
      return platform() === 'ios' ? IOS_PLACE : ANDROID_PLACE;
    },
  };
}
