/**
 * `TownSave.life`: bounded per-NPC epistemic memory (what each NPC believes, and which storylets
 * ran lately), with a compact symbol-table codec so the worst case stays under
 * `TOWN_LIFE_MAX_JSON_BYTES`.
 *
 * Compact JSON: `{"v":1,"s":[symbols],"a":[[actorSym,[[factSym,valueSym,day,src]],[[ruleSym,day]]]]}`
 * with `src` 0 = witnessed, 1 = told.
 *
 * @module
 */
import { isRecord } from '../json';
import type { FactDictionary } from './life';

/** The version of the saved `life` data. */
export const TOWN_LIFE_SAVE_VERSION = 1 as const;
/** Most actors listed. */
export const TOWN_LIFE_MAX_ACTORS = 16;
/** Most beliefs per actor. */
export const TOWN_LIFE_MAX_BELIEFS = 8;
/** Most recent storylets remembered per actor. */
export const TOWN_LIFE_MAX_RECENT_RULES = 4;
/** Most distinct strings in one save. */
export const TOWN_LIFE_MAX_SYMBOLS = 48;
/** Longest symbol, in characters (ASCII, so also bytes). */
export const TOWN_LIFE_MAX_SYMBOL_LENGTH = 24;
/** The last town day a belief or rule may carry. */
export const TOWN_LIFE_MAX_DAY = 999_999;
/** The encoded `life` JSON (JSON.stringify of townLifeSaveToJson) never exceeds this many bytes. */
export const TOWN_LIFE_MAX_JSON_BYTES = 4770;

/** How an actor came to believe something: seen with its own eyes, or told (relayed once, never re-relayed). */
export const TOWN_BELIEF_SOURCES = ['witnessed', 'told'] as const;
/** One of `TOWN_BELIEF_SOURCES`. */
export type TownBeliefSource = (typeof TOWN_BELIEF_SOURCES)[number];

/** One thing an actor believes. */
export interface TownBelief {
  /** A fact id. */
  readonly factId: string;
  /** One of the fact's values. */
  readonly value: string;
  /** The town day it was learned: a safe integer in [0, TOWN_LIFE_MAX_DAY]. */
  readonly day: number;
  /** How it was learned. */
  readonly source: TownBeliefSource;
}

/** A storylet an actor ran lately. */
export interface TownRecentRule {
  /** A storylet id. */
  readonly ruleId: string;
  /** The town day it ran. */
  readonly day: number;
}

/** What one actor remembers. */
export interface TownActorLife {
  /** The actor. */
  readonly actorId: string;
  /** At most 8; no repeated (factId, value). Order is kept. */
  readonly beliefs: readonly TownBelief[];
  /** At most 4, most recent last; no repeated ruleId. */
  readonly recentRules: readonly TownRecentRule[];
}

/** The saved epistemic memory. */
export interface TownLifeSaveV1 {
  /** Always `TOWN_LIFE_SAVE_VERSION`. */
  readonly version: typeof TOWN_LIFE_SAVE_VERSION;
  /** At most 16; no repeated actorId; an actor with no beliefs and no rules is not listed. */
  readonly actors: readonly TownActorLife[];
}

const SYMBOL = /^[A-Za-z0-9][A-Za-z0-9_.:-]*$/;

/** A symbol: /^[A-Za-z0-9][A-Za-z0-9_.:-]*$/ and at most 24 chars (ASCII, so chars = bytes). */
export function isTownLifeSymbol(value: unknown): value is string {
  return (
    typeof value === 'string' && value.length <= TOWN_LIFE_MAX_SYMBOL_LENGTH && SYMBOL.test(value)
  );
}

function badDay(day: unknown): boolean {
  return typeof day !== 'number' || !Number.isSafeInteger(day) || day < 0 || day > TOWN_LIFE_MAX_DAY;
}

function symbolProblem(what: string, value: unknown, problems: string[]): void {
  if (!isTownLifeSymbol(value)) problems.push(`${what} "${String(value)}" is not a valid symbol`);
}

