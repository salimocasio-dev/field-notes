import { deepEqual, equal, match, ok, rejects } from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { Document, NodeIO } from "@gltf-transform/core";
import { Compiler, CompilerOptions, JsonFileHandler } from "inkjs/full";
import { DEFAULT_QUERY_FILTER, FindPathResultFlags, createFindNearestPolyResult, findNearestPoly, findPath } from "navcat";
import type { NavMesh } from "navcat";
import { packageRoot, repo } from "../src/io.ts";
import { compileRooms } from "../src/room-compiler.ts";
import type { RoomSource } from "../src/room-compiler.ts";

function jsonFile(filename: string, value: unknown): RoomSource {
  return { filename, bytes: Buffer.from(JSON.stringify(value)) };
}

function room(roomId: string, nodes: readonly object[]): RoomSource {
  return jsonFile(`${roomId}.json`, { roomId, nodes });
}

function floor(x = 10, z = 10) {
  return { role: "walkable_floor", entityId: "floor", polygon: [[0, 0], [x, 0], [x, z], [0, z]] };
}

function spawn(entityId = "start", position = [2, 0, 2], interactRadius = 0.25) {
  return { role: "spawn", entityId, position, facingYawRadians: 0, interactRadius };
}

function door(targetRoom: string, targetSpawn: string | null = null) {
  return { role: "door", entityId: "exit", position: [8, 0, 7], targetRoom, targetSpawn, traversal: "oneWay" };
}

function prop(entityId: string, x: number, z: number, interactRadius = 0.35) {
  return { role: "prop", entityId, position: [x, 0, z], interactRadius };
}

function obstacle(entityId: string, polygon: number[][]) {
  return { role: "obstacle", entityId, polygon };
}

function output(files: ReadonlyMap<string, Buffer>, path: string): string {
  const data = files.get(path);
  ok(data, `Expected output ${path}`);
  return data.toString("utf8");
}

function jsonGlb(json: object): Buffer {
  const text = Buffer.from(JSON.stringify(json));
  const length = Math.ceil(text.length / 4) * 4;
  const bytes = Buffer.alloc(20 + length, 0x20);
  bytes.write("glTF");
  bytes.writeUInt32LE(2, 4);
  bytes.writeUInt32LE(bytes.length, 8);
  bytes.writeUInt32LE(length, 12);
  bytes.write("JSON", 16);
  text.copy(bytes, 20);
  return bytes;
}

async function nestedRoomGlb(): Promise<RoomSource> {
  const document = new Document();
  const scene = document.createScene("main").setExtras({ roomId: "hall" });
  document.getRoot().setDefaultScene(scene);
  // This inactive scene may contain a different room and is ignored.
  document.createScene("draft").setExtras({ roomId: "ignore" }).addChild(document.createNode("draft").setExtras({ role: "draft" }));
  const parent = document.createNode("group").setTranslation([10, 0, 2])
    .setRotation([0, Math.sin(Math.PI / 4), 0, Math.cos(Math.PI / 4)]).setScale([2, 1, 3]);
  const nested = document.createNode("nested").setTranslation([1, 0, 0]).setExtras({ notes: "untagged decoration" });
  scene.addChild(parent);
  parent.addChild(nested);
  nested.addChild(document.createNode().setExtras({
    role: "camera_zone", entityId: "camera", polygon: [[0, 0], [3, 0], [3, 3], [0, 3]],
  }));
  nested.addChild(document.createNode().setExtras({ role: "spawn", entityId: "start" }));
  nested.addChild(document.createNode().setTranslation([2, 0, 2]).setExtras({ role: "npc_anchor", entityId: "ana" }));
  nested.addChild(document.createNode().setTranslation([2, 0, 0]).setExtras({
    role: "door", entityId: "exit", targetRoom: "yard", targetSpawn: "arrival", traversal: "oneWay",
  }));
  nested.addChild(document.createNode().setExtras({
    role: "walkable_floor", entityId: "floor", polygon: [[-1, -1], [3, -1], [3, 3], [-1, 3]],
  }));
  nested.addChild(document.createNode().setExtras(obstacle("wall", [[1, 1], [1.5, 1], [1.5, 1.5], [1, 1.5]])));
  nested.addChild(document.createNode().setTranslation([0, 0, 2]).setExtras({ role: "prop", entityId: "key" }));
  return { filename: "hall.glb", bytes: await new NodeIO().writeBinary(document) };
}

