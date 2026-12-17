import {
  type CalendarDate,
  type KeyValueStore,
  LEGACY_PALABRAS_KEY,
  SHARED_PROGRESS_KEY,
  SPANISH,
  languageProgressKey,
} from '@coqui/contracts';
import { hasSavedChecks } from './check-records';
import { checkProgressFile, decodeProgressFile } from './progress-file';
import { readProgress, retryProgressWrite, safeWrite } from './progress-storage';
import {
  isList,
  isObject,
  jsAssign,
  jsNumber,
  numberOrZero,
  objectMap,
  parseJson,
  requireList,
  requireObject,
  type StoredObject,
} from './stored-json';
import { civilDayKey, countStreak, shiftCivilDay } from './study-calendar';

const minutesHistoryDays = 35;
const dayPattern = /^\d{4}-\d{2}-\d{2}$/;

function isValidLanguageCode(code: unknown): code is string {
  return typeof code === 'string' && code !== '' && !/[.\s]/.test(code);
}

export function dbHasProgress(db: StoredObject): boolean {
  const words = db['palabras'];
  if (isObject(words) && Object.values(words).some(Boolean)) return true;
  const stories = db['cuentos'];
  return (
    (isObject(stories) && Object.values(stories).some(Boolean)) || hasSavedChecks(db['checks'])
  );
}

export function storedJsonHasProgress(raw: string | null): boolean {
  if (raw === null || raw === '') return false;
  try {
    const parsed = parseJson(raw);
    return isObject(parsed) && dbHasProgress(parsed);
  } catch {
    return false;
  }
}

export function pruneMinutesByDay(minutes: StoredObject, today: CalendarDate): void {
  const cutoff = civilDayKey(shiftCivilDay(today, 1 - minutesHistoryDays));
  for (const key of Object.keys(minutes)) {
    if (dayPattern.test(key) && key < cutoff) Reflect.deleteProperty(minutes, key);
  }
}

interface LanguageChange {
  readonly code: string;
  readonly hasProgress: boolean;
  readonly source: object;
}

function emptyDb(): StoredObject {
  return Object.assign(objectMap(), {
    dias: objectMap(),
    minutos: 0,
    minutosDia: objectMap(),
    idiomas: [],
    idioma: SPANISH.code,
    v: 1,
  });
}

/** Coordinates streak, minutes and language selection across stores on the same KV. */
export class SharedProgress {
  private static readonly byStorage = new WeakMap<KeyValueStore, SharedProgress>();
  private readonly listeners = new Set<(source?: object) => void>();
  private db = emptyDb();
  private lastStoredRaw: string | null = null;

  private constructor(private readonly kv: KeyValueStore) {
    this.loadFromRaw(readProgress(kv, SHARED_PROGRESS_KEY));
  }

  static forStorage(kv: KeyValueStore): SharedProgress {
    const existing = this.byStorage.get(kv);
    if (existing !== undefined) {
      existing.reloadIfExternallyChanged();
      return existing;
    }
    const created = new SharedProgress(kv);
    this.byStorage.set(kv, created);
    return created;
  }

  static checkFile(text: string): string | null {
    return checkProgressFile(() => {
      const decoded = decodeProgressFile(text, ['minutosDia'], ['idiomas']);
      const minutes = decoded['minutosDia'];
      if (isObject(minutes) && !Object.values(minutes).every(Number.isFinite)) {
        throw new SyntaxError('minutosDia entries must be finite numbers.');
      }
      const languages = decoded['idiomas'];
      if (isList(languages) && !languages.every(isValidLanguageCode)) {
        throw new SyntaxError('idiomas must contain valid language codes.');
      }
      if (Object.hasOwn(decoded, 'idioma') && !isValidLanguageCode(decoded['idioma'])) {
        throw new SyntaxError('idioma must be a valid language code.');
      }
    });
  }

  private loadFromRaw(raw: string | null): void {
    this.db = emptyDb();
    this.lastStoredRaw = raw;
    if (raw !== null && raw !== '') {
      try {
        jsAssign(this.db, parseJson(raw));
      } catch {
        // Malformed shared JSON leaves the defaults.
      }
    }
    if (!isObject(this.db['dias'])) this.db['dias'] = objectMap();
    if (!isObject(this.db['minutosDia'])) this.db['minutosDia'] = objectMap();
    if (!isList(this.db['idiomas'])) this.db['idiomas'] = [];
    if (!isValidLanguageCode(this.db['idioma'])) this.db['idioma'] = SPANISH.code;
  }

  private reloadIfExternallyChanged(): void {
    const raw = readProgress(this.kv, SHARED_PROGRESS_KEY);
    if (raw !== this.lastStoredRaw) this.loadFromRaw(raw);
  }

  private get dias(): StoredObject {
    return requireObject(this.db['dias'], 'dias');
  }

  private get minutesByDay(): StoredObject {
    return requireObject(this.db['minutosDia'], 'minutosDia');
  }

