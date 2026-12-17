import assert from "node:assert/strict";
import { cpSync, mkdtempSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { digest } from "../src/io.ts";
import { checkAndroidComponents } from "../src/native-notices.ts";
import { androidDownloadSize } from "../src/native.ts";
import { checkSceneParity, verifyOfflineLoop } from "../src/offline.ts";
import { checkPackInventory, installMediaPack, mediaId, trustedPacks } from "../src/packs.ts";
import { checkReleaseEntries, verifyRelease } from "../src/release.ts";
import { identify } from "../src/licenses.ts";

void test("the asset pipeline agrees with the public catalog and all 23 scene placement maps", async () => {
  await checkSceneParity();
});

void test("optional media pins cover extended models and the disjoint remaining Town audio", () => {
  checkPackInventory();
  const { entries } = trustedPacks();
  assert.deepEqual(entries.map(({ id }) => id), ["town_extended", "town_audio"]);
});

void test("optional installer keeps prior media and unrelated state on corruption and rollback", async (context) => {
  const root = mkdtempSync(join(tmpdir(), "coqui-install-test-"));
  context.after(() => { rmSync(root, { recursive: true, force: true }); });
  const source = join(root, "download");
  const installed = join(root, "town_extended.tar.gz");
  const unrelated = join(root, "entitlements.json");
  const good = Buffer.from("valid media v2");
  const pin = { compressedBytes: good.length, sha256: digest(good) };
  writeFileSync(installed, "prior verified archive");
  writeFileSync(unrelated, '{"value":"original"}');
  writeFileSync(source, Buffer.alloc(good.length));
  await assert.rejects(installMediaPack("town_extended", source, root, pin), /SHA-256 mismatch/);
  assert.equal(readFileSync(installed, "utf8"), "prior verified archive");
  assert.deepEqual(readdirSync(root).sort(), ["download", "entitlements.json", "town_extended.tar.gz"]);
  writeFileSync(source, good.subarray(1));
  await assert.rejects(installMediaPack("town_extended", source, root, pin), /size mismatch/);
  assert.equal(readFileSync(installed, "utf8"), "prior verified archive");
  writeFileSync(source, good);
  await installMediaPack("town_extended", source, root, pin);
  assert.deepEqual(readFileSync(installed), good);
  assert.equal(readFileSync(unrelated, "utf8"), '{"value":"original"}');
  assert.throws(() => mediaId("../unknown"), /Expected --id/);
});

void test("assembled SPDX inventory rejects missing, added and altered entries", (context) => {
  const root = mkdtempSync(join(tmpdir(), "coqui-inventory-test-"));
  context.after(() => { rmSync(root, { recursive: true, force: true }); });
  const bytes = Buffer.from("<!doctype html>");
  const shell = identify({ path: "index.html", bytes, component: "coqui-app" });
  assert.throws(() => { checkReleaseEntries(root, [shell]); }, /Missing .*release file/);
  writeFileSync(join(root, shell.path), bytes);
  checkReleaseEntries(root, [shell]);
  writeFileSync(join(root, "unknown.js"), bytes);
  assert.throws(() => { checkReleaseEntries(root, [shell]); }, /Uncredited release files/);
  rmSync(join(root, "unknown.js"));
  writeFileSync(join(root, shell.path), "wrong");
  assert.throws(() => { checkReleaseEntries(root, [shell]); }, /Release checksum mismatch/);
});

void test("native verifier requires the bundletool MAX and exact approved Android dependencies", () => {
  assert.deepEqual(androidDownloadSize("MIN,MAX\n120000000,140000000"), { min: 120_000_000, max: 140_000_000 });
  assert.throws(() => androidDownloadSize("MIN,MAX\n120000000,140000001"), /limit 140000000/);
  assert.throws(() => androidDownloadSize("140000000"), /Unexpected bundletool/);
  assert.throws(() => { checkAndroidComponents("uncredited:release:1.0"); }, /differ/);
});

const assembled = process.env["COQUI_VERIFY_DIST"];
void test("the real production starter traverses all six Day-1 rooms offline and requires its files",
  { skip: assembled === undefined }, async (context) => {
    assert.ok(assembled);
    assert.deepEqual(await verifyOfflineLoop(assembled), [
      { gender: "boy", rooms: 6, steps: 85, states: 1596 },
      { gender: "girl", rooms: 6, steps: 85, states: 1596 },
    ]);
    const result = verifyRelease(assembled);
    assert.equal(result.models, 75);
    assert.equal(result.audio, 1606);
    const root = mkdtempSync(join(tmpdir(), "coqui-release-test-"));
    context.after(() => { rmSync(root, { recursive: true, force: true }); });
    const copy = join(root, "dist");
    cpSync(assembled, copy, { recursive: true });
    const catalog = join(copy, "content/town/es/audio_manifest.json");
    renameSync(catalog, join(root, "missing.json"));
    assert.throws(() => verifyRelease(copy), /Missing .*audio_manifest\.json/);
  });
