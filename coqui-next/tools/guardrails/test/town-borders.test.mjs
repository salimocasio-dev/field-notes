import assert from "node:assert/strict";
import { test } from "node:test";
import { spatialRatchet } from "../town-borders.mjs";
import { fails, inputs, lanes, passes, root } from "./fixtures.mjs";

const featureFile = root.words + "/src/screen.tsx";
const coreFile = root.core + "/src/places.ts";
const stageFile = root.stage + "/src/scene.ts";
const town = "packages/features/town";
const withTown = { ...lanes, lanes: { ...lanes.lanes,
  town: { kind: "ts_package", paths: [`coqui-next/${town}/**`] } } };
const manifest = (fields) => JSON.stringify({ name: "@coqui/feature-words", ...fields });

test("features and core cannot import three in shipped code", () => {
  for (const file of [featureFile, coreFile]) {
    for (const code of [
      'import * as THREE from "three";',
      'import type { Vector3 } from "three";',
      'import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";',
      'export { Mesh } from "three";',
      'await import("three");',
      'import type {} from "@types/three";',
      'import "three?raw";',
      '/// <reference types="three" />',
    ]) fails("boundaries", inputs([file, code]), file, "three");
  }
  fails("boundaries", inputs([root.words + "/index.ts", 'import "three";']), root.words + "/index.ts", "three");
});

test("three stays allowed in feature tests, dev tools and the rendering layer", () => {
  const code = 'import * as THREE from "three";';
  passes("boundaries", inputs([root.words + "/test/stage.test.tsx", code], [root.words + "/test/watched-stage.tsx", code],
    [root.words + "/src/screen.test.tsx", code], [root.words + "/dev/preview.ts", code], [stageFile, code],
    [root.app + "/src/main.ts", code]));
});

test("feature and core manifests keep three in devDependencies", () => {
  const pkg = root.words + "/package.json";
  const entry = [root.words + "/src/index.ts", "export {};"];
  const files = (fields) => inputs(entry, [pkg, manifest({ exports: "./src/index.ts", ...fields })]);
  passes("boundaries", files({ devDependencies: { three: "1.0.0", "@types/three": "1.0.0" } }));
  fails("boundaries", files({ dependencies: { three: "1.0.0" } }), pkg, "three");
  fails("boundaries", files({ peerDependencies: { "@types/three": "1.0.0" } }), pkg, "three");
  fails("boundaries", files({ dependencies: { renderer: "npm:three@1.0.0" } }), pkg, "three");
  fails("boundaries", files({ imports: { "#three": "three" } }), pkg, "three");
});

const helperCases = [
  'import { vec3 } from "@coqui/town-stage";',
  'import type { WorldBox3 } from "@coqui/town-stage";',
  'import { worldPointToLayout } from "@coqui/town-scenes";',
  'import { layoutPointToWorld as toWorld } from "@coqui/town-scenes";',
  'import { type Vec3, getTownScene } from "@coqui/town-scenes";',
  'import { box3, box3FromCenter } from "@coqui/town-stage";',
  'import type { StageVec3, StageWorldBox3, StageFloorSpaceMapping } from "@coqui/town-stage";',
  'export { worldPointToLayout } from "@coqui/town-scenes";',
  'export * from "@coqui/town-stage";',
  'export * as stage from "@coqui/town-stage";',
  'import * as scenes from "@coqui/town-scenes"; scenes.worldPointToLayout(a, b);',
  'import type * as stage from "@coqui/town-stage"; let at: stage.Vec3;',
  'let at: import("@coqui/town-stage").StageVec3;',
  'const { vec3 } = await import("@coqui/town-stage");',
  'const stage = await import("@coqui/town-stage"); stage.box3(a, b);',
  '(await import("@coqui/town-scenes")).layoutPointToWorld(a, b);',
];

test("features and core cannot import metric spatial helpers", () => {
  for (const file of [featureFile, coreFile])
    for (const code of helperCases) fails("boundaries", inputs([file, code]), file, "spatial");
});

