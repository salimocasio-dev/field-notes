import {
  addLearningMinutes,
  ALLOW_ALL_ENTITLEMENTS,
  courseLanguage,
  markCallDone,
  normalizeForLanguage,
  type CallBrief,
  type ClipPlayer,
  type Clock,
  type CourseCatalog,
  type Entitlements,
  type Place,
  type ProgressStore,
  type ReviewPair,
} from '@coqui/contracts';
import type { CallEvent, CallSession } from './call-contracts.ts';
import { CallMinutesMeter, GOODBYE_MS } from './call-minutes.ts';
import { CALL_PLAN_MINIMUM, readCallPlan } from './call-plan.ts';
import { maxCallDurationSeconds, softCallDurationSeconds } from './call-policy.ts';
import { CallReview, callVocabulary, conversationBrief } from './call-review.ts';
import { callDroppedLine, callStartLine, callStartReason, isServerRefusal } from './call-start-reason.ts';
import { CALL_TEXTS, dartTrim, dice, isGoodbye, mmss } from './call-text.ts';
import { loadPlaceCallWords, resolveCallBrief } from './hablar-route.ts';
import { SPEAK_WORDING } from './wording.ts';

export const CALL_STATES = ['idle', 'connecting', 'danny', 'you', 'proc', 'err', 'done'] as const;
export type CallState = (typeof CALL_STATES)[number];

export const CALL_REPEAT_AFTER_MS = 8000;
export const CALL_FIN_CAP_MS = 15000;
export const CALL_HANDSHAKE_TIMEOUT_MS = 20000;
export const CALL_TICK_MS = 50;

const FLOOR_START = 0.008;
const FLOOR_MARGIN = 0.025;
const ONSET_AFTER_MS = 100;
const QUIET_BEFORE_DOTS_MS = 600;
const AFTER_GOODBYE_MS = 400;
const HELP_NOTE_MS = 5000;
const HELP_PRESSED_MS = 600;

interface FinState {
  n: number;
  seen: boolean;
}

interface TurnState {
  readonly t: number;
  loud0: number | null;
  lastLoud: number | null;
  onset: number | null;
  spoke: boolean;
}

export interface CallSnapshot {
  readonly state: CallState;
  readonly label: string;
  readonly dannyLine: string;
  readonly lineMuted: boolean;
  readonly heardLine: string;
  readonly note: string;
  readonly timerText: string;
  readonly helpPressed: boolean;
  readonly ring: number;
  readonly wave: number;
  readonly pictureWord: string | null;
  readonly pictureShown: boolean;
  readonly pictureFromTool: boolean;
  readonly picturePair: ReviewPair | null;
  readonly errorLine: string;
  readonly errorBack: boolean;
  readonly summaryLine: string;
  readonly why: string;
  readonly disconnectReason: string | null;
  readonly said: readonly string[];
  readonly helped: readonly string[];
  readonly ending: boolean;
  readonly busy: boolean;
  readonly closed: boolean;
  readonly ticking: boolean;
  readonly words: readonly string[] | null;
  readonly libraryReadyAtOpen: boolean;
  readonly displayMinutes: number | null;
  readonly unlocked: boolean;
  readonly available: boolean;
}

export interface CallControllerOptions {
  readonly session: CallSession;
  readonly clock: Clock;
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly placeId: string;
  readonly callId?: string | null;
  readonly entitlements?: Entitlements;
  readonly minutes?: CallMinutesMeter;
  readonly clips?: ClipPlayer | null;
  readonly onClose?: () => void;
  readonly onSessionStart?: () => void;
}

/**
 * Live call state machine (`call_controller.dart`: `CallController`).
 * Drives the call over `CallSession`, `Clock`, `CourseCatalog`, and `ProgressStore`.
 */
export class CallController {
  readonly session: CallSession;
  readonly clock: Clock;
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly placeId: string;
  readonly callId: string | null;
  readonly entitlements: Entitlements;
  readonly minutes: CallMinutesMeter;
  readonly clips: ClipPlayer | null;
  readonly onClose: (() => void) | undefined;
  readonly onSessionStart: (() => void) | undefined;
  readonly place: Place | null;
  readonly brief: CallBrief | null;