void test("nested GLB transforms and equivalent room JSON produce identical deterministic files", async () => {
  const yard = room("yard", [floor(), spawn("arrival")]);
  const hall = room("hall", [
    { role: "door", entityId: "exit", targetRoom: "yard", targetSpawn: "arrival", traversal: "oneWay",
      position: [10, 0, -4], interactRadius: 0.9 },
    { ...spawn("start", [10, 0, 0], 0.75), facingYawRadians: Math.PI / 2 + 2 * Math.PI },
    obstacle("wall", [[14.5, -2], [14.5, -3], [13, -3], [13, -2]]),
    { role: "walkable_floor", entityId: "floor", polygon: [[19, 2], [19, -6], [7, -6], [7, 2]] },
    prop("key", 16, 0, 1.05),
    { role: "camera_zone", entityId: "camera", polygon: [[10, -6], [19, -6], [19, 0], [10, 0]] },
    { role: "npc_anchor", entityId: "ana", position: [16, 0, -4] },
  ]);
  const catalog = jsonFile("catalog.json", { audioClips: ["hola"], vocab: ["niño"] });
  const glb = await nestedRoomGlb();
  const fromJson = await compileRooms([yard, hall], catalog);
  const fromGlb = await compileRooms([glb, yard], catalog);
  deepEqual([...fromJson], [...fromGlb]);
  deepEqual([...fromGlb], [...await compileRooms([yard, glb], catalog)]);
  equal(fromJson.size, 6);
  const spatial = output(fromJson, "rooms/hall.spatial.json");
  match(spatial, /"path": "rooms\/hall.navmesh.json"/);
  match(spatial, /"facingYawRadians": 1\.570796/);
  const nav = JSON.parse(output(fromGlb, "rooms/hall.navmesh.json")) as NavMesh;
  ok(findNearestPoly(createFindNearestPolyResult(), nav, [10, 0, -4],
    [0.001, 0.1, 0.001], DEFAULT_QUERY_FILTER).success, "door clearance stays walkable");
  match(output(fromJson, "world-manifest.generated.ts"), /"rooms": \[\s+"hall",\s+"yard"\s+\]/);
  match(output(fromJson, "world-manifest.generated.ts"), /export const worldIds = createWorldIdSchemas\(worldManifest\);/);
});

void test("passes a matching Unicode header through inkjs and executes all seven pure-Ink fallbacks", async () => {
  const cells = room("hall", [floor(), spawn(), prop("🔑", 6, 2), prop("key", 7, 4), prop("café", 4, 7),
    door("yard", "arrival"), { role: "npc_anchor", entityId: "ana", position: [4, 0, 4] }]);
  const files = await compileRooms([cells, room("yard", [floor(), spawn("arrival")])],
    jsonFile("catalog.json", { audioClips: [], vocab: ["niño"] }));
  const header = output(files, "_world_externals.ink");
  equal(header, [
    "LIST world_rooms = id_rooms_00680061006c006c, id_rooms_0079006100720064",
    "LIST world_npcs = id_npcs_0061006e0061",
    "LIST world_props = id_props_00630061006600e9, id_props_006b00650079, id_props_d83ddd11",
    "LIST world_doors = id_doors_0065007800690074",
    "LIST world_vocab = id_vocab_006e006900f1006f",
    "EXTERNAL holdingProp(prop)", "EXTERNAL doorUnlocked(door)", "EXTERNAL giveProp(prop)",
    "EXTERNAL takeProp(prop)", "EXTERNAL unlockDoor(door)", "EXTERNAL lockDoor(door)", "EXTERNAL teachVocab(vocab)",
    "=== function holdingProp(prop) ===", "~ return false", "=== function doorUnlocked(door) ===", "~ return false",
    "=== function giveProp(prop) ===", "~ return", "=== function takeProp(prop) ===", "~ return",
    "=== function unlockDoor(door) ===", "~ return", "=== function lockDoor(door) ===", "~ return",
    "=== function teachVocab(vocab) ===", "~ return", "",
  ].join("\n"));
  const story = new Compiler([
    "INCLUDE _world_externals.ink",
    "-> start",
    "=== start ===",
    "~ giveProp(world_props.id_props_006b00650079)",
    "~ takeProp(world_props.id_props_d83ddd11)",
    "~ unlockDoor(world_doors.id_doors_0065007800690074)",
    "~ lockDoor(world_doors.id_doors_0065007800690074)",
    "~ teachVocab(world_vocab.id_vocab_006e006900f1006f)",
    "{holdingProp(world_props.id_props_00630061006600e9): bad|empty}",
    "{doorUnlocked(world_doors.id_doors_0065007800690074): bad|locked}",
    "-> END",
  ].join("\n"), new CompilerOptions(null, [], false, null, new JsonFileHandler({ "_world_externals.ink": header }))).Compile();
  story.allowExternalFunctionFallbacks = true;
  equal(story.ContinueMaximally(), "empty\nlocked\n");
});

