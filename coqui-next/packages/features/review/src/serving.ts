import {
  addedWordKey,
  addedWordsOf,
  languageTokens,
  type AddedWord,
  type Language,
  type ProgressStore,
  type ReviewPair,
  type SkillRecord,
  type WordRecord,
} from '@coqui/contracts';
import {
  courseWordIndex,
  fields,
  findWord,
  folded,
  type ReviewData,
  type ReviewLine,
  type ReviewSentence,
  type ReviewWord,
  type WordPicture,
} from './data';
import { firstPair, type ReviewTarget } from './items';

const DAY_MS = 86_400_000;

export function sameLocalDay(a: number, b: number): boolean {
  const first = new Date(a);
  const second = new Date(b);
  return first.getFullYear() === second.getFullYear() &&
    first.getMonth() === second.getMonth() && first.getDate() === second.getDate();
}

export function reviewRecord(progress: ProgressStore, key: string): WordRecord | null {
  const exact = progress.word(key);
  if (exact) return exact;
  for (const record of progress.words) {
    if (record.w === key) return record;
  }
  return null;
}

export function dueLaterToday(ear: SkillRecord, now: number): boolean {
  return ear.etapa > 0 && ear.due > now && !(ear.aparcada > now) && sameLocalDay(ear.due, now);
}

export function dueDays(ear: SkillRecord | undefined, now: number): number | null {
  if (!ear) return null;
  const due = ear.aparcada > now ? Math.max(ear.aparcada, ear.due || 0) : ear.due;
  if (!due || !Number.isFinite(due)) return null;
  return due <= now || sameLocalDay(due, now) ? 0 : Math.max(1, Math.round((due - now) / DAY_MS));
}

export function lastWasMiss(ear: SkillRecord): boolean {
  return ear.fallos > 0 || (ear.aparcada !== 0 && ear.aparcada === ear.ultima + 7 * DAY_MS) ||
    (ear.aparcada === 0 && ear.marca === 1 && ear.due === ear.ultima + 600_000);
}

export function storyFinished(progress: ProgressStore, story: string | null): boolean {
  if (story === null) return true;
  const record = progress.story(story);
  if (record && record.n > (record.presunto ? 1 : 0)) return true;
  const count = fields(progress.raw['oidos'])?.[story];
  return typeof count === 'number' && count > 0;
}

function apart(a: ReviewWord, b: ReviewWord): boolean {
  return a.word === b.word || a.apart.includes(b.word) || b.apart.includes(a.word);
}

const meaningKey = (word: ReviewWord) => word.meaning?.toLowerCase();

export function meaningFair(a: ReviewWord, b: ReviewWord): boolean {
  const meaning = meaningKey(a);
  return Boolean(meaning && b.meaning && meaning !== meaningKey(b)) &&
    !apart(a, b) && !a.meaningApart.includes(b.word) && !b.meaningApart.includes(a.word);
}

export interface ServingOptions {
  readonly data: ReviewData;
  readonly pairs: readonly ReviewPair[];
  readonly pictures: ReadonlyMap<string, WordPicture>;
  readonly progress: ProgressStore;
  readonly language: Language;
  readonly phoneVoice: boolean;
}

interface OwnWord {
  readonly word: ReviewWord;
  readonly alone: ReviewSentence;
  readonly kept: ReviewSentence | null;
}

export interface Candidate {
  readonly word: ReviewWord;
  readonly target: ReviewTarget;
}

export class ReviewServing {
  readonly #exact: ReadonlyMap<string, ReviewWord>;
  readonly #courseIndex: ReadonlyMap<string, ReviewWord>;
  readonly #pairWords: ReadonlySet<string>;
  readonly #added = new Map<string, AddedWord>();
  readonly #own = new Map<string, OwnWord>();
  readonly #records = new Map<string, string>();
  readonly #finished = new Map<string, boolean>();
  readonly #folded = new Map<string, readonly string[]>();
  readonly #inSentence = new WeakMap<ReviewSentence, ReadonlySet<string>>();
  readonly #cues = new WeakMap<ReviewLine, ReviewSentence>();
  readonly met: readonly ReviewWord[];

