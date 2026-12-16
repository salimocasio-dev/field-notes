import { test } from "node:test";
import { fails, inputs, lanes, passes, root } from "./fixtures.mjs";

const testing = "packages/core/testing";
const source = root.words + "/src/screen.ts";
const wordsManifest = root.words + "/package.json";
const tsconfig = root.words + "/tsconfig.json";
const metadata = { ...lanes, lanes: {
  ...lanes.lanes,
  testing: { kind: "ts_package", paths: [`coqui-next/${testing}/**`] },
} };
const manifest = (name, fields = {}) => JSON.stringify({ name, ...fields });
const words = (fields) => [wordsManifest, manifest("@coqui/feature-words", {
  exports: "./src/index.ts", ...fields,
})];
const config = (options) => JSON.stringify({ compilerOptions: options });
const files = (...entries) => inputs(
  [testing + "/package.json", manifest("@coqui/testing", { exports: "./src/index.ts" })],
  [testing + "/src/index.ts", "export {};"],
  [root.words + "/src/index.ts", "export {};"],
  ...entries,
);
const allowed = (...entries) => passes("boundaries", files(...entries), metadata);
const rejected = (file, rule, ...entries) => fails("boundaries", files(...entries), file, rule, 1, metadata);

const sourceForms = [
  'import "@coqui/testing";',
  'await import(`@coqui/testing?raw#fragment`);',
  'require("@coqui/testing#fragment");',
  'module["require"]("@coqui/testing");',
  'import fake = require("@coqui/testing");',
  'export * from "@coqui/testing";',
  'export { makeHost } from "@coqui/testing";',
  'export type { TestHost } from "@coqui/testing";',
  'import type { TestHost } from "@coqui/testing";',
  'type Host = import("@coqui/testing").TestHost;',
  '/// <reference types="@coqui/testing" />',
];
for (const code of sourceForms) {
  test(`production rejects ${code}`, () => {
    rejected(source, "testing", [source, code]);
    allowed([root.words + "/test/host.ts", code]);
  });
}

test("the exception includes owner-relative test and dev directories and colocated tests", () => {
  const code = 'import "@coqui/testing?raw";';
  allowed(...[
    "test/host.mjs", "dev/example.ts", "src/host.test.ts", "src/host.spec.d.ts",
    root.words + "/test/helpers/host.ts", root.words + "/dev/launch.ts",
    root.words + "/src/host.test.tsx", root.words + "/src/host.spec.mts",
  ].map((file) => [file, code]));
});

test("other directories and filename markers do not qualify for the exception", () => {
  const code = 'import "@coqui/testing";';
  for (const local of ["src/test/host.ts", "src/dev/host.ts", "tests/host.ts", "devtools/host.ts",
    "__tests__/host.ts", "e2e/host.ts", "fixtures/host.ts", "scripts/host.ts", "host.config.ts",
    "host.dev.ts", "host.stories.ts", "host.testimony.ts", "host.speculative.ts", "test.ts", "dev.ts"]) {
    const file = root.words + "/" + local;
    rejected(file, "testing", [file, code]);
  }
  rejected("vite.config.ts", "testing", ["vite.config.ts", code]);
});

test("test and dev source still must respect deep, relative and layer boundaries", () => {
  const deep = root.words + "/test/deep.ts";
  const relative = root.words + "/dev/relative.ts";
  const layer = root.words + "/src/layer.spec.ts";
  rejected(deep, "deep", [deep, 'import "@coqui/testing/src/index?raw";']);
  rejected(relative, "relative", [relative, 'import "../../../core/testing/src/index";']);
  rejected(layer, "layers", [layer, 'import "@coqui/feature-video";']);
  allowed([source, 'const name = "@coqui/testing"; import "@coqui/testing-extra";']);
});

test("the testing rule applies to HTML module scripts and CSS import specifiers", () => {
  const page = root.app + "/index.html";
  const stylesheet = root.app + "/src/main.css";
  rejected(page, "testing", [page, '<script type="module" src="@coqui/testing"></script>']);
  rejected(stylesheet, "testing", [stylesheet, '@import "@coqui/testing?raw";']);
});

const depNames = {
  "@coqui/testing": "workspace:*",
  "test-npm": "npm:@coqui/testing@0.0.0",
  "test-workspace": "workspace:@coqui/testing@*",
};