void test("reads a baked navcat mesh directly and paths stay outside walls, furniture, and the concave cutout", async () => {
  const files = await compileRooms([room("nav", [
    { ...floor(), polygon: [[0, 0], [12, 0], [12, 10], [8, 10], [8, 8], [0, 8]] },
    spawn("start", [2, 0, 4]),
    spawn("finish", [10, 0, 4]),
    obstacle("table", [[7.7, 3.2], [9.3, 3.2], [9.3, 4.8], [7.7, 4.8]]),
    prop("key", 8.5, 2.5),
    obstacle("wall", [[4, 2], [6, 2], [6, 6], [4, 6]]),
  ])]);
  const nav = JSON.parse(output(files, "rooms/nav.navmesh.json")) as NavMesh;
  const nearest = (point: [number, number, number]) =>
    findNearestPoly(createFindNearestPolyResult(), nav, point, [0.001, 0.1, 0.001], DEFAULT_QUERY_FILTER);
  equal(nearest([5, 0, 4]).success, false);
  equal(nearest([8.5, 0, 4]).success, false);
  equal(nearest([3, 0, 9]).success, false);
  equal(nearest([2, 0, 4]).success, true);
  const route = findPath(nav, [2, 0, 4], [10, 0, 4], [0.1, 0.1, 0.1], DEFAULT_QUERY_FILTER);
  ok(route.flags & FindPathResultFlags.COMPLETE_PATH);
  ok(route.path.length > 2);
  let previous = route.startPosition;
  for (const { position } of route.path) {
    for (let step = 0; step <= 20; step += 1) {
      const t = step / 20;
      const x = previous[0] + (position[0] - previous[0]) * t;
      const z = previous[2] + (position[2] - previous[2]) * t;
      ok(x <= 4 || x >= 6 || z <= 2 || z >= 6, "route crossed the wall");
      ok(x <= 7.7 || x >= 9.3 || z <= 3.2 || z >= 4.8, "route crossed the table");
    }
    previous = position;
  }
});

void test("prop interaction points remain on the baked surface regardless of clearance radius", async () => {
  const files = await compileRooms([room("shop", [
    floor(), spawn(), prop("key", 5, 5), prop("cup", 7, 5, 0.8),
  ])]);
  const mesh = JSON.parse(output(files, "rooms/shop.navmesh.json")) as NavMesh;
  for (const x of [5, 7]) {
    const nearest = findNearestPoly(createFindNearestPolyResult(), mesh, [x, 0, 5], [2, 1, 2], DEFAULT_QUERY_FILTER);
    ok(nearest.success);
    ok(Math.hypot(nearest.position[0] - x, nearest.position[2] - 5) <= 1e-6);
    ok(Math.abs(nearest.position[1]) <= 0.050001);
  }
  await rejects(compileRooms([room("shop", [floor(), spawn(), prop("cup", 11, 5)])]),
    /nodes\.2\.position: prop "cup" is outside the baked navmesh/);
});

void test("accepts overlapping broadphase boxes when the actual clearance shapes do not overlap", async () => {
  const outputs = await compileRooms([room("diagonal", [floor(), spawn(), prop("first", 4, 4),
    prop("second", 4.55, 4.55)])]);
  equal(outputs.size, 4);
});

