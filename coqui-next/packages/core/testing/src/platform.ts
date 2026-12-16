import type { Clock, DeletableKeyValueStore, KeyValueStore } from "@coqui/contracts";

export class FakeClock implements Clock {
  constructor(private timeMs = 0) {}

  nowMs(): number {
    return this.timeMs;
  }

  set(timeMs: number): void {
    this.timeMs = timeMs;
  }

  advance(elapsedMs: number): void {
    this.timeMs += elapsedMs;
  }
}

export class FakeKeyValueStore implements KeyValueStore, DeletableKeyValueStore {
  private readonly values: Map<string, string>;

  constructor(seed: Iterable<readonly [string, string]> = []) {
    this.values = new Map(seed);
  }

  read(key: string): string | null {
    return this.values.get(key) ?? null;
  }

  write(key: string, value: string): Promise<void> {
    this.values.set(key, value);
    return Promise.resolve();
  }

  delete(key: string): Promise<void> {
    this.values.delete(key);
    return Promise.resolve();
  }
}
