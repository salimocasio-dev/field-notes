import console from "node:console";
import process from "node:process";
import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, URL } from "node:url";
import { checkNames, runCheck } from "./checks.mjs";
import { excluded } from "./workspace.mjs";

const workspace = fileURLToPath(new URL("../../", import.meta.url));
const lanesFile = fileURLToPath(new URL("../../../tools/lanes.json", import.meta.url));

const [name, ...extra] = process.argv.slice(2);
if (!checkNames.includes(name) || extra.length) {
  console.error(`cli.mjs:1 [guardrails.usage] Expected one check name (${checkNames.join(", ")}).`);
  process.exitCode = 2;
} else {
  const files = new Map();
  const directories = [];
  let current = "tools/lanes.json";
  try {
    const lanes = JSON.parse(readFileSync(lanesFile, "utf8"));
    function readTree(dir = "") {
      current = dir || ".";
      for (const entry of readdirSync(path.join(workspace, dir), { withFileTypes: true })) {
        const relative = dir ? dir + "/" + entry.name : entry.name;
        if (excluded(relative, name === "release")) continue;
        current = relative;
        if (entry.isDirectory()) {
          directories.push(relative);
          readTree(relative);
        } else if (entry.isSymbolicLink()) {
          throw new Error("Workspace source must not use symbolic links.");
        } else if (entry.isFile() && (/\.(?:[cm]?[jt]sx?|css|json|html)$/i.test(entry.name)
          || /(?:^|\.)env(?:\.|$)/.test(entry.name))) {
          files.set(relative, readFileSync(path.join(workspace, relative), "utf8"));
        }
      }
    }
    readTree();
    current = ".";
    const diagnostics = runCheck(name, files, lanes, directories);
    for (const { file, line, rule, message } of diagnostics)
      console.error(`${file}:${line} [${rule}] ${message}`);
    if (diagnostics.length) {
      console.error(`check:${name}: ${diagnostics.length} violation(s).`);
      process.exitCode = 1;
    } else {
      console.log(`check:${name}: passed (${files.size} workspace input files).`);
    }
  } catch {
    console.error(`${current}:1 [guardrails.input] Could not read or check the workspace input.`);
    process.exitCode = 2;
  }
}
