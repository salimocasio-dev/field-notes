import type { ClipPlayer, PhoneVoice } from '@coqui/contracts';
import type { Clip } from './items';

const LOAD_LIMIT_MS = 8_000;
const PLAY_LIMIT_MS = 20_000;

/** Resolves after cancellation or a deadline even when the host leaves its promise pending. */
export function settledWithin<T>(work: Promise<T>, signal: AbortSignal, ms: number, fallback: T): Promise<T> {
  return new Promise((resolve) => {
    if (signal.aborted) {
      // A rejected host promise still needs a handler after cancellation.
      void work.catch(() => undefined);
      resolve(fallback);
      return;
    }
    const finish = (value: T) => {
      clearTimeout(timer);
      signal.removeEventListener('abort', abort);
      resolve(value);
    };
    const abort = () => { finish(fallback); };
    const timer = setTimeout(abort, ms);
    signal.addEventListener('abort', abort, { once: true });
    void work.then(finish, abort);
  });
}

/** Owns the sound requested by this screen and invalidates it before another sound or item. */
export class ReviewMedia {
  readonly #ready = new Map<string, Promise<boolean>>();
  #play: AbortController | null = null;
  #stop = Promise.resolve();
  #source: 'recording' | 'voice' | null = null;

  constructor(
    private readonly audio: ClipPlayer,
    private readonly voice: PhoneVoice | undefined,
    private readonly locale: string,
  ) {}

  ready(clip: Clip): Promise<boolean> {
    if (clip.voice !== undefined) return Promise.resolve(this.voice?.canSpeak(this.locale) ?? false);
    const pending = this.#ready.get(clip.id);
    if (pending) return pending;
    const id = clip.id;
    const request = Promise.resolve().then(() => this.audio.preload([id]))
      .then((failed) => !failed.includes(id), () => false);
    this.#ready.set(id, request);
    void request.then((ok) => {
      if (!ok && this.#ready.get(id) === request) this.#ready.delete(id);
    });
    return request;
  }

  async allReady(clips: readonly Clip[], signal: AbortSignal): Promise<boolean> {
    const ready = await settledWithin(Promise.all(clips.map((clip) => this.ready(clip))), signal, LOAD_LIMIT_MS, []);
    return !signal.aborted && ready.length === clips.length && ready.every(Boolean);
  }

  async play(clip: Clip, item: AbortSignal): Promise<boolean> {
    if (item.aborted) return false;
    void this.stop();
    const turn = new AbortController();
    this.#play = turn;
    const abort = () => {
      if (this.#play === turn) void this.stop();
    };
    item.addEventListener('abort', abort, { once: true });
    try {
      const stopped = await settledWithin(this.#stop.then(() => true), turn.signal, LOAD_LIMIT_MS, false);
      if (!stopped || !await this.allReady([clip], turn.signal)) return false;
      // The player mutes recordings at the master gain. They still finish normally.
      const { aborted } = turn.signal;
      if (aborted || (clip.voice !== undefined && this.audio.muted)) return false;
      this.#source = clip.voice === undefined ? 'recording' : 'voice';
      const playing = Promise.resolve().then(() => {
        if (turn.signal.aborted) return false;
        return clip.voice === undefined ? this.audio.play(clip.id, PLAY_LIMIT_MS) :
          this.voice?.speak(clip.voice, this.locale) ?? false;
      });
      const status = { ended: false };
      const completion = playing.then((value) => {
        status.ended = true;
        return value;
      }, () => {
        status.ended = true;
        return false;
      });
      const played = await settledWithin(completion, turn.signal, PLAY_LIMIT_MS + 100, false);
      if (!status.ended && this.#play === turn) void this.stop();
      // Some hosts complete a preloaded recording immediately when the gain is zero.
      return !turn.signal.aborted && (played || (clip.voice === undefined && this.audio.muted));
    } finally {
      item.removeEventListener('abort', abort);
      if (this.#play === turn) {
        this.#source = null;
        this.#play = null;
      }
    }
  }

  stopVoice(): void {
    if (this.#source === 'voice') void this.stop();
  }

  stop(): Promise<void> {
    const source = this.#source;
    this.#source = null;
    this.#play?.abort();
    this.#play = null;
    if (source) {
      this.#stop = Promise.all([
        this.#stop,
        Promise.resolve().then(() => source === 'voice' ? this.voice?.stop() : this.audio.stop())
          .catch(() => undefined),
      ]).then(() => undefined);
    }
    return this.#stop;
  }
}
