/**
 * Living-World authoring contracts: the fact dictionary (what the Town can know and who knows it
 * from the start) and isolated authored storylets (short recorded line chains). Storylets never
 * share state with legacy dialogue or encounters. This file holds the types and the structural
 * validators; the single `mayPresentLine` gate lives in `@coqui/world`.
 *
 * @module
 */
import { isTownLifeSymbol } from './life-save';

/** The version of the fact dictionary and the storylet catalog. */
export const TOWN_LIFE_CATALOG_VERSION = 1 as const;
/** Longest caption of one storylet line, in UTF-16 code units. */
export const TOWN_LIFE_MAX_CAPTION_CHARS = 52;
/** Most lines in one storylet (an `onReply` chain). */
export const TOWN_LIFE_MAX_CHAIN_LINES = 3;
/** Longest total duration of one storylet's lines. */
export const TOWN_LIFE_MAX_CHAIN_MS = 8000;

/** Actors that know a public fact value from the start (a clerk knows where the bread is). */
export interface JurisdictionPrior {
  /** Never empty; no repeats. */
  readonly actorIds: readonly string[];
  /** One of the fact's values. */
  readonly value: string;
}

/** A proposition the Town can know. */
export interface FactDefinition {
  /** e.g. `bread.location`; unique in its dictionary; never empty. */
  readonly id: string;
  /** Praxis `!` (true): one value at a time, a new one overwrites. Praxis `.` (false): a set of values. */
  readonly exclusive: boolean;
  /** The allowed value ids (e.g. `colmado`); at least one; no repeats; never empty strings. */
  readonly values: readonly string[];
  /** Days a learned belief lasts; null = never expires. A safe integer >= 1 when given. */
  readonly ttlDays: number | null;
  /** Who knows which value from the start. */
  readonly priors: readonly JurisdictionPrior[];
}

/** One locale's fact dictionary (`fact_dictionary.json`). */
export interface FactDictionary {
  /** Always `TOWN_LIFE_CATALOG_VERSION`. */
  readonly version: typeof TOWN_LIFE_CATALOG_VERSION;
  /** The pack locale it belongs to, e.g. `es`; never empty. */
  readonly locale: string;
  /** The facts. */
  readonly facts: readonly FactDefinition[];
}

/** The exact proposition a line asks about or asserts. */
export type FactUtterance =
  | { readonly act: 'ask'; readonly factId: string }
  | { readonly act: 'tell'; readonly factId: string; readonly value: string };

/** One recorded line of a storylet. */
export interface StoryLine {
  /** Unique within its storylet; never empty. */
  readonly id: string;
  /** An actor id from the storylet's cast, or `player` for a learner speaking turn. */
  readonly speakerId: string;
  /** The recorded clip; never empty. Learner turns use the model clip. */
  readonly clipId: string;
  /** The target-language caption; 1..TOWN_LIFE_MAX_CAPTION_CHARS chars. */
  readonly caption: string;
  /** Safe integer > 0. */
  readonly durationMs: number;
  /** What the line asks or tells, when it carries a fact. Required on a `player` line of an `infoGap` storylet. */
  readonly utterance?: FactUtterance;
  /** The id of the line that answers this one; absent ends the chain. */
  readonly onReply?: string;
}

/** A belief an actor must hold for the storylet to run. */
export interface StoryCondition {
  /** A member of the storylet's cast. */
  readonly actorId: string;
  /** A fact of the dictionary. */
  readonly factId: string;
  /** One of the fact's values. */
  readonly value: string;
}

/** The kinds of storylet. */
export const STORYLET_KINDS = ['banter', 'infoGap'] as const;
/** One of `STORYLET_KINDS`. */
export type StoryletKind = (typeof STORYLET_KINDS)[number];

