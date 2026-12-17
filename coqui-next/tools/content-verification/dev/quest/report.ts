import { spawnSync } from 'node:child_process';
import process from 'node:process';

export type Stage = 'input' | '0' | '1' | '2' | '3' | '4' | '5';
export type FieldPath = readonly (string | number)[];
export interface Finding {
  readonly rule: string;
  readonly message: string;
  readonly file: string;
  readonly path: FieldPath;
  readonly line?: number | undefined;
  readonly column?: number | undefined;
  readonly trace?: unknown;
  readonly replay?: unknown;
}
export interface Verification {
  readonly questId: string | null;
  ok: boolean;
  readonly stages: Partial<Record<Stage, { ok: boolean; metrics: Record<string, unknown> }>>;
  readonly diagnostics: (Finding & { stage: Stage })[];
  readonly artifacts: Record<string, string | string[]>;
}

export class GateFailure extends Error {
  constructor(readonly findings: readonly Finding[]) {
    super(findings.map(({ message }) => message).join('\n'));
  }
}

export function fail(file: string, rule: string, message: string, path: FieldPath = []): never {
  throw new GateFailure([{ file, path, rule, message }]);
}

export function command(executable: string, args: readonly string[], cwd: string, timeout: number,
  options: { input?: string; env?: NodeJS.ProcessEnv } = {}) {
  const child = spawnSync(executable, args, {
    cwd, timeout, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024, ...options,
  });
  return {
    exitCode: child.status,
    stdout: Array.isArray(child.output) ? child.output[1] ?? '' : '',
    stderr: [child.stderr, child.error?.message, child.signal].filter(Boolean).join('\n'),
  };
}

export function node(args: readonly string[], cwd: string, timeout = 60_000, env = process.env) {
  return command(process.execPath, args, cwd, timeout, { env });
}
