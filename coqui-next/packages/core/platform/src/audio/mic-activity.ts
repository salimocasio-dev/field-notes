// The duplex microphone activities: a plain capture and a call. Each is one activity of the audio
// slot; the coordinator gives this class what it needs from its own state.
import { deferred, type Deferred } from './timers';
import type { Activity, AudioLease, AudioSlot, EndReason } from './audio-slot';
import {
  captureError,
  type CaptureError,
  type MicCaptureSource,
  type OpenMic,
} from './mic-capture';
import type { AudioSessionMode } from './native-audio-plugins';

export type CaptureResult =
  | { readonly ok: true; readonly stream: MediaStream; stop(): Promise<void> }
  | { readonly ok: false; readonly error: CaptureError };

export interface MicCapture {
  /** Never rejects. */
  start(): Promise<CaptureResult>;
}

export type CallAudioResult =
  | {
      readonly ok: true;
      readonly stream: MediaStream;
      /** Resolves only when the coordinator ends the call's audio itself; never after `stop()`. */
      readonly ended: Promise<EndReason>;
      stop(): Promise<void>;
    }
  | { readonly ok: false; readonly error: CaptureError };

export interface CallAudio {
  /**
   * Never rejects. When `signal` aborts before the result is in, the activity is cancelled at
   * once (no permission prompt starts if it had not) and the result is `{ ok: false, error:
   * 'aborted' }`; a microphone that opens after that is stopped and its lease released.
   */
  start(signal?: AbortSignal): Promise<CallAudioResult>;
}

type MicOutcome =
  | { readonly ok: true; readonly mic: OpenMic; readonly lease: AudioLease }
  | { readonly ok: false; readonly error: CaptureError };

export interface MicHost {
  readonly slot: AudioSlot;
  readonly capture: MicCaptureSource;
  setMode(mode: AudioSessionMode): Promise<void>;
  /** Whether opening the mic may ask the learner; such a request is counted. */
  mayAsk(): Promise<boolean>;
  asking<T>(lease: AudioLease, request: () => Promise<T>): Promise<T>;
  /** Delivers the value and ends the activity, unless it is over already (then it is stale). */
  settle(lease: AudioLease, deliver: () => void): void;
  /** The microphone was opened: the learner has given the permission. */
  granted(): void;
}

export class MicActivities {
  constructor(private readonly host: MicHost) {}

  startCapture(): Promise<CaptureResult> {
    return this.requestMic('capture', () => undefined, undefined).then(
      (outcome): CaptureResult =>
        outcome.ok
          ? {
              ok: true,
              stream: outcome.mic.stream,
              stop: () => {
                outcome.mic.stop();
                return outcome.lease.release();
              },
            }
          : outcome,
    );
  }

  startCall(signal: AbortSignal | undefined): Promise<CallAudioResult> {
    const ended = deferred<EndReason>();
    return this.requestMic(
      'call',
      (why) => {
        ended.resolve(why);
      },
      signal,
    ).then(
      (outcome): CallAudioResult =>
        outcome.ok
          ? {
              ok: true,
              stream: outcome.mic.stream,
              ended: ended.promise,
              stop: () => {
                outcome.mic.stop();
                return outcome.lease.release();
              },
            }
          : outcome,
    );
  }

  // One duplex microphone activity. `onEnded` hears of the slot ending it after it started.
  private requestMic(
    kind: 'capture' | 'call',
    onEnded: (why: EndReason) => void,
    signal: AbortSignal | undefined,
  ): Promise<MicOutcome> {
    const isAborted = (): boolean => signal?.aborted === true;
    if (isAborted()) return Promise.resolve({ ok: false, error: 'aborted' });
    const done = deferred<MicOutcome>();
    const ref: { activity: Activity | null; aborted: boolean } = { activity: null, aborted: false };
    // The listener is there before the request: the request announces the activity at once, and a
    // listener of that announcement may abort.
    const abort = (): void => {
      ref.aborted = true;
      if (ref.activity !== null) this.host.slot.cancel(ref.activity);
      done.resolve({ ok: false, error: 'aborted' });
    };
    signal?.addEventListener('abort', abort, { once: true });
    void done.promise.then(() => {
      signal?.removeEventListener('abort', abort);
    });
    ref.activity = this.host.slot.request(
      kind,
      (lease) => {
        const holder: { mic: OpenMic | null } = { mic: null };
        void this.openMic(lease, holder, done, kind === 'call' ? ref : null);
        return () => {
          holder.mic?.stop();
        };
      },
      (why) => {
        done.resolve({ ok: false, error: 'aborted' });
        onEnded(why);
      },
    );
    // aborted while the request was being announced
    if (ref.aborted || isAborted()) abort();
    return done.promise;
  }

  private async openMic(
    lease: AudioLease,
    holder: { mic: OpenMic | null },
    done: Deferred<MicOutcome>,
    watch: { activity: Activity | null } | null,
  ): Promise<void> {
    await this.host.setMode('duplex');
    if (!lease.current()) return;
    const mayAsk = await this.host.mayAsk();
    if (!lease.current()) return;
    let opened: OpenMic;
    try {
      const open = () => this.host.capture.open();
      opened = await (mayAsk ? this.host.asking(lease, open) : open());
    } catch (error) {
      this.host.settle(lease, () => {
        done.resolve({ ok: false, error: captureError(error) });
      });
      return;
    }
    if (!lease.current()) {
      opened.stop();
      this.host.slot.dropStale();
      return;
    }
    const mic = watch === null ? opened : this.watchTracks(opened, watch);
    holder.mic = mic;
    this.host.granted();
    done.resolve({ ok: true, mic, lease });
    // a track that is ended already is a lost microphone
    if (watch !== null && opened.stream.getTracks().some((track) => track.readyState === 'ended')) {
      this.endLost(watch);
    }
  }

  // A call's microphone track that ends (unplugged, taken by the system) ends the call's audio.
  private watchTracks(mic: OpenMic, watch: { activity: Activity | null }): OpenMic {
    const tracks = mic.stream.getTracks();
    const lost = (): void => {
      this.endLost(watch);
    };
    for (const track of tracks) track.addEventListener('ended', lost);
    return {
      stream: mic.stream,
      stop: () => {
        for (const track of tracks) track.removeEventListener('ended', lost);
        mic.stop();
      },
    };
  }

  private endLost(watch: { activity: Activity | null }): void {
    if (watch.activity !== null) this.host.slot.endActivity(watch.activity, 'interrupted');
  }
}
