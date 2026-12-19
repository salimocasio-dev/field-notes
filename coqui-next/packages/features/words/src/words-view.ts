import {
  a1Done,
  addedWordKey,
  addedWordsOf,
  stageMax as storeStageMax,
  type Clock,
  type CourseCatalog,
  type PhoneVoice,
  type ProgressStore,
  type ReviewPair,
  type Skill,
  type SkillRecord,
  type WordRecord,
} from '@coqui/contracts';
import {
  type RepasoServing,
  repasoServingFromCatalog,
} from './repaso-serving.ts';
import { sameLocalDate } from './text-rules.ts';
import { WORDS_WORDING } from './wording.ts';

export const DEFAULT_STAGE_MAX = 4;
const DAY_MS = 864e5;

export type WordsSkill = 'listening' | 'speaking' | 'reading';
export const WORDS_SKILLS: readonly WordsSkill[] = ['listening', 'speaking', 'reading'];

export type DueBucket = 'today' | 'tomorrow' | 'threeDays' | 'thisWeek' | 'later';

export interface DueBuckets {
  readonly today: number;
  readonly tomorrow: number;
  readonly threeDays: number;
  readonly thisWeek: number;
  readonly later: number;
  readonly total: number;
}

export function makeDueBuckets(fields: Partial<Omit<DueBuckets, 'total'>> = {}): DueBuckets {
  const today = fields.today ?? 0;
  const tomorrow = fields.tomorrow ?? 0;
  const threeDays = fields.threeDays ?? 0;
  const thisWeek = fields.thisWeek ?? 0;
  const later = fields.later ?? 0;
  return Object.freeze({
    today,
    tomorrow,
    threeDays,
    thisWeek,
    later,
    total: today + tomorrow + threeDays + thisWeek + later,
  });
}

export interface WordRowEntry {
  readonly record: WordRecord;
  readonly skillRecord: SkillRecord;
  readonly stage: number;
  readonly effectiveDue: number;
  readonly daysUntilDue: number | null;
  readonly bucket: DueBucket | null;
  readonly dueLine: string;
  readonly isDueToday: boolean;
  readonly isGood: boolean;
  readonly inStory: boolean;
  readonly isAdded: boolean;
}

export interface SkillWordsView {
  readonly dueToday: number;
  readonly totalWords: number;
  readonly buckets: DueBuckets;
  readonly rows: readonly WordRowEntry[];
  readonly parkedTodayCount: number;
}

export const EMPTY_SKILL_WORDS_VIEW: SkillWordsView = Object.freeze({
  dueToday: 0,
  totalWords: 0,
  buckets: makeDueBuckets(),
  rows: Object.freeze([]),
  parkedTodayCount: 0,
});

export interface WordsView {
  readonly listening: SkillWordsView;
  readonly speaking: SkillWordsView;
  readonly reading: SkillWordsView;
  readonly tracksReading: boolean;
  readonly stageMax: number;
  readonly hasReviewDue: boolean;
  readonly hasReviewWords: boolean;
  readonly nextBackDays: number | null;
  readonly nextBackCount: number;
  readonly added: readonly string[];
  readonly parkedTodayCount: number;
  readonly speakingParkedTodayCount: number;
  readonly speakingNextBackDays: number | null;
  readonly speakingNextBackCount: number;
  readonly readingParkedTodayCount: number;
  readonly readingNextBackDays: number | null;
  readonly readingNextBackCount: number;
}

export function skillViewOf(view: WordsView, skill: WordsSkill): SkillWordsView {
  switch (skill) {
    case 'listening':
      return view.listening;
    case 'speaking':
      return view.speaking;
    case 'reading':
      return view.reading;
  }
}

export function reviewDoneLine(view: WordsView): string {
  if (!view.hasReviewWords) return WORDS_WORDING.nothingToReview;
  if (view.parkedTodayCount > 0) {
    return WORDS_WORDING.backLaterToday(view.parkedTodayCount);
  }
  if (view.nextBackDays === null) return WORDS_WORDING.reviewDone;
  return WORDS_WORDING.reviewDoneNext(view.nextBackCount, whenBackLine(view.nextBackDays));
}

