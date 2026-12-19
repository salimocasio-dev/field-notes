import { findAddedWord, languageTokens, type Clock, type Rng } from '@coqui/contracts';
import { dedicatedPicture, findWord, type ReviewLine, type ReviewSentence, type ReviewWord } from './data';
import {
  choose, firstPair, REVIEW_CAP, REVIEW_PLAY_EVERY, shuffled, withAnswer,
  type BuildItem, type ChoiceItem, type Clip, type MatchItem, type ReviewItem, type ReviewTarget,
  type SayItem, type ScoredKind,
} from './items';
import { lastWasMiss, meaningFair, reviewRecord, ReviewServing, tilesFair, type Candidate, type ServingOptions } from './serving';

const PLAY_KINDS = ['build', 'match', 'say'] as const;

export interface ReviewPlannerOptions extends ServingOptions {
  readonly clock: Clock;
  readonly rng: Rng;
  readonly lastAsked?: ReadonlyMap<string, string>;
  readonly nextKind?: number;
}

export interface ReviewOptions {
  readonly cap?: number;
  readonly only?: readonly string[];
  readonly all?: boolean;
}

export interface ScoredEntry {
  readonly target: ReviewTarget;
  readonly item: ChoiceItem;
}

export interface ReviewPlan {
  readonly entries: readonly ScoredEntry[];
  readonly queue: readonly (ScoredEntry | 'bonus')[];
  readonly practice: boolean;
  readonly due: number;
}

function clip(id: string): Clip {
  return id.startsWith('voz:') ? { id, voice: id.slice(4) } : { id };
}

interface Games {
  readonly cual: readonly ReviewLine[];
  readonly hear: readonly ReviewSentence[];
  readonly meaning: readonly ReviewWord[];
  readonly kinds: readonly ScoredKind[];
}

/** Deterministic given the catalog, progress snapshot, clock and RNG. Only the session writes progress. */
export class ReviewPlanner {
  #serving: ReviewServing;
  readonly #used = new Set<string>();
  readonly #duePhrases = new Set<string>();
  readonly #games = new Map<ReviewWord, Games>();
  #nextKind: number;

  constructor(readonly options: ReviewPlannerOptions) {
    this.#serving = new ReviewServing(options);
    const kind = options.nextKind ?? 0;
    this.#indexDuePhrases();
    this.#nextKind = Number.isSafeInteger(kind) && kind >= 0 ? kind % PLAY_KINDS.length : 0;
  }

  get serving(): ReviewServing {
    return this.#serving;
  }

  refreshAdded(): void {
    this.#serving = new ReviewServing(this.options);
    this.#games.clear();
    this.#indexDuePhrases();
  }

  addedEntry(word: string): ScoredEntry | null {
    const candidate = this.serving.resolve(word);
    if (!candidate || !this.isDue(candidate.target)) return null;
    const item = this.#scored(candidate.word, candidate.target);
    return item ? { item, target: candidate.target } : null;
  }

  get nextKind(): number {
    return this.#nextKind;
  }

