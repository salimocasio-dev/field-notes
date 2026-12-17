import type { InkCheckInput, InkCheckResult } from './ink/types';

export { createInkStory } from './ink/runtime';
export { generateInkWorldExternals } from './ink/world';
export type {
  InkCheckInput, InkCheckResult, InkChoiceStep, InkCoverage, InkDiagnostic, InkExplorationLimits,
  InkLocation, InkWorldHost, ValidatedInkJson,
} from './ink/types';

export async function compileAndCheckInk(input: InkCheckInput): Promise<InkCheckResult> {
  const { runInkGate } = await import('./ink/compile');
  return runInkGate(input);
}
