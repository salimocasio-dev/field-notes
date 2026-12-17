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

export interface WireSchemaBudgets {
  readonly maxUnionProperties: number;
  readonly maxNullableProperties: number;
  readonly maxEnumValues: number;
  readonly largeEnumThreshold: number;
  readonly maxLargeEnumChars: number;
}

export const DEFAULT_WIRE_BUDGETS: WireSchemaBudgets = {
  maxUnionProperties: WIRE_MAX_UNION_PROPERTIES,
  maxNullableProperties: WIRE_MAX_NULLABLE_PROPERTIES,
  maxEnumValues: WIRE_MAX_ENUM_VALUES,
  largeEnumThreshold: WIRE_LARGE_ENUM_THRESHOLD,
  maxLargeEnumChars: WIRE_MAX_LARGE_ENUM_CHARS,
};

export interface WireSchemaOptions {
  readonly budgets?: Partial<WireSchemaBudgets>;
}

export interface WireSchemaStats {
  readonly unionProperties: number;
  readonly nullableProperties: number;
  readonly enumValues: number;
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

  let unionProperties = 0;
  let nullableProperties = 0;
  let enumValues = 0;

  // Returns a cleaned copy of a schema node; the emitted schema is never changed in place.
  const walk = (input: unknown, path: string, isProperty: boolean): Json => {
    if (!isRecord(input)) {
      report(path, 'keyword.unsupported', 'a boolean or non-object schema is not allowed');
      return {};
    }
    const node: Json = {};
    for (const [key, value] of Object.entries(input)) {
      if (WIRE_STRIPPED_KEYWORDS.includes(key)) continue;
      if (key === 'oneOf' && Array.isArray(value)) {
        // Rule 1: no oneOf at any depth.
        if (input['anyOf'] === undefined) node['anyOf'] = value;
        else report(path, 'oneOf', 'has both oneOf and anyOf');
        continue;
      }
      // Zod emits `{ not: {} }` for an enum with no values; on the wire that is an empty enum.
      if (key === 'not' && isRecord(value) && Object.keys(value).length === 0) {
        node['enum'] = [];
        continue;
      }
      if (!WIRE_ALLOWED_KEYWORDS.includes(key)) {
        report(path, 'keyword.unsupported', `the keyword "${key}" is not allowed on the wire`);
      }
      node[key] = value;
    }

    if (isProperty && isUnion(node)) {
      unionProperties += 1;
      if (admitsNull(node)) nullableProperties += 1;
    }

    const values = node['enum'];
    if (Array.isArray(values)) {
      enumValues += values.length;
      if (values.length > budgets.largeEnumThreshold) {
        const chars = values.reduce<number>(
          (sum, value) => sum + (typeof value === 'string' ? value.length : 0),
          0,
        );
        if (chars > budgets.maxLargeEnumChars) {
          report(
            path,
            'budget.largeEnumChars',
            `an enum of ${String(values.length)} values has ${String(chars)} characters; the limit is ${String(budgets.maxLargeEnumChars)}`,
          );
        }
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
        cleaned[key] = walk(child, `${path}/properties/${key}`, true);
      }
      node['properties'] = cleaned;
    }
    if (node['items'] !== undefined) node['items'] = walk(node['items'], `${path}/items`, true);
    const branches = node['anyOf'];
    if (Array.isArray(branches)) {
      node['anyOf'] = branches.map((branch, index) =>
        walk(branch, `${path}/anyOf/${String(index)}`, false),
      );
    }
    return node;
  };
  const wire = walk(emitted, '', false);

  if (unionProperties > budgets.maxUnionProperties) {
    report(
      '',
      'budget.unionProperties',
      `${String(unionProperties)} union-typed properties; the limit is ${String(budgets.maxUnionProperties)}`,
    );
  }
  if (nullableProperties > budgets.maxNullableProperties) {
    report(
      '',
      'budget.nullableProperties',
      `${String(nullableProperties)} nullable properties; the limit is ${String(budgets.maxNullableProperties)}`,
    );
  }
  if (enumValues > budgets.maxEnumValues) {
    report(
      '',
      'budget.enumValues',
      `${String(enumValues)} enum values; the limit is ${String(budgets.maxEnumValues)}`,
    );
  }

  if (issues.length > 0) return { ok: false, issues };
  return {
    ok: true,
    schema: wire,
    stats: { unionProperties, nullableProperties, enumValues },
  };
}
