import type { ClipPlayer, Haptics, PhoneVoice } from '@coqui/contracts';

export interface ClipLoopSnapshot {
  readonly playing: string | null;
  readonly speaking: string | null;
  readonly isActive: boolean;
}

export function stopPhoneVoice(voice: PhoneVoice | null | undefined): void {
  if (voice === undefined || voice === null) return;
  try {
    void voice.stop().catch(() => undefined);
  } catch {
    // Stopping the phone's voice is best-effort and must not block sheet close.
  }
}

export class ClipLoop {
  readonly clips: ClipPlayer;
  readonly haptics: Haptics;
  readonly phoneVoice: PhoneVoice | null;

  private loopId = 0;
  private disposed = false;
  private playingId: string | null = null;
  private speakingText: string | null = null;
  private readonly readyCache = new Map<string, Promise<boolean>>();
  private readonly listeners = new Set<() => void>();
  private snapshot: ClipLoopSnapshot = Object.freeze({
    playing: null,
    speaking: null,
    isActive: false,
  });

  constructor(options: {
    readonly clips: ClipPlayer;
    readonly haptics: Haptics;
    readonly phoneVoice?: PhoneVoice | null;
  }) {
    this.clips = options.clips;
    this.haptics = options.haptics;
    this.phoneVoice = options.phoneVoice ?? null;
  }

  readonly subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  readonly getSnapshot = (): ClipLoopSnapshot => this.snapshot;

  get playing(): string | null {
    return this.playingId;
  }

  get speaking(): string | null {
    return this.speakingText;
  }

  get isActive(): boolean {
    return this.playingId !== null || this.speakingText !== null;
  }

  canSpeak(locale: string): boolean {
    const voice = this.phoneVoice;
    if (voice === null) return false;
    try {
      return voice.canSpeak(locale);
    } catch {
      return false;
    }
  }

  ready(clipId: string): Promise<boolean> {
    const existing = this.readyCache.get(clipId);
    if (existing !== undefined) return existing;
    const promise = (async (): Promise<boolean> => {
      try {
        const missing = await this.clips.preload([clipId]);
        return !missing.includes(clipId);
      } catch {
        return false;
      }
    })();
    this.readyCache.set(clipId, promise);
    return promise;
  }

  toggle(clipId: string): void {
    this.haptics.tick();
    const was = this.playingId === clipId;
    this.stopNow();
    if (was) return;
    this.loopId += 1;
    const k = this.loopId;
    this.setState(clipId, null);
    void (async () => {
      const isReady = await this.ready(clipId);
      if (this.loopId !== k) return;
      if (!isReady) {
        this.setState(null, null);
        return;
      }
      try {
        await this.clips.play(clipId);
      } catch {
        // A clip that fails to play just ends.
      }
      if (this.loopId === k) this.setState(null, null);
    })();
  }

  toggleSpeak(text: string, locale: string): void {
    this.haptics.tick();
    const was = this.speakingText === text;
    if (was) {
      this.stopNow();
      return;
    }
    const voice = this.phoneVoice;
    if (voice === null || this.clips.muted || !this.canSpeak(locale)) {
      this.stopNow();
      return;
    }
    this.loopId += 1;
    const k = this.loopId;
    try {
      void this.clips.stop().catch(() => undefined);
    } catch {
      // Best effort stop.
    }
    this.setState(null, text);
    try {
      void voice.speak(text, locale).then(
        () => {
          if (this.loopId === k) this.setState(null, null);
        },
        () => {
          if (this.loopId === k) this.setState(null, null);
        },
      );
    } catch {
      if (this.loopId === k) this.setState(null, null);
    }
  }

  stopNow(): void {
    this.loopId += 1;
    try {
      void this.clips.stop().catch(() => undefined);
    } catch {
      // Best effort stop.
    }
    stopPhoneVoice(this.phoneVoice);
    this.setState(null, null);
  }

  closed(): void {
    if (this.disposed) return;
    this.loopId += 1;
    try {
      void this.clips.stop().catch(() => undefined);
    } catch {
      // Best effort stop.
    }
    stopPhoneVoice(this.phoneVoice);
    this.playingId = null;
    this.speakingText = null;
    this.snapshot = Object.freeze({ playing: null, speaking: null, isActive: false });
  }

  dispose(): void {
    this.closed();
    this.disposed = true;
    this.listeners.clear();
  }

  private setState(playing: string | null, speaking: string | null): void {
    if (this.disposed || (this.playingId === playing && this.speakingText === speaking)) return;
    this.playingId = playing;
    this.speakingText = speaking;
    this.snapshot = Object.freeze({
      playing,
      speaking,
      isActive: playing !== null || speaking !== null,
    });
    for (const listener of [...this.listeners]) listener();
  }
}
