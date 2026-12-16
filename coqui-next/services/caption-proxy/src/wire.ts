/** Shared wire contract used by both the worker and the native adapter. */

export const VIDEO_ID_RE = /^[A-Za-z0-9_-]{11}$/;
export const LANG_RE = /^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})?$/;
export const DEFAULT_LANG = 'es';
export const VTT_CONTENT_TYPE = 'text/vtt; charset=utf-8';
export const PARAM_VIDEO_ID = 'v';
export const PARAM_LANG = 'lang';

export function isValidVideoId(id: string): boolean {
  return VIDEO_ID_RE.test(id);
}

export function normalizeLang(raw: string | null | undefined): string {
  const trimmed = (raw ?? DEFAULT_LANG).trim();
  return LANG_RE.test(trimmed) ? trimmed : DEFAULT_LANG;
}
