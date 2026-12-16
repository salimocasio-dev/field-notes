import { expect, test } from 'vitest';
import { BackupFileError, type Language, parseTownSave, townSaveToJson } from '@coqui/contracts';
import { ProgressStores, StudyCalendar } from '../src/index';
import { Books, FakeClock, Keys, backup, fixtureLanguage, snapshot } from './fakes';
import { fixture, num, text } from './fixtures';

function progressSnapshot(
  stores: ProgressStores,
  languages: readonly Language[],
  studyDay: string,
) {
  return {
    activeLanguage: stores.currentLanguageCode,
    languagesWithProgress: stores.languagesWithProgress,
    sharedMinutes: stores.minutes,
    sharedStreak: stores.streak,
    minutesOnStartDay: stores.minutesOn(studyDay),
    stores: Object.fromEntries(
      languages.map((language) => {
        const store = stores.forLanguage(language);
        return [
          language.code,
          {
            words: Array.from(store.words, ({ w }) => w),
            minutes: store.minutes,
            streak: store.streak,
          },
        ];
      }),
    ),
  };
}

test.each(fixture('progress_backup').scenarios)('progress_backup $id', async ({ setup, steps }) => {
  const clock = new FakeClock(num(setup['startMs']));
  const utcOffset = num(setup['utcOffsetMinutes']);
  const studyDay = new StudyCalendar(utcOffset).dayKey(clock.now);
  const languages = (setup['languages'] as readonly string[]).map(fixtureLanguage);
  const load = (keys: Keys) => new ProgressStores(keys, clock, { utcOffset, languages });
  const keys = new Keys();
  const books = new Books();
  const callbacks: string[] = [];
  const files = new Map<string, string>();
  let townKey = '';
  let stores = load(keys);
  let source = backup();
  let destinationKeys = new Keys();
  let destinationBooks = new Books();
  let destination = backup();
  for (const { operation, input, expected } of steps) {
    switch (operation) {
      case 'studyAndRecordStreak': {
        const language = text(input['language']);
        stores.currentLanguageCode = language;
        const store = stores.forLanguage(fixtureLanguage(language));
        store.heard(text(input['word']), { save: true });
        store.addLearningMinutes(num(input['minutes']));
        store.recordStreakDay();
        expect({
          ...progressSnapshot(stores, languages, studyDay),
          persistedKeys: [...keys.keys()].sort(),
        }).toEqual(expected);
        break;
      }
      case 'reloadStores':
        stores.dispose();
        stores = load(keys);
        expect(progressSnapshot(stores, languages, studyDay)).toEqual(expected);
        break;
      case 'saveTownAndBooks':
        townKey = text(input['townKey']);
        await keys.write(townKey, JSON.stringify(input['townSave']));
        await keys.write(text(input['shelfKey']), JSON.stringify(input['shelf']));
        for (const [id, body] of Object.entries(
          input['books'] as Readonly<Record<string, string>>,
        )) {
          await books.writeBook(id, body);
        }
        expect(snapshot(keys, books)).toEqual(expected);
        break;
      case 'makeFile': {
        source = backup({
          keys,
          books,
          clock,
          build: text(input['build']),
          flush: async () => {
            callbacks.push('source.flush');
            await stores.flush();
          },
        });
        const file = await source.makeFile();
        files.set(operation, file);
        expect({ file: JSON.parse(file) as unknown, callbacks }).toEqual(expected);
        expect(file).toBe(JSON.stringify((expected as { file: unknown }).file));
        break;
      }
      case 'inspect': {
        const summary = source.inspect(text(files.get(text(input['fileFrom']))));
        const { made, ...rest } = summary;
        expect({ ...rest, madeUtc: new Date(made).toISOString() }).toEqual(expected);
        break;
      }
      case 'restore': {
        const raw = text(files.get(text(input['fileFrom'])));
        if (input['initialDestination'] !== undefined) {
          const initial = input['initialDestination'] as {
            keys: Record<string, string>;
            books: Record<string, string>;
          };
          destinationKeys = new Keys(initial.keys);
          destinationBooks = new Books(initial.books);
          destination = backup({
            keys: destinationKeys,
            books: destinationBooks,
            clock,
            flush: () => {
              callbacks.push('destination.flush');
              return Promise.resolve();
            },
            onRestored: () => {
              callbacks.push('destination.onRestored');
            },
          });
          destinationBooks.failOnceOn = text(input['failOnceOnBookWrite']);
          let reason: string | undefined;
          try {
            await destination.restore(raw);
          } catch (error) {
            if (!(error instanceof BackupFileError)) throw error;
            reason = error.reason;
          }
          expect({
            reason,
            bookWriteAttempts: destinationBooks.writes,
            destination: snapshot(destinationKeys, destinationBooks),
            callbacks,
          }).toEqual(expected);
        } else {
          await destination.restore(raw);
          const restored = load(destinationKeys);
          const townSave = townSaveToJson(
            parseTownSave(JSON.parse(text(destinationKeys.read(townKey))) as unknown),
          );
          expect({
            reason: null,
            destination: snapshot(destinationKeys, destinationBooks),
            progress: progressSnapshot(restored, languages, studyDay),
            townSave,
            callbacks,
          }).toEqual(expected);
          restored.dispose();
        }
        break;
      }
      default:
        throw new Error(`Unknown backup operation: ${operation}`);
    }
  }
  stores.dispose();
});
