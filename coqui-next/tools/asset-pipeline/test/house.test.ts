import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import type { TestContext } from "node:test";
import { houseSources, prepareHouse } from "../src/house.ts";
import { digest, encode } from "../src/io.ts";

interface ModelOptions {
  runtime?: boolean;
  nodeName?: string;
  clip?: string;
  morph?: string;
  reverseJoints?: boolean;
  detach?: boolean;
  socketParent?: "hip" | "root" | "unnamed";
  secondSkin?: boolean;
  meshSkin?: number;
  meshWeights?: unknown[];
  nodeWeights?: unknown[] | undefined;
  imageUri?: string;
}

function causedBy(message: RegExp) {
  return (error: unknown) => error instanceof Error && error.cause instanceof Error && message.test(error.cause.message);
}

function fixtureGlb({
  runtime = false, nodeName = "mesh", clip = "Hold", morph = "Grip", reverseJoints = false,
  detach = false, socketParent = "hip", secondSkin = false, meshSkin = 0, meshWeights, nodeWeights, imageUri,
}: ModelOptions = {}) {
  const meshopt = "EXT_meshopt_compression";
  const webp = "EXT_texture_webp";
  const view = {
    buffer: runtime ? 1 : 0, byteLength: 36, byteOffset: runtime ? 0 : 28,
    extensions: runtime ? {
      [meshopt]: { buffer: 0, byteOffset: 28, byteLength: 4, byteStride: 12, count: 3, mode: "ATTRIBUTES" },
    } : undefined,
  };
  const data = {
    asset: { version: "2.0" },
    extensionsRequired: runtime ? [meshopt, webp] : undefined,
    buffers: runtime ? [{ byteLength: 64 }, { byteLength: 36 }] : [{ byteLength: 64 }],
    bufferViews: [{ buffer: 0, byteLength: 26 }, view],
    images: [{ bufferView: 0, mimeType: "image/webp", uri: imageUri }],
    textures: [runtime ? { extensions: { [webp]: { source: 0 } } } : { source: 0 }],
    accessors: [
      { bufferView: 1, componentType: 5126, count: 3, type: "VEC3", min: [0, 0, 0], max: [1, 1, 1] },
      { bufferView: 1, componentType: 5121, count: 3, type: "VEC4" },
      { bufferView: 1, componentType: 5126, count: 3, type: "VEC4" },
      { bufferView: 1, componentType: 5126, count: 3, type: "SCALAR" },
    ],
    meshes: [{
      primitives: [{ attributes: { POSITION: 0, JOINTS_0: 1, WEIGHTS_0: 2 }, targets: [{ POSITION: 0 }] }],
      extras: { targetNames: [morph] },
      weights: meshWeights,
    }],
    nodes: [{ name: "Root", children: detach ? [1] : [1, 3] },
      { name: "Hip", children: socketParent === "hip" ? [2, 4] : [2] },
      { name: "Hand" }, { name: nodeName, mesh: 0, skin: meshSkin, weights: nodeWeights },
      { name: "PropSocket" }, { children: socketParent === "unnamed" ? [4] : undefined }],
    skins: [{ joints: reverseJoints ? [2, 1] : [1, 2] }, ...(secondSkin ? [{ joints: [2] }] : [])],
    animations: [{ name: clip, samplers: [{ input: 3, output: 3 }],
      channels: [{ sampler: 0, target: { node: 3, path: "weights" } }] }],
    scenes: [{ nodes: [0, ...(detach ? [3] : []), ...(socketParent === "root" ? [4] : []), 5] }],
  };
  const serialized = JSON.stringify(data);
  const jsonLength = Math.ceil(serialized.length / 4) * 4;
  const bin = Buffer.alloc(64);
  bin.write("RIFF", 0);
  bin.writeUInt32LE(18, 4);
  bin.write("WEBPVP8L", 8);
  bin.writeUInt32LE(5, 16);
  bin.writeUInt8(0x2f, 20);
  bin.writeUInt8(0xa0, 28);
  const header = Buffer.alloc(28 + jsonLength);
  header.writeUInt32LE(0x46546c67, 0);
  header.writeUInt32LE(2, 4);
  header.writeUInt32LE(header.length + bin.length, 8);
  header.writeUInt32LE(jsonLength, 12);
  header.writeUInt32LE(0x4e4f534a, 16);
  header.write(serialized.padEnd(jsonLength, " "), 20);
  header.writeUInt32LE(bin.length, 20 + jsonLength);
  header.writeUInt32LE(0x004e4942, 24 + jsonLength);
  return Buffer.concat([header, bin]);
}

