// The timer and promise helpers the audio modules share. Tests pass their own timer.

/** `setTimeout`; the returned function cancels it. */
export type StartTimer = (ms: number, run: () => void) => () => void;

export const startTimeout: StartTimer = (ms, run) => {
  const id = setTimeout(run, ms);
  return () => {
    clearTimeout(id);
  };
};

export interface Deferred<T> {
  readonly promise: Promise<T>;
  /** The first call wins; later ones do nothing. */
  resolve(value: T): void;
}

export function deferred<T>(): Deferred<T> {
  let resolve: (value: T) => void = () => undefined;
  const promise = new Promise<T>((settle) => {
    resolve = settle;
  });
  return { promise, resolve };
}

/** What `work` gives, or `fallback` when it takes longer than `ms` or fails. Never rejects. */
export function within<T>(
  work: PromiseLike<T>,
  ms: number,
  fallback: T,
  startTimer: StartTimer = startTimeout,
): Promise<T> {
  const done = deferred<T>();
  const cancel = startTimer(ms, () => {
    done.resolve(fallback);
  });
  work.then(
    (value) => {
      cancel();
      done.resolve(value);
    },
    () => {
      cancel();
      done.resolve(fallback);
    },
  );
  return done.promise;
}
