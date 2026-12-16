import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { gunzipSync } from "node:zlib";
import { artifactBytes, checkBudget, compress, maxStarterBytes, stagedEntries, verifyPack } from "../src/archive.ts";
import { dictionary, validateRoomBudget, verbatimNotices } from "../src/content.ts";
import { digest, encodeManifest, manifestRoot, read, repo } from "../src/io.ts";
import { identify, spdx } from "../src/licenses.ts";
import { check, checkGenerated } from "../src/pipeline.ts";

void test("compressed starter threshold is inclusive and exactly decimal 140 MB", () => {
  assert.doesNotThrow(() => { checkBudget(140_000_000); });
  for (const size of [140_000_001, 0, -1, Infinity, NaN, 20.5]) {
    assert.throws(() => { checkBudget(size); }, /limit 140000000/);
  }
  assert.equal(maxStarterBytes, 140_000_000);
});

void test("room budget is inclusive and rejects an over-budget room", () => {
  validateRoomBudget("kitchen", 50_000);
  assert.throws(() => { validateRoomBudget("kitchen", 50_001); }, /kitchen has 50001/);
});

void test("archive is deterministic and compresses the actual bytes in each tar entry", async () => {
  const a = { path: "one.txt", size: 3, data: Buffer.from("one") };
  const b = { path: "two.txt", size: 3, data: Buffer.from("two") };
  const first = await compress([b, a], true);
  const second = await compress([a, b], true);
  assert.deepEqual(first, second);
  assert.equal(first.compressedBytes, first.archive.length);
  assert.equal(first.sha256, digest(first.archive));
  const unpacked = gunzipSync(first.archive);
  assert.equal(unpacked.toString("ascii", 0, 7), a.path);
  assert.equal(unpacked.toString("ascii", 512, 515), "one");
  assert.equal(unpacked.toString("ascii", 1024, 1031), b.path);
  assert.equal(unpacked.toString("ascii", 1536, 1539), "two");
  await assert.rejects(compress([a, a]), /Duplicate/);
  await assert.rejects(compress([{ ...a, size: 4 }]), /File size changed/);
});

void test("media pack verification rehashes file bytes against a caller-supplied digest", async (context) => {
  const root = mkdtempSync(join(tmpdir(), "coqui-media-test-"));
  context.after(() => { rmSync(root, { recursive: true, force: true }); });
  const path = join(root, "pack.zip");
  const bytes = Buffer.from("media bytes");
  const trusted = digest(bytes);
  await assert.rejects(verifyPack(path, trusted), /ENOENT/);
  writeFileSync(path, bytes);
  await verifyPack(path, trusted);
  await assert.rejects(verifyPack(path, "untrusted"), /trusted 64-digit/);
  writeFileSync(path, Buffer.from("media byte!"));
  await assert.rejects(verifyPack(path, trusted), /mismatch/);
});

void test("expanded stage compression matches in-memory compression and includes extra files", async (context) => {
  const root = mkdtempSync(join(tmpdir(), "coqui-stage-test-"));
  context.after(() => { rmSync(root, { recursive: true, force: true }); });
  const bytes = Buffer.alloc(512_000, 120);
  writeFileSync(join(root, "test.txt"), bytes);
  const expected = await compress([{ path: "test.txt", data: bytes, size: bytes.length }]);
  assert.deepEqual(await compress(stagedEntries(root)), expected);
  writeFileSync(join(root, "extra.txt"), "native shell data");
  assert.notEqual((await compress(stagedEntries(root))).sha256, expected.sha256);
});

void test("release artifact uses byte size and rejects invalid ZIP framing", (context) => {
  const root = mkdtempSync(join(tmpdir(), "coqui-artifact-test-"));
  context.after(() => { rmSync(root, { recursive: true, force: true }); });
  const path = join(root, "starter.apk");
  assert.throws(() => { artifactBytes(path); }, /ENOENT/);
  writeFileSync(path, Buffer.alloc(36));
  assert.throws(() => { artifactBytes(path); }, /APK, IPA or ZIP/);
  const zip = Buffer.from("504b0304140000000000000021008316dc8c0100000001000000010000006178504b01021400140000000000000021008316dc8c010000000100000001000000000000000000000000000000000061504b050600000000010001002f000000200000000000", "hex");
  writeFileSync(path, zip);
  assert.equal(artifactBytes(path), zip.length);
  writeFileSync(path, zip.subarray(0, -1));
  assert.throws(() => { artifactBytes(path); }, /directory/);
});

void test("SPDX generation preserves original dictionary bytes and is stable", () => {
  const asset = dictionary();
  assert.deepEqual(asset.bytes, read(repo, "coqui/app/assets/dictionary/es-en.tsv"));
  assert.deepEqual(verbatimNotices()[0]?.bytes, read(repo, "coqui/app/assets/dictionary/NOTICE.md"));
  const assets = [
    identify(asset),
    identify({ path: "models/example.glb", component: "models", bytes: Buffer.from("model") }),
  ];
  const generated = spdx(assets);
  assert.equal(generated.spdxVersion, "SPDX-2.3");
  assert.deepEqual(encodeManifest(generated, ["files", "relationships"], 2), encodeManifest(spdx(assets), ["files", "relationships"], 2));
  assert.equal(generated.files[0]?.checksums[1]?.checksumValue, digest(asset.bytes));
  assert.equal(generated.files[1]?.licenseConcluded, generated.hasExtractedLicensingInfos[0]?.licenseId);
  const ids = new Set([generated.SPDXID, ...generated.packages.map(({ SPDXID }) => SPDXID), ...generated.files.map(({ SPDXID }) => SPDXID)]);
  for (const edge of generated.relationships) {
    assert.ok(ids.has(edge.spdxElementId) && ids.has(edge.relatedSpdxElement));
  }
});

void test("generated byte comparison rejects missing or changed outputs", () => {
  const expected = new Map([["out.json", Buffer.from('{"example":true}')]]);
  assert.throws(() => { checkGenerated(expected, () => Buffer.from("{}")); }, /stale: out\.json/);
  assert.throws(() => { checkGenerated(expected, () => { throw new Error("missing"); }); }, /missing/);
  checkGenerated(expected, () => Buffer.from('{"example":true}'));
});

void test("offline asset check verifies committed outputs without writing them", async () => {
  const manifest = join(repo, manifestRoot, "licenses.spdx.json");
  const before = readFileSync(manifest);
  const mtime = statSync(manifest).mtimeMs;
  const { current, verified } = await check({});
  assert.equal(current.rooms.length, 6);
  assert.equal(current.modelCount, 75);
  assert.equal(Object.keys(current.dayOneAudio.recorded).length, 654);
  assert.equal(current.dayOneAudio.planned.length, 11);
  assert.equal(verified, undefined);
  assert.equal(statSync(manifest).mtimeMs, mtime);
  assert.deepEqual(readFileSync(manifest), before);
});