function setup(t: TestContext, sourceOptions: ModelOptions = {}) {
  const root = mkdtempSync(join(tmpdir(), "coqui-house-test-"));
  t.after(() => { rmSync(root, { recursive: true, force: true }); });
  const workshop = join(root, "workshop");
  const dest = join(root, "output");
  const report = join(workshop, "checks/next-integration/loader-check.json");
  const optimized = new Map<string, ModelOptions>();
  const inventory = houseSources.map(([id, key, src, , mode]) => {
    const options = { ...sourceOptions, nodeName: id === "house_abuela" ? "acc_glasses_round" : id };
    const bytes = fixtureGlb({ ...options, runtime: mode === "passthrough" });
    const path = join(workshop, src);
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, bytes);
    optimized.set(digest(bytes), options);
    return { key, src, sha256: digest(bytes), bytes: bytes.length, ok: true,
      format: mode === "passthrough" ? "pass" : "Expected array: required extensions", sampled: ["Hold"] };
  });
  mkdirSync(dirname(report), { recursive: true });
  const writeReport = (rows: readonly unknown[] = inventory) => { writeFileSync(report, encode({ inventory: rows })); };
  writeReport();
  let calls = 0;
  const optimizer = {
    buildSha256: "0".repeat(64),
    optimize(input: Buffer, changes: ModelOptions = {}) {
      calls++;
      const options = optimized.get(digest(input));
      assert.ok(options, "optimizer receives the same bytes verified against the report");
      return fixtureGlb({ ...options, runtime: true, ...changes });
    },
  };
  const run = (changes?: ModelOptions) => prepareHouse(workshop, dest, changes === undefined ? optimizer : {
    ...optimizer, optimize: (input) => optimizer.optimize(input, changes),
  });
  return { root, workshop, dest, inventory, writeReport, optimizer, run, calls: () => calls };
}

void test("prepare-house keeps actors and motion references separate and produces repeatable bytes", (t) => {
  const house = setup(t);
  const measured = house.run();
  assert.equal(house.calls(), 14);
  assert.equal(measured.assets.length, 17);
  assert.equal(measured.assets.filter(({ kind }) => kind === "actor").length, 13);
  assert.equal(new Set(measured.assets.map(({ id }) => id)).size, 17);
  for (const asset of measured.assets) {
    const output = readFileSync(join(house.dest, asset.output.file));
    assert.equal(digest(output), asset.output.sha256);
    assert.equal(asset.output.bytes, output.length);
    assert.equal(asset.joints, 2);
    assert.deepEqual(asset.clips, [{ name: "Hold", channels: 1, morphChannels: 1 }]);
    if (asset.mode === "passthrough") {
      assert.deepEqual(output, readFileSync(join(house.workshop, asset.source.file)));
    }
  }
  const repeat = join(house.root, "repeat");
  house.writeReport([...house.inventory].reverse());
  const reordered = prepareHouse(house.workshop, repeat, house.optimizer);
  assert.deepEqual(reordered.assets, measured.assets);
  house.writeReport();
  const second = join(house.root, "second");
  prepareHouse(house.workshop, second, house.optimizer);
  assert.deepEqual(readFileSync(join(second, "inventory.json")), readFileSync(join(house.dest, "inventory.json")));
  assert.throws(house.run, /new directory/);
  assert.throws(() => prepareHouse(house.workshop, join(house.workshop, "staging"), house.optimizer), /outside the workshop/);
});

void test("prepare-house rejects incomplete, duplicate, unsafe and unverified report rows before optimizing", (t) => {
  const house = setup(t);
  const [first, ...rest] = house.inventory;
  assert.ok(first);
  const cases = [
    rest, [...house.inventory, first], [...house.inventory, { ...first, key: "other" }],
    [{ ...first, src: "../outside.glb" }, ...rest],
    [{ ...first, src: "output/bodies/another.glb" }, ...rest],
    [{ ...first, ok: false }, ...rest], [{ ...first, bytes: 1 }, ...rest],
    [{ ...first, sha256: "f".repeat(64) }, ...rest],
    [{ ...first, sampled: ["Hold", "Hold"] }, ...rest], [{ ...first, sampled: ["Wrong clip"] }, ...rest],
  ];
  for (const rows of cases) {
    house.writeReport(rows);
    assert.throws(house.run, /workshop source|workshop path/);
    assert.equal(house.calls(), 0);
    assert.equal(existsSync(house.dest), false);
  }
});

