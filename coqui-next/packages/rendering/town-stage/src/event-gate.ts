/**
 * Delivers events only once the owner's state is consistent. While a transition runs (`begin`
 * to `end`, or inside `run`), `emit` queues; when the outermost transition ends the queue is
 * delivered one event at a time, in order. A subscriber that sends a command from an event
 * therefore always sees the finished state, and one that disposes the owner is the last thing
 * that runs.
 */
export class EventGate<T> {
  private depth = 0;
  private readonly queue: T[] = [];
  private readonly deliver: (event: T) => void;

  constructor(deliver: (event: T) => void) {
    this.deliver = deliver;
  }

  emit(event: T): void {
    if (this.depth > 0) {
      this.queue.push(event);
      return;
    }
    this.deliver(event);
  }

  begin(): void {
    this.depth += 1;
  }

  end(): void {
    this.depth -= 1;
    if (this.depth > 0) return;
    for (let event = this.queue.shift(); event !== undefined; event = this.queue.shift()) {
      this.deliver(event);
    }
  }

  run<R>(fn: () => R): R {
    this.begin();
    try {
      return fn();
    } finally {
      this.end();
    }
  }
}

/** The segments of an async task: its synchronous stretches hold events, its awaits do not. */
export interface GateSegments {
  readonly resume: () => void;
  readonly pause: () => void;
}

/**
 * A stage's event channel: its subscribers, the startup events queued before anyone listens,
 * and the gate that holds events back while the stage is mid-transition.
 */
export class StageEventBus<T> {
  private readonly listeners = new Set<(event: T) => void>();
  private readonly startup: T[] = [];
  private startupScheduled = false;
  private readonly gate: EventGate<T>;
  private readonly isDisposed: () => boolean;

  constructor(isDisposed: () => boolean) {
    this.isDisposed = isDisposed;
    this.gate = new EventGate<T>((event) => {
      for (const listener of [...this.listeners]) listener(event);
    });
  }

  emit(event: T): void {
    this.gate.emit(event);
  }

  run<R>(fn: () => R): R {
    return this.gate.run(fn);
  }

  /** Segment control for an async task (see `GateSegments`); the caller pauses when done. */
  segments(): GateSegments {
    let open = false;
    return {
      resume: (): void => {
        if (!open) {
          open = true;
          this.gate.begin();
        }
      },
      pause: (): void => {
        if (open) {
          open = false;
          this.gate.end();
        }
      },
    };
  }

  queueStartup(event: T): void {
    this.startup.push(event);
    this.scheduleStartupFlush();
  }

  clearStartup(): void {
    this.startup.length = 0;
  }

  subscribe(listener: (event: T) => void): () => void {
    const subscription = (event: T): void => {
      listener(event);
    };
    this.listeners.add(subscription);
    if (this.startup.length > 0) this.scheduleStartupFlush();
    return () => {
      this.listeners.delete(subscription);
    };
  }

  private scheduleStartupFlush(): void {
    if (this.startupScheduled) return;
    this.startupScheduled = true;
    queueMicrotask(() => {
      this.startupScheduled = false;
      if (this.isDisposed() || this.listeners.size === 0 || this.startup.length === 0) return;
      for (const event of this.startup.splice(0, this.startup.length)) this.emit(event);
    });
  }
}
