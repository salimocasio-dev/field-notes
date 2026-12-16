type AudioOwner = "clip" | "speech" | "voice";

export function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((accept) => { resolve = accept; });
  return { promise, resolve };
}

export class FakeAudioCoordinator {
  private active: { readonly owner: AudioOwner; readonly interrupt: () => void } | null = null;

  get owner(): AudioOwner | null {
    return this.active?.owner ?? null;
  }

  start<T>(owner: AudioOwner, interrupted: T, onFinish?: () => void) {
    this.active?.interrupt();
    const { promise, resolve } = deferred<T>();
    const operation = { owner, interrupt: () => { finish(interrupted); } };
    const finish = (outcome: T) => {
      if (this.active !== operation) return;
      this.active = null;
      onFinish?.();
      resolve(outcome);
    };
    this.active = operation;
    return { result: promise, finish, cancel: operation.interrupt };
  }

  stop(owner: AudioOwner): void {
    if (this.active?.owner === owner) this.active.interrupt();
  }
}
