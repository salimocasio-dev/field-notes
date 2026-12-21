// Pure reading of the stored word progress. The store keeps one JSON string under the legacy key, shaped `{ palabras: {...}, v }`;
// a word entry lives inside the `palabras` map. Hand-written expectation: giving Abuela the water teaches the word `toma`
// (family_house/q03.json step q3GiveAbuela1 teachVocab verb_drink_take, family-house-table.ts met verb_drink_take, audio manifest text "toma").
export const PALABRAS_KEY = 'coqui.palabras.v1';
export const TAUGHT_WORD = 'toma';

export type WordMap = Readonly<Record<string, unknown>>;

/** The palabras map in a key-value dump, or the reason it cannot be read. */
export function readWords(dump: Readonly<Record<string, string>>): { readonly map: WordMap } | { readonly problem: string } {
  const raw = dump[PALABRAS_KEY];
  if (raw === undefined) return { problem: `the dump has no ${PALABRAS_KEY} key (keys: ${Object.keys(dump).join(', ') || 'none'})` };
  let parsed: unknown;
  try { parsed = JSON.parse(raw); } catch { return { problem: `${PALABRAS_KEY} is not JSON` }; }
  const map = typeof parsed === 'object' && parsed !== null ? (parsed as Record<string, unknown>)['palabras'] : undefined;
  if (typeof map !== 'object' || map === null || Array.isArray(map)) return { problem: `${PALABRAS_KEY} has no palabras map` };
  return { map: map as WordMap };
}

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** Before the input and after it: the word must now have a real entry that it did not have, or that has changed. An empty or unchanged map fails. */
export function judgeWordAdded(before: Readonly<Record<string, string>>, after: Readonly<Record<string, string>>, word = TAUGHT_WORD): string[] {
  const a = readWords(before);
  const b = readWords(after);
  if ('problem' in a) return [`before the input: ${a.problem}`];
  if ('problem' in b) return [`after the input: ${b.problem}`];
  const problems: string[] = [];
  if (Object.keys(b.map).length === 0) problems.push('the word map is empty after the input');
  const entry = b.map[word];
  if (typeof entry !== 'object' || entry === null) problems.push(`no entry for "${word}" after the input (words: ${Object.keys(b.map).join(', ') || 'none'})`);
  else if (Array.isArray(entry) || Object.keys(entry).length === 0) problems.push(`the entry for "${word}" is not a word record (${JSON.stringify(entry)})`);
  else if (same(a.map[word], entry)) problems.push(`the entry for "${word}" did not change with the input`);
  if (same(a.map, b.map)) problems.push('the word map is unchanged by the input');
  return problems;
}

/** The same palabras map as a reference read (after a restart, or after the same input again). */
export function judgeWordsKept(reference: Readonly<Record<string, string>>, later: Readonly<Record<string, string>>, label: string, word = TAUGHT_WORD): string[] {
  const a = readWords(reference);
  const b = readWords(later);
  if ('problem' in a) return [`${label}: reference ${a.problem}`];
  if ('problem' in b) return [`${label}: ${b.problem}`];
  const problems: string[] = [];
  if (!same(a.map, b.map)) problems.push(`${label}: the word map changed`);
  if (!same(a.map[word], b.map[word])) problems.push(`${label}: the entry for "${word}" changed`);
  return problems;
}
