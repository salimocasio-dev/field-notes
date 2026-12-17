// repaso.dart: RepasoServing, repasoServing and the `CourseCatalog` read of `repaso`.
// What Repaso may ask of one learner now (page 15, "The session"). The session's plan and
// the counts the Palabras tab and the map show all ask this one place, so they cannot
// drift. It reads the progress once, when asked for its first answer; make a new one for
// a new moment.
//
// Not in Dart: the contracts never read the time zone, so "the same local calendar day" is
// decided by the `localDayOf` the caller passes in.
import {
  addedWordKey,
  addedWordsOf,
  deduplicateAddedWords,
  type AddedWord,
} from './added-words';
import { courseLanguage, type CourseCatalog, type ReviewPair } from './course';
import { SPANISH, type Language } from './language';
import type { ProgressStore } from './progress-store';
import type { SkillRecord, WordRecord } from './progress-records';
import {
  RepasoData,
  isScoredRepasoGame,
  parseRepasoData,
  repasoStoryFinished,
  repasoTokens,
  type RepasoGame,
  type RepasoPairLine,
  type RepasoSentence,
  type RepasoWord,
} from './repaso';
import type { LocalDayKey } from './time';

/** The local calendar day an instant (epoch milliseconds) falls on. */
export type LocalDayOf = (epochMs: number) => LocalDayKey;

// repaso.dart: RepasoServing
export class RepasoServing {
  readonly data: RepasoData;
  readonly progress: ProgressStore;
  readonly language: Language;
  readonly addedWords: readonly AddedWord[];
  readonly met: readonly RepasoWord[];
  readonly localDayOf: LocalDayOf;

  private readonly pairWords: ReadonlySet<string>;
  private readonly finishedCache = new Map<string, boolean>();
  private readonly courseByKey: ReadonlyMap<string, RepasoWord>;
  private readonly addedByKey: ReadonlyMap<string, AddedWord>;
  private readonly foldedCache = new Map<string, readonly string[]>();
  private readonly inSentenceCache = new Map<RepasoSentence, ReadonlySet<string>>();

  constructor(options: {
    readonly data: RepasoData;
    readonly progress: ProgressStore;
    readonly pairs: Iterable<ReviewPair>;
    readonly language?: Language;
    /** Not in Dart: the learner's local calendar day of an instant. */
    readonly localDayOf: LocalDayOf;
  }) {
    this.localDayOf = options.localDayOf;
    this.data = options.data;
    this.progress = options.progress;
    this.language = options.language ?? SPANISH;
    this.pairWords = new Set(Array.from(options.pairs, (pair) => pair.word));

    const courseMap = new Map<string, RepasoWord>();
    for (const word of this.data.words) {
      const key = addedWordKey(word.word);
      if (!courseMap.has(key)) courseMap.set(key, word);
    }
    this.courseByKey = courseMap;

    this.addedWords = deduplicateAddedWords(addedWordsOf(this.progress));
    this.addedByKey = new Map(this.addedWords.map((word) => [addedWordKey(word.word), word]));

    this.met = Object.freeze(
      this.data.words.filter(
        (word) =>
          this.progress.word(word.word) !== null ||
          this.addedByKey.has(addedWordKey(word.word)),
      ),
    );
  }

  finished(story: string | null): boolean {
    if (story === null) return true;
    const cached = this.finishedCache.get(story);
    if (cached !== undefined) return cached;
    const result = repasoStoryFinished(this.progress, story);
    this.finishedCache.set(story, result);
    return result;
  }

  courseWord(text: string): RepasoWord | null {
    return this.data.word(text) ?? this.courseByKey.get(addedWordKey(text)) ?? null;
  }

  addedWord(text: string): AddedWord | null {
    return this.addedByKey.get(addedWordKey(text)) ?? null;
  }

  isAddedWord(text: string): boolean {
    return this.addedWord(text) !== null;
  }

  isCourseWord(text: string): boolean {
    return this.courseWord(text) !== null;
  }

  hasPair(word: RepasoWord): boolean {
    return this.pairWords.has(word.word);
  }

  cualLines(word: RepasoWord): readonly RepasoPairLine[] {
    if (!this.hasPair(word)) return [];
    return word.pairLines.filter((line) => this.finished(line.story));
  }

  hearSentences(word: RepasoWord): readonly RepasoSentence[] {
    const out: RepasoSentence[] = [];
    for (const index of word.sentences) {
      const sentence = this.data.sentences[index];
      if (sentence !== undefined && this.hearable(word, sentence)) {
        out.push(sentence);
      }
    }
    return out;
  }

  meaningWrongChoices(target: RepasoWord): readonly RepasoWord[] {
    if (this.meaningKey(target) === null) return [];
    return this.met.filter((candidate) => this.meaningFairPair(target, candidate));
  }

  canServeMeaning(word: RepasoWord): boolean {
    const solo = word.solo?.trim();
    if (solo === undefined || solo === '') return false;
    const key = this.meaningKey(word);
    if (key === null || word.word.trim().toLowerCase() === key) return false;
    return this.hasMutuallyFairPair(this.meaningWrongChoices(word));
  }