void test("rejects overlapping door, spawn, prop and obstacle footprints, including same-role overlaps", async () => {
  const target = room("target", [floor(), spawn()]);
  const collisionCases = [
    [spawn("left"), spawn("right", [2.2, 0, 2])],
    [spawn(), prop("chair", 2.3, 2)],
    [spawn(), prop("chair", 8.4, 7), door("target")],
    [spawn(), prop("chair", 4, 4), prop("table", 4.2, 4.2)],
    [spawn(), { ...door("target"), position: [2.3, 0, 2] }],
    [spawn(), door("target"), { ...door("target"), entityId: "other", position: [8.3, 0, 7] }],
    [spawn(), obstacle("wall", [[2.15, 1.5], [3, 1.5], [3, 2.5], [2.15, 2.5]])],
    [spawn(), obstacle("wall", [[4, 4], [6, 4], [6, 6], [4, 6]]),
      obstacle("nested", [[4.5, 4.5], [5, 4.5], [5, 5], [4.5, 5]])],
  ];
  for (const nodes of collisionCases) {
    await rejects(compileRooms([room("collision", [floor(), ...nodes]), target]),
      /collision\.json: nodes\.\d+ \(.+\): clearance overlaps collision\.json: nodes\.\d+ \(.+\)/);
  }
});

void test("rejects degenerate and crossing zones, excessive grids, and spawns off the baked mesh", async () => {
  await rejects(compileRooms([room("crossing", [floor(), spawn(),
    { role: "camera_zone", entityId: "bad", polygon: [[3, 3], [4, 4], [3, 4], [4, 3]] }])]),
  /nodes\.2\.polygon: self-crossing/);
  await rejects(compileRooms([room("degenerate", [{ ...floor(), polygon: [[0, 0], [1, 1], [2, 2]] }, spawn()])]),
    /nodes\.0\.polygon: (backtracking|degenerate)/);
  await rejects(compileRooms([room("huge", [floor(100, 10), spawn()])]), /grid 1000 × 100 exceeds/);
  await rejects(compileRooms([room("outside", [floor(), spawn("start", [2, 0, 11])])]),
    /nodes\.1\.position: spawn "start" is outside/);
  await rejects(compileRooms([room("above", [floor(), spawn("start", [2, 1, 2])])]),
    /nodes\.1\.position: spawn "start" is outside/);
  await rejects(compileRooms([room("covered", [floor(), spawn("start", [12, 0, 12]),
    obstacle("cover", [[-1, -1], [11, -1], [11, 11], [-1, 11]])])]), /navmesh has no walkable polygons/);
});

void test("rejects malformed authoring data and IDs with source field paths", async () => {
  await rejects(compileRooms([room("../escape", [floor(), spawn()])]), /roomId: must be a portable filename/);
  await rejects(compileRooms([room("CON.es", [floor(), spawn()])]), /roomId: must be a portable filename/);
  await rejects(compileRooms([room("Hall", [floor(), spawn()]), room("hall", [floor(), spawn()])]), /duplicate ID "hall"/);
  await rejects(compileRooms([room("hall", [floor(), spawn(), { role: "desk", entityId: "wrong" }])]), /nodes\.2\.role:/);
  await rejects(compileRooms([room("hall", [floor(), spawn("start", [2, 0, 2], 0)])]), /nodes\.1\.interactRadius:/);
  await rejects(compileRooms([room("hall", [floor(), spawn("start", [2, 0]), { ...prop("bad", 4, 4), extra: true }])]),
    /nodes\.1\.position:/);
  await rejects(compileRooms([room("hall", [floor(), spawn(), { ...prop("bad", 4, 4), extra: true }])]),
    /nodes\.2.*Unrecognized key/);
  await rejects(compileRooms([room("hall", [spawn()])]), /zones: needs at least one walkableFloor/);
  await rejects(compileRooms([room("hall", [floor()])]), /spawnPoints: needs at least one spawn point/);
  await rejects(compileRooms([room("hall", [floor(), spawn("key"), spawn("key", [4, 0, 4])])]),
    /entityId: duplicate ID "key"/);
  await rejects(compileRooms([room("hall", [floor(), spawn()])],
    jsonFile("catalog.json", { audioClips: ["dup", "dup"], vocab: [] })), /catalog\.json: audioClips\.1: duplicate id/);
});

