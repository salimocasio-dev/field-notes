import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { archiveFormat, compress } from "../src/archive.ts";
import { inspectKtx2, inspectTownModel } from "../src/glb.ts";
import { digest, encode, json, list, manifestRoot, object, read, repo, string } from "../src/io.ts";
import { installMediaPack, parseTownPackPin, townPackId, townPackPinPath, trustedPacks } from "../src/packs.ts";
import { TownBlobs, assembleTownGlb, splitTownGlb } from "../src/town-catalog.ts";
import { townRideAnchors, townRideConfig, verifyTownBindings, verifyTownTiming } from "../src/town-models.ts";
import { indexTownTracks } from "../src/town-motion.ts";
import { verifyTownReportRow } from "../src/town-sources.ts";

function glb(data: Record<string, unknown>, payload: Buffer) {
  const json = JSON.stringify(data);
  const header = Buffer.from(json.padEnd(Math.ceil(json.length / 4) * 4, " "));
  const bytes = Buffer.alloc(28 + header.length + payload.length);
  bytes.writeUInt32LE(0x46546c67, 0);
  bytes.writeUInt32LE(2, 4);
  bytes.writeUInt32LE(bytes.length, 8);
  bytes.writeUInt32LE(header.length, 12);
  bytes.writeUInt32LE(0x4e4f534a, 16);
  header.copy(bytes, 20);
  bytes.writeUInt32LE(payload.length, header.length + 20);
  bytes.writeUInt32LE(0x004e4942, header.length + 24);
  payload.copy(bytes, header.length + 28);
  return bytes;
}

function fixture(weight = 0, parent = "Anchor") {
  const bytes = Buffer.alloc(32, 0x3f);
  return glb({
    asset: { version: "2.0" }, buffers: [{ byteLength: bytes.length }],
    bufferViews: [{ buffer: 0, byteLength: 16 }, { buffer: 0, byteOffset: 16, byteLength: 16 }],
    accessors: [{ bufferView: 0, count: 3, componentType: 5126, type: "VEC3", min: [0, 0, 0], max: [1, 1, 1] }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0 }, targets: [{ POSITION: 0 }] }],
      weights: [weight], extras: { targetNames: ["blink"] } }],
    nodes: [{ name: parent, children: [1] }, { name: "Mesh", mesh: 0 }],
    scenes: [{ nodes: [0] }], images: [{ bufferView: 1, mimeType: "image/png" }],
  }, bytes);
}

function ktx() {
  const image = Buffer.alloc(144);
  Buffer.from("ab4b5458203230bb0d0a1a0a", "hex").copy(image);
  [0, 1, 16, 16, 0, 0, 1, 1, 0, 104, 28].forEach((value, index) => image.writeUInt32LE(value, 12 + index * 4));
  image.writeBigUInt64LE(132n, 80);
  image.writeBigUInt64LE(12n, 88);
  image.writeUInt32LE(28, 104);
  image[116] = 166;
  return image;
}

void test("KTX2 validates class, dimensions, chunk bounds and overlap", () => {
  assert.deepEqual(inspectKtx2(ktx()), { width: 16, height: 16, levels: 1, codec: "UASTC" });
  const big = ktx();
  big.writeUInt32LE(513, 20);
  assert.throws(() => inspectKtx2(big), /dimensions/);
  const overlapping = ktx();
  overlapping.writeBigUInt64LE(126n, 80);
  assert.throws(() => inspectKtx2(overlapping), /Overlapping/);
  const wrongClass = ktx();
  wrongClass[116] = 163;
  assert.throws(() => inspectKtx2(wrongClass), /class/);
  assert.throws(() => inspectKtx2(ktx().subarray(0, -1)), /payload range/);
  assert.throws(() => inspectTownModel(fixture()), /required extensions/);
});

void test("static report rows verify size and hashes and require the sampled clip set", () => {
  const source = fixture();
  const row = { key: "island/static", format: "pass", ok: true, sha256: digest(source), bytes: source.length, sampled: [] };
  assert.deepEqual(verifyTownReportRow(row, source).clips, []);
  assert.throws(() => verifyTownReportRow({ ...row, sha256: "0".repeat(64) }, source), /evidence mismatch/);
  assert.throws(() => verifyTownReportRow({ ...row, sampled: ["Idle"] }, source), /clip mismatch/);
});