  servable(word: RepasoWord): boolean {
    if (this.cualLines(word).length > 0) return true;
    for (const index of word.sentences) {
      const sentence = this.data.sentences[index];
      if (sentence !== undefined && this.hearable(word, sentence)) return true;
    }
    if (this.canServeMeaning(word)) return true;
    return (
      this.addedByKey.has(addedWordKey(word.word)) &&
      this.canServeCourseMeaningWithFallback(word)
    );
  }

  gamesFor(text: string): readonly RepasoGame[] {
    const cw = this.courseWord(text);
    if (cw !== null) {
      const games: RepasoGame[] = [];
      if (this.cualLines(cw).length > 0) games.push('cual');
      if (
        this.canServeMeaning(cw) ||
        (this.addedByKey.has(addedWordKey(cw.word)) &&
          this.canServeCourseMeaningWithFallback(cw))
      ) {
        games.push('meaning');
      }
      if (this.hearSentences(cw).length > 0) games.push('hear');
      if (
        cw.sentences.some((index) => {
          const sentence = this.data.sentences[index];
          return sentence !== undefined && sentence.forHearing && this.finished(sentence.story);
        })
      ) {
        games.push('match');
      }
      if (cw.say.some((line) => this.finished(line.story))) games.push('say');
      if (
        cw.sentences.some((index) => {
          const sentence = this.data.sentences[index];
          return sentence !== undefined && sentence.forBuilding && this.finished(sentence.story);
        })
      ) {
        games.push('build');
      }
      return Object.freeze(games);
    }

    const aw = this.addedWord(text);
    if (aw === null) return [];

    const games: RepasoGame[] = [];
    if (
      aw.meaning !== null &&
      aw.word.trim().toLowerCase() !== aw.meaning.trim().toLowerCase()
    ) {
      games.push('meaning');
    }
    games.push('hear', 'match', 'say');
    if (aw.sentence !== null && this.tokensOf(aw.sentence).length >= 2) {
      games.push('build');
    }
    return Object.freeze(games);
  }

  canServeGame(text: string, game: RepasoGame): boolean {
    return this.gamesFor(text).includes(game);
  }

  canServe(text: string): boolean {
    const cw = this.courseWord(text);
    if (cw !== null) return this.servable(cw);
    const aw = this.addedWord(text);
    if (aw === null) return false;
    return this.gamesFor(text).some(isScoredRepasoGame);
  }

  meaningWrongChoicesForAdded(target: AddedWord): readonly RepasoWord[] {
    if (target.meaning === null) return [];
    const targetMeaning = target.meaning.trim().toLowerCase();
    const targetKey = addedWordKey(target.word);
    const eligible = (candidate: RepasoWord): boolean => {
      if (addedWordKey(candidate.word) === targetKey) return false;
      const mk = this.meaningKey(candidate);
      return mk !== null && mk !== targetMeaning;
    };

    const fromMet = this.met.filter(eligible);
    if (this.hasMutuallyFairPair(fromMet)) return fromMet;
    const seen = new Set(fromMet);
    return [...fromMet, ...this.data.words.filter((candidate) => !seen.has(candidate) && eligible(candidate))];
  }