test("symbolic stage imports and spatial helpers in tests stay allowed", () => {
  passes("boundaries", inputs(
    [featureFile, 'import { getTownScene, type TownSceneDescriptor } from "@coqui/town-scenes";' +
      'import type { TownStage } from "@coqui/town-stage"; import * as scenes from "@coqui/town-scenes";' +
      'scenes.getTownScene("porch");'],
    [root.words + "/test/places.test.ts", helperCases.join("\n")],
    [root.words + "/src/places.spec.ts", helperCases.join("\n")],
  ));
});

test("features and core cannot hardcode 3D world coordinates", () => {
  for (const file of [featureFile, coreFile]) {
    for (const code of [
      "const stand = { x: 1, y: 0, z: -2 };",
      "const stands = { mama: { x: 0.48, y: 0.16, z: -0.68 } };",
      "const at = { z: +3, y: (0), x: -1.5, id: \"door\" };",
      'const at = { "x": 1, "y": 2, "z": 3 };',
      "const at = vec3(1, 0, -2);",
      "const at = stage.vec3(x, 0, z);",
      "const at = new Vector3(0, 1, 0);",
      "const at = new THREE.Vector3();",
    ]) fails("boundaries", inputs([file, code]), file, "coordinates");
  }
});

test("symbolic places, 2D layout points and variable vectors stay allowed", () => {
  passes("boundaries", inputs([featureFile,
    'const spot = { spotId: "porch.mama" }; const tap = { x: 0.4, y: 0.2 }; const floor = { x: 1, z: 2 };' +
    "const copy = { x, y, z }; const moved = { x: at.x + 1, y: at.y, z: at.z }; const size = [1, 2, 3];"],
  [root.words + "/test/stage.test.ts", "const at = { x: 1, y: 0, z: -2 }; new Vector3(1, 2, 3);"]));
});

test("the rendering layer owns three, metric helpers and world coordinates", () => {
  passes("boundaries", inputs([stageFile, [
    'import * as THREE from "three";',
    'import { vec3, box3, type WorldBox3 } from "@coqui/town-scenes";',
    "const door = { x: 1, y: 0, z: -2 };",
    "const box: WorldBox3 = box3(vec3(0, 0, 0), vec3(1, 2, 3));",
    "const up = new THREE.Vector3(0, 1, 0);",
  ].join("\n")]));
});

test("the ratchet lists only legacy Town feature source files", () => {
  const entries = Object.entries(spatialRatchet);
  assert.ok(entries.length > 0 && entries.length <= 7);
  for (const [file, allowance] of entries) {
    assert.match(file, /^packages\/features\/town\/src\/[\w-]+\.tsx?$/);
    assert.ok(Object.keys(allowance).every((key) => ["three", "helpers", "coordinates"].includes(key)));
    assert.ok(Object.values(allowance).some((value) => Array.isArray(value) ? value.length : value > 0));
  }
});

const spatialFile = town + "/src/family-house-spatial.ts";
const legacySpatial = [
  'import { layoutPointToWorld, type Vec3 } from "@coqui/town-scenes";',
  "const STANDS: Record<string, Vec3> = {",
  "  mama: { x: 0.48, y: 0.16, z: -0.68 },",
  "  abuela: { x: -2.11, y: 0.16, z: -2.3 },",
  "  papa: { x: -2.11, y: 0.16, z: -2.3 },",
  "};",
  "const WINDOW: Vec3 = { x: -2.11, y: 0.16, z: -1.12 };",
];
const legacyPreview = 'import * as THREE from "three";';
const previewFile = town + "/src/avatar-preview-parts.ts";

test("the ratchet holds the exact legacy Town files at their current counts", () => {
  passes("boundaries", inputs([spatialFile, legacySpatial.join("\n")], [previewFile, legacyPreview],
    [town + "/src/stage-view.tsx", 'import { getTownScene, worldPointToLayout } from "@coqui/town-scenes";']),
  withTown);
});

test("the ratchet shrinks: fewer legacy uses or deleted files pass", () => {
  passes("boundaries", inputs([spatialFile, legacySpatial.slice(0, 3).join("\n") + "};"]), withTown);
  passes("boundaries", inputs([town + "/src/index.ts", "export {};"]), withTown);
});

