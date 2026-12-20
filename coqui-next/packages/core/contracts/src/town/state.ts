import {
  jsonInt,
  jsonMap,
  jsonStrings,
  mapValues,
  optionalString,
  requireRecord,
  requireString,
} from '../json';
import { enumByName, freezeRecord, optionalList } from './codec';
import {
  type CharacterAppearance,
  characterAppearanceToJson,
  parseCharacterAppearance,
} from './entities';
import {
  type CefrLevel,
  type NeedArea,
  type NeedSeverity,
  type SlumpTier,
  TOWN_TIME_BLOCKS,
  type TownPromptKind,
  type TownTimeBlock,
} from './enums';
import { parseTownEnvTraces, type TownEnvTracesV1, townEnvTracesToJson } from './env-traces';
import { parseTownLifeSave, type TownLifeSaveV1, townLifeSaveToJson } from './life-save';
import {
  parseTownOwnershipSave,
  type TownOwnershipSaveV1,
  townOwnershipSaveToJson,
} from './ownership';

// town_state.dart: TownPlan
export interface TownPlan {
  readonly id: string;
  readonly wordId: string;
  readonly buildingId: string;
  readonly townDay: number;
  readonly timeBlock: TownTimeBlock;
}

export function parseTownPlan(json: unknown): TownPlan {
  const record = requireRecord(json, 'TownPlan');
  return {
    id: requireString(record['id'], 'TownPlan.id'),
    wordId: requireString(record['wordId'], 'TownPlan.wordId'),
    buildingId: requireString(record['buildingId'], 'TownPlan.buildingId'),
    townDay: jsonInt(record['townDay']),
    timeBlock: enumByName(TOWN_TIME_BLOCKS, record['timeBlock']),
  };
}

export function townPlanToJson(plan: TownPlan): Record<string, unknown> {
  return { ...plan };
}

// town_state.dart: TownSave.currentSchemaVersion
export const TOWN_SAVE_SCHEMA_VERSION = 1;

// town_state.dart: TownSave
export interface TownSave {
  readonly schemaVersion: number;
  readonly townDay: number;
  readonly timeBlock: TownTimeBlock;
  readonly currentBuildingId: string;
  readonly currentRoomId: string | null;
  readonly money: number;
  readonly slumpLevel: number;
  readonly ownedHomeItems: readonly string[];
  readonly activePlans: readonly TownPlan[];
  readonly appearance: CharacterAppearance;
  readonly dialogueCooldowns: Readonly<Record<string, number>>;
  readonly worldFlags: Readonly<Record<string, unknown>>;
  readonly normalDailyNeedTarget: number;
  /** The last real UTC day, as written by the engine. */
  readonly lastRealDayUtc: string;
  /** Optional; omitted when empty. Never inside `worldFlags`. Per-NPC epistemic memory. */
  readonly life?: TownLifeSaveV1;
  /** Optional; omitted when empty. Never inside `worldFlags`. Unique-item owners that differ from authored. */
  readonly ownership?: TownOwnershipSaveV1;
  /** Optional; omitted when empty. Never inside `worldFlags`. Physical traces left in rooms. */
  readonly envTraces?: TownEnvTracesV1;
}

// town_state.dart: TownSave.fromJson
export function parseTownSave(json: unknown): TownSave {
  const record = requireRecord(json, 'TownSave');
  const schemaVersion = jsonInt(record['schemaVersion'], TOWN_SAVE_SCHEMA_VERSION);
  // Dart: FormatException
  if (schemaVersion !== TOWN_SAVE_SCHEMA_VERSION) {
    throw new TypeError(`Unsupported TownSave schemaVersion: ${String(schemaVersion)}`);
  }
  const life = parseTownLifeSave(record['life']);
  const ownership = parseTownOwnershipSave(record['ownership']);
  const envTraces = parseTownEnvTraces(record['envTraces']);
  return {
    schemaVersion,
    townDay: jsonInt(record['townDay']),
    timeBlock: enumByName(TOWN_TIME_BLOCKS, record['timeBlock']),
    currentBuildingId: requireString(record['currentBuildingId'], 'TownSave.currentBuildingId'),
    currentRoomId: optionalString(record['currentRoomId'], 'TownSave.currentRoomId'),
    money: jsonInt(record['money']),
    slumpLevel: jsonInt(record['slumpLevel']),
    ownedHomeItems: jsonStrings(record['ownedHomeItems']),
    activePlans: optionalList(record['activePlans'], 'TownSave.activePlans').map((plan) =>
      parseTownPlan(jsonMap(plan)),
    ),
    appearance: parseCharacterAppearance(jsonMap(record['appearance'])),
    dialogueCooldowns: mapValues(jsonMap(record['dialogueCooldowns']), (ticks) =>
      jsonInt(ticks),
    ),
    worldFlags: freezeRecord(jsonMap(record['worldFlags'])),
    normalDailyNeedTarget: jsonInt(record['normalDailyNeedTarget']),
    lastRealDayUtc: requireString(record['lastRealDayUtc'], 'TownSave.lastRealDayUtc'),
    ...(life === undefined ? {} : { life }),
    ...(ownership === undefined ? {} : { ownership }),
    ...(envTraces === undefined ? {} : { envTraces }),
  };
}

