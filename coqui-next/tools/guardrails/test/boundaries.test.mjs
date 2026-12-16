import assert from "node:assert/strict";
import { test } from "node:test";
import { runCheck } from "../checks.mjs";
import { fails, inputs, lanes, passes, root } from "./fixtures.mjs";

const tsFile = root.words + "/src/screen.tsx";
const tsconfig = root.words + "/tsconfig.json";
const appFile = root.app + "/src/main.ts";
const stageFile = root.stage + "/src/scene.ts";
const manifest = (name, fields = {}) => JSON.stringify({ name, ...fields });

test("lanes accepts registered roots and absent future packages", () => {
  passes("lanes", inputs(["package.json", manifest("coqui-next")],
    [root.service + "/package.json", manifest("@coqui/caption-proxy")]));
});
test("lanes rejects unowned and nested manifests", () => {
  const orphan = "services/shadow/package.json";
  const nested = root.service + "/src/shadow/package.json";
  fails("lanes", inputs([orphan, manifest("shadow")]), orphan, "owner");
  fails("lanes", inputs([nested, manifest("shadow")]), nested, "owner");
});
test("package source requires a registered lane even without a manifest", () => {
  const orphan = "packages/features/shadow/src/index.ts";
  const code = "export {};";
  passes("lanes", inputs([root.words + "/src/index.ts", code], ["eslint.config.mjs", code]));
  fails("lanes", inputs([orphan, code]), orphan, "owner");
  const [diagnostic] = runCheck("boundaries", inputs([orphan, code]), lanes);
  assert.deepEqual([diagnostic?.file, diagnostic?.line, diagnostic?.rule], [orphan, 1, "lanes.owner"]);
});
test("lanes rejects duplicate registrations, package names, and malformed manifests", () => {
  const duplicate = { ...lanes, lanes: { ...lanes.lanes, extra: lanes.lanes.words } };
  fails("lanes", inputs(), "tools/lanes.json", "metadata", 1, duplicate);
  const target = root.words + "/package.json";
  fails("lanes", inputs([target, manifest("coqui")], ["package.json", manifest("coqui")]), target, "name");
  fails("lanes", inputs([target, "{"]), target, "manifest");
});
test("public imports and intra-package relative references are allowed", () => {
  passes("boundaries", inputs(
    [tsFile, 'import type { Card } from "@coqui/ui"; export { action } from "./actions"; import.meta.glob("./cards/*.tsx");'],
    [appFile, 'export * from "@coqui/feature-video"; await import(`@coqui/feature-words`);'],
    [stageFile, 'import * as THREE from "three";'],
    [root.words + "/test/scene.test.ts", 'import { Screen } from "../src/screen";'],
  ));
});

