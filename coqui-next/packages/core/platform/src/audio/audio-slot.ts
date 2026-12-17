// The one audio activity: generation numbers, preemption, interruption and the order of starts and
// stops. It knows nothing about clips or microphones; the coordinator gives it what to start and
// how to stop it.
//
// A request ends the activity before it at once (its caller's promise settles and its stop is
// called in the same tick), then starts when that stop and the session restore are done. Those are
// bounded, so a hung native stop cannot block: after the timeout the old activity is abandoned and
// its later callbacks are stale.
import { serialQueue } from '../serial';
import { startTimeout, within, type StartTimer } from './timers';

export type AudioActivityKind = 'clip' | 'listening' | 'speaking' | 'capture' | 'call';

export type AudioState = 'idle' | AudioActivityKind | 'interrupted';

/** Why the slot ended an activity that had not finished by itself. */
export type EndReason = 'cancelled' | 'interrupted';

export interface AudioLease {
  readonly generation: number;
  readonly kind: AudioActivityKind;
  /** Whether this activity still owns the audio. Every callback asks first. */
  current(): boolean;
  /** Ends the activity. Resolves when the audio is ready for the next one. */
  release(): Promise<void>;
}

/** Starts an activity and returns how to stop it. */
export type Begin = (lease: AudioLease) => () => unknown;

export class Activity {
  generation = 0;
  /** The slot ended it (preempted, cancelled or interrupted). */
  dropped = false;
  over = false;
  halt: () => unknown = () => undefined;

  constructor(
    readonly kind: AudioActivityKind,
    private readonly onDropped: (why: EndReason) => void,
  ) {}

  drop(why: EndReason): void {
    if (this.over) return;
    this.over = true;
    this.dropped = true;
    this.onDropped(why);
  }
}

export interface AudioSlotOptions {
  /** Puts the playback session back and resumes the audio context after a mic use or speech. */
  restore: () => Promise<unknown>;
  /** The longest a stop and a restore may hold the next activity. */
  stopTimeoutMs: number;
  startTimer?: StartTimer;
}

export class AudioSlot {
  state: AudioState = 'idle';
  generation = 0;
  staleDropped = 0;
  private current: Activity | null = null;
  private pending: Activity | null = null;
  private backgrounded = false;
  /** Generations of the activities whose own permission request is not answered yet. */
  private readonly held = new Set<number>();
  private busy = 0;
  private readonly queue = serialQueue();
  private readonly listeners = new Set<(state: AudioState) => void>();

  constructor(private readonly options: AudioSlotOptions) {}

