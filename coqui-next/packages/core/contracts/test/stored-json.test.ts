// Ports of coqui_contracts_test.dart: the stored JSON made by palabras.js and the data files.
import { describe, expect, test } from 'vitest';
import {
  bookToJson,
  callBriefToJson,
  decisionToJson,
  isUntouchedSkill,
  levelItemToJson,
  makeSkillRecord,
  parseBook,
  parseCallBrief,
  parseDecision,
  parseLevelItem,
  parsePictureSpec,
  parsePlace,
  parseReviewPair,
  parseSkillRecord,
  parseStoryMeta,
  parseStoryRecord,
  parseWordRecord,
  pictureSpecToJson,
  placeToJson,
  reviewPairToJson,
  skillOf,
  skillRecordToJson,
  storyMetaToJson,
  storyRecordToJson,
  wordRecordToJson,
} from '../src/index';
import { decode, type Json, oldCode } from './fixtures/old-code';

describe('a store made by palabras.js', () => {
  const store = decode(oldCode.sampleStoreJson);
  const words = store['palabras'] as Record<string, Json>;
  const stories = store['cuentos'] as Record<string, Json>;

  test('every word record round-trips', () => {
    expect(Object.keys(words).length).toBeGreaterThan(5);
    for (const [key, value] of Object.entries(words)) {
      const record = parseWordRecord(value);
      expect(record.w).toBe(key);
      expect(wordRecordToJson(record)).toEqual(value);
    }
  });

  test('the record fields read as written', () => {
    const window = parseWordRecord(words['ventana']);
    expect(window.ear.marca).toBe(1);
    expect(window.ear.aparcada).toBeGreaterThan(0);
    expect(window.ear.aciertos).toEqual([]);
    const opens = parseWordRecord(words['abre']);
    expect(opens.ear.presunta).toBe(1);
    expect(skillOf(opens, 'ear').etapa).toBe(3);
    expect(skillOf(parseWordRecord(words['hola']), 'mouth').n).toBe(1);
  });

  test('every story record round-trips', () => {
    for (const value of Object.values(stories)) {
      expect(storyRecordToJson(parseStoryRecord(value))).toEqual(value);
    }
    expect(parseStoryRecord(stories['el-bizcocho']).presunto).toBe(1);
    expect(parseStoryRecord(stories['la-lluvia']).perdido).toBe(1);
  });

  test('every word record is written exactly as JSON.stringify wrote it', () => {
    const texts = Object.entries(oldCode.wordRecordTexts);
    expect(texts.length).toBeGreaterThan(0);
    for (const [key, text] of texts) {
      expect(JSON.stringify(wordRecordToJson(parseWordRecord(decode(text)))), key).toBe(text);
    }
  });

  test('a fractional due is kept unrounded', () => {
    const sun = (decode(oldCode.fractionalStoreJson)['palabras'] as Record<string, Json>)['sol'];
    expect(parseWordRecord(sun).ear.due).toBe(1794283613888.889);
    expect(JSON.stringify(wordRecordToJson(parseWordRecord(sun)))).toBe(
      oldCode.wordRecordTexts['fractional:sol'],
    );
  });

  test('a whole due is written without a fraction', () => {
    expect(JSON.stringify(skillRecordToJson(parseSkillRecord({ due: 5.0 }))['due'])).toBe('5');
    expect(parseSkillRecord({ due: 1700000000000.5 }).due).toBe(1700000000000.5);
  });

  test('a fresh skill is skill()', () => {
    expect(isUntouchedSkill(makeSkillRecord())).toBe(true);
    expect(skillRecordToJson(makeSkillRecord())).toEqual({
      etapa: 0,
      paso: 1,
      seguidas: 0,
      fallos: 0,
      gap: 0,
      due: 0,
      aciertos: [],
      ultima: 0,
      aparcada: 0,
      marca: 0,
      n: 0,
      bien: 0,
    });
  });

  test('an untouched read record is left out and a touched one kept', () => {
    const word = parseWordRecord({ w: 'sol', primera: 1 });
    expect(word.read).toBeNull();
    expect(skillOf(word, 'read')).toEqual(makeSkillRecord());
    expect(wordRecordToJson({ ...word, read: makeSkillRecord() })).not.toHaveProperty('read');
    expect(wordRecordToJson({ ...word, read: makeSkillRecord({ n: 1 }) })).toHaveProperty('read');
  });

  test('a record without a word is rejected', () => {
    expect(() => parseWordRecord({ primera: 1 })).toThrow(TypeError);
    expect(() => parseSkillRecord({ etapa: '1' })).toThrow(TypeError);
    expect(() => parseSkillRecord({ aciertos: 'x' })).toThrow(TypeError);
  });

  test("a decision keeps juego.js's keys", () => {
    const full = { word: 'casa', asked: 'casa', got: 'puerta', ok: false, ms: 1200 };
    expect(decisionToJson(parseDecision(full))).toEqual(full);
    const choice = { word: null, asked: 'libre', got: 'si', ok: true };
    expect(decisionToJson(parseDecision(choice))).toEqual(choice);
  });
});

