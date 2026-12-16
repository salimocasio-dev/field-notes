/** Caption track selection. Exact port of the Flutter worker's preference order. */

export interface CaptionTrack {
  readonly languageCode?: unknown;
  readonly kind?: unknown;
  readonly baseUrl?: unknown;
}

// worker.js: pickTrack
export function pickTrack<T extends CaptionTrack>(
  tracks: readonly T[] | null | undefined,
  lang: string | null | undefined,
): T | null {
  if (!Array.isArray(tracks) || tracks.length === 0) return null;
  const list = tracks as readonly T[];
  const target = (lang || 'es').toLowerCase();
  const baseLang = target.split('-')[0] ?? target;
  const matches = (t: T, exact: boolean): boolean => {
    const code = typeof t.languageCode === 'string' ? t.languageCode.toLowerCase() : '';
    return exact ? code === target : code === baseLang || code.startsWith(`${baseLang}-`);
  };
  return (
    list.find((t) => matches(t, true) && t.kind !== 'asr') ||
    list.find((t) => matches(t, false) && t.kind !== 'asr') ||
    list.find((t) => matches(t, true) && t.kind === 'asr') ||
    list.find((t) => matches(t, false) && t.kind === 'asr') ||
    list.find((t) => t.kind !== 'asr') ||
    list[0] ||
    null
  );
}
