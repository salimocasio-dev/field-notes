import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { BackupRecords } from './backup.ts';
import { workspace } from './host.ts';

interface BackupFile extends BackupRecords {
  readonly format: string;
  readonly version: number;
  readonly made: string;
  readonly build: string;
}
interface RestoreInput {
  readonly initialDestination?: BackupRecords;
  readonly failOnceOnBookWrite?: string;
}
type Step = { readonly operation: string; readonly input: unknown; readonly expected: unknown };

const fixture = JSON.parse(readFileSync(
  join(workspace, 'tools/parity/fixtures/v1/progress_backup.json'), 'utf8',
)) as { scenarios: readonly { id: string; steps: readonly Step[] }[] };
const scenario = fixture.scenarios.find(({ id }) => id === 'multilingual_backup_rollback_retry');
assert(scenario, 'Missing Flutter progress_backup parity scenario');
const made = scenario.steps.find(({ operation }) => operation === 'makeFile');
const failed = scenario.steps.find(({ operation, input }) =>
  operation === 'restore' && (input as RestoreInput).initialDestination !== undefined);
assert(made && failed, 'Missing Flutter export or failed restore');
export const flutterFile = (made.expected as { file: BackupFile }).file;
export const failureFixture = failed.input as Required<RestoreInput>;
