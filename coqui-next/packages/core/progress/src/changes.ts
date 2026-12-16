import type { Subscribable } from '@coqui/contracts';

/** Dart's broadcast stream delivers saves asynchronously and keeps subscriptions independent. */
export class Changes implements Subscribable<void> {
  private readonly subscriptions = new Set<() => void>();
  private closed = false;

  subscribe(listener: () => void): () => void {
    const deliver = () => {
      listener();
    };
    if (!this.closed) this.subscriptions.add(deliver);
    return () => {
      this.subscriptions.delete(deliver);
    };
  }

  emit(): void {
    if (this.closed) return;
    for (const subscription of this.subscriptions) {
      void Promise.resolve().then(() => {
        if (this.subscriptions.has(subscription)) subscription();
      });
    }
  }

  close(): void {
    this.closed = true;
    // Broadcast streams deliver already queued events before closing.
    void Promise.resolve().then(() => {
      this.subscriptions.clear();
    });
  }
}
