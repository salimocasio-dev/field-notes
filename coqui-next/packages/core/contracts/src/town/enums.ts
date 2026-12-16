// town/town_enums.dart. Each union's values are the Dart enum names used in JSON.

// town_enums.dart: TownPoint
/** A 2D point in Town layout or room coordinates. */
export interface TownPoint {
  readonly x: number;
  readonly y: number;
}

// town_enums.dart: CefrLevel
export const CEFR_LEVELS = ['a1', 'a2', 'b1', 'b2'] as const;
export type CefrLevel = (typeof CEFR_LEVELS)[number];

// town_enums.dart: ItemKind
export const ITEM_KINDS = ['word', 'phrase', 'pattern', 'verbForm'] as const;
export type ItemKind = (typeof ITEM_KINDS)[number];

// town_enums.dart: SpeakingTier
export const SPEAKING_TIERS = ['active', 'receptiveFirst'] as const;
export type SpeakingTier = (typeof SPEAKING_TIERS)[number];

// town_enums.dart: NeedArea
export const NEED_AREAS = ['hungry', 'tired', 'messyHome', 'bills', 'lonely'] as const;
export type NeedArea = (typeof NEED_AREAS)[number];

// town_enums.dart: TownPlanKind
/**
 * `laterToday` is the next time block today (next morning from night), `tomorrow` the
 * next morning, `recurring` the same block next day.
 */
export const TOWN_PLAN_KINDS = ['laterToday', 'tomorrow', 'recurring'] as const;
export type TownPlanKind = (typeof TOWN_PLAN_KINDS)[number];

// town_enums.dart: TownTimeBlock
export const TOWN_TIME_BLOCKS = ['morning', 'midday', 'afternoon', 'evening', 'night'] as const;
export type TownTimeBlock = (typeof TOWN_TIME_BLOCKS)[number];

// town_enums.dart: NeedSeverity
export const NEED_SEVERITIES = ['none', 'low', 'medium', 'high'] as const;
export type NeedSeverity = (typeof NEED_SEVERITIES)[number];

// town_enums.dart: SlumpTier
export const SLUMP_TIERS = ['none', 'mild', 'heavy', 'passedOut'] as const;
export type SlumpTier = (typeof SLUMP_TIERS)[number];

// town_enums.dart: TownPromptKind
export const TOWN_PROMPT_KINDS = [
  'dialogue',
  'listening',
  'speaking',
  'quietChoice',
  'wrongItemConfirm',
] as const;
export type TownPromptKind = (typeof TOWN_PROMPT_KINDS)[number];

// town_enums.dart: TownSpeechOutcomeKind
export const TOWN_SPEECH_OUTCOME_KINDS = [
  'accepted',
  'wrongValidItem',
  'unrecognized',
  'missed',
] as const;
export type TownSpeechOutcomeKind = (typeof TOWN_SPEECH_OUTCOME_KINDS)[number];

// town_enums.dart: CharacterSex
export const CHARACTER_SEXES = ['male', 'female'] as const;
export type CharacterSex = (typeof CHARACTER_SEXES)[number];

// town_enums.dart: TownLifeStage
/** In progression order; the ids are stored in `TownSave.worldFlags.lifeStage`. */
export const TOWN_LIFE_STAGES = ['a1_kid', 'a2_adult'] as const;
export type TownLifeStage = (typeof TOWN_LIFE_STAGES)[number];

// town_enums.dart: TownLifeStage.fromJson
export function parseTownLifeStage(raw: unknown): TownLifeStage {
  const stage = TOWN_LIFE_STAGES.find((id) => id === raw);
  // Dart: ArgumentError
  if (stage === undefined) throw new TypeError(`Unknown TownLifeStage: ${String(raw)}`);
  return stage;
}

// town_enums.dart: TownDoorwayTargetKind
export const TOWN_DOORWAY_TARGET_KINDS = ['room', 'townMap'] as const;
export type TownDoorwayTargetKind = (typeof TOWN_DOORWAY_TARGET_KINDS)[number];

// town_enums.dart: TownDoorwayDirection
export const TOWN_DOORWAY_DIRECTIONS = ['north', 'south', 'east', 'west', 'exit'] as const;
export type TownDoorwayDirection = (typeof TOWN_DOORWAY_DIRECTIONS)[number];
