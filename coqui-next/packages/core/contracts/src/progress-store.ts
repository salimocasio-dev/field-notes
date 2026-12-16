import { hasMembers, hasMethods, UnsupportedCapabilityError } from './capability';
import type { JsonValue } from './json';
import { jsTruthy } from './js-values';
import { type Language, SPANISH } from './language';
import type { Rng } from './platform';
import type { Skill, SkillRecord, StoryRecord, StoryResult, WordRecord } from './progress-records';
import type { Subscribable } from './subscribable';
import { dartTrim } from './text';
import type { LocalDayKey } from './time';

export interface AnswerDetails {
  readonly ok: boolean;
  readonly ms?: number | null;
  readonly intro?: boolean;
}

// progress.dart: ProgressStore (palabras.js, PAL)
/** The learner's progress: the one shared state. Times are epoch milliseconds. */
export interface ProgressStore {
  /** Fires after every save. */
  readonly changes: Subscribable<void>;
  /** The whole JSON, read only. */
  readonly raw: Readonly<Record<string, unknown>>;
  readonly words: Iterable<WordRecord>;
  word(w: string): WordRecord | null;
  story(id: string): StoryRecord | null;
  played(id: string): boolean;
  due(skill: Skill, at?: number | null): readonly string[];
  heard(w: string): WordRecord;
  answer(w: string, skill: Skill, details: AnswerDetails): SkillRecord;
  storyFinished(result: StoryResult): void;
  presume(words: readonly string[], stories: readonly string[], log: readonly unknown[]): void;
  listened(id: string): void;
  hasRead(id: string): boolean;
  markRead(id: string): void;
  /** Adds minutes and also marks today as a streak day. */
  addMinutes(minutes: number): void;
  readonly minutes: number;
  readonly streak: number;
  openForSpeaking(w: string): boolean;
  setting(key: string): unknown;
  /** Dart: `Object value`; it is saved as JSON. */
  setSetting(key: string, value: Exclude<JsonValue, null>): void;
  readonly added: readonly string[];
  add(wordOrGoal: string): void;
  readonly levelResult: Readonly<Record<string, unknown>> | null;
  export(): string;
  import(json: string): void;
  reset(): void;
}

// progress.dart: CallProgressStore
export interface CallProgressStore {
  callDone(callId: string): boolean;
  markCallDone(callId: string): void;
}

export function supportsCallProgress(
  store: ProgressStore,
): store is ProgressStore & CallProgressStore {
  return hasMethods(store, 'callDone', 'markCallDone');
}

// progress.dart: CallProgress.callDone
export function callDone(store: ProgressStore, callId: string): boolean {
  return supportsCallProgress(store) ? store.callDone(callId) : false;
}

// progress.dart: CallProgress.markCallDone
export function markCallDone(store: ProgressStore, callId: string): void {
  if (supportsCallProgress(store)) store.markCallDone(callId);
}

// progress.dart: LanguageProgressStore
export interface LanguageProgressStore {
  readonly language: Language;
  /** Dart: `double minutesOn(DateTime day)`; only the calendar day was read. */
  minutesOn(day: LocalDayKey): number;
  readonly stageMax: number;
  /** Null when streak freezes are not tracked. */
  readonly streakFreezes: number | null;
}

export function supportsLanguageProgress(
  store: ProgressStore,
): store is ProgressStore & LanguageProgressStore {
  return (
    hasMethods(store, 'minutesOn') && hasMembers(store, 'language', 'stageMax', 'streakFreezes')
  );
}

// progress.dart: LanguageProgress.language
export function progressLanguage(store: ProgressStore): Language {
  return supportsLanguageProgress(store) ? store.language : SPANISH;
}

// progress.dart: LanguageProgress.minutesOn
export function minutesOn(store: ProgressStore, day: LocalDayKey): number {
  return supportsLanguageProgress(store) ? store.minutesOn(day) : 0;
}

// progress.dart: LanguageProgress.stageMax
export function stageMax(store: ProgressStore): number {
  return supportsLanguageProgress(store) ? store.stageMax : 4;
}

// progress.dart: LanguageProgress.streakFreezes
export function streakFreezes(store: ProgressStore): number | null {
  return supportsLanguageProgress(store) ? store.streakFreezes : null;
}

// progress.dart: FlushableProgressStore
export interface FlushableProgressStore {
  flush(): void;
}

export function supportsFlush(
  store: ProgressStore,
): store is ProgressStore & FlushableProgressStore {
  return hasMethods(store, 'flush');
}

// progress.dart: ProgressFlush.flush
export function flushProgress(store: ProgressStore): void {
  if (supportsFlush(store)) store.flush();
}

// progress.dart: StreakDayProgressStore
export interface StreakDayProgressStore {
  /** Adds learning minutes; never marks a streak day. */
  addLearningMinutes(minutes: number): void;
  /** Marks today as a streak day; adds no minutes. */
  recordStreakDay(): void;
}

export function supportsStreakDay(
  store: ProgressStore,
): store is ProgressStore & StreakDayProgressStore {
  return hasMethods(store, 'addLearningMinutes', 'recordStreakDay');
}

// progress.dart: StreakDayProgress.addLearningMinutes
export function addLearningMinutes(store: ProgressStore, minutes: number): void {
  if (supportsStreakDay(store)) store.addLearningMinutes(minutes);
  else store.addMinutes(minutes);
}

// progress.dart: StreakDayProgress.recordStreakDay
export function recordStreakDay(store: ProgressStore): void {
  if (supportsStreakDay(store)) store.recordStreakDay();
  else store.addMinutes(0);
}

