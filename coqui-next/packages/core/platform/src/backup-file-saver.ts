// coqui_platform backup/backup_file_saver.dart, web/web_backup_file_saver.dart and
// io/io_backup_file_saver.dart.
import { Capacitor } from '@capacitor/core';
import type { BackupFileSaver } from '@coqui/contracts';
import { nativeBackupFilePlugin, type NativeBackupFilePlugin } from './plugins';
import {
  ANDROID_PLACE,
  IOS_PLACE,
  WEB_PLACE,
  downloadViaAnchor,
  type WebDownloadHost,
} from './web-download';

// backup_file_saver.dart: checkBackupFileName
function checkBackupFileName(name: string): void {
  if (name === '' || name.includes('/') || name.includes('\\') || name.startsWith('.')) {
    throw new TypeError(`fileName "${name}": not a plain file name`);
  }
}

export type { WebDownloadHost } from './web-download';

/** A browser download. A browser cannot tell a cancel, so this never resolves null. */
export function createWebBackupFileSaver(host?: WebDownloadHost): BackupFileSaver {
  return {
    save(fileName, text) {
      return new Promise((resolve) => {
        checkBackupFileName(fileName);
        downloadViaAnchor(host, fileName, text, 'application/json');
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
  plugin: Pick<NativeBackupFilePlugin, 'save' | 'purgeStaging'> = nativeBackupFilePlugin,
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
