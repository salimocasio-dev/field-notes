import type { ExtendedQuestStep, QuestStateValue } from '@coqui/contracts';
import type { LoadedFamilyHouseQuests } from '@coqui/content';
import { houseQuestNumber, FAMILY_HOUSE_STEPS } from '@coqui/world';

export const FAMILY_HOUSE_FLAG = 'quest.family_house';

export function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
}

/** What an older save (the hand-coded house) tells the unified quests about where the learner is. */
export interface HouseMigration {
  /** How many of the 16 quests are done; they are not played again. */
  readonly completedCount: number;
  /** Every quest is done: there is nothing left to play. */
  readonly finished: boolean;
  readonly startRoomId: string | null;
  readonly fields: Readonly<Record<string, QuestStateValue>>;
  readonly draws: Readonly<Record<string, string>>;
  readonly provenNeeds: readonly string[];
}

function effectKeys(step: ExtendedQuestStep): { readonly set: string[]; readonly draw: string[] } {
  const options = step.trigger.kind === 'choice' ? step.trigger.options.flatMap((o) => o.effects) : [];
  const set: string[] = [];
  const draw: string[] = [];
  for (const effect of [...step.effects, ...options]) {
    if (effect.kind === 'setState') set.push(effect.key);
    if (effect.kind === 'drawVariant') draw.push(effect.key);
  }
  return { set, draw };
}

/** The state keys the pack writes: only these are carried over from an older save. */
export function packStateKeys(quests: LoadedFamilyHouseQuests): {
  readonly fields: ReadonlySet<string>;
  readonly draws: ReadonlySet<string>;
} {
  const fields = new Set<string>();
  const draws = new Set<string>();
  for (const quest of quests.quests) {
    for (const step of quest.steps) {
      const keys = effectKeys(step);
      for (const key of keys.set) fields.add(key);
      for (const key of keys.draw) {
        fields.add(key);
        draws.add(key);
      }
    }
  }
  return { fields, draws };
}

export function houseQuestId(number: number): string {
  return `quest_house_${String(number).padStart(2, '0')}`;
}

/**
 * Reads a save flag written before the unified runner (v1: `scriptState.step`, `completedQuests`,
 * a legacy `questNumber`, `provenNeeds`) into what the unified quests start from. A learner with
 * completed quests never starts again from Quest 0.
 */
export function migrateHouseFlag(
  flag: Readonly<Record<string, unknown>>,
  quests: LoadedFamilyHouseQuests,
): HouseMigration {
  const total = quests.quests.length;
  const script = isRecord(flag['scriptState']) ? flag['scriptState'] : {};
  const step = FAMILY_HOUSE_STEPS.find((candidate) => candidate === script['step']);
  const legacy = flag['questNumber'];
  let completedCount: number;
  if (Array.isArray(script['completedQuests'])) {
    const done = new Set(stringArray(script['completedQuests']));
    completedCount = 0;
    while (completedCount < total && done.has(quests.quests[completedCount]?.questId ?? '')) {
      completedCount += 1;
    }
  } else if (step === 'q15Done') {
    completedCount = total;
  } else if (typeof legacy === 'number' && Number.isFinite(legacy)) {
    completedCount = Math.max(0, Math.min(total, Math.trunc(legacy)));
  } else if (step !== undefined) {
    completedCount = Math.max(0, Math.min(total, houseQuestNumber(step)));
  } else {
    completedCount = 0;
  }
  if (step === 'q15Done') completedCount = total;
  const finished = completedCount >= total;
  const first = quests.quests[completedCount];
  const keys = packStateKeys(quests);
  const fields: Record<string, QuestStateValue> = {};
  const draws: Record<string, string> = {};
  for (const [key, value] of Object.entries(script)) {
    if (!keys.fields.has(key)) continue;
    if (keys.draws.has(key) && typeof value === 'string') {
      draws[key] = value;
    } else if (
      typeof value === 'string' ||
      typeof value === 'boolean' ||
      (typeof value === 'number' && Number.isFinite(value))
    ) {
      fields[key] = value;
    }
  }
  return {
    completedCount,
    finished,
    startRoomId: first?.startRoomId ?? null,
    fields,
    draws,
    provenNeeds: stringArray(flag['provenNeeds']),
  };
}
