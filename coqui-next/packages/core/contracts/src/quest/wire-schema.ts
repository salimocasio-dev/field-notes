// Quest Factory: turns a Zod schema into the JSON Schema that is sent to a model, inside the
// subset that Claude, OpenAI and Gemini all accept (doc 43 section 5.1).
//
// The wire schema carries shape only. Length and numeric bounds and every cross-field rule are
// stripped from it, so the same Zod schema must run `.safeParse()` locally on every model reply
// and its failures go back to the model (see describeIssues in ids.ts).
import { z } from 'zod';

export const WIRE_MAX_UNION_PROPERTIES = 16;
export const WIRE_MAX_NULLABLE_PROPERTIES = 24;
export const WIRE_MAX_ENUM_VALUES = 1000;
export const WIRE_LARGE_ENUM_THRESHOLD = 250;
export const WIRE_MAX_LARGE_ENUM_CHARS = 15000;
export const WIRE_MAX_TOTAL_CHARS = 120000;
export const WIRE_MAX_PROPERTIES = 5000;
export const WIRE_MAX_NESTING_DEPTH = 10;

export interface WireSchemaBudgets {
  readonly maxUnionProperties: number;
  readonly maxNullableProperties: number;
  readonly maxEnumValues: number;
  readonly largeEnumThreshold: number;
  readonly maxLargeEnumChars: number;
  readonly maxTotalChars: number;
  readonly maxProperties: number;
  readonly maxNestingDepth: number;
}

export const DEFAULT_WIRE_BUDGETS: WireSchemaBudgets = {
  maxUnionProperties: WIRE_MAX_UNION_PROPERTIES,
  maxNullableProperties: WIRE_MAX_NULLABLE_PROPERTIES,
  maxEnumValues: WIRE_MAX_ENUM_VALUES,
  largeEnumThreshold: WIRE_LARGE_ENUM_THRESHOLD,
  maxLargeEnumChars: WIRE_MAX_LARGE_ENUM_CHARS,
  maxTotalChars: WIRE_MAX_TOTAL_CHARS,
  maxProperties: WIRE_MAX_PROPERTIES,
  maxNestingDepth: WIRE_MAX_NESTING_DEPTH,
};

export interface WireSchemaOptions {
  readonly budgets?: Partial<WireSchemaBudgets>;
}

export interface WireSchemaStats {
  readonly unionProperties: number;
  readonly nullableProperties: number;
  readonly enumValues: number;
  readonly totalChars: number;
  readonly properties: number;
  readonly maxNestingDepth: number;
}

export interface WireSchemaIssue {
  // A JSON-pointer-like path, for example /properties/steps/items/properties/trigger.
  readonly path: string;
  readonly rule: string;
  readonly message: string;
}

export type WireSchemaResult =
  | {
      readonly ok: true;
      readonly schema: Record<string, unknown>;
      readonly stats: WireSchemaStats;
    }
  | { readonly ok: false; readonly issues: WireSchemaIssue[] };

// Rule 6: numeric and length keywords are removed from the wire schema.
export const WIRE_STRIPPED_KEYWORDS: readonly string[] = [
  'minimum',
  'maximum',
  'exclusiveMinimum',
  'exclusiveMaximum',
  'multipleOf',
  'minLength',
  'maxLength',
  'pattern',
  'format',
  'minItems',
  'maxItems',
  'uniqueItems',
  'minProperties',
  'maxProperties',
];

// Rule 5: any other keyword is refused (`$ref`, `$defs`, `allOf`, `not`, `if`, ...).
export const WIRE_ALLOWED_KEYWORDS: readonly string[] = [
  'type',
  'properties',
  'required',
  'additionalProperties',
  'items',
  'enum',
  'const',
  'anyOf',
  'description',
  'title',
];

type Json = Record<string, unknown>;