  #state: CallState = 'idle';
  #label: string = CALL_TEXTS.startCall;
  #dannyLine = '';
  #lineMuted = false;
  #heardLine = '';
  #note = '';
  #timerText = '00:00';
  #helpPressed = false;
  #ring = 3;
  #wave = 1.5;
  #pictureWord: string | null = null;
  #pictureShown = false;
  #pictureFromTool = false;
  #errorLine = '';
  #errorBack = false;
  #summaryLine = '';
  #why = '';
  #disconnectReason: string | null = null;
  #libraryReadyAtOpen = false;

  #run = 0;
  #locked = false;
  #closed = false;
  #done = false;
  #live = false;
  #ownedSessionRun: number | null = null;
  #t0: number | null = null;
  #chargedUntil: number | null = null;
  #connectedMs = 0;
  #fin: FinState | null = null;
  #mode = 'listening';
  #turn: TurnState | null = null;
  #floor = FLOOR_START;
  #lvl = 0;
  #minutesCounted = false;
  #callMarkedDone = false;
  #learnerSpoke = false;
  #learnerHeard = false;
  #repeated = false;
  #review: CallReview | null = null;
  #err = '';
  #noteUntil: number | null = null;
  #helpUntil: number | null = null;
  #capAt: number | null = null;
  #finishAt: number | null = null;
  #connectDeadline: number | null = null;
  #words: readonly string[] | null = null;
  #wordsPromise: Promise<{ readonly words: readonly string[]; readonly readFailed: boolean }> | null =
    null;
  readonly #said = new Map<string, number | null>();
  #unsubscribeSession: (() => void) | null = null;
  readonly #listeners = new Set<() => void>();
  #snapshot: CallSnapshot;

  constructor(options: CallControllerOptions) {
    this.session = options.session;
    this.clock = options.clock;
    this.course = options.course;
    this.progress = options.progress;
    this.placeId = options.placeId;
    this.callId = options.callId ?? null;
    this.entitlements = options.entitlements ?? ALLOW_ALL_ENTITLEMENTS;
    this.minutes = options.minutes ?? new CallMinutesMeter(this.entitlements, this.clock, null);
    this.clips = options.clips ?? null;
    this.onClose = options.onClose;
    this.onSessionStart = options.onSessionStart;
    this.place = this.course.places.find((candidate) => candidate.id === this.placeId) ?? null;
    this.brief = resolveCallBrief(this.course, this.placeId, this.callId);
    this.#snapshot = this.#buildSnapshot();
  }

