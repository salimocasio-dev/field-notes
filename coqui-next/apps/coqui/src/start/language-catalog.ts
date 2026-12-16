import type { CourseCatalog, Language, LanguageCatalog } from '@coqui/contracts';

// town_runtime.dart: LanguageOnlyCatalog. French and Arabic have no course: the screens that only
// need to know the language are given this.
export function languageOnlyCatalog(language: Language): CourseCatalog & LanguageCatalog {
  return {
    language,
    load: () => Promise.resolve(),
    places: [],
    meta: () => null,
    story: () => Promise.resolve({}),
    book: () => Promise.resolve(null),
    pairs: [],
    pairFor: () => null,
    levelItems: [],
    callFor: () => null,
    clip: () => null,
    fixedClip: () => '',
    goodbyeWords: [],
    linesWith: () => Promise.resolve([]),
  };
}
