// Minimal typings for the Node built-ins the tests use. These stand in for
// `@types/node` until lane next-workspace adds it (request
// `coqui/requests/1621-next-caption-proxy-needs-next-workspace-types-node.md`);
// delete this file then.

declare module 'node:test' {
  export function test(name: string, fn: () => void | Promise<void>): Promise<void>;
}

declare module 'node:assert/strict' {
  interface Assert {
    equal<T>(actual: unknown, expected: T, message?: string | Error): asserts actual is T;
    deepEqual<T>(actual: unknown, expected: T, message?: string | Error): asserts actual is T;
    notEqual(actual: unknown, expected: unknown, message?: string | Error): void;
    ok(value: unknown, message?: string | Error): asserts value;
    match(value: string, regExp: RegExp, message?: string | Error): void;
    throws(
      block: () => unknown,
      error?: RegExp | (new (...args: never[]) => Error) | ((err: unknown) => boolean) | object,
      message?: string | Error,
    ): void;
  }
  const assert: Assert;
  export default assert;
}
