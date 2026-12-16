// coqui_progress/lib/src/js.dart: the JavaScript behaviours the stored data relies on.
import { dartTrim } from './text';

/** `if (x)`: false for null, undefined, false, 0, NaN and "". */
export function jsTruthy(value: unknown): boolean {
  if (value === null || value === undefined) return false;
  if (typeof value === 'boolean') return value;
  if (typeof value === 'number') return value !== 0 && !Number.isNaN(value);
  if (typeof value === 'string') return value !== '';
  return true;
}

// Dart's double.tryParse grammar (no hex, octal or binary forms).
const DART_DOUBLE = /^[+-]?(?:NaN|Infinity|(?:\.\d+|\d+(?:\.\d*)?)(?:[eE][+-]?\d+)?)$/;

// js.dart: jsToNumber and jsNumberAt
/** `Number(x)`: a missing value (undefined) is NaN, a stored null is 0. */
export function jsToNumber(value: unknown): number {
  if (typeof value === 'number') return value;
  if (value === null) return 0;
  if (typeof value === 'boolean') return value ? 1 : 0;
  if (typeof value === 'string') {
    const text = dartTrim(value);
    if (text === '') return 0;
    return DART_DOUBLE.test(text) ? Number(text) : Number.NaN;
  }
  return Number.NaN;
}
