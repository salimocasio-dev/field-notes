import { readFileSync } from 'node:fs';
import { isObject, parseJson } from '../json.ts';
import type { JsonObject } from '../json.ts';

export class PlanError extends Error {}

export function planObject(value: unknown, label: string): JsonObject {
  if (!isObject(value)) throw new PlanError(`${label} is not an object`);
  return value;
}

export function planList(value: unknown, label: string): unknown[] {
  if (!Array.isArray(value)) throw new PlanError(`${label} is not a list`);
  return value;
}

export function planJson(path: string): unknown {
  try {
    return parseJson(readFileSync(path, 'utf8'));
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (error instanceof SyntaxError) throw new PlanError(`not valid JSON: ${path} (${message})`);
    if (error instanceof Error && 'code' in error && error.code === 'ENOENT') {
      throw new PlanError(`missing pack file: ${path}`);
    }
    throw new PlanError(`cannot read ${path} (${message})`);
  }
}

export function displayDouble(value: number): string {
  return Number.isInteger(value) && Math.abs(value) < 1e21 ? `${value.toFixed(0)}.0` : String(value);
}
