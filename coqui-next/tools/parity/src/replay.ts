export type Json = null | boolean | number | string | readonly Json[] | JsonObject;
export interface JsonObject {
  readonly [key: string]: Json;
}

export interface Step {
  readonly operation: string;
  readonly input: JsonObject;
  readonly expected: Json;
}

export interface Scenario {
  readonly id: string;
  readonly setup: JsonObject;
  readonly steps: readonly Step[];
}

export interface Fixture {
  readonly name: string;
  readonly version: 1;
  readonly baseline: string;
  readonly timeZone: string;
  readonly seed: number;
  readonly scenarios: readonly Scenario[];
}

export interface ReplayAdapter {
  run(operation: string, input: JsonObject): Json | Promise<Json>;
}

const operationInputs = {
  palabras_scheduler: { answer: ["atMs", "word", "skill", "ok", "responseMs"], reload: ["legacyScheduler"] },
  study_calendar: { nextMorning: ["atMs"] },
  placement_spread: { presumeSkillSpread: ["skill", "words", "minDays", "maxDays"], reload: [] },
  word_keys: { wordProgressKey: ["word"], mergeWordKey: ["from", "into"], reload: [] },
  rng: { next: ["count"] },
  town_engine_state: {
    addLearningMinutesAndSync: ["minutes"],
    makeListeningDue: ["word"],
    syncClock: ["atMs"],
    travelTo: ["buildingId"],
    completeListeningChallenge: ["targetWordId", "pick"],
    recordWordMet: ["wordId"],
  },
  town_a1: {
    inspectStages: [],
    markMetAndInspectStages: ["progressKeys"],
  },
  town_graduation: {
    markMetAndCheckGraduation: ["progressKeys"],
    shouldTriggerGrowUp: ["snapshotLearnerLevel", "markA1Done", "alreadyHandledInSession", "save"],
  },
  progress_backup: {
    studyAndRecordStreak: ["language", "word", "minutes"],
    reloadStores: [],
    saveTownAndBooks: ["townKey", "townSave", "shelfKey", "shelf", "books"],
    makeFile: ["build"],
    inspect: ["fileFrom"],
    restore: ["fileFrom"],
  },
} satisfies Record<string, Record<string, readonly string[]>>;

export const fixtureNames = Object.freeze(Object.keys(operationInputs).sort());

function requireSchema(condition: unknown, path: string): asserts condition {
  if (!condition) throw new TypeError(`Invalid parity fixture at ${path}`);
}

function isArray(value: unknown): value is readonly unknown[] {
  return Array.isArray(value);
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null &&
    (Object.getPrototypeOf(value) === Object.prototype || Object.getPrototypeOf(value) === null);
}

function exactKeys(value: Record<string, unknown>, keys: readonly string[], path: string) {
  requireSchema(
    Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key)),
    path,
  );
}

function parseJson(value: unknown, path: string): Json {
  if (value === null || typeof value === "boolean" || typeof value === "string") return value;
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (isArray(value)) {
    return Object.freeze(value.map((entry, i) => parseJson(entry, `${path}[${String(i)}]`)));
  }
  return parseObject(value, path);
}

function parseObject(value: unknown, path: string): JsonObject {
  requireSchema(isObject(value), path);
  return Object.freeze(Object.fromEntries(
    Object.entries(value).map(([key, entry]) => [key, parseJson(entry, `${path}.${key}`)]),
  ));
}

const integerInputs = new Set(["atMs", "count", "minDays", "maxDays", "responseMs"]);
const booleanInputs = new Set(["ok", "legacyScheduler", "markA1Done", "alreadyHandledInSession"]);
const objectInputs = new Set(["save", "townSave", "books", "initialDestination"]);

function validInput(key: string, value: Json): boolean {
  if (integerInputs.has(key)) {
    return (key === "responseMs" && value === null) ||
      (typeof value === "number" && Number.isSafeInteger(value));
  }
  if (booleanInputs.has(key)) return typeof value === "boolean";
  if (objectInputs.has(key)) return isObject(value);
  if (key === "words" || key === "progressKeys") {
    return isArray(value) && value.every((entry) => typeof entry === "string");
  }
  if (key === "shelf") return isArray(value) && value.every(isObject);
  if (key === "minutes") return typeof value === "number";
  if (key === "skill") return value === "ear" || value === "mouth" || value === "read";
  return typeof value === "string";
}

