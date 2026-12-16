import { lstatSync, mkdirSync, realpathSync, statSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve, sep } from 'node:path';
import { SpeechInputError } from './models.ts';

function realDestination(path: string): string {
  // Resolve existing symlinks before creating any missing directories.
  if (lstatSync(path, { throwIfNoEntry: false }) !== undefined) return realpathSync(path);
  return join(realDestination(dirname(path)), basename(path));
}

function protectedPath(path: string): boolean {
  const parts = path.toLowerCase().split(sep);
  return parts.some((part, i) => part === 'historia' && parts[i + 1] === 'cuentos');
}

export function reportDestination(input: string): string {
  const path = resolve(input);
  const destination = realDestination(path);
  if (protectedPath(path) || protectedPath(destination)) {
    throw new SpeechInputError('Scorecard output cannot be written under historia/cuentos/.');
  }
  if ((statSync(destination, { throwIfNoEntry: false })?.nlink ?? 0) > 1) {
    throw new SpeechInputError('Scorecard output must not be a multiply linked file.');
  }
  return destination;
}

export function writeReport(path: string, output: string): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, output);
}
