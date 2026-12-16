import {
  jsonEquals,
  jsonInt,
  jsonMap,
  jsonStrings,
  mapValues,
  optionalString,
  own,
  requireRecord,
  requireString,
} from '../json';
import { dartTrim } from '../text';
import { wordProgressKey } from '../word-progress-key';
import { enumByName, freezeRecord, freezeValue } from './codec';
import {
  CEFR_LEVELS,
  type CefrLevel,
  CHARACTER_SEXES,
  type CharacterSex,
  ITEM_KINDS,
  type ItemKind,
  NEED_AREAS,
  type NeedArea,
  parseTownLifeStage,
  SPEAKING_TIERS,
  type SpeakingTier,
  TOWN_LIFE_STAGES,
  TOWN_TIME_BLOCKS,
  type TownLifeStage,
  type TownTimeBlock,
} from './enums';

// town_entities.dart: TownItem
/** A vocabulary item, phrase, pattern or verb form. */
export interface TownItem {
  readonly id: string;
  readonly lemma: string;
  readonly kind: ItemKind;
  readonly level: CefrLevel;
  readonly speakingTier: SpeakingTier;
  readonly situationId: string | null;
  readonly area: NeedArea | null;
  readonly isFalseFriend: boolean;
  readonly forms: Readonly<Record<string, string>>;
  readonly synonyms: readonly string[];
  readonly tags: ReadonlySet<string>;
  readonly isCore: boolean;
  /** Shown on a word tap: one word or a short phrase; null when the pack has none. */
  readonly meaning: string | null;
}

export type TownItemInput = Pick<TownItem, 'id' | 'lemma' | 'kind' | 'level'> &
  Partial<TownItem>;

export function makeTownItem(input: TownItemInput): TownItem {
  return {
    speakingTier: 'active',
    situationId: null,
    area: null,
    isFalseFriend: false,
    forms: {},
    synonyms: [],
    tags: new Set<string>(),
    isCore: false,
    meaning: null,
    ...input,
  };
}

// town_entities.dart: TownItem.fromJson
export function parseTownItem(json: unknown): TownItem {
  const record = requireRecord(json, 'TownItem');
  const area = record['area'];
  return {
    id: requireString(record['id'], 'TownItem.id'),
    lemma: requireString(record['lemma'], 'TownItem.lemma'),
    kind: enumByName(ITEM_KINDS, record['kind']),
    level: enumByName(CEFR_LEVELS, record['level']),
    speakingTier: enumByName(SPEAKING_TIERS, record['speakingTier'], 'active'),
    situationId: optionalString(record['situationId'], 'TownItem.situationId'),
    area: area === null || area === undefined ? null : enumByName(NEED_AREAS, area),
    isFalseFriend: record['isFalseFriend'] === true,
    forms: mapValues(jsonMap(record['forms']), (form) => requireString(form, 'TownItem.forms')),
    synonyms: jsonStrings(record['synonyms']),
    tags: new Set(jsonStrings(record['tags'])),
    isCore: record['isCore'] === true,
    meaning: optionalString(record['meaning'], 'TownItem.meaning'),
  };
}

// town_entities.dart: TownItem.toJson
export function townItemToJson(item: TownItem): Record<string, unknown> {
  return {
    id: item.id,
    lemma: item.lemma,
    kind: item.kind,
    level: item.level,
    speakingTier: item.speakingTier,
    ...(item.situationId === null ? {} : { situationId: item.situationId }),
    ...(item.area === null ? {} : { area: item.area }),
    isFalseFriend: item.isFalseFriend,
    forms: { ...item.forms },
    synonyms: [...item.synonyms],
    tags: [...item.tags],
    isCore: item.isCore,
    ...(item.meaning === null ? {} : { meaning: item.meaning }),
  };
}

// town_entities.dart: TownItemProgressKey.progressKey
/** The word itself, never the item id; items spelled alike share one record. */
export function townItemProgressKey(item: TownItem): string {
  return wordProgressKey(item.lemma);
}

// town_entities.dart: TownDialogueRule
export interface TownDialogueRule {
  readonly id: string;
  readonly criteria: Readonly<Record<string, unknown>>;
  readonly template: string;
  readonly clipId: string | null;
  readonly cooldownTicks: number;
  readonly dueWordSlot: string | null;
}

// town_entities.dart: TownDialogueRule.fromJson
export function parseTownDialogueRule(json: unknown): TownDialogueRule {
  const record = requireRecord(json, 'TownDialogueRule');
  return {
    id: requireString(record['id'], 'TownDialogueRule.id'),
    criteria: freezeRecord(jsonMap(record['criteria'])),
    template: requireString(record['template'], 'TownDialogueRule.template'),
    clipId: optionalString(record['clipId'], 'TownDialogueRule.clipId'),
    cooldownTicks: jsonInt(record['cooldownTicks']),
    dueWordSlot: optionalString(record['dueWordSlot'], 'TownDialogueRule.dueWordSlot'),
  };
}