function validateActor(actor: TownActorLife, strings: Set<string>, problems: string[]): void {
  const what = `actor "${actor.actorId}"`;
  symbolProblem('actorId', actor.actorId, problems);
  strings.add(actor.actorId);
  if (actor.beliefs.length === 0 && actor.recentRules.length === 0) {
    problems.push(`${what} has no beliefs and no rules`);
  }
  if (actor.beliefs.length > TOWN_LIFE_MAX_BELIEFS) {
    problems.push(`${what} has more than ${String(TOWN_LIFE_MAX_BELIEFS)} beliefs`);
  }
  if (actor.recentRules.length > TOWN_LIFE_MAX_RECENT_RULES) {
    problems.push(`${what} has more than ${String(TOWN_LIFE_MAX_RECENT_RULES)} rules`);
  }
  const pairs = new Set<string>();
  for (const belief of actor.beliefs) {
    symbolProblem('factId', belief.factId, problems);
    symbolProblem('value', belief.value, problems);
    strings.add(belief.factId).add(belief.value);
    const key = `${belief.factId}\u0000${belief.value}`;
    if (pairs.has(key)) {
      problems.push(`${what} repeats belief "${belief.factId}=${belief.value}"`);
    }
    pairs.add(key);
    if (badDay(belief.day)) problems.push(`${what} belief day ${String(belief.day)} is out of range`);
    const source: string = belief.source;
    if (!TOWN_BELIEF_SOURCES.some((known) => known === source)) {
      problems.push(`${what} belief has unknown source "${source}"`);
    }
  }
  const rules = new Set<string>();
  for (const rule of actor.recentRules) {
    symbolProblem('ruleId', rule.ruleId, problems);
    strings.add(rule.ruleId);
    if (rules.has(rule.ruleId)) problems.push(`${what} repeats rule "${rule.ruleId}"`);
    rules.add(rule.ruleId);
    if (badDay(rule.day)) problems.push(`${what} rule day ${String(rule.day)} is out of range`);
  }
}

/** Every structural problem with a saved `life`; empty when it fits the bounds. */
export function validateTownLifeSave(life: TownLifeSaveV1): readonly string[] {
  const problems: string[] = [];
  const version: number = life.version;
  if (version !== TOWN_LIFE_SAVE_VERSION) problems.push(`unsupported version ${String(version)}`);
  if (life.actors.length > TOWN_LIFE_MAX_ACTORS) {
    problems.push(`more than ${String(TOWN_LIFE_MAX_ACTORS)} actors`);
  }
  const strings = new Set<string>();
  const ids = new Set<string>();
  for (const actor of life.actors) {
    if (ids.has(actor.actorId)) problems.push(`duplicate actorId "${actor.actorId}"`);
    ids.add(actor.actorId);
    validateActor(actor, strings, problems);
  }
  if (strings.size > TOWN_LIFE_MAX_SYMBOLS) {
    problems.push(`more than ${String(TOWN_LIFE_MAX_SYMBOLS)} distinct strings`);
  }
  return problems;
}

/** True when `life` fits every bound (`validateTownLifeSave` finds nothing). */
export function townLifeSaveFits(life: TownLifeSaveV1): boolean {
  return validateTownLifeSave(life).length === 0;
}

/** Problems of reading `life` against a fact dictionary: unknown facts or values, exclusive clashes. */
export function validateTownLifeSaveAgainst(
  life: TownLifeSaveV1,
  dictionary: FactDictionary,
): readonly string[] {
  const problems: string[] = [];
  for (const actor of life.actors) {
    const exclusiveSeen = new Set<string>();
    for (const belief of actor.beliefs) {
      const fact = dictionary.facts.find((candidate) => candidate.id === belief.factId);
      if (fact === undefined) {
        problems.push(`actor "${actor.actorId}" believes unknown fact "${belief.factId}"`);
        continue;
      }
      if (!fact.values.includes(belief.value)) {
        problems.push(
          `actor "${actor.actorId}" believes unknown value "${belief.value}" for fact "${belief.factId}"`,
        );
      }
      if (fact.exclusive) {
        if (exclusiveSeen.has(fact.id)) {
          problems.push(`actor "${actor.actorId}" holds two values of exclusive fact "${fact.id}"`);
        }
        exclusiveSeen.add(fact.id);
      }
    }
  }
  return problems;
}

