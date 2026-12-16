import { expect, test } from 'vitest';
import { Mulberry32, skillRecordToJson, wordProgressKey } from '@coqui/contracts';
import { PalabrasStore, StudyCalendar } from '../src/index';
import { FakeClock, Keys, FIXTURE_START } from './fakes';
import { fixture, num, skill, text } from './fixtures';

test.each(fixture('palabras_scheduler').scenarios)('palabras_scheduler $id', ({ setup, steps }) => {
  const clock = new FakeClock(num(setup['startMs']));
  const keys = new Keys({
    [PalabrasStore.storageKey]: JSON.stringify({ palabras: setup['initialWords'] }),
  });
  const utcOffset = num(setup['utcOffsetMinutes']);
  let store = new PalabrasStore(keys, clock, {
    utcOffset,
    palabrasJsScheduler: setup['legacyScheduler'] === true,
  });
  for (const { operation, input, expected } of steps) {
    if (operation === 'answer') {
      clock.now = num(input['atMs']);
      const elapsed = input['responseMs'];
      const result = store.answer(text(input['word']), skill(input['skill']), {
        ok: input['ok'] === true,
        ms: elapsed === null ? null : num(elapsed),
      });
      expect(skillRecordToJson(result)).toEqual(expected);
    } else if (operation === 'reload') {
      store.dispose();
      store = new PalabrasStore(keys, clock, {
        utcOffset,
        palabrasJsScheduler: input['legacyScheduler'] === true,
      });
      const result = store.word('pan');
      if (result === null) throw new Error('The scheduled word did not survive reload.');
      expect(skillRecordToJson(result.ear)).toEqual(expected);
    } else throw new Error(`Unknown scheduler operation: ${operation}`);
  }
  store.dispose();
});

test.each(fixture('placement_spread').scenarios)('placement_spread $id', ({ setup, steps }) => {
  const clock = new FakeClock(num(setup['startMs']));
  const keys = new Keys({
    [PalabrasStore.storageKey]: JSON.stringify({ palabras: setup['initialWords'] }),
  });
  const utcOffset = num(setup['utcOffsetMinutes']);
  const store = new PalabrasStore(keys, clock, { utcOffset });
  const source = new Mulberry32(num(setup['seed']));
  let draws = 0;
  const rng = {
    next: () => {
      draws++;
      return source.next();
    },
  };
  for (const { operation, input, expected } of steps) {
    if (operation === 'presumeSkillSpread') {
      const words = input['words'] as readonly string[];
      const placed = store.presumeSkillSpread(skill(input['skill']), words, {
        rng,
        minDays: num(input['minDays']),
        maxDays: num(input['maxDays']),
      });
      expect({ placed, draws, words: store.raw['palabras'] }).toEqual(expected);
    } else if (operation === 'reload') {
      const reloaded = new PalabrasStore(keys, clock, { utcOffset });
      expect({ matchesPlacement: reloaded.export() === store.export() }).toEqual(expected);
      reloaded.dispose();
    } else throw new Error(`Unknown placement operation: ${operation}`);
  }
  store.dispose();
});

test.each(fixture('study_calendar').scenarios)('study_calendar $id', ({ setup, steps }) => {
  const fixed = setup['fixedOffsetMinutes'];
  const offset = fixed === null ? null : num(fixed);
  const calendar = new StudyCalendar(offset);
  for (const { operation, input, expected } of steps) {
    expect(operation).toBe('nextMorning');
    const start = num(input['atMs']);
    const due = calendar.nextMorning(start);
    const civilHour =
      offset === null ? new Date(due).getHours() : new Date(due + offset * 60_000).getUTCHours();
    expect({
      dueMs: due,
      civilHour,
      startDayKey: calendar.dayKey(start),
      nextDayKey: calendar.dayKey(due),
      startOffsetMinutes: offset ?? -new Date(start).getTimezoneOffset(),
      dueOffsetMinutes: offset ?? -new Date(due).getTimezoneOffset(),
      elapsedHours: (due - start) / 3_600_000,
    }).toEqual(expected);
  }
});

test.each(fixture('word_keys').scenarios)('word_keys $id', ({ setup, steps }) => {
  const keys = new Keys({
    [PalabrasStore.storageKey]: JSON.stringify({ palabras: setup['initialWords'] ?? {} }),
  });
  const clock = new FakeClock(num(setup['startMs'] ?? FIXTURE_START));
  let store = new PalabrasStore(keys, clock);
  for (const { operation, input, expected } of steps) {
    if (operation === 'wordProgressKey') {
      expect(wordProgressKey(text(input['word']))).toEqual(expected);
    } else if (operation === 'mergeWordKey') {
      const changed = store.mergeWordKey(text(input['from']), text(input['into']));
      expect({ changed, words: store.raw['palabras'] }).toEqual(expected);
    } else if (operation === 'reload') {
      store.dispose();
      store = new PalabrasStore(keys, clock);
      expect({ words: store.raw['palabras'] }).toEqual(expected);
    } else throw new Error(`Unknown word-key operation: ${operation}`);
  }
  store.dispose();
});
