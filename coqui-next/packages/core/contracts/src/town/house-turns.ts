// town/house_turns.dart. Dart throws FormatException on malformed data; these throw
// TypeError. The contract holds no text: the data comes from the pack.
import { isRecord, own } from '../json';
import type { TownPack } from './engine';

// house_turns.dart: HouseTurnShape
/** `plain` is one open answer; `elige` is a choice between options. */
export const HOUSE_TURN_SHAPES = ['plain', 'elige'] as const;
export type HouseTurnShape = (typeof HOUSE_TURN_SHAPES)[number];

export const HOUSE_TURN_OPTION_IDS = ['plain', 'yes', 'no'] as const;
export type HouseTurnOptionId = (typeof HOUSE_TURN_OPTION_IDS)[number];

/** Documentation only: not enforced when reading. */
export const HOUSE_TURNS_SCHEMA_VERSION = 1;

export interface HouseTurnOption {
  readonly id: HouseTurnOptionId;
  /** The item this answer earns. */
  readonly coreItemId: string;
  readonly bonusItemIds: readonly string[];
  readonly phrases: readonly string[];
}

export interface HouseTurnRedirect {
  readonly phrases: readonly string[];
  /** The key of the line to replay. */
  readonly replayLineKey: string;
}

export interface HouseTurnSlot {
  readonly id: string;
  readonly stepName: string;
  readonly shape: HouseTurnShape;
  /** The model line key played for each option, by option id. */
  readonly modelLineKeys: Readonly<Record<string, string>>;
  readonly options: readonly HouseTurnOption[];
  readonly redirects: readonly HouseTurnRedirect[];
  /** Phrases that let the learner move on without choosing. */
  readonly passPhrases: readonly string[];
}

export interface HouseTurns {
  readonly schemaVersion: number;
  readonly slots: readonly HouseTurnSlot[];
}

type Fields = Readonly<Record<string, unknown>>;

function asMap(json: unknown, what: string): Fields {
  if (!isRecord(json)) throw new TypeError(`${what} must be a JSON object`);
  return json;
}

function requiredString(map: Fields, field: string, where: string): string {
  const value = own(map, field);
  if (typeof value !== 'string' || value === '') {
    throw new TypeError(`${where}: "${field}" must be a non-empty string`);
  }
  return value;
}

/** An absent list is empty; an explicit null is malformed. */
function objectList(map: Fields, field: string, where: string): readonly unknown[] {
  if (!Object.hasOwn(map, field)) return [];
  const value = map[field];
  if (!Array.isArray(value)) throw new TypeError(`${where}: "${field}" must be a list`);
  return value as readonly unknown[];
}

function stringList(map: Fields, field: string, where: string): readonly string[] {
  return objectList(map, field, where).map((entry) => {
    if (typeof entry !== 'string') {
      throw new TypeError(`${where}: "${field}" must hold only strings`);
    }
    return entry;
  });
}

// house_turns.dart: HouseTurnShape.fromJson
export function parseHouseTurnShape(raw: unknown): HouseTurnShape {
  const shape = HOUSE_TURN_SHAPES.find((name) => name === raw);
  if (shape === undefined) throw new TypeError(`Unknown house turn shape: ${String(raw)}`);
  return shape;
}

// house_turns.dart: HouseTurnOption.fromJson
export function parseHouseTurnOption(json: unknown): HouseTurnOption {
  const map = asMap(json, 'House turn option');
  const raw = own(map, 'id');
  const id = HOUSE_TURN_OPTION_IDS.find((name) => name === raw);
  if (id === undefined) {
    throw new TypeError(
      `House turn option: "id" must be one of plain, yes, no (got ${String(raw)})`,
    );
  }
  const where = `House turn option "${id}"`;
  return {
    id,
    coreItemId: requiredString(map, 'coreItemId', where),
    bonusItemIds: stringList(map, 'bonusItemIds', where),
    phrases: stringList(map, 'phrases', where),
  };
}

