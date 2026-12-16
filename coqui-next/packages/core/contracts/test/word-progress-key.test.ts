// Port of word_progress_key_test.dart.
import { describe, expect, test } from 'vitest';
import {
  addedWordKey,
  itemsForProgressKey,
  makeTownItem,
  mergeWordKey,
  supportsWordKeyMerge,
  type TownItem,
  townItemProgressKey,
  type TownPack,
  UnsupportedCapabilityError,
  wordProgressKey,
} from '../src/index';
import { plainStore } from './fakes';

const samples: readonly (readonly [string, string])[] = [
  ['cama', 'cama'],
  ['  Cama  ', 'cama'],
  ['buenos   días', 'buenos días'],
  ['buenos\t\n días', 'buenos días'],
  ['Papá', 'papá'],
  ['¿Cómo  estás?', '¿cómo estás?'],
  ['  ¿CÓMO ESTÁS?  ', '¿cómo estás?'],
  ['', ''],
  ['   ', ''],
  // As the Dart VM writes them: a plain i for dotted İ, no final sigma.
  ['İstanbul', 'istanbul'],
  ['ΟΣ', 'οσ'],
];

function item(id: string, lemma: string): TownItem {
  return makeTownItem({ id, lemma, kind: 'word', level: 'a1' });
}

describe('wordProgressKey', () => {
  test.each(samples)('%j -> %j', (input, expected) => {
    expect(wordProgressKey(input)).toBe(expected);
    expect(addedWordKey(input)).toBe(expected);
  });

  test('accents stay: papa and papá are two words', () => {
    expect(wordProgressKey('papa')).not.toBe(wordProgressKey('papá'));
  });
});

test('a Town item is saved under its lemma, not its id', () => {
  expect(townItemProgressKey(item('item_bed', 'cama'))).toBe('cama');
  expect(townItemProgressKey(item('item_x', 'Buenos  Días'))).toBe('buenos días');
});

test('itemsForProgressKey finds every item with that name, sorted by id', () => {
  const items = [
    item('item_park_bench', 'banco'),
    item('item_fort', 'fuerte'),
    item('item_bed', 'cama'),
    item('item_bank', 'banco'),
    item('adj_strong', 'fuerte'),
  ];
  const pack = { items: Object.fromEntries(items.map((entry) => [entry.id, entry])) } as TownPack;
  const ids = (key: string): string[] => itemsForProgressKey(pack, key).map((entry) => entry.id);
  expect(ids('banco')).toEqual(['item_bank', 'item_park_bench']);
  expect(ids('fuerte')).toEqual(['adj_strong', 'item_fort']);
  expect(ids('cama')).toEqual(['item_bed']);
  expect(ids('mesa')).toEqual([]);
  expect(ids('item_bank')).toEqual([]);
  expect(ids('Banco')).toEqual([]);
  expect(Object.isFrozen(itemsForProgressKey(pack, 'banco'))).toBe(true);
});

describe('the merge seam', () => {
  test('a plain store does not support it and throws', () => {
    const store = plainStore();
    expect(supportsWordKeyMerge(store)).toBe(false);
    expect(() => mergeWordKey(store, 'item_bed', 'cama')).toThrow(UnsupportedCapabilityError);
  });

  test.each([true, false])('a store with the seam gets the call and returns %s', (result) => {
    const calls: [string, string][] = [];
    const store = {
      ...plainStore(),
      mergeWordKey: (from: string, into: string): boolean => {
        calls.push([from, into]);
        return result;
      },
    };
    expect(supportsWordKeyMerge(store)).toBe(true);
    expect(mergeWordKey(store, 'item_bed', 'cama')).toBe(result);
    expect(calls).toEqual([['item_bed', 'cama']]);
  });
});
