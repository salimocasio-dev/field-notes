// A ProgressStore with only the required members. Tests add capability members on top.
import type { CourseCatalog, ProgressStore } from '../src/index';

function unused(): never {
  throw new Error('not used by this test');
}

export function plainStore(overrides: Partial<ProgressStore> = {}): ProgressStore {
  return {
    changes: { subscribe: () => () => undefined },
    raw: {},
    words: [],
    word: unused,
    story: unused,
    played: unused,
    due: unused,
    heard: unused,
    answer: unused,
    storyFinished: unused,
    presume: unused,
    listened: unused,
    hasRead: unused,
    markRead: unused,
    addMinutes: unused,
    minutes: 0,
    streak: 0,
    openForSpeaking: unused,
    setting: unused,
    setSetting: unused,
    added: [],
    add: unused,
    levelResult: null,
    export: unused,
    import: unused,
    reset: unused,
    ...overrides,
  };
}

function unusedCourse(): never {
  throw new Error('not used by this test');
}

/** A CourseCatalog with only the required members; tests add capability members on top. */
export function plainCourse(extra: object = {}): CourseCatalog {
  return {
    load: unusedCourse,
    places: [],
    meta: () => null,
    story: unusedCourse,
    book: unusedCourse,
    pairs: [],
    pairFor: () => null,
    levelItems: [],
    callFor: () => null,
    clip: () => null,
    fixedClip: unusedCourse,
    goodbyeWords: [],
    linesWith: unusedCourse,
    ...extra,
  };
}

/** The value, or a thrown error when a test expected one and there is none. */
export function must<T>(value: T | null | undefined): T {
  if (value === null || value === undefined) throw new Error('expected a value');
  return value;
}
