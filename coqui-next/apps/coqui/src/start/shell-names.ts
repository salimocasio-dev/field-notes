import { makeLanguage, SPANISH, type Language } from '@coqui/contracts';

// shell_names.dart: the bar's course-language words, read before any course or pack loads. Words of
// a course language are data, not code.

export const SHELL_NAMES_PATH = 'coqui/app/assets/shell/names.json';

interface Names {
  readonly town: string | null;
  readonly language: Language | null;
}

export interface ShellNames {
  /** Every language the file names, in its order. Spanish alone when it names none. */
  readonly languages: readonly Language[];
  /** The language `code` names; Spanish for one the file does not have. */
  language(code: string): Language;
  /** The Town's name in `language`, else its map tab's name. */
  town(language: Language): string;
}

const baseOf = (code: string): string => code.split('-')[0] ?? code;

function record(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

function words(value: unknown): Record<string, string> {
  const entries = Object.entries(record(value) ?? {});
  if (!entries.every(([, word]) => typeof word === 'string')) throw new TypeError('words');
  return Object.fromEntries(entries) as Record<string, string>;
}

function text(value: unknown): string {
  if (typeof value !== 'string' || value === '') throw new TypeError('text');
  return value;
}

// The app's code (`fr`), not the pack's (`fr-FR`): progress is stored by it.
function languageOf(code: string, value: unknown): Language | null {
  const raw = record(value);
  if (raw === null) return null;
  try {
    const direction = raw['direction'];
    if (direction !== 'ltr' && direction !== 'rtl') return null;
    return makeLanguage({
      code,
      englishName: text(raw['englishName']),
      nativeName: text(raw['nativeName']),
      recognitionLocale: text(raw['recognitionLocale']),
      direction,
      script: text(raw['script']),
      partnerName: text(raw['partnerName']),
      callAgentId: text(raw['callAgentId']),
      micWords: words(raw['micWords']),
      tabNames: words(raw['tabNames']),
      a11yWords: words(raw['a11yWords']),
    });
  } catch {
    return null;
  }
}

function namesOf(byCode: ReadonlyMap<string, Names>): ShellNames {
  const named = [...byCode.values()].flatMap(({ language }) => (language === null ? [] : [language]));
  const languages = named.some((language) => language.code === SPANISH.code)
    ? named
    : [SPANISH, ...named];
  return {
    languages,
    language: (code) => byCode.get(baseOf(code))?.language ?? SPANISH,
    town: (language) =>
      byCode.get(baseOf(language.code))?.town ?? language.tabNames.map,
  };
}

/** Spanish only, and the Town goes by the map tab's name. */
export const NO_SHELL_NAMES: ShellNames = namesOf(new Map());

export function parseShellNames(source: string): ShellNames {
  const byCode = new Map<string, Names>();
  for (const [code, value] of Object.entries(record(JSON.parse(source)) ?? {})) {
    const entry = record(value);
    if (entry === null) continue;
    const town = entry['town'];
    byCode.set(code, {
      town: typeof town === 'string' && town !== '' ? town : null,
      language:
        languageOf(code, entry['language']) ?? (code === SPANISH.code ? SPANISH : null),
    });
  }
  return namesOf(byCode);
}