/** An isolated authored storylet; never shares state with legacy dialogue or encounters. */
export interface Storylet {
  /** Unique in its catalog; never empty. */
  readonly id: string;
  /** `banter` is overheard and never graded; `infoGap` holds a learner speaking turn. */
  readonly kind: StoryletKind;
  /** Rooms it may run in; at least one; no repeats. */
  readonly roomIds: readonly string[];
  /** Its NPC cast; at least one; no repeats; never `player`. All must be present. */
  readonly actorIds: readonly string[];
  /** Beliefs that must hold for it to run. */
  readonly requires: readonly StoryCondition[];
  /** Rotation bucket for variety. */
  readonly bucket: 'a' | 'b';
  /** Higher runs first; a safe integer in [0, 100]. */
  readonly saliency: number;
  /** Whether the learner's turn is graded; must be false for `banter`. */
  readonly graded: boolean;
  /** The chain; `lines[0]` opens it; 1..TOWN_LIFE_MAX_CHAIN_LINES lines. */
  readonly lines: readonly StoryLine[];
}

/** One locale's storylets (`town_life.json`). */
export interface TownLifeCatalog {
  /** Always `TOWN_LIFE_CATALOG_VERSION`. */
  readonly version: typeof TOWN_LIFE_CATALOG_VERSION;
  /** The pack locale; must match the dictionary's. */
  readonly locale: string;
  /** The storylets. */
  readonly storylets: readonly Storylet[];
}

/** What the single `mayPresentLine` gate (in @coqui/world) may look at. */
export interface AuthorizedStoryView {
  /** The room the learner is in. */
  readonly roomId: string;
  /** The actors on stage. */
  readonly presentActorIds: ReadonlySet<string>;
  /** The values `actorId` believes for `factId` (priors included); empty when none. */
  beliefValues(actorId: string, factId: string): readonly string[];
}

function notSymbol(what: string, value: string): string {
  return `${what} "${value}" is not a save symbol (ASCII [A-Za-z0-9_.:-], at most 24 chars)`;
}