// progress.dart: ProgressStoreCollection
export interface ProgressStoreCollection {
  forLanguage(language: Language): ProgressStore;
  readonly languagesWithProgress: readonly string[];
  hasProgress(languageCode: string): boolean;
  currentLanguageCode: string;
  readonly streak: number;
  readonly minutes: number;
  /** Dart: `double minutesOn(DateTime day)`; only the calendar day was read. */
  minutesOn(day: LocalDayKey): number;
  readonly changes: Subscribable<void>;
}

export interface SpreadOptions {
  readonly rng: Rng;
  readonly minDays?: number;
  readonly maxDays?: number;
}

// progress.dart: TownProgressStore
export interface TownProgressStore {
  isMet(w: string): boolean;
  needsSessionRecheck(w: string): boolean;
  markMet(w: string): void;
  /** True only after a successful spoken answer. */
  isFullyLearned(w: string): boolean;
  presumeSpread(
    words: readonly string[],
    stories: readonly string[],
    log: readonly unknown[],
    options: SpreadOptions,
  ): void;
}

export function supportsTownProgress(
  store: ProgressStore,
): store is ProgressStore & TownProgressStore {
  return hasMethods(
    store,
    'isMet',
    'needsSessionRecheck',
    'markMet',
    'isFullyLearned',
    'presumeSpread',
  );
}

// progress.dart: TownProgress.isMet
export function isMet(store: ProgressStore, w: string): boolean {
  return supportsTownProgress(store) ? store.isMet(w) : false;
}

// progress.dart: TownProgress.needsSessionRecheck
export function needsSessionRecheck(store: ProgressStore, w: string): boolean {
  return supportsTownProgress(store) ? store.needsSessionRecheck(w) : false;
}

// progress.dart: TownProgress.markMet
export function markMet(store: ProgressStore, w: string): void {
  if (supportsTownProgress(store)) store.markMet(w);
}

// progress.dart: TownProgress.isFullyLearned
export function isFullyLearned(store: ProgressStore, w: string): boolean {
  return supportsTownProgress(store) ? store.isFullyLearned(w) : false;
}

// progress.dart: TownProgress.presumeSpread
export function presumeSpread(
  store: ProgressStore,
  words: readonly string[],
  stories: readonly string[],
  log: readonly unknown[],
  options: SpreadOptions,
): void {
  if (supportsTownProgress(store)) {
    store.presumeSpread(words, stories, log, { minDays: 14, maxDays: 21, ...options });
    return;
  }
  store.presume(words, stories, log);
}

export interface PlacementOptions {
  readonly rng: Rng;
  readonly minDays: number;
  readonly maxDays: number;
}

// progress.dart: SkillPlacementProgressStore
export interface SkillPlacementProgressStore {
  /**
   * Level Check placement for one skill. Accepts `read` and `mouth` only, rejects
   * `minDays < 1` or `maxDays < minDays` before any change, places only words whose
   * record for the skill is untouched, draws one `rng.next()` per placed word in list
   * order, records no answer, and returns the placed words.
   */
  presumeSkillSpread(
    skill: Skill,
    words: readonly string[],
    options: PlacementOptions,
  ): readonly string[];
}

export function supportsSkillPlacement(
  store: ProgressStore,
): store is ProgressStore & SkillPlacementProgressStore {
  return hasMethods(store, 'presumeSkillSpread');
}

// progress.dart: SkillPlacementProgress.presumeSkillSpread
/** Throws when unsupported: this is a write, so it is never a quiet no-op. */
export function presumeSkillSpread(
  store: ProgressStore,
  skill: Skill,
  words: readonly string[],
  options: PlacementOptions,
): readonly string[] {
  if (supportsSkillPlacement(store)) return store.presumeSkillSpread(skill, words, options);
  throw new UnsupportedCapabilityError(
    'This ProgressStore does not support skill-specific placement.',
  );
}

// progress.dart: LevelProgressStore
export interface LevelProgressStore {
  /** `A1` to `C2`. */
  readonly cefrLevel: string;
  readonly a1Done: boolean;
  markA1Done(): void;
}

export function supportsLevelProgress(
  store: ProgressStore,
): store is ProgressStore & LevelProgressStore {
  return hasMethods(store, 'markA1Done') && hasMembers(store, 'cefrLevel', 'a1Done');
}

const CEFR_RESULT_LEVELS: readonly string[] = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
const A2_RANK = 1;

// progress.dart: _normalizeCefr. toUpperCase differs from the Dart VM's on some letters,
// but over every code point none of those can make or break one of the six levels.
function normalizeCefr(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const upper = dartTrim(value).toUpperCase();
  return CEFR_RESULT_LEVELS.includes(upper) ? upper : null;
}

// progress.dart: LevelProgress.cefrLevel
export function cefrLevel(store: ProgressStore): string {
  if (supportsLevelProgress(store)) return store.cefrLevel;
  const result = store.levelResult;
  const level = normalizeCefr(result?.['cefr']) ?? 'A1';
  if (jsTruthy(result?.['a1Done']) && CEFR_RESULT_LEVELS.indexOf(level) < A2_RANK) return 'A2';
  return level;
}

// progress.dart: LevelProgress.a1Done
export function a1Done(store: ProgressStore): boolean {
  if (supportsLevelProgress(store)) return store.a1Done;
  const result = store.levelResult;
  if (jsTruthy(result?.['a1Done'])) return true;
  const level = normalizeCefr(result?.['cefr']);
  return level !== null && CEFR_RESULT_LEVELS.indexOf(level) >= A2_RANK;
}

// progress.dart: LevelProgress.markA1Done
export function markA1Done(store: ProgressStore): void {
  if (supportsLevelProgress(store)) store.markA1Done();
}