export function reviewDoneLineFor(view: WordsView, skill: WordsSkill): string {
  if (skill === 'listening') return reviewDoneLine(view);
  if (skill === 'speaking') {
    if (view.speaking.dueToday > 0) return WORDS_WORDING.speakingPracticePrompt;
    if (view.speaking.rows.length === 0) return WORDS_WORDING.nothingToReview;
    if (view.speakingParkedTodayCount > 0) {
      return WORDS_WORDING.backLaterToday(view.speakingParkedTodayCount);
    }
    if (view.speakingNextBackDays === null) return WORDS_WORDING.speakingPracticePrompt;
    return WORDS_WORDING.reviewDoneNext(
      view.speakingNextBackCount,
      whenBackLine(view.speakingNextBackDays),
    );
  }
  if (view.reading.dueToday > 0) return WORDS_WORDING.readingPracticePrompt;
  if (view.reading.rows.length === 0) return WORDS_WORDING.nothingToReview;
  if (view.readingParkedTodayCount > 0) {
    return WORDS_WORDING.backLaterToday(view.readingParkedTodayCount);
  }
  if (view.readingNextBackDays === null) return WORDS_WORDING.readingPracticePrompt;
  return WORDS_WORDING.reviewDoneNext(
    view.readingNextBackCount,
    whenBackLine(view.readingNextBackDays),
  );
}

export function tracksReading(progress: ProgressStore): boolean {
  return a1Done(progress);
}

export function effectiveDueMs(skill: SkillRecord, nowMs: number): number {
  if (
    skill.aparcada > nowMs &&
    (skill.due === 0 || !Number.isFinite(skill.due) || skill.aparcada > skill.due)
  ) {
    return skill.aparcada;
  }
  return skill.due;
}

export function daysUntilDue(dueMs: number, nowMs: number): number | null {
  if (dueMs === 0 || !Number.isFinite(dueMs)) return null;
  if (dueMs <= nowMs) return 0;
  if (sameLocalDate(dueMs, nowMs)) return 0;
  return Math.max(1, Math.floor((dueMs - nowMs) / DAY_MS + 0.5));
}

export function dueBucketForDays(days: number | null): DueBucket | null {
  if (days === null) return null;
  if (days <= 0) return 'today';
  if (days === 1) return 'tomorrow';
  if (days <= 3) return 'threeDays';
  if (days <= 7) return 'thisWeek';
  return 'later';
}

export function dueBucketFor(dueMs: number, nowMs: number): DueBucket | null {
  return dueBucketForDays(daysUntilDue(dueMs, nowMs));
}

export function whenBackLine(days: number): string {
  if (days <= 0) return WORDS_WORDING.backToday;
  if (days === 1) return WORDS_WORDING.backTomorrow;
  if (days < 14) return WORDS_WORDING.backInDays(days);
  return WORDS_WORDING.backInWeeks(Math.floor(days / 7 + 0.5));
}

export function formatWordDueLine(params: {
  readonly days: number | null;
  readonly isGood: boolean;
}): string {
  if (params.days === null) return params.isGood ? WORDS_WORDING.good : '';
  const when = whenBackLine(params.days);
  return params.isGood ? WORDS_WORDING.goodDue(when) : when;
}

export function pairsByWord(course: CourseCatalog): ReadonlyMap<string, ReviewPair> {
  const map = new Map<string, ReviewPair>();
  for (const pair of course.pairs) {
    map.set(pair.word, pair);
  }
  return map;
}

export function playedStories(course: CourseCatalog, progress: ProgressStore): string[] {
  const out: string[] = [];
  for (const place of course.places) {
    for (const storyId of place.stories) {
      if (progress.played(storyId)) out.push(storyId);
    }
  }
  return out;
}

export class ServingView {
  readonly serving: RepasoServing | null;
  readonly progress: ProgressStore;
  readonly pairs: ReadonlyMap<string, ReviewPair>;
  private readonly served = new Map<string, boolean>();

  constructor(course: CourseCatalog, progress: ProgressStore, phoneVoice: PhoneVoice | null = null) {
    this.progress = progress;
    this.serving = repasoServingFromCatalog(course, progress, phoneVoice);
    this.pairs = pairsByWord(course);
  }

  canServe(w: string): boolean {
    const cached = this.served.get(w);
    if (cached !== undefined) return cached;
    const result = this.serving !== null ? this.serving.canServe(w) : this.pairs.has(w);
    this.served.set(w, result);
    return result;
  }

