// phone_speech.dart: the phone's recogniser (`CoquiSpeech`), made to look like the browser's to the
// turn code (speech-listener.ts), so the turn's timing and its results are the web's: stop at the
// limit (counted from the session's `listening`), abort 2.5 s later, the same error names.
//
// Prefers on-device recognition when supported so offline speech works without a network lookup;
// falls back to network recognition when on-device recognition is unsupported. What the plugin
// does not give: the moment speech starts (so `msToSound` is null).
import { normalizeConfidence, type SpeechListener } from '@coqui/contracts';
import { errorCode } from '../native-error';
import { remover } from '../native-listener';
import type { NativeSpeechPlugin } from './native-audio-plugins';
import { takeNativeId } from './native-ids';
import { webSpeechError } from './speech-errors';
import {
  MemorySpeechLatch,
  RecognizerSpeechListener,
  type Recognizer,
  type SpeechLatch,
} from './speech-listener';
import type { StartTimer } from './timers';

export interface PhoneSpeechOptions {
  plugin: NativeSpeechPlugin;
  /** Whether on-device recognition should be tried for a locale; default yes. */
  onDeviceSupported?: (localeId: string | null) => Promise<boolean>;
  /** Asked when on-device recognition is unavailable; none by default (no network lookup). */
  onlineProbe?: () => Promise<boolean>;
  startTimer?: StartTimer;
  nowMs?: () => number;
  /** A native event of a session that is over was dropped. */
  onStale?: () => void;
  /** The system is about to be asked for a permission it has not given yet. */
  onPermissionRequest?: () => void;
  onPermissionGranted?: () => void;
  /** Runs a call that shows the system's permission dialog; default: just the call. */
  duringPermissionRequest?: <T>(request: () => Promise<T>) => Promise<T>;
}

// phone_speech.dart: PhoneSpeech
export class PhoneSpeech {
  /** The session latch: speaking cannot work here, with why. */
  readonly latch: SpeechLatch = new MemorySpeechLatch();
  private ready = false;
  private asked = false;
  private deviceLacksOnDevice = false;
  private readonly unsupportedOnDeviceLocales = new Set<string>();
  // The session ids: one number per attempt (the first, and every retry), never repeated for the
  // plugin (native-ids.ts). `listeningSeen` is the attempt whose `listening` was taken, so its audio
  // start fires once.
  private attempt = 0;
  private listeningSeen = 0;
  private current: PluginRecognizer | null = null;
  private initializing: Promise<boolean> | null = null;
  private listening = false;
  private disposed = false;
  private readonly removers: (() => void)[] = [];

  constructor(private readonly options: PhoneSpeechOptions) {}

  private get plugin(): NativeSpeechPlugin {
    return this.options.plugin;
  }

  private async hasPermission(): Promise<boolean> {
    try {
      return (await this.plugin.hasPermission()).granted;
    } catch {
      return false;
    }
  }

  // phone_speech.dart: _init. The one initialize in flight: concurrent callers wait for the
  // same answer. A false answer or a throw clears it, so a later turn may try again.
  private init(): Promise<boolean> {
    if (this.ready) return Promise.resolve(true);
    return (this.initializing ??= this.initOnce());
  }

  private async initOnce(): Promise<boolean> {
    try {
      this.ready = await this.initializePlugin();
      if (this.ready) this.options.onPermissionGranted?.();
    } catch {
      this.ready = false;
    }
    if (!this.ready) this.initializing = null;
    return this.ready;
  }

  private async initializePlugin(): Promise<boolean> {
    if (this.disposed) return false;
    await this.addListeners();
    const asks = !(await this.hasPermission());
    // disposed while waiting: nothing is asked
    if (this.isDisposed()) return false;
    const initialize = () => this.plugin.initialize();
    if (!asks) return (await initialize()).available;
    this.options.onPermissionRequest?.();
    const during = this.options.duringPermissionRequest;
    return (await (during === undefined ? initialize() : during(initialize))).available;
  }