  get state(): CallState {
    return this.#state;
  }
  get label(): string {
    return this.#label;
  }
  get dannyLine(): string {
    return this.#dannyLine;
  }
  get lineMuted(): boolean {
    return this.#lineMuted;
  }
  get heardLine(): string {
    return this.#heardLine;
  }
  get note(): string {
    return this.#note;
  }
  get timerText(): string {
    return this.#timerText;
  }
  get helpPressed(): boolean {
    return this.#helpPressed;
  }
  get ring(): number {
    return this.#ring;
  }
  get wave(): number {
    return this.#wave;
  }
  get pictureWord(): string | null {
    return this.#pictureWord;
  }
  get pictureShown(): boolean {
    return this.#pictureShown;
  }
  get pictureFromTool(): boolean {
    return this.#pictureFromTool;
  }
  get picturePair(): ReviewPair | null {
    return this.#pictureWord === null ? null : this.course.pairFor(this.#pictureWord);
  }
  get errorLine(): string {
    return this.#errorLine;
  }
  get errorBack(): boolean {
    return this.#errorBack;
  }
  get summaryLine(): string {
    return this.#summaryLine;
  }
  get why(): string {
    return this.#why;
  }
  get disconnectReason(): string | null {
    return this.#disconnectReason;
  }
  get said(): readonly string[] {
    return [...this.#said.keys()];
  }
  get helped(): readonly string[] {
    return this.#review?.helped ?? [];
  }
  get ending(): boolean {
    return this.#fin !== null;
  }
  get busy(): boolean {
    return this.#locked;
  }
  get closed(): boolean {
    return this.#closed;
  }
  get words(): readonly string[] | null {
    return this.#words;
  }
  get libraryReadyAtOpen(): boolean {
    return this.#libraryReadyAtOpen;
  }
  get ticking(): boolean {
    return !this.#closed && !this.#done && (this.#t0 !== null || this.#connectDeadline !== null);
  }
  get unlocked(): boolean {
    return this.place !== null && this.brief !== null && readCallPlan(this.progress).open;
  }
  get available(): boolean {
    return this.entitlements.has('calls') && this.unlocked && this.minutes.canStart;
  }

  getSnapshot(): CallSnapshot {
    return this.#snapshot;
  }

  subscribe(listener: () => void): () => void {
    this.#listeners.add(listener);
    return () => {
      this.#listeners.delete(listener);
    };
  }

  #buildSnapshot(): CallSnapshot {
    return Object.freeze({
      state: this.#state,
      label: this.#label,
      dannyLine: this.#dannyLine,
      lineMuted: this.#lineMuted,
      heardLine: this.#heardLine,
      note: this.#note,
      timerText: this.#timerText,
      helpPressed: this.#helpPressed,
      ring: this.#ring,
      wave: this.#wave,
      pictureWord: this.#pictureWord,
      pictureShown: this.#pictureShown,
      pictureFromTool: this.#pictureFromTool,
      picturePair: this.picturePair,
      errorLine: this.#errorLine,
      errorBack: this.#errorBack,
      summaryLine: this.#summaryLine,
      why: this.#why,
      disconnectReason: this.#disconnectReason,
      said: this.said,
      helped: this.helped,
      ending: this.ending,
      busy: this.busy,
      closed: this.closed,
      ticking: this.ticking,
      words: this.#words,
      libraryReadyAtOpen: this.#libraryReadyAtOpen,
      displayMinutes: this.minutes.displayMinutes,
      unlocked: this.unlocked,
      available: this.available,
    });
  }

  #changed(): void {
    if (this.#closed) return;
    this.#snapshot = this.#buildSnapshot();
    for (const listener of [...this.#listeners]) {
      listener();
    }
  }

  #est(nextState: CallState): void {
    this.#state = nextState;
    switch (nextState) {
      case 'idle':
        this.#label = CALL_TEXTS.startCall;
        break;
      case 'connecting':
        this.#label = CALL_TEXTS.calling;
        break;
      case 'danny':
        this.#label = courseLanguage(this.course).partnerName;
        break;
      case 'you':
        this.#label = CALL_TEXTS.yourTurn;
        break;
      case 'proc':
        this.#label = CALL_TEXTS.oneMoment;
        break;
      case 'err':
      case 'done':
        break;
    }
    this.#changed();
  }