test("the ratchet fails on any growth in a legacy file", () => {
  const extra = legacySpatial.concat(["const SIDE: Vec3 = { x: 1, y: 0, z: 1 };"]).join("\n");
  fails("boundaries", inputs([spatialFile, extra]), spatialFile, "coordinates", 8, withTown);
  fails("boundaries", inputs([spatialFile, legacySpatial.join("\n") + "\nconst at = vec3(1, 0, 1);"]),
    spatialFile, "coordinates", 8, withTown);
  const helper = ['import { box3 } from "@coqui/town-stage";', ...legacySpatial].join("\n");
  fails("boundaries", inputs([spatialFile, helper]), spatialFile, "spatial", 1, withTown);
  fails("boundaries", inputs([previewFile, legacyPreview + '\nimport "three/addons/controls/OrbitControls.js";']),
    previewFile, "three", 2, withTown);
  const stageView = town + "/src/stage-view.tsx";
  fails("boundaries", inputs([stageView, 'import { worldPointToLayout, layoutPointToWorld } from "@coqui/town-scenes";']),
    stageView, "spatial", 1, withTown);
});

test("the ratchet never covers another Town file", () => {
  const other = town + "/src/porch-hud.tsx";
  fails("boundaries", inputs([other, "const at = { x: 1, y: 0, z: -2 };"]), other, "coordinates", 1, withTown);
  fails("boundaries", inputs([other, legacyPreview]), other, "three", 1, withTown);
  fails("boundaries", inputs([other, 'import { worldPointToLayout } from "@coqui/town-scenes";']),
    other, "spatial", 1, withTown);
});

test("each ratchet helper allows exactly one import binding and never a re-export", () => {
  const snapshot = town + "/src/stage-snapshot.ts";
  const legacy = 'import { getTownScene, worldPointToLayout } from "@coqui/town-scenes";';
  passes("boundaries", inputs([snapshot, legacy + "\nworldPointToLayout(a, b); worldPointToLayout(c, d);"]), withTown);
  for (const extra of [
    'import { worldPointToLayout as again } from "@coqui/town-scenes";',
    'import * as scenes from "@coqui/town-scenes"; scenes.worldPointToLayout(a, b);',
    'const { worldPointToLayout: w } = await import("@coqui/town-scenes");',
  ]) fails("boundaries", inputs([snapshot, legacy + "\n" + extra]), snapshot, "spatial", 2, withTown);
  for (const extra of [
    'export { worldPointToLayout as project } from "@coqui/town-scenes";',
    'export { worldPointToLayout } from "@coqui/town-scenes";',
    'export * from "@coqui/town-scenes";',
    'export * as scenes from "@coqui/town-scenes";',
    "export { worldPointToLayout as project };",
    "export default worldPointToLayout;",
    "export const project = worldPointToLayout;",
  ]) fails("boundaries", inputs([snapshot, legacy + "\n" + extra]), snapshot, "spatial", 2, withTown);
  fails("boundaries", inputs([snapshot, 'export { worldPointToLayout };\n' + legacy]), snapshot, "spatial", 1,
    withTown);
});

test("namespace access, destructuring and dynamic import callbacks cannot reach helpers", () => {
  for (const file of [featureFile, coreFile]) {
    for (const code of [
      'import * as stage from "@coqui/town-stage"; stage["layoutPointToWorld"](a, b);',
      'import * as stage from "@coqui/town-stage"; stage[`vec${3}`](1, 2, 3);',
      'import * as stage from "@coqui/town-stage"; const name = "vec3"; stage[name](a, b, c);',
      'import * as stage from "@coqui/town-stage"; const { layoutPointToWorld: w } = stage;',
      'import * as stage from "@coqui/town-stage"; const alias = stage; alias.vec3(a, b, c);',
      'import * as stage from "@coqui/town-stage"; const { ...rest } = stage; rest.box3(a, b);',
      'stage.vec3(a, b, c); import * as stage from "@coqui/town-stage";',
      'import stage = require("@coqui/town-stage"); stage["box3"](a, b);',
      'const { layoutPointToWorld } = await import("@coqui/town-stage");',
      'const { "layoutPointToWorld": w } = await import("@coqui/town-stage");',
      'import("@coqui/town-stage").then(({ layoutPointToWorld }) => layoutPointToWorld(a, b));',
      'import("@coqui/town-scenes").then(function ({ worldPointToLayout: w }) { return w; });',
      'import("@coqui/town-stage").then((stage) => stage.vec3(a, b, c));',
      '(await import("@coqui/town-stage"))["box3"](a, b);',
    ]) fails("boundaries", inputs([file, code]), file, "spatial");
  }
  passes("boundaries", inputs([featureFile, 'import * as scenes from "@coqui/town-scenes";' +
    'const { getTownScene } = scenes; scenes["getTownScene"]("porch");' +
    'import("@coqui/town-scenes").then(({ getTownScene: get }) => get("porch"));']));
});