const importCases = [
  ["blocks deep type imports", tsFile, 'type X = import("@coqui/ui/src/private").X;', "deep"],
  ["blocks deep side-effect imports", tsFile, 'import "@coqui/ui/src/private";', "deep"],
  ["blocks cross-feature re-exports", tsFile, 'export { x } from "@coqui/feature-video";', "layers"],
  ["blocks core importing app", root.core + "/src/test/import.ts", 'export * from "@coqui/app";', "layers"],
  ["blocks rendering importing features", stageFile, 'import "@coqui/feature-words";', "layers"],
  ["blocks relative crosses", tsFile, 'export * from "../../video/src/index";', "relative"],
  ["blocks relative workspace escapes", tsFile, 'import "../../../../../coqui/foo";', "relative"],
  ["blocks node_modules path", tsFile, 'import "../node_modules/thing";', "path"],
  ["blocks bare node_modules path", tsFile, 'import "dep/node_modules/thing";', "path"],
  ["blocks absolute paths", tsFile, 'import "/repo/video/src/index";', "path"],
  ["blocks Windows absolute paths", tsFile, 'import "C:/repo/video/src/index";', "path"],
  ["blocks file URLs", tsFile, 'import "file:///repo/video/src/index";', "path"],
  ["blocks R3F subpath", tsFile, 'import("react-three-fiber/internal");', "r3f"],
  ["blocks scoped R3F extras", stageFile, 'import "@react-three/drei";', "r3f"],
  ["blocks React from the Town stage", stageFile, 'import "react";', "town-stage"],
  ["blocks React subpaths from the Town stage", stageFile, 'import "react-dom/client";', "town-stage"],
  ["blocks React resource queries from the Town stage", stageFile, 'import "react?raw";', "town-stage"],
  ["blocks React subpaths with queries and fragments", stageFile, 'import "react-dom/client?raw#fragment";', "town-stage"],
  ["blocks computed module require paths", tsFile, 'module["require"]("@coqui/ui/internal");', "deep"],
  ["blocks TypeScript require references", tsFile, 'import words = require("@coqui/ui/src/internal");', "deep"],
  ["blocks non-static imports", tsFile, 'await import(spec);', "static"],
  ["blocks indirect require", tsFile, 'const load = module.require; load(spec);', "static"],
  ["blocks indirect import glob", tsFile, 'const select = import.meta.glob; select(pattern);', "static"],
  ["blocks computed loader names", tsFile, 'module[key]("./local");', "static"],
  ["blocks JSX in the vanilla stage", root.stage + "/src/scene.tsx", '<mesh />;', "town-stage"],
  ["blocks non-static require", tsFile, 'require(spec);', "static"],
  ["blocks non-static glob elements", tsFile, 'import.meta.glob(["./ok", ...spec]);', "static"],
  ["blocks cross-package glob patterns", tsFile, 'import.meta["glob"](["./safe/*", "../../*/src/index.ts"]);', "relative"],
  ["blocks globs that traverse after expansion", tsFile, 'import.meta.glob("./**/../../video/src/index.ts");', "relative"],
  ["checks src/build", root.words + "/src/build/deep.ts", 'import "@coqui/ui/internal";', "deep"],
  ["checks dev tools", root.words + "/dev/boot.ts", 'await import(spec);', "static"],
  ["checks service test paths", root.service + "/test/dev.ts", 'import "../../foo/src/index";', "relative"],
  ["checks triple slash references", tsFile, '/// <reference path="../../video/src/index.ts" />', "relative"],
  ["rejects concatenated raw HTML keys", tsFile,
    '<div {...{["dangerously" + "SetInnerHTML"]: {["__" + "html"]: x}}} />;', "raw-html"],
  ["rejects template raw HTML keys", tsFile, 'const props = {[`__${"html"}`]: value};', "raw-html"],
];
for (const [name, file, code, rule] of importCases)
  test(name, () => fails("boundaries", inputs([file, code]), file, rule));

test("Vite globs resolve from the importer and allow static options that preserve that base", () => {
  passes("boundaries", inputs([tsFile,
    'import.meta.glob("./cards/*.tsx", { eager: true, import: "default", query: "?raw" });'],
  [stageFile, 'import "three?raw";']));
  for (const options of ['{ base: "../../video" }', '{ ["base"]: "../../video" }', 'options']) {
    fails("boundaries", inputs([tsFile, `import.meta.glob("./src/*.ts", ${options});`]), tsFile, "relative");
  }
});

test("Vite URL references and CSS imports stay inside their package", () => {
  const stylesheet = root.words + "/src/screen.css";
  passes("boundaries", inputs([tsFile, 'new URL("./tile.svg", import.meta.url);'],
    [stylesheet, '@import "./theme.css";']));
  fails("boundaries", inputs([tsFile, '\nnew URL("../../video/src/private.ts", import.meta.url);']),
    tsFile, "relative", 2);
  fails("boundaries", inputs([stylesheet, '\n@import "../../video/src/private.css";']),
    stylesheet, "relative", 2);
});

test("HTML module scripts use the owning package and source lines", () => {
  const page = root.app + "/index.html";
  const check = (markup) => inputs([page, markup]);
  const target = "../../packages/features/words/src/private.ts";
  fails("boundaries", check('<script type="module">\nimport "' + target + '";</script>'), page, "relative", 2);
  fails("boundaries", check('\n<script src="' + target + '" TYPE=module></script>'), page, "relative", 2);
  fails("boundaries", check('<script>import("@coqui/ui/src/private")</script>'), page, "deep");
  passes("boundaries", check('<script type="module" src="/src/main.tsx"></script>' +
    '<script type="module">import "@coqui/feature-words"</script>' +
    '<script type="application/json">{"sample":"import bad"}</script>'));
});

