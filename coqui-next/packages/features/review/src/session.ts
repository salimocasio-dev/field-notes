import {
  addedWordKey, addedWordsOf, supportsStreakDay,
  type ClipPlayer, type Clock, type Haptics, type KeyValueStore, type PhoneVoice,
  type SpeechListener, type SpeechResult, type SpeechTurn,
} from '@coqui/contracts';
import { DEFAULT_MIN_SPEECH_CONFIDENCE } from '@coqui/world';
import { dedicatedPicture, folded, heardRight } from './data';
import {
  isChoice, REVIEW_PLAY_EVERY, REVIEW_RETURN_AFTER, REVIEW_RETURN_LIMIT, REVIEW_SILENCE_MS,
  type BuildItem, type ChoiceItem, type Clip, type MatchItem, type ReviewItem, type ReviewTarget, type SayItem,
} from './items';
import { ReviewMedia, settledWithin } from './media';
import { ReviewMemory } from './memory';
import { ReviewPlanner, type ReviewOptions, type ReviewPlan, type ReviewPlannerOptions, type ScoredEntry } from './planner';
import { dueDays, reviewRecord } from './serving';

const MEDIA_LIMIT_MS = 8_000;
const SPEECH_LIMIT_MS = 6_000;
const cancelled = (signal: AbortSignal) => signal.aborted;
const UNAVAILABLE = new Set(['not-allowed', 'service-not-allowed', 'network', 'audio-capture', 'language-not-supported']);

export interface ReviewSessionOptions extends Omit<ReviewPlannerOptions, 'phoneVoice' | 'lastAsked' | 'nextKind' | 'clock'> {
  readonly clock: Clock;
  readonly audio: ClipPlayer;
  readonly phoneVoice?: PhoneVoice;
  readonly speech?: SpeechListener;
  readonly haptics?: Haptics;
  readonly storage?: KeyValueStore;
  readonly review?: ReviewOptions;
  readonly selectBonus?: (
    planner: ReviewPlanner, targets: readonly ReviewTarget[], canSay: boolean,
  ) => ReviewItem | null;
  readonly loadPictures?: (paths: readonly string[], signal: AbortSignal) => Promise<boolean>;
}

type Phase = 'opening' | 'prompt' | 'answering' | 'correcting' | 'listening' | 'thinking' | 'reveal';
export type ReviewDash = 'pending' | 'right' | 'wrong' | 'skipped';

interface Entry {
  readonly item: ReviewItem;
  readonly scored?: ScoredEntry;
  readonly bonusTarget?: ReviewTarget;
  readonly again?: boolean;
}

export interface ReviewRound {
  readonly key: number;
  readonly item: ReviewItem;
  readonly target: ReviewTarget | null;
  readonly again: boolean;
  readonly guided: boolean;
  readonly phase: Phase;
  readonly playing: boolean;
  readonly chosen: number | null;
  readonly selected: number | null;
  readonly placed: readonly number[];
  readonly matched: readonly { readonly sound: number; readonly tile: number }[];
  readonly flash: number | null;
  readonly transcript: string;
  readonly speechResult: 'right' | 'notYet' | null;
}

export interface ReviewAnswer {
  readonly target: ReviewTarget;
  readonly ok: boolean;
  readonly ms: number;
  readonly previousStage: number;
  readonly stage: number;
  readonly item: ChoiceItem;
}

export interface ReviewSummaryRow extends ReviewAnswer {
  readonly clip: Clip;
  readonly text: string;
  readonly days: number | null;
  readonly picture: string | null;
}

export interface ReviewSnapshot {
  readonly screen: 'start' | 'play' | 'end' | 'closed';
  readonly plan: ReviewPlan;
  readonly round: ReviewRound | null;
  readonly dashes: ReadonlyMap<string, ReviewDash>;
  readonly answers: readonly ReviewAnswer[];
  readonly summary: readonly ReviewSummaryRow[];
  readonly streak: number;
  readonly muted: boolean;
  readonly allHaveAlternates: boolean;
}

