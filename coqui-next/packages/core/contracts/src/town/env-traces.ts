/**
 * `TownSave.envTraces`: persistent physical traces the learner left in rooms (a door left open, a
 * lamp left on, an item put down).
 *
 * @module
 */
import { isRecord, requireArray } from '../json';
import { isTownPropStateName, type TownStagePropStateView } from '../town-stage';

/** The version of the saved traces. */
export const TOWN_ENV_TRACES_VERSION = 1 as const;
/** Most rooms listed. */
export const TOWN_ENV_TRACES_MAX_ROOMS = 64;
/** Most apertures per room. */
export const TOWN_ENV_TRACES_MAX_APERTURES = 16;
/** Most prop states per room. */
export const TOWN_ENV_TRACES_MAX_PROP_STATES = 32;
/** Placed items kept per room, oldest first; the oldest drops when a 33rd is placed (FIFO). */
export const TOWN_ENV_TRACES_MAX_PLACED = 32;

/** An opening left differently from its authored state. */
export interface TownApertureTrace {
  /** The aperture id. */
  readonly id: string;
  /** Whether it is left open. */
  readonly open: boolean;
}

/** An item the learner put down. */
export interface TownPlacedTrace {
  /** The item id. */
  readonly itemId: string;
  /** The spot it was put on. */
  readonly spotId: string;
}

/** The traces in one room. */
export interface TownRoomTraceV1 {
  /** The room. */
  readonly roomId: string;
  /** Openings left differently from their authored state; no repeated id. */
  readonly apertures: readonly TownApertureTrace[];
  /** Props left in a non-default state; no repeated id; `state` is `isTownPropStateName`. */
  readonly propStates: readonly TownStagePropStateView[];
  /** Items put down by the learner, oldest first, at most 32. */
  readonly placed: readonly TownPlacedTrace[];
}

/** The saved traces of every room. */
export interface TownEnvTracesV1 {
  /** Always `TOWN_ENV_TRACES_VERSION`. */
  readonly version: typeof TOWN_ENV_TRACES_VERSION;
  /** No repeated roomId; a room with no traces is not listed. */
  readonly rooms: readonly TownRoomTraceV1[];
}

function validateRoom(room: TownRoomTraceV1, problems: string[]): void {
  const what = `room "${room.roomId}"`;
  if (room.apertures.length === 0 && room.propStates.length === 0 && room.placed.length === 0) {
    problems.push(`${what} has no traces`);
  }
  if (room.apertures.length > TOWN_ENV_TRACES_MAX_APERTURES) {
    problems.push(`${what} has more than ${String(TOWN_ENV_TRACES_MAX_APERTURES)} apertures`);
  }
  const apertures = new Set<string>();
  for (const aperture of room.apertures) {
    if (aperture.id === '') problems.push(`${what} has an aperture with an empty id`);
    else if (apertures.has(aperture.id)) {
      problems.push(`${what} repeats aperture "${aperture.id}"`);
    }
    apertures.add(aperture.id);
  }
  if (room.propStates.length > TOWN_ENV_TRACES_MAX_PROP_STATES) {
    problems.push(`${what} has more than ${String(TOWN_ENV_TRACES_MAX_PROP_STATES)} prop states`);
  }
  const props = new Set<string>();
  for (const prop of room.propStates) {
    if (prop.id === '') problems.push(`${what} has a prop state with an empty id`);
    else if (props.has(prop.id)) problems.push(`${what} repeats prop state "${prop.id}"`);
    props.add(prop.id);
    if (!isTownPropStateName(prop.state)) {
      problems.push(`${what} prop "${prop.id}" has invalid state "${String(prop.state)}"`);
    }
  }
  if (room.placed.length > TOWN_ENV_TRACES_MAX_PLACED) {
    problems.push(`${what} has more than ${String(TOWN_ENV_TRACES_MAX_PLACED)} placed items`);
  }
  for (const placed of room.placed) {
    if (placed.itemId === '') problems.push(`${what} has a placed item with an empty itemId`);
    if (placed.spotId === '') problems.push(`${what} has a placed item with an empty spotId`);
  }
}