  #phrase(text: string): string {
    // Keep distinct written forms (e.g. accented and unaccented articles/pronouns).
    return languageTokens(this.options.language, text).map(({ text }) => text.toLowerCase()).join(' ');
  }

  #indexDuePhrases(): void {
    const { clock, progress } = this.options;
    const now = clock.nowMs();
    this.#duePhrases.clear();
    const due = new Set(this.serving.dueRecords(now));
    // Legacy saves can have only Ear. The typed records supply defaults for absent skills,
    // whereas querying the raw Mouth schedule assumes every row already has one.
    for (const { w, mouth, read } of progress.words) {
      if ([mouth, read].some((skill) => skill && skill.etapa > 0 && skill.due !== 0 &&
        skill.due <= now && !(skill.aparcada > now))) due.add(w);
    }
    for (const word of due) {
      const phrase = this.#phrase(word);
      if (phrase) this.#duePhrases.add(phrase);
    }
  }

  // A multiword target is a single unit. Check the surrounding words and phrases, too.
  #safeLine(word: ReviewWord, line: ReviewLine): boolean {
    const target = this.#phrase(word.word);
    const text = this.#phrase(line.text);
    if (text === target) return true;
    const context = (' ' + text + ' ').replaceAll(' ' + target + ' ', ' | ');
    for (const phrase of this.#duePhrases) {
      if (phrase !== target && context.includes(' ' + phrase + ' ')) return false;
    }
    return true;
  }

  #gamesFor(word: ReviewWord): Games {
    const cached = this.#games.get(word);
    if (cached) return cached;
    const safe = (line: ReviewLine) => this.#safeLine(word, line);
    const cual = this.serving.cualLines(word).filter(safe);
    let hear = this.serving.hearLines(word).filter(safe);
    if (!hear.length && !cual.length) {
      const own = this.serving.own(word);
      if (own && this.options.phoneVoice && this.serving.tilePair(word, own.alone, this.options.data.words)) {
        hear = [own.alone];
      } else {
        hear = this.serving.pairHearingFallbacks(word).filter(safe);
      }
    }
    const meaning = this.serving.meaningPool(word);
    const canMean = firstPair(meaning, meaningFair) !== null;
    const kinds: ScoredKind[] = [];
    if (canMean && this.serving.own(word)) kinds.push('meaning');
    if (cual.length > 0) kinds.push('cual');
    if (hear.length > 0) kinds.push('hear');
    if (canMean && !this.serving.own(word)) kinds.push('meaning');
    const games = { cual, hear, meaning, kinds };
    this.#games.set(word, games);
    return games;
  }

  scoredKinds(word: string): readonly ScoredKind[] {
    const candidate = this.serving.resolve(word);
    return candidate ? this.#gamesFor(candidate.word).kinds : [];
  }

  #candidates(texts: Iterable<string>, preserveKey: boolean): Candidate[] {
    const result: Candidate[] = [];
    const seen = new Set<string>();
    for (const text of texts) {
      const candidate = this.serving.resolve(text, preserveKey);
      if (!candidate || this.#gamesFor(candidate.word).kinds.length === 0) continue;
      // Keep distinct authored course words even when their folded spellings agree.
      if (seen.has(candidate.word.word)) continue;
      seen.add(candidate.word.word);
      result.push(candidate);
    }
    return result;
  }

  plan({ cap = REVIEW_CAP, only, all = false }: ReviewOptions = {}): ReviewPlan {
    this.#used.clear();
    const { clock, progress, rng, data } = this.options;
    const due = this.#candidates(this.serving.dueRecords(clock.nowMs()), true);
    const unasked = (candidate: Candidate) => candidate.target.added &&
      (reviewRecord(progress, candidate.target.recordKey)?.ear.n ?? 0) === 0;
    const practice = due.length === 0;
    let candidates = [...due.filter(unasked), ...due.filter((value) => !unasked(value))];
    if (practice) {
      const eligible = all ? data.words.map(({ word }) => word) :
        [...progress.words].filter(({ ear }) => ear.etapa > 0).map(({ w }) => w);
      // The original app used the JavaScript comparator shuffle for practice.
      candidates = this.#candidates(eligible, !all).sort(() => rng.next() - 0.5);
    }
    if (only) {
      const ordered = [...data.words.map(({ word }) => word), ...only.filter((word) => !this.serving.courseWord(word))];
      candidates = this.#candidates(ordered.filter((word) => only.includes(word)), false);
    }
    const entries = candidates.slice(0, Math.max(0, Math.min(cap, REVIEW_CAP))).flatMap(({ word, target }) => {
      const item = this.#scored(word, target);
      return item ? [{ item, target }] : [];
    });
    const queue: (ScoredEntry | 'bonus')[] = [];
    for (const [index, entry] of entries.entries()) {
      queue.push(entry);
      if ((index + 1) % REVIEW_PLAY_EVERY === 0) queue.push('bonus');
    }
    return { entries, queue, practice, due: only ? 0 : due.length };
  }

  isDue(target: ReviewTarget): boolean {
    return this.serving.dueRecords(this.options.clock.nowMs()).includes(target.recordKey);
  }

  /** Keep the scheduled target when its picture choices cannot be loaded. */
  pictureFallback(target: ReviewTarget): ChoiceItem | null {
    const word = this.serving.courseWord(target.word);
    if (!word || word.word !== target.word) return null;
    const games = this.#gamesFor(word);
    const n = reviewRecord(this.options.progress, target.recordKey)?.ear.n ?? 0;
    const count = Math.floor(n / Math.max(1, games.kinds.length));
    const hear = this.#pickLine(word, games.hear, count);
    const hearing = hear ? this.#hear(word, hear) : null;
    if (hearing) return hearing;
    const pair = this.#pickLine(word,
      this.serving.pairHearingFallbacks(word).filter((line) => this.#safeLine(word, line)), count);
    return (pair ? this.#hear(word, pair) : null) ?? this.#meaning(word, games.meaning);
  }

  #scored(word: ReviewWord, target: ReviewTarget): ChoiceItem | null {
    const games = this.#gamesFor(word);
    const ear = reviewRecord(this.options.progress, target.recordKey)?.ear;
    const n = ear?.n ?? 0;
    const kind = ear && lastWasMiss(ear)
      ? (['cual', 'meaning', 'hear'] as const).find((value) => games.kinds.includes(value))
      : games.kinds[n % games.kinds.length];
    if (kind === 'meaning') return this.#meaning(word, games.meaning);
    const count = Math.floor(n / games.kinds.length);
    if (kind === 'cual') {
      const line = this.#pickLine(word, games.cual, count);
      return line ? this.#cual(word, line) : null;
    }
    if (kind === 'hear') {
      const line = this.#pickLine(word, games.hear, count, new Set(games.cual.map(({ clip }) => clip)));
      return line ? this.#hear(word, line) : null;
    }
    return null;
  }

  #pickLine<T extends ReviewLine>(
    word: ReviewWord, lines: readonly T[], count: number, avoid = new Set<string>(),
  ): T | undefined {
    const index = count % lines.length;
    const ordered = [...lines.slice(index), ...lines.slice(0, index)];
    const last = this.options.lastAsked?.get(word.word);
    const fresh = ordered.filter((line) => line.clip !== last);
    const unused = fresh.filter((line) => !this.#used.has(line.clip));
    return unused.find((line) => !avoid.has(line.clip)) ?? unused[0] ?? fresh[0] ?? ordered[0];
  }

  #cual(word: ReviewWord, line: ReviewLine, answer = Math.floor(this.options.rng.next() * 2)): ChoiceItem | null {
    const pairs = this.serving.picturePairs(word, line);
    const pair = pairs.length === 1 ? pairs[0] : choose(pairs, this.options.rng);
    if (!pair) return null;
    const [yes, no] = pair;
    this.#used.add(line.clip);
    return {
      kind: 'cual', word: word.word, text: line.text, clip: clip(line.clip),
      choices: withAnswer([{ label: '', picture: no }], { label: '', picture: yes }, answer), answer,
    };
  }

  #preferPlace(word: ReviewWord, choices: readonly ReviewWord[]): ReviewWord[] {
    const mixed = shuffled(choices, this.options.rng);
    return [...mixed.filter((other) => other.place === word.place), ...mixed.filter((other) => other.place !== word.place)];
  }

  #hear(word: ReviewWord, sentence: ReviewSentence): ChoiceItem | null {
    const pickWrong = (pool?: readonly ReviewWord[]) =>
      firstPair(this.#preferPlace(word, this.serving.wrongTiles(word, sentence, pool)), tilesFair);
    const wrong = pickWrong() ?? pickWrong(this.options.data.words);
    if (!wrong) return null;
    const answer = Math.floor(this.options.rng.next() * 3);
    const words = withAnswer(wrong, word, answer);
    const speakers = !this.serving.own(word) && words.every((choice) => choice.solo);
    this.#used.add(sentence.clip);
    return {
      kind: 'hear', word: word.word, text: sentence.text, clip: clip(sentence.clip),
      choices: words.map(({ word, solo }) => ({ label: word, ...(speakers && solo ? { speaker: clip(solo) } : {}) })),
      answer,
    };
  }

  #meaning(word: ReviewWord, pool: readonly ReviewWord[]): ChoiceItem | null {
    const choices = this.#preferPlace(word, pool);
    const wrong = firstPair(choices.filter((other) => other.place === word.place), meaningFair) ??
      firstPair(choices, meaningFair);
    if (!wrong || !word.solo) return null;
    const answer = Math.floor(this.options.rng.next() * 3);
    this.#used.add(word.solo);
    return {
      kind: 'meaning', word: word.word, text: word.word, clip: clip(word.solo),
      choices: withAnswer(wrong, word, answer).map(({ meaning }) => ({ label: meaning ?? '' })),
      writtenOnly: Boolean(this.serving.own(word)), answer,
    };
  }

  #alternate(entry: ScoredEntry) {
    const { item } = entry;
    const word = this.serving.courseWord(entry.target.word);
    if (!word || item.kind === 'meaning' || item.kind === 'where') return null;
    const games = this.#gamesFor(word);
    const pick = <T extends ReviewLine>(lines: readonly T[]) => {
      const index = lines.findIndex((line) => line.clip === item.clip.id) + 1;
      const candidates = [...lines.slice(index), ...lines.slice(0, index)]
        .filter((line) => line.clip !== item.clip.id && line.text.trim() !== item.text.trim());
      return candidates.find((line) => !this.#used.has(line.clip)) ?? candidates[0];
    };
    const hearLines = games.cual.length === 0
      ? [...games.hear, ...this.serving.pairHearingFallbacks(word)]
      : games.hear;
    const hear = pick(hearLines);
    const cual = pick(games.cual);
    return { word, hear, cual };
  }

  hasAlternateSentence(entry: ScoredEntry): boolean {
    const alternate = this.#alternate(entry);
    return Boolean(alternate?.hear || alternate?.cual);
  }

  returnItem(entry: ScoredEntry): ChoiceItem {
    const { item } = entry;
    const alternate = this.#alternate(entry);
    if (alternate) {
      const { word, hear, cual } = alternate;
      const newHear = () => hear ? this.#hear(word, hear) : null;
      const newCual = () => cual ? this.#cual(word, cual, item.kind === 'cual' ? 1 - item.answer : undefined) : null;
      const next = item.kind === 'cual' ? newCual() ?? newHear() : newHear() ?? newCual();
      if (next) return next;
    }
    const indexed = item.choices.map((choice, index) => ({ choice, index }));
    let order = item.kind === 'cual' ? indexed.reverse() : shuffled(indexed, this.options.rng);
    if (order.every(({ index }, at) => index === at)) order = [...order.slice(1), ...order.slice(0, 1)];
    return { ...item, choices: order.map(({ choice }) => choice), answer: order.findIndex(({ index }) => index === item.answer) };
  }

  #availableWords(targets: readonly ReviewTarget[]): Candidate[] {
    return targets.flatMap((target) => {
      const candidate = this.serving.resolve(target.word);
      return candidate ? [{ ...candidate, target }] : [];
    });
  }

  /** Where remains callable for courses with dedicated assets. It is excluded from the rotation. */
  whereItem(target: ReviewTarget, limit: 2 | 3): ChoiceItem | null {
    const candidate = this.serving.resolve(target.word);
    if (!candidate) return null;
    for (const location of candidate.word.where) {
      const sentence = this.options.data.sentences[location.sentence];
      if (!sentence || !this.serving.finished(sentence.story)) continue;
      const yes = dedicatedPicture(sentence.picture);
      if (!yes) continue;
      const others = [...new Set(location.others.map(dedicatedPicture))]
        .filter((value): value is string => value !== null && value !== yes).slice(0, limit - 1);
      if (others.length === 0) continue;
      const choices = shuffled([yes, ...others], this.options.rng);
      return {
        kind: 'where', word: target.word, text: sentence.text, clip: clip(sentence.clip),
        choices: choices.map((picture) => ({ label: '', picture })), answer: choices.indexOf(yes),
      };
    }
    return null;
  }

  playItem(targets: readonly ReviewTarget[], canSay: boolean): ReviewItem | null {
    const words = this.#availableWords(targets);
    for (let offset = 0; offset < PLAY_KINDS.length; offset++) {
      const index = (this.#nextKind + offset) % PLAY_KINDS.length;
      const kind = PLAY_KINDS[index];
      const item = kind === 'build' ? this.#build(words) :
        kind === 'match' ? this.#match(words) : canSay ? this.#say(words) : null;
      if (item) {
        this.#nextKind = (index + 1) % PLAY_KINDS.length;
        return item;
      }
    }
    return null;
  }

  #free(word: ReviewWord, mode: 'forHearing' | 'forBuilding'): readonly ReviewSentence[] {
    const own = this.serving.own(word);
    if (!own) {
      return shuffled(this.serving.sentences(word).filter((line) => line[mode] && !this.#used.has(line.clip)), this.options.rng);
    }
    if (!this.options.phoneVoice) return [];
    const kept = own.kept?.[mode] && !this.#used.has(own.kept.clip) ? [own.kept] : [];
    return mode === 'forHearing' ? [...kept, own.alone] : kept;
  }

  #build(words: readonly Candidate[]): BuildItem | null {
    for (const { word } of words) {
      for (const sentence of this.#free(word, 'forBuilding')) {
        const wrong = firstPair(this.#preferPlace(word, this.serving.wrongTiles(word, sentence, undefined, true)), tilesFair);
        if (!wrong || sentence.tokens.length === 0) continue;
        const extras = wrong.map(({ word }) =>
          languageTokens(this.options.language, word).map(({ text }) => text.toLowerCase()).join(' '));
        if (new Set(extras).size !== 2 || extras.some((extra) => sentence.tokens.includes(extra))) continue;
        let pool = shuffled([...sentence.tokens, ...extras], this.options.rng);
        if (sentence.tokens.every((token, index) => pool[index] === token)) pool = [...pool.slice(1), ...pool.slice(0, 1)];
        this.#used.add(sentence.clip);
        return { kind: 'build', word: word.word, text: sentence.text, clip: clip(sentence.clip), order: sentence.tokens, pool };
      }
    }
    return null;
  }

  #match(words: readonly Candidate[]): MatchItem | null {
    const pairs: { word: ReviewWord; sentence: ReviewSentence }[] = [];
    const fair = (a: ReviewWord, sentence: ReviewSentence, b: ReviewWord) =>
      this.serving.wrongTiles(a, sentence, [b]).length === 1;
    for (const { word } of words) {
      const sentence = this.#free(word, 'forHearing').find((line) => pairs.every((other) =>
        line.clip !== other.sentence.clip && fair(word, line, other.word) && fair(other.word, other.sentence, word)));
      if (sentence) pairs.push({ word, sentence });
      if (pairs.length === 4) {
        for (const { sentence } of pairs) this.#used.add(sentence.clip);
        let order = shuffled([0, 1, 2, 3], this.options.rng);
        if (order.join('') === '0123') order = [1, 2, 3, 0];
        return {
          kind: 'match', words: pairs.map(({ word }) => word.word),
          clips: pairs.map(({ sentence }) => clip(sentence.clip)), order,
        };
      }
    }
    return null;
  }

  #say(words: readonly Candidate[]): SayItem | null {
    const { progress, language, phoneVoice, rng } = this.options;
    if (progress.setting('habla') === 0) return null;
    for (const { word, target } of words) {
      if (!progress.openForSpeaking(target.recordKey)) continue;
      const own = this.serving.own(word);
      if (own) {
        if (!phoneVoice) continue;
        const kept = own.kept && this.#safeLine(word, own.kept) && !this.#used.has(own.kept.clip) &&
          findWord(language, own.kept.text, word.word) ? own.kept : null;
        const sentence = kept ?? own.alone;
        this.#used.add(sentence.clip);
        return {
          kind: 'say', word: word.word, text: sentence.text, clip: clip(sentence.clip), wordAlone: kept === null,
          line: { ...sentence, forms: [word.word], before: '' },
        };
      }
      const line = choose(word.say.filter((line) =>
        line.forms.length > 0 && this.#safeLine(word, line) && this.serving.finished(line.story) && !this.#used.has(line.clip)), rng);
      if (!line) continue;
      this.#used.add(line.clip);
      return { kind: 'say', word: word.word, text: line.text, clip: clip(line.clip), line, wordAlone: false };
    }
    return null;
  }

  example(target: ReviewTarget): { readonly clip: Clip; readonly text: string } | null {
    const candidate = this.serving.resolve(target.word);
    if (!candidate) return null;
    const { word } = candidate;
    const own = this.serving.own(word);
    const full = (line: ReviewLine) => line.text.trim() !== '' && line.text.trim() !== word.word.trim();
    const finished = this.serving.sentences(word).filter(full);
    const pools = [
      finished.filter((line) => line.forHearing), finished,
      word.pairLines.filter((line) => full(line) && this.serving.finished(line.story)),
      word.say.filter((line) => full(line) && this.serving.finished(line.story)),
    ];
    const pool = pools.find((lines) => lines.length > 0) ?? [];
    const n = reviewRecord(this.options.progress, target.recordKey)?.ear.n ?? 0;
    const line = own ? (own.kept && full(own.kept) ? own.kept : null) : pool[n % pool.length];
    return line ? { clip: clip(line.clip), text: line.text } : null;
  }

  removed(target: ReviewTarget): boolean {
    return target.own && findAddedWord(this.options.progress, target.word) === null;
  }
}