void test("Town models reject changed morph defaults, attachments and timing", () => {
  verifyTownBindings(fixture(), fixture());
  assert.throws(() => { verifyTownBindings(fixture(), fixture(0.5)); }, /morph binding/);
  assert.throws(() => { verifyTownBindings(fixture(), fixture(0, "Other")); }, /changed parent/);
  assert.throws(() => { verifyTownTiming([{ name: "Walk", duration: 1 }], [{ name: "Walk", duration: 1.02 }]); }, /timing/);
});

void test("binary assembly deduplicates at view boundaries and detects corrupt slices", () => {
  const blobs = new TownBlobs();
  const before = fixture();
  const changed = fixture(0.5);
  const a = splitTownGlb(before, blobs, "models");
  const b = splitTownGlb(changed, blobs, "models");
  assert.deepEqual(a.slices.slice(1), b.slices.slice(1));
  assert.equal(blobs.measurements().savedBytes, 48);
  assert.deepEqual(assembleTownGlb(a, (hash) => blobs.get(hash)), before);
  assert.deepEqual(assembleTownGlb(b, (hash) => blobs.get(hash)), changed);
  assert.throws(() => assembleTownGlb(a, () => Buffer.from("changed")), /Invalid Town GLB assembly slice/);
  assert.throws(() => assembleTownGlb({ ...a, slices: a.slices.slice(1) }, (hash) => blobs.get(hash)), /Corrupt reassembled/);
});

void test("motion keeps actor root transforms, both prefixed props and shared track bytes", () => {
  const track = (name: string) => ({ name, type: "vector", times: [0, 1], values: [0, 0, 0, 1, 1, 1] });
  const actor = (role: string, prefix: string) => ({ role, prefix, joints: ["Root"], bodies: ["body"],
    tracks: [track("Root.position")], morphs: [{ ...track("Face.morphTargetInfluences"), morphs: ["smile"] }] });
  const motion = { id: "test", name: "Test", duration: 1, contacts: [],
    actors: [actor("one", "cast0_"), actor("two", "cast1_")],
    props: [track("cast0_phone.position"), track("cast1_phone.position"), track("actor0.position")] };
  const blobs = new TownBlobs();
  const actual = indexTownTracks(motion, blobs);
  assert.deepEqual(actual.props.map(({ name }) => name), ["cast0_phone.position", "cast1_phone.position"]);
  assert.deepEqual(actual.actors.flatMap(({ roots }) => roots.map(({ name }) => name)), ["actor0.position"]);
  assert.equal(actual.actors[0]?.jointsTracks[0]?.hash, actual.actors[1]?.jointsTracks[0]?.hash);
  assert.equal(blobs.measurements().references, 7);
  assert.equal(blobs.measurements().blobs, 1);
  assert.throws(() => indexTownTracks({ ...motion, props: [...motion.props, track("cast0_phone.position")] }, blobs), /Duplicate Town motion destination/);
});

void test("ride configs and attachment node sets are independently validated", () => {
  const names = ["Seat", "GripL", "GripR", "FootL", "FootR", "Exit", "Crank", "PedalL", "PedalR", "Steering", "WheelF", "WheelR"];
  assert.deepEqual(townRideAnchors("bike", names), names);
  assert.throws(() => townRideAnchors("bike", names.filter((name) => name !== "PedalL")), /attachment/);
  assert.throws(() => townRideConfig("bike", { wheelRadius: -1 }), /configuration/);
});

