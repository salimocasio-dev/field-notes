import { normalizeForLanguage, SPANISH } from './language';

// normalize.dart: normalize (old JS: PAL.norm)
/** Spanish word matching. Deprecated in Dart in favour of the language's own rules. */
export function normalize(value: string | null): string {
  return normalizeForLanguage(SPANISH, value);
}
