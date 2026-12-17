import {
  type AddedWord,
  type AddedWordEdit,
  type AddedWordsProgressStore,
  type AnswerDetails,
  type CallProgressStore,
  type Clock,
  type FlushableProgressStore,
  type JsonValue,
  type KeyValueStore,
  type Language,
  type LanguageProgressStore,
  type LevelProgressStore,
  type LocalDayKey,
  type PlacementOptions,
  type ProgressStore,
  type Skill,
  type SkillPlacementProgressStore,
  type Subscribable,
  type SkillRecord,
  type SpreadOptions,
  type StoryRecord,
  type StoryResult,
  type StreakDayProgressStore,
  type TownProgressStore,
  type WordKeyMergeStore,
  type WordRecord,
  LEGACY_PALABRAS_KEY,
  SHARED_PROGRESS_KEY,
  SPANISH,
  languageProgressKey,
  parseSkillRecord,
  parseStoryRecord,
  parseWordRecord,
} from '@coqui/contracts';
import { Changes } from './changes';
import {
  type CheckLevel,
  type CheckSkill,
  type SkillCheckInProgress,
  type SkillCheckResult,
  type StageExamResult,
  examPassed,
} from './check-records';
import { PalabrasAddedWords } from './palabras-added-words';
import { PalabrasChecks } from './palabras-checks';
import { PalabrasScheduler } from './palabras-scheduler';
import { PalabrasWordRecords } from './palabras-word-records';
import { checkProgressFile, decodeLanguageProgressFile } from './progress-file';
import { readProgress, safeWrite } from './progress-storage';
import {
  type LegacySpanishMigrationResult,
  SharedProgress,
  dbHasProgress,
  migrateLegacySpanish,
  pruneMinutesByDay,
} from './shared-progress';
import {
  dartTrim,
  ensureObject,
  increment,
  isObject,
  jsAssign,
  numberOrZero,
  objectMap,
  own,
  parseJson,
  requireObject,
  type StoredObject,
} from './stored-json';
import { civilDayKey, civilTime, countStreak, StudyCalendar } from './study-calendar';

export interface PalabrasStoreOptions {
  /** Omit for legacy single-store mode. */
  readonly language?: Language;
  /** Migrate exact course-word matches from db.extra on load and import. */
  readonly courseWords?: Iterable<string>;
  /** Explicit fixed UTC offset in minutes. Omit to use the device calendar. */
  readonly utcOffset?: number | null;
  /** Replay-only rules from palabras.js. */
  readonly palabrasJsIntroMiss?: boolean;
  readonly palabrasJsLevel?: boolean;
  readonly palabrasJsScheduler?: boolean;
}

interface SharedConnection {
  readonly shared: SharedProgress;
  readonly migration: Promise<LegacySpanishMigrationResult>;
  readonly onSaved: () => void;
}

const utcCalendar = new StudyCalendar(0);
const localCalendar = new StudyCalendar();