/** The compact JSON of a `life`. Throws `RangeError` listing problems when a bound is broken. */
export function townLifeSaveToJson(life: TownLifeSaveV1): Record<string, unknown> {
  const problems = validateTownLifeSave(life);
  if (problems.length > 0) throw new RangeError(`Invalid TownSave.life: ${problems.join('; ')}`);
  const table: string[] = [];
  const index = new Map<string, number>();
  const sym = (value: string): number => {
    const known = index.get(value);
    if (known !== undefined) return known;
    index.set(value, table.length);
    table.push(value);
    return table.length - 1;
  };
  const actors = life.actors.map((actor) => {
    const actorSym = sym(actor.actorId);
    const beliefs = actor.beliefs.map((belief) => [
      sym(belief.factId),
      sym(belief.value),
      belief.day,
      belief.source === 'witnessed' ? 0 : 1,
    ]);
    const rules = actor.recentRules.map((rule) => [sym(rule.ruleId), rule.day]);
    return [actorSym, beliefs, rules];
  });
  return { v: TOWN_LIFE_SAVE_VERSION, s: table, a: actors };
}

function tuple(value: unknown, length: number, what: string): readonly unknown[] {
  if (!Array.isArray(value) || value.length !== length) {
    throw new TypeError(`${what} must be a list of ${String(length)} items.`);
  }
  return value;
}

function list(value: unknown, what: string): readonly unknown[] {
  if (!Array.isArray(value)) throw new TypeError(`${what} must be a JSON list.`);
  return value;
}

function symbolAt(table: readonly string[], value: unknown): string {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0 || value >= table.length) {
    throw new TypeError(`unknown symbol index ${String(value)}`);
  }
  const found = table[value];
  if (found === undefined) throw new TypeError(`unknown symbol index ${String(value)}`);
  return found;
}

function dayOf(value: unknown, what: string): number {
  if (typeof value !== 'number') throw new TypeError(`${what} must be a number.`);
  return value;
}

function parseTable(raw: unknown): readonly string[] {
  const table = list(raw, 'TownSave.life.s');
  if (table.length > TOWN_LIFE_MAX_SYMBOLS) {
    throw new TypeError(`TownSave.life.s has more than ${String(TOWN_LIFE_MAX_SYMBOLS)} symbols.`);
  }
  const seen = new Set<string>();
  for (const entry of table) {
    if (!isTownLifeSymbol(entry)) {
      throw new TypeError(`TownSave.life.s has an invalid symbol "${String(entry)}".`);
    }
    if (seen.has(entry)) throw new TypeError(`TownSave.life.s repeats symbol "${entry}".`);
    seen.add(entry);
  }
  return table as readonly string[];
}

function parseActor(raw: unknown, table: readonly string[]): TownActorLife {
  const [actorRaw, beliefsRaw, rulesRaw] = tuple(raw, 3, 'TownSave.life actor');
  const beliefs = list(beliefsRaw, 'TownSave.life beliefs').map((item): TownBelief => {
    const [fact, value, day, src] = tuple(item, 4, 'TownSave.life belief');
    if (src !== 0 && src !== 1) throw new TypeError(`unknown belief source ${String(src)}`);
    return {
      factId: symbolAt(table, fact),
      value: symbolAt(table, value),
      day: dayOf(day, 'belief day'),
      source: src === 0 ? 'witnessed' : 'told',
    };
  });
  const recentRules = list(rulesRaw, 'TownSave.life rules').map((item): TownRecentRule => {
    const [rule, day] = tuple(item, 2, 'TownSave.life rule');
    return { ruleId: symbolAt(table, rule), day: dayOf(day, 'rule day') };
  });
  return { actorId: symbolAt(table, actorRaw), beliefs, recentRules };
}

/**
 * Reads a saved `life`. Returns `undefined` for null, undefined or zero actors. Throws
 * `TypeError` on a bad shape, an unknown symbol index or any broken bound. Unknown extra keys
 * are ignored.
 */
export function parseTownLifeSave(json: unknown): TownLifeSaveV1 | undefined {
  if (json === null || json === undefined) return undefined;
  if (!isRecord(json)) throw new TypeError('TownSave.life must be a JSON object.');
  if (json['v'] !== TOWN_LIFE_SAVE_VERSION) {
    throw new TypeError(`Unsupported TownSave.life version: ${String(json['v'])}`);
  }
  const table = parseTable(json['s']);
  const actors = list(json['a'], 'TownSave.life.a').map((raw) => parseActor(raw, table));
  const life: TownLifeSaveV1 = { version: TOWN_LIFE_SAVE_VERSION, actors };
  const problems = validateTownLifeSave(life);
  if (problems.length > 0) throw new TypeError(`Invalid TownSave.life: ${problems.join('; ')}`);
  return actors.length === 0 ? undefined : life;
}
