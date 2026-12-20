import { Mulberry32, type Rng } from '@coqui/contracts';

export interface Mulberry32Cursor {
  readonly seed: number;
  readonly draws: number;
}

export interface TrackedMulberry32 extends Rng {
  readonly cursor: Mulberry32Cursor;
}

const STEP = 0x6d2b79f5;

class CursorRng implements TrackedMulberry32 {
  readonly #seed: number;
  readonly #rng: Mulberry32;
  #draws: number;

  constructor(seed: number, draws: number) {
    this.#seed = seed >>> 0;
    this.#draws = draws;
    this.#rng = new Mulberry32(this.#seed + Math.imul(draws, STEP));
  }

  get cursor(): Mulberry32Cursor { return { seed: this.#seed, draws: this.#draws }; }

  next(): number {
    if (this.#draws === Number.MAX_SAFE_INTEGER) throw new RangeError('Mulberry32 draw cursor overflow.');
    this.#draws += 1;
    return this.#rng.next();
  }
}

/** Resume the legacy stream at its next draw, without replaying the previous draws. */
export function restoreMulberry32(seed: number, draws: number): TrackedMulberry32 {
  if (!Number.isSafeInteger(draws) || draws < 0) throw new RangeError('Invalid Mulberry32 draw cursor.');
  return new CursorRng(seed, draws);
}

export function captureMulberry32(rng: Rng): Mulberry32Cursor {
  if (!(rng instanceof CursorRng)) throw new TypeError('Town checkpoint requires an RNG from restoreMulberry32.');
  return rng.cursor;
}

/** Stateless ambient draw. Keep the tuple order and UTF-16 hashing stable for replay. */
export function townDraw(
  ambientSeed: number, townDay: number, tick: number, actorId: string, purpose: string, ordinal: number,
): number {
  const key = JSON.stringify(['town-draw-v1', ambientSeed, townDay, tick, actorId, purpose, ordinal]);
  let hash = 0x811c9dc5;
  for (let index = 0; index < key.length; index += 1) {
    hash = Math.imul(hash ^ key.charCodeAt(index), 0x01000193);
  }
  return new Mulberry32(hash).next();
}
