import type { Choice } from 'inkjs/compiler/Parser/ParsedHierarchy/Choice';
import type { ConstantDeclaration } from 'inkjs/compiler/Parser/ParsedHierarchy/Declaration/ConstantDeclaration';
import type { ExternalDeclaration } from 'inkjs/compiler/Parser/ParsedHierarchy/Declaration/ExternalDeclaration';
import type { Divert } from 'inkjs/compiler/Parser/ParsedHierarchy/Divert/Divert';
import type { FlowBase } from 'inkjs/compiler/Parser/ParsedHierarchy/Flow/FlowBase';
import type { FunctionCall } from 'inkjs/compiler/Parser/ParsedHierarchy/FunctionCall';
import type { List } from 'inkjs/compiler/Parser/ParsedHierarchy/List/List';
import type { ParsedObject } from 'inkjs/compiler/Parser/ParsedHierarchy/Object';
import type { Story as ParsedStory } from 'inkjs/compiler/Parser/ParsedHierarchy/Story';
import type { Tag } from 'inkjs/compiler/Parser/ParsedHierarchy/Tag';
import type { Text } from 'inkjs/compiler/Parser/ParsedHierarchy/Text';
import type { VariableAssignment } from 'inkjs/compiler/Parser/ParsedHierarchy/Variable/VariableAssignment';
import type { VariableReference } from 'inkjs/compiler/Parser/ParsedHierarchy/Variable/VariableReference';
import type { DebugMetadata } from 'inkjs/engine/DebugMetadata';
import { checkInkTag } from './tags';
import type { InkDiagnostic, InkLocation } from './types';
import { checkExternalId, isReservedWorldName, isWorldExternal, WORLD_EXTERNALS, WORLD_HEADER, type InkWorld } from './world';

export interface AuthoredKnot extends InkLocation {
  readonly name: string;
}

export interface QueryReference {
  readonly kind: 'props' | 'doors';
  readonly id: string;
}

// The full ESM bundle owns the AST constructors. Use its stable typeName and read
// the fields we need structurally, without mixing in constructors from inkjs's CJS files.
type NodeWith<T, K extends keyof T> = ParsedObject & Pick<T, K>;
type SourceChoice = NodeWith<Choice, 'choiceOnlyContent' | 'runtimeChoice'>;
type SourceCall = NodeWith<FunctionCall, 'name' | 'args'>;

interface SourceFacts {
  readonly dialogueLines: number;
  readonly knots: readonly AuthoredKnot[];
  readonly choices: readonly SourceChoice[];
  readonly queries: readonly QueryReference[];
}

export interface InkSourceMap {
  readonly start: InkLocation;
  readonly location: (metadata: DebugMetadata | null) => InkLocation | undefined;
  readonly message: (raw: string) => { location: InkLocation | undefined; message: string };
}

export function createInkSourceMap(file: string, parserFilename: string): InkSourceMap {
  function location(metadata: DebugMetadata | null): InkLocation | undefined {
    if (metadata?.fileName !== parserFilename) return undefined;
    // The first (synthetic) line loads the generated in-memory header.
    return { file, line: Math.max(1, metadata.startLineNumber - 1) };
  }
  return {
    start: { file, line: 1 },
    location,
    message(raw) {
      const text = raw.replace(/^(?:RUNTIME )?(?:ERROR|WARNING|TODO): /, '');
      const prefix = `'${parserFilename}' `;
      if (text.startsWith(prefix)) {
        const found = /^line (\d+): ([\s\S]*)$/.exec(text.slice(prefix.length));
        if (found?.[1] && found[2] !== undefined) {
          return {
            location: { file, line: Math.max(1, Number(found[1]) - 1) },
            message: found[2],
          };
        }
      }
      const header = /^'_world_externals\.ink' line (\d+): ([\s\S]*)$/.exec(text);
      if (header?.[1] && header[2] !== undefined) {
        return { location: { file: WORLD_HEADER, line: Number(header[1]) }, message: header[2] };
      }
      return { location: undefined, message: text };
    },
  };
}

function externalArgument(node: ParsedObject | undefined): Parameters<typeof checkExternalId>[2] {
  if (node?.typeName === 'String') {
    if (node.content.every((child) => child.typeName === 'Text')) {
      return { id: node.content.map((child) => (child as NodeWith<Text, 'text'>).text).join('') };
    }
  } else if (node?.typeName === 'ref') {
    const { name } = node as NodeWith<VariableReference, 'name'>;
    if (name.startsWith('id_') || name.startsWith('world_')) return { token: name };
  } else if (node?.typeName === 'List') {
    const items = (node as NodeWith<List, 'itemIdentifierList'>).itemIdentifierList;
    if (items.length === 1 && items[0]?.name) return { token: items[0].name };
  }
  throw new Error('Expected a literal ID or one generated LIST token.');
}

function declaredNames(node: ParsedObject): string[] {
  switch (node.typeName) {
    case 'Knot':
    case 'Function':
    case 'Stitch': {
      const flow = node as NodeWith<FlowBase, 'name' | 'args'>;
      return [flow.name ?? '', ...(flow.args ?? []).map((arg) => arg.identifier?.name ?? '')];
    }
    case 'VAR':
    case 'temp':
    case 'LIST':
    case 'variable assignment':
      return [(node as NodeWith<VariableAssignment, 'variableName'>).variableName];
    case 'CONST':
      return [(node as NodeWith<ConstantDeclaration, 'constantName'>).constantName ?? ''];
    case 'Choice':
    case 'Gather':
    case 'ListElement':
      // The compiler marks all three named declaration shapes this way.
      return [(node as ParsedObject & { readonly name: string | null }).name ?? ''];
    default:
      return [];
  }
}

