import { WORLD_ID_KINDS, createWorldIdSchemas, type WorldIdKind, type WorldManifestInput } from '@coqui/contracts';
import type { InkList, Story } from 'inkjs';
import type { InkWorldHost } from './types';

export const WORLD_HEADER = '_world_externals.ink';

export const WORLD_EXTERNALS = {
  holdingProp: { kind: 'props', parameter: 'prop', query: true },
  doorUnlocked: { kind: 'doors', parameter: 'door', query: true },
  giveProp: { kind: 'props', parameter: 'prop', query: false },
  takeProp: { kind: 'props', parameter: 'prop', query: false },
  unlockDoor: { kind: 'doors', parameter: 'door', query: false },
  lockDoor: { kind: 'doors', parameter: 'door', query: false },
  teachVocab: { kind: 'vocab', parameter: 'vocab', query: false },
} as const;

export type ExternalName = keyof typeof WORLD_EXTERNALS;
export const externalNames = Object.keys(WORLD_EXTERNALS) as ExternalName[];

export function isWorldExternal(name: string): name is ExternalName {
  return Object.hasOwn(WORLD_EXTERNALS, name);
}

export function isReservedWorldName(name: string): boolean {
  return isWorldExternal(name) || name.startsWith('world_') || name.startsWith('id_');
}

function idToken(kind: WorldIdKind, id: string): string {
  let hex = '';
  // Encode code units so even distinct non-normalized and unpaired Unicode values stay distinct.
  for (let index = 0; index < id.length; index += 1) {
    hex += id.charCodeAt(index).toString(16).padStart(4, '0');
  }
  return `id_${kind}_${hex}`;
}

export function createInkWorld(manifest: WorldManifestInput) {
  const schemas = createWorldIdSchemas(manifest);
  const ids = {
    rooms: schemas.RoomIdSchema,
    npcs: schemas.NpcIdSchema,
    props: schemas.PropIdSchema,
    doors: schemas.DoorIdSchema,
    audioClips: schemas.AudioClipIdSchema,
    vocab: schemas.VocabIdSchema,
  };

  const tokens = new Map<string, { kind: WorldIdKind; id: string }>();
  const lines: string[] = [];
  for (const kind of WORLD_ID_KINDS) {
    if (manifest[kind].length === 0) continue;
    const listName = `world_${kind}`;
    const items = [...manifest[kind]].sort().map((id) => {
      const token = idToken(kind, id);
      const mapped = { kind, id };
      tokens.set(token, mapped);
      tokens.set(`${listName}.${token}`, mapped);
      return token;
    });
    lines.push(`LIST ${listName} = ${items.join(', ')}`);
  }
  for (const name of externalNames) {
    lines.push(`EXTERNAL ${name}(${WORLD_EXTERNALS[name].parameter})`);
  }
  for (const name of externalNames) {
    const { parameter, query } = WORLD_EXTERNALS[name];
    lines.push(`=== function ${name}(${parameter}) ===`, query ? '~ return false' : '~ return');
  }
  return { ids, tokens, header: `${lines.join('\n')}\n` };
}

export type InkWorld = ReturnType<typeof createInkWorld>;

export function generateInkWorldExternals(manifest: WorldManifestInput): string {
  return createInkWorld(manifest).header;
}

export function checkExternalId(
  world: InkWorld,
  name: ExternalName,
  argument: { readonly id: string } | { readonly token: string },
): string {
  const { kind } = WORLD_EXTERNALS[name];
  let id: string;
  if ('token' in argument) {
    const entry = world.tokens.get(argument.token);
    if (entry?.kind !== kind) {
      throw new Error(`Expected one ${kind} LIST token, got ${JSON.stringify(argument.token)}.`);
    }
    id = entry.id;
  } else {
    id = argument.id;
  }
  const checked = world.ids[kind].safeParse(id);
  if (!checked.success) throw new Error(`Unknown ${kind} ID ${JSON.stringify(id)}.`);
  return checked.data;
}

export function bindInkWorld(
  story: Story,
  InkListClass: typeof InkList,
  world: InkWorld,
  host: InkWorldHost,
): void {
  for (const name of externalNames) {
    const { query, kind } = WORLD_EXTERNALS[name];
    story.BindExternalFunctionGeneral(name, (args: unknown[]) => {
      try {
        if (args.length !== 1) throw new Error(`Expected 1 argument, got ${String(args.length)}.`);
        const value = args[0];
        const item = value instanceof InkListClass ? value.singleItem : null;
        if (typeof value !== 'string' && item === null) {
          throw new Error(`Expected a literal ${kind} ID or one ${kind} LIST token.`);
        }
        const id = checkExternalId(world, name, item === null
          ? { id: String(value) }
          : { token: item.fullName });
        const result = host[name](id);
        if (query && typeof result !== 'boolean') throw new Error('Expected a boolean host result.');
        return query ? result : null;
      } catch (error) {
        throw new Error(`${name}.args[0]: ${error instanceof Error ? error.message : String(error)}`, { cause: error });
      }
    }, query);
  }
}