  dueToday(atMs?: number | null): readonly string[] {
    const seen = new Set<string>();
    const out: string[] = [];
    for (const word of this.progress.due('ear', atMs)) {
      const key = addedWordKey(word);
      if (!seen.has(key) && this.canServe(word)) {
        seen.add(key);
        out.push(word);
      }
    }
    if (atMs !== undefined && atMs !== null) {
      const laterToday: { readonly record: WordRecord; readonly index: number }[] = [];
      let index = 0;
      for (const record of this.progress.words) {
        const key = addedWordKey(record.w);
        if (!seen.has(key) && this.isEarDueLaterToday(record.ear, atMs) && this.canServe(record.w)) {
          laterToday.push({ record, index });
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
    }
    return out;
  }

  dueTodayCount(atMs?: number | null): number {
    return this.dueToday(atMs).length;
  }

  isDueToday(word: string, atMs?: number | null): boolean {
    if (!this.canServe(word)) return false;
    const targetKey = addedWordKey(word);
    for (const dueWord of this.progress.due('ear', atMs)) {
      if (addedWordKey(dueWord) === targetKey) return true;
    }
    if (atMs !== undefined && atMs !== null) {
      for (const record of this.progress.words) {
        if (addedWordKey(record.w) === targetKey && this.isEarDueLaterToday(record.ear, atMs)) {
          return true;
        }
      }
    }
    return false;
  }

  wrongTileChoices(
    target: RepasoWord,
    sentence: RepasoSentence,
    options: { readonly singleWords?: boolean } = {},
  ): readonly RepasoWord[] {
    const singleWords = options.singleWords ?? false;
    const inSentence = this.wordsIn(sentence);
    const banned = new Set<string>([target.word, ...target.apart, ...sentence.forbidden]);
    for (const forbiddenWord of sentence.forbidden) {
      const entry = this.data.word(forbiddenWord);
      if (entry !== null) {
        for (const apartWord of entry.apart) banned.add(apartWord);
      }
    }
    return this.met.filter(
      (candidate) =>
        !banned.has(candidate.word) &&
        !candidate.apart.includes(target.word) &&
        !this.tokensOf(candidate.word).some((token) => inSentence.has(token)) &&
        (!singleWords || this.tokensOf(candidate.word).length === 1),
    );
  }

  // repaso.dart: _sameLocalDate
  private sameLocalDate(aMs: number, bMs: number): boolean {
    if (!Number.isFinite(aMs) || !Number.isFinite(bMs)) return false;
    return this.localDayOf(Math.trunc(aMs)) === this.localDayOf(Math.trunc(bMs));
  }

  // repaso.dart: _isEarDueLaterToday
  private isEarDueLaterToday(ear: SkillRecord, nowMs: number): boolean {
    return (
      ear.etapa > 0 &&
      ear.due !== 0 &&
      Number.isFinite(ear.due) &&
      !(ear.aparcada > nowMs) &&
      ear.due > nowMs &&
      this.sameLocalDate(ear.due, nowMs)
    );
  }

  private tokensOf(text: string): readonly string[] {
    const cached = this.foldedCache.get(text);
    if (cached !== undefined) return cached;
    const tokens = repasoTokens(text, this.language);
    this.foldedCache.set(text, tokens);
    return tokens;
  }

  private wordsIn(sentence: RepasoSentence): ReadonlySet<string> {
    const cached = this.inSentenceCache.get(sentence);
    if (cached !== undefined) return cached;
    const set = new Set<string>(this.tokensOf(sentence.text));
    for (const token of sentence.tokens) {
      for (const folded of this.tokensOf(token)) set.add(folded);
    }
    this.inSentenceCache.set(sentence, set);
    return set;
  }

  private hearable(word: RepasoWord, sentence: RepasoSentence): boolean {
    return (
      sentence.forHearing &&
      this.finished(sentence.story) &&
      this.wrongTileChoices(word, sentence).length >= 2
    );
  }

  private meaningKey(word: RepasoWord): string | null {
    const trimmed = word.meaning?.trim().toLowerCase();
    return trimmed === undefined || trimmed === '' ? null : trimmed;
  }

  private meaningFairPair(a: RepasoWord, b: RepasoWord): boolean {
    if (a.word === b.word) return false;
    if (a.apart.includes(b.word) || b.apart.includes(a.word)) return false;
    if (a.meaningApart.includes(b.word) || b.meaningApart.includes(a.word)) return false;
    const ma = this.meaningKey(a);
    const mb = this.meaningKey(b);
    return ma !== null && mb !== null && ma !== mb;
  }

  private hasMutuallyFairPair(choices: readonly RepasoWord[]): boolean {
    for (let i = 0; i < choices.length; i += 1) {
      const a = choices[i];
      if (a === undefined) continue;
      for (let j = i + 1; j < choices.length; j += 1) {
        const b = choices[j];
        if (b !== undefined && this.meaningFairPair(a, b)) return true;
      }
    }
    return false;
  }

  private canServeCourseMeaningWithFallback(word: RepasoWord): boolean {
    const solo = word.solo?.trim();
    if (solo === undefined || solo === '') return false;
    const key = this.meaningKey(word);
    if (key === null || word.word.trim().toLowerCase() === key) return false;
    if (this.hasMutuallyFairPair(this.meaningWrongChoices(word))) return true;
    const allChoices = this.data.words.filter((candidate) => this.meaningFairPair(word, candidate));
    return this.hasMutuallyFairPair(allChoices);
  }
}


const parsedRepasoCache = new WeakMap<object, RepasoData | null>();

/**
 * The course's Repaso data, or null when it has none. A `RepasoData` is returned as it is. A
 * raw JSON object (what a catalog that has not parsed its file yet gives) is parsed once
 * per object, and gives null when it is not a readable file. Anything else gives null.
 */
export function repasoDataOf(course: CourseCatalog): RepasoData | null {
  if (!('repaso' in course)) return null;
  const raw = (course as { readonly repaso: unknown }).repaso;
  if (raw instanceof RepasoData) return raw;
  if (typeof raw !== 'object' || raw === null) return null;
  const cached = parsedRepasoCache.get(raw);
  if (cached !== undefined) return cached;
  let parsed: RepasoData | null;
  try {
    parsed = parseRepasoData(raw);
  } catch {
    parsed = null;
  }
  parsedRepasoCache.set(raw, parsed);
  return parsed;
}

// repaso.dart: repasoServing
/**
 * What Repaso may serve this learner now, or null when the course has not read
 * `datos/repaso.json` (then Repaso is today's ¿Cuál?, which asks the words that have a
 * picture pair, and the counts say the same).
 */
export function repasoServing(
  course: CourseCatalog,
  progress: ProgressStore,
  options: { readonly localDayOf: LocalDayOf },
): RepasoServing | null {
  const data = repasoDataOf(course);
  if (data === null) return null;
  return new RepasoServing({
    data,
    progress,
    pairs: course.pairs,
    language: courseLanguage(course),
    localDayOf: options.localDayOf,
  });
}
