import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { maxStarterBytes } from "../src/archive.ts";
import { checkHouse } from "../src/house-pack.ts";
import { motionId, motionKeys } from "../src/house-motion.ts";
import { digest, encode, json, list, manifestRoot, object, releaseNoticeRoot, read, repo, string, write } from "../src/io.ts";
import { isReleaseChunk } from "../src/release.ts";
import { houseRuntimeComponents, runtimeNotices } from "../src/software.ts";

void test("only the document worker and precompiled Ink may use dotted chunks in a house release", () => {
  for (const houseMode of [false, true]) {
    assert.equal(isReleaseChunk("assets/index-a123Bc.js", houseMode), true);
    assert.equal(isReleaseChunk("assets/family-house-ink.generated-DHVp8pAF.js", houseMode), houseMode);
    assert.equal(isReleaseChunk("assets/document-import.worker-BxaERK8K.js", houseMode), houseMode);
    for (const path of [
      "assets/unrelated.generated-DHVp8pAF.js",
      "assets/family-house-ink.generated-extra.DHVp8pAF.js",
      "assets/../assets/family-house-ink.generated-DHVp8pAF.js",
      "../assets/document-import.worker-BxaERK8K.js",
      "assets/family-house-ink.generated-DHVp8pAF.js.map",
      "assets/document-import.worker-BxaERK8K.mjs",
      "assets/family-house-ink.generated-.js",
      "assets/document-import.worker-.js",
    ]) assert.equal(isReleaseChunk(path, houseMode), false, path);
  }
});

void test("workshop registration is disjoint, complete and independently pinned", () => {
  const manifest = object(json(read(repo, manifestRoot + "house-test.json")), "registration");
  const profile = object(manifest["profile"], "profile");
  const actors = list(profile["actors"], "actors").map((row) => object(row, "actor"));
  const motions = list(profile["motions"], "motions").map((row) => object(row, "motion"));
  const files = list(manifest["files"], "files").map((row) => object(row, "file"));
  assert.equal(actors.length, 13);
  assert.deepEqual(profile["bindings"], { embedded: 106, shared: 107 });
  assert.equal(actors.filter((row) => row["role"] === "kid").length, 5);
  assert.deepEqual(motions.map((m) => m["id"]), motionKeys.map(motionId));
  const byPath = new Map(files.map((row) => [row["path"], row]));
  assert.equal(byPath.size, 36);
  assert.equal(files.length, byPath.size);
  assert.equal(byPath.get("house-profile.json")?.["sha256"], digest(encode(profile)));
  assert.equal(byPath.get("notices/house-test.md")?.["sha256"], digest(read(repo, releaseNoticeRoot + "house-test.md")));
  for (const row of [...actors, ...motions]) {
    const id = string(row["id"], "ID");
    const path = actors.includes(row) ? "models/" + id + ".glb" : "motion/" + id + ".json";
    assert.equal(row["path"], path);
    assert.equal(row["sha256"], byPath.get(path)?.["sha256"]);
    assert.match(string(row["sourceSha256"], "source hash"), /^[a-f0-9]{64}$/);
  }
  const cues = Object.values(object(profile["cues"], "steps"));
  assert.equal(cues.length, 30);
  assert.deepEqual(new Set(cues.flatMap((cue) => list(cue, "cue"))), new Set(motions.map((m) => m["id"])));
  assert.equal(list(profile["rooms"], "rooms").length, 6);
  const journeys = list(manifest["journeys"], "journeys").map((v) => object(v, "journey"));
  assert.deepEqual(journeys.map((j) => [j["gender"], j["rooms"], j["steps"]]), [["boy", 6, 85], ["girl", 6, 85]]);
  assert.ok(Number(manifest["compressedBytes"]) <= maxStarterBytes);
  assert.equal(Number(manifest["compressedBytes"]) - Number(manifest["baselineBytes"]), manifest["deltaBytes"]);
});

void test("house runtime credits stay out of the frozen release notice set", () => {
  const original = runtimeNotices();
  const house = runtimeNotices(true);
  const extra = houseRuntimeComponents();
  assert.equal(house.length, original.length + extra.length);
  assert.equal(extra.find((item) => item.name === "quickselect")?.license, "ISC");
  for (const { id } of extra) {
    assert.equal(original.some((item) => item.component === id), false);
    assert.equal(house.filter((item) => item.component === id && item.bytes.length > 0).length, 1);
  }
});

void test("an assembled tree cannot authorize replacement actor bytes with its own receipt", async (t) => {
  const root = mkdtempSync(join(tmpdir(), "house-replacement-"));
  t.after(() => { rmSync(root, { recursive: true, force: true }); });
  const path = "models/house_body_child.glb";
  const bytes = Buffer.from("replacement");
  write(root, path, bytes);
  write(root, "release-receipt.json", encode({ schemaVersion: 1, files: [{ path, sha256: digest(bytes) }] }));
  await assert.rejects(checkHouse(root), /House asset mismatch: models\/house_body_child\.glb/);
});