test("package #imports and dependency aliases of the stage are checked like the real names", () => {
  const pkg = root.words + "/package.json";
  const entry = [root.words + "/src/index.ts", "export {};"];
  const withManifest = (fields, file, code) =>
    inputs(entry, [pkg, manifest({ exports: "./src/index.ts", ...fields })], [file, code]);
  const stageImports = { imports: { "#stage": "@coqui/town-stage", "#scenes/*": "@coqui/town-scenes" } };
  for (const code of [
    'export { layoutPointToWorld } from "#stage";',
    'import { layoutPointToWorld } from "#stage";',
    'import * as stage from "#stage"; stage.vec3(a, b, c);',
    'const { vec3 } = await import("#stage");',
    'import { worldPointToLayout } from "#scenes/any";',
  ]) fails("boundaries", withManifest(stageImports, featureFile, code), featureFile, "spatial");
  passes("boundaries", withManifest(stageImports, featureFile, 'import type { TownStage } from "#stage";'));
  const stageAlias = { dependencies: { stage: "workspace:@coqui/town-stage@*" } };
  fails("boundaries", withManifest(stageAlias, featureFile, 'import { vec3 } from "stage";'), featureFile, "spatial");
});

test("aliased three dependencies are rejected in shipped src and allowed in tests", () => {
  const pkg = root.words + "/package.json";
  const entry = [root.words + "/src/index.ts", "export {};"];
  const code = 'import * as T from "renderer";';
  for (const devDependencies of [{ renderer: "npm:three@0.187.0" }, { renderer: "npm:@types/three@0.187.0" }]) {
    const files = (file, text = code) =>
      inputs(entry, [pkg, manifest({ exports: "./src/index.ts", devDependencies })], [file, text]);
    fails("boundaries", files(featureFile), featureFile, "three");
    fails("boundaries", files(featureFile, 'import "renderer/addons/controls/OrbitControls.js";'), featureFile, "three");
    passes("boundaries", files(root.words + "/test/stage.test.ts"));
    passes("boundaries", files(root.words + "/dev/preview.ts"));
    passes("boundaries", files(root.words + "/src/screen.spec.ts"));
  }
  const rootPkg = ["package.json", JSON.stringify({ name: "coqui-next", private: true,
    devDependencies: { renderer: "npm:three@0.187.0" } })];
  fails("boundaries", inputs(rootPkg, [coreFile, code]), coreFile, "three");
  passes("boundaries", inputs(rootPkg, [root.words + "/test/stage.test.ts", code], [stageFile, code]));
  const aliased = (file) => inputs(entry, [pkg, manifest({ exports: "./src/index.ts",
    devDependencies: { renderer: "npm:three@0.187.0" }, imports: { "#gl": "renderer" } })], [file, 'import "#gl";']);
  fails("boundaries", aliased(featureFile), featureFile, "three");
  passes("boundaries", aliased(root.words + "/test/stage.test.ts"));
});

test("ratchet helper allowance applies only to named import specifiers (never namespace re-exports)", () => {
  const snapshot = town + "/src/stage-snapshot.ts";
  const sibling = town + "/src/sibling.ts";
  for (const [code, line] of [
    ['import * as scenes from "@coqui/town-scenes";\nexport const worldPointToLayout = scenes.worldPointToLayout;', 2],
    ['import * as scenes from "@coqui/town-scenes";\nexport const project = scenes["worldPointToLayout"];', 2],
    ['const { worldPointToLayout } = await import("@coqui/town-scenes");\nexport { worldPointToLayout };', 1],
  ]) {
    fails("boundaries", inputs([snapshot, code], [sibling, 'import { worldPointToLayout } from "./stage-snapshot.ts";']),
      snapshot, "spatial", line, withTown);
  }
});

