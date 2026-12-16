import {
  type Clock,
  type Skill,
  type WordRecord,
  foldWordAliasRecords,
  makeSkillRecord,
  mergeWordKeyRecords,
  parseWordRecord,
  skillRecordToJson,
  wordProgressKey,
} from '@coqui/contracts';
import { isObject, numberAt, own, requireObject, type StoredObject } from './stored-json';

function newSkill(): StoredObject {
  return skillRecordToJson(makeSkillRecord());
}

/** Access to db.palabras and the legacy word and skill record shapes. */
export class PalabrasWordRecords {
  constructor(
    private readonly db: StoredObject,
    private readonly clock: Clock,
    private readonly legacyScheduler: boolean,
  ) {}

  get raw(): StoredObject {
    return requireObject(this.db['palabras'], 'palabras');
  }

  get inJsOrder(): readonly unknown[] {
    return Object.values(this.raw);
  }

  skillOf(record: unknown, skill: Skill): StoredObject {
    return requireObject(own(record, skill), skill);
  }

  ensureSkill(record: StoredObject, skill: Skill): StoredObject {
    const previous = own(record, skill);
    if (isObject(previous)) return previous;
    return (record[skill] = newSkill());
  }

  private scheduleKey(word: string): string {
    if (this.legacyScheduler) return word;
    const canonical = wordProgressKey(word);
    return canonical !== '' && isObject(own(this.raw, canonical)) ? canonical : word;
  }

  scheduledWord(word: string): unknown {
    return own(this.raw, this.scheduleKey(word));
  }

  // palabras.js: rec. It does not save.
  ensureWord(word: string, at?: number): StoredObject {
    const w = this.scheduleKey(word);
    const previous = own(this.raw, w);
    if (previous) return requireObject(previous, w);
    return (this.raw[w] = {
      w,
      primera: at ?? this.clock.nowMs(),
      oida: 0,
      ear: newSkill(),
      mouth: newSkill(),
    });
  }

  get words(): Iterable<WordRecord> {
    return this.inJsOrder.map(parseWordRecord);
  }

  word(w: string): WordRecord | null {
    const record = own(this.raw, w);
    return record ? parseWordRecord(record) : null;
  }

  mergeWordKey(from: string, into: string): boolean {
    const current = this.raw;
    const result = mergeWordKeyRecords(current, from, into);
    if (!result.changed) return false;
    current[into] = own(result.words, into);
    Reflect.deleteProperty(current, from);
    return true;
  }

  /** Folds added spellings and, on load, duplicate keys that differ only by case. */
  foldWordAliases(addedKeys: ReadonlySet<string>, includeCaseDuplicates = false): boolean {
    const current = this.db['palabras'];
    if (!isObject(current)) return false;
    const result = foldWordAliasRecords(current, addedKeys, { includeCaseDuplicates });
    if (!result.changed) return false;
    for (const key of Object.keys(current)) {
      if (!Object.hasOwn(result.words, key)) Reflect.deleteProperty(current, key);
    }
    Object.assign(current, result.words);
    return true;
  }

  static newSkill = newSkill;

  static isAddedOnlyRecord(record: StoredObject): boolean {
    return (
      Boolean(record['agregada']) &&
      numberAt(record, 'oida') === 0 &&
      !record['met'] &&
      !own(own(record, 'ear'), 'presunta')
    );
  }
}
