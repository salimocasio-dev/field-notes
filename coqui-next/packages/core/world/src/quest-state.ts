import type { ExtendedQuestEffect, QuestLine, QuestStateValue } from '@coqui/contracts';
import { uniformFloat64 } from 'pure-rand/distribution/uniformFloat64';
import { xoroshiro128plusFromState } from 'pure-rand/generator/xoroshiro128plus';

export interface QuestProgress {
  readonly stepIndex: number;
  readonly status: 'active' | 'completed' | 'abandoned';
  readonly prompted?: boolean;
  readonly assisted?: boolean;
  readonly guided?: boolean;
}

export interface QuestDialogue {
  readonly questIndex: number;
  readonly roomId: string;
  readonly lineIndex: number;
  readonly optionId?: string;
  readonly speech?: 'recognized' | 'assisted';
}

export interface QuestFeedback extends QuestDialogue {
  readonly kind: 'prompt' | 'help' | 'hint' | 'speech';
  readonly lines: readonly Readonly<QuestLine>[];
}

export interface QuestCheck {
  readonly itemId: string;
  readonly passed: boolean;
}

export interface QuestState {
  readonly roomId: string;
  readonly spawnId: string;
  readonly quests: readonly QuestProgress[];
  readonly heldPropIds: readonly string[];
  readonly lockedDoorIds: readonly string[];
  readonly trueFlags: readonly string[];
  readonly taughtVocabIds: readonly string[];
  readonly dialogue: QuestDialogue | null;
  readonly feedback: QuestFeedback | null;
  readonly wait: { readonly questIndex: number; readonly remainingMs: number } | null;
  readonly sleep: { readonly questIndex: number; readonly roomId: string; readonly fromDay: number } | null;
  readonly fields: Readonly<Partial<Record<string, QuestStateValue>>>;
  readonly draws: Readonly<Partial<Record<string, string>>>;
  readonly provenNeeds: readonly string[];
  readonly checks: readonly QuestCheck[];
  readonly daily: {
    readonly nowMs: number;
    readonly fulfilledNeedIds: readonly string[];
  };
  readonly random: {
    readonly state: readonly number[];
    readonly lastValue: number | null;
  };
}

export type DrawSelector = (choices: readonly string[], seededIndex: number) => number;

export const DAY_MS = 86_400_000;
export const dayAt = (nowMs: number): number => Math.floor(nowMs / DAY_MS);

export function ownValue<T>(values: Readonly<Partial<Record<string, T>>>, key: string): T | undefined {
  return Object.hasOwn(values, key) ? values[key] : undefined;
}

export function setMembership(ids: readonly string[], id: string, present: boolean): readonly string[] {
  if (ids.includes(id) === present) return ids;
  return present ? [...ids, id].sort() : ids.filter((value) => value !== id);
}

export function applyQuestEffects(
  initial: QuestState,
  effects: readonly ExtendedQuestEffect[],
  passed: boolean,
  selectDraw?: DrawSelector,
): QuestState {
  return effects.reduce((state, effect): QuestState => {
    switch (effect.kind) {
      case 'setFlag': return { ...state, trueFlags: setMembership(state.trueFlags, effect.flag, effect.value) };
      case 'giveProp': return { ...state, heldPropIds: setMembership(state.heldPropIds, effect.propId, true) };
      case 'takeProp': return { ...state, heldPropIds: setMembership(state.heldPropIds, effect.propId, false) };
      case 'unlockDoor': return { ...state, lockedDoorIds: setMembership(state.lockedDoorIds, effect.doorId, false) };
      case 'lockDoor': return { ...state, lockedDoorIds: setMembership(state.lockedDoorIds, effect.doorId, true) };
      case 'teachVocab': return { ...state, taughtVocabIds: setMembership(state.taughtVocabIds, effect.vocabId, true) };
      case 'setState': {
        const { key, value } = effect;
        const fields = value === null
          ? Object.fromEntries(Object.entries(state.fields).filter(([id]) => id !== key))
          : { ...state.fields, [key]: value };
        if (!Object.hasOwn(state.draws, key)) return { ...state, fields };
        const draws = typeof value === 'string'
          ? { ...state.draws, [key]: value }
          : Object.fromEntries(Object.entries(state.draws).filter(([id]) => id !== key));
        return { ...state, fields, draws };
      }
      case 'proveNeed': return { ...state, provenNeeds: setMembership(state.provenNeeds, effect.need, true) };
      case 'recordCheck': return { ...state, checks: [...state.checks, { itemId: effect.itemId, passed }] };
      case 'drawVariant': {
        const generator = xoroshiro128plusFromState(state.random.state);
        const lastValue = uniformFloat64(generator);
        const seededIndex = Math.floor(lastValue * effect.choices.length);
        const choice = effect.choices[selectDraw?.(effect.choices, seededIndex) ?? seededIndex];
        if (choice === undefined) throw new RangeError('Invalid quest draw replay index');
        return {
          ...state, fields: { ...state.fields, [effect.key]: choice }, draws: { ...state.draws, [effect.key]: choice },
          random: { state: generator.getState(), lastValue },
        };
      }
    }
  }, initial);
}
