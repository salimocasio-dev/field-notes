import { beforeEach, describe } from 'vitest';

/**
 * The Family House can be played by the engine itself, or by the runner when the engine has no
 * house of its own. The playtest cases run both ways, so a door or a line cannot hide behind one.
 */
const MODES = [
  { name: 'the engine has a house of its own', inner: true },
  { name: 'the runner plays the house', inner: false },
] as const;

let inner = true;

/** Whether the test engine is built with a house of its own, in the mode now running. */
export function innerHouse(): boolean {
  return inner;
}

export function describeHouseModes(name: string, body: () => void): void {
  for (const mode of MODES) {
    describe(`${name} [${mode.name}]`, () => {
      beforeEach(() => {
        inner = mode.inner;
      });
      body();
    });
  }
}
