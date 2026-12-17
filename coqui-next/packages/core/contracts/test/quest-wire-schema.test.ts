import { describe, expect, test } from 'vitest';
import { z } from 'zod';
import {
  WIRE_ALLOWED_KEYWORDS,
  createSpatialRoomSchema,
  createWorldIdSchemas,
  WIRE_STRIPPED_KEYWORDS,
  toStrictWireJsonSchema,
  type WireSchemaResult,
} from '../src/index';
import { questSchema, roomSchema } from './quest-support';

type Json = Record<string, unknown>;

function isRecord(value: unknown): value is Json {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

// Every schema node: properties values, items, anyOf entries (never property names).
function nodes(node: unknown): Json[] {
  if (!isRecord(node)) return [];
  const found: Json[] = [node];
  const properties = node['properties'];
  if (isRecord(properties))
    for (const child of Object.values(properties)) found.push(...nodes(child));
  if (node['items'] !== undefined) found.push(...nodes(node['items']));
  const branches = node['anyOf'];
  if (Array.isArray(branches)) for (const child of branches) found.push(...nodes(child));
  return found;
}

function rulesOf(result: WireSchemaResult): string[] {
  return result.ok ? [] : result.issues.map((issue) => issue.rule);
}

describe.each([
  ['quest', questSchema],
  ['spatial room', roomSchema],
])('the %s wire schema', (_name, schema) => {
  const result = toStrictWireJsonSchema(schema);

  test('is ok with an object root', () => {
    expect(result.ok).toBe(true);
    if (!result.ok) throw new Error(JSON.stringify(result.issues));
    expect(result.schema['type']).toBe('object');
    expect(result.schema['anyOf']).toBeUndefined();
  });

  test('has no oneOf, $ref, $defs or $schema anywhere', () => {
    if (!result.ok) throw new Error('not ok');
    const text = JSON.stringify(result.schema);
    for (const word of ['"oneOf"', '"$ref"', '"$defs"', '"$schema"', '"allOf"', '"not"']) {
      expect(text).not.toContain(word);
    }
  });

  test('every object is closed and fully required', () => {
    if (!result.ok) throw new Error('not ok');
    for (const node of nodes(result.schema)) {
      if (node['type'] !== 'object') continue;
      expect(node['additionalProperties']).toBe(false);
      const keys = isRecord(node['properties']) ? Object.keys(node['properties']) : [];
      expect([...(node['required'] as string[])].sort()).toEqual([...keys].sort());
    }
  });

  test('keeps only allowed keywords and none of the stripped ones', () => {
    if (!result.ok) throw new Error('not ok');
    for (const node of nodes(result.schema)) {
      for (const key of Object.keys(node)) {
        expect(WIRE_ALLOWED_KEYWORDS).toContain(key);
        expect(WIRE_STRIPPED_KEYWORDS).not.toContain(key);
      }
    }
  });

  test('stays inside the budgets', () => {
    if (!result.ok) throw new Error('not ok');
    expect(result.stats.unionProperties).toBeLessThanOrEqual(16);
    expect(result.stats.nullableProperties).toBeLessThanOrEqual(24);
    expect(result.stats.enumValues).toBeLessThanOrEqual(1000);
  });
});

describe('the quest wire schema, in detail', () => {
  const result = toStrictWireJsonSchema(questSchema);
  if (!result.ok) throw new Error(JSON.stringify(result.issues));
  const stepProperties = (() => {
    const steps = (result.schema['properties'] as Json)['steps'] as Json;
    return ((steps['items'] as Json)['properties'] ?? {}) as Json;
  })();

  test('trigger, preconditions and effects became anyOf unions', () => {
    const trigger = stepProperties['trigger'] as Json;
    expect(Array.isArray(trigger['anyOf'])).toBe(true);
    expect((trigger['anyOf'] as unknown[]).length).toBe(5);
    const preconditions = (stepProperties['preconditions'] as Json)['items'] as Json;
    expect((preconditions['anyOf'] as unknown[]).length).toBe(4);
    const effects = (stepProperties['effects'] as Json)['items'] as Json;
    expect((effects['anyOf'] as unknown[]).length).toBe(6);
  });

  test('a nullable id is a union that admits null', () => {
    const line = ((stepProperties['lines'] as Json)['items'] as Json)['properties'] as Json;
    expect(JSON.stringify(line['speakerId'])).toContain('"null"');
    expect(JSON.stringify(line['audioClipId'])).toContain('"null"');
  });

  test('the bounds are not on the wire but are enforced locally', () => {
    expect(JSON.stringify(result.schema)).not.toContain('maxLength');
    expect(questSchema.safeParse({}).success).toBe(false);
  });

  test('the id enums are on the wire', () => {
    const start = (result.schema['properties'] as Json)['startRoomId'];
    expect(start).toEqual({
      type: 'string',
      enum: ['kitchen', 'porch', 'bedroom'],
    });
  });
});

describe('the wire helper refuses what the providers refuse', () => {
  test('a root discriminated union', () => {
    const schema = z.discriminatedUnion('kind', [
      z.strictObject({ kind: z.literal('a') }),
      z.strictObject({ kind: z.literal('b') }),
    ]);
    expect(rulesOf(toStrictWireJsonSchema(schema))).toContain('root.union');
  });

  test('an optional field', () => {
    const result = toStrictWireJsonSchema(
      z.strictObject({ a: z.string(), b: z.string().optional() }),
    );
    expect(rulesOf(result)).toEqual(['required']);
    if (!result.ok) expect(result.issues[0]?.path).toBe('/properties/b');
  });

  test('a non-strict object', () => {
    const result = toStrictWireJsonSchema(z.object({ a: z.string() }));
    expect(rulesOf(result)).toContain('additionalProperties');
  });

  test('a recursive lazy schema', () => {
    interface Node {
      next: Node | null;
    }
    const node: z.ZodType<Node> = z.lazy(() => z.strictObject({ next: node.nullable() }));
    expect(rulesOf(toStrictWireJsonSchema(node))).toEqual(['unrepresentable']);
  });

  test('an unrepresentable type', () => {
    expect(rulesOf(toStrictWireJsonSchema(z.strictObject({ at: z.date() })))).toEqual([
      'unrepresentable',
    ]);
  });

  test('a keyword outside the allow-list', () => {
    const result = toStrictWireJsonSchema(
      z.strictObject({
        a: z.string().default('x'),
        b: z.intersection(z.strictObject({ x: z.string() }), z.strictObject({ y: z.string() })),
      }),
    );
    expect(rulesOf(result)).toContain('keyword.unsupported');
  });

  test('a 1,001-value enum', () => {
    const values = Array.from({ length: 1001 }, (_, i) => `v${String(i)}`);
    const result = toStrictWireJsonSchema(
      z.strictObject({ a: z.enum(values as [string, ...string[]]) }),
    );
    expect(rulesOf(result)).toContain('budget.enumValues');
  });

  test('1,000 enum values pass in one enum, and 1,001 in total across two fail', () => {
    const values = Array.from({ length: 500 }, (_, i) => `v${String(i)}`) as [string, ...string[]];
    const ok = toStrictWireJsonSchema(z.strictObject({ a: z.enum(values), b: z.enum(values) }));
    expect(ok.ok).toBe(true);
    const more = [...values, 'extra'] as [string, ...string[]];
    const over = toStrictWireJsonSchema(z.strictObject({ a: z.enum(values), b: z.enum(more) }));
    expect(rulesOf(over)).toContain('budget.enumValues');
  });

  test('a 300-value enum with more than 15,000 characters', () => {
    const values = Array.from({ length: 300 }, (_, i) => `${'x'.repeat(50)}${String(i)}`);
    const result = toStrictWireJsonSchema(
      z.strictObject({ a: z.enum(values as [string, ...string[]]) }),
    );
    expect(rulesOf(result)).toEqual(['budget.largeEnumChars']);
  });

  test('a 300-value enum under 15,000 characters passes', () => {
    const values = Array.from({ length: 300 }, (_, i) => `v${String(i)}`);
    const result = toStrictWireJsonSchema(
      z.strictObject({ a: z.enum(values as [string, ...string[]]) }),
    );
    expect(result.ok).toBe(true);
  });

  test('17 union-typed fields', () => {
    const shape: Record<string, z.ZodType> = {};
    for (let i = 0; i < 17; i += 1) shape[`f${String(i)}`] = z.string().nullable();
    const result = toStrictWireJsonSchema(z.strictObject(shape));
    expect(rulesOf(result)).toEqual(['budget.unionProperties']);
  });

  test('16 nullable fields pass and count in the stats', () => {
    const shape: Record<string, z.ZodType> = {};
    for (let i = 0; i < 16; i += 1) shape[`f${String(i)}`] = z.string().nullable();
    const result = toStrictWireJsonSchema(z.strictObject(shape));
    expect(result.ok).toBe(true);
    if (result.ok)
      expect(result.stats).toMatchObject({
        unionProperties: 16,
        nullableProperties: 16,
        enumValues: 0,
      });
  });

  test('the nullable budget is checked on its own', () => {
    const shape: Record<string, z.ZodType> = {};
    for (let i = 0; i < 3; i += 1) shape[`f${String(i)}`] = z.string().nullable();
    const result = toStrictWireJsonSchema(z.strictObject(shape), {
      budgets: { maxNullableProperties: 2, maxUnionProperties: 100 },
    });
    expect(rulesOf(result)).toEqual(['budget.nullableProperties']);
  });

  test('a literal list is typed, counted as a union, and over budget at 17 fields', () => {
    const shape: Record<string, z.ZodType> = {};
    for (let i = 0; i < 17; i += 1) shape[`f${String(i)}`] = z.literal(['a', 'b', null]);
    const result = toStrictWireJsonSchema(z.strictObject(shape));
    expect(rulesOf(result)).toEqual(['budget.unionProperties']);
    const one = toStrictWireJsonSchema(z.strictObject({ f: z.literal(['a', 'b', null]) }));
    expect(one.ok).toBe(true);
    if (one.ok) {
      expect(one.schema['properties']).toEqual({
        f: { type: ['string', 'null'], enum: ['a', 'b', null] },
      });
      expect(one.stats.nullableProperties).toBe(1);
    }
  });

  test('a node with no type is refused', () => {
    const result = toStrictWireJsonSchema(z.strictObject({ a: z.unknown() }));
    expect(rulesOf(result)).toContain('type.missing');
  });

  test('a union keeps one branch when the others are empty enums', () => {
    const empty = z.enum([] as unknown as [string, ...string[]]);
    const result = toStrictWireJsonSchema(z.strictObject({ a: z.union([empty, z.null()]) }));
    expect(result.ok).toBe(true);
    if (result.ok) {
      expect(result.schema['properties']).toEqual({ a: { anyOf: [{ type: 'null' }] } });
    }
  });

  test('the reviewer probe is over the total character budget', () => {
    const make = (prefix: string, count: number): string[] =>
      Array.from({ length: count }, (_, i) => `${prefix}${String(i)}`.padEnd(128, 'x'));
    const manifest = {
      rooms: make('room', 240),
      npcs: make('npc', 230),
      props: make('prop', 230),
      doors: make('door', 50),
      audioClips: [],
      vocab: [],
    };
    const result = toStrictWireJsonSchema(createSpatialRoomSchema(createWorldIdSchemas(manifest)));
    expect(rulesOf(result)).toContain('budget.totalChars');
  });

  test('5,001 properties are over budget', () => {
    const shape: Record<string, z.ZodType> = {};
    for (let i = 0; i < 5001; i += 1) shape[`p${String(i)}`] = z.string();
    expect(rulesOf(toStrictWireJsonSchema(z.strictObject(shape)))).toEqual(['budget.properties']);
  });

  test('12 nested objects are over the nesting budget, 10 are not', () => {
    const nest = (levels: number): z.ZodType => {
      let schema: z.ZodType = z.strictObject({ leaf: z.string() });
      for (let i = 1; i < levels; i += 1) schema = z.strictObject({ child: schema });
      return schema;
    };
    expect(rulesOf(toStrictWireJsonSchema(nest(12)))).toEqual(['budget.nestingDepth']);
    const ten = toStrictWireJsonSchema(nest(10));
    expect(ten.ok).toBe(true);
    if (ten.ok) expect(ten.stats.maxNestingDepth).toBe(10);
  });

  test('the fixture schemas are inside every budget', () => {
    for (const schema of [questSchema, roomSchema]) {
      const result = toStrictWireJsonSchema(schema);
      expect(result.ok).toBe(true);
      if (result.ok) {
        expect(result.stats.totalChars).toBeLessThanOrEqual(120000);
        expect(result.stats.properties).toBeLessThanOrEqual(5000);
        expect(result.stats.maxNestingDepth).toBeLessThanOrEqual(10);
      }
    }
  });

  test('an empty union under a nullable keeps only the null branch', () => {
    const doors: string[] = [];
    const empty = z.union(doors.map((id) => z.literal(id)) as unknown as [z.ZodType, z.ZodType]);
    const result = toStrictWireJsonSchema(z.strictObject({ door: empty.nullable() }));
    expect(result.ok).toBe(true);
    if (result.ok) {
      expect(result.schema['properties']).toEqual({ door: { anyOf: [{ type: 'null' }] } });
      expect(JSON.stringify(result.schema)).not.toContain('"anyOf":[]');
    }
  });

  test('an empty union that cannot be pruned is refused', () => {
    const doors: string[] = [];
    const empty = z.union(doors.map((id) => z.literal(id)) as unknown as [z.ZodType, z.ZodType]);
    const result = toStrictWireJsonSchema(z.strictObject({ door: empty }));
    expect(result.ok).toBe(false);
    if (!result.ok) {
      expect(result.issues.map((issue) => [issue.path, issue.rule])).toEqual([
        ['/properties/door', 'enum.empty'],
      ]);
    }
  });
});