  courseKnows(w: string): boolean {
    return (this.serving?.isCourseWord(w) ?? false) || this.pairs.has(w);
  }

  dueToday(nowMs: number): readonly string[] {
    if (this.serving !== null) return this.serving.dueToday(nowMs);
    const seen = new Set<string>();
    const out: string[] = [];
    for (const w of this.progress.due('ear', nowMs)) {
      const key = addedWordKey(w);
      if (!seen.has(key) && this.pairs.has(w)) {
        seen.add(key);
        out.push(w);
      }
    }
    const laterToday: { readonly record: WordRecord; readonly index: number }[] = [];
    let index = 0;
    for (const r of this.progress.words) {
      const key = addedWordKey(r.w);
      const ear = r.ear;
      if (
        !seen.has(key) &&
        ear.etapa > 0 &&
        ear.due !== 0 &&
        Number.isFinite(ear.due) &&
        !(ear.aparcada > nowMs) &&
        ear.due > nowMs &&
        sameLocalDate(ear.due, nowMs) &&
        this.pairs.has(r.w)
      ) {
        laterToday.push({ record: r, index });
      }
      index += 1;
    }
    laterToday.sort((a, b) => {
      const cmp = a.record.ear.due - b.record.ear.due;
      return cmp !== 0 ? cmp : a.index - b.index;
    });
    for (const item of laterToday) {
      const key = addedWordKey(item.record.w);
      if (!seen.has(key)) {
        seen.add(key);
        out.push(item.record.w);
      }
    }
    return out;
  }

  dueTodayCount(nowMs: number): number {
    return this.serving !== null ? this.serving.dueTodayCount(nowMs) : this.dueToday(nowMs).length;
  }

  returnsInStory(w: string): boolean {
    if (this.serving === null) return false;
    const cw = this.serving.courseWord(w);
    if (cw === null) return false;
    const stories = new Set<string>();
    for (const k of cw.sentences) {
      const sentence = this.serving.data.sentences[k];
      if (sentence !== undefined) stories.add(sentence.story);
    }
    for (const l of cw.say) stories.add(l.story);
    for (const wh of cw.where) {
      const sentence = this.serving.data.sentences[wh.sentence];
      if (sentence !== undefined) stories.add(sentence.story);
    }
    for (const pl of cw.pairLines) {
      if (pl.story !== null) stories.add(pl.story);
    }
    for (const id of stories) {
      if (!this.serving.finished(id)) return true;
    }
    return false;
  }
}

export function earReturnLine(params: {
  readonly record: WordRecord | null;
  readonly serves: boolean;
  readonly returnsInStory: boolean;
  readonly nowMs: number;
}): string {
  const date =
    params.record === null
      ? ''
      : (() => {
          const eff = effectiveDueMs(params.record.ear, params.nowMs);
          if (eff === 0 || !Number.isFinite(eff)) return '';
          if (eff <= params.nowMs || sameLocalDate(eff, params.nowMs)) {
            return WORDS_WORDING.comesBackToday;
          }
          const n = Math.max(1, Math.floor((eff - params.nowMs) / DAY_MS + 0.5));
          if (n === 1) return WORDS_WORDING.comesBackTomorrow;
          if (n < 14) return WORDS_WORDING.comesBackInDays(n);
          return WORDS_WORDING.comesBackInWeeks(Math.floor(n / 7 + 0.5));
        })();
  if (!params.serves) {
    return params.returnsInStory ? WORDS_WORDING.comesBackInStory : '';
  }
  if (date === '') {
    return params.returnsInStory ? WORDS_WORDING.comesBackInStory : '';
  }
  return date;
}

