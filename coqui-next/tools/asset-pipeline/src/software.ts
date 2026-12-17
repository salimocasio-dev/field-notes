import { existsSync, readFileSync } from "node:fs";
import { dirname, isAbsolute, join, relative, sep } from "node:path";
import { digest, expect, json, object, read, releaseNoticeRoot, repo } from "./io.ts";
import type { Asset } from "./content.ts";
import type { Component } from "./licenses.ts";

const source = "coqui/packages/core/coqui_platform/assets/elevenlabs/";
export const workletPath = "assets/elevenlabs/libsamplerate.worklet.js";
export const workletNotice = "assets/elevenlabs/LICENSE";

const npmSoftware = [
  ["react", "react", "19.2.9", "MIT-React.txt", "da6d3703ed11cbe42bd212c725957c98da23cbff1998c05fa4b3d976d1a58e93"],
  ["react-dom", "react-dom", "19.2.9", "MIT-React.txt", "da6d3703ed11cbe42bd212c725957c98da23cbff1998c05fa4b3d976d1a58e93"],
  ["scheduler", "scheduler", "0.27.0", "MIT-React.txt", "da6d3703ed11cbe42bd212c725957c98da23cbff1998c05fa4b3d976d1a58e93"],
  ["vite", "vite", "8.4.2", "MIT-Vite.txt", "08e33b877348f46a921426e3defcc97d010e720a20e21ebf008ce5d655d1e7aa"],
  ["rolldown", "rolldown", "1.4.0", "MIT-Rolldown.txt", "23ecfff35a5a2e80d92142f75228912c3b1abc4b5a8337a821ff4397e2f9f734"],
  ["three", "three", "0.187.0", "MIT-three.txt", "8b378ebe60e2fe500158cb0ac71cb5e8b7d92953c2abcc63a0eb90499653b5bc"],
  ["@capacitor/core", "capacitor", "8.6.3", "MIT-capacitor.txt", "9c6ebf3e5ab832ba4d5af38f340978e1fedbfee6e3d23662dfdb8917a9d864dd"],
] as const;

export const runtimeComponents: Component[] = [
  { id: "coqui-app", name: "Coquí app and authored content", license: "NOASSERTION", scope: "Production web assets and release metadata" },
  { id: "libsamplerate-js", name: "@alexanderolsen/libsamplerate-js", version: "2.1.2", license: "MIT", scope: "Offline audio worklet" },
  { id: "libsamplerate", name: "libsamplerate", license: "BSD-2-Clause", scope: "Resampler embedded in the worklet" },
  ...npmSoftware.filter(([, id]) => id !== "three" && id !== "capacitor").map(([name, id, version]): Component =>
    ({ id, name, version, license: "MIT", scope: "Code emitted in the production Vite bundle" })),
];

export function workletAssets(): Asset[] {
  return [
    { path: workletPath, bytes: read(repo, source + "libsamplerate.worklet.js"), component: "libsamplerate-js" },
    { path: workletNotice, bytes: read(repo, source + "LICENSE"), component: "libsamplerate-js" },
  ];
}

export function runtimeNotices(): Asset[] {
  const rows = new Map(npmSoftware.filter(([, id]) => id !== "three" && id !== "capacitor")
    .map(([, id, , file, hash]) => [file, { id, hash }] as const));
  return [...rows].map(([file, { id, hash }]) => {
    const bytes = read(repo, releaseNoticeRoot + file);
    expect(digest(bytes) === hash, `Pinned runtime notice changed: ${file}`);
    return { path: "notices/" + file, bytes, component: file === "MIT-React.txt" ? "react" : id };
  });
}

export function bundledModules(paths: string[]): string[] {
  const result = new Set<string>();
  for (const id of paths) {
    const module = id.replace(/^\0/, "").split("?")[0] ?? "";
    expect(!module.endsWith(".development.js"), `Development software in the production bundle: ${module}`);
    if (module === "rolldown/runtime.js") { result.add("rolldown"); continue; }
    if (module === "vite/modulepreload-polyfill.js" || module === "vite/preload-helper.js") { result.add("vite"); continue; }
    if (module === "commonjsHelpers.js" || module === "commonjs-dynamic-modules") { result.add("rolldown"); continue; }
    const local = relative(repo, module);
    expect(isAbsolute(module) && !local.startsWith(".." + sep), `Uncredited Vite module: ${module}`);
    if (!module.includes(`${sep}node_modules${sep}`)) continue;
    let dir = dirname(module);
    while (!existsSync(join(dir, "package.json")) && dirname(dir) !== dir) dir = dirname(dir);
    const data = object(json(readFileSync(join(dir, "package.json"))), "runtime npm package");
    const pinned = npmSoftware.find(([name, , version]) => data["name"] === name && data["version"] === version);
    expect(pinned, `Uncredited Vite runtime dependency: ${String(data["name"])}@${String(data["version"])}`);
    const [, component, , file, sha256] = pinned;
    const license = read(dir, component === "vite" ? "LICENSE.md" : "LICENSE");
    expect(digest(license) === sha256, `Runtime dependency license mismatch: ${file}`);
    result.add(component);
    if (module.endsWith("/meshopt_decoder.module.js")) result.add("meshopt-decoder");
  }
  return [...result].sort();
}

export function softwareIndex(bundled: string[]): Asset {
  const links = npmSoftware.filter(([, id]) => bundled.includes(id)).map(([name, , version, file]) =>
    `- ${name} ${version} ([license](${file}))`);
  expect(["react", "react-dom", "scheduler", "three", "capacitor", "meshopt-decoder"].every((id) => bundled.includes(id)),
    "Expected React, scheduler, Capacitor and the 3D renderer and decoder in the app bundle");
  const bytes = Buffer.from([
    "# Coquí offline software notices", "",
    "The production JavaScript bundle contains the following software.", "",
    ...links,
    "- MeshoptDecoder ([MIT](MIT-meshopt-decoder.txt))",
    "- libsamplerate-js 2.1.2 and embedded libsamplerate ([MIT and BSD-2-Clause](../assets/elevenlabs/LICENSE))",
    "", "See the [asset notices](README.md) for the dictionary, fonts and Meshy models.",
    "See the [native notices](native-software.md) for the native host and its dependencies.",
    "The [optional media inventory](../packs/optional-media.json) identifies the extended model and Town recording archives. Each archive contains its own notices and SPDX inventory.", "",
  ].join("\n"));
  return { path: "notices/software.md", component: "coqui-app", bytes };
}