describe('the data files', () => {
  const course = decode(oldCode.cursoJson);

  test('every place round-trips', () => {
    const places = course['lugares'] as Json[];
    expect(places).toHaveLength(10);
    for (const place of places) expect(placeToJson(parsePlace(place))).toEqual(place);
    const house = parsePlace(places[0]);
    expect(house.name).toBe('La casa');
    expect(house.stories.slice(0, 3)).toEqual([
      'la-lluvia',
      'el-bizcocho',
      'donde-esta-el-pajaro',
    ]);
    expect(house.fork).toBeNull();
  });

  test('every story entry round-trips', () => {
    for (const [id, value] of Object.entries(course['cuentos'] as Json)) {
      const meta = parseStoryMeta(id, value);
      expect(meta.id).toBe(id);
      expect(storyMetaToJson(meta)).toEqual(value);
    }
  });

  test('every review pair round-trips and esc is kept', () => {
    const file = decode(oldCode.cualFrenteJson);
    for (const item of file['items'] as Json[]) {
      const pair = parseReviewPair(item, file['scene'] as string);
      expect(pair.scene).toBe('frente');
      expect(reviewPairToJson(pair)).toEqual(item);
    }
    const picture = { esc: 'sala', set: { gente: 1 }, cam: [1, 2, 3, 4] };
    expect(parsePictureSpec(picture).scene).toBe('sala');
    expect(pictureSpecToJson(parsePictureSpec(picture))).toEqual(picture);
    expect(() => parsePictureSpec({})).toThrow(TypeError);
  });

  test('every level item round-trips', () => {
    const items = JSON.parse(oldCode.nvJson) as Json[];
    expect(items.length).toBeGreaterThan(0);
    for (const item of items) expect(levelItemToJson(parseLevelItem(item))).toEqual(item);
    expect(parseLevelItem(items[0]).pictures[0]).toEqual(['abuela', 'si', 166]);
  });

  test('every call round-trips', () => {
    const calls = decode(oldCode.llamadasJson);
    for (const [place, value] of Object.entries(calls)) {
      const brief = parseCallBrief(place, value);
      expect(brief.placeId).toBe(place);
      expect(callBriefToJson(brief)).toEqual(value);
    }
    expect(parseCallBrief('casa', calls['casa']).minutes).toBe(5);
  });

  test('the book la-lluvia round-trips', () => {
    const json = decode(oldCode.bookLaLluviaJson);
    const book = parseBook(json);
    expect(book.readable).toBe(false);
    expect(book.pages[0]?.image).toBe('img/la-lluvia-1.png');
    expect(bookToJson(book)).toEqual(json);
  });
});
