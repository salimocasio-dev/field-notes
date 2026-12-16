// The expected names are what the Dart 3.14.0 VM returns for `String.toLowerCase`.
import { describe, expect, test } from 'vitest';
import { dartToLowerCase } from '../src/dart-lowercase';
import { makeLanguage, normalizeForLanguage, SPANISH } from '../src/index';

test.each<[string, string, string]>([
  ['empty', '', ''],
  ['ASCII', 'AZaz09 @[', 'azaz09 @['],
  ['Latin-1, and the multiplication sign stays', 'ÀÑÞ×', 'àñþ×'],
  ['dotted İ is a plain i', 'İstanbul', 'istanbul'],
  ['dotless ı stays', 'Iı', 'iı'],
  ['no final sigma', 'ΟΣ', 'οσ'],
  ['no final sigma between words', 'ΟΔΟΣ ΟΔΟΣ.', 'οδοσ οδοσ.'],
  ['sigma inside and at the end', 'ΣΑΣ', 'σασ'],
  ['a lone sigma', 'Σ', 'σ'],
  ['a written final sigma stays', 'ς', 'ς'],
  ['capitals that map far away', 'ŸẞΩK', 'ÿßωk'],
  ['title case', 'ǅ', 'ǆ'],
  ['a supplementary capital the VM knows', '\u{10400}', '\u{10428}'],
  ['lone surrogates', 'A\ud801A\udc00A\ud801', 'a\ud801a\udc00a\ud801'],
])('%s', (_, input, expected) => {
  expect(dartToLowerCase(input)).toBe(expected);
});

// Newer than the VM's case table: JavaScript lowercases every one of these.
test.each<[string, string]>([
  ['Greek yot', 'Ϳ'],
  ['Cyrillic pe with descender', 'Ԥ'],
  ['Georgian Mtavruli', 'Ა'],
  ['Cherokee', 'ᎠᏰ'],
  ['Glagolitic', 'Ⱟ'],
  ['Latin extended', 'Ɦ'],
  ['Osage', '\u{104b0}'],
  ['Vithkuqi', '\u{10570}'],
  ['Warang Citi', '\u{118a0}'],
  ['Medefaidrin', '\u{16e40}'],
  ['Adlam', '\u{1e900}'],
])('%s capitals stay, as in the VM', (_, capitals) => {
  expect(dartToLowerCase(capitals)).toBe(capitals);
});

describe('normalising uses it', () => {
  const arabic = makeLanguage({ ...SPANISH, code: 'ar', script: 'Arab', direction: 'rtl' });

  test('a dotted İ does not split a word in Arabic matching', () => {
    expect(normalizeForLanguage(arabic, 'من İstanbul')).toBe(' من istanbul ');
  });
});
