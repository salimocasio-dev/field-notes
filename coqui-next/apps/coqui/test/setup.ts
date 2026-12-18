import type { LoadedFamilyHouseQuests, LoadedTownPack } from '@coqui/content';
import { inject, vi } from 'vitest';

import type { Host } from '../src/start/host.ts';
import type * as FamilyHouseModule from '../src/start/family-house-quests.ts';

// jsdom has no modal <dialog>; the welcome sheet needs one.
if (
  typeof HTMLDialogElement !== 'undefined' &&
  typeof HTMLDialogElement.prototype.showModal !== 'function'
) {
  HTMLDialogElement.prototype.showModal = function showModal(this: HTMLDialogElement) {
    this.setAttribute('open', '');
  };
  HTMLDialogElement.prototype.close = function close(this: HTMLDialogElement) {
    if (!this.open) return;
    this.removeAttribute('open');
    this.dispatchEvent(new Event('close'));
  };
}

if (typeof ResizeObserver === 'undefined') {
  class MockResizeObserver {
    observe() {}
    unobserve() {}
    disconnect() {}
  }
  globalThis.ResizeObserver = MockResizeObserver;
}

// The real Family House load compiles the Ink, which takes seconds. Start tests share the one load
// the global setup made for this run, whatever their reader. Only a reader in
// `realFamilyHouseLoads` (those of `start-family-house.test.ts`) runs the real load.
vi.mock('../src/start/family-house-quests.ts', async (importOriginal) => {
  const original = await importOriginal<typeof FamilyHouseModule>();
  const { readFileSync } = await import('node:fs');
  const { realFamilyHouseLoads } = await import('./family-house-fixture.ts');
  let fixture: Promise<LoadedFamilyHouseQuests> | null = null;
  const freeze = <T>(value: T): T => {
    if (typeof value === 'object' && value !== null) {
      for (const inner of Object.values(value)) freeze(inner);
      Object.freeze(value);
    }
    return value;
  };
  return {
    ...original,
    loadFamilyHouseQuestsOnce: (readText: Host['readText'], pack: LoadedTownPack) => {
      if (realFamilyHouseLoads.has(readText)) return original.loadFamilyHouseQuestsOnce(readText, pack);
      fixture ??= Promise.resolve(
        freeze(JSON.parse(readFileSync(inject('familyHouseFixture'), 'utf8'))),
      );
      return fixture;
    },
  };
});
