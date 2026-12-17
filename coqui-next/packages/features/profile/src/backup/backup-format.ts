import {
  backupFileName,
  courseLanguage,
  progressLanguage,
  supportsLanguageCatalog,
} from "@coqui/contracts";
import type { CoquiServices } from "@coqui/wiring";
import type { ProfileExtras } from "../types.ts";
import { backupErrorWriteFailed, backupSavedTo } from "../wording.ts";
import { localCalendarDateAt } from "../yo/me-data.ts";

export function knownLanguageNames(
  services: CoquiServices,
  extras?: ProfileExtras,
): Readonly<Record<string, string>> {
  const names: Record<string, string> = {};
  for (const catalog of extras?.availableCourses ?? []) {
    const lang = courseLanguage(catalog);
    names[lang.code] = lang.englishName;
  }
  if (supportsLanguageCatalog(services.courseCatalog)) {
    const lang = courseLanguage(services.courseCatalog);
    names[lang.code] = lang.englishName;
  }
  names[services.language.code] = services.language.englishName;
  const progressLang = progressLanguage(services.progressStore);
  names[progressLang.code] = progressLang.englishName;
  return names;
}

export async function runBackupSave(
  services: CoquiServices,
  extras?: ProfileExtras,
): Promise<{ readonly status: string | null; readonly error: string | null }> {
  const progressBackup = extras?.progressBackup;
  const saver = extras?.backupFileSaver;
  if (progressBackup === undefined || saver === undefined) {
    return { status: null, error: backupErrorWriteFailed };
  }
  try {
    const text = await progressBackup.makeFile();
    const made = localCalendarDateAt(services.clock.nowMs());
    const place = await saver.save(backupFileName(made), text);
    if (place === null) {
      return { status: null, error: null };
    }
    return { status: backupSavedTo(place), error: null };
  } catch {
    return { status: null, error: backupErrorWriteFailed };
  }
}