void test("prepare-house refuses source symlinks even when their contents match", (t) => {
  const house = setup(t);
  const first = house.inventory[0];
  assert.ok(first);
  const path = join(house.workshop, first.src);
  const target = join(house.root, "linked.glb");
  writeFileSync(target, readFileSync(path));
  rmSync(path);
  symlinkSync(target, path);
  assert.throws(house.run, causedBy(/without symlinks/));
  assert.equal(house.calls(), 0);
  assert.equal(existsSync(house.dest), false);
});

void test("prepare-house rejects malformed and external-resource GLBs even with a matching hash", (t) => {
  const house = setup(t);
  const first = house.inventory[0];
  assert.ok(first);
  for (const bytes of [Buffer.from("invalid GLB"), fixtureGlb({ imageUri: "external.webp" })]) {
    writeFileSync(join(house.workshop, first.src), bytes);
    first.sha256 = digest(bytes);
    first.bytes = bytes.length;
    house.writeReport();
    assert.throws(house.run, causedBy(/Invalid GLB|External workshop image/));
    assert.equal(house.calls(), 0);
    assert.equal(existsSync(house.dest), false);
  }
});

void test("prepare-house rejects optimization that changes named clips, joint order, attachments or morph names", (t) => {
  const house = setup(t);
  for (const changes of [{ clip: "Changed" }, { reverseJoints: true }, { detach: true }, { morph: "Changed" }]) {
    assert.throws(() => prepareHouse(house.workshop, house.dest, {
      ...house.optimizer, optimize: (input) => house.optimizer.optimize(input, changes),
    }), causedBy(/Optimization changed/));
    assert.equal(existsSync(house.dest), false);
  }
});

void test("prepare-house rejects switching a mesh between two retained skins", (t) => {
  const house = setup(t, { secondSkin: true });
  assert.throws(() => house.run({ meshSkin: 1 }), causedBy(/Optimization changed mesh skin binding/));
  assert.equal(existsSync(house.dest), false);
});

void test("prepare-house checks non-mesh socket parents and distinguishes unnamed parents from scene roots", (t) => {
  const attached = setup(t);
  const root = setup(t, { socketParent: "root" });
  assert.throws(() => attached.run({ socketParent: "root" }), causedBy(/Optimization changed node attachment: PropSocket/));
  assert.throws(() => root.run({ socketParent: "unnamed" }), causedBy(/Optimization changed node attachment: PropSocket/));
  assert.equal(existsSync(attached.dest), false);
  assert.equal(existsSync(root.dest), false);
});

void test("prepare-house compares effective morph weights with node, mesh, then zero precedence", (t) => {
  const defaults = setup(t);
  assert.throws(() => defaults.run({ meshWeights: [0.25] }), causedBy(/Optimization changed morph targets or default weights/));
  assert.equal(defaults.run({ meshWeights: [0] }).assets.length, 17);

  const overridden = setup(t, { meshWeights: [0.25], nodeWeights: [0.75] });
  assert.throws(() => overridden.run({ nodeWeights: undefined }), causedBy(/Optimization changed morph targets or default weights/));
  assert.equal(overridden.run({ meshWeights: [0.75], nodeWeights: undefined }).assets.length, 17);
});

void test("prepare-house rejects malformed morph weight values and arity", (t) => {
  const invalidSource = setup(t, { meshWeights: [] });
  assert.throws(invalidSource.run, causedBy(/Invalid morph weight count: mesh defaults/));
  assert.equal(invalidSource.calls(), 0);

  const house = setup(t);
  assert.throws(() => house.run({ meshWeights: [0, 0] }), causedBy(/Invalid morph weight count: mesh defaults/));
  assert.throws(() => house.run({ nodeWeights: [null] }), causedBy(/Invalid morph weight: node defaults/));
  assert.equal(existsSync(house.dest), false);
});

void test("prepare-house CLI rejects unpinned optimizer bytes", (t) => {
  const house = setup(t);
  const executable = join(house.root, "gltfpack");
  writeFileSync(executable, "unrecognized");
  const cli = new URL("../src/cli.ts", import.meta.url);
  const result = spawnSync(process.execPath, [cli.pathname, "prepare-house", "--workshop",
    house.workshop, "--gltfpack", executable, "--dest", house.dest], { encoding: "utf8" });
  assert.equal(result.status, 1);
  assert.match(result.stderr, /Unrecognized gltfpack/);
  assert.equal(existsSync(house.dest), false);
});
