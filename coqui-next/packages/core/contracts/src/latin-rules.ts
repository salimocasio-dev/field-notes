import { NORMALIZE_TABLE } from './normalize-table';
import { dartTrim } from './text';

const FOLD: ReadonlyMap<string, string> = new Map(
  Object.entries(NORMALIZE_TABLE).flatMap(([result, characters]) =>
    Array.from(characters, (character): [string, string] => [character, result]),
  ),
);

// latin_rules.dart: normalizeLatin (old JS: PAL.norm)
/**
 * Accents, case and punctuation are ignored; every run of anything that is not a-z
 * or 0-9 is one space; one space each side.
 */
export function normalizeLatin(value: string | null): string {
  let out = '';
  for (const character of value ?? '') {
    out += /^[a-z0-9]$/.test(character) ? character : (FOLD.get(character) ?? ' ');
  }
  return ` ${dartTrim(out.replace(/[^a-z0-9]+/g, ' '))} `;
}
