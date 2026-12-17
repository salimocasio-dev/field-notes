import {
  mergeWordKey,
  supportsWordKeyMerge,
  townItemProgressKey,
  type Language,
  type ProgressStore,
  type TownPack,
} from '@coqui/contracts';

// town_runtime.dart: the Town packs, their storage and their saved word names.

export type TownPackCode = 'es' | 'fr' | 'ar';

export const TOWN_PACK_CODES: readonly TownPackCode[] = ['es', 'fr', 'ar'];

/** `'es-PR'`, `'fr-FR'`, `'ar-XA'` and the like as their pack code; null when not one. */
export function tryNormalizeTownPackCode(raw: string | null | undefined): TownPackCode | null {
  const value = raw?.trim().toLowerCase() ?? '';
  return TOWN_PACK_CODES.find((code) => value === code || value.startsWith(`${code}-`)) ?? null;
}

export function normalizeTownPackCode(raw: string | null | undefined): TownPackCode {
  return tryNormalizeTownPackCode(raw) ?? 'es';
}

/** The storage space features ask for by name; the host gives them the active pack's own. */
export const TOWN_PREFS_STORAGE_SPACE = 'town';

/** The space of one pack's Town save: `town_es`, `town_fr`, `town_ar`. */
export function townPackStorageSpace(packCode: string): string {
  return `town_${normalizeTownPackCode(packCode)}`;
}

/** The pack's language under the app's code, so progress is stored by `es`, `fr` or `ar`. */
export function storeLanguageForPack(packCode: TownPackCode, packLanguage: Language): Language {
  return { ...packLanguage, code: packCode };
}

/**
 * Moves every record kept under a Town item id onto that item's saved name (old Town progress
 * saved as `item_bed` becomes `cama`). Runs on every start with no flag. Returns how many moved.
 */
export function mergeTownItemIdWords(
  pack: TownPack,
  progress: ProgressStore,
  report: (error: unknown, itemId: string) => void = (error, itemId) => {
    console.error(`while merging the Town word ${itemId}`, error);
  },
): number {
  if (!supportsWordKeyMerge(progress)) return 0;
  const items = Object.values(pack.items).sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  let moved = 0;
  for (const item of items) {
    const key = townItemProgressKey(item);
    if (key === '' || key === item.id || progress.word(item.id) === null) continue;
    try {
      if (mergeWordKey(progress, item.id, key)) moved += 1;
    } catch (error) {
      report(error, item.id);
    }
  }
  return moved;
}
