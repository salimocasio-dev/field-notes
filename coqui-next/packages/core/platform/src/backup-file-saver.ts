// coqui_platform backup/backup_file_saver.dart, web/web_backup_file_saver.dart and
// io/io_backup_file_saver.dart.
import { Capacitor } from '@capacitor/core';
import type { BackupFileSaver } from '@coqui/contracts';
import { nativeBackupFilePlugin, type NativeBackupFilePlugin } from './plugins';

// backup_file_saver.dart: webBackupPlace, iosBackupPlace, androidBackupPlace
const WEB_PLACE = 'your downloads';
const IOS_PLACE = 'the Files app';
const ANDROID_PLACE = 'the folder you picked';

// Safari needs the address for a while after the click.
const REVOKE_AFTER_MS = 60_000;

// backup_file_saver.dart: checkBackupFileName
function checkBackupFileName(name: string): void {
  if (name === '' || name.includes('/') || name.includes('\\') || name.startsWith('.')) {
    throw new TypeError(`fileName "${name}": not a plain file name`);
  }
}

/** The parts of `window` a download uses. */
export interface WebDownloadHost {
  readonly document: Document;
  readonly URL: {
    createObjectURL(blob: Blob): string;
    revokeObjectURL(url: string): void;
  };
  setTimeout(handler: () => void, ms: number): unknown;
}

/** A browser download. A browser cannot tell a cancel, so this never resolves null. */
export function createWebBackupFileSaver(host?: WebDownloadHost): BackupFileSaver {
  return {
    save(fileName, text) {
      return new Promise((resolve) => {
        checkBackupFileName(fileName);
        const win: WebDownloadHost = host ?? globalThis.window;
        let url: string | null = null;
        let anchor: HTMLAnchorElement | null = null;
        try {
          url = win.URL.createObjectURL(new Blob([text], { type: 'application/json' }));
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
        resolve(WEB_PLACE);
      });
    },
  };
}

/** The app's own copies of a backup on its way out. Never the file the learner picked. */
export interface BackupStaging {
  /** Deletes the copies no save is using and names the ones still there. */
  purgeStaging(): Promise<readonly string[]>;
}

/**
 * Android: the system "create document" screen. iOS: the app's Documents folder, shown in
 * Files. Resolves the place to tell the learner, or null when they cancel.
 */
export function createNativeBackupFileSaver(
  plugin: NativeBackupFilePlugin = nativeBackupFilePlugin,
  platform: () => string = () => Capacitor.getPlatform(),
): BackupFileSaver & BackupStaging {
  return {
    async save(fileName, text) {
      checkBackupFileName(fileName);
      const { location } = await plugin.save({ fileName, text });
      if (location === undefined || location === null) return null;
      return platform() === 'ios' ? IOS_PLACE : ANDROID_PLACE;
    },

    async purgeStaging() {
      return (await plugin.purgeStaging()).remaining;
    },
  };
}
