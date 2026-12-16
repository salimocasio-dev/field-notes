// Dart optional-capability interfaces are checked here by the presence of their members.

/** Thrown where the Dart contract throws `UnsupportedError`. */
export class UnsupportedCapabilityError extends Error {
  override readonly name = 'UnsupportedCapabilityError';
}

/** Whether every named member of `target` is a function. */
export function hasMethods(target: object, ...names: readonly string[]): boolean {
  return names.every((name) => typeof Reflect.get(target, name) === 'function');
}

/** Whether every named member (method or property) exists on `target`. */
export function hasMembers(target: object, ...names: readonly string[]): boolean {
  return names.every((name) => name in target);
}
