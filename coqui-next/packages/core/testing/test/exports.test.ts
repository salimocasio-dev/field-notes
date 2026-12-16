import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { expect, it } from "vitest";

function resolvePackage(conditions: readonly string[], specifier = "@coqui/testing") {
  return spawnSync(process.execPath, [
    ...conditions.map((condition) => `--conditions=${condition}`),
    "--input-type=module",
    "--eval",
    "console.log(import.meta.resolve(process.argv[1]));",
    specifier,
  ], {
    cwd: fileURLToPath(new URL("..", import.meta.url)),
    env: { ...process.env, NODE_OPTIONS: "" },
    encoding: "utf8",
  });
}

it.each(["development", "test"])("resolves the public entry under the %s condition", (condition) => {
  const result = resolvePackage([condition]);
  expect(result.status).toBe(0);
  expect(result.stdout.trim()).toBe(new URL("../src/index.ts", import.meta.url).href);
});

it("blocks default and production resolution and keeps the development subpaths private", () => {
  for (const result of [
    resolvePackage([]),
    resolvePackage(["production"]),
    resolvePackage(["development"], "@coqui/testing/src/index.ts"),
  ]) {
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("ERR_PACKAGE_PATH_NOT_EXPORTED");
  }
});
