import type { SpeechResult } from '../speech';
import type { CharacterAppearance } from './entities';
import type { NeedArea, TownPlanKind, TownTimeBlock } from './enums';

// town_commands.dart: TownCommand. `type` is the Dart class name. The builders below
// carry the Dart constructor defaults.
export type TownCommand =
  | { readonly type: 'tapObject'; readonly touchAreaId: string; readonly itemId: string | null }
  | { readonly type: 'tapPerson'; readonly npcId: string }
  | { readonly type: 'submitListeningPick'; readonly itemId: string }
  | { readonly type: 'submitSpeech'; readonly result: SpeechResult }
  | { readonly type: 'submitQuietBubble'; readonly optionId: string }
  | { readonly type: 'repeatPrompt' }
  | { readonly type: 'walkAway' }
  | { readonly type: 'travelTo'; readonly buildingId: string; readonly roomId: string | null }
  | { readonly type: 'sleepAtHome' }
  | { readonly type: 'buyItem'; readonly itemId: string; readonly count: number }
  | { readonly type: 'placeHomeItem'; readonly itemId: string; readonly spotId: string | null }
  | { readonly type: 'updateAppearance'; readonly appearance: CharacterAppearance }
  | { readonly type: 'setQuietMode'; readonly enabled: boolean }
  | {
      readonly type: 'completeStop';
      readonly clearedNeedArea: NeedArea | null;
      readonly rewardMoney: number;
      readonly countsAsNeed: boolean;
    }
  | {
      readonly type: 'payExpense';
      readonly expenseId: string;
      readonly amount: number;
      readonly clearedNeedArea: NeedArea | null;
      readonly advanceTownClock: boolean;
    }
  | {
      readonly type: 'schedulePlan';
      readonly wordId: string;
      readonly buildingId: string;
      readonly kind: TownPlanKind | null;
      readonly townDay: number | null;
      readonly timeBlock: TownTimeBlock | null;
      readonly id: string | null;
    };

type Command<T extends TownCommand['type']> = Extract<TownCommand, { readonly type: T }>;

export function tapObject(touchAreaId: string, itemId: string | null = null): Command<'tapObject'> {
  return { type: 'tapObject', touchAreaId, itemId };
}

export function travelTo(buildingId: string, roomId: string | null = null): Command<'travelTo'> {
  return { type: 'travelTo', buildingId, roomId };
}

export function buyItem(itemId: string, count = 1): Command<'buyItem'> {
  return { type: 'buyItem', itemId, count };
}

export function placeHomeItem(
  itemId: string,
  spotId: string | null = null,
): Command<'placeHomeItem'> {
  return { type: 'placeHomeItem', itemId, spotId };
}

export function completeStop(
  fields: Partial<Omit<Command<'completeStop'>, 'type'>> = {},
): Command<'completeStop'> {
  return {
    type: 'completeStop',
    clearedNeedArea: null,
    rewardMoney: 0,
    countsAsNeed: true,
    ...fields,
  };
}

export function payExpense(
  expenseId: string,
  amount: number,
  fields: Partial<Pick<Command<'payExpense'>, 'clearedNeedArea' | 'advanceTownClock'>> = {},
): Command<'payExpense'> {
  return {
    type: 'payExpense',
    expenseId,
    amount,
    clearedNeedArea: null,
    advanceTownClock: true,
    ...fields,
  };
}

export function schedulePlan(
  fields: Pick<Command<'schedulePlan'>, 'wordId' | 'buildingId'> &
    Partial<Omit<Command<'schedulePlan'>, 'type'>>,
): Command<'schedulePlan'> {
  return { type: 'schedulePlan', kind: null, townDay: null, timeBlock: null, id: null, ...fields };
}