/** Every problem with a fact dictionary; empty when valid. */
export function validateFactDictionary(dictionary: FactDictionary): readonly string[] {
  const problems: string[] = [];
  const version: number = dictionary.version;
  if (version !== TOWN_LIFE_CATALOG_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  if (dictionary.locale === '') problems.push('empty locale');
  const ids = new Set<string>();
  for (const fact of dictionary.facts) {
    const what = `fact "${fact.id}"`;
    if (fact.id === '') problems.push('fact with an empty id');
    else if (!isTownLifeSymbol(fact.id)) problems.push(notSymbol('fact id', fact.id));
    else if (ids.has(fact.id)) problems.push(`duplicate fact id "${fact.id}"`);
    ids.add(fact.id);
    if (fact.values.length === 0) problems.push(`${what} has no values`);
    const values = new Set<string>();
    for (const value of fact.values) {
      if (value === '') problems.push(`${what} has an empty value`);
      else if (!isTownLifeSymbol(value)) problems.push(notSymbol('fact value', value));
      else if (values.has(value)) problems.push(`${what} repeats value "${value}"`);
      values.add(value);
    }
    if (fact.ttlDays !== null && (!Number.isSafeInteger(fact.ttlDays) || fact.ttlDays < 1)) {
      problems.push(`${what} ttlDays must be null or a safe integer >= 1`);
    }
    const given = new Map<string, string>();
    for (const prior of fact.priors) {
      if (prior.actorIds.length === 0) problems.push(`${what} has a prior with no actorIds`);
      if (!values.has(prior.value)) {
        problems.push(`${what} has a prior with unknown value "${prior.value}"`);
      }
      const inPrior = new Set<string>();
      for (const actorId of prior.actorIds) {
        if (actorId === '') problems.push(`${what} has a prior with an empty actorId`);
        else if (!isTownLifeSymbol(actorId)) problems.push(notSymbol('actor id', actorId));
        else if (inPrior.has(actorId)) {
          problems.push(`${what} has a prior that repeats actorId "${actorId}"`);
        }
        inPrior.add(actorId);
        const before = given.get(actorId);
        if (fact.exclusive && before !== undefined && before !== prior.value) {
          problems.push(`${what} is exclusive but gives "${actorId}" two values`);
        }
        given.set(actorId, prior.value);
      }
    }
  }
  return problems;
}

function priorGives(dictionary: FactDictionary, actorId: string, factId: string, value: string) {
  const fact = dictionary.facts.find((candidate) => candidate.id === factId);
  return (
    fact !== undefined &&
    fact.priors.some((prior) => prior.value === value && prior.actorIds.includes(actorId))
  );
}

function checkUtterance(
  line: StoryLine,
  dictionary: FactDictionary,
  problems: string[],
): void {
  const { utterance } = line;
  if (utterance === undefined) return;
  const fact = dictionary.facts.find((candidate) => candidate.id === utterance.factId);
  if (fact === undefined) {
    problems.push(`line "${line.id}" has unknown fact "${utterance.factId}"`);
    return;
  }
  if (utterance.act === 'tell' && !fact.values.includes(utterance.value)) {
    problems.push(
      `line "${line.id}" has unknown value "${utterance.value}" for fact "${utterance.factId}"`,
    );
  }
}

function checkChain(storylet: Storylet, problems: string[]): void {
  const byId = new Map(storylet.lines.map((line) => [line.id, line] as const));
  const inbound = new Map<string, number>();
  for (const line of storylet.lines) {
    if (line.onReply === undefined) continue;
    if (!byId.has(line.onReply)) {
      problems.push(`line "${line.id}" replies to missing line "${line.onReply}"`);
      continue;
    }
    if (line.onReply === storylet.lines[0]?.id) {
      problems.push(`line "${line.id}" replies to the opening line`);
    }
    inbound.set(line.onReply, (inbound.get(line.onReply) ?? 0) + 1);
  }
  for (const [id, count] of inbound) {
    if (count > 1) problems.push(`line "${id}" is reached twice`);
  }
  const first = storylet.lines[0];
  if (first === undefined) return;
  const reached = new Set<string>();
  let current: StoryLine | undefined = first;
  while (current !== undefined && !reached.has(current.id)) {
    reached.add(current.id);
    current = current.onReply === undefined ? undefined : byId.get(current.onReply);
  }
  for (const line of storylet.lines) {
    if (!reached.has(line.id)) problems.push(`line "${line.id}" is not reachable from the first line`);
  }
}

function checkLines(storylet: Storylet, dictionary: FactDictionary, problems: string[]): void {
  const { lines } = storylet;
  if (lines.length === 0 || lines.length > TOWN_LIFE_MAX_CHAIN_LINES) {
    problems.push(`needs 1 to ${String(TOWN_LIFE_MAX_CHAIN_LINES)} lines, has ${String(lines.length)}`);
  }
  const ids = new Set<string>();
  let total = 0;
  for (const line of lines) {
    const what = `line "${line.id}"`;
    if (line.id === '') problems.push('line with an empty id');
    else if (ids.has(line.id)) problems.push(`duplicate line id "${line.id}"`);
    ids.add(line.id);
    const player = line.speakerId === 'player';
    if (!player && !storylet.actorIds.includes(line.speakerId)) {
      problems.push(`${what} speaker "${line.speakerId}" is not in the cast`);
    }
    if (player && storylet.kind === 'banter') problems.push(`${what} is a player line in banter`);
    if (line.clipId === '') problems.push(`${what} has an empty clipId`);
    if (line.caption === '' || line.caption.length > TOWN_LIFE_MAX_CAPTION_CHARS) {
      problems.push(`${what} caption must be 1 to ${String(TOWN_LIFE_MAX_CAPTION_CHARS)} chars`);
    }
    if (!Number.isSafeInteger(line.durationMs) || line.durationMs <= 0) {
      problems.push(`${what} durationMs must be a safe integer > 0`);
    } else {
      total += line.durationMs;
    }
    checkUtterance(line, dictionary, problems);
    const { utterance } = line;
    if (!player && utterance?.act === 'tell') {
      const { factId, value } = utterance;
      const allowed =
        priorGives(dictionary, line.speakerId, factId, value) ||
        storylet.requires.some(
          (need) =>
            need.actorId === line.speakerId && need.factId === factId && need.value === value,
        );
      if (!allowed) {
        problems.push(
          `${what} discloses "${factId}=${value}" that "${line.speakerId}" may not know`,
        );
      }
    }
  }
  if (total > TOWN_LIFE_MAX_CHAIN_MS) {
    problems.push(`lines last ${String(total)} ms, more than ${String(TOWN_LIFE_MAX_CHAIN_MS)} ms`);
  }
  if (storylet.kind === 'infoGap') {
    const playerLines = lines.filter((line) => line.speakerId === 'player');
    if (playerLines.length === 0) problems.push('infoGap has no player line');
    for (const line of playerLines) {
      if (line.utterance === undefined) problems.push(`player line "${line.id}" has no utterance`);
    }
  }
  checkChain(storylet, problems);
}

function uniqueNonEmpty(what: string, values: readonly string[], problems: string[]): void {
  const seen = new Set<string>();
  if (values.length === 0) problems.push(`${what} is empty`);
  for (const value of values) {
    if (value === '') problems.push(`${what} has an empty entry`);
    else if (seen.has(value)) problems.push(`${what} repeats "${value}"`);
    seen.add(value);
  }
}

function checkRequires(storylet: Storylet, dictionary: FactDictionary, problems: string[]): void {
  for (const need of storylet.requires) {
    if (!storylet.actorIds.includes(need.actorId)) {
      problems.push(`requires actor "${need.actorId}" who is not in the cast`);
    }
    const fact = dictionary.facts.find((candidate) => candidate.id === need.factId);
    if (fact === undefined) problems.push(`unknown fact "${need.factId}"`);
    else if (!fact.values.includes(need.value)) {
      problems.push(`unknown value "${need.value}" for fact "${need.factId}"`);
    }
  }
}

function validateStorylet(
  storylet: Storylet,
  dictionary: FactDictionary,
  problems: string[],
): void {
  const found: string[] = [];
  if (!STORYLET_KINDS.some((kind) => kind === storylet.kind)) {
    found.push(`unknown kind "${storylet.kind}"`);
  }
  const bucket: string = storylet.bucket;
  if (bucket !== 'a' && bucket !== 'b') found.push(`unknown bucket "${bucket}"`);
  uniqueNonEmpty('roomIds', storylet.roomIds, found);
  uniqueNonEmpty('actorIds', storylet.actorIds, found);
  if (storylet.actorIds.includes('player')) found.push('actorIds contains "player"');
  if (storylet.id !== '' && !isTownLifeSymbol(storylet.id)) {
    found.push(notSymbol('storylet id', storylet.id));
  }
  for (const actorId of storylet.actorIds) {
    if (actorId !== '' && !isTownLifeSymbol(actorId)) found.push(notSymbol('actor id', actorId));
  }
  if (!Number.isSafeInteger(storylet.saliency) || storylet.saliency < 0 || storylet.saliency > 100) {
    found.push('saliency must be a safe integer in [0, 100]');
  }
  if (storylet.kind === 'banter' && storylet.graded) found.push('banter must not be graded');
  checkRequires(storylet, dictionary, found);
  checkLines(storylet, dictionary, found);
  for (const problem of found) problems.push(`storylet "${storylet.id}": ${problem}`);
}

/** Every problem with a storylet catalog read against its dictionary; empty when valid. */
export function validateTownLifeCatalog(
  catalog: TownLifeCatalog,
  dictionary: FactDictionary,
): readonly string[] {
  const problems: string[] = [];
  const version: number = catalog.version;
  if (version !== TOWN_LIFE_CATALOG_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  if (catalog.locale === '') problems.push('empty locale');
  if (catalog.locale !== dictionary.locale) {
    problems.push(
      `catalog locale "${catalog.locale}" does not match dictionary locale "${dictionary.locale}"`,
    );
  }
  const ids = new Set<string>();
  for (const storylet of catalog.storylets) {
    if (storylet.id === '') problems.push('storylet with an empty id');
    else if (ids.has(storylet.id)) problems.push(`duplicate storylet id "${storylet.id}"`);
    ids.add(storylet.id);
    validateStorylet(storylet, dictionary, problems);
  }
  return problems;
}
