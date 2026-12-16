import assert from "node:assert/strict";
import console from "node:console";
import process from "node:process";
import { createHash } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";
import { pathToFileURL, URL } from "node:url";

import { baseline, seed, timeZone } from "./baseline.mjs";
import { fixtureNames, parseFixture } from "./replay.ts";

export const goldens = new URL("../fixtures/v1/", import.meta.url);
const manifestName = "digests.json";
const fileNames = fixtureNames.map((name) => `${name}.json`);

function digest(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

function readFixture(dir, name) {
  const bytes = readFileSync(new URL(`${name}.json`, dir));
  const fixture = parseFixture(JSON.parse(bytes.toString("utf8")));
  assert.equal(fixture.name, name, "Fixture filename");
  assert.equal(fixture.baseline, baseline, `${name} baseline`);
  assert.equal(fixture.timeZone, timeZone, `${name} time zone`);
  assert.equal(fixture.seed, seed, `${name} seed`);
  return { fixture, bytes };
}

export function loadCapture(dir) {
  return fixtureNames.map((name) => readFixture(dir, name));
}

export function digestManifest(captures) {
  return {
    version: 1,
    algorithm: "sha256",
    files: Object.fromEntries(captures.map(({ fixture, bytes }) => [`${fixture.name}.json`, digest(bytes)])),
  };
}

export function loadGoldens(dir = goldens) {
  const jsonFiles = readdirSync(dir).filter((file) => file.endsWith(".json"));
  // The source inventory has its own byte comparison against Git ls-tree.
  const actualNames = jsonFiles.filter((file) => file !== "inventory.json").sort();
  assert.deepEqual(actualNames, [manifestName, ...fileNames].sort(), "Fixture directory contents");
  const captures = loadCapture(dir);
  const committed = JSON.parse(readFileSync(new URL(manifestName, dir), "utf8"));
  assert.deepEqual(committed, digestManifest(captures), "Fixture digest manifest differs");
  return captures.map(({ fixture }) => fixture);
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const fixtures = loadGoldens();
  const scenarios = fixtures.flatMap((fixture) => fixture.scenarios);
  const steps = scenarios.reduce((sum, scenario) => sum + scenario.steps.length, 0);
  console.log(`Verified ${fixtures.length} fixtures, ${scenarios.length} scenarios, ${steps} steps and SHA-256 digests.`);
}
