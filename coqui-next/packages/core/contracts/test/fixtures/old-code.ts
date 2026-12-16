// old-code.json holds coqui_contracts/test/fixtures/old_code.dart (made from the old JS),
// re-encoded by Dart with jsonEncode.
import { readFileSync } from 'node:fs';

interface OldCode {
  readonly normCases: readonly (readonly [string | null, string])[];
  readonly mulberry32Seed1: readonly number[];
  readonly sampleStoreJson: string;
  readonly fractionalStoreJson: string;
  readonly wordRecordTexts: Readonly<Record<string, string>>;
  readonly cursoJson: string;
  readonly nvJson: string;
  readonly llamadasJson: string;
  readonly cualFrenteJson: string;
  readonly bookLaLluviaJson: string;
}

export const oldCode = JSON.parse(
  readFileSync(new URL('./old-code.json', import.meta.url), 'utf8'),
) as OldCode;

export type Json = Record<string, unknown>;

export function decode(text: string): Json {
  return JSON.parse(text) as Json;
}