export function lintInkSource(
  story: ParsedStory,
  world: InkWorld,
  sourceMap: InkSourceMap,
  diagnostics: InkDiagnostic[],
): SourceFacts {
  const dialogue = new Set<number>();
  const knots: AuthoredKnot[] = [];
  const choices: SourceChoice[] = [];
  const queries = new Map<string, QueryReference>();

  function visit(node: ParsedObject, countDialogue: boolean): void {
    const at = sourceMap.location(node.debugMetadata);
    if (at) {
      for (const name of declaredNames(node)) {
        if (isReservedWorldName(name)) {
          diagnostics.push({ ...at, code: 'ink-shadow', symbol: name, message: 'This name is reserved for the generated world header.' });
        }
      }
      if (node.typeName === 'EXTERNAL') {
        diagnostics.push({
          ...at,
          code: 'ink-external-declaration',
          symbol: (node as NodeWith<ExternalDeclaration, 'name'>).name ?? 'EXTERNAL',
          message: 'EXTERNAL signatures come from the generated world header.',
        });
      }
      if (node.typeName === 'Knot') {
        const name = (node as NodeWith<FlowBase, 'name'>).name;
        if (name !== null) knots.push({ ...at, name });
      }
      if (node.typeName === 'Choice') choices.push(node as SourceChoice);
      if (node.typeName === 'FunctionCall') checkExternalCall(node as SourceCall, at);
      if (node.typeName === 'Divert' && node.parent?.typeName !== 'FunctionCall') {
        const target = (node as NodeWith<Divert, 'target'>).target?.dotSeparatedComponents;
        if (target && isWorldExternal(target)) {
          diagnostics.push({
            ...at, code: 'ink-external-divert', symbol: target,
            message: 'Call the world external as a function in Ink logic.',
          });
        }
      }
      if (countDialogue && (
        (node.typeName === 'Text' && (node as NodeWith<Text, 'text'>).text.trim() !== '')
        || ('outputWhenComplete' in node && node.outputWhenComplete === true)
      )) dialogue.add(at.line);
    }
    const countChildren = countDialogue && node.typeName !== 'String';
    if (node.typeName === 'Choice') {
      const choice = node as SourceChoice;
      for (const child of node.content) visit(child, countChildren && child !== choice.choiceOnlyContent);
    } else {
      visitSequence(node.content, countChildren);
    }
  }

  function checkExternalCall(call: SourceCall, at: InkLocation): void {
    if (!isWorldExternal(call.name)) return;
    const { name } = call;
    if (call.args.length !== 1) {
      diagnostics.push({
        ...at, code: 'ink-external-argument', symbol: `${name}.args`,
        message: `Expected 1 argument, got ${String(call.args.length)}.`,
      });
      return;
    }
    try {
      const id = checkExternalId(world, name, externalArgument(call.args[0]));
      const signature = WORLD_EXTERNALS[name];
      if (signature.query) queries.set(JSON.stringify([signature.kind, id]), { kind: signature.kind, id });
    } catch (error) {
      diagnostics.push({
        ...at, code: 'ink-external-argument', symbol: `${name}.args[0]`,
        message: error instanceof Error ? error.message : String(error),
      });
    }
  }

  function visitSequence(nodes: readonly ParsedObject[], countDialogue: boolean): void {
    let openTag: { at: InkLocation; text: string; dynamic: boolean } | undefined;
    function consume(node: ParsedObject): void {
      const children = node.content;
      if (node.typeName === 'ContentList' && children.length > 0 && children.every((child) => child.typeName === 'Tag')) {
        // The parser represents a second '#' on the same line as an end/start pair.
        children.forEach(consume);
      } else if (node.typeName === 'Tag') {
        if ((node as NodeWith<Tag, 'isStart'>).isStart) {
          const at = sourceMap.location(node.debugMetadata) ?? sourceMap.start;
          openTag = { at, text: '', dynamic: false };
        } else if (openTag) {
          if (!openTag.dynamic) {
            for (const problem of checkInkTag(world, openTag.text)) {
              diagnostics.push({ ...openTag.at, code: 'ink-tag', ...problem });
            }
          }
          openTag = undefined;
        }
      } else if (openTag && node.typeName === 'Text') {
        openTag.text += (node as NodeWith<Text, 'text'>).text;
      } else {
        if (openTag && !openTag.dynamic) {
          diagnostics.push({
            ...openTag.at, code: 'ink-tag', symbol: `tag.${openTag.text.split(':')[0]?.trim() || '(dynamic)'}`,
            message: 'Tag keys and IDs must be static.',
          });
          openTag.dynamic = true;
        }
        visit(node, countDialogue && !openTag);
      }
    }
    nodes.forEach(consume);
    if (openTag) {
      diagnostics.push({ ...openTag.at, code: 'ink-tag', symbol: 'tag', message: 'Tag has no closing boundary.' });
    }
  }

  visit(story, true);
  return { dialogueLines: dialogue.size, knots, choices, queries: [...queries.values()] };
}
