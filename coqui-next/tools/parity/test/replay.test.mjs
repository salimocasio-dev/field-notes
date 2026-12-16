import assert from "node:assert/strict";
import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, sep } from "node:path";
import { pathToFileURL, URL } from "node:url";
import { test } from "node:test";

import { goldens, loadGoldens } from "../src/fixtures.mjs";
import { verifyInventory } from "../src/inventory.mjs";
import { parseFixture, replay } from "../src/replay.ts";

function copiedFixtures(t) {
  const dir = mkdtempSync(join(tmpdir(), "coqui-parity-test-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  cpSync(goldens, dir, { recursive: true });
  return pathToFileURL(dir + sep);
}

function mutateFixture(dir, name, mutate) {
  const file = new URL(`${name}.json`, dir);
  const data = JSON.parse(readFileSync(file, "utf8"));
  mutate(data);
  writeFileSync(file, JSON.stringify(data));
}

test("all committed fixtures have the declared schema and byte digests", () => {
  const fixtures = loadGoldens();
  assert.equal(fixtures.length, 9);
  assert(Object.isFrozen(fixtures[0].scenarios[0].steps[0].input));
});

test("inventory matches the pin and resolves all pubspec declarations", () => {
  const inventory = verifyInventory();
  assert.equal(inventory.counts.productionDart, 595);
  assert.equal(inventory.declarations.filter(({ kind }) => kind === "font").length, 20);
});

test("a missing fixture is rejected", (t) => {
  const dir = copiedFixtures(t);
  rmSync(new URL("rng.json", dir));
  assert.throws(() => loadGoldens(dir), /Fixture directory contents/);
});

test("a missing digest manifest is rejected", (t) => {
  const dir = copiedFixtures(t);
  rmSync(new URL("digests.json", dir));
  assert.throws(() => loadGoldens(dir), /Fixture directory contents/);
});

test("malformed JSON is rejected", (t) => {
  const dir = copiedFixtures(t);
  writeFileSync(new URL("rng.json", dir), "{");
  assert.throws(() => loadGoldens(dir), SyntaxError);
});

test("malformed operations or a missing expected value are rejected", (t) => {
  const dir = copiedFixtures(t);
  mutateFixture(dir, "rng", (fixture) => { fixture.scenarios[0].steps[0].operation = "bogus"; });
  assert.throws(() => loadGoldens(dir), /steps\[0\]\.operation/);
  mutateFixture(dir, "rng", (fixture) => { delete fixture.scenarios[0].steps[0].expected; });
  assert.throws(() => loadGoldens(dir), /steps\[0\]/);
});

test("invalid operation inputs are rejected before replay", (t) => {
  const dir = copiedFixtures(t);
  mutateFixture(dir, "study_calendar", (fixture) => {
    fixture.scenarios[0].steps[0].input.atMs = "tomorrow";
  });
  assert.throws(() => loadGoldens(dir), /steps\[0\]\.input\.atMs/);
});

test("duplicate scenario IDs are rejected", (t) => {
  const dir = copiedFixtures(t);
  mutateFixture(dir, "rng", (fixture) => { fixture.scenarios.push(fixture.scenarios[0]); });
  assert.throws(() => loadGoldens(dir), /duplicate IDs/);
});

test("a valid-shaped mutation fails digest verification", (t) => {
  const dir = copiedFixtures(t);
  mutateFixture(dir, "rng", (fixture) => { fixture.scenarios[0].steps[0].expected[0] = 0.125; });
  assert.throws(() => loadGoldens(dir), /Fixture digest manifest differs/);
});

test("replay passes inputs and scenario setup to a stateful adapter in order", async () => {
  const baselineFixture = loadGoldens().find(({ name }) => name === "study_calendar");
  const fixture = parseFixture({
    ...baselineFixture,
    scenarios: [{
      id: "adapter_contract",
      setup: { initial: 0 },
      steps: [
        { operation: "nextMorning", input: { atMs: 1 }, expected: { atMs: 1, calls: 1 } },
        { operation: "nextMorning", input: { atMs: 2 }, expected: { atMs: 2, calls: 2 } },
      ],
    }],
  });
  assert.equal(await replay(fixture, async (setup, id) => {
    assert.equal(id, "adapter_contract");
    let calls = setup.initial;
    return {
      run(operation, input) {
        assert.equal(operation, "nextMorning");
        return { calls: ++calls, atMs: input.atMs };
      },
    };
  }), 2);
});

test("replay rejects differing output and identifies the operation", async () => {
  const fixture = loadGoldens().find(({ name }) => name === "rng");
  await assert.rejects(
    replay(fixture, () => ({ run: () => [] })),
    /rng\/seed_0 step 1 \(next\): expected .* received \[\]/,
  );
});

test("exact-key moves preserve the record across reload and completed rechecks stay complete", () => {
  const { scenarios } = loadGoldens().find(({ name }) => name === "word_keys");
  const byId = (id) => scenarios.find((scenario) => scenario.id === id);
  const { setup, steps } = byId("move");
  const moved = { cama: { ...setup.initialWords.item_bed, w: "cama" } };
  assert.deepEqual(steps[0].expected, { changed: true, words: moved });
  assert.deepEqual(steps[1].expected.words, moved);
  assert.deepEqual(steps[2].expected, { changed: false, words: moved });
  for (const id of ["missing_exact_key", "same_key"]) {
    const scenario = byId(id);
    assert.deepEqual(scenario.steps[0].expected, { changed: false, words: scenario.setup.initialWords });
  }
  const completed = byId("recheck_already_passed").steps[0].expected.words.cama;
  assert.equal(completed.met, true);
  assert.equal(completed.primera, 25);
  assert.equal(Object.hasOwn(completed, "recheck"), false);
});
