import assert from "node:assert/strict";
import { Buffer } from "node:buffer";
import console from "node:console";
import process from "node:process";
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { posix } from "node:path";
import { pathToFileURL, URL } from "node:url";

import { baseline, repo } from "./baseline.mjs";

const inventoryFile = new URL("../fixtures/v1/inventory.json", import.meta.url);
const dart = /^coqui\/(?:app|packages\/(?:core|features)\/[^/]+)\/lib\/.*\.dart$/;
const pubspec = /^coqui\/(?:app|packages\/(?:core|features)\/[^/]+|tool\/prueba_telefono)\/pubspec\.yaml$/;

function git(...args) {
  return execFileSync("git", args, { cwd: repo, encoding: "utf8" });
}

function categories(path) {
  return [
    ...dart.test(path) ? ["productionDart"] : [],
    .../\.(swift|kt|kts)$/.test(path) ? ["nativeCode"] : [],
    ...path.startsWith("coqui/tool/prueba_telefono/") ? ["phoneProbe"] : [],
    ...path.includes("/assets/") ? ["assets"] : [],
    ...path.includes("/fonts/") || /\.(ttf|otf|woff2?)$/i.test(path) ? ["fonts"] : [],
    .../\/(?:android|ios|macos)\/.*\/(?:res|resources|[^/]+\.xcassets|[^/]+\.lproj)\//i.test(path)
      ? ["nativeResources"] : [],
    .../^coqui\/(?:app|packages\/(?:core|features)\/[^/]+|tool\/prueba_telefono)\/web\//.test(path)
      ? ["web"] : [],
    ...pubspec.test(path) ? ["pubspec"] : [],
  ];
}

// Pubspecs at the pin use block lists for assets and font families. Reject
// unsupported entries so declaration syntax changes cannot silently drop files.
function declarations(path, blob, files) {
  const entries = [];
  let inFlutter = false;
  let section;
  let family;
  let font;
  for (const line of git("cat-file", "blob", blob).split(/\r?\n/)) {
    if (/^\s*(?:#|$)/.test(line)) continue;
    if (/^\S/.test(line)) {
      inFlutter = /^flutter:\s*(?:#.*)?$/.test(line);
      section = undefined;
    } else if (inFlutter && /^ {2}\S/.test(line)) {
      const header = /^ {2}(assets|fonts):\s*(?:#.*)?$/.exec(line);
      section = header?.[1];
      if (!header) assert(!/^ {2}(assets|fonts):/.test(line), `Unsupported declaration in ${path}: ${line}`);
    } else if (section === "assets") {
      const asset = /^ {4}- ([^ #]+)\s*(?:#.*)?$/.exec(line)?.[1];
      assert(asset, `Unsupported asset entry in ${path}: ${line}`);
      entries.push({ kind: "asset", declared: asset });
    } else if (section === "fonts") {
      const familyName = /^ {4}- family: (.+)$/.exec(line)?.[1];
      const declared = /^ {8}- asset: (\S+)$/.exec(line)?.[1];
      const attribute = /^ {10}(weight|style): (\S+)$/.exec(line);
      if (familyName) {
        family = familyName;
        font = undefined;
      } else if (declared && family) {
        font = { kind: "font", family, declared };
        entries.push(font);
      } else if (attribute && font) {
        font[attribute[1]] = attribute[1] === "weight" ? Number(attribute[2]) : attribute[2];
      } else {
        assert(line === "      fonts:" && family, `Unsupported font entry in ${path}: ${line}`);
      }
    }
  }
  return entries.map((entry) => {
    const target = posix.join(posix.dirname(path), entry.declared);
    const matches = entry.declared.endsWith("/")
      ? [...files.keys()].filter((file) => file.startsWith(target))
      : files.has(target) ? [target] : [];
    assert(matches.length > 0, `${path} declares ${entry.declared} with no tracked files`);
    return { pubspec: path, ...entry, paths: matches };
  });
}

export function generateInventory() {
  const files = new Map();
  for (const row of git("ls-tree", "-rz", baseline, "--", "coqui").split("\0").filter(Boolean)) {
    const match = /^\d+ blob ([a-f0-9]{40})\t(.+)$/.exec(row);
    assert(match, `Unexpected Git tree row: ${row}`);
    const [, blob, path] = match;
    files.set(path, { path, blob, categories: categories(path) });
  }
  // Git emits tree order. Use byte order on full paths, including declaration matches.
  const sorted = new Map([...files].sort(([a], [b]) => Buffer.from(a).compare(Buffer.from(b))));
  const declarationsByPath = [...sorted.values()]
    .filter((file) => pubspec.test(file.path))
    .flatMap(({ path, blob }) => declarations(path, blob, sorted));
  for (const { kind, paths } of declarationsByPath) {
    for (const path of paths) {
      const labels = sorted.get(path).categories;
      const category = kind === "font" ? "fonts" : "assets";
      if (!labels.includes(category)) labels.push(category);
    }
  }
  const included = [...sorted.values()].filter((file) => file.categories.length > 0);
  const counts = {};
  for (const { categories: labels } of included) {
    for (const label of labels) counts[label] = (counts[label] ?? 0) + 1;
  }
  assert.equal(counts.productionDart, 595, "Pinned production Dart count");
  return { version: 1, baseline, counts, files: included, declarations: declarationsByPath };
}

function inventoryText(inventory) {
  const { files, declarations, ...metadata } = inventory;
  const rows = (values) => values.map((value) => `    ${JSON.stringify(value)}`).join(",\n");
  return `${JSON.stringify(metadata, null, 2).slice(0, -2)},\n` +
    `  "files": [\n${rows(files)}\n  ],\n` +
    `  "declarations": [\n${rows(declarations)}\n  ]\n}\n`;
}

export function verifyInventory() {
  const inventory = generateInventory();
  const actual = readFileSync(inventoryFile, "utf8");
  assert(actual === inventoryText(inventory), "Inventory differs from the pinned Git tree");
  return inventory;
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const [mode, ...extra] = process.argv.slice(2);
  assert(extra.length === 0 && (mode === undefined || mode === "--write"), "Usage: pnpm inventory [--write]");
  const inventory = mode === "--write" ? generateInventory() : verifyInventory();
  if (mode === "--write") writeFileSync(inventoryFile, inventoryText(inventory));
  console.log(`${inventory.files.length} paths, ${inventory.declarations.length} pubspec declarations`, inventory.counts);
}
