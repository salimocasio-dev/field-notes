export function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

export function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((entry: unknown): entry is string => typeof entry === 'string') : [];
}

export function ownValue<T>(record: Readonly<Record<string, T>>, key: string): T | undefined {
  return Object.hasOwn(record, key) ? record[key] : undefined;
}

export function compareCodeUnits(left: string, right: string): number {
  return left < right ? -1 : left > right ? 1 : 0;
}

// Snapshot fields contain value objects, arrays and sets. Their identity can
// change when refreshing progress without changing the snapshot's contents.
export function equalValues(left: unknown, right: unknown): boolean {
  if (left === right) return true;
  if (left instanceof Set && right instanceof Set) {
    if (left.size !== right.size) return false;
    return [...left as ReadonlySet<unknown>].every((value) => right.has(value));
  }
  if (Array.isArray(left) || Array.isArray(right)) {
    return Array.isArray(left) && Array.isArray(right) && left.length === right.length &&
      left.every((value: unknown, index) => equalValues(value, right[index]));
  }
  if (!isRecord(left) || !isRecord(right)) return false;
  const entries = Object.entries(left);
  return entries.length === Object.keys(right).length && entries.every(
    ([key, value]) => Object.hasOwn(right, key) && equalValues(value, right[key]),
  );
}

// Saved flags are JSON values. Copy their containers across the save boundary.
export function copyFlag(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(copyFlag);
  if (isRecord(value)) return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, copyFlag(item)]));
  return value;
}