void test("door targets must be defined in the authored rooms and IDs are unique across entities", async () => {
  const target = room("target", [floor(), spawn(), prop("exit", 4, 4)]);
  await rejects(compileRooms([room("hall", [floor(), spawn(), door("missing")])]), /nodes\.2\.targetRoom: room "missing"/);
  await rejects(compileRooms([room("hall", [floor(), spawn(), door("hall")])]), /nodes\.2\.targetRoom: a door must lead/);
  await rejects(compileRooms([room("hall", [floor(), spawn(), door("target", "missing")]), target]),
    /nodes\.2\.targetSpawn: spawn "missing" is not defined in room "target"/);
  await rejects(compileRooms([room("hall", [floor(), spawn(), door("target", "start")]), target]),
    /target\.json: nodes\.2\.entityId: duplicate ID "exit"/);
});

void test("validates GLB bytes through Khronos and rejects warnings, external resources, and invalid roles", async () => {
  const gltf = { asset: { version: "2.0" }, scenes: [{ extras: { roomId: "hall" }, nodes: [0] }], scene: 0,
    nodes: [{ extras: { role: "spawn", entityId: "start" } }] };
  await rejects(compileRooms([{ filename: "bad.glb", bytes: Buffer.from("glTF") }]), /Khronos glTF validation failed/);
  await rejects(compileRooms([{ filename: "warn.glb", bytes: jsonGlb({ ...gltf, typo: 1 }) }]),
    /0 errors, 1 warnings[\s\S]*UNEXPECTED_PROPERTY/);
  await rejects(compileRooms([{ filename: "external.glb", bytes: jsonGlb({ ...gltf,
    buffers: [{ uri: "forbidden.bin", byteLength: 4 }] }) }]), /external GLB resources are forbidden.*forbidden\.bin/);
  await rejects(compileRooms([{ filename: "role.glb", bytes: jsonGlb({ ...gltf,
    nodes: [{ extras: { role: "spwan", entityId: "start" } }] }) }]), /nodes\.0\.extras\.role:/);
  await rejects(compileRooms([{ filename: "tilted.glb", bytes: jsonGlb({ ...gltf,
    nodes: [{ rotation: [Math.SQRT1_2, 0, 0, Math.SQRT1_2], extras: floor() }] }) }]),
  /nodes\.0\.extras\.polygon: polygon must lie in a horizontal/);
});

void test("CLI validates before writing, requires fresh external output and preserves existing files", () => {
  const scratch = mkdtempSync(join(tmpdir(), "coqui-room-test-"));
  try {
    const source = join(scratch, "room.json");
    const target = join(scratch, "compiled");
    const catalog = join(scratch, "catalog.json");
    const cli = join(packageRoot, "src/compile-rooms.ts");
    const run = (...args: string[]) => spawnSync(process.execPath, [cli, ...args], { encoding: "utf8" });
    writeFileSync(source, room("hall", [floor(), spawn()]).bytes);
    writeFileSync(catalog, jsonFile("catalog.json", { audioClips: ["hola"], vocab: [] }).bytes);

    const result = run("--dest", target, "--catalog", catalog, source);
    equal(result.status, 0, result.stderr);
    match(result.stdout, /Compiled 1 room/);
    deepEqual(readdirSync(target).sort(), ["_world_externals.ink", "rooms", "world-manifest.generated.ts"]);
    deepEqual(readdirSync(join(target, "rooms")).sort(), ["hall.navmesh.json", "hall.spatial.json"]);
    match(readFileSync(join(target, "world-manifest.generated.ts"), "utf8"), /"hola"/);

    const existing = join(scratch, "existing");
    mkdirSync(existing);
    writeFileSync(join(existing, "marker"), "keep");
    equal(run("--dest", existing, source).status, 1);
    deepEqual(readdirSync(existing), ["marker"]);
    equal(readFileSync(join(existing, "marker"), "utf8"), "keep");

    const alias = join(scratch, "inside-checkout");
    symlinkSync(repo, alias, "dir");
    const forbidden = run("--dest", join(alias, "compiled"), source);
    equal(forbidden.status, 1);
    match(forbidden.stderr, /outside the checkout/);
    writeFileSync(source, room("hall", [floor(), spawn(), door("absent")]).bytes);
    const failed = run("--dest", join(scratch, "never-created"), source);
    equal(failed.status, 1);
    match(failed.stderr, /targetRoom: room "absent" is not defined/);
    equal(existsSync(join(scratch, "never-created")), false);
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
});