  // Read through a method: dispose may run while a call is awaited.
  private isDisposed(): boolean {
    return this.disposed;
  }

  /** Removes the native listeners, also those still being added. Nothing is asked after this. */
  dispose(): void {
    this.disposed = true;
    for (const remove of this.removers.splice(0)) remove();
  }

  // One listener of each kind for the plugin's life.
  private async addListeners(): Promise<void> {
    if (this.listening) return;
    this.listening = true;
    try {
      const registrations = [
        this.plugin.addListener('status', (event) => {
          this.deliver((rec) => rec.status(event.sessionId, event.status));
        }),
        this.plugin.addListener('result', (event) => {
          this.deliver((rec) =>
            rec.receive(
              event.sessionId,
              event.alternates,
              event.confidence ?? null,
              event.hasConfidenceRating,
            ),
          );
        }),
        this.plugin.addListener('outcome', (event) => {
          this.deliver((rec) => rec.outcome(event.sessionId, event.error ?? null));
        }),
      ];
      this.removers.push(...registrations.map(remover));
      await Promise.all(registrations);
    } catch (error) {
      this.listening = false;
      throw error;
    }
  }

  // A recogniser's handler says false for an event of a session that is not its live one.
  private deliver(handle: (recognizer: PluginRecognizer) => boolean): void {
    if (this.current === null || !handle(this.current)) this.options.onStale?.();
  }

  // phone_speech.dart: supportsOnDevice
  async supportsOnDevice(localeId: string | null = null): Promise<boolean> {
    if (this.deviceLacksOnDevice) return false;
    if (localeId !== null && this.unsupportedOnDeviceLocales.has(localeId)) return false;
    const check = this.options.onDeviceSupported;
    if (check === undefined) return true;
    try {
      return await check(localeId);
    } catch {
      return false;
    }
  }

  private markOnDeviceUnsupported(localeId: string): void {
    if (localeId === '') this.deviceLacksOnDevice = true;
    else this.unsupportedOnDeviceLocales.add(localeId);
  }

  // phone_speech.dart: online
  async online(): Promise<boolean> {
    if (await this.supportsOnDevice()) return true;
    const probe = this.options.onlineProbe;
    if (probe === undefined) return true;
    try {
      return await probe();
    } catch {
      return false;
    }
  }

  // phone_speech.dart: micDenied. Asked for and refused, or there is no recogniser. Before it was
  // ever asked for, it is not denied: the first listen asks.
  async micDenied(): Promise<boolean> {
    if (this.ready) return false;
    if (this.asked && !(await this.hasPermission())) return true;
    if (await this.hasPermission()) return !(await this.init());
    return false;
  }

  // phone_speech.dart: micGranted
  async micGranted(): Promise<boolean> {
    if (!(await this.hasPermission())) return false;
    return this.init();
  }

  /** One recogniser, as the listener makes them for its turns. */
  recognizer(): Recognizer {
    return new PluginRecognizer(this.internals);
  }

  listener(): SpeechListener {
    return new RecognizerSpeechListener({
      makeRecognizer: () => this.recognizer(),
      online: () => this.online(),
      micDenied: () => this.micDenied(),
      micGranted: () => this.micGranted(),
      latch: this.latch,
      afterRecognition: () => undefined,
      nowMs: this.options.nowMs ?? (() => performance.now()),
      ...(this.options.startTimer === undefined ? {} : { startTimer: this.options.startTimer }),
    });
  }

  // What the recognisers share of this object.
  private readonly internals: Internals = {
    plugin: () => this.plugin,
    attempt: () => this.attempt,
    nextAttempt: () => (this.attempt = takeNativeId(this.plugin, 1)),
    listeningSeen: () => this.listeningSeen,
    setListeningSeen: (value) => {
      this.listeningSeen = value;
    },
    current: () => this.current,
    setCurrent: (value) => {
      this.current = value;
    },
    markAsked: () => {
      this.asked = true;
    },
    init: () => this.init(),
    hasPermission: () => this.hasPermission(),
    supportsOnDevice: (localeId) => this.supportsOnDevice(localeId),
    markOnDeviceUnsupported: (localeId) => {
      this.markOnDeviceUnsupported(localeId);
    },
  };
}