  onStateChange(listener: (state: AudioState) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  dropStale(): void {
    this.staleDropped++;
  }

  private setState(state: AudioState): void {
    if (state === this.state) return;
    this.state = state;
    for (const listener of [...this.listeners]) {
      try {
        listener(state);
      } catch {
        // a listener's failure is not the audio's
      }
    }
  }

  /**
   * The app left the foreground: every request from now on ends at once, and so does what runs,
   * unless it is held. A held activity lasts until its hold is released or something ends it.
   */
  background(): void {
    this.backgrounded = true;
    if (this.current !== null && this.held.has(this.current.generation)) return;
    this.interrupt(true);
  }

  /**
   * Keeps this activity, and no other, through a background while its permission request is
   * unanswered. Returns the release: if the app is still in the background and the activity still
   * owns the audio, it is interrupted; otherwise the release changes nothing.
   */
  hold(lease: AudioLease): () => void {
    const { generation } = lease;
    this.held.add(generation);
    return () => {
      this.held.delete(generation);
      if (this.backgrounded && this.current?.generation === generation) this.interrupt(true);
    };
  }

  /** While the app is in the background every request ends at once. */
  request(kind: AudioActivityKind, begin: Begin, onDropped: (why: EndReason) => void): Activity {
    const activity = new Activity(kind, onDropped);
    if (this.backgrounded) {
      activity.drop('interrupted');
      return activity;
    }
    activity.generation = ++this.generation;
    this.dropPending('cancelled');
    this.dropCurrent('cancelled', true);
    // the slot is this activity's before anyone is told: a listener may end or replace it
    this.pending = activity;
    this.setState(kind);
    if (this.busy === 0) {
      this.startPending(activity, begin);
    } else if (this.pending === activity) {
      void this.transition(() => {
        this.startPending(activity, begin);
        return Promise.resolve();
      });
    }
    return activity;
  }

  // Starts the activity only while the slot is still its own.
  private startPending(activity: Activity, begin: Begin): void {
    if (this.pending !== activity) return;
    this.pending = null;
    this.activate(activity, begin);
  }

  /** The caller stops its own activity; anything else is left alone. */
  cancel(activity: Activity): void {
    if (this.current !== activity && this.pending !== activity) return;
    this.generation++;
    if (this.current === activity) this.dropCurrent('cancelled', !this.backgrounded);
    else this.dropPending('cancelled');
    this.setState(this.restingState());
  }

  // Where an activity that ended leaves the slot. A held one may end in the background: the app is
  // then interrupted, and the session is restored by resume.
  private restingState(): AudioState {
    return this.backgrounded ? 'interrupted' : 'idle';
  }

  /** Ends this activity, and only it, as `why` (its mic was lost). Anything else is left alone. */
  endActivity(activity: Activity, why: EndReason): void {
    if (this.current !== activity) return;
    this.generation++;
    this.dropCurrent(why, !this.backgrounded);
    this.setState(this.restingState());
  }

  cancelKind(kind: AudioActivityKind): void {
    const activity = this.pending ?? this.current;
    if (activity?.kind === kind) this.cancel(activity);
  }

  /** Ends whatever runs. Nothing restarts by itself. */
  interrupt(background: boolean): void {
    if (background) this.backgrounded = true;
    this.generation++;
    this.dropPending('interrupted');
    // the session is restored by resume, not while something else holds it
    this.dropCurrent('interrupted', false);
    this.setState('interrupted');
  }

  resume(foreground: boolean): void {
    if (foreground) this.backgrounded = false;
    if (this.backgrounded || this.state !== 'interrupted') return;
    // the restore is queued before anyone hears of `idle`, so what they start waits for it
    void this.cleanUp(undefined, true);
    this.setState('idle');
  }

  private activate(activity: Activity, begin: Begin): void {
    if (activity.over) return;
    this.current = activity;
    let halt: () => unknown;
    try {
      halt = begin(this.lease(activity));
    } catch {
      this.cancel(activity);
      return;
    }
    // it may have been dropped while it was starting
    if (this.wasDropped(activity)) void this.halted(halt);
    else activity.halt = halt;
  }

  private wasDropped(activity: Activity): boolean {
    return activity.dropped;
  }

  private lease(activity: Activity): AudioLease {
    return {
      generation: activity.generation,
      kind: activity.kind,
      current: () => this.current === activity,
      release: () => this.complete(activity),
    };
  }

  private complete(activity: Activity): Promise<void> {
    if (this.current !== activity) return Promise.resolve();
    this.current = null;
    activity.over = true;
    // the restore is queued before anyone hears of `idle`, so what they start waits for it
    const ready =
      activity.kind === 'clip' || this.backgrounded
        ? Promise.resolve()
        : this.cleanUp(undefined, true);
    this.setState(this.restingState());
    return ready;
  }

  private dropPending(why: EndReason): void {
    const activity = this.pending;
    this.pending = null;
    activity?.drop(why);
  }

  private dropCurrent(why: EndReason, restore: boolean): void {
    const activity = this.current;
    if (activity === null) return;
    this.current = null;
    activity.drop(why);
    void this.cleanUp(this.halted(activity.halt), restore && activity.kind !== 'clip');
  }

  private halted(halt: () => unknown): Promise<unknown> {
    try {
      return Promise.resolve(halt());
    } catch {
      return Promise.resolve();
    }
  }

  // The stop was called and the restore is called here, at once: native sees them before anything
  // the next activity sends. Only the waiting is queued.
  private cleanUp(stopped: Promise<unknown> | undefined, restore: boolean): Promise<void> {
    const restored = restore ? this.options.restore() : undefined;
    const work = Promise.allSettled([stopped, restored]).then(() => undefined);
    return this.transition(() =>
      within(
        work,
        this.options.stopTimeoutMs,
        undefined,
        this.options.startTimer ?? startTimeout,
      ),
    );
  }

  private transition(task: () => Promise<void>): Promise<void> {
    this.busy++;
    return this.queue(task).finally(() => {
      this.busy--;
    });
  }
}
