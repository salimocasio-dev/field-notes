import { expect, test, vi } from 'vitest';
import {
  PalabrasStore,
  StudyCalendar,
  recordStreakDayIfMet,
  type TownStreakState,
} from '../src/index';
import { FakeClock, Keys } from './fakes';
import { fixture, num, text } from './fixtures';

test.each(fixture('town_engine_state').scenarios)(
  'town_engine_state streak projection $id',
  ({ setup, steps }) => {
    const clock = new FakeClock(num(setup['startMs']));
    const utc = new StudyCalendar(0);
    const store = new PalabrasStore(new Keys(), clock, {
      utcOffset: num(setup['utcOffsetMinutes']),
    });
    const record = vi.spyOn(store, 'recordStreakDay');
    const initiallyDue = new Set<string>();
    let needsClearedToday = 0;
    let newWordsMetToday = 0;
    let lastRealDayUtc = utc.dayKey(clock.now);
    let streakRecordedDayUtc: string | null = null;
    // The fixture's two listening needs are independent inputs to the streak rule.
    for (const { operation, input, expected } of steps) {
      switch (operation) {
        case 'addLearningMinutesAndSync':
          store.addLearningMinutes(num(input['minutes']));
          break;
        case 'makeListeningDue': {
          const word = text(input['word']);
          store.heard(word);
          const result = store.answer(word, 'ear', { ok: false, intro: true });
          initiallyDue.add(word);
          expect({ dueMs: result.due }).toEqual(expected);
          continue;
        }
        case 'syncClock': {
          clock.now = num(input['atMs']);
          const day = utc.dayKey(clock.now);
          if (day !== lastRealDayUtc) {
            initiallyDue.clear();
            needsClearedToday = 0;
            newWordsMetToday = 0;
            lastRealDayUtc = day;
          }
          break;
        }
        case 'travelTo':
          // Travel does not change the streak inputs in this fixture.
          expect(record).not.toHaveBeenCalled();
          continue;
        case 'completeListeningChallenge': {
          const word = text(input['targetWordId']);
          expect(store.due('ear')).toContain(word);
          if (input['pick'] === word && initiallyDue.delete(word)) {
            store.answer(word, 'ear', { ok: true });
            needsClearedToday++;
          }
          break;
        }
        case 'recordWordMet': {
          const word = text(input['wordId']);
          if (!store.isMet(word)) {
            store.markMet(word);
            newWordsMetToday++;
          }
          break;
        }
        default:
          throw new Error(`Unknown Town operation: ${operation}`);
      }
      const pending = store.due('ear').filter((word) => initiallyDue.has(word));
      const projection: TownStreakState = {
        lastRealDayUtc,
        streakRecordedDayUtc,
        hasAnyNeed: pending.length > 0,
        needsClearedToday,
        newWordsMetToday,
        savedWordCompletedToday: false,
      };
      recordStreakDayIfMet(projection, store);
      streakRecordedDayUtc = projection.streakRecordedDayUtc;
      expect(expected).toMatchObject({
        lastRealDayUtc,
        needsClearedToday,
        hasAnyNeed: projection.hasAnyNeed,
        dailyNeedsMet: streakRecordedDayUtc === lastRealDayUtc,
        streak: store.streak,
        streakCalls: record.mock.calls.length,
        minutes: store.minutes,
      });
    }
    store.dispose();
  },
);