test("real package outputs and native hosts are ignored", () => {
  const code = 'import "@coqui/feature-video/private";';
  passes("boundaries", inputs([root.words + "/build/main.ts", code], [root.app + "/android/main.ts", code],
    [root.service + "/dist/main.js", code], [root.stage + "/node_modules/private/main.js", code]));
});

test("TypeScript paths permit local mappings and block package escapes", () => {
  const code = 'export * from "#words";';
  passes("boundaries", inputs([tsFile, code],
    [tsconfig, '{"compilerOptions":{"paths":{"#words":["./src/word"]}}}']));
  fails("boundaries", inputs([tsFile, code], [tsconfig,
    '{"compilerOptions":{"paths":{"#words":["../video/src/private"]}}}']), tsconfig, "alias");
});
test("inherited TypeScript paths and baseUrl cannot bypass the package", () => {
  const inherited = root.words + "/config/local.json";
  fails("boundaries", inputs([tsFile, 'export * from "secret";'], [tsconfig, '{"extends":"./config/local"}'],
    [inherited, '{"compilerOptions":{"baseUrl":"../../video/src"}}']), tsconfig, "alias");
  fails("boundaries", inputs([tsFile, 'export * from "#words";'], [tsconfig, '{"extends":"./config/local"}'],
    [inherited, '{"compilerOptions":{"paths":{"#words":["../../video/src/private"]}}}']), tsconfig, "alias");
});
test("root baseUrl cannot create a disguised workspace import", () => {
  fails("boundaries", inputs(
    ["tsconfig.base.json", '{"compilerOptions":{"baseUrl":"."}}'],
    [tsconfig, '{"extends":"../../../tsconfig.base.json"}'],
    [tsFile, 'export * from "packages/features/video/src/private";'],
    [root.video + "/src/private.ts", 'export const video = "private";'],
  ), tsconfig, "alias");
});

test("public library exports resolve only to src/index.ts", () => {
  const pkg = root.core + "/package.json";
  const entry = [root.core + "/src/index.ts", "export {};"];
  passes("boundaries", inputs(entry, [pkg, manifest("@coqui/content", { exports: { ".": "./src/index.ts" } })]));
  for (const fields of [
    { exports: { ".": "./src/index.ts", "./other": "./src/other.ts" } },
    { exports: { ".": { types: "./src/private.ts", default: "./src/index.ts" } } },
    { exports: "./src/index.ts", main: "./src/private.ts" },
    {},
  ]) fails("boundaries", inputs(entry, [pkg, manifest("@coqui/content", fields)]), pkg, "exports");
  fails("boundaries", inputs([pkg, manifest("@coqui/content", { exports: "./src/index.ts" })]), pkg, "exports");
});

test("package import mappings and dependency aliases must respect layers", () => {
  const pkg = root.stage + "/package.json";
  const mods = (extra) => inputs(
    [root.stage + "/src/index.ts", "export {};"], [pkg, manifest("@coqui/town-stage", {
      exports: "./src/index.ts", ...extra,
    })], [stageFile, 'import "#local";'],
  );
  passes("boundaries", mods({ imports: { "#local": "./src/index.ts" }, dependencies: { three: "1.0.0" } }));
  fails("boundaries", mods({ imports: { "#local": "../trap" } }), pkg, "alias");
  fails("boundaries", mods({ imports: { "#local": "@coqui/feature-video" } }), pkg, "layers");
  fails("boundaries", mods({ devDependencies: { react: "1.0.0" } }), pkg, "town-stage");
  fails("boundaries", mods({ devDependencies: { "@types/react": "1.0.0" } }), pkg, "town-stage");
  fails("boundaries", mods({ dependencies: { disguised: "npm:react-dom@1.0.0" } }), pkg, "town-stage");
  fails("boundaries", mods({ dependencies: { disguised: "workspace:@coqui/feature-words@*" } }), pkg, "layers");
  fails("boundaries", mods({ dependencies: { disguised: "file:../../core/ui" } }), pkg, "dependency");
});