  constructor(readonly options: ServingOptions) {
    this.#exact = new Map(options.data.words.map((word) => [word.word, word]));
    this.#courseIndex = courseWordIndex(options.data.words);
    this.#pairWords = new Set(options.pairs.map((pair) => pair.word));
    for (const record of options.progress.words) {
      const key = addedWordKey(record.w);
      if (!this.#records.has(key)) this.#records.set(key, record.w);
    }
    for (const entry of addedWordsOf(options.progress)) {
      const key = addedWordKey(entry.word);
      if (this.#added.has(key)) continue;
      this.#added.set(key, entry);
      if (!this.courseWord(entry.word)) this.#own.set(entry.word, this.#makeOwn(entry));
    }
    this.met = options.data.words.filter((word) =>
      options.progress.word(word.word) !== null || this.#added.has(addedWordKey(word.word)));
  }

  courseWord(text: string): ReviewWord | undefined {
    return this.#exact.get(text) ?? this.#courseIndex.get(addedWordKey(text));
  }

  resolve(text: string, preserveKey = false): Candidate | null {
    const key = addedWordKey(text);
    const added = this.#added.get(key);
    const own = added ? this.#own.get(added.word) : undefined;
    const word = this.courseWord(text) ?? own?.word;
    if (!word) return null;
    const progress = this.options.progress;
    const recordKey = preserveKey ? text :
      (progress.word(word.word)?.w ?? this.#records.get(key) ?? word.word);
    return {
      word,
      target: { word: word.word, recordKey, own: Boolean(own), added: Boolean(added), meaning: word.meaning },
    };
  }

  own(word: ReviewWord): OwnWord | undefined {
    return this.#own.get(word.word);
  }

  #makeOwn(added: AddedWord): OwnWord {
    const word: ReviewWord = {
      word: added.word, place: '', scoring: 'que_oyes', solo: `voz:${added.word}`, meaning: added.meaning,
      apart: [], meaningApart: [], pairLines: [], sentences: [], where: [], say: [],
    };
    const alone = this.#voiceSentence(added.word, true, false);
    const text = added.sentence;
    if (!text) return { word, alone, kept: null };
    const { language } = this.options;
    const tokens = languageTokens(language, text);
    const canHear = tokens.length >= 2 && tokens.length <= 8 && findWord(language, text, added.word) !== null;
    const canBuild = tokens.length >= 3 && tokens.length <= 6 &&
      new Set(tokens.map((token) => token.text.toLowerCase())).size === tokens.length;
    return { word, alone, kept: this.#voiceSentence(text, canHear, canBuild) };
  }

  #voiceSentence(text: string, forHearing: boolean, forBuilding: boolean): ReviewSentence {
    return this.#sentence({ clip: `voz:${text}`, story: null, text }, forHearing, forBuilding);
  }

  #sentence(line: ReviewLine, forHearing: boolean, forBuilding: boolean): ReviewSentence {
    const { language, data } = this.options;
    return {
      ...line,
      tokens: languageTokens(language, line.text).map((token) => token.text.toLowerCase()),
      forbidden: data.words.filter((word) => findWord(language, line.text, word.word) !== null).map((word) => word.word),
      forHearing, forBuilding, picture: null,
    };
  }

  #cue(line: ReviewLine): ReviewSentence {
    const cached = this.#cues.get(line);
    if (cached) return cached;
    const cue = this.#sentence(line, true, false);
    this.#cues.set(line, cue);
    return cue;
  }

  #tokens(text: string): readonly string[] {
    const cached = this.#folded.get(text);
    if (cached) return cached;
    const tokens = folded(this.options.language, text);
    this.#folded.set(text, tokens);
    return tokens;
  }

  finished(story: string | null): boolean {
    if (story === null) return true;
    const cached = this.#finished.get(story);
    if (cached !== undefined) return cached;
    const finished = storyFinished(this.options.progress, story);
    this.#finished.set(story, finished);
    return finished;
  }

  picture(word: string): string | null {
    return this.options.pictures.get(word)?.yes ?? null;
  }

  picturePairs(word: ReviewWord, line: ReviewLine): readonly [string, string][] {
    const asset = this.options.pictures.get(word.word);
    if (!asset) return [];
    if (asset.no) return [[asset.yes, asset.no]];
    const cue = this.#cue(line);
    const pairs: [string, string][] = [];
    const seen = new Set([asset.yes]);
    for (const other of this.wrongTiles(word, cue, this.options.data.words)) {
      const no = this.picture(other.word);
      if (!no || seen.has(no) || other.apart.some((value) => cue.forbidden.includes(value)) ||
        word.meaningApart.includes(other.word) || other.meaningApart.includes(word.word) ||
        (word.meaning && meaningKey(other) === meaningKey(word))) continue;
      pairs.push([asset.yes, no]);
      seen.add(no);
    }
    return pairs;
  }