function buildSkillView(params: {
  readonly allWords: readonly WordRecord[];
  readonly progress: ProgressStore;
  readonly skill: Skill;
  readonly nowMs: number;
  readonly stageMax: number;
  readonly view?: ServingView;
  readonly addedKeys?: ReadonlySet<string>;
  readonly dueTodayKeys?: ReadonlySet<string>;
  readonly dueTodayOverride?: number;
}): SkillWordsView {
  const {
    allWords,
    progress,
    skill,
    nowMs,
    stageMax,
    view,
    addedKeys = new Set<string>(),
    dueTodayKeys,
    dueTodayOverride,
  } = params;

  const indexed: { readonly index: number; readonly hasDate: boolean; readonly entry: WordRowEntry }[] =
    [];
  const seenTodayKeys = new Set<string>();
  const seenParkedKeys = new Set<string>();
  let today = 0;
  let tomorrow = 0;
  let threeDays = 0;
  let thisWeek = 0;
  let later = 0;
  let parkedTodayCount = 0;

  for (let i = 0; i < allWords.length; i += 1) {
    const record = allWords[i];
    if (record === undefined) continue;
    let sr: SkillRecord;
    switch (skill) {
      case 'ear':
        sr = record.ear;
        if (sr.etapa <= 0) continue;
        break;
      case 'mouth':
        if (!progress.openForSpeaking(record.w)) continue;
        sr = record.mouth;
        break;
      case 'read':
        if (record.read === null || record.read.etapa <= 0) continue;
        sr = record.read;
        break;
    }

    const effDue = effectiveDueMs(sr, nowMs);
    const days = daysUntilDue(effDue, nowMs);
    const key = addedWordKey(record.w);
    const isGood = sr.etapa >= stageMax;
    const isAdded = view !== undefined && addedKeys.has(key);

    let servable: boolean;
    let inStory: boolean;
    let bucket: DueBucket | null;
    let isDueToday: boolean;
    let dueLine: string;

    if (view !== undefined) {
      servable = view.canServe(record.w);
      const returnsStory = !servable && view.returnsInStory(record.w);
      inStory = returnsStory;
      const parkedToday = servable && days === 0 && sr.aparcada > nowMs;
      if (parkedToday && !seenParkedKeys.has(key)) {
        seenParkedKeys.add(key);
        parkedTodayCount += 1;
      }

      if (!servable || parkedToday) {
        bucket = null;
      } else {
        const rawBucket = dueBucketForDays(days);
        if (rawBucket === 'today') {
          if ((dueTodayKeys === undefined || dueTodayKeys.has(key)) && !seenTodayKeys.has(key)) {
            seenTodayKeys.add(key);
            bucket = 'today';
          } else {
            bucket = null;
          }
        } else {
          bucket = rawBucket;
        }
      }

      isDueToday = days === 0 && effDue <= nowMs && servable && !(sr.aparcada > nowMs);

      if (isAdded) {
        if (!servable) {
          dueLine = returnsStory
            ? WORDS_WORDING.addedByYouDue(WORDS_WORDING.backInStory)
            : WORDS_WORDING.addedByYou;
        } else if (days === null) {
          dueLine = WORDS_WORDING.addedByYou;
        } else {
          dueLine = WORDS_WORDING.addedByYouDue(whenBackLine(days));
        }
      } else if (!servable) {
        dueLine = returnsStory
          ? isGood
            ? WORDS_WORDING.goodDue(WORDS_WORDING.backInStory)
            : WORDS_WORDING.backInStory
          : isGood
            ? WORDS_WORDING.good
            : '';
      } else {
        dueLine = formatWordDueLine({ days, isGood });
      }
    } else {
      servable = true;
      inStory = false;
      const parkedToday = days === 0 && sr.aparcada > nowMs;
      if (parkedToday) {
        bucket = null;
        if (!seenParkedKeys.has(key)) {
          seenParkedKeys.add(key);
          parkedTodayCount += 1;
        }
        isDueToday = false;
      } else {
        bucket = dueBucketForDays(days);
        isDueToday = days === 0 && effDue <= nowMs;
      }

      if (skill === 'mouth' && days === null && sr.etapa === 0 && sr.n === 0) {
        dueLine = WORDS_WORDING.notSaidYetRow;
      } else {
        dueLine = formatWordDueLine({ days, isGood });
      }
    }

    switch (bucket) {
      case 'today':
        today += 1;
        break;
      case 'tomorrow':
        tomorrow += 1;
        break;
      case 'threeDays':
        threeDays += 1;
        break;
      case 'thisWeek':
        thisWeek += 1;
        break;
      case 'later':
        later += 1;
        break;
      case null:
        break;
    }

    indexed.push({
      index: i,
      hasDate: days !== null && servable,
      entry: Object.freeze({
        record,
        skillRecord: sr,
        stage: sr.etapa,
        effectiveDue: effDue,
        daysUntilDue: days,
        bucket,
        dueLine,
        isDueToday,
        isGood,
        inStory,
        isAdded,
      }),
    });
  }

  indexed.sort((a, b) => {
    if (a.hasDate !== b.hasDate) return a.hasDate ? -1 : 1;
    if (a.hasDate && b.hasDate) {
      const diff = a.entry.effectiveDue - b.entry.effectiveDue;
      if (diff !== 0) return diff;
    }
    return a.index - b.index;
  });

  const buckets = makeDueBuckets({
    today: dueTodayOverride ?? today,
    tomorrow,
    threeDays,
    thisWeek,
    later,
  });

  return Object.freeze({
    dueToday: buckets.today,
    totalWords: buckets.total,
    buckets,
    rows: Object.freeze(indexed.map((item) => item.entry)),
    parkedTodayCount,
  });
}

