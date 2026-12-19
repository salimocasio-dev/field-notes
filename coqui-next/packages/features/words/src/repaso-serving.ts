import {
  addedWordKey,
  addedWordsOf,
  courseLanguage,
  deduplicateAddedWords,
  normalizeForLanguage,
  SPANISH,
  type AddedWord,
  type CourseCatalog,
  type Language,
  type PhoneVoice,
  type ProgressStore,
  type ReviewPair,
  type SkillRecord,
  type WordRecord,
} from '@coqui/contracts';
import {
  jsonInt,
  jsonMap,
  jsonStrings,
  optionalString,
  readProperty,
  requireArray,
  requireRecord,
  requireString,
} from './json-helpers.ts';
import {
  WordPictureIndex,
  wordPictureHasPicture,
  wordPictureIndexOf,
} from './word-pictures.ts';

export const REPASO_GAMES = ['cual', 'meaning', 'hear', 'match', 'say', 'build'] as const;
export type RepasoGame = (typeof REPASO_GAMES)[number];

export function needsMeaningRepasoGame(game: RepasoGame): boolean {
  return game === 'meaning';
}

export function isScoredRepasoGame(game: RepasoGame): boolean {
  return game === 'cual' || game === 'meaning' || game === 'hear';
}

export type RepasoScoring = 'cual' | 'queOyes' | 'none';

function parseScoring(value: unknown): RepasoScoring {
  if (value === 'cual') return 'cual';
  if (value === 'que_oyes') return 'queOyes';
  return 'none';
}

export interface RepasoSentence {
  readonly clip: string;
  readonly story: string;
  readonly text: string;
  readonly tokens: readonly string[];
  readonly forbidden: readonly string[];
  readonly picture: string | null;
  readonly forHearing: boolean;
  readonly forBuilding: boolean;
}

export function parseRepasoSentence(json: unknown): RepasoSentence {
  const record = requireRecord(json, 'RepasoSentence');
  return Object.freeze({
    clip: requireString(record['clip'], 'RepasoSentence.clip'),
    story: requireString(record['cuento'], 'RepasoSentence.cuento'),
    text: requireString(record['text'], 'RepasoSentence.text'),
    tokens: Object.freeze(jsonStrings(record['tokens'])),
    forbidden: Object.freeze(jsonStrings(record['prohibidas'])),
    picture: optionalString(record['img'], 'RepasoSentence.img'),
    forHearing: record['oyes'] === true,
    forBuilding: record['arma'] === true,
  });
}

export interface RepasoPairLine {
  readonly clip: string;
  readonly text: string;
  readonly story: string | null;
}

export function parseRepasoPairLine(json: unknown): RepasoPairLine {
  const record = requireRecord(json, 'RepasoPairLine');
  return Object.freeze({
    clip: requireString(record['clip'], 'RepasoPairLine.clip'),
    text: requireString(record['text'], 'RepasoPairLine.text'),
    story: optionalString(record['cuento'], 'RepasoPairLine.cuento'),
  });
}

export interface RepasoWhere {
  readonly sentence: number;
  readonly others: readonly string[];
}

export function parseRepasoWhere(json: unknown): RepasoWhere {
  const record = requireRecord(json, 'RepasoWhere');
  return Object.freeze({
    sentence: jsonInt(record['frase']),
    others: Object.freeze(jsonStrings(record['otras'])),
  });
}

export interface RepasoSay {
  readonly clip: string;
  readonly story: string;
  readonly text: string;
  readonly forms: readonly string[];
  readonly before: string;
  readonly picture: string | null;
}

export function parseRepasoSay(json: unknown): RepasoSay {
  const record = requireRecord(json, 'RepasoSay');
  return Object.freeze({
    clip: requireString(record['clip'], 'RepasoSay.clip'),
    story: requireString(record['cuento'], 'RepasoSay.cuento'),
    text: requireString(record['text'], 'RepasoSay.text'),
    forms: Object.freeze(jsonStrings(record['formas'])),
    before: requireString(record['antes'], 'RepasoSay.antes'),
    picture: optionalString(record['img'], 'RepasoSay.img'),
  });
}

export interface RepasoWord {
  readonly word: string;
  readonly place: string;
  readonly scoring: RepasoScoring;
  readonly solo: string | null;
  readonly meaning: string | null;
  readonly apart: readonly string[];
  readonly meaningApart: readonly string[];
  readonly pairLines: readonly RepasoPairLine[];
  readonly sentences: readonly number[];
  readonly where: readonly RepasoWhere[];
  readonly say: readonly RepasoSay[];
}

