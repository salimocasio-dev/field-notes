import type { WorldManifestInput } from '@coqui/contracts';

declare const validatedInkJson: unique symbol;

/** The serialized story returned by the compile and check gate. */
export type ValidatedInkJson = string & { readonly [validatedInkJson]: true };

export interface InkExplorationLimits {
  readonly maxStates: number;
  readonly maxDepth: number;
  readonly maxStepsPerState: number;
}

export interface InkCheckInput {
  readonly source: string;
  readonly filename: string;
  readonly manifest: WorldManifestInput;
  readonly limits?: Partial<InkExplorationLimits>;
}

export interface InkLocation {
  readonly file: string;
  readonly line: number;
}

export interface InkChoiceStep {
  readonly index: number;
  readonly text: string;
}

export interface InkDiagnostic extends InkLocation {
  readonly code: string;
  readonly symbol: string;
  readonly message: string;
  readonly choices?: readonly InkChoiceStep[];
}

export interface InkCoverage {
  readonly dialogueLines: number;
  readonly statesExplored: number;
  readonly endings: number;
  readonly visitedKnots: readonly string[];
  readonly unvisitedKnots: readonly string[];
  readonly truncated: boolean;
}

export type InkCheckResult =
  | { readonly ok: true; readonly json: ValidatedInkJson; readonly coverage: InkCoverage }
  | { readonly ok: false; readonly diagnostics: readonly InkDiagnostic[]; readonly coverage: InkCoverage };

export interface InkWorldHost {
  readonly holdingProp: (prop: string) => boolean;
  readonly doorUnlocked: (door: string) => boolean;
  readonly giveProp: (prop: string) => void;
  readonly takeProp: (prop: string) => void;
  readonly unlockDoor: (door: string) => void;
  readonly lockDoor: (door: string) => void;
  readonly teachVocab: (vocab: string) => void;
}