void test("Town archive replacement is atomic after size or digest failures and a good retry", async (t) => {
  const root = mkdtempSync(join(tmpdir(), "town-install-"));
  t.after(() => { rmSync(root, { recursive: true, force: true }); });
  const archive = (data: Buffer) => compress([{ path: "town-catalog.json", size: data.length, data }], true);
  const old = await archive(Buffer.from("old"));
  const fresh = await archive(Buffer.from("new"));
  const source = join(root, "download");
  const final = join(root, "town_workshop.tar.gz");
  writeFileSync(source, old.archive);
  await installMediaPack(townPackId, source, root, old);
  writeFileSync(source, fresh.archive.subarray(0, -1));
  await assert.rejects(installMediaPack(townPackId, source, root, fresh), /size mismatch/);
  assert.deepEqual(readFileSync(final), old.archive);
  const corrupt = Buffer.from(fresh.archive);
  corrupt[16] = corrupt.readUInt8(16) ^ 1;
  writeFileSync(source, corrupt);
  await assert.rejects(installMediaPack(townPackId, source, root, fresh), /SHA-256 mismatch/);
  assert.deepEqual(readFileSync(final), old.archive);
  writeFileSync(source, fresh.archive);
  await installMediaPack(townPackId, source, root, fresh);
  assert.deepEqual(readFileSync(final), fresh.archive);
  assert.deepEqual(readdirSync(root).sort(), ["download", "town_workshop.tar.gz"]);
});

void test("Town registrations cover cast, optional pack isolation, rides and wardrobe", () => {
  const bytes = read(repo, townPackPinPath);
  const manifest = object(json(bytes), "Town workshop manifest");
  assert.equal(parseTownPackPin(bytes).id, townPackId);
  assert.throws(() => parseTownPackPin(encode({ ...manifest, format: archiveFormat, filename: "../town_workshop.tar.gz" })), /identity/);
  assert.throws(() => parseTownPackPin(encode({ ...manifest, catalog: { path: "other.json" } })), /catalog path/);
  const rows = list(manifest["models"], "Town models").map((row) => object(row, "model"));
  const ids = rows.map((row) => string(row["id"], "asset ID"));
  assert.equal(new Set(ids).size, ids.length);
  for (const [group, count] of Object.entries({ bodies: 14, characters: 17, outfits: 23, hair: 10, gear: 14, props: 24, animals: 5 })) {
    assert.equal(ids.filter((id) => id.startsWith(`town_workshop_${group}_`)).length, count);
  }
  const npcs = Object.values(object(manifest["npcs"], "Town NPCs"));
  assert.equal(npcs.length, 26);
  assert.ok(npcs.every((id) => typeof id === "string" && ids.includes(id)));
  for (const name of ["andres", "lucia", "marisol"]) {
    assert.ok(ids.includes(`town_workshop_island_${name}_on_foot`));
    assert.ok(ids.includes(`town_workshop_ride_${name}_driver`));
  }
  assert.equal(ids.filter((id) => id.endsWith("_interactive")).length, 3);
  assert.deepEqual(list(manifest["parked"], "parked models").map((row) => object(row, "parked model")["id"]),
    ["veh_bicycle", "veh_bus", "veh_car_sedan"]);
  assert.ok(ids.includes("town_workshop_island_ani_fish") && ids.includes("town_workshop_island_prop_pescado"));
  const wardrobe = rows.filter((row) => string(row["id"], "model ID").startsWith("town_workshop_island_"))
    .flatMap((row) => row["wardrobe"] ? [object(row["wardrobe"], "wardrobe")] : []);
  assert.equal(wardrobe.length, 7);
  for (const [field, choices] of [["top", 5], ["bottom", 4], ["shoes", 2]] as const) {
    assert.equal(new Set(wardrobe.map((row) => row[field])).size, choices);
  }
  assert.ok(wardrobe.filter((row) => row["top"] === "surf").every((row) => row["bottom"] === "playa"));
  assert.deepEqual(trustedPacks().entries.map(({ id }) => id), ["town_extended", "town_audio"]);
  const house = read(repo, manifestRoot + "house-test.json").toString();
  assert.ok(!house.includes(townPackId));
  const totals = object(manifest["measurements"], "Town measurements");
  assert.equal(totals["reportRecords"], 275);
  assert.equal(totals["motions"], 184);
  assert.equal(Number(totals["jointTracks"]) + Number(totals["morphTracks"]) +
    Number(totals["rootTracks"]) + Number(totals["propTracks"]), 7095);
  assert.deepEqual([totals["actionLoops"], totals["actionOnce"], totals["sceneOnce"]], [79, 27, 78]);
});