/** The learner's progress, held in the stored palabras.js JSON shape. */
export class PalabrasStore
  implements
    ProgressStore,
    StreakDayProgressStore,
    CallProgressStore,
    LanguageProgressStore,
    FlushableProgressStore,
    TownProgressStore,
    SkillPlacementProgressStore,
    LevelProgressStore,
    AddedWordsProgressStore,
    WordKeyMergeStore
{
  static readonly storageKey = LEGACY_PALABRAS_KEY;
  static readonly sharedStorageKey = SHARED_PROGRESS_KEY;
  static readonly maxStage = PalabrasScheduler.maxStage;
  static readonly cefrLevels = PalabrasChecks.cefrLevels;
  static readonly defaultCefrLevel = PalabrasChecks.defaultCefrLevel;
  static readonly storageKeyFor = languageProgressKey;

  readonly language: Language;
  /** This store's legacy copy attempt, with any unconfirmed destinations. */
  readonly migration: Promise<LegacySpanishMigrationResult>;
  readonly stageMax = PalabrasStore.maxStage;
  readonly streakFreezes = null;
  private readonly key: string;
  private readonly shared: SharedProgress | null;
  private readonly unsubscribeShared: (() => void) | undefined;
  private readonly calendar: StudyCalendar;
  private readonly courseWords: readonly string[];
  private readonly eventSource = new Changes();
  private legacyMinutesByDay = objectMap();
  private db: StoredObject;
  private readonly replayScheduler: boolean;
  private readonly replayLevel: boolean;
  private readonly replayIntroMiss: boolean;

  constructor(
    private readonly kv: KeyValueStore,
    private readonly clock: Clock,
    options: PalabrasStoreOptions = {},
    private readonly connection?: SharedConnection,
  ) {
    this.language = options.language ?? SPANISH;
    this.key =
      options.language === undefined
        ? PalabrasStore.storageKey
        : PalabrasStore.storageKeyFor(this.language.code);
    this.shared =
      options.language === undefined ? null : (connection?.shared ?? SharedProgress.forStorage(kv));
    this.calendar = new StudyCalendar(options.utcOffset);
    this.courseWords = [...(options.courseWords ?? [])];
    this.replayScheduler = options.palabrasJsScheduler ?? false;
    this.replayLevel = options.palabrasJsLevel ?? false;
    this.replayIntroMiss = options.palabrasJsIntroMiss ?? false;
    this.migration = connection?.migration ??
      (this.shared === null
        ? Promise.resolve({ status: 'notNeeded' })
        : migrateLegacySpanish(kv, this.shared));

    this.db = this.emptyDb();
    const raw = readProgress(kv, this.key);
    if (raw) {
      try {
        jsAssign(this.db, parseJson(raw));
      } catch {
        // palabras.js: unreadable JSON leaves the defaults.
      }
    }
    const changed = this.fixLoaded();
    this.unsubscribeShared = this.shared?.addListener((source) => {
      if (source !== this) this.eventSource.emit();
    });
    if (changed) this.save();
  }

  get changes(): Subscribable<void> {
    return this.eventSource;
  }

  private get activityCalendar(): StudyCalendar {
    return this.replayScheduler ? utcCalendar : this.calendar;
  }

  private get wordRecords(): PalabrasWordRecords {
    return new PalabrasWordRecords(this.db, this.clock, this.replayScheduler);
  }

  private get scheduler(): PalabrasScheduler {
    return new PalabrasScheduler(
      this.wordRecords,
      this.clock,
      this.calendar,
      this.replayIntroMiss,
      this.replayScheduler,
    );
  }

  private get addedWordsState(): PalabrasAddedWords {
    return new PalabrasAddedWords(this.db, this.wordRecords, this.clock);
  }

  private get checks(): PalabrasChecks {
    return new PalabrasChecks(this.db, this.clock);
  }

  private defaultAjustes(): StoredObject {
    return Object.assign(objectMap(), { min: 30, todo: 0, bienvenida: 0, habla: 1 });
  }

  private emptyDb(): StoredObject {
    return Object.assign(objectMap(), {
      palabras: objectMap(),
      dias: objectMap(),
      cuentos: objectMap(),
      ajustes: this.defaultAjustes(),
      minutos: 0,
      v: 1,
      ...(this.replayLevel ? {} : { nivel: { cefr: PalabrasStore.defaultCefrLevel } }),
    });
  }

  // palabras.js line 19.
  private fixLoaded(): boolean {
    this.db['cuentos'] ||= objectMap();
    const ajustes = this.defaultAjustes();
    jsAssign(ajustes, this.db['ajustes']);
    this.db['ajustes'] = ajustes;
    if (!this.replayLevel) this.checks.ensureNivelCefr();
    if (!this.replayScheduler) PalabrasScheduler.clearLegacyParks(this.db['palabras']);
    return this.addedWordsState.migrateLegacyExtra(this.courseWords, !this.replayScheduler).changed;
  }

  // palabras.js: save.
  private save(syncSharedProgress = true): void {
    void safeWrite(this.kv, this.key, this.export());
    if (syncSharedProgress)
      this.shared?.setLanguageHasProgress(this.language.code, this.hasProgress, this);
    this.eventSource.emit();
    this.connection?.onSaved();
  }

  private get days(): StoredObject {
    return requireObject(this.db['dias'], 'dias');
  }

  private get stories(): StoredObject {
    return requireObject(this.db['cuentos'], 'cuentos');
  }

  private get languageChange() {
    return { code: this.language.code, hasProgress: this.hasProgress, source: this };
  }

  private storyEntry(id: string, t: number): StoredObject {
    const current = own(this.stories, id);
    if (current) return requireObject(current, id);
    return (this.stories[id] = { n: 0, primera: t });
  }

  flush(): void {
    this.save();
  }

  // palabras.js: oida.
  heard(w: string, { save = false }: { readonly save?: boolean } = {}): WordRecord {
    const record = parseWordRecord(this.scheduler.hear(w));
    if (save) this.save();
    return record;
  }

  answer(w: string, skill: Skill, details: AnswerDetails): SkillRecord {
    return parseSkillRecord(this.grade(w, skill, details));
  }

  private grade(w: string, skill: Skill, details: AnswerDetails): StoredObject {
    const { record, changed } = this.scheduler.grade(w, skill, details);
    if (changed) this.save();
    return record;
  }

  // palabras.js: cuento. Each named decision is an answer on the ear record.
  storyFinished(result: StoryResult): void {
    const t = this.clock.nowMs();
    const returned = new Set<string>();
    for (const { word } of result.log) {
      if (word !== null && word !== '' && this.scheduler.isStoryReturn(word, t)) returned.add(word);
    }
    for (const w of [...result.focusWords, ...result.backAgain]) this.scheduler.hear(w);
    for (const { word, ok, ms } of result.log) {
      if (word !== null && word !== '')
        this.grade(word, 'ear', { ok, ms, intro: !returned.has(word) });
    }
    this.db['cuentos'] ||= objectMap();
    const story = this.storyEntry(result.id, t);
    increment(story, 'n');
    story['ultima'] = t;
    story['perdido'] = result.lost;
    const key = this.activityCalendar.dayKey(this.replayScheduler ? this.clock.nowMs() : t);
    if (this.shared === null) {
      this.days[key] = numberOrZero(this.days[key]) + 1;
      this.save();
    } else {
      this.shared.recordDayActivity(key, true, this.languageChange);
      this.save(false);
    }
  }

  presume(
    words: readonly string[],
    stories: readonly string[],
    log: readonly unknown[],
    cefr: string | null = null,
  ): void {
    this.finishPresume(this.scheduler.presume(words), stories, log, cefr);
  }

  presumeSpread(
    words: readonly string[],
    stories: readonly string[],
    log: readonly unknown[],
    options: SpreadOptions & { readonly cefr?: string | null },
  ): void {
    const { rng, minDays = 14, maxDays = 21, cefr = null } = options;
    const t = this.scheduler.presumeSpread(words, { rng, minDays, maxDays });
    this.finishPresume(t, stories, log, cefr);
  }

  presumeSkillSpread(
    skill: Skill,
    words: readonly string[],
    options: PlacementOptions,
  ): readonly string[] {
    const placed = this.scheduler.presumeSkillSpread(skill, words, options);
    if (placed.length > 0) this.save();
    return Object.freeze(placed);
  }

  private finishPresume(
    t: number,
    stories: readonly string[],
    log: readonly unknown[],
    cefr: string | null,
  ): void {
    for (const id of stories) {
      const story = this.storyEntry(id, t);
      if (!story['n']) Object.assign(story, { n: 1, ultima: t, presunto: 1 });
    }
    this.checks.recordPresumedLevel(t, log, stories.length, cefr, this.replayLevel);
    const key = this.activityCalendar.dayKey(t);
    if (this.shared === null) {
      this.days[key] ||= 1;
      this.save();
    } else {
      this.shared.recordDayActivity(key, false, this.languageChange);
      this.save(false);
    }
  }

  isMet(w: string): boolean {
    return this.scheduler.isMet(w);
  }

  needsSessionRecheck(w: string): boolean {
    return this.scheduler.needsSessionRecheck(w);
  }

  markMet(w: string): void {
    if (this.scheduler.markMet(w)) this.save();
  }

  isFullyLearned(w: string): boolean {
    return this.scheduler.isFullyLearned(w);
  }

  openForSpeaking(w: string): boolean {
    return this.scheduler.openForSpeaking(w);
  }

  // palabras.js: oido. Nothing is scored.
  listened(id: string): void {
    this.db['oidos'] ||= objectMap();
    const oidos = requireObject(this.db['oidos'], 'oidos');
    oidos[id] = numberOrZero(own(oidos, id)) + 1;
    this.save();
  }

  addMinutes(minutes: number): void {
    this.addMinutesWithActivity(minutes, true);
  }

  addLearningMinutes(minutes: number): void {
    this.addMinutesWithActivity(minutes, false);
  }

  private addMinutesWithActivity(minutes: number, markStreakDay: boolean): void {
    const today = this.activityCalendar.dateAt(this.clock.nowMs());
    if (this.shared !== null) {
      this.shared.addMinutes(minutes, today, markStreakDay, this.languageChange);
      this.save(false);
      return;
    }
    this.db['minutos'] = this.minutes + minutes;
    const key = civilDayKey(today);
    if (markStreakDay) this.days[key] ||= 1;
    this.legacyMinutesByDay[key] = numberOrZero(this.legacyMinutesByDay[key]) + minutes;
    pruneMinutesByDay(this.legacyMinutesByDay, today);
    this.save();
  }

  recordStreakDay(): void {
    const key = this.activityCalendar.dayKey(this.clock.nowMs());
    if (this.shared !== null) {
      this.shared.recordStreakDay(key);
      return;
    }
    if (this.days[key]) return;
    this.days[key] = 1;
    this.save();
  }

  due(skill: Skill, at?: number | null): readonly string[] {
    return this.scheduler.due(skill, at);
  }

  // palabras.js: racha.
  get streak(): number {
    const now = this.clock.nowMs();
    if (this.shared !== null)
      return this.shared.streak(this.activityCalendar.dateAt(now), !this.replayScheduler);
    if (!this.replayScheduler) return countStreak(this.days, this.calendar.dateAt(now));

    // Replay steps by local wall time and looks up the resulting UTC label.
    let day = new Date(now);
    let streak = 0;
    while (this.days[utcCalendar.dayKey(day.getTime())]) {
      streak++;
      const civil = localCalendar.dateAt(day.getTime());
      day = new Date(
        civilTime(
          { ...civil, day: civil.day - 1 },
          false,
          day.getHours(),
          day.getMinutes(),
          day.getSeconds(),
          day.getMilliseconds(),
        ),
      );
    }
    return streak;
  }

  // palabras.js: reset.
  reset(): void {
    this.db = this.emptyDb();
    this.legacyMinutesByDay = objectMap();
    this.save();
  }

  minutesOn(day: LocalDayKey): number {
    return this.shared?.minutesOn(day) ?? numberOrZero(this.legacyMinutesByDay[day]);
  }

  get hasProgress(): boolean {
    return dbHasProgress(this.db);
  }

  dispose(): void {
    this.unsubscribeShared?.();
    this.eventSource.close();
  }

  // palabras.js: get db.
  get raw(): Readonly<StoredObject> {
    return new Proxy(this.db, {
      set: () => false,
      deleteProperty: () => false,
      defineProperty: () => false,
      setPrototypeOf: () => false,
      preventExtensions: () => false,
    });
  }

  get words(): Iterable<WordRecord> {
    return this.wordRecords.words;
  }

  word(w: string): WordRecord | null {
    return this.wordRecords.word(w);
  }

  mergeWordKey(from: string, into: string): boolean {
    if (!this.wordRecords.mergeWordKey(from, into)) return false;
    this.save();
    return true;
  }

  story(id: string): StoryRecord | null {
    const story = own(this.stories, id);
    return story ? parseStoryRecord(story) : null;
  }

  get minutes(): number {
    return this.shared?.minutes ?? numberOrZero(this.db['minutos']);
  }

  // app.html: hecho and leido.
  played(id: string): boolean {
    return Boolean(own(own(this.db['cuentos'], id), 'n'));
  }

  hasRead(id: string): boolean {
    return Boolean(own(this.db['leidos'], id));
  }

  // app.html: marcaLeido. Completion only. No word record is written.
  markRead(id: string): void {
    this.db['leidos'] ||= objectMap();
    const read = requireObject(this.db['leidos'], 'leidos');
    if (!own(read, id)) {
      read[id] = this.clock.nowMs();
      this.save();
    }
  }

  callDone(callId: string): boolean {
    const calls = this.db['llamadas'];
    return dartTrim(callId) !== '' && isObject(calls) && Boolean(own(calls, callId));
  }

  markCallDone(callId: string): void {
    if (dartTrim(callId) === '') return;
    const calls = ensureObject(this.db, 'llamadas');
    if (!own(calls, callId)) {
      calls[callId] = this.clock.nowMs() || 1;
      this.save();
    }
  }

  // app.html: AJ()[key].
  setting(key: string): unknown {
    return own(this.db['ajustes'], key) ?? null;
  }

  setSetting(key: string, value: Exclude<JsonValue, null>): void {
    requireObject(this.db['ajustes'], 'ajustes')[key] = value;
    this.save();
  }

  get added(): readonly string[] {
    return this.addedWordsState.added;
  }

  add(wordOrGoal: string): void {
    if (this.addedWordsState.add(wordOrGoal)) this.save();
  }

  get addedWords(): readonly AddedWord[] {
    return this.addedWordsState.readAddedWords();
  }

  addedWord(word: string): AddedWord | null {
    return this.addedWordsState.addedWord(word);
  }

  addAddedWord(entry: AddedWord): AddedWord {
    const result = this.addedWordsState.addAddedWord(entry);
    if (result.changed) this.save();
    return result.entry;
  }

  editAddedWord(word: string, edit: AddedWordEdit): AddedWord | null {
    const result = this.addedWordsState.editAddedWord(word, edit);
    if (result.changed) this.save();
    return result.entry;
  }

  removeAddedWord(word: string): boolean {
    const changed = this.addedWordsState.removeAddedWord(word);
    if (changed) this.save();
    return changed;
  }

  migrateLegacyExtra(courseWords: Iterable<string>): readonly AddedWord[] {
    const result = this.addedWordsState.migrateLegacyExtra(courseWords);
    if (result.changed) this.save();
    return Object.freeze(result.migrated);
  }

  get cefrLevel(): string {
    return this.checks.storedCefr();
  }

  get a1Done(): boolean {
    return this.checks.a1Done;
  }

  markA1Done(): void {
    if (this.checks.markA1Done()) this.save();
  }

  get skillCheckResults() {
    return this.checks.skillCheckResults;
  }

  get checkPlacementStage() {
    return this.checks.checkPlacementStage;
  }

  skillCheckResult(skill: CheckSkill): SkillCheckResult | null {
    return this.checks.skillCheckResult(skill);
  }

  saveSkillCheckResult(result: SkillCheckResult): void {
    if (this.checks.updateSkillCheckResult(result)) this.save();
  }

  skillCheckInProgress(skill: CheckSkill): SkillCheckInProgress | null {
    return this.checks.skillCheckInProgress(skill);
  }

  saveSkillCheckInProgress(progress: SkillCheckInProgress): void {
    this.checks.writeSkillCheckInProgress(progress);
    this.save();
  }

  clearSkillCheckInProgress(skill: CheckSkill): void {
    if (this.checks.clearSkillCheckInProgress(skill)) this.save();
  }

  get stageExamResults(): readonly StageExamResult[] {
    return this.checks.stageExamResults;
  }

  latestStageExamResult(stage: CheckLevel): StageExamResult | null {
    return this.checks.latestStageExamResult(stage);
  }

  stageExamPassed(stage: CheckLevel): boolean {
    return this.checks.stageExamPassed(stage);
  }

  saveStageExamResult(result: StageExamResult): void {
    const checks = this.checks;
    const exam = checks.addStageExamResult(result);
    if (examPassed(exam)) {
      if (exam.stage === 'a1') checks.markA1Done();
      else checks.advanceAfterStageExam(exam.stage);
    }
    this.save();
  }

  get levelResult(): Readonly<StoredObject> | null {
    return this.checks.levelResult;
  }

  export(): string {
    return JSON.stringify(this.db);
  }

  static checkFile(text: string): string | null {
    return checkProgressFile(() => {
      decodeLanguageProgressFile(text);
    });
  }

  import(text: string): void {
    const parsed = decodeLanguageProgressFile(text);
    this.db = this.emptyDb();
    jsAssign(this.db, parsed);
    this.fixLoaded();
    this.save();
  }
}