const blankPlan: ReviewPlan = { entries: [], queue: [], practice: false, due: 0 };

function normalizeTarget(target: ReviewTarget): string {
  return addedWordKey(target.word);
}

/** Event-driven Repaso. The renderer reads snapshots and sends actual learner actions. */
export class ReviewSession {
  readonly #listeners = new Set<() => void>();
  readonly #memory: ReviewMemory;
  readonly #media: ReviewMedia;
  readonly #life = new AbortController();
  #itemLife: AbortController | null = null;
  #unsubscribe: (() => void) | null = null;
  #queue: (Entry | 'bonus')[] = [];
  #current: Entry | null = null;
  #planner: ReviewPlanner;
  #keys: ReadonlySet<string>;
  #startedAt: number | null = null;
  #position = 0;
  #roundKey = 0;
  #returns = 0;
  #promptEndedAt = 0;
  #heardPrompt = false;
  #autoReplay = false;
  #quietTimer: ReturnType<typeof setTimeout> | null = null;
  #flashTimer: ReturnType<typeof setTimeout> | null = null;
  #soundRequest = 0;
  #speechTurn: SpeechTurn | null = null;
  #speechAvailable = false;
  #sayOff = false;
  #attempts = 0;
  #clearWrong = 0;
  #snapshot: ReviewSnapshot = {
    screen: 'start', plan: blankPlan, round: null, dashes: new Map(), answers: [], summary: [],
    streak: 0, muted: false, allHaveAlternates: false,
  };

  constructor(private readonly options: ReviewSessionOptions) {
    const { audio, phoneVoice, storage, language } = options;
    this.#memory = new ReviewMemory(storage, language.code);
    this.#media = new ReviewMedia(audio, phoneVoice, language.recognitionLocale);
    this.#planner = this.#makePlanner(this.#memory.nextKind);
    this.#keys = this.#addedKeys();
    this.#snapshot = { ...this.#snapshot, muted: audio.muted };
    this.#prepare();
  }

  getSnapshot = (): ReviewSnapshot => this.#snapshot;

  subscribe = (listener: () => void): (() => void) => {
    this.#listeners.add(listener);
    this.#unsubscribe ??= this.options.progress.changes.subscribe(() => { this.#addedChanged(); });
    return () => this.#listeners.delete(listener);
  };

  #publish(change: Partial<ReviewSnapshot>): void {
    this.#snapshot = { ...this.#snapshot, ...change };
    for (const listener of this.#listeners) listener();
  }

  #setRound(change: Partial<ReviewRound>): void {
    if (this.#snapshot.round) this.#publish({ round: { ...this.#snapshot.round, ...change } });
  }

  #makePlanner(nextKind: number): ReviewPlanner {
    const { phoneVoice, language } = this.options;
    return new ReviewPlanner({
      ...this.options, phoneVoice: phoneVoice?.canSpeak(language.recognitionLocale) ?? false,
      lastAsked: this.#memory.lastAsked, nextKind,
    });
  }

  #prepare(): void {
    const plan = this.#planner.plan(this.options.review);
    this.#queue = plan.queue.map((entry) => entry === 'bonus' ? entry : { item: entry.item, scored: entry });
    const dashes = new Map(plan.entries.map(({ target }) => [target.word, 'pending'] as const));
    const allHaveAlternates = plan.entries.length > 0 && plan.entries.every((entry) => this.#planner.hasAlternateSentence(entry));
    this.#publish({ plan, dashes, allHaveAlternates });
    for (const { item } of plan.entries) this.#preload(item);
  }

  #preload(item: ChoiceItem): void {
    void this.#media.ready(item.clip);
    for (const { speaker } of item.choices) {
      if (speaker) void this.#media.ready(speaker);
    }
  }

  #addedKeys(): ReadonlySet<string> {
    return new Set(addedWordsOf(this.options.progress).map(({ word }) => addedWordKey(word)));
  }

  #addedChanged(): void {
    if (this.#life.signal.aborted || this.#snapshot.screen === 'end') return;
    const keys = this.#addedKeys();
    if (keys.size === this.#keys.size && [...keys].every((key) => this.#keys.has(key))) return;
    const added = [...keys].filter((key) => !this.#keys.has(key));
    this.#keys = keys;
    if (this.#snapshot.screen === 'start') {
      this.#planner = this.#makePlanner(this.#planner.nextKind);
      this.#prepare();
      return;
    }
    this.#planner.refreshAdded();
    const { plan } = this.#snapshot;
    const activeWord = this.#current?.scored?.target.word;
    const entries = plan.entries.filter(({ target }) =>
      target.word === activeWord || !this.#planner.removed(target) || this.#snapshot.dashes.get(target.word) !== 'pending');
    this.#queue = this.#queue.filter((entry, position) =>
      position < this.#position || entry === 'bonus' || !entry.scored || !this.#planner.removed(entry.scored.target));
    const dashes = new Map(entries.map(({ target }) => [target.word, this.#snapshot.dashes.get(target.word) ?? 'pending']));
    for (const key of added) {
      if (entries.some(({ target }) => normalizeTarget(target) === key)) continue;
      const entry = this.#planner.addedEntry(key);
      if (!entry) continue;
      entries.push(entry);
      dashes.set(entry.target.word, 'pending');
      this.#queue.push({ item: entry.item, scored: entry });
      if (entries.length % REVIEW_PLAY_EVERY === 0) this.#queue.push('bonus');
      this.#preload(entry.item);
    }
    this.#publish({ plan: { ...plan, entries }, dashes });
  }

  async start(): Promise<void> {
    if (this.#snapshot.screen !== 'start') return;
    this.#addedChanged();
    if (this.#queue.length === 0) return;
    this.#unsubscribe ??= this.options.progress.changes.subscribe(() => { this.#addedChanged(); });
    this.#startedAt = this.options.clock.nowMs();
    this.options.haptics?.unlock();
    const unlocked = this.options.audio.unlock().catch(() => undefined);
    this.#publish({ screen: 'play' });
    const signal = this.#life.signal;
    const available = this.options.speech?.available() ?? Promise.resolve(false);
    this.#speechAvailable = await settledWithin(available, signal, MEDIA_LIMIT_MS, false);
    await settledWithin(unlocked, signal, MEDIA_LIMIT_MS, undefined);
    if (!signal.aborted) await this.#advance();
  }

  async #advance(): Promise<void> {
    this.#stopRound();
    if (cancelled(this.#life.signal)) return;
    while (this.#position < this.#queue.length) {
      const position = this.#position++;
      const next = this.#queue[position];
      if (!next) continue;
      let entry: Entry | null = next === 'bonus' ? this.#bonus(position) : next;
      if (entry?.scored && this.#planner.removed(entry.scored.target)) entry = null;
      if (entry && await this.#open(entry)) return;
      if (cancelled(this.#life.signal)) return;
    }
    this.#finish();
  }

  #bonus(position: number): Entry | null {
    const recent = this.#queue.slice(0, position).reverse().flatMap((entry) =>
      entry !== 'bonus' && entry.scored && !entry.again ? [entry.scored.target] : []).slice(0, REVIEW_PLAY_EVERY);
    const targets = [
      ...recent,
      ...this.#snapshot.plan.entries.map(({ target }) => target).filter((target) => !recent.includes(target)),
    ].filter((target) => !this.#planner.removed(target));
    const canSay = this.#speechAvailable && !this.#sayOff;
    const select = this.options.selectBonus;
    const item = select ? select(this.#planner, targets, canSay) : this.#planner.playItem(targets, canSay);
    if (!item) return null;
    this.#memory.rotate(this.#planner.nextKind);
    if (item.kind === 'match') return { item };
    const bonusTarget = targets.find((target) => target.word === item.word);
    return bonusTarget ? { item, bonusTarget } : { item };
  }

  async #open(entry: Entry): Promise<boolean> {
    const controller = new AbortController();
    this.#itemLife = controller;
    const { signal } = controller;
    this.#current = entry;
    this.#heardPrompt = false;
    this.#autoReplay = false;
    this.#attempts = 0;
    this.#clearWrong = 0;
    const { item } = entry;
    // An added word already has a scheduled Ear record. Only an unseen word in
    // explicit practice can be introduced with a hint, never a due review.
    const guided = Boolean(entry.scored && !entry.again &&
      !reviewRecord(this.options.progress, entry.scored.target.recordKey));
    this.#publish({
      round: {
        key: ++this.#roundKey, item, target: entry.scored?.target ?? entry.bonusTarget ?? null,
        again: entry.again ?? false, guided, phase: 'opening', playing: false, chosen: null, selected: null,
        placed: [], matched: [], flash: null, transcript: '', speechResult: null,
      },
    });
    if (cancelled(signal)) return true;
    if (item.kind === 'match') {
      if (!await this.#media.allReady(item.clips, signal)) return this.#skip(entry);
    } else {
      const paths = isChoice(item) ? item.choices.flatMap(({ picture }) => picture ? [picture] : []) : [];
      if (paths.some((path) => !dedicatedPicture(path))) return this.#skip(entry);
      if (paths.length > 0 && this.options.loadPictures) {
        const loaded = await settledWithin(this.options.loadPictures(paths, signal), signal, MEDIA_LIMIT_MS, false);
        if (cancelled(signal)) return true;
        if (!loaded) {
          const { scored } = entry;
          if (item.kind !== 'cual' || !scored) return this.#skip(entry);
          const replacement = this.#planner.pictureFallback(scored.target);
          if (!replacement) return this.#skip(entry);
          this.#stopRound();
          if (cancelled(this.#life.signal)) return true;
          this.#preload(replacement);
          return this.#open({ ...entry, item: replacement, scored: { ...scored, item: replacement } });
        }
      }
      if (cancelled(signal)) return true;
      this.#setRound({ phase: 'prompt' });
      this.#heardPrompt = await this.#play(item.clip, signal);
      if (cancelled(signal)) return true;
      const canStand = item.kind === 'meaning' && item.writtenOnly;
      if (!this.#heardPrompt && !canStand) return this.#skip(entry);
    }
    if (cancelled(signal)) return true;
    this.#promptEndedAt = this.options.clock.nowMs();
    this.#setRound({ phase: 'answering' });
    this.#armQuiet();
    return true;
  }

  #skip(entry: Entry): boolean {
    if (this.#life.signal.aborted || this.#itemLife?.signal.aborted) return true;
    if (entry.scored && !entry.again) this.#mark(entry.scored.target, 'skipped');
    this.#stopRound();
    return false;
  }

  #clearQuiet(): void {
    if (this.#quietTimer !== null) clearTimeout(this.#quietTimer);
    this.#quietTimer = null;
  }

  #armQuiet(): void {
    this.#clearQuiet();
    const { round } = this.#snapshot;
    if (!round || !isChoice(round.item) || !this.#heardPrompt || this.#autoReplay ||
      round.phase !== 'answering' || round.playing || !this.#current?.scored) return;
    this.#quietTimer = setTimeout(() => {
      this.#quietTimer = null;
      this.#autoReplay = true;
      void this.#replayPrompt();
    }, REVIEW_SILENCE_MS);
  }

  async #play(clip: Clip, signal: AbortSignal): Promise<boolean> {
    const request = ++this.#soundRequest;
    this.#setRound({ playing: true });
    const played = await this.#media.play(clip, signal);
    if (request === this.#soundRequest && !signal.aborted) this.#setRound({ playing: false });
    return played;
  }

  #hush(): Promise<void> {
    this.#soundRequest++;
    this.#setRound({ playing: false });
    return this.#media.stop();
  }

  #stopRound(): void {
    this.#clearQuiet();
    if (this.#flashTimer !== null) clearTimeout(this.#flashTimer);
    this.#flashTimer = null;
    this.#itemLife?.abort();
    this.#itemLife = null;
    this.#cancelSpeech();
    void this.#hush();
  }

  #cancelSpeech(): void {
    const turn = this.#speechTurn;
    this.#speechTurn = null;
    turn?.cancel();
  }

  toggleSound(): void {
    if (this.#life.signal.aborted) return;
    const { audio } = this.options;
    audio.muted = !audio.muted;
    if (audio.muted) this.#media.stopVoice();
    this.#publish({ muted: audio.muted });
  }

  replay(): void {
    const round = this.#snapshot.round;
    if (round && !round.playing && round.item.kind !== 'match' &&
      (round.phase === 'answering' || round.phase === 'reveal')) void this.#replayPrompt();
  }

  async #replayPrompt(): Promise<void> {
    const { round } = this.#snapshot;
    const signal = this.#itemLife?.signal;
    if (!round || !signal || round.item.kind === 'match') return;
    this.#clearQuiet();
    await this.#play(round.item.clip, signal);
    if (!signal.aborted) this.#armQuiet();
  }

  speaker(index: number): void {
    const { round } = this.#snapshot;
    const signal = this.#itemLife?.signal;
    if (!round || !signal || round.phase !== 'answering') return;
    if (round.item.kind === 'match') {
      const clip = round.item.clips[index];
      if (!clip || round.matched.some(({ sound }) => sound === index)) return;
      this.#setRound({ selected: index, flash: null });
      void this.#play(clip, signal);
    } else if (round.item.kind === 'hear' && !round.playing) {
      const clip = round.item.choices[index]?.speaker;
      if (!clip) return;
      this.#clearQuiet();
      void this.#play(clip, signal).then(() => {
        if (!signal.aborted) this.#armQuiet();
      });
    }
  }

  choose(index: number): void {
    const { round } = this.#snapshot;
    if (!round) return;
    const { item, phase } = round;
    if (isChoice(item) && phase === 'correcting' && index === item.answer) {
      void this.#hush();
      this.#signalRight();
      this.#setRound({ phase: 'reveal' });
      return;
    }
    if (phase !== 'answering') return;
    if (isChoice(item) && round.guided && index !== item.answer) return;
    if (isChoice(item)) this.#answerChoice(item, index);
    else if (item.kind === 'build') this.#place(item, index, round);
    else if (item.kind === 'match') this.#match(item, index, round);
  }

  #answerChoice(item: ChoiceItem, index: number): void {
    if (!item.choices[index]) return;
    this.#clearQuiet();
    void this.#hush();
    const ok = index === item.answer;
    const entry = this.#current;
    const phase = ok ? 'reveal' : 'correcting';
    // Close the gate before the synchronous store fires subscriptions.
    this.#setRound({ phase, chosen: index });
    if (entry?.scored) {
      const { target } = entry.scored;
      if (!this.#planner.removed(target)) {
        if (this.#heardPrompt) this.#memory.remember(target.word, item.clip.id);
        if (!entry.again) {
          this.#gradeEar(entry.scored, ok);
          if (!ok && this.#returns < REVIEW_RETURN_LIMIT) {
            this.#returns++;
            const back = this.#planner.returnItem(entry.scored);
            const at = Math.min(this.#queue.length, this.#position - 1 + REVIEW_RETURN_AFTER);
            this.#queue.splice(at, 0, { item: back, scored: entry.scored, again: true });
            this.#preload(back);
          }
        }
      } else if (!entry.again) {
        this.#mark(target, 'skipped');
      }
    }
    this.#result(ok);
    if (!ok) {
      const signal = this.#itemLife?.signal;
      if (signal && this.#heardPrompt) void this.#play(item.clip, signal);
    }
  }

  #gradeEar(entry: ScoredEntry, ok: boolean): void {
    const { target, item } = entry;
    const { progress, clock } = this.options;
    const ear = reviewRecord(progress, target.recordKey)?.ear;
    const ms = Math.max(0, clock.nowMs() - this.#promptEndedAt);
    const intro = this.#snapshot.round?.guided === true || !this.#planner.isDue(target);
    const record = progress.answer(target.recordKey, 'ear', { ok, ms, intro });
    const answer = { target, item, ok, ms, previousStage: ear?.etapa ?? 0, stage: record.etapa };
    this.#publish({ answers: [...this.#snapshot.answers, answer] });
    this.#mark(target, ok ? 'right' : 'wrong');
  }

  #mark(target: ReviewTarget, mark: ReviewDash): void {
    if (this.#snapshot.dashes.get(target.word) !== 'pending') return;
    const dashes = new Map(this.#snapshot.dashes);
    dashes.set(target.word, mark);
    this.#publish({ dashes });
  }

  #signalRight(): void {
    this.options.audio.tone(660, { dur: 0.09, vol: 0.05, wave: 'sine' });
    this.options.audio.tone(880, { at: 0.1, dur: 0.12, vol: 0.05, wave: 'sine' });
  }

  #result(ok: boolean): void {
    this.options.haptics?.tick();
    if (ok) this.#signalRight();
    else this.options.audio.tone(180, { dur: 0.12, vol: 0.04, wave: 'triangle' });
    this.#publish({ streak: ok ? this.#snapshot.streak + 1 : 0 });
  }

  #flash(index: number): void {
    if (this.#flashTimer !== null) clearTimeout(this.#flashTimer);
    this.#setRound({ flash: index });
    this.#flashTimer = setTimeout(() => {
      this.#flashTimer = null;
      this.#setRound({ flash: null });
    }, 1_000);
  }

  #place(item: BuildItem, index: number, round: ReviewRound): void {
    const tile = item.pool[index];
    if (!tile || round.placed.includes(index)) return;
    if (item.order[round.placed.length] !== tile) {
      this.#result(false);
      this.#flash(index);
      return;
    }
    const placed = [...round.placed, index];
    this.#setRound({ placed, ...(round.flash === index ? { flash: null } : {}) });
    if (placed.length === item.order.length) {
      this.#setRound({ phase: 'reveal', flash: null });
      this.#signalRight();
    } else {
      this.options.audio.tone(550, { dur: 0.06, vol: 0.04, wave: 'sine' });
    }
  }

  #match(item: MatchItem, index: number, round: ReviewRound): void {
    const { selected } = round;
    const expected = item.order[index];
    if (selected === null || expected === undefined || round.matched.some(({ tile }) => tile === index)) return;
    if (expected !== selected) {
      this.#result(false);
      this.#flash(index);
      return;
    }
    void this.#hush();
    const matched = [...round.matched, { sound: selected, tile: index }];
    this.#setRound({ selected: null, matched, flash: null,
      phase: matched.length === item.words.length ? 'reveal' : 'answering' });
    this.#signalRight();
  }

  async speak(): Promise<void> {
    const { round } = this.#snapshot;
    const signal = this.#itemLife?.signal;
    const speech = this.options.speech;
    if (!round || round.item.kind !== 'say' || round.phase !== 'answering' || !signal || !speech) return;
    const item = round.item;
    this.#setRound({ phase: 'listening', transcript: '', speechResult: null });
    await settledWithin(this.#hush(), signal, MEDIA_LIMIT_MS, undefined);
    if (signal.aborted) return;
    let result: SpeechResult | null;
    try {
      const turn = speech.listen({ locale: this.options.language.recognitionLocale, limitMs: SPEECH_LIMIT_MS, maxAlternatives: 5 });
      this.#speechTurn = turn;
      void turn.speechEnd.then(() => {
        if (!signal.aborted && this.#speechTurn === turn) this.#setRound({ phase: 'thinking' });
      }, () => undefined);
      result = await settledWithin(turn.result, signal, SPEECH_LIMIT_MS + 2_000, null);
      if (cancelled(signal) || this.#speechTurn !== turn) return;
      if (result === null) this.#cancelSpeech();
      else this.#speechTurn = null;
    } catch {
      if (cancelled(signal)) return;
      result = null;
    }
    if (result?.error && UNAVAILABLE.has(result.error)) {
      this.skipSpeech();
      return;
    }
    const language = this.options.language;
    // A missing rating is normal on some platforms. A supplied unreliable transcript is unusable.
    const confidence = result?.confidence ?? null;
    const reliable = confidence === null || (Number.isFinite(confidence) && confidence >= DEFAULT_MIN_SPEECH_CONFIDENCE);
    const alternatives = result?.error === null && reliable
      ? result.alternatives.filter((text) => folded(language, text).length > 0)
      : [];
    const transcript = alternatives[0] ?? '';
    const ok = heardRight(language, alternatives, item.line.forms);
    if (!ok && alternatives.length > 0) this.#clearWrong++;
    this.#finishAttempt(item, round.target, ok, transcript, result?.msToSound ?? 0);
  }

  #finishAttempt(item: SayItem, target: ReviewTarget | null, ok: boolean, transcript: string, ms: number): void {
    this.#attempts++;
    const done = ok || this.#attempts >= 2;
    this.#setRound({ phase: done ? 'reveal' : 'answering', transcript, speechResult: ok ? 'right' : 'notYet' });
    if (!done) return;
    if (target && (ok || this.#clearWrong === 2) && !this.#planner.removed(target)) {
      this.options.progress.answer(target.recordKey, 'mouth', { ok, ms, intro: false });
    }
    if (ok) this.#result(true);
    else {
      if (this.#clearWrong === 2) this.#result(false);
      const signal = this.#itemLife?.signal;
      if (signal) void this.#play(item.clip, signal);
    }
  }

  skipSpeech(): void {
    if (this.#snapshot.round?.item.kind !== 'say' || this.#snapshot.round.phase === 'reveal') return;
    this.#sayOff = true;
    void this.#advance();
  }

  next(): void {
    if (this.#snapshot.round?.phase !== 'reveal') return;
    this.#setRound({ phase: 'opening' });
    void this.#advance();
  }

  replaySummary(row: ReviewSummaryRow): void {
    if (this.#snapshot.screen === 'end') void this.#media.play(row.clip, this.#life.signal);
  }

  #finish(): void {
    const { progress, clock } = this.options;
    const summary = this.#snapshot.answers.filter(({ target }) => !this.#planner.removed(target))
      .map((answer): ReviewSummaryRow => {
        const { target, item } = answer;
        const example = item.kind === 'meaning' ? this.#planner.example(target) : null;
        return {
          ...answer, clip: example?.clip ?? item.clip, text: example?.text ?? item.text,
          picture: this.#planner.serving.picture(target.word), days: dueDays(reviewRecord(progress, target.recordKey)?.ear, clock.nowMs()),
        };
      }).sort((a, b) => Number(a.ok) - Number(b.ok));
    this.#publish({ screen: 'end', round: null, summary });
    this.#recordMinutes();
  }

  #recordMinutes(): void {
    const start = this.#startedAt;
    if (start === null) return;
    this.#startedAt = null;
    const { progress, clock } = this.options;
    if (supportsStreakDay(progress)) progress.addLearningMinutes(Math.max(0, clock.nowMs() - start) / 60_000);
  }

  close(): void {
    if (cancelled(this.#life.signal)) return;
    this.#life.abort();
    this.#unsubscribe?.();
    this.#unsubscribe = null;
    this.#stopRound();
    this.#recordMinutes();
    this.#publish({ screen: 'closed', round: null });
    this.#listeners.clear();
  }
}