// town_entities.dart: TownDialogueRule.toJson
export function townDialogueRuleToJson(rule: TownDialogueRule): Record<string, unknown> {
  return {
    id: rule.id,
    criteria: { ...rule.criteria },
    template: rule.template,
    ...(rule.clipId === null ? {} : { clipId: rule.clipId }),
    cooldownTicks: rule.cooldownTicks,
    ...(rule.dueWordSlot === null ? {} : { dueWordSlot: rule.dueWordSlot }),
  };
}

// town_entities.dart: CharacterAppearance.defaultPrimaryColorId
export const DEFAULT_PRIMARY_COLOR_ID = 'shirt_teal';

// town_entities.dart: CharacterAppearance
export interface CharacterAppearance {
  readonly sex: CharacterSex;
  readonly bodyId: string;
  readonly skinToneId: string;
  readonly hairId: string;
  readonly hairColorId: string;
  readonly primaryColorId: string;
  readonly accentColorId: string;
  readonly gearIds: readonly string[];
}

export type CharacterAppearanceInput = Pick<
  CharacterAppearance,
  'bodyId' | 'skinToneId' | 'hairId' | 'hairColorId' | 'accentColorId'
> &
  Partial<CharacterAppearance>;

export function makeCharacterAppearance(input: CharacterAppearanceInput): CharacterAppearance {
  return {
    sex: 'male',
    primaryColorId: DEFAULT_PRIMARY_COLOR_ID,
    gearIds: [],
    ...input,
  };
}

// town_entities.dart: CharacterAppearance.fromJson
export function parseCharacterAppearance(json: unknown): CharacterAppearance {
  const record = requireRecord(json, 'CharacterAppearance');
  const text = (key: string): string =>
    requireString(record[key], `CharacterAppearance.${key}`);
  return {
    sex: enumByName(CHARACTER_SEXES, record['sex'], 'male'),
    bodyId: text('bodyId'),
    skinToneId: text('skinToneId'),
    hairId: text('hairId'),
    hairColorId: text('hairColorId'),
    primaryColorId:
      optionalString(record['primaryColorId'], 'CharacterAppearance.primaryColorId') ??
      DEFAULT_PRIMARY_COLOR_ID,
    accentColorId: text('accentColorId'),
    gearIds: jsonStrings(record['gearIds']),
  };
}

// town_entities.dart: CharacterAppearance.toJson
export function characterAppearanceToJson(
  appearance: CharacterAppearance,
): Record<string, unknown> {
  return { ...appearance, gearIds: [...appearance.gearIds] };
}

// town_entities.dart: TownFlagCondition
/** A condition on one world flag. A null `equals` means the flag must be exactly true. */
export interface TownFlagCondition {
  readonly key: string;
  readonly equals: unknown;
}

export function makeTownFlagCondition(key: string, equals: unknown = null): TownFlagCondition {
  return { key, equals: freezeValue(equals ?? null) };
}

// town_entities.dart: TownFlagCondition.fromJson
export function parseTownFlagCondition(json: unknown): TownFlagCondition {
  const record = requireRecord(json, 'TownFlagCondition');
  return makeTownFlagCondition(
    requireString(record['key'], 'TownFlagCondition.key'),
    record['equals'],
  );
}

// town_entities.dart: TownFlagCondition.isMetBy
export function isTownFlagMet(
  condition: TownFlagCondition,
  worldFlags: Readonly<Record<string, unknown>>,
): boolean {
  const value = own(worldFlags, condition.key);
  if (condition.equals === null) return value === true;
  return jsonEquals(value ?? null, condition.equals);
}

// town_entities.dart: TownFlagCondition.toJson
export function townFlagConditionToJson(
  condition: TownFlagCondition,
): Record<string, unknown> {
  return {
    key: condition.key,
    ...(condition.equals === null ? {} : { equals: condition.equals }),
  };
}

/** A non-empty schedule is complete: a null or omitted block means off-stage. */
export type TownRoomSchedule = Readonly<Partial<Record<TownTimeBlock, string | null>>>;

// town_entities.dart: TownNpc
export interface TownNpc {
  readonly id: string;
  readonly name: string;
  readonly role: string;
  readonly level: CefrLevel;
  readonly homeBuildingId: string | null;
  readonly appearance: CharacterAppearance;
  readonly voiceId: string | null;
  readonly tags: ReadonlySet<string>;
  /** The room this NPC is in by default, inside `homeBuildingId`. */
  readonly homeRoomId: string | null;
  readonly roomSchedule: TownRoomSchedule;
  /** The first life stage this NPC appears in; null means any. */
  readonly minLifeStage: TownLifeStage | null;
  /** A non-human world sprite id, for animals and mascots. */
  readonly spriteId: string | null;
  /** A world flag that must be met for this NPC to appear. */
  readonly requiresFlag: TownFlagCondition | null;
}

export type TownNpcInput = Pick<TownNpc, 'id' | 'name' | 'role' | 'appearance'> &
  Partial<TownNpc>;

