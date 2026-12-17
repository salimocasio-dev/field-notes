import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  WorldManifestSchema,
  WorldIdFormatSchema,
  createDeclarativeQuestSchema,
  createSpatialRoomSchema,
  createWorldIdSchemas,
  describeIssues,
  scopeWorldManifest,
  toStrictWireJsonSchema,
} from '../src/index';
import { FIXTURE_MANIFEST, ids } from './quest-support';
import { z } from 'zod';

function issuePaths(manifest: unknown): unknown[] {
  const result = WorldManifestSchema.safeParse(manifest);
  if (result.success) return [];
  return result.error.issues.map((issue) => issue.path);
}

describe('WorldIdFormatSchema', () => {
  test.each(['kitchen', 'la taza', 'ñandú', 'a'.repeat(128)])('accepts %s', (id) => {
    expect(WorldIdFormatSchema.safeParse(id).success).toBe(true);
  });
  test.each(['', ' kitchen', 'kitchen ', 'a\u0000b', 'a\u007fb', 'a'.repeat(129)])(
    'rejects %j',
    (id) => {
      expect(WorldIdFormatSchema.safeParse(id).success).toBe(false);
    },
  );
});

describe('WorldManifestSchema', () => {
  test('the fixture parses', () => {
    expect(WorldManifestSchema.safeParse(FIXTURE_MANIFEST).success).toBe(true);
  });

  test('an unknown key fails', () => {
    const result = WorldManifestSchema.safeParse({
      ...FIXTURE_MANIFEST,
      extra: [],
    });
    expect(result.success).toBe(false);
  });

  test('a duplicate id fails at the second occurrence', () => {
    expect(issuePaths({ ...FIXTURE_MANIFEST, vocab: ['a', 'b', 'a'] })).toEqual([['vocab', 2]]);
  });

  test('an id used in two entity kinds fails at the later one', () => {
    expect(issuePaths({ ...FIXTURE_MANIFEST, props: ['cup', 'mama'] })).toEqual([['props', 1]]);
    expect(issuePaths({ ...FIXTURE_MANIFEST, doors: ['key', 'x'] })).toEqual([['doors', 0]]);
  });

  test('an id may repeat across non-entity kinds', () => {
    expect(WorldManifestSchema.safeParse({ ...FIXTURE_MANIFEST, vocab: ['kitchen'] }).success).toBe(
      true,
    );
  });

  test('empty rooms fails at rooms', () => {
    expect(issuePaths({ ...FIXTURE_MANIFEST, rooms: [] })).toEqual([['rooms']]);
  });
});

