// Quest Factory: the world manifest and the id enums built from it.
// The shapes live here; the real id lists arrive later as data (a generated manifest), so no
// real room, character, clip or word id appears in this package.
import { z } from 'zod';
import { WorldIdFormatSchema } from './ids';

export const WORLD_ID_KINDS = ['rooms', 'npcs', 'props', 'doors', 'audioClips', 'vocab'] as const;
export type WorldIdKind = (typeof WORLD_ID_KINDS)[number];

// Entity ids must be unique across these three lists, because a quest names its target with
// one `targetEntityId`.
const ENTITY_KINDS = ['npcs', 'props', 'doors'] as const;

export const WorldManifestSchema = z
  .strictObject({
    rooms: z.array(WorldIdFormatSchema),
    npcs: z.array(WorldIdFormatSchema),
    props: z.array(WorldIdFormatSchema),
    doors: z.array(WorldIdFormatSchema),
    audioClips: z.array(WorldIdFormatSchema),
    vocab: z.array(WorldIdFormatSchema),
  })
  .superRefine((manifest, ctx) => {
    if (manifest.rooms.length === 0) {
      ctx.addIssue({
        code: 'custom',
        path: ['rooms'],
        message: 'needs at least one room id',
      });
    }
    for (const kind of WORLD_ID_KINDS) {
      const seen = new Set<string>();
      manifest[kind].forEach((id, index) => {
        if (seen.has(id)) {
          ctx.addIssue({
            code: 'custom',
            path: [kind, index],
            message: `duplicate id "${id}" in ${kind}`,
          });
        }
        seen.add(id);
      });
    }
    const owner = new Map<string, string>();
    for (const kind of ENTITY_KINDS) {
      manifest[kind].forEach((id, index) => {
        const first = owner.get(id);
        if (first !== undefined && first !== kind) {
          ctx.addIssue({
            code: 'custom',
            path: [kind, index],
            message: `id "${id}" is already used in ${first}; entity ids are unique across npcs, props and doors`,
          });
        }
        if (first === undefined) owner.set(id, kind);
      });
    }
  });

export type WorldManifest = z.infer<typeof WorldManifestSchema>;

// What createWorldIdSchemas accepts: an `as const` manifest keeps its literal ids.
export interface WorldManifestInput {
  readonly rooms: readonly string[];
  readonly npcs: readonly string[];
  readonly props: readonly string[];
  readonly doors: readonly string[];
  readonly audioClips: readonly string[];
  readonly vocab: readonly string[];
}

type IdEnum<T extends readonly string[]> = z.ZodEnum<{ [K in T[number]]: K }>;

export interface WorldIdSchemas<M extends WorldManifestInput = WorldManifestInput> {
  readonly RoomIdSchema: IdEnum<M['rooms']>;
  readonly NpcIdSchema: IdEnum<M['npcs']>;
  readonly PropIdSchema: IdEnum<M['props']>;
  readonly DoorIdSchema: IdEnum<M['doors']>;
  readonly AudioClipIdSchema: IdEnum<M['audioClips']>;
  readonly VocabIdSchema: IdEnum<M['vocab']>;
  readonly EntityIdSchema: IdEnum<readonly [...M['npcs'], ...M['props'], ...M['doors']]>;
}

function idEnum<T extends readonly string[]>(values: T): IdEnum<T> {
  // z.enum needs a non-empty tuple type; an empty list is a valid enum that rejects everything.
  return z.enum(values as unknown as readonly [string, ...string[]]) as unknown as IdEnum<T>;
}

// Throws a ZodError when the manifest is bad. An empty list (for example no doors) gives an
// enum that rejects every value.
export function createWorldIdSchemas<const M extends WorldManifestInput>(
  manifest: M,
): WorldIdSchemas<M> {
  WorldManifestSchema.parse(manifest);
  return {
    RoomIdSchema: idEnum<M['rooms']>(manifest.rooms),
    NpcIdSchema: idEnum<M['npcs']>(manifest.npcs),
    PropIdSchema: idEnum<M['props']>(manifest.props),
    DoorIdSchema: idEnum<M['doors']>(manifest.doors),
    AudioClipIdSchema: idEnum<M['audioClips']>(manifest.audioClips),
    VocabIdSchema: idEnum<M['vocab']>(manifest.vocab),
    EntityIdSchema: idEnum<readonly [...M['npcs'], ...M['props'], ...M['doors']]>([
      ...manifest.npcs,
      ...manifest.props,
      ...manifest.doors,
    ] as unknown as readonly [...M['npcs'], ...M['props'], ...M['doors']]),
  };
}

// Doc 43 section 5.1 rule 7: quest-scoped enums go on the wire, the full manifest stays local.
// Returns a manifest with only the subset's ids; throws an Error naming `kind[index]` and the id
// for the first subset id that the full manifest does not have in the same list.
export function scopeWorldManifest(
  full: WorldManifestInput,
  subset: WorldManifestInput,
): WorldManifest {
  const scoped: WorldManifest = {
    rooms: [],
    npcs: [],
    props: [],
    doors: [],
    audioClips: [],
    vocab: [],
  };
  for (const kind of WORLD_ID_KINDS) {
    const known = new Set(full[kind]);
    subset[kind].forEach((id, index) => {
      if (!known.has(id)) {
        throw new Error(`${kind}[${String(index)}] "${id}" is not in the full manifest`);
      }
      scoped[kind].push(id);
    });
  }
  return scoped;
}