export function parseRepasoWord(json: unknown): RepasoWord {
  const record = requireRecord(json, 'RepasoWord');
  const rawPairLines = record['cual'] == null ? [] : requireArray(record['cual'], 'RepasoWord.cual');
  const rawSentences =
    record['frases'] == null ? [] : requireArray(record['frases'], 'RepasoWord.frases');
  const rawWhere = record['donde'] == null ? [] : requireArray(record['donde'], 'RepasoWord.donde');
  const rawSay = record['dilo'] == null ? [] : requireArray(record['dilo'], 'RepasoWord.dilo');

  return Object.freeze({
    word: requireString(record['w'], 'RepasoWord.w'),
    place: requireString(record['lugar'], 'RepasoWord.lugar'),
    scoring: parseScoring(record['puntua']),
    solo: optionalString(record['solo'], 'RepasoWord.solo'),
    meaning: optionalString(record['en'], 'RepasoWord.en'),
    apart: Object.freeze(jsonStrings(record['no_juntas'])),
    meaningApart: Object.freeze(jsonStrings(record['no_juntas_en'])),
    pairLines: Object.freeze(rawPairLines.map((item) => parseRepasoPairLine(jsonMap(item)))),
    sentences: Object.freeze(rawSentences.map((item) => jsonInt(item))),
    where: Object.freeze(rawWhere.map((item) => parseRepasoWhere(jsonMap(item)))),
    say: Object.freeze(rawSay.map((item) => parseRepasoSay(jsonMap(item)))),
  });
}

export class RepasoData {
  static readonly version = 1;

  readonly sentences: readonly RepasoSentence[];
  readonly words: readonly RepasoWord[];
  private readonly byWord: ReadonlyMap<string, RepasoWord>;

  constructor(sentences: readonly RepasoSentence[], words: readonly RepasoWord[]) {
    this.sentences = Object.freeze([...sentences]);
    this.words = Object.freeze([...words]);
    this.byWord = new Map(this.words.map((entry) => [entry.word, entry]));
  }

  word(w: string): RepasoWord | null {
    return this.byWord.get(w) ?? null;
  }
}

export function parseRepasoData(json: unknown): RepasoData {
  const record = requireRecord(json, 'RepasoData');
  if (record['v'] !== RepasoData.version) {
    throw new TypeError(
      `repaso.json: version ${String(record['v'])}, not ${String(RepasoData.version)}`,
    );
  }
  const sentences = requireArray(record['frases'], 'RepasoData.frases').map((item) =>
    parseRepasoSentence(jsonMap(item)),
  );
  const words = requireArray(record['palabras'], 'RepasoData.palabras').map((item) =>
    parseRepasoWord(jsonMap(item)),
  );
  for (const word of words) {
    const refs = [...word.sentences, ...word.where.map((item) => item.sentence)];
    for (const index of refs) {
      if (index < 0 || index >= sentences.length) {
        throw new TypeError(
          `repaso.json: ${word.word} names sentence ${String(index)} of ${String(sentences.length)}`,
        );
      }
    }
  }
  return new RepasoData(sentences, words);
}

export interface RepasoCatalog {
  readonly repaso: RepasoData | null;
}

export function repasoStoryFinished(progress: ProgressStore, id: string): boolean {
  const story = progress.story(id);
  if (story !== null) {
    const presumed = story.presunto !== null && story.presunto !== 0 ? 1 : 0;
    if (story.n > presumed) return true;
  }
  const oidos = progress.raw['oidos'];
  if (typeof oidos === 'object' && oidos !== null && !Array.isArray(oidos)) {
    const value = (oidos as Readonly<Record<string, unknown>>)[id];
    if (typeof value === 'number' && Number.isFinite(value) && value > 0) return true;
  }
  return false;
}

export function repasoTokens(s: string, language: Language = SPANISH): string[] {
  return normalizeForLanguage(language, s)
    .trim()
    .split(' ')
    .filter((token) => token.length > 0);
}

