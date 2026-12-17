import { QUEST_LINES_MAX_PER_STEP, describeIssues } from '@coqui/contracts';
import * as inkCompiler from 'inkjs/full';
import type { InkParser as InkParserClass } from 'inkjs/compiler/Parser/InkParser';
import { ErrorType } from 'inkjs/engine/Error';
import { ZodError } from 'zod';
import { DEFAULT_LIMITS, exploreInk } from './explore';
import { createInkSourceMap, lintInkSource } from './source';
import type { InkCheckInput, InkCheckResult, InkCoverage, InkDiagnostic, ValidatedInkJson } from './types';
import { createInkWorld, WORLD_HEADER } from './world';

// In 2.4.0 the full ESM bundle exports InkParser, but its export map points at runtime-only types.
const { InkParser } = inkCompiler as typeof inkCompiler & { readonly InkParser: typeof InkParserClass };

export function runInkGate(input: InkCheckInput): InkCheckResult {
  const parserFilename = input.filename === WORLD_HEADER ? `./${input.filename}` : input.filename;
  const sourceMap = createInkSourceMap(input.filename, parserFilename);
  const diagnostics: InkDiagnostic[] = [];
  let coverage: InkCoverage = {
    dialogueLines: 0, statesExplored: 0, endings: 0, visitedKnots: [], unvisitedKnots: [], truncated: false,
  };
  const fail = (): InkCheckResult => ({ ok: false, diagnostics, coverage });

  try {
    const limits = { ...DEFAULT_LIMITS, ...input.limits };
    for (const [limit, value] of Object.entries(limits)) {
      if (!Number.isSafeInteger(value) || value < 1) {
        diagnostics.push({
          ...sourceMap.start, code: 'ink-limit-option', symbol: `limits.${limit}`,
          message: 'Expected a positive safe integer.',
        });
      }
    }
    if (diagnostics.length > 0) return fail();

    const world = createInkWorld(input.manifest);
    const compilerDiagnostic = (raw: string, type: ErrorType): void => {
      const detail = sourceMap.message(raw);
      const include = detail.message.startsWith('Failed to load:');
      diagnostics.push({
        ...(detail.location ?? sourceMap.start),
        code: include ? 'ink-include' : type === ErrorType.Error ? 'ink-compile' : 'ink-compile-warning',
        symbol: include ? 'INCLUDE' : /'([^'\n]+)'/.exec(detail.message)?.[1] ?? 'ink',
        message: detail.message,
      });
    };
    let headerLoaded = false;
    // This is the sole authorized INCLUDE. The parser has no filesystem interface.
    const parser = new InkParser(`INCLUDE ${WORLD_HEADER}\n${input.source}`, parserFilename, compilerDiagnostic, null, {
      ResolveInkFilename: (name) => name,
      LoadInkFileContents: (name) => {
        if (name !== WORLD_HEADER || headerLoaded) throw new Error('Authored INCLUDE statements are unsupported.');
        headerLoaded = true;
        return world.header;
      },
    });

    const parsed = parser.ParseStory();
    if (diagnostics.length > 0) return fail();
    const facts = lintInkSource(parsed, world, sourceMap, diagnostics);
    coverage = { ...coverage, dialogueLines: facts.dialogueLines };
    if (diagnostics.length > 0) return fail();

    // These are the export steps used by inkjs Compiler, with our AST pass inserted before export.
    parsed.countAllVisits = true;
    const story = parsed.ExportRuntime(compilerDiagnostic);
    if (!story && diagnostics.length === 0) {
      diagnostics.push({ ...sourceMap.start, code: 'ink-compile', symbol: 'ink', message: 'Ink did not produce a story.' });
    }
    if (!story || diagnostics.length > 0) return fail();
    const json = story.ToJson();
    if (typeof json !== 'string') throw new Error('Ink did not serialize the compiled story.');
    const choiceLocations = new Map(facts.choices.map((choice) => [
      choice.runtimeChoice.path.toString(),
      sourceMap.location(choice.debugMetadata) ?? sourceMap.start,
    ]));
    const result = exploreInk({
      story, world, knots: facts.knots, queries: facts.queries, choiceLocations, sourceMap, limits, diagnostics,
    });
    coverage = {
      dialogueLines: facts.dialogueLines,
      statesExplored: result.statesExplored,
      endings: result.endings,
      visitedKnots: result.visitedKnots,
      unvisitedKnots: result.unvisitedKnots.map((knot) => knot.name),
      truncated: result.truncated,
    };
    if (diagnostics.length === 0) {
      for (const { name, ...at } of result.unvisitedKnots) {
        diagnostics.push({
          ...at, code: 'ink-unvisited-knot', symbol: name, message: `Ink knot "${name}" was never visited.`,
        });
      }
      if (!result.branching) {
        diagnostics.push({
          ...sourceMap.start, code: 'ink-nonbranching', symbol: 'story',
          message: 'Ink dialogue must offer at least two choices at a reachable decision.',
        });
      }
    }
    if (facts.dialogueLines <= QUEST_LINES_MAX_PER_STEP) {
      diagnostics.push({
        ...sourceMap.start, code: 'ink-short-dialogue', symbol: 'story',
        message: `Found ${String(facts.dialogueLines)} authored dialogue lines. Keep exchanges of up to ${String(QUEST_LINES_MAX_PER_STEP)} lines in Quest JSON.`,
      });
    }
    return diagnostics.length > 0 ? fail() : { ok: true, json: json as ValidatedInkJson, coverage };
  } catch (error) {
    const messages = error instanceof ZodError
      ? describeIssues(error)
      : [error instanceof Error ? error.message : String(error)];
    for (const message of messages) {
      diagnostics.push({
        ...sourceMap.start, code: 'ink-compile', symbol: error instanceof ZodError ? 'manifest' : 'ink', message,
      });
    }
    return fail();
  }
}