// town_state.dart: TownSave.toJson
export function townSaveToJson(save: TownSave): Record<string, unknown> {
  return {
    schemaVersion: save.schemaVersion,
    townDay: save.townDay,
    timeBlock: save.timeBlock,
    currentBuildingId: save.currentBuildingId,
    ...(save.currentRoomId === null ? {} : { currentRoomId: save.currentRoomId }),
    money: save.money,
    slumpLevel: save.slumpLevel,
    ownedHomeItems: [...save.ownedHomeItems],
    activePlans: save.activePlans.map(townPlanToJson),
    appearance: characterAppearanceToJson(save.appearance),
    dialogueCooldowns: { ...save.dialogueCooldowns },
    worldFlags: { ...save.worldFlags },
    normalDailyNeedTarget: save.normalDailyNeedTarget,
    lastRealDayUtc: save.lastRealDayUtc,
    // Omitted when absent or empty, so a save that never used them stays byte-identical.
    ...(save.life === undefined || save.life.actors.length === 0
      ? {}
      : { life: townLifeSaveToJson(save.life) }),
    ...(save.ownership === undefined || save.ownership.tokens.length === 0
      ? {}
      : { ownership: townOwnershipSaveToJson(save.ownership) }),
    ...(save.envTraces === undefined || save.envTraces.rooms.length === 0
      ? {}
      : { envTraces: townEnvTracesToJson(save.envTraces) }),
  };
}

// town_state.dart: TownPromptOption
export interface TownPromptOption {
  readonly id: string;
  readonly label: string;
  readonly clipId: string | null;
  readonly itemId: string | null;
}

// town_state.dart: TownActivePrompt
export interface TownActivePrompt {
  readonly kind: TownPromptKind;
  readonly speakerId: string | null;
  readonly text: string;
  readonly clipId: string | null;
  readonly dueWordId: string | null;
  readonly options: readonly TownPromptOption[];
  readonly allowQuietBubbles: boolean;
}

export type TownActivePromptInput = Pick<TownActivePrompt, 'kind' | 'text'> &
  Partial<TownActivePrompt>;

export function makeTownActivePrompt(input: TownActivePromptInput): TownActivePrompt {
  return {
    speakerId: null,
    clipId: null,
    dueWordId: null,
    options: [],
    allowQuietBubbles: false,
    ...input,
  };
}

// town_state.dart: TownSnapshot
export interface TownSnapshot {
  readonly currentBuildingId: string;
  readonly currentRoomId: string | null;
  readonly timeBlock: TownTimeBlock;
  readonly townDay: number;
  readonly learnerLevel: CefrLevel;
  readonly areaNeeds: Readonly<Partial<Record<NeedArea, NeedSeverity>>>;
  readonly buildingNeeds: Readonly<Record<string, ReadonlySet<NeedArea>>>;
  readonly slumpTier: SlumpTier;
  readonly activePrompt: TownActivePrompt | null;
  readonly homeItemStates: Readonly<Record<string, boolean>>;
  readonly ownedHomeItems: readonly string[];
  readonly activePlans: readonly TownPlan[];
  readonly money: number;
  readonly appearance: CharacterAppearance;
  readonly unlockedBuildingIds: ReadonlySet<string>;
  readonly quietMode: boolean;
}

export type TownSnapshotInput = Pick<
  TownSnapshot,
  'currentBuildingId' | 'timeBlock' | 'townDay' | 'money' | 'appearance'
> &
  Partial<TownSnapshot>;

export function makeTownSnapshot(input: TownSnapshotInput): TownSnapshot {
  return {
    currentRoomId: null,
    learnerLevel: 'a1',
    areaNeeds: {},
    buildingNeeds: {},
    slumpTier: 'none',
    activePrompt: null,
    homeItemStates: {},
    ownedHomeItems: [],
    activePlans: [],
    unlockedBuildingIds: new Set<string>(),
    quietMode: false,
    ...input,
  };
}
