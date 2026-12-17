import {
  type Clock,
  type KeyValueStore,
  type Language,
  type LocalDayKey,
  type ProgressStoreCollection,
  type Subscribable,
  SPANISH,
  languageProgressKey,
} from '@coqui/contracts';
import { Changes } from './changes';
import { PalabrasStore } from './palabras-store';
import { drainProgressWrites, readProgress } from './progress-storage';
import {
  type LegacySpanishMigrationResult,
  SharedProgress,
  migrateLegacySpanish,
  storedJsonHasProgress,
} from './shared-progress';
import { StudyCalendar } from './study-calendar';

export interface ProgressStoresOptions {
  readonly languages?: Iterable<Language>;
  readonly utcOffset?: number | null;
}

/** Per-language stores on one KV and clock, sharing day streak, minutes and active language. */
export class ProgressStores implements ProgressStoreCollection {
  /** The startup copy attempt, with any unconfirmed destinations. */
  readonly migration: Promise<LegacySpanishMigrationResult>;
  private readonly stores = new Map<string, PalabrasStore>();
  private readonly knownCodes = new Set([SPANISH.code]);
  private readonly shared: SharedProgress;
  private readonly calendar: StudyCalendar;
  private readonly eventSource = new Changes();
  private readonly unsubscribeShared: () => void;

  constructor(
    private readonly kv: KeyValueStore,
    private readonly clock: Clock,
    { languages = [], utcOffset = null }: ProgressStoresOptions = {},
  ) {
    this.calendar = new StudyCalendar(utcOffset);
    this.shared = SharedProgress.forStorage(kv);
    this.migration = migrateLegacySpanish(kv, this.shared);
    for (const language of languages) {
      languageProgressKey(language.code);
      this.knownCodes.add(language.code);
    }
    this.unsubscribeShared = this.shared.addListener((source) => {
      if (![...this.stores.values()].some((store) => store === source)) this.eventSource.emit();
    });
  }

  forLanguage(language: Language): PalabrasStore {
    languageProgressKey(language.code);
    this.knownCodes.add(language.code);
    const existing = this.stores.get(language.code);
    if (existing !== undefined) return existing;
    const store = new PalabrasStore(
      this.kv,
      this.clock,
      { language, utcOffset: this.calendar.utcOffset },
      {
        shared: this.shared,
        migration: this.migration,
        onSaved: () => {
          this.eventSource.emit();
        },
      },
    );
    this.stores.set(language.code, store);
    return store;
  }

  hasProgress(languageCode: string): boolean {
    const key = languageProgressKey(languageCode);
    return (
      this.stores.get(languageCode)?.hasProgress ??
      storedJsonHasProgress(readProgress(this.kv, key))
    );
  }

  get languagesWithProgress(): readonly string[] {
    return [...new Set([...this.shared.recordedLanguages, ...this.knownCodes])].filter((code) =>
      this.hasProgress(code),
    );
  }

  get currentLanguageCode(): string {
    return this.shared.currentLanguageCode;
  }

  set currentLanguageCode(code: string) {
    this.shared.currentLanguageCode = code;
  }

  get streak(): number {
    return this.shared.streak(this.calendar.dateAt(this.clock.nowMs()));
  }

  get minutes(): number {
    return this.shared.minutes;
  }

  minutesOn(day: LocalDayKey): number {
    return this.shared.minutesOn(day);
  }

  get changes(): Subscribable<void> {
    return this.eventSource;
  }

  async flush(): Promise<void> {
    for (const store of this.stores.values()) store.flush();
    await drainProgressWrites(this.kv);
  }

  dispose(): void {
    this.unsubscribeShared();
    for (const store of this.stores.values()) store.dispose();
    this.stores.clear();
    this.eventSource.close();
  }
}