function parseStep(value: unknown, operations: Record<string, readonly string[]>, path: string): Step {
  requireSchema(isObject(value), path);
  exactKeys(value, ["operation", "input", "expected"], path);
  const operation = value["operation"];
  requireSchema(typeof operation === "string" && Object.hasOwn(operations, operation), `${path}.operation`);
  const input = parseObject(value["input"], `${path}.input`);
  const required = operations[operation] ?? [];
  const keys = operation === "restore" && Object.hasOwn(input, "failOnceOnBookWrite")
    ? [...required, "failOnceOnBookWrite", "initialDestination"] : required;
  exactKeys(input, keys, `${path}.input`);
  for (const [key, entry] of Object.entries(input)) {
    requireSchema(validInput(key, entry), `${path}.input.${key}`);
  }
  const expected = parseJson(value["expected"], `${path}.expected`);
  if (operation === "wordProgressKey") requireSchema(typeof expected === "string", `${path}.expected`);
  else if (operation === "shouldTriggerGrowUp") requireSchema(typeof expected === "boolean", `${path}.expected`);
  else if (operation === "next") {
    requireSchema(isArray(expected) && expected.length === input["count"] &&
      expected.every((sample) => typeof sample === "number" && sample >= 0 && sample < 1), `${path}.expected`);
  } else {
    requireSchema(isObject(expected) && Object.keys(expected).length > 0, `${path}.expected`);
  }
  return Object.freeze({ operation, input, expected });
}

function parseScenario(value: unknown, operations: Record<string, readonly string[]>, path: string): Scenario {
  requireSchema(isObject(value), path);
  exactKeys(value, ["id", "setup", "steps"], path);
  const id = value["id"];
  requireSchema(typeof id === "string" && /^[a-z][a-z0-9_-]*$/.test(id), `${path}.id`);
  const setup = parseObject(value["setup"], `${path}.setup`);
  const steps = value["steps"];
  requireSchema(isArray(steps) && steps.length > 0, `${path}.steps`);
  return Object.freeze({
    id,
    setup,
    steps: Object.freeze(steps.map((entry, i) => parseStep(entry, operations, `${path}.steps[${String(i)}]`))),
  });
}

export function parseFixture(value: unknown): Fixture {
  requireSchema(isObject(value), "fixture");
  exactKeys(value, ["version", "name", "baseline", "timeZone", "seed", "scenarios"], "fixture");
  const { version, name, baseline, timeZone, seed, scenarios } = value;
  requireSchema(version === 1, "fixture.version");
  requireSchema(typeof name === "string" && Object.hasOwn(operationInputs, name), "fixture.name");
  requireSchema(typeof baseline === "string" && /^[a-f0-9]{40}$/.test(baseline), "fixture.baseline");
  requireSchema(typeof timeZone === "string" && timeZone.length > 0, "fixture.timeZone");
  requireSchema(typeof seed === "number" && Number.isSafeInteger(seed), "fixture.seed");
  requireSchema(isArray(scenarios) && scenarios.length > 0, "fixture.scenarios");
  const operations = operationInputs[name as keyof typeof operationInputs];
  const parsed = scenarios.map((entry, i) => parseScenario(entry, operations, `fixture.scenarios[${String(i)}]`));
  requireSchema(new Set(parsed.map(({ id }) => id)).size === parsed.length, "fixture.scenarios duplicate IDs");
  return Object.freeze({ version, name, baseline, timeZone, seed, scenarios: Object.freeze(parsed) });
}

function isJsonArray(value: Json): value is readonly Json[] {
  return Array.isArray(value);
}

// Keys are unordered in JSON objects, while order is significant in arrays.
function canonical(value: Json): string {
  if (isJsonArray(value)) return `[${value.map(canonical).join(",")}]`;
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  return `{${Object.entries(value).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
    .map(([key, entry]) => `${JSON.stringify(key)}:${canonical(entry)}`).join(",")}}`;
}

/** Run future port code on each scenario, preserving state between its steps. */
export async function replay(
  fixture: Fixture,
  createAdapter: (setup: JsonObject, scenarioId: string) => ReplayAdapter | Promise<ReplayAdapter>,
): Promise<number> {
  let compared = 0;
  for (const { setup, steps, id } of fixture.scenarios) {
    const adapter = await createAdapter(setup, id);
    for (const [index, { operation, input, expected }] of steps.entries()) {
      const context = `${fixture.name}/${id} step ${String(index + 1)} (${operation})`;
      const actual = parseJson(await adapter.run(operation, input), context);
      if (canonical(actual) !== canonical(expected)) {
        throw new Error(`${context}: expected ${canonical(expected)}, received ${canonical(actual)}`);
      }
      compared++;
    }
  }
  return compared;
}