  #pairLines(word: ReviewWord): readonly ReviewLine[] {
    return this.#pairWords.has(word.word) ? word.pairLines.filter((line) => this.finished(line.story)) : [];
  }

  cualLines(word: ReviewWord): readonly ReviewLine[] {
    return this.#pairLines(word).filter((line) => this.picturePairs(word, line).length > 0);
  }

  sentences(word: ReviewWord): readonly ReviewSentence[] {
    return word.sentences.flatMap((index) => {
      const sentence = this.options.data.sentences[index];
      return sentence && this.finished(sentence.story) ? [sentence] : [];
    });
  }

  hearLines(word: ReviewWord): readonly ReviewSentence[] {
    const own = this.own(word);
    const anyFairPair = (sentence: ReviewSentence) =>
      this.tilePair(word, sentence) ?? this.tilePair(word, sentence, this.options.data.words);
    if (own) {
      if (!this.options.phoneVoice) return [];
      if (own.kept?.forHearing && anyFairPair(own.kept)) return [own.kept];
      return anyFairPair(own.alone) ? [own.alone] : [];
    }
    const native = this.sentences(word).filter((sentence) =>
      sentence.forHearing && this.wrongTiles(word, sentence).length >= 2 && anyFairPair(sentence));
    if (native.length > 0 || this.cualLines(word).length > 0) return native;
    return this.pairHearingFallbacks(word);
  }

  pairHearingFallbacks(word: ReviewWord): readonly ReviewSentence[] {
    return this.#pairLines(word).map((line) => this.#cue(line))
      .filter((cue) => this.tilePair(word, cue, this.options.data.words) !== null);
  }

  meaningPool(word: ReviewWord): readonly ReviewWord[] {
    if (!word.meaning || !word.solo) return [];
    const own = this.own(word);
    if (!own && word.word.toLowerCase() === meaningKey(word)) {
      const pictured = (a: ReviewWord, b: ReviewWord) =>
        Boolean(this.picture(a.word) && this.picture(b.word) && this.picture(a.word) !== this.picture(b.word)) &&
        meaningFair(a, b);
      if (!firstPair(this.met.filter((candidate) => pictured(word, candidate)), pictured)) return [];
    }
    const met = this.met.filter((candidate) => meaningFair(word, candidate));
    const added = this.#added.has(addedWordKey(word.word));
    const pool = added && !firstPair(met, meaningFair)
      ? [...met, ...this.options.data.words.filter((candidate) => meaningFair(word, candidate) && !met.includes(candidate))]
      : met;
    if (!own) return pool;
    if (word.word.toLowerCase() === meaningKey(word)) return [];
    const typed = new Set(word.meaning.toLowerCase().split(/[^a-z0-9]+/u).filter(Boolean));
    const unlike = pool.filter((candidate) =>
      !candidate.meaning?.toLowerCase().split(/[^a-z0-9]+/u).some((value) => typed.has(value)));
    return firstPair(unlike, meaningFair) ? unlike : pool;
  }

  #sentenceWords(sentence: ReviewSentence): ReadonlySet<string> {
    const cached = this.#inSentence.get(sentence);
    if (cached) return cached;
    const result = new Set([...this.#tokens(sentence.text), ...sentence.tokens.flatMap((token) => this.#tokens(token))]);
    this.#inSentence.set(sentence, result);
    return result;
  }

  wrongTiles(
    target: ReviewWord,
    sentence: ReviewSentence,
    pool = this.met,
    singleWords = false,
  ): ReviewWord[] {
    const words = this.#sentenceWords(sentence);
    const banned = new Set(sentence.forbidden);
    for (const word of sentence.forbidden) {
      for (const other of this.#exact.get(word)?.apart ?? []) banned.add(other);
    }
    return pool.filter((candidate) => {
      const tokens = this.#tokens(candidate.word);
      return !apart(target, candidate) && !banned.has(candidate.word) &&
        !tokens.some((token) => words.has(token)) && (!singleWords || tokens.length === 1);
    });
  }

  tilePair(word: ReviewWord, sentence: ReviewSentence, pool = this.met): readonly [ReviewWord, ReviewWord] | null {
    return firstPair(this.wrongTiles(word, sentence, pool), tilesFair);
  }

  dueRecords(now: number): string[] {
    const { progress } = this.options;
    const due = progress.due('ear', now);
    const later = [...progress.words].filter(({ ear }) => dueLaterToday(ear, now))
      .sort((a, b) => a.ear.due - b.ear.due).map(({ w }) => w);
    return [...due, ...later];
  }
}

export function tilesFair(a: ReviewWord, b: ReviewWord): boolean {
  return !apart(a, b);
}