test("destructuring assignments, awaited import variables, suffixed #imports and scoped callbacks", () => {
  for (const file of [featureFile, coreFile]) {
    for (const code of [
      'import * as scenes from "@coqui/town-scenes"; let w; ({ worldPointToLayout: w } = scenes);',
      'import * as scenes from "@coqui/town-scenes"; let worldPointToLayout; ({ worldPointToLayout } = scenes);',
      'const pending = import("@coqui/town-scenes"); const { worldPointToLayout: w } = await pending;',
      'const pending = import("@coqui/town-scenes"); pending.then(({ worldPointToLayout: w }) => w);',
    ]) fails("boundaries", inputs([file, code]), file, "spatial");
  }
  // Suffixed #imports mappings (TypeScript literal keys with ?suffix)
  const pkg = root.words + "/package.json";
  const entry = [root.words + "/src/index.ts", "export {};"];
  const withManifest = (fields, file, code) =>
    inputs(entry, [pkg, manifest({ exports: "./src/index.ts", ...fields })], [file, code]);
  fails("boundaries", withManifest({ imports: { "#scene?alt": "@coqui/town-scenes" } }, featureFile,
    'export { worldPointToLayout } from "#scene?alt";'), featureFile, "spatial");
  fails("boundaries", withManifest({
    devDependencies: { renderer: "npm:three@0.187.0" },
    imports: { "#render?alt": "renderer" },
  }, featureFile, 'import "#render?alt";'), featureFile, "three");
  // Symbolic destructuring export and unrelated sibling variables with same name as .then param pass
  passes("boundaries", inputs([featureFile,
    'import * as scenes from "@coqui/town-scenes";\nexport const { getTownScene } = scenes;\n' +
    'import("@coqui/town-scenes").then((m) => m.getTownScene("porch"));\n' +
    'export function pick(m: Record<string, string>, id: string) { return m[id]; }']));
  fails("boundaries", inputs([featureFile,
    'import * as scenes from "@coqui/town-scenes";\nexport const { worldPointToLayout } = scenes;']),
    featureFile, "spatial", 2);
});

test("default dynamic-import exports, namespace spreads and lexical shadowing", () => {
  const loader = town + "/src/scene-loader.ts";
  const sibling = town + "/src/sibling.ts";
  const consumer = 'import scenes from "./scene-loader.ts"; export const project = scenes.worldPointToLayout;';
  for (const [code, line] of [
    ['export default await import("@coqui/town-scenes");', 1],
    ['const pending = import("@coqui/town-scenes");\nexport default await pending;', 2],
    ['import * as townScenes from "@coqui/town-scenes";\nexport default { ...townScenes };', 2],
  ]) {
    fails("boundaries", inputs([loader, code], [sibling, consumer]), loader, "spatial", line, withTown);
    fails("boundaries", inputs([featureFile, code]), featureFile, "spatial", line);
    fails("boundaries", inputs([coreFile, code]), coreFile, "spatial", line);
  }
  const snapshot = town + "/src/stage-snapshot.ts";
  fails("boundaries", inputs([snapshot,
    'import * as townScenes from "@coqui/town-scenes";\nexport const { worldPointToLayout } = { ...townScenes };']),
    snapshot, "spatial", 2, withTown);
  passes("boundaries", inputs([featureFile,
    'import * as townScenes from "@coqui/town-scenes";\nexport const { getTownScene } = { ...townScenes };']));
  // Shadowing a top-level spatial namespace or aliasing inside a callback never breaks sibling code.
  passes("boundaries", inputs([featureFile,
    'import * as scenes from "@coqui/town-scenes";\n' +
    'export function pick(scenes: Record<string, string>, id: string) { return scenes[id]; }\n' +
    'import("@coqui/town-scenes").then((m) => { const local = m; return local.getTownScene("porch"); });\n' +
    'export function other(local: Record<string, string>, id: string) { return local[id]; }']));
  fails("boundaries", inputs([featureFile,
    'import("@coqui/town-scenes").then((m) => { const local = m; return local.worldPointToLayout; });']),
    featureFile, "spatial", 1);
});