function sameLocalDateMs(aMs: number, bMs: number): boolean {
  if (!Number.isFinite(aMs) || !Number.isFinite(bMs)) return false;
  const a = new Date(Math.trunc(aMs));
  const b = new Date(Math.trunc(bMs));
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

function isEarDueLaterToday(ear: SkillRecord, nowMs: number): boolean {
  return (
    ear.etapa > 0 &&
    ear.due !== 0 &&
    Number.isFinite(ear.due) &&
    !(ear.aparcada > nowMs) &&
    ear.due > nowMs &&
    sameLocalDateMs(ear.due, nowMs)
  );
}

export class RepasoServing {
  readonly data: RepasoData;
  readonly progress: ProgressStore;
  readonly language: Language;
  readonly wordPictures: WordPictureIndex;
  readonly phoneVoice: boolean;
  readonly addedWords: readonly AddedWord[];
  readonly met: readonly RepasoWord[];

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
    readonly wordPictures?: WordPictureIndex | null;
    readonly phoneVoice?: boolean;
  }) {
    this.data = options.data;
    this.progress = options.progress;
    this.language = options.language ?? SPANISH;
    this.wordPictures = options.wordPictures ?? WordPictureIndex.empty;
    this.phoneVoice = options.phoneVoice ?? false;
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

  hasPicture(word: RepasoWord): boolean {
    const entry = this.wordPictures.entryFor(word.word);
    return entry !== null && wordPictureHasPicture(entry);
  }

  private finishedPairLines(word: RepasoWord): readonly RepasoPairLine[] {
    if (!this.hasPair(word)) return [];
    return word.pairLines.filter((line) => this.finished(line.story));
  }

  cualLines(word: RepasoWord): readonly RepasoPairLine[] {
    if (!this.hasPicture(word)) return [];
    return this.finishedPairLines(word);
  }

  pairHearingFallbacks(word: RepasoWord): readonly RepasoPairLine[] {
    const out: RepasoPairLine[] = [];
    for (const line of this.finishedPairLines(word)) {
      const lineTokens = this.tokensOf(line.text);
      const lineTokenSet = new Set(lineTokens);
      const forbidden: string[] = [];
      for (const candidate of this.data.words) {
        const folded = this.tokensOf(candidate.word);
        if (folded.length > 0 && folded.every((token) => lineTokenSet.has(token))) {
          forbidden.push(candidate.word);
        }
      }
      const cue: RepasoSentence = {
        clip: line.clip,
        story: line.story ?? '',
        text: line.text,
        tokens: lineTokens,
        forbidden,
        picture: null,
        forHearing: true,
        forBuilding: false,
      };
      if (this.hasFairTilePair(this.wrongTileChoicesFromPool(word, cue, this.data.words))) {
        out.push(line);
      }
    }
    return out;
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
    if (this.pairHearingFallbacks(word).length > 0) return true;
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
      const cual = this.cualLines(cw);
      if (cual.length > 0) games.push('cual');
      if (
        this.canServeMeaning(cw) ||
        (this.addedByKey.has(addedWordKey(cw.word)) &&
          this.canServeCourseMeaningWithFallback(cw))
      ) {
        games.push('meaning');
      }
      if (
        this.hearSentences(cw).length > 0 ||
        (cual.length === 0 && this.pairHearingFallbacks(cw).length > 0)
      ) {
        games.push('hear');
      }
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
      aw.meaning.trim() !== '' &&
      aw.word.trim().toLowerCase() !== aw.meaning.trim().toLowerCase()
    ) {
      games.push('meaning');
    }
    if (this.phoneVoice) {
      games.push('hear', 'match', 'say');
      if (aw.sentence !== null && aw.sentence.trim() !== '' && this.tokensOf(aw.sentence).length >= 2) {
        games.push('build');
      }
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
    if (target.meaning === null || target.meaning.trim() === '') return [];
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
        if (!seen.has(key) && isEarDueLaterToday(record.ear, atMs) && this.canServe(record.w)) {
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
        if (addedWordKey(record.w) === targetKey && isEarDueLaterToday(record.ear, atMs)) {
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
    return this.wrongTileChoicesFromPool(target, sentence, this.met, options.singleWords ?? false);
  }

  private wrongTileChoicesFromPool(
    target: RepasoWord,
    sentence: RepasoSentence,
    pool: readonly RepasoWord[],
    singleWords = false,
  ): readonly RepasoWord[] {
    const inSentence = this.wordsIn(sentence);
    const banned = new Set<string>([target.word, ...target.apart, ...sentence.forbidden]);
    for (const forbiddenWord of sentence.forbidden) {
      const entry = this.data.word(forbiddenWord);
      if (entry !== null) {
        for (const apartWord of entry.apart) banned.add(apartWord);
      }
    }
    return pool.filter(
      (candidate) =>
        !banned.has(candidate.word) &&
        !candidate.apart.includes(target.word) &&
        !this.tokensOf(candidate.word).some((token) => inSentence.has(token)) &&
        (!singleWords || this.tokensOf(candidate.word).length === 1),
    );
  }

  private hasFairTilePair(choices: readonly RepasoWord[]): boolean {
    for (let i = 0; i < choices.length; i += 1) {
      const a = choices[i];
      if (a === undefined) continue;
      for (let j = i + 1; j < choices.length; j += 1) {
        const b = choices[j];
        if (
          b !== undefined &&
          a.word !== b.word &&
          !a.apart.includes(b.word) &&
          !b.apart.includes(a.word)
        ) {
          return true;
        }
      }
    }
    return false;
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

export function repasoDataFromCatalog(course: CourseCatalog): RepasoData | null {
  const raw = readProperty(course, 'repaso');
  if (raw == null) return null;
  if (raw instanceof RepasoData) return raw;
  if (typeof raw !== 'object') return null;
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

export function repasoServingFromCatalog(
  course: CourseCatalog,
  progress: ProgressStore,
  phoneVoice?: PhoneVoice | null,
): RepasoServing | null {
  const data = repasoDataFromCatalog(course);
  if (data === null) return null;
  const language = courseLanguage(course);
  let canSpeak = false;
  if (phoneVoice !== undefined && phoneVoice !== null) {
    try {
      canSpeak = phoneVoice.canSpeak(language.recognitionLocale);
    } catch {
      canSpeak = false;
    }
  }
  return new RepasoServing({
    data,
    progress,
    pairs: course.pairs,
    language,
    wordPictures: wordPictureIndexOf(course),
    phoneVoice: canSpeak,
  });
}
