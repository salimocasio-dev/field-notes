import { strict as assert } from 'node:assert';
import { normalizeForLanguage } from '@coqui/contracts';
import type { TownItem } from '@coqui/contracts';
import type { LoadedTownPack } from '@coqui/content';
import { trim } from '../json.ts';

export function verifySpanishVocabulary(pack: LoadedTownPack): { a1: number; a2: number; active: number; receptive: number } {
  const items = Object.values(pack.items);
  const a1 = items.filter((item) => item.level === 'a1');
  const a2 = items.filter((item) => item.level === 'a2');
  const active = a2.filter((item) => item.speakingTier === 'active').length;
  const receptive = a2.filter((item) => item.speakingTier === 'receptiveFirst').length;
  assert.deepEqual([items.length, a1.length, a2.length], [923, 497, 426], 'Spanish item distribution');
  assert(active >= 256 && active <= 298 && receptive >= 128 && receptive <= 170, 'Spanish speaking tier distribution');
  assert(a1.every((item) => item.situationId === null) && a2.every((item) => item.situationId !== null), 'Spanish item situation IDs');
  const verbs = a2.filter((item) => item.kind === 'verbForm');
  assert.deepEqual([verbs.length, verbs.filter((item) => item.speakingTier === 'active').length,
    verbs.filter((item) => item.speakingTier === 'receptiveFirst').length], [48, 34, 14]);
  assert.equal(items.filter((item) => item.isFalseFriend).length, 33);
  assert.equal(items.filter((item) => item.tags.has('pcic_a1_gap')).length, 14);
  assert.equal(items.filter((item) => item.tags.has('pr_confirm')).length, 45);

  const stages = new Map<string, number>();
  for (const item of a1) {
    const stage = [...item.tags].sort().find((tag) => tag.startsWith('stage:'));
    assert(stage !== undefined && /^stage:a1_(?:[1-9]|10)$/.test(stage), `${item.id} missing A1 stage`);
    stages.set(item.id, Number(stage.slice('stage:a1_'.length)) - 1);
  }
  assert.equal(a1.filter((item) => item.isCore).length, 281);
  assert.equal(new Set(stages.values()).size, 10, 'Spanish stage count');

  const unlocked = pack.layout.buildings.filter((b) => b.lockedUntilLevel === 'a1' && b.unlockWords.length === 0)
    .map(({ id }) => id).sort();
  assert.deepEqual(unlocked, [
    'bus_stop', 'diner', 'family_house', 'grocery_store', 'home', 'town_beach', 'town_fort', 'town_park', 'town_square',
  ], 'A1 unlocked buildings');
  const earliest = new Map<string, number>();
  const a1Buildings = new Set(pack.layout.buildings.filter((b) => b.lockedUntilLevel === 'a1').map(({ id }) => id));
  for (const room of Object.values(pack.rooms)) {
    if (room.buildingId === 'home' || !a1Buildings.has(room.buildingId)) continue;
    for (const area of room.touchAreas) {
      const stage = area.itemId === null ? undefined : stages.get(area.itemId);
      if (stage !== undefined) earliest.set(room.buildingId, Math.min(stage, earliest.get(room.buildingId) ?? stage));
    }
  }
  assert.deepEqual(Object.fromEntries(earliest), {
    family_house: 0, town_park: 0, grocery_store: 0, bus_stop: 4, town_square: 5, town_beach: 6, diner: 7, town_fort: 9,
  }, 'Spanish A1 building unlock stages');
  assert(!Object.hasOwn(pack.items, 'item_the_night'));
  assert(pack.items['item_night']?.lemma === 'noche' && pack.items['item_night'].synonyms.includes('la noche'));
  assert(pack.items['phrase_hello']?.synonyms.includes('buenas'));
  assert(['como estas', '¿cómo está?', 'como esta'].every((form) => pack.items['phrase_how_are_you']?.synonyms.includes(form)));
  verifyRegionalVocabulary(pack);
  verifyPorchVocabulary(pack);
  verifyQuestWordResolution(pack);
  return { a1: a1.length, a2: a2.length, active, receptive };
}

export function wordForms(item: TownItem): string[] {
  return Object.entries(item.forms)
    .filter(([key]) => key !== 'gender' && key !== 'article' && key !== 'clipId')
    .map(([, value]) => value);
}

