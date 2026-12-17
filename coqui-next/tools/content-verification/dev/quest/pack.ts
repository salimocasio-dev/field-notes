import { readFile, stat } from 'node:fs/promises';
import { join } from 'node:path';
import ts from 'typescript';
import { z } from 'zod';
import {
  createDeclarativeQuestSchema, createWorldIdSchemas, toStrictWireJsonSchema, WorldManifestSchema,
} from '@coqui/contracts';
import { fail, GateFailure, type FieldPath, type Finding } from './report.ts';

export const glossarySchema = z.record(z.string(), z.strictObject({
  word: z.string().trim().min(1), meaning: z.string().trim().min(1),
}));
const qaSchema = z.strictObject({
  roomId: z.string().min(1),
  approachOffsetsX: z.record(z.string(), z.number()),
  glossary: glossarySchema,
  maxLemmaRank: z.int().positive().optional(),
  seed: z.int().min(0).max(2 ** 31 - 1),
  startTimeMs: z.int().nonnegative(),
  initialProgress: z.record(z.string(), z.json()),
});
const idPattern = /^[a-z0-9]+(?:-[a-z0-9]+)*$/u;

function lookup(node: ts.Node | undefined, part: string | number) {
  if (node && ts.isArrayLiteralExpression(node) && typeof part === 'number') return node.elements[part];
  if (!node || !ts.isObjectLiteralExpression(node)) return undefined;
  const property = node.properties.find((item): item is ts.PropertyAssignment =>
    ts.isPropertyAssignment(item) && ts.isStringLiteral(item.name) && item.name.text === part);
  return property?.initializer;
}

export function locateJson(file: string, text: string, value: unknown) {
  const source = ts.parseJsonText(file, text);
  const root = source.statements[0]?.expression;
  return {
    file, value,
    finding(path: FieldPath, rule: string, message: string): Finding {
      let current: ts.Node | undefined = root;
      for (const part of path) {
        const next = lookup(current, part);
        if (next === undefined) break;
        current = next;
      }
      const { line, character } = source.getLineAndCharacterOfPosition(current?.getStart(source) ?? 0);
      return { file, line: line + 1, column: character + 1, path, rule, message };
    },
  };
}

function decode<T>(schema: z.ZodType<T>, doc: ReturnType<typeof locateJson>, rule: string): T {
  const result = schema.safeParse(doc.value);
  if (result.success) return result.data;
  throw new GateFailure(result.error.issues.flatMap((issue) => {
    const path = issue.path.map((part) => typeof part === 'number' ? part : String(part));
    return issue.code === 'unrecognized_keys'
      ? issue.keys.map((key) => doc.finding([...path, key], rule, 'Unknown field.'))
      : [doc.finding(path, rule, issue.message)];
  }));
}

async function read(file: string, optional = false) {
  try {
    return await readFile(file, 'utf8');
  } catch (error) {
    if (optional && error instanceof Error && 'code' in error && error.code === 'ENOENT') return undefined;
    return fail(file, 'quest.read', error instanceof Error ? error.message : String(error));
  }
}

export async function readPack(packageRoot: string, args: readonly string[]) {
  const id = args[0];
  if (args.length !== 1 || id === undefined || id.length > 80 || !idPattern.test(id)) {
    return fail('dev/verify-quest.mjs', 'quest.id', 'Provide one local quest ID in lowercase kebab case.');
  }
  const directory = join(packageRoot, 'quests', id);
  try {
    if (!(await stat(directory)).isDirectory()) return fail(directory, 'quest.pack', 'Expected a local quest pack directory.');
  } catch (error) {
    if (!(error instanceof Error && 'code' in error && error.code === 'ENOENT')) throw error;
    return fail(directory, 'quest.unknown', `Unknown quest "${id}". Add a local pack under quests/${id}/.`);
  }
  async function json(name: string) {
    const file = join(directory, name);
    const text = await read(file);
    if (text === undefined) return fail(file, 'quest.read', 'Missing required file.');
    try {
      const value: unknown = JSON.parse(text);
      return locateJson(file, text, value);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      const position = /position (\d+)/u.exec(message)?.[1];
      const line = position === undefined ? 1 : text.slice(0, Number(position)).split('\n').length;
      throw new GateFailure([{ file, rule: 'quest.json', path: [], line, message }]);
    }
  }
  const questDoc = await json('quest.json');
  const [worldDoc, qaDoc] = await Promise.all([json('world.json'), json('qa.json')]);
  const inkFile = join(directory, 'dialogue.ink');
  const ink = await read(inkFile, true);
  const qa = decode(qaSchema, qaDoc, 'quest.qa');
  return { id, questDoc, worldDoc, qaDoc, qa, audioFile: join(directory, 'audio.json'), inkFile, ink };
}

export type Pack = Awaited<ReturnType<typeof readPack>>;
export function validatePack(pack: Pack) {
  const manifest = decode(WorldManifestSchema, pack.worldDoc, 'quest.world');
  const schema = createDeclarativeQuestSchema(createWorldIdSchemas(manifest));
  const quest = decode(schema, pack.questDoc, 'quest.schema');
  if (pack.id !== quest.questId) fail(pack.questDoc.file, 'quest.identity', 'questId must match its pack directory.', ['questId']);
  const wire = toStrictWireJsonSchema(schema);
  if (!wire.ok) {
    throw new GateFailure(wire.issues.map(({ rule, path, message }) =>
      pack.worldDoc.finding([], `quest.wire.${rule}`, `${path}: ${message}`)));
  }
  return { ...pack, manifest, quest, wire };
}
export type ValidatedPack = ReturnType<typeof validatePack>;