  #now(): number {
    return this.clock.nowMs();
  }

  #wordsOf(): Promise<{ readonly words: readonly string[]; readonly readFailed: boolean }> {
    if (this.#wordsPromise !== null) return this.#wordsPromise;
    if (this.place === null) {
      return Promise.resolve({ words: [], readFailed: true });
    }
    const promise = loadPlaceCallWords(this.course, this.place).then((res) => {
      if (res.words.length === 0) this.#wordsPromise = null;
      return res;
    });
    this.#wordsPromise = promise;
    return promise;
  }

  /** Opens the screen on the call's picture and place name and starts preloading words + SDK. */
  open(): void {
    const language = courseLanguage(this.course);
    if (!this.entitlements.has('calls')) {
      this.#fallo(SPEAK_WORDING.callsNotOpenForYou(language.partnerName), true);
      return;
    }
    if (this.place === null || this.brief === null) {
      this.#fallo(SPEAK_WORDING.callsLaterFor(language.partnerName), true);
      return;
    }
    const plan = readCallPlan(this.progress, { remember: true });
    if (!plan.open) {
      this.#fallo(SPEAK_WORDING.opensAt(CALL_PLAN_MINIMUM), true);
      return;
    }
    if (!this.minutes.canStart) {
      this.#fallo(SPEAK_WORDING.noMinutes(this.minutes.now), true);
      return;
    }
    const photo = this.brief.photo;
    this.#pictureWord = photo;
    this.#pictureShown = photo !== null && this.course.pairFor(photo) !== null;
    this.#pictureFromTool = false;
    this.#dannyLine = this.place.name;
    this.#lineMuted = true;
    this.#libraryReadyAtOpen = this.session.available;
    this.#est('idle');
    void this.#wordsOf();
  }

  /** Starts the call (`CallController.start`). */
  async start(): Promise<void> {
    if (
      this.#locked ||
      this.#closed ||
      this.#state !== 'idle' ||
      this.brief === null ||
      this.place === null ||
      !this.available
    ) {
      return;
    }

    this.#locked = true;
    const my = ++this.#run;
    const language = courseLanguage(this.course);

    try {
      if (this.clips !== null) {
        void this.clips.stop().catch(() => undefined);
        this.clips.loop('rain', false);
      }
    } catch {
      // Ignore audio-stop errors before starting call.
    }

    this.#connectDeadline = this.#now() + CALL_HANDSHAKE_TIMEOUT_MS;
    this.#dannyLine = '';
    this.#lineMuted = false;
    this.#pictureFromTool = false;
    this.#est('connecting');

    let loaded: { readonly words: readonly string[]; readonly readFailed: boolean };
    try {
      loaded = await this.#wordsOf();
    } catch {
      loaded = { words: [], readFailed: true };
    }
    if (my !== this.#run) return;

    if (!this.entitlements.has('calls') || !this.minutes.canStart) {
      this.#fallo(
        !this.minutes.canStart
          ? SPEAK_WORDING.noMinutes(this.minutes.now)
          : SPEAK_WORDING.callsNotOpenForYou(language.partnerName),
        true,
      );
      return;
    }

    const plan = readCallPlan(this.progress, { remember: true });
    if (!plan.open) {
      this.#fallo(SPEAK_WORDING.opensAt(CALL_PLAN_MINIMUM), true);
      return;
    }

    const vocab = callVocabulary(this.course, plan, loaded.words);
    if (vocab.open.length === 0 && vocab.heard.length === 0) {
      this.#fallo(
        loaded.readFailed ? CALL_TEXTS.notStarted : CALL_TEXTS.noCallWords,
        !loaded.readFailed,
      );
      return;
    }

    this.#review = new CallReview(
      this.progress,
      this.course,
      vocab.review.filter((word) => plan.ear.has(word)),
    );
    this.#words = [...new Set([...loaded.words, ...vocab.open, ...vocab.heard])];

    const talk = conversationBrief(this.brief, language);
    const vars: Record<string, string> = {
      place: this.place.name,
      job: talk.job,
      words_open: vocab.open.join(', '),
      words_heard: vocab.heard.join(', '),
      minutes: String(talk.minutes),
      opening: talk.opening,
    };

    this.#unsubscribeSession?.();
    this.#unsubscribeSession = this.session.events.subscribe((event) => {
      this.#onEvent(my, event);
    });

    this.#ownedSessionRun = my;
    this.onSessionStart?.();
    try {
      await this.session.start(talk, vars);
    } catch (error: unknown) {
      if (my !== this.#run) return;
      if (this.#ownedSessionRun === my) this.#ownedSessionRun = null;
      const reason = callStartReason(error);
      this.#fallo(
        callStartLine(reason, language.partnerName),
        isServerRefusal(reason) || reason === 'microphone',
      );
      return;
    }

    if (my !== this.#run) return;
    if (this.#isTerminated) {
      this.#endOwnedSession(my);
      return;
    }
    this.#live = true;
  }

  get #isTerminated(): boolean {
    return this.#done || this.#closed;
  }

  #onEvent(my: number, event: CallEvent): void {
    switch (event.type) {
      case 'connected':
        this.#conecta(my);
        break;
      case 'ended':
        this.#desconecta(my, event.reason);
        break;
      case 'agentLine':
        this.#mensaje(my, event.text, false);
        break;
      case 'heard':
        this.#mensaje(my, event.text, true);
        break;
      case 'mode':
        this.#modo(my, event.mode);
        break;
      case 'tool':
        if (my === this.#run && event.name === 'show_picture') {
          this.#muestra(event.args);
        }
        break;
      case 'callError':
        if (my === this.#run && !this.#closed) {
          this.#err = event.message;
        }
        break;
    }
  }

  #conecta(my: number): void {
    if (my !== this.#run || this.#closed || this.#t0 !== null) return;
    this.#connectDeadline = null;
    const now = this.#now();
    this.#t0 = now;
    this.#chargedUntil = now;
    this.#timerText = '00:00';
    this.#est('danny');
  }

  #desconecta(my: number, reason: string): void {
    if (my !== this.#run || this.#closed || this.#done) return;
    if (this.#ownedSessionRun === my) this.#ownedSessionRun = null;
    this.#disconnectReason = reason === '' ? null : reason;
    if (this.#t0 === null) {
      const dropped = callDroppedLine(this.#err);
      this.#fallo(dropped, dropped === CALL_TEXTS.micOff);
      return;
    }
    this.finish('disc');
  }

  #modo(my: number, mode: string): void {
    if (my !== this.#run || this.#closed || this.#done) return;
    this.#mode = mode;
    const fin = this.#fin;
    if (fin !== null) {
      if (mode === 'speaking') {
        fin.seen = true;
      } else if (mode === 'listening' && fin.seen) {
        fin.seen = false;
        fin.n -= 1;
        if (fin.n <= 0) {
          this.#finishAt ??= this.#now() + AFTER_GOODBYE_MS;
        }
      }
    }
    if (this.#t0 === null) return;
    if (mode === 'speaking') {
      this.#turn = null;
      this.#est('danny');
    } else if (mode === 'listening') {
      this.#turn = {
        t: this.#now(),
        loud0: null,
        lastLoud: null,
        onset: null,
        spoke: false,
      };
      this.#lvl = 0;
      this.#ring = 3;
      this.#est('you');
    }
  }

  #mensaje(my: number, text: string, isUser: boolean): void {
    if (my !== this.#run || this.#closed || this.#done || text === '') return;
    const language = courseLanguage(this.course);
    if (!isUser) {
      if (this.#t0 !== null) this.#review?.prompt(text);
      this.#dannyLine = text;
      this.#lineMuted = false;
      if (this.#fin === null && isGoodbye(text, this.course.goodbyeWords, language)) {
        this.#terminaDanny();
      }
      this.#changed();
      return;
    }

    if (/^\s*\(/.test(text)) return;
    if (this.#t0 === null || dartTrim(normalizeForLanguage(language, text)) === '') return;
    this.#review?.answer({ help: false, reply: text });
    this.#repeated = false;
    this.#learnerSpoke = true;
    this.#learnerHeard = true;
    this.#heardLine = text;
    if (this.#state === 'you') {
      this.#state = 'proc';
      this.#label = CALL_TEXTS.oneMoment;
    }
    this.#oye(text);
    if (this.#fin === null && isGoodbye(text, this.course.goodbyeWords, language)) {
      this.#enviaFin();
    }
    this.#changed();
  }

  #oye(text: string): void {
    const language = courseLanguage(this.course);
    const normalized = normalizeForLanguage(language, text);
    const turn = this.#turn;
    const onset = turn?.onset ?? null;
    const ms = turn === null || onset === null ? null : Math.max(0, onset - turn.t);
    for (const word of this.#words ?? []) {
      if (this.#said.has(word) || !dice(normalized, word, language)) continue;
      this.#said.set(word, ms);
      try {
        this.progress.answer(word, 'mouth', { ok: true, ms });
      } catch {
        // Never break a live call on a progress write error.
      }
    }
  }

  #muestra(args: Readonly<Record<string, unknown>>): void {
    if (this.#closed || this.#done) return;
    let candidate: unknown;
    for (const key of ['picture', 'key', 'word', 'name', 'id'] as const) {
      const value = args[key];
      if (value !== undefined && value !== null && value !== '' && value !== false && value !== 0) {
        candidate = value;
        break;
      }
    }
    if (candidate === undefined) return;
    const rawText =
      typeof candidate === 'string'
        ? candidate
        : typeof candidate === 'number' || typeof candidate === 'boolean'
          ? String(candidate)
          : '';
    if (rawText === '') return;

    const language = courseLanguage(this.course);
    const normalizedTarget = normalizeForLanguage(language, rawText);
    const match = (this.#words ?? []).find(
      (word) => normalizeForLanguage(language, word) === normalizedTarget,
    );
    if (match === undefined) return;
    if (this.course.pairFor(match) !== null) {
      this.#pictureWord = match;
      this.#pictureShown = true;
      this.#pictureFromTool = true;
      this.#changed();
    }
  }

  /** Sends `(ayuda)` to ask the partner to repeat slowly. */
  help(): void {
    if (this.#closed || this.#t0 === null || this.#done || !this.#live) return;
    this.#review?.answer({ help: true });
    this.#repeated = true;
    this.#send(CALL_TEXTS.sendHelp);
    const now = this.#now();
    this.#helpPressed = true;
    this.#helpUntil = now + HELP_PRESSED_MS;
    this.#note = CALL_TEXTS.helpNoteFor(courseLanguage(this.course).partnerName);
    this.#noteUntil = now + HELP_NOTE_MS;
    this.#changed();
  }

  #send(text: string): void {
    if (!this.#live) return;
    try {
      this.session.send(text);
    } catch {
      // Safe no-op when session is closing.
    }
  }

  #enviaFin(): void {
    if (this.#done || this.#fin !== null) return;
    const speaking = this.#mode === 'speaking';
    this.#fin = { n: speaking ? 2 : 1, seen: speaking };
    this.#send(CALL_TEXTS.sendEnd);
    this.#capAt = this.#now() + CALL_FIN_CAP_MS;
  }

  #terminaDanny(): void {
    if (this.#done || this.#fin !== null) return;
    this.#fin = { n: 1, seen: this.#mode === 'speaking' };
    this.#capAt = this.#now() + CALL_FIN_CAP_MS;
  }

  #safeVolume(reader: () => number): number {
    try {
      const value = reader();
      return Number.isFinite(value) ? value : 0;
    } catch {
      return 0;
    }
  }

  /** Advances deadlines and volume tracking by one clock tick (`CallController.tick`). */
  tick(): void {
    if (this.#closed) return;
    const now = this.#now();
    let changed = false;

    if (this.#noteUntil !== null && now >= this.#noteUntil) {
      this.#noteUntil = null;
      this.#note = '';
      changed = true;
    }
    if (this.#helpUntil !== null && now >= this.#helpUntil) {
      this.#helpUntil = null;
      this.#helpPressed = false;
      changed = true;
    }
    if (changed) this.#changed();

    if (this.#finishAt !== null && now >= this.#finishAt) {
      this.#finishAt = null;
      this.finish('fin');
    }
    if (this.#capAt !== null && now >= this.#capAt && !this.#done) {
      this.#capAt = null;
      this.finish('cap');
    }
    if (
      this.#connectDeadline !== null &&
      now >= this.#connectDeadline &&
      this.#t0 === null &&
      !this.#done
    ) {
      this.#connectDeadline = null;
      this.#run += 1;
      this.#live = false;
      this.#unsubscribeSession?.();
      this.#unsubscribeSession = null;
      this.#endOwnedSession();
      this.#fallo(CALL_TEXTS.handshakeTimedOut, true);
      return;
    }

    this.#bucle(now);
  }

  #bucle(now: number): void {
    const t0 = this.#t0;
    if (this.#done || t0 === null) return;
    const elapsedSeconds = (now - t0) / 1000;
    let changed = false;
    const timer = mmss(elapsedSeconds);
    if (this.#timerText !== timer) {
      this.#timerText = timer;
      changed = true;
    }

    if (this.#live) {
      if (this.#state === 'danny') {
        const output = this.#safeVolume(() => this.session.outputVolume());
        this.#wave = 1.3 + Math.min(1, output * 4) * 0.6;
        changed = true;
      }
      const turn = this.#turn;
      if (this.#state === 'you' && turn !== null) {
        const raw = this.#safeVolume(() => this.session.inputVolume());
        const threshold = this.#floor + FLOOR_MARGIN;
        const loud = raw > threshold;
        if (!loud) this.#floor = this.#floor * 0.98 + raw * 0.02;
        const target = loud ? Math.min(1, (raw - this.#floor) * 5) : 0;
        this.#lvl += (target - this.#lvl) * 0.5;
        this.#ring = 3 + this.#lvl * 9;
        changed = true;
        if (loud) {
          turn.lastLoud = now;
          turn.loud0 ??= now;
          if (now - turn.loud0 >= ONSET_AFTER_MS) {
            turn.spoke = true;
            this.#learnerSpoke = true;
            turn.onset ??= turn.loud0;
          }
        } else {
          turn.loud0 = null;
          const last = turn.lastLoud;
          if (turn.spoke && last !== null && now - last >= QUIET_BEFORE_DOTS_MS) {
            this.#state = 'proc';
            this.#label = CALL_TEXTS.oneMoment;
            changed = true;
          }
        }
      }
    }

    const charged = this.#chargedUntil ?? t0;
    const remaining = this.minutes.remainingAt(charged);
    if (remaining === null) {
      const briefMinutes = this.brief?.minutes ?? 1;
      if (elapsedSeconds >= maxCallDurationSeconds(briefMinutes)) {
        this.finish('max');
        return;
      }
      if (this.#fin === null && elapsedSeconds >= softCallDurationSeconds(briefMinutes)) {
        this.#enviaFin();
      }
    } else if (now - charged >= 1000 || now - charged >= remaining) {
      if (!this.#chargeThrough(now) || this.minutes.remainingMs === 0) {
        this.finish('max');
        return;
      }
      changed = true;
      const currentRemaining = this.minutes.remainingMs ?? 0;
      if (
        currentRemaining <= GOODBYE_MS &&
        this.minutes.untilRefillMs > currentRemaining
      ) {
        this.#enviaFin();
      }
    }

    const turn = this.#turn;
    if (
      this.#state === 'you' &&
      this.#live &&
      !this.ending &&
      !this.#repeated &&
      this.#dannyLine !== '' &&
      turn !== null &&
      !turn.spoke &&
      now - (turn.lastLoud ?? turn.t) >= CALL_REPEAT_AFTER_MS
    ) {
      this.#repeated = true;
      this.#send(CALL_TEXTS.sendHelp);
    }

    if (changed) this.#changed();
  }

  #cuenta(seconds: number): void {
    if (this.#minutesCounted || this.#t0 === null) return;
    this.#minutesCounted = true;
    try {
      addLearningMinutes(this.progress, seconds / 60);
    } catch {
      // Ignore progress persistence failure.
    }
  }

  get #completedCallId(): string | null {
    const briefId = dartTrim(this.brief?.id ?? '');
    if (briefId !== '') return briefId;
    const callId = dartTrim(this.callId ?? '');
    if (callId !== '') return callId;
    return this.place?.id ?? null;
  }

  #shouldMarkCallDone(reason: string): boolean {
    if (this.#t0 === null) return false;
    if (reason === 'fin') return true;
    if (reason === 'x' || reason === 'cap' || reason === 'max') return this.#learnerSpoke;
    if (reason === 'disc') return this.#learnerHeard;
    return false;
  }

  #markCallDone(reason: string): void {
    if (this.#callMarkedDone || !this.#shouldMarkCallDone(reason)) return;
    const id = this.#completedCallId;
    if (id === null || id === '') return;
    this.#callMarkedDone = true;
    try {
      markCallDone(this.progress, id);
    } catch {
      // Ignore progress persistence failure.
    }
  }

  #chargeThrough(now: number): boolean {
    const cursor = this.#chargedUntil ?? now;
    if (now <= cursor) return true;
    const from = Math.max(cursor, now - 2000);
    const end = this.minutes.spend(from, now);
    this.#chargedUntil = now;
    this.#connectedMs += end - from;
    return end === now;
  }

  #elapsed(): number {
    const t0 = this.#t0;
    if (t0 === null) return 0;
    if (this.minutes.remainingMs === null) return Math.max(0, this.#now() - t0) / 1000;
    this.#chargeThrough(this.#now());
    return this.#connectedMs / 1000;
  }

  #endOwnedSession(runId?: number): void {
    if (this.#ownedSessionRun === null) return;
    if (runId !== undefined && this.#ownedSessionRun !== runId) return;
    this.#ownedSessionRun = null;
    try {
      void this.session.end().catch(() => undefined);
    } catch {
      // Ignore cleanup errors.
    }
  }

  /** Ends the call once and moves to the summary screen (`CallController.finish`). */
  finish(reason: string): void {
    if (this.#done) return;
    this.#done = true;
    this.#stopTimers();
    const secs = this.#elapsed();
    const wasLive = this.#live;
    this.#live = false;
    if (wasLive || this.#t0 !== null) this.#endOwnedSession();
    this.#cuenta(secs);
    this.#markCallDone(reason);
    this.#locked = false;
    this.#noteUntil = null;
    if (this.#closed) return;
    const min = Math.max(1, Math.floor(secs / 60 + 0.5));
    this.#summaryLine = CALL_TEXTS.summary(min, this.#said.size);
    this.#why = reason;
    this.#est('done');
  }

  #stopTimers(): void {
    this.#capAt = null;
    this.#finishAt = null;
    this.#connectDeadline = null;
  }

  #fallo(text: string, back = false): void {
    if (this.#closed) return;
    this.#done = true;
    this.#stopTimers();
    this.#errorLine = text;
    this.#errorBack = back;
    this.#locked = false;
    this.#est('err');
  }

  /** Handles the top-left close X button (`CallController.closeX`). */
  closeX(): void {
    if (this.#closed) return;
    if (this.#t0 !== null && !this.#done) {
      this.finish('x');
      return;
    }
    if (this.#t0 === null && this.#locked) {
      this.#run += 1;
      this.#done = true;
      this.#stopTimers();
      this.#locked = false;
      this.#endOwnedSession();
    }
    this.close();
  }

  /** Closes the screen and invokes `onClose` (`CallController.close`). */
  close(): void {
    if (this.#closed) return;
    this.#closed = true;
    this.#unsubscribeSession?.();
    this.#unsubscribeSession = null;
    this.onClose?.();
  }

  /** Handles browser `pagehide` or screen exit (`CallController.pageHide`). */
  pageHide(): void {
    if (this.#done) return;
    if (this.#t0 !== null) {
      const secs = this.#elapsed();
      this.#live = false;
      this.#done = true;
      this.#stopTimers();
      this.#unsubscribeSession?.();
      this.#unsubscribeSession = null;
      this.#endOwnedSession();
      this.#cuenta(secs);
      this.#locked = false;
      this.#changed();
      return;
    }
    if (this.#locked) {
      this.#run += 1;
      this.#stopTimers();
      this.#unsubscribeSession?.();
      this.#unsubscribeSession = null;
      this.#locked = false;
      this.#live = false;
      this.#endOwnedSession();
      this.#done = false;
      this.#dannyLine = this.place?.name ?? '';
      this.#lineMuted = true;
      this.#est('idle');
    }
  }

  /** Cleans up when the screen leaves (`CallController.leave`). */
  leave(): void {
    this.pageHide();
    this.#endOwnedSession();
    this.#run += 1;
    this.#closed = true;
    this.#unsubscribeSession?.();
    this.#unsubscribeSession = null;
  }

  dispose(): void {
    this.leave();
    this.#listeners.clear();
  }
}