// house_turns.dart: HouseTurnRedirect.fromJson
export function parseHouseTurnRedirect(json: unknown): HouseTurnRedirect {
  const map = asMap(json, 'House turn redirect');
  return {
    phrases: stringList(map, 'phrases', 'House turn redirect'),
    replayLineKey: requiredString(map, 'replayLineKey', 'House turn redirect'),
  };
}

function modelLineKeys(map: Fields, where: string): Readonly<Record<string, string>> {
  if (!Object.hasOwn(map, 'modelLineKeys')) return {};
  const raw = map['modelLineKeys'];
  if (!isRecord(raw)) throw new TypeError(`${where}: "modelLineKeys" must be an object`);
  return Object.fromEntries(
    Object.entries(raw).map(([key, value]): [string, string] => {
      if (typeof value !== 'string') {
        throw new TypeError(`${where}: "modelLineKeys" must hold only strings`);
      }
      return [key, value];
    }),
  );
}

// house_turns.dart: HouseTurnSlot.fromJson
export function parseHouseTurnSlot(json: unknown): HouseTurnSlot {
  const map = asMap(json, 'House turn slot');
  const id = requiredString(map, 'id', 'House turn slot');
  const where = `House turn slot "${id}"`;
  const stepName = requiredString(map, 'stepName', where);
  const shape = parseHouseTurnShape(own(map, 'shape'));
  const keys = modelLineKeys(map, where);
  const options = objectList(map, 'options', where).map(parseHouseTurnOption);
  const optionIds = new Set<string>();
  for (const option of options) {
    if (optionIds.has(option.id)) {
      throw new TypeError(`${where}: duplicate option id "${option.id}"`);
    }
    optionIds.add(option.id);
  }
  return {
    id,
    stepName,
    shape,
    modelLineKeys: keys,
    options,
    redirects: objectList(map, 'redirects', where).map(parseHouseTurnRedirect),
    passPhrases: stringList(map, 'passPhrases', where),
  };
}

// house_turns.dart: HouseTurns.fromJson
export function parseHouseTurns(json: unknown): HouseTurns {
  const map = asMap(json, 'House turns');
  const version = own(map, 'schemaVersion');
  if (typeof version !== 'number' || !Number.isSafeInteger(version) || version < 1) {
    throw new TypeError(
      'House turns: "schemaVersion" must be a whole number from 1 to 9007199254740991',
    );
  }
  const rawSlots = own(map, 'slots');
  if (!Array.isArray(rawSlots)) throw new TypeError('House turns: "slots" must be a list');
  const slots = (rawSlots as readonly unknown[]).map(parseHouseTurnSlot);
  const ids = new Set<string>();
  const steps = new Set<string>();
  for (const slot of slots) {
    if (ids.has(slot.id)) throw new TypeError(`House turns: duplicate slot id "${slot.id}"`);
    ids.add(slot.id);
    if (steps.has(slot.stepName)) {
      throw new TypeError(
        `House turns: duplicate stepName "${slot.stepName}" (slot "${slot.id}")`,
      );
    }
    steps.add(slot.stepName);
  }
  return { schemaVersion: version, slots };
}

// house_turns.dart: HouseTurns.slotById
export function slotById(turns: HouseTurns, id: string): HouseTurnSlot | null {
  return turns.slots.find((slot) => slot.id === id) ?? null;
}

// house_turns.dart: HouseTurns.slotForStep
export function slotForStep(turns: HouseTurns, stepName: string): HouseTurnSlot | null {
  return turns.slots.find((slot) => slot.stepName === stepName) ?? null;
}

// house_turns.dart: HouseTurnsTownPack
export interface HouseTurnsTownPack {
  readonly houseTurns: HouseTurns | null;
}

export function supportsHouseTurns(pack: TownPack): pack is TownPack & HouseTurnsTownPack {
  return 'houseTurns' in pack;
}

// house_turns.dart: TownPackHouseTurns.houseTurns
export function houseTurns(pack: TownPack): HouseTurns | null {
  return supportsHouseTurns(pack) ? pack.houseTurns : null;
}
