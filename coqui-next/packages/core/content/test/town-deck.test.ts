import { Mulberry32, parseTownDialogueRule, SPANISH, type TownDialogueRule } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { isAllowedTownLine, normalizeTownLine, recordedTownLine, TownLineDeck, TownPackLoader } from '../src/index';
import { memoryReader } from './repo';

const prefix = 'content/town/es';
const manifest = {
  schemaVersion: 1, packCode: 'es', language: SPANISH,
  files: { places: 'town_layout.json', audioManifest: 'audio_manifest.json' },
};

function rule(id: string, template: string, cooldownTicks = 0, criteria = {}): TownDialogueRule {
  return parseTownDialogueRule({ id, template, clipId: id, cooldownTicks, criteria });
}

function reader(rules: readonly TownDialogueRule[], recorded = true, files = {}) {
  return memoryReader({
    [`${prefix}/manifest.json`]: manifest,
    [`${prefix}/town_layout.json`]: { nodes: [], streets: [], buildings: [] },
    [`${prefix}/npcs.json`]: { npcs: [] },
    [`${prefix}/items.json`]: { items: [{ id: 'item_house', lemma: 'casa', kind: 'word', level: 'a1', forms: { article: 'la', singular: 'casa' } }] },
    [`${prefix}/dialogue_rules.json`]: { rules },
    [`${prefix}/numbers.json`]: { countWords: {}, digitWords: {} },
    [`${prefix}/audio_manifest.json`]: {
      schemaVersion: 1,
      clips: Object.fromEntries(rules.map((entry) => [entry.id, {
        path: `audio/es-PR/${entry.id}.mp3`, text: entry.template,
        ...(recorded ? { recordedVoice: 'verified' } : {}),
      }])),
    },
    ...files,
  });
}

describe('Town dialogue decks', () => {
  it('exhausts distinct rendered lines every cycle even when shuffling would repeat the last one', async () => {
    const rules = [rule('a', 'Línea A'), rule('alias', ' LÍNEA   A '), rule('b', 'Línea B'), rule('c', 'Línea C')];
    const pack = await new TownPackLoader(reader(rules)).load('es');
    const deck = new TownLineDeck(pack, { next: () => 0 });
    let last: string | undefined;
    for (let cycle = 0; cycle < 5; cycle++) {
      const seen = new Set<string>();
      for (let index = 0; index < 3; index++) {
        const line = deck.pick('room', rules)?.text;
        expect(line).toBeDefined();
        const normalized = normalizeTownLine(line ?? '');
        expect(normalized).not.toBe(last);
        seen.add(normalized);
        last = normalized;
      }
      expect([...seen].sort()).toEqual(['línea a', 'línea b', 'línea c']);
    }
  });

  it('prefers chatter outside the last three within the remaining cards and guards all pools', async () => {
    const rules = [rule('a', 'Uno'), rule('b', 'Dos'), rule('c', 'Tres'), rule('d', 'Cuatro')];
    const pack = await new TownPackLoader(reader(rules)).load('es');
    const deck = new TownLineDeck(pack, { next: () => 0.9 });
    deck.recordSpoken('Uno');
    deck.recordSpoken('Dos');
    expect(deck.pick('greetings', rules)?.rule.id).toBe('c');
    expect(deck.pick('greetings', rules)?.rule.id).toBe('d');
    expect(deck.pick('other', [rules[3]].filter((entry) => entry !== undefined))).toBeNull();
    expect(deck.pick('greetings', rules)?.rule.id).toBe('a');
    expect(deck.pick('greetings', rules)?.rule.id).toBe('b');
  });

  it('keeps eligible cards before refilling a pool whose candidates shrink mid-cycle', async () => {
    const a = rule('a', 'Uno');
    const b = rule('b', 'Dos');
    const c = rule('c', 'Tres');
    const pack = await new TownPackLoader(reader([a, b, c])).load('es');
    const deck = new TownLineDeck(pack, { next: () => 0.9 });
    expect(deck.pick('room', [a, b, c])?.rule.id).toBe('a');
    expect(deck.pick('room', [a, c])?.rule.id).toBe('c');
    expect(deck.pick('room', [a, c])?.rule.id).toBe('a');
    expect(deck.pick('room', [a])).toBeNull();
    deck.recordSpoken('Otra frase');
    expect(deck.pick('room', [a])?.rule.id).toBe('a');
  });

  it('refills when another speaker used the last card without repeating their line', async () => {
    const rules = [rule('a', 'Uno'), rule('b', 'Dos')];
    const pack = await new TownPackLoader(reader(rules)).load('es');
    const deck = new TownLineDeck(pack, { next: () => 0.9 });
    expect(deck.pick('room', rules)?.rule.id).toBe('a');
    deck.recordSpoken(' DOS ');
    expect(deck.pick('room', rules)?.rule.id).toBe('a');
    expect(deck.pick('room', rules)?.rule.id).toBe('b');
  });

  it('returns null for a repeated singleton and respects cooldown without consuming the last card', async () => {
    const a = rule('a', 'Uno', 4);
    const b = rule('b', 'Dos');
    const c = rule('c', 'Tres');
    const pack = await new TownPackLoader(reader([a, b, c])).load('es');
    const deck = new TownLineDeck(pack, { next: () => 0.9 });
    expect(deck.pick('solo', [a])?.rule.id).toBe('a');
    expect(deck.pick('solo', [a])).toBeNull();
    for (const id of ['b', 'c']) expect(deck.pick('room', [a, b, c])?.rule.id).toBe(id);
    expect(deck.pick('room', [a, b, c])).toBeNull();
    deck.advanceTick();
    expect(deck.pick('room', [a, b, c])).toBeNull();
    deck.advanceTick();
    expect(deck.pick('room', [a, b, c])?.rule.id).toBe('a');
    expect(deck.pick('room', [a, b, c])?.rule.id).toBe('b');
  });

  it('requires exact text after rendering and rejects unrecorded clips and flagged criteria', async () => {
    const slots = rule('slots', 'Mira {item:article} {item:singular}.', 0, { itemId: 'item_house' });
    const plain = rule('plain', 'Línea  exacta');
    const dating = rule('dating', 'Una frase normal', 0, { dating: true });
    const pet = rule('pet', 'Otra frase normal', 0, { petName: true });
    const pack = await new TownPackLoader(reader([slots, plain, dating, pet], true, {
      [`${prefix}/audio_manifest.json`]: {
        schemaVersion: 1, clips: Object.fromEntries(([
          ['slots', 'Mira la casa.'], ['plain', 'Línea exacta'], ['dating', dating.template], ['pet', pet.template],
        ] as const).map(([id, text]) => [id, { path: `audio/es-PR/${id}.mp3`, text, recordedVoice: 'verified' }])),
      },
    })).load('es');
    expect(recordedTownLine(pack, slots)?.text).toBe('Mira la casa.');
    expect(recordedTownLine(pack, slots, 'other')).toBeNull();
    expect(recordedTownLine(pack, plain)).toBeNull();
    expect(recordedTownLine(pack, dating)).toBeNull();
    expect(recordedTownLine(pack, pet)).toBeNull();
    for (const text of ['mira la casa.', 'Mira la casa. ', 'Mi\u0301ra la casa.', 'Mira la casa!']) {
      expect(recordedTownLine(pack, { ...slots, template: text })).toBeNull();
    }
    const unrecorded = await new TownPackLoader(reader([plain], false)).load('es');
    expect(new TownLineDeck(unrecorded, new Mulberry32(123)).pick('room', [plain])).toBeNull();
    expect(unrecorded.audioReport.skippedIds).toEqual(['plain']);
  });
});