/** Every problem with saved traces; empty when valid. */
export function validateTownEnvTraces(traces: TownEnvTracesV1): readonly string[] {
  const problems: string[] = [];
  const version: number = traces.version;
  if (version !== TOWN_ENV_TRACES_VERSION) problems.push(`unsupported version ${String(version)}`);
  if (traces.rooms.length > TOWN_ENV_TRACES_MAX_ROOMS) {
    problems.push(`more than ${String(TOWN_ENV_TRACES_MAX_ROOMS)} rooms`);
  }
  const ids = new Set<string>();
  for (const room of traces.rooms) {
    if (room.roomId === '') problems.push('room with an empty roomId');
    else if (ids.has(room.roomId)) problems.push(`duplicate roomId "${room.roomId}"`);
    ids.add(room.roomId);
    validateRoom(room, problems);
  }
  return problems;
}

/** The JSON of saved traces. Throws `RangeError` listing problems. */
export function townEnvTracesToJson(traces: TownEnvTracesV1): Record<string, unknown> {
  const problems = validateTownEnvTraces(traces);
  if (problems.length > 0) {
    throw new RangeError(`Invalid TownSave.envTraces: ${problems.join('; ')}`);
  }
  return {
    v: TOWN_ENV_TRACES_VERSION,
    r: traces.rooms.map((room) => ({
      id: room.roomId,
      ...(room.apertures.length === 0
        ? {}
        : { ap: room.apertures.map((aperture) => [aperture.id, aperture.open]) }),
      ...(room.propStates.length === 0
        ? {}
        : { ps: room.propStates.map((prop) => [prop.id, prop.state]) }),
      ...(room.placed.length === 0
        ? {}
        : { pl: room.placed.map((placed) => [placed.itemId, placed.spotId]) }),
    })),
  };
}

function pairs(value: unknown, what: string): readonly (readonly unknown[])[] {
  if (value === undefined) return [];
  return requireArray(value, what).map((row) => {
    const pair = requireArray(row, what);
    if (pair.length !== 2) throw new TypeError(`${what} entries must have 2 items.`);
    return pair;
  });
}

function str(value: unknown, what: string): string {
  if (typeof value !== 'string') throw new TypeError(`${what} must be a string.`);
  return value;
}

function parseRoom(raw: unknown): TownRoomTraceV1 {
  if (!isRecord(raw)) throw new TypeError('TownSave.envTraces room must be a JSON object.');
  return {
    roomId: str(raw['id'], 'TownSave.envTraces room id'),
    apertures: pairs(raw['ap'], 'TownSave.envTraces.ap').map(([id, open]) => {
      if (typeof open !== 'boolean') throw new TypeError('aperture open must be a boolean.');
      return { id: str(id, 'aperture id'), open };
    }),
    propStates: pairs(raw['ps'], 'TownSave.envTraces.ps').map(([id, state]) => ({
      id: str(id, 'prop id'),
      state: str(state, 'prop state'),
    })),
    placed: pairs(raw['pl'], 'TownSave.envTraces.pl').map(([itemId, spotId]) => ({
      itemId: str(itemId, 'placed itemId'),
      spotId: str(spotId, 'placed spotId'),
    })),
  };
}

/**
 * Reads saved traces. Returns `undefined` for null, undefined or zero rooms. Throws `TypeError`
 * on a bad shape or any problem.
 */
export function parseTownEnvTraces(json: unknown): TownEnvTracesV1 | undefined {
  if (json === null || json === undefined) return undefined;
  if (!isRecord(json)) throw new TypeError('TownSave.envTraces must be a JSON object.');
  if (json['v'] !== TOWN_ENV_TRACES_VERSION) {
    throw new TypeError(`Unsupported TownSave.envTraces version: ${String(json['v'])}`);
  }
  const rooms = requireArray(json['r'], 'TownSave.envTraces.r').map(parseRoom);
  const traces: TownEnvTracesV1 = { version: TOWN_ENV_TRACES_VERSION, rooms };
  const problems = validateTownEnvTraces(traces);
  if (problems.length > 0) throw new TypeError(`Invalid TownSave.envTraces: ${problems.join('; ')}`);
  return rooms.length === 0 ? undefined : traces;
}