// town_entities.dart: TownNpc constructor and _checkedSchedule
export function makeTownNpc(input: TownNpcInput): TownNpc {
  const npc: TownNpc = {
    level: 'a1',
    homeBuildingId: null,
    voiceId: null,
    tags: new Set<string>(),
    homeRoomId: null,
    roomSchedule: {},
    minLifeStage: null,
    spriteId: null,
    requiresFlag: null,
    ...input,
  };
  for (const [block, room] of Object.entries(npc.roomSchedule)) {
    // Dart: ArgumentError
    if (typeof room === 'string' && dartTrim(room) === '') {
      throw new TypeError(`roomSchedule: Blank room id for ${block}; use null for off-stage`);
    }
  }
  return npc;
}

// town_entities.dart: TownNpc.fromJson
export function parseTownNpc(json: unknown): TownNpc {
  const record = requireRecord(json, 'TownNpc');
  const schedule = Object.entries(jsonMap(record['roomSchedule'])).map(
    ([block, room]): [TownTimeBlock, string | null] => [
      enumByName(TOWN_TIME_BLOCKS, block),
      optionalString(room, 'TownNpc.roomSchedule'),
    ],
  );
  const minLifeStage = record['minLifeStage'];
  const requiresFlag = record['requiresFlag'];
  return makeTownNpc({
    id: requireString(record['id'], 'TownNpc.id'),
    name: requireString(record['name'], 'TownNpc.name'),
    role: requireString(record['role'], 'TownNpc.role'),
    level: enumByName(CEFR_LEVELS, record['level'], 'a1'),
    homeBuildingId: optionalString(record['homeBuildingId'], 'TownNpc.homeBuildingId'),
    appearance: parseCharacterAppearance(jsonMap(record['appearance'])),
    voiceId: optionalString(record['voiceId'], 'TownNpc.voiceId'),
    tags: new Set(jsonStrings(record['tags'])),
    homeRoomId: optionalString(record['homeRoomId'], 'TownNpc.homeRoomId'),
    roomSchedule: Object.fromEntries(schedule),
    minLifeStage:
      minLifeStage === null || minLifeStage === undefined
        ? null
        : parseTownLifeStage(minLifeStage),
    spriteId: optionalString(record['spriteId'], 'TownNpc.spriteId'),
    requiresFlag:
      requiresFlag === null || requiresFlag === undefined
        ? null
        : parseTownFlagCondition(jsonMap(requiresFlag)),
  });
}

// town_entities.dart: TownNpc.hasRoomPlacement
/** When true, a null room for a block means off-stage; do not fall back. */
export function hasRoomPlacement(npc: TownNpc): boolean {
  return npc.homeRoomId !== null || Object.keys(npc.roomSchedule).length > 0;
}

// town_entities.dart: TownNpc.roomForBlock
export function roomForBlock(npc: TownNpc, block: TownTimeBlock): string | null {
  if (Object.keys(npc.roomSchedule).length === 0) return npc.homeRoomId;
  return npc.roomSchedule[block] ?? null;
}

export interface NpcViewer {
  readonly learnerLevel: CefrLevel;
  readonly lifeStage: TownLifeStage;
  readonly worldFlags?: Readonly<Record<string, unknown>>;
}

// town_entities.dart: TownNpc.isVisibleFor
export function isNpcVisibleFor(npc: TownNpc, viewer: NpcViewer): boolean {
  if (CEFR_LEVELS.indexOf(viewer.learnerLevel) < CEFR_LEVELS.indexOf(npc.level)) return false;
  if (
    npc.minLifeStage !== null &&
    TOWN_LIFE_STAGES.indexOf(viewer.lifeStage) < TOWN_LIFE_STAGES.indexOf(npc.minLifeStage)
  ) {
    return false;
  }
  return npc.requiresFlag === null || isTownFlagMet(npc.requiresFlag, viewer.worldFlags ?? {});
}

// town_entities.dart: TownNpc.toJson
export function townNpcToJson(npc: TownNpc): Record<string, unknown> {
  return {
    id: npc.id,
    name: npc.name,
    role: npc.role,
    level: npc.level,
    ...(npc.homeBuildingId === null ? {} : { homeBuildingId: npc.homeBuildingId }),
    appearance: characterAppearanceToJson(npc.appearance),
    ...(npc.voiceId === null ? {} : { voiceId: npc.voiceId }),
    tags: [...npc.tags],
    ...(npc.homeRoomId === null ? {} : { homeRoomId: npc.homeRoomId }),
    ...(Object.keys(npc.roomSchedule).length === 0
      ? {}
      : { roomSchedule: { ...npc.roomSchedule } }),
    ...(npc.minLifeStage === null ? {} : { minLifeStage: npc.minLifeStage }),
    ...(npc.spriteId === null ? {} : { spriteId: npc.spriteId }),
    ...(npc.requiresFlag === null
      ? {}
      : { requiresFlag: townFlagConditionToJson(npc.requiresFlag) }),
  };
}