for (const group of ["dependencies", "peerDependencies", "optionalDependencies"]) {
  test(`package and workspace manifests reject testing in ${group}`, () => {
    for (const [name, value] of Object.entries(depNames)) {
      const fields = { [group]: { [name]: value } };
      rejected(wordsManifest, "testing", words(fields));
      rejected("package.json", "testing", ["package.json", manifest("coqui-next", fields)]);
    }
  });
}

test("root and package devDependencies can declare testing, with aliases restricted at use", () => {
  const declarations = [
    words({ devDependencies: { "@coqui/testing": "workspace:*", "test-npm": depNames["test-npm"] } }),
    ["package.json", manifest("coqui-next", { devDependencies: depNames })],
  ];
  const dev = root.words + "/dev/launch.ts";
  allowed(...declarations, [dev, 'import "test-workspace"; import "test-npm";'],
    ["test/workspace.ts", 'import "test-workspace";']);
  rejected(source, "testing", declarations[0], [source, 'import "test-npm?raw#fragment";']);
  rejected(source, "testing", declarations[1], [source, 'export * from "test-workspace";']);
  rejected("script.ts", "testing", declarations[1], ["script.ts", 'require("test-npm");']);
  rejected(dev, "deep", ...declarations, [dev, 'import "test-workspace/private";']);
});

test("package imports check the selected mapping's conditional, wildcard and dependency alias targets", () => {
  const local = words({
    imports: {
      "#harness": { default: null, development: ["./src/index.ts", "@coqui/testing"] },
      "#npm": "test-npm",
      "#workspace": "test-workspace",
      "#literal?raw": "@coqui/testing",
      "#pkg/*": "@coqui/*",
      "#pkg/local": "./src/index.ts",
      "#pkg/local/*": "./src/*",
    },
    devDependencies: { "test-npm": depNames["test-npm"] },
  });
  const workspace = ["package.json", manifest("coqui-next", {
    imports: { "#test": "@coqui/testing" }, devDependencies: { "test-workspace": depNames["test-workspace"] },
  })];
  const dev = root.words + "/dev/launch.ts";
  allowed(local, workspace, [source, 'import "#pkg/local"; import "#pkg/local/more";'],
    [dev, 'import "#harness"; import "#npm"; import "#workspace"; import "#pkg/testing";'],
    ["dev/launch.ts", 'import "#test";']);
  for (const spec of ["#harness?raw#fragment", "#npm", "#workspace", "#pkg/testing#fragment", "#literal?raw"])
    rejected(source, "testing", local, workspace, [source, `import "${spec}";`]);
  rejected("workspace.ts", "testing", workspace, ["workspace.ts", 'import "#test";']);
  rejected(dev, "deep", local, [dev, 'import "#pkg/testing/src/fake";']);
  rejected(wordsManifest, "alias", words({ imports: { "#local": "../testing/src/index" } }));
});

test("inherited TypeScript paths identify testing targets after wildcard substitution", () => {
  const parent = root.words + "/config/aliases.json";
  const declaration = [tsconfig, '{"extends":"./config/aliases"}'];
  const inherited = [parent, config({ paths: {
    "#fake": ["../../../core/testing/src/index"],
    "fake#literal": ["../../../core/testing/src/index"],
    "lib-*": ["../../../core/*/src/index.ts"],
  } })];
  for (const spec of ["#fake?raw#fragment", "lib-testing#fragment", "fake#literal"]) {
    rejected(source, "testing", declaration, inherited, [source, `export * from "${spec}";`]);
  }
  rejected(tsconfig, "alias", declaration, inherited);
  const dev = root.words + "/dev/launch.ts";
  rejected(dev, "alias", declaration, inherited, [dev, 'import "lib-testing";']);
});

test("workspace TypeScript paths and baseUrl also identify the testing package", () => {
  const target = testing + "/src/index.ts";
  const local = ["tsconfig.json", config({ baseUrl: ".", paths: { fake: [target] } })];
  rejected("production.ts", "testing", local, ["production.ts", 'require("fake?raw");']);
  rejected("production.ts", "testing", local, ["production.ts", `import "${target}";`]);
  allowed([tsconfig, config({ paths: { "ok/*": ["src/*"] } })], [source, 'import "ok/local";']);
});
