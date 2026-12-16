// Every expected value is what the real Dart code (language.dart) returns on the Dart
// 3.14.0 VM. Most characters here are newer than Unicode 16, so a host's own \p{..}
// classes would split these words differently.
import { describe, expect, test } from 'vitest';
import { isDartLetterMarkOrNumber, isDartLetterOrNumber } from '../src/dart-unicode-classes';
import { languageTokens, makeLanguage, normalizeForLanguage, SPANISH } from '../src/index';

const arabic = makeLanguage({ ...SPANISH, code: 'ar', script: 'Arab', direction: 'rtl' });

type Token = [text: string, start: number, end: number];

interface Line {
  readonly name: string;
  readonly input: string;
  readonly latin: readonly Token[];
  readonly arab: readonly Token[];
  readonly normalized: string;
}

const LINES: readonly Line[] = [
  {
    name: 'an Arabic letter newer than Unicode 16 stays inside its word',
    input: 'ب࢏ت',
    latin: [['ب࢏ت', 0, 3]],
    arab: [['ب࢏ت', 0, 3]],
    normalized: ' ب࢏ت ',
  },
  {
    name: 'supplementary letters take two UTF-16 units each',
    input: 'a \u{10940}\u{10941}b \u{1F600}\u{20000}.',
    latin: [
      ['a', 0, 1],
      ['\u{10940}\u{10941}b', 2, 7],
      ['\u{20000}', 10, 12],
    ],
    arab: [
      ['a', 0, 1],
      ['\u{10940}\u{10941}b', 2, 7],
      ['\u{20000}', 10, 12],
    ],
    normalized: ' a \u{10940}\u{10941}b \u{20000} ',
  },
  {
    name: 'a mark on its own is an Arabic token only',
    input: '᫏',
    latin: [],
    arab: [['᫏', 0, 1]],
    normalized: '  ',
  },
  {
    name: 'a mark joins an Arabic token and splits a Latin one',
    input: 'ب᫏ت a᫏b',
    latin: [
      ['ب', 0, 1],
      ['ت', 2, 3],
      ['a', 4, 5],
      ['b', 6, 7],
    ],
    arab: [
      ['ب᫏ت', 0, 3],
      ['a᫏b', 4, 7],
    ],
    normalized: ' ب ت a b ',
  },
  {
    name: 'numbers newer than Unicode 16',
    input: '\u{11DE0}\u{11DE1}+౜7 \u{16FF4}',
    latin: [
      ['\u{11DE0}\u{11DE1}', 0, 4],
      ['౜7', 5, 7],
      ['\u{16FF4}', 8, 10],
    ],
    arab: [
      ['\u{11DE0}\u{11DE1}', 0, 4],
      ['౜7', 5, 7],
      ['\u{16FF4}', 8, 10],
    ],
    normalized: ' \u{11DE0}\u{11DE1} ౜7 \u{16FF4} ',
  },
  {
    name: 'emoji split words, a supplementary mark does not split an Arabic one',
    input: 'a\u{1F600}\u{E0100}b \u{10D40}\u{10D69}',
    latin: [
      ['a', 0, 1],
      ['b', 5, 6],
      ['\u{10D40}', 7, 9],
    ],
    arab: [
      ['a', 0, 1],
      ['\u{E0100}b', 3, 6],
      ['\u{10D40}\u{10D69}', 7, 11],
    ],
    normalized: ' a b \u{10D40} ',
  },
];

describe.each(LINES)('$name', ({ input, latin, arab, normalized }) => {
  const tokens = (language: typeof SPANISH): Token[] =>
    languageTokens(language, input).map((token) => [token.text, token.start, token.end]);

  test('Latin tokens', () => {
    expect(tokens(SPANISH)).toEqual(latin);
  });

  test('Arabic tokens', () => {
    expect(tokens(arabic)).toEqual(arab);
  });

  test('Arabic normalisation', () => {
    expect(normalizeForLanguage(arabic, input)).toBe(normalized);
  });
});

test.each<[number, boolean, boolean]>([
  [0x2f, false, false],
  [0x30, true, true],
  [0x39, true, true],
  [0x3a, false, false],
  [0x40, false, false],
  [0x41, true, true],
  [0x5a, true, true],
  [0x5b, false, false],
  [0x88f, true, true],
  [0x890, false, false],
  [0xc5c, true, true],
  [0x1acf, false, true],
  [0x1add, false, true],
  [0x1ade, false, false],
  [0xa7f1, true, true],
  [0x10940, true, true],
  [0x11de0, true, true],
  [0x11de9, true, true],
  [0x11dea, false, false],
  [0x16ff4, true, true],
  [0x1f600, false, false],
  [0x3347b, false, false],
  [0xe0100, false, true],
  [0x10ffff, false, false],
])('code point %i is in the classes the VM puts it in', (codePoint, wordy, marked) => {
  expect(isDartLetterOrNumber(codePoint)).toBe(wordy);
  expect(isDartLetterMarkOrNumber(codePoint)).toBe(marked);
});

// The count and the sum of the code points in each class, over the whole range.
test.each([
  ['[\\p{L}\\p{N}]', isDartLetterOrNumber, 147596, 16280671617],
  ['[\\p{L}\\p{M}\\p{N}]', isDartLetterMarkOrNumber, 150139, 16598971146],
])('the table for %s holds what the VM answered', (_, holds, count, sum) => {
  let found = 0;
  let total = 0;
  for (let codePoint = 0; codePoint <= 0x10ffff; codePoint += 1) {
    if (!holds(codePoint)) continue;
    found += 1;
    total += codePoint;
  }
  expect([found, total]).toEqual([count, sum]);
});