interface Internals {
  plugin(): NativeSpeechPlugin;
  attempt(): number;
  nextAttempt(): number;
  listeningSeen(): number;
  setListeningSeen(value: number): void;
  current(): PluginRecognizer | null;
  setCurrent(value: PluginRecognizer | null): void;
  markAsked(): void;
  init(): Promise<boolean>;
  hasPermission(): Promise<boolean>;
  supportsOnDevice(localeId: string | null): Promise<boolean>;
  markOnDeviceUnsupported(localeId: string): void;
}

const ON_DEVICE_ERRORS = new Set([
  'onDeviceError',
  'error_language_unavailable',
  'error_language_not_supported',
  'error_assets_not_installed',
  'error_listen_failed',
]);

const ignore = (): void => undefined;

// phone_speech.dart: _PluginRecognizer
class PluginRecognizer implements Recognizer {
  lang = '';
  maxAlternatives = 5;
  interimResults = false;
  continuous = false;
  onspeechstart: (() => void) | null = null;
  onspeechend: (() => void) | null = null;
  onaudioend: (() => void) | null = null;
  onaudiostart: (() => void) | null = null;
  onattemptstart: (() => void) | null = null;
  onresult: ((alternatives: readonly string[], confidence: number | null) => void) | null = null;
  onerror: ((error: string | null) => void) | null = null;
  onend: (() => void) | null = null;

  private ended = false;
  private usedOnDevice = false;
  private retriedWithoutOnDevice = false;
  private myAttempt = 0;
  // The live attempt's audio is over: the turn called stop, or its notListening came.
  private audioOver = false;

  constructor(private readonly owner: Internals) {}

  // The session is the owner's current attempt, this recogniser's, and not over.
  private live(id: number): boolean {
    return id === this.owner.attempt() && id === this.myAttempt && !this.ended;
  }

  // Only the owner of the phone's one recogniser changes the owner's counters or calls native.
  private get owns(): boolean {
    return this.owner.current() === this;
  }

  private finish(): void {
    if (this.ended) return;
    this.ended = true;
    if (this.owns) {
      this.owner.nextAttempt();
      this.owner.setListeningSeen(0);
      this.owner.setCurrent(null);
    }
    this.onend?.();
  }

  // A newer recogniser took over: this one ends at once, touching neither counters nor native.
  private superseded(): void {
    if (this.ended) return;
    this.onerror?.('aborted');
    this.finish();
  }

  status(id: number, status: string): boolean {
    if (!this.live(id)) return false;
    if (status === 'listening') {
      if (this.owner.listeningSeen() !== this.myAttempt) {
        this.owner.setListeningSeen(this.myAttempt);
        this.onaudiostart?.();
      }
    } else if (status === 'notListening') {
      if (this.owner.listeningSeen() === this.myAttempt) {
        this.audioOver = true;
        this.onspeechend?.();
        this.onaudioend?.();
      }
    } else if (status === 'done') {
      this.outcome(id, null);
    }
    return true;
  }

  // The session's one terminal, with its error first.
  outcome(id: number, error: string | null): boolean {
    if (!this.live(id)) return false;
    if (error !== null) {
      if (this.usedOnDevice && !this.retriedWithoutOnDevice && ON_DEVICE_ERRORS.has(error)) {
        if (this.audioOver) {
          // The turn has stopped listening: a retry would open the mic behind its "thinking"
          // screen. The next turn goes straight to the network recogniser.
          this.owner.markOnDeviceUnsupported(this.lang);
          this.onerror?.('no-speech');
          this.finish();
          return true;
        }
        this.retriedWithoutOnDevice = true;
        this.usedOnDevice = false;
        this.owner.markOnDeviceUnsupported(this.lang);
        void this.beginAttempt(false, true);
        return true;
      }
      this.onerror?.(webSpeechError(error));
      this.finish();
      return true;
    }
    // A terminal of a session that never listened is left to the audio-start watchdog.
    if (this.owner.listeningSeen() === this.myAttempt) this.finish();
    return true;
  }

