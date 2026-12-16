// A ProgressStore with only the required members. Tests add capability members on top.
import type { ProgressStore } from '../src/index';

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
