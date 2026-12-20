/**
 * `TownSave.ownership`: linear unique-item tokens whose owner differs from the authored owner.
 *
 * @module
 */
import { isRecord, requireArray } from '../json';

/** The version of the saved ownership data. */
export const TOWN_OWNERSHIP_SAVE_VERSION = 1 as const;
/** Most tokens saved. */
export const TOWN_OWNERSHIP_MAX_TOKENS = 64;

/** Who holds a unique token now: the learner, an NPC, or a room (put down there). */
export type TownTokenOwner =
  | { readonly kind: 'player' }
  | { readonly kind: 'actor'; readonly id: string }
  | { readonly kind: 'room'; readonly id: string };

/** One unique item (quantity 1) whose owner differs from its authored owner. */
export interface TownTokenOwnership {
  /** Unique in the save; never empty. */
  readonly tokenId: string;
  /** The catalog item it is an instance of; never empty. */
  readonly itemId: string;
  /** Who holds it now. */
  readonly owner: TownTokenOwner;
}

/**
 * Only deviations from authored owners are saved. In-flight hand-offs (pending locks) are never
 * saved: on load they are void, and the token is with its last posted owner.
 */
export interface TownOwnershipSaveV1 {
  /** Always `TOWN_OWNERSHIP_SAVE_VERSION`. */
  readonly version: typeof TOWN_OWNERSHIP_SAVE_VERSION;
  /** At most 64. */
  readonly tokens: readonly TownTokenOwnership[];
}

/** Every problem with an ownership save; empty when valid. */
export function validateTownOwnershipSave(save: TownOwnershipSaveV1): readonly string[] {
  const problems: string[] = [];
  const version: number = save.version;
  if (version !== TOWN_OWNERSHIP_SAVE_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  if (save.tokens.length > TOWN_OWNERSHIP_MAX_TOKENS) {
    problems.push(`more than ${String(TOWN_OWNERSHIP_MAX_TOKENS)} tokens`);
  }
  const ids = new Set<string>();
  for (const token of save.tokens) {
    const what = `token "${token.tokenId}"`;
    if (token.tokenId === '') problems.push('token with an empty tokenId');
    else if (ids.has(token.tokenId)) problems.push(`duplicate tokenId "${token.tokenId}"`);
    ids.add(token.tokenId);
    if (token.itemId === '') problems.push(`${what} has an empty itemId`);
    const owner: { readonly kind: string; readonly id?: unknown } = token.owner;
    if (owner.kind === 'player') {
      if ('id' in owner) problems.push(`${what} has a player owner with an id`);
    } else if (owner.kind === 'actor' || owner.kind === 'room') {
      if (typeof owner.id !== 'string' || owner.id === '') {
        problems.push(`${what} has an empty ${owner.kind} owner id`);
      }
    } else {
      problems.push(`${what} has unknown owner kind "${owner.kind}"`);
    }
  }
  return problems;
}

/** The JSON of an ownership save. Throws `RangeError` listing problems. */
export function townOwnershipSaveToJson(save: TownOwnershipSaveV1): Record<string, unknown> {
  const problems = validateTownOwnershipSave(save);
  if (problems.length > 0) {
    throw new RangeError(`Invalid TownSave.ownership: ${problems.join('; ')}`);
  }
  return {
    v: TOWN_OWNERSHIP_SAVE_VERSION,
    t: save.tokens.map((token) =>
      token.owner.kind === 'player'
        ? [token.tokenId, token.itemId, 'player']
        : [token.tokenId, token.itemId, token.owner.kind, token.owner.id],
    ),
  };
}

function parseToken(raw: unknown): TownTokenOwnership {
  const row = requireArray(raw, 'TownSave.ownership token');
  const [tokenId, itemId, kind, id] = row;
  if (typeof tokenId !== 'string' || typeof itemId !== 'string') {
    throw new TypeError('TownSave.ownership token ids must be strings.');
  }
  if (kind === 'player') {
    if (row.length !== 3) throw new TypeError('A player owner takes no id.');
    return { tokenId, itemId, owner: { kind: 'player' } };
  }
  if ((kind === 'actor' || kind === 'room') && row.length === 4 && typeof id === 'string') {
    return { tokenId, itemId, owner: { kind, id } };
  }
  throw new TypeError(`TownSave.ownership token has a bad owner "${String(kind)}".`);
}

/**
 * Reads a saved ownership. Returns `undefined` for null, undefined or zero tokens. Throws
 * `TypeError` on a bad shape or any problem.
 */
export function parseTownOwnershipSave(json: unknown): TownOwnershipSaveV1 | undefined {
  if (json === null || json === undefined) return undefined;
  if (!isRecord(json)) throw new TypeError('TownSave.ownership must be a JSON object.');
  if (json['v'] !== TOWN_OWNERSHIP_SAVE_VERSION) {
    throw new TypeError(`Unsupported TownSave.ownership version: ${String(json['v'])}`);
  }
  const tokens = requireArray(json['t'], 'TownSave.ownership.t').map(parseToken);
  const save: TownOwnershipSaveV1 = { version: TOWN_OWNERSHIP_SAVE_VERSION, tokens };
  const problems = validateTownOwnershipSave(save);
  if (problems.length > 0) throw new TypeError(`Invalid TownSave.ownership: ${problems.join('; ')}`);
  return tokens.length === 0 ? undefined : save;
}