function verifyRegionalVocabulary(pack: LoadedTownPack): void {
  const vocabulary = [
    ['item_glasses', 'espejuelos', ['gafas', 'lentes']],
    ['item_dress', 'traje', ['vestido']],
    ['item_fiance', 'novio', ['novia']],
    ['adv_there', 'allá', ['allí']],
    ['item_ball', 'bola', ['pelota']],
    ['item_comb', 'peinilla', ['peine']],
  ] as const;
  for (const [id, lemma, synonyms] of vocabulary) {
    const item = pack.items[id];
    assert(item?.lemma === lemma && synonyms.every((synonym) => item.synonyms.includes(synonym)),
      `${id} Puerto Rican lemma/synonyms`);
  }
  assert(pack.items['item_hair_formal']?.lemma === 'cabello' && pack.items['item_hair_formal'].synonyms.length === 0,
    'item_hair_formal lemma and synonyms');
  assert.equal(pack.items['item_bun']?.isCore, false, 'item_bun isCore');
  assert(pack.items['item_comb']?.tags.has('regional:pr'), 'item_comb regional:pr tag');
  assert(pack.items['item_lemonade']?.forms['measureWord'] === 'vaso de limonada' &&
    pack.items['item_lemonade'].tags.has('measure_m'), 'item_lemonade measure');
  assert(pack.items['item_drink']?.tags.has('countable') && !pack.items['item_drink'].tags.has('drink'), 'item_drink tags');
}

function verifyPorchVocabulary(pack: LoadedTownPack): void {
  for (const [id, lemma, meaning] of [
    ['item_grandmother', 'abuela', 'grandmother'], ['item_plant', 'mata', 'plant'], ['item_thirst', 'sed', 'thirst'],
  ] as const) {
    assert.deepEqual([pack.items[id]?.lemma, pack.items[id]?.meaning], [lemma, meaning], `${id} lemma and meaning`);
  }
  assert(!pack.items['item_grandparent']?.synonyms.includes('abuela'), 'item_grandparent must not contain abuela synonym');
  for (const [id, lemma, meaning, plural] of [
    ['item_mailbox', 'buzón', 'mailbox', 'buzones'], ['item_umbrella', 'paraguas', 'umbrella', 'paraguas'],
  ] as const) {
    const item = pack.items[id];
    assert(item, `missing staged Porch item ${id}`);
    assert.deepEqual([item.level, item.lemma, item.meaning, item.forms['plural'], item.forms['gender'], item.forms['article']],
      ['a1', lemma, meaning, plural, 'm', 'el'], `${id} staged Porch item fields`);
  }
  for (const id of ['item_plant', 'item_mailbox', 'item_umbrella']) {
    const tags = pack.items[id]?.tags;
    assert(tags?.has('countable') && tags.has('stage:a1_1') && !tags.has('quest_lookup'), `${id} staged Porch tags`);
  }
  for (const id of ['item_water', 'item_juice']) {
    const tags = pack.items[id]?.tags;
    assert(tags?.has('stage:a1_1') && !tags.has('stage:a1_4'), `${id} must have stage:a1_1 and not stage:a1_4`);
  }
  for (const id of [
    'phrase_hello', 'verb_knock', 'item_door', 'item_window', 'item_grandmother', 'phrase_how_are_you',
    'adv_well', 'verb_open', 'item_water', 'item_drinking_glass', 'phrase_youre_welcome', 'item_juice',
    'verb_want_1sg', 'adj_big', 'adj_small', 'verb_drink_take', 'phrase_please', 'phrase_thank_you',
    'verb_close', 'phrase_goodbye', 'item_house', 'adv_yes', 'adv_no', 'item_chair', 'verb_sit_down',
  ]) {
    assert(pack.items[id]?.tags.has('stage:a1_1'), `${id} missing stage:a1_1 tag`);
  }
}

// The Town quest lookup prefers the accent-preserving match, then the language fold.
function verifyQuestWordResolution(pack: LoadedTownPack): void {
  const exact = new Map<string, TownItem>();
  const folded = new Map<string, TownItem>();
  const fold = (word: string): string => trim(normalizeForLanguage(pack.language, word));
  const exactKey = (word: string): string => trim(word).toLowerCase();
  for (const item of Object.values(pack.items)) {
    for (const word of [item.lemma, ...wordForms(item), ...item.synonyms]) {
      for (const [index, key] of [[exact, exactKey(word)], [folded, fold(word)]] as const) {
        const previous = index.get(key);
        if (key !== '' && (previous === undefined || (trim(previous.meaning ?? '') === '' && trim(item.meaning ?? '') !== ''))) {
          index.set(key, item);
        }
      }
    }
  }
  const expected = {
    llama: 'verb_call', abuela: 'item_grandmother', todos: 'pron_everyone', tienen: 'verb_have_3sg',
    sed: 'item_thirst', matas: 'item_plant', tómate: 'verb_drink_take', tomate: 'item_tomato',
    jugo: 'item_juice', mamá: 'item_mom', cierra: 'verb_close', ventana: 'item_window', adiós: 'phrase_goodbye',
    entra: 'verb_enter', casa: 'item_house', siéntate: 'verb_sit_down', grande: 'adj_big', pequeña: 'adj_small',
    pequeñas: 'adj_small',
  };
  for (const [word, id] of Object.entries(expected)) {
    const resolved = exact.get(exactKey(word)) ?? folded.get(fold(word));
    assert.equal(resolved?.id, id, `quest word "${word}" resolution`);
    assert(trim(resolved.meaning ?? '') !== '', `quest word "${word}" missing meaning`);
  }
}
