import { hasMethods } from '../capability';
import type { Language } from '../language';
import type { Skill } from '../progress-records';
import type { Subscribable } from '../subscribable';
import { compareCodeUnits } from '../text';
import type { TownCommand } from './commands';
import {
  townItemProgressKey,
  type TownDialogueRule,
  type TownItem,
  type TownNpc,
} from './entities';
import type { TownEvent } from './events';
import type { TownLayout, TownRoomLayout } from './layout';
import type { TownSave, TownSnapshot } from './state';

// town_engine.dart: TownPack
export interface TownPack {
  readonly language: Language;
  readonly layout: TownLayout;
  readonly items: Readonly<Record<string, TownItem>>;
  readonly rooms: Readonly<Record<string, TownRoomLayout>>;
  readonly npcs: Readonly<Record<string, TownNpc>>;
  readonly dialogueRules: readonly TownDialogueRule[];
  readonly countWords: Readonly<Record<number, Readonly<Record<string, string>>>>;
  readonly digitWords: Readonly<Record<string, string>>;
  readonly signs: Readonly<Record<string, string>>;
}

// town_engine.dart: RecordedClipsTownPack
export interface RecordedClipsTownPack {
  readonly recordedClipIds: ReadonlySet<string>;
}

export function supportsRecordedClips(
  pack: TownPack,
): pack is TownPack & RecordedClipsTownPack {
  return 'recordedClipIds' in pack;
}

// town_engine.dart: TownPackRecordedClips.recordedClipIds
/** Null when the pack does not say which clips are recorded. */
export function recordedClipIds(pack: TownPack): ReadonlySet<string> | null {
  return supportsRecordedClips(pack) ? pack.recordedClipIds : null;
}

// town_engine.dart: TownPackProgressKeys.itemsForProgressKey
/** Every item saved under `key`, sorted by id. */
export function itemsForProgressKey(pack: TownPack, key: string): readonly TownItem[] {
  return Object.freeze(
    Object.values(pack.items)
      .filter((item) => townItemProgressKey(item) === key)
      .sort((left, right) => compareCodeUnits(left.id, right.id)),
  );
}

// town_engine.dart: TownEngine
export interface TownEngine {
  readonly state: TownSnapshot;
  readonly changes: Subscribable<TownSnapshot>;
  dispatch(command: TownCommand): TownEvent;
  exportSave(): TownSave;
  loadSave(save: TownSave): void;
}

export interface LearningOutcome {
  readonly outcomeId: string;
  readonly occurredAtMs: number;
  readonly wordId: string;
  readonly skill: Skill;
  readonly ok: boolean;
}

// town_engine.dart: LearningOutcomeTownEngine
export interface LearningOutcomeTownEngine {
  recordLearningOutcome(outcome: LearningOutcome): boolean;
}

export function supportsLearningOutcomes(
  engine: TownEngine,
): engine is TownEngine & LearningOutcomeTownEngine {
  return hasMethods(engine, 'recordLearningOutcome');
}

// town_engine.dart: TownEngineLearningOutcome.recordLearningOutcome
export function recordLearningOutcome(engine: TownEngine, outcome: LearningOutcome): boolean {
  return supportsLearningOutcomes(engine) ? engine.recordLearningOutcome(outcome) : false;
}