function nextBackFor(
  rows: readonly WordRowEntry[],
  nowMs: number,
): { readonly days: number | null; readonly count: number } {
  const ahead: number[] = [];
  for (const r of rows) {
    if (r.bucket !== null && r.daysUntilDue !== null && r.effectiveDue > nowMs) {
      ahead.push(r.daysUntilDue);
    }
  }
  if (ahead.length === 0) return { days: null, count: 0 };
  const nextDays = Math.min(...ahead);
  const label = whenBackLine(nextDays);
  const count = ahead.filter((days) => whenBackLine(days) === label).length;
  return { days: nextDays, count };
}

export interface WordsViewDeps {
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly phoneVoice?: PhoneVoice | null;
}

export function buildWordsViewSync(
  deps: WordsViewDeps,
  options: { readonly stageMax?: number } = {},
): WordsView {
  const { progress, course, clock } = deps;
  const nowMs = clock.nowMs();
  const resolvedStageMax = Math.max(1, options.stageMax ?? storeStageMax(progress));
  const allWords = Array.from(progress.words);

  const view = new ServingView(course, progress, deps.phoneVoice ?? null);
  const listeningDueToday = view.dueToday(nowMs);
  const listeningDueCount = view.dueTodayCount(nowMs);
  const listeningDueKeys = new Set(listeningDueToday.map((w) => addedWordKey(w)));
  const addedKeys = new Set(addedWordsOf(progress).map((a) => addedWordKey(a.word)));

  const listening = buildSkillView({
    allWords,
    progress,
    skill: 'ear',
    nowMs,
    stageMax: resolvedStageMax,
    view,
    addedKeys,
    dueTodayKeys: listeningDueKeys,
    dueTodayOverride: listeningDueCount,
  });
  const speaking = buildSkillView({
    allWords,
    progress,
    skill: 'mouth',
    nowMs,
    stageMax: resolvedStageMax,
  });
  const tracks = tracksReading(progress);
  const reading = tracks
    ? buildSkillView({
        allWords,
        progress,
        skill: 'read',
        nowMs,
        stageMax: resolvedStageMax,
      })
    : EMPTY_SKILL_WORDS_VIEW;

  const hasReviewDue = listeningDueCount > 0;
  const hasReviewWords = listening.rows.some((r) => view.canServe(r.record.w));
  const listeningNext = nextBackFor(listening.rows, nowMs);
  const speakingNext = nextBackFor(speaking.rows, nowMs);
  const readingNext = nextBackFor(reading.rows, nowMs);

  return Object.freeze({
    listening,
    speaking,
    reading,
    tracksReading: tracks,
    stageMax: resolvedStageMax,
    hasReviewDue,
    hasReviewWords,
    nextBackDays: listeningNext.days,
    nextBackCount: listeningNext.count,
    added: progress.added,
    parkedTodayCount: listening.parkedTodayCount,
    speakingParkedTodayCount: speaking.parkedTodayCount,
    speakingNextBackDays: speakingNext.days,
    speakingNextBackCount: speakingNext.count,
    readingParkedTodayCount: reading.parkedTodayCount,
    readingNextBackDays: readingNext.days,
    readingNextBackCount: readingNext.count,
  });
}

export async function buildWordsView(
  deps: WordsViewDeps,
  options: { readonly stageMax?: number } = {},
): Promise<WordsView> {
  try {
    await deps.course.load();
  } catch {
    // Still render the learner's stored words even if course metadata fails to load.
  }
  return buildWordsViewSync(deps, options);
}
