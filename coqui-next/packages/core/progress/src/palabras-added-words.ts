import {
  type AddedWord,
  type AddedWordEdit,
  type Clock,
  addedWordKey,
  addedWordToJson,
  copyAddedWord,
  deduplicateAddedWords,
  makeAddedWord,
  parseAddedWord,
} from '@coqui/contracts';
import { PalabrasWordRecords } from './palabras-word-records';
import {
  dartTrim,
  isList,
  isObject,
  numberAt,
  requireList,
  requireString,
  type StoredObject,
} from './stored-json';

/** Maintains added words, their initial review records, and legacy extras. */
export class PalabrasAddedWords {
  constructor(
    private readonly db: StoredObject,
    private readonly records: PalabrasWordRecords,
    private readonly clock: Clock,
  ) {}

  // app.html palabras: ex=db().extra||[]
  get added(): readonly string[] {
    const value = this.db['extra'];
    return value
      ? requireList(value, 'extra').map((entry) => requireString(entry, 'extra entry'))
      : [];
  }

  // app.html: extra. Trim as JavaScript trims, keeping duplicates.
  add(wordOrGoal: string): boolean {
    const value = wordOrGoal.trim();
    if (value === '') return false;
    this.db['extra'] ||= [];
    requireList(this.db['extra'], 'extra').push(value);
    return true;
  }

  readAddedWords(): readonly AddedWord[] {
    const raw = this.db['addedWords'];
    if (!isList(raw)) return [];
    const parsed: AddedWord[] = [];
    for (const item of raw) {
      if (!isObject(item)) continue;
      try {
        parsed.push(parseAddedWord(item));
      } catch {
        // Skip malformed saved entries.
      }
    }
    return deduplicateAddedWords(parsed);
  }

  addedWord(word: string): AddedWord | null {
    const key = addedWordKey(word);
    return key === ''
      ? null
      : (this.readAddedWords().find((entry) => addedWordKey(entry.word) === key) ?? null);
  }

  addAddedWord(entry: AddedWord): { entry: AddedWord; changed: boolean } {
    const current = this.readAddedWords();
    const key = addedWordKey(entry.word);
    const existing = current.find((item) => addedWordKey(item.word) === key);
    if (existing !== undefined) return { entry: existing, changed: false };
    this.db['addedWords'] = [...current, entry].map(addedWordToJson);
    this.records.foldWordAliases(new Set([key]));
    this.scheduleAddedWordRecord(entry.word, this.clock.nowMs());
    return { entry, changed: true };
  }

  editAddedWord(word: string, edit: AddedWordEdit): { entry: AddedWord | null; changed: boolean } {
    const key = addedWordKey(word);
    if (key === '') return { entry: null, changed: false };
    const entries = [...this.readAddedWords()];
    const index = entries.findIndex((entry) => addedWordKey(entry.word) === key);
    const existing = entries[index];
    if (existing === undefined) return { entry: null, changed: false };
    const updated = copyAddedWord(existing, edit);
    if (updated.meaning === existing.meaning && updated.sentence === existing.sentence) {
      return { entry: existing, changed: false };
    }
    entries[index] = updated;
    this.db['addedWords'] = entries.map(addedWordToJson);
    return { entry: updated, changed: true };
  }

  removeAddedWord(word: string): boolean {
    const key = addedWordKey(word);
    if (key === '') return false;
    const entries = [...this.readAddedWords()];
    const index = entries.findIndex((entry) => addedWordKey(entry.word) === key);
    if (index < 0) return false;
    entries.splice(index, 1);
    if (entries.length === 0) delete this.db['addedWords'];
    else this.db['addedWords'] = entries.map(addedWordToJson);
    for (const [storageKey, record] of Object.entries(this.records.raw)) {
      if (addedWordKey(storageKey) !== key || !isObject(record)) continue;
      if (PalabrasWordRecords.isAddedOnlyRecord(record))
        Reflect.deleteProperty(this.records.raw, storageKey);
      else if (record['earAgregada']) {
        delete record['earAgregada'];
        record['ear'] = PalabrasWordRecords.newSkill();
      }
    }
    return true;
  }

  migrateLegacyExtra(
    courseWords: Iterable<string>,
    foldOnLoad = false,
  ): { changed: boolean; migrated: readonly AddedWord[] } {
    const now = this.clock.nowMs();
    const result = this.collectLegacyExtra(courseWords, now);
    const toFold = foldOnLoad ? this.readAddedWords() : result.migrated;
    const folded =
      (foldOnLoad || toFold.length > 0) &&
      this.records.foldWordAliases(
        new Set(toFold.map((entry) => addedWordKey(entry.word))),
        foldOnLoad,
      );
    for (const entry of result.migrated) this.scheduleAddedWordRecord(entry.word, now);
    return { changed: folded || result.changed, migrated: result.migrated };
  }

  private hasEarProgress(record: StoredObject): boolean {
    const ear = record['ear'];
    return (
      isObject(ear) &&
      (numberAt(ear, 'etapa') > 0 ||
        Boolean(ear['due']) ||
        numberAt(ear, 'n') > 0 ||
        Boolean(ear['presunta']))
    );
  }

  private scheduleAddedWordRecord(word: string, now: number): void {
    const key = addedWordKey(word);
    const records = this.db['palabras'];
    if (key === '' || !isObject(records)) return;
    if (!Object.hasOwn(records, key)) {
      const record = this.records.ensureWord(key);
      record['agregada'] = 1;
      Object.assign(this.records.skillOf(record, 'ear'), { etapa: 1, gap: 1, due: now });
      return;
    }
    const existing = records[key];
    if (
      isObject(existing) &&
      typeof existing['w'] === 'string' &&
      dartTrim(existing['w']) !== '' &&
      !this.hasEarProgress(existing) &&
      numberAt(existing, 'oida') === 0
    ) {
      existing['earAgregada'] = 1;
      Object.assign(this.records.ensureSkill(existing, 'ear'), { etapa: 1, gap: 1, due: now });
    }
  }

  private collectLegacyExtra(
    courseWords: Iterable<string>,
    now: number,
  ): { changed: boolean; migrated: readonly AddedWord[] } {
    const raw = this.db['extra'];
    if (!isList(raw) || raw.length === 0) return { changed: false, migrated: [] };
    const courseByKey = new Map<string, string>();
    for (const word of courseWords) {
      const canonical = dartTrim(word).replace(/\s+/g, ' ');
      const key = addedWordKey(canonical);
      if (canonical !== '' && !courseByKey.has(key)) courseByKey.set(key, canonical);
    }
    if (courseByKey.size === 0) return { changed: false, migrated: [] };

    const entries = [...this.readAddedWords()];
    const existingKeys = new Set(entries.map((entry) => addedWordKey(entry.word)));
    const remaining: unknown[] = [];
    const migrated: AddedWord[] = [];
    const addedAt = Math.max(0, now);
    for (const item of raw) {
      const key = typeof item === 'string' ? addedWordKey(item) : '';
      const canonical = key === '' ? undefined : courseByKey.get(key);
      if (canonical === undefined) remaining.push(item);
      else if (!existingKeys.has(key)) {
        const added = makeAddedWord({ word: canonical, source: 'migrated', addedAt });
        entries.push(added);
        existingKeys.add(key);
        migrated.push(added);
      }
    }
    if (remaining.length === raw.length) return { changed: false, migrated: [] };
    if (remaining.length === 0) delete this.db['extra'];
    else this.db['extra'] = remaining;
    if (entries.length > 0) this.db['addedWords'] = entries.map(addedWordToJson);
    return { changed: true, migrated };
  }
}