describe('Town text rules and path safety', () => {
  it.each(['¡MI\tAMOR!', 'Dime, NENA.', 'mi vida', '¡Cari\u006E\u0303o!', 'Corazo\u0301n', 'Salir con alguien.', 'Hola, bebé.', 'Mi prometido llegó.'])(
    'filters %j',
    (text) => { expect(isAllowedTownLine(text, 'es-PR')).toBe(false); },
  );

  it.each(['Hola, papá.', 'Hola, mamá.', '¿Mami?', '¡Papi!', 'Mira al bebé.', 'Mi novio llegó.', 'Mi novia está aquí.', 'La nenaé no es una coincidencia.'])(
    'allows %j',
    (text) => { expect(isAllowedTownLine(text, 'es-PR')).toBe(true); },
  );

  it('rejects unsafe pack codes and declared file paths before reading outside the pack', async () => {
    const paths: string[] = [];
    const loader = new TownPackLoader(memoryReader({
      [`${prefix}/manifest.json`]: { ...manifest, files: { places: '../outside.json' } },
    }, paths));
    await expect(loader.load('../es')).rejects.toThrow(/unsafe/u);
    expect(paths).toEqual([]);
    await expect(loader.load('es')).rejects.toThrow(/unsafe/u);
    expect(paths).toEqual([`${prefix}/manifest.json`]);
  });

  it('does not inherit recording evidence when an overlay changes clip text', async () => {
    const base = rule('a', 'Uno');
    const overlay = 'content/town/es-PR';
    const pack = await new TownPackLoader(reader([base], true, {
      [`${overlay}/manifest.json`]: { packCode: 'es-PR', extends: 'es', files: { audioManifest: 'audio_manifest.json' } },
      [`${overlay}/audio_manifest.json`]: { schemaVersion: 1, clips: { a: { text: 'Dos' } } },
    })).load('es-PR');
    expect(pack.inheritanceChain).toEqual(['es', 'es-PR']);
    expect(pack.audioReport.skippedIds).toEqual(['a']);
    expect(recordedTownLine(pack, { ...base, template: 'Dos' })).toBeNull();
  });
});
