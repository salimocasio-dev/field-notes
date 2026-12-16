import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { cpSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import process from "node:process";
import { test } from "node:test";
import { fileURLToPath, URL } from "node:url";
import { lanes, root } from "./fixtures.mjs";

test("CLI resolves its own workspace, reports file and line, and fails closed", (t) => {
  const dir = mkdtempSync(path.join(tmpdir(), "coqui-guardrails-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const ownPackage = fileURLToPath(new URL("../", import.meta.url));
  const workspace = path.join(dir, "coqui-next");
  const tool = path.join(workspace, "tools/guardrails");
  const cli = path.join(tool, "cli.mjs");
  cpSync(ownPackage, tool, { recursive: true, filter: (entry) => entry !== path.join(ownPackage, "test") });
  mkdirSync(path.join(dir, "tools"));
  const registry = path.join(dir, "tools/lanes.json");
  writeFileSync(registry, JSON.stringify(lanes));
  symlinkSync(fileURLToPath(new URL("../../../node_modules/", import.meta.url)), path.join(workspace, "node_modules"), "dir");

  const run = (name) => spawnSync(process.execPath, [cli, name], { cwd: dir, encoding: "utf8" });
  const valid = run("lanes");
  assert.equal(valid.status, 0, valid.stderr);
  assert.match(valid.stdout, /check:lanes: passed/);

  const source = root.service + "/src/build/file.ts";
  mkdirSync(path.dirname(path.join(workspace, source)), { recursive: true });
  writeFileSync(path.join(workspace, source), "\nlet value: any;");
  const badSource = run("strict");
  assert.equal(badSource.status, 1, badSource.stderr);
  assert.match(badSource.stderr, /services\/caption-proxy\/src\/build\/file.ts:2 \[strict.any\]/);

  const env = root.service + "/.env.production";
  writeFileSync(path.join(workspace, env), "VITE_API_KEY=never-display-this-value\n");
  const badRelease = run("release");
  assert.equal(badRelease.status, 1, badRelease.stderr);
  assert.match(badRelease.stderr, /\.env.production:1 \[release.secret\]/);
  assert.doesNotMatch(badRelease.stderr, /never-display-this-value/);

  assert.equal(run("unknown").status, 2);
  writeFileSync(registry, "{");
  const badRegistry = run("lanes");
  assert.equal(badRegistry.status, 2, badRegistry.stderr);
  assert.match(badRegistry.stderr, /tools\/lanes.json:1 \[guardrails.input\]/);
});