function isRecord(value: unknown): value is Json {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function admitsNull(node: Json): boolean {
  const type = node['type'];
  if (type === 'null') return true;
  if (Array.isArray(type) && type.includes('null')) return true;
  const branches = node['anyOf'];
  return Array.isArray(branches) && branches.some((b) => isRecord(b) && b['type'] === 'null');
}

function isUnion(node: Json): boolean {
  return Array.isArray(node['type']) || Array.isArray(node['anyOf']);
}

export function toStrictWireJsonSchema(
  schema: z.ZodType,
  options: WireSchemaOptions = {},
): WireSchemaResult {
  const budgets: WireSchemaBudgets = {
    ...DEFAULT_WIRE_BUDGETS,
    ...options.budgets,
  };
  const issues: WireSchemaIssue[] = [];
  const report = (path: string, rule: string, message: string): void => {
    issues.push({ path, rule, message });
  };

  let emitted: Json;
  try {
    const raw: unknown = z.toJSONSchema(schema, {
      target: 'draft-2020-12',
      io: 'input',
      unrepresentable: 'throw',
      cycles: 'throw',
      reused: 'inline',
    });
    if (!isRecord(raw)) throw new Error('the emitted JSON Schema is not an object');
    emitted = raw;
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return {
      ok: false,
      issues: [{ path: '', rule: 'unrepresentable', message }],
    };
  }
  delete emitted['$schema'];

  if (Array.isArray(emitted['oneOf']) || Array.isArray(emitted['anyOf'])) {
    report('', 'root.union', 'the root must be a plain object, not a union');
  } else if (emitted['type'] !== 'object') {
    report('', 'root.type', 'the root must have type "object"');
  }

  // Phase 1: a cleaned copy of a schema node, with unsatisfiable parts pruned. `dead` is the path
  // of the first empty-enum leaf that makes the node unsatisfiable, or null. A union branch that
  // is dead is dropped; any other dead node makes its parent dead, up to the root.
  interface Cleaned {
    readonly node: Json;
    readonly dead: string | null;
  }
  const clean = (input: unknown, path: string): Cleaned => {
    if (!isRecord(input)) {
      report(path, 'keyword.unsupported', 'a boolean or non-object schema is not allowed');
      return { node: {}, dead: null };
    }
    const node: Json = {};
    let dead: string | null = null;
    for (const [key, value] of Object.entries(input)) {
      if (WIRE_STRIPPED_KEYWORDS.includes(key)) continue;
      if (key === 'oneOf' && Array.isArray(value)) {
        // Rule 1: no oneOf at any depth.
        if (input['anyOf'] === undefined) node['anyOf'] = value;
        else report(path, 'oneOf', 'has both oneOf and anyOf');
        continue;
      }
      // Zod emits `{ not: {} }` for an enum with no values: nothing can satisfy it.
      if (key === 'not' && isRecord(value) && Object.keys(value).length === 0) {
        dead = path;
        continue;
      }
      if (!WIRE_ALLOWED_KEYWORDS.includes(key)) {
        report(path, 'keyword.unsupported', `the keyword "${key}" is not allowed on the wire`);
      }
      node[key] = value;
    }
    if (Array.isArray(node['enum']) && node['enum'].length === 0) dead = path;

    // Every node is typed: infer the type of a bare enum or const from its values.
    if (node['type'] === undefined && node['anyOf'] === undefined && dead === null) {
      const values: unknown[] | undefined = Array.isArray(node['enum'])
        ? node['enum']
        : 'const' in node
          ? [node['const']]
          : undefined;
      const kinds: string[] = [];
      let typeable = values !== undefined;
      for (const value of values ?? []) {
        const kind = value === null ? 'null' : typeof value;
        if (kind === 'string' || kind === 'number' || kind === 'boolean' || kind === 'null') {
          if (!kinds.includes(kind)) kinds.push(kind);
        } else {
          typeable = false;
        }
      }
      if (typeable && kinds.length > 0) {
        node['type'] = kinds.length === 1 ? kinds[0] : kinds;
      } else {
        report(path, 'type.missing', 'every schema node needs a type');
      }
    }

    const properties = node['properties'];
    if (node['type'] === 'object' || properties !== undefined) {
      if (node['additionalProperties'] !== false) {
        report(path, 'additionalProperties', 'every object needs additionalProperties: false');
      }
      const required = node['required'];
      const requiredKeys = Array.isArray(required) ? required : [];
      for (const key of isRecord(properties) ? Object.keys(properties) : []) {
        if (!requiredKeys.includes(key)) {
          report(
            `${path}/properties/${key}`,
            'required',
            `the property "${key}" must be required (optional means nullable)`,
          );
        }
      }
    }
    if (isRecord(properties)) {
      const cleaned: Json = {};
      for (const [key, child] of Object.entries(properties)) {
        const result = clean(child, `${path}/properties/${key}`);
        cleaned[key] = result.node;
        dead ??= result.dead;
      }
      node['properties'] = cleaned;
    }
    if (node['items'] !== undefined) {
      const result = clean(node['items'], `${path}/items`);
      node['items'] = result.node;
      dead ??= result.dead;
    }
    const branches = node['anyOf'];
    if (Array.isArray(branches)) {
      const kept: Json[] = [];
      const deadPaths: string[] = [];
      branches.forEach((branch, index) => {
        const result = clean(branch, `${path}/anyOf/${String(index)}`);
        if (result.dead === null) kept.push(result.node);
        else deadPaths.push(result.dead);
      });
      node['anyOf'] = kept;
      // A union with no branch left is unsatisfiable, whether it was empty as emitted or every
      // branch was pruned. One branch left stays as a one-branch anyOf.
      if (kept.length === 0) dead ??= deadPaths[0] ?? path;
    }
    return { node, dead };
  };
  const cleanedRoot = clean(emitted, '');
  if (cleanedRoot.dead !== null) {
    report(
      cleanedRoot.dead,
      'enum.empty',
      'an enum with no values cannot be satisfied and no union branch can be pruned',
    );
  }
  const wire = cleanedRoot.node;

  // Phase 2: count the budgets on the pruned schema only.
  let unionProperties = 0;
  let nullableProperties = 0;
  let enumValues = 0;
  let totalChars = 0;
  let propertyCount = 0;
  let maxNestingDepth = 0;
  const measure = (node: Json, path: string, isProperty: boolean, objectDepth: number): void => {
    if (isProperty && isUnion(node)) {
      unionProperties += 1;
      if (admitsNull(node)) nullableProperties += 1;
    }
    const sizeOf = (value: unknown): number =>
      typeof value === 'string' ? value.length : JSON.stringify(value).length;
    const values = node['enum'];
    if (Array.isArray(values)) {
      enumValues += values.length;
      let chars = 0;
      for (const value of values) chars += sizeOf(value);
      totalChars += chars;
      if (values.length > budgets.largeEnumThreshold && chars > budgets.maxLargeEnumChars) {
        report(
          path,
          'budget.largeEnumChars',
          `an enum of ${String(values.length)} values has ${String(chars)} characters; the limit is ${String(budgets.maxLargeEnumChars)}`,
        );
      }
    }
    if ('const' in node) totalChars += sizeOf(node['const']);
    let depth = objectDepth;
    const props = node['properties'];
    if (isRecord(props)) {
      depth = objectDepth + 1;
      maxNestingDepth = Math.max(maxNestingDepth, depth);
      for (const [key, child] of Object.entries(props)) {
        propertyCount += 1;
        totalChars += key.length;
        if (isRecord(child)) measure(child, `${path}/properties/${key}`, true, depth);
      }
    } else if (node['type'] === 'object') {
      depth = objectDepth + 1;
      maxNestingDepth = Math.max(maxNestingDepth, depth);
    }
    const items = node['items'];
    if (isRecord(items)) measure(items, `${path}/items`, true, depth);
    const branches = node['anyOf'];
    if (Array.isArray(branches)) {
      branches.forEach((branch, index) => {
        if (isRecord(branch)) measure(branch, `${path}/anyOf/${String(index)}`, false, depth);
      });
    }
  };
  if (cleanedRoot.dead === null) measure(wire, '', false, 0);

  const over = (rule: string, label: string, count: number, limit: number): void => {
    if (count > limit) {
      report('', rule, `${String(count)} ${label}; the limit is ${String(limit)}`);
    }
  };
  over(
    'budget.unionProperties',
    'union-typed properties',
    unionProperties,
    budgets.maxUnionProperties,
  );
  over(
    'budget.nullableProperties',
    'nullable properties',
    nullableProperties,
    budgets.maxNullableProperties,
  );
  over('budget.enumValues', 'enum values', enumValues, budgets.maxEnumValues);
  over('budget.totalChars', 'characters in names and values', totalChars, budgets.maxTotalChars);
  over('budget.properties', 'object properties', propertyCount, budgets.maxProperties);
  over('budget.nestingDepth', 'levels of object nesting', maxNestingDepth, budgets.maxNestingDepth);

  if (issues.length > 0) return { ok: false, issues };
  return {
    ok: true,
    schema: wire,
    stats: {
      unionProperties,
      nullableProperties,
      enumValues,
      totalChars,
      properties: propertyCount,
      maxNestingDepth,
    },
  };
}