  addListener(listener: (source?: object) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  get minutes(): number {
    return numberOrZero(this.db['minutos']);
  }

  streak(today: CalendarDate, includeYesterday = true): number {
    return countStreak(this.dias, today, includeYesterday);
  }

  minutesOn(dayKey: string): number {
    return numberOrZero(this.minutesByDay[dayKey]);
  }

  addMinutes(
    minutes: number,
    today: CalendarDate,
    markStreakDay: boolean,
    language: LanguageChange,
  ): void {
    this.db['minutos'] = this.minutes + minutes;
    const key = civilDayKey(today);
    if (markStreakDay && !this.dias[key]) this.dias[key] = 1;
    this.minutesByDay[key] = this.minutesOn(key) + minutes;
    pruneMinutesByDay(this.minutesByDay, today);
    this.updateRecordedLanguage(language.code, language.hasProgress);
    void this.save(language.source);
  }

  recordStreakDay(dayKey: string): void {
    if (this.dias[dayKey]) return;
    this.dias[dayKey] = 1;
    // Shared-only save, so every listener receives the update.
    void this.save();
  }

  recordDayActivity(dayKey: string, increment: boolean, language: LanguageChange): void {
    this.dias[dayKey] = increment ? numberOrZero(this.dias[dayKey]) + 1 : this.dias[dayKey] || 1;
    this.updateRecordedLanguage(language.code, language.hasProgress);
    void this.save(language.source);
  }

  get recordedLanguages(): readonly string[] {
    return [...new Set(requireList(this.db['idiomas'], 'idiomas').filter(isValidLanguageCode))];
  }

  private updateRecordedLanguage(code: string, hasProgress: boolean): boolean {
    const codes = new Set(this.recordedLanguages);
    if (hasProgress === codes.has(code)) return false;
    if (hasProgress) codes.add(code);
    else codes.delete(code);
    this.db['idiomas'] = [...codes];
    return true;
  }

  setLanguageHasProgress(code: string, hasProgress: boolean, source: object): void {
    if (this.updateRecordedLanguage(code, hasProgress)) void this.save(source);
  }

  get currentLanguageCode(): string {
    const code = this.db['idioma'];
    return isValidLanguageCode(code) ? code : SPANISH.code;
  }

  set currentLanguageCode(code: string) {
    languageProgressKey(code);
    this.db['idioma'] = code;
    void this.save();
  }

  seedFromLegacyIfEmpty(legacyJson: string): Promise<boolean> {
    const unconfirmed = retryProgressWrite(this.kv, SHARED_PROGRESS_KEY);
    if (unconfirmed !== undefined) return unconfirmed;
    if (readProgress(this.kv, SHARED_PROGRESS_KEY)) return Promise.resolve(true);
    try {
      const parsed = parseJson(legacyJson);
      if (isObject(parsed)) {
        const days = parsed['dias'];
        if (isObject(days)) Object.assign(this.dias, days);
        if (parsed['minutos']) this.db['minutos'] = jsNumber(parsed['minutos']);
        if (dbHasProgress(parsed)) this.updateRecordedLanguage(SPANISH.code, true);
      }
    } catch {
      // Malformed legacy JSON leaves shared defaults.
    }
    return this.save();
  }

  private save(source?: object): Promise<boolean> {
    const encoded = JSON.stringify(this.db);
    const write = safeWrite(this.kv, SHARED_PROGRESS_KEY, encoded);
    this.lastStoredRaw = encoded;
    for (const listener of [...this.listeners]) listener(source);
    return write;
  }
}

export type LegacySpanishMigrationResult =
  | { readonly status: 'notNeeded' | 'verified' }
  | { readonly status: 'incomplete'; readonly unconfirmedKeys: readonly string[] };

/** Copy Spanish byte for byte, then seed shared data (including partial-startup recovery). */
export async function migrateLegacySpanish(
  kv: KeyValueStore,
  shared: SharedProgress,
): Promise<LegacySpanishMigrationResult> {
  const legacy = readProgress(kv, LEGACY_PALABRAS_KEY);
  if (!legacy) return { status: 'notNeeded' };
  const esKey = languageProgressKey(SPANISH.code);
  const existingEs = readProgress(kv, esKey);
  const spanish = retryProgressWrite(kv, esKey) ??
    (existingEs ? Promise.resolve(true) : safeWrite(kv, esKey, legacy));
  const [spanishVerified, sharedVerified] = await Promise.all([
    spanish,
    shared.seedFromLegacyIfEmpty(existingEs || legacy),
  ]);
  const unconfirmedKeys = [];
  if (!spanishVerified) unconfirmedKeys.push(esKey);
  if (!sharedVerified) unconfirmedKeys.push(SHARED_PROGRESS_KEY);
  return unconfirmedKeys.length === 0
    ? { status: 'verified' }
    : { status: 'incomplete', unconfirmedKeys };
}