describe('createWorldIdSchemas', () => {
  test('throws on a bad manifest', () => {
    expect(() => createWorldIdSchemas({ ...FIXTURE_MANIFEST, rooms: [] })).toThrow();
  });

  test('each enum accepts its ids and rejects others', () => {
    expect(ids.RoomIdSchema.safeParse('porch').success).toBe(true);
    expect(ids.RoomIdSchema.safeParse('garage').success).toBe(false);
    expect(ids.NpcIdSchema.safeParse('papa').success).toBe(true);
    expect(ids.NpcIdSchema.safeParse('cup').success).toBe(false);
  });

  test('the entity enum is npcs, props and doors together', () => {
    for (const id of ['mama', 'papa', 'cup', 'key', 'kitchenToPorch', 'porchToKitchen']) {
      expect(ids.EntityIdSchema.safeParse(id).success).toBe(true);
    }
    expect(ids.EntityIdSchema.safeParse('kitchen').success).toBe(false);
  });

  test('literal types come through from an as-const manifest', () => {
    expectTypeOf<z.infer<typeof ids.RoomIdSchema>>().toEqualTypeOf<
      'kitchen' | 'porch' | 'bedroom'
    >();
    expectTypeOf<z.infer<typeof ids.NpcIdSchema>>().toEqualTypeOf<'mama' | 'papa'>();
    expectTypeOf<z.infer<typeof ids.EntityIdSchema>>().toEqualTypeOf<
      'mama' | 'papa' | 'cup' | 'key' | 'kitchenToPorch' | 'porchToKitchen'
    >();
  });

  test('an empty list gives an enum that rejects every value', () => {
    const noDoors = createWorldIdSchemas({ ...FIXTURE_MANIFEST, doors: [] });
    expect(noDoors.DoorIdSchema.safeParse('kitchenToPorch').success).toBe(false);
    expect(noDoors.DoorIdSchema.safeParse('').success).toBe(false);
  });

  test('an empty enum on the wire is refused where it cannot be pruned', () => {
    const noDoors = createWorldIdSchemas({ ...FIXTURE_MANIFEST, doors: [] });
    const result = toStrictWireJsonSchema(z.strictObject({ door: noDoors.DoorIdSchema }));
    expect(result.ok).toBe(false);
    if (!result.ok) {
      expect(result.issues.map((issue) => [issue.path, issue.rule])).toEqual([
        ['/properties/door', 'enum.empty'],
      ]);
    }
  });

  test('a quest with no doors prunes the door branches and has no empty enum', () => {
    const noDoors = createWorldIdSchemas({ ...FIXTURE_MANIFEST, doors: [] });
    const result = toStrictWireJsonSchema(createDeclarativeQuestSchema(noDoors));
    expect(result.ok).toBe(true);
    if (!result.ok) throw new Error(JSON.stringify(result.issues));
    const text = JSON.stringify(result.schema);
    expect(text).not.toContain('"enum":[]');
    expect(text).not.toContain('useDoor');
    expect(text).not.toContain('doorUnlocked');
    expect(text).not.toContain('unlockDoor');
    expect(text).not.toContain('lockDoor');
    expect(text).toContain('talkTo');
  });

  test('a spatial room with no doors is refused at the door id', () => {
    const noDoors = createWorldIdSchemas({ ...FIXTURE_MANIFEST, doors: [] });
    const result = toStrictWireJsonSchema(createSpatialRoomSchema(noDoors));
    expect(result.ok).toBe(false);
    if (!result.ok) {
      expect(result.issues.map((issue) => [issue.path, issue.rule])).toEqual([
        ['/properties/doors/items/properties/doorId', 'enum.empty'],
      ]);
    }
  });
});

describe('scopeWorldManifest', () => {
  test('keeps only the subset', () => {
    const scoped = scopeWorldManifest(FIXTURE_MANIFEST, {
      rooms: ['kitchen'],
      npcs: ['mama'],
      props: [],
      doors: ['kitchenToPorch'],
      audioClips: ['clipHello'],
      vocab: [],
    });
    expect(scoped).toEqual({
      rooms: ['kitchen'],
      npcs: ['mama'],
      props: [],
      doors: ['kitchenToPorch'],
      audioClips: ['clipHello'],
      vocab: [],
    });
  });

  test('a missing id throws and names kind[index] and the id', () => {
    expect(() =>
      scopeWorldManifest(FIXTURE_MANIFEST, {
        ...FIXTURE_MANIFEST,
        props: ['cup', 'sword'],
      }),
    ).toThrow('props[1] "sword"');
  });

  test('an id in the wrong list is a miss', () => {
    expect(() =>
      scopeWorldManifest(FIXTURE_MANIFEST, {
        ...FIXTURE_MANIFEST,
        npcs: ['cup'],
      }),
    ).toThrow('npcs[0] "cup"');
  });
});

describe('describeIssues', () => {
  test('joins the path with dots and marks the root', () => {
    const schema = z.strictObject({
      steps: z.array(z.strictObject({ targetRoomId: ids.RoomIdSchema })),
    });
    const result = schema.safeParse({ steps: [{ targetRoomId: 'garage' }] });
    expect(result.success).toBe(false);
    if (!result.success) {
      const lines = describeIssues(result.error);
      expect(lines).toHaveLength(1);
      expect(lines[0]).toMatch(/^steps\.0\.targetRoomId: /);
    }
    const root = z.string().safeParse(1);
    if (!root.success) expect(describeIssues(root.error)[0]).toMatch(/^\(root\): /);
  });
});