  receive(
    id: number,
    alternates: readonly string[],
    confidence: number | null,
    hasRating: boolean,
  ): boolean {
    if (!this.live(id)) return false;
    const alternatives = alternates.slice(0, Math.max(1, this.maxAlternatives));
    const top =
      alternatives.length === 0 ? null : normalizeConfidence(confidence, hasRating);
    this.onresult?.(alternatives, top);
    return true;
  }

  start(): void {
    // Ownership is taken here, before anything yields: the previous recogniser's live session is
    // sealed and its native session released (the cancel is queued ahead of this one's listen).
    const previous = this.owner.current();
    this.owner.setCurrent(this);
    this.owner.nextAttempt();
    this.owner.setListeningSeen(0);
    void this.owner.plugin().cancel().catch(ignore);
    if (previous !== null && previous !== this) previous.superseded();
    void this.go();
  }

  // Ended, or a newer recogniser owns the phone's recogniser: nothing more happens here.
  private stale(): boolean {
    return this.ended || !this.owns;
  }

  private async go(): Promise<void> {
    this.owner.markAsked();
    if (!(await this.owner.init())) {
      const permitted = await this.owner.hasPermission();
      if (this.stale()) return;
      this.onerror?.(permitted ? 'service-not-allowed' : 'not-allowed');
      this.finish();
      return;
    }
    if (this.stale()) return;
    const onDevice = await this.owner.supportsOnDevice(this.lang === '' ? null : this.lang);
    if (this.stale()) return;
    this.usedOnDevice = onDevice;
    await this.beginAttempt(onDevice, false);
  }

  private async beginAttempt(onDevice: boolean, retry: boolean): Promise<void> {
    const my = this.owner.nextAttempt();
    this.owner.setListeningSeen(0);
    this.audioOver = false;
    if (retry) this.onattemptstart?.();
    await this.owner.plugin().cancel().catch(ignore);
    if (this.stale() || this.owner.attempt() !== my) return;
    this.myAttempt = my;
    try {
      await this.owner.plugin().listen({ sessionId: my, localeId: this.lang, onDevice });
      if (this.hasEnded()) void this.owner.plugin().cancel({ sessionId: my }).catch(ignore);
    } catch (error) {
      const raw = errorCode(error);
      const code = raw === 'UNIMPLEMENTED' ? null : raw;
      const current = !this.stale() && this.owner.attempt() === my;
      if (
        onDevice &&
        !this.retriedWithoutOnDevice &&
        current &&
        (code === null || ON_DEVICE_ERRORS.has(code))
      ) {
        this.retriedWithoutOnDevice = true;
        this.usedOnDevice = false;
        this.owner.markOnDeviceUnsupported(this.lang);
        await this.beginAttempt(false, true);
        return;
      }
      if (!current) return;
      this.onerror?.(code !== null ? webSpeechError(code) : 'service-not-allowed');
      this.finish();
    }
  }

  // Read through a method: the turn may have ended while a call was awaited.
  private hasEnded(): boolean {
    return this.ended;
  }

  stop(): void {
    if (this.myAttempt !== 0) this.audioOver = true;
    const options = this.myAttempt === 0 ? undefined : { sessionId: this.myAttempt };
    void this.owner.plugin().stop(options).catch(ignore);
  }

  abort(): void {
    if (this.owns) {
      this.owner.nextAttempt();
      this.owner.setListeningSeen(0);
      void this.owner.plugin().cancel().catch(ignore);
    }
    // the browser's "end" comes after abort returns
    queueMicrotask(() => {
      this.finish();
    });
  }
}
