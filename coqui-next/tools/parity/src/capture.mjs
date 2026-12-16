import assert from "node:assert/strict";
import console from "node:console";
import process from "node:process";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, sep } from "node:path";
import { fileURLToPath, pathToFileURL, URL } from "node:url";

import { baseline, repo, timeZone } from "./baseline.mjs";
import { digestManifest, goldens, loadCapture, loadGoldens } from "./fixtures.mjs";

const [mode, ...extra] = process.argv.slice(2);
assert(extra.length === 0 && (mode === undefined || mode === "--write"), "Usage: pnpm capture [--write]");

const changes = execFileSync("git", [
  "diff", "--name-only", "--no-renames", baseline, "--", "coqui", "content/town",
  ":(exclude)coqui/pubspec.lock", ":(exclude)coqui/requests",
], { cwd: repo, encoding: "utf8" }).trim();
const extraSources = execFileSync("git", [
  "ls-files", "--others", "--exclude-standard", "--", "coqui/app/lib", "content/town",
  ":(glob)coqui/packages/core/*/lib/**", ":(glob)coqui/packages/features/*/lib/**",
], { cwd: repo, encoding: "utf8" }).trim();
assert(!changes && !extraSources,
  `Capture requires the pinned Flutter source tree. Differing files:\n${[changes, extraSources].filter(Boolean).join("\n")}`);

const app = new URL("coqui/app/", repo);
const flutter = spawnSync("flutter", ["--version", "--machine"], { cwd: app, encoding: "utf8" });
if (flutter.error) throw flutter.error;
assert.equal(flutter.status, 0, flutter.stderr);
const pinnedFlutter = readFileSync(new URL("coqui/.flutter-version", repo), "utf8").trim();
assert.equal(JSON.parse(flutter.stdout).frameworkVersion, pinnedFlutter, "Pinned Flutter version");

const scratch = mkdtempSync(join(tmpdir(), "coqui-parity-"));
try {
  const passes = [1, 2].map((run) => {
    const dir = join(scratch, String(run));
    mkdirSync(dir);
    const testFile = fileURLToPath(new URL("../capture/capture_test.dart", import.meta.url));
    const result = spawnSync("flutter", ["test", "--no-pub", "--reporter", "expanded", testFile], {
      cwd: app,
      env: { ...process.env, TZ: timeZone, COQUI_PARITY_CAPTURE_DIR: dir },
      stdio: "inherit",
    });
    if (result.error) throw result.error;
    assert.equal(result.status, 0, `Capture pass ${run} failed`);
    return loadCapture(pathToFileURL(dir + sep));
  });
  const [first, second] = passes;
  for (const [index, { fixture, bytes }] of first.entries()) {
    assert(bytes.equals(second[index].bytes), `Fresh captures differ for ${fixture.name}`);
    if (mode !== "--write") {
      const committed = readFileSync(new URL(`${fixture.name}.json`, goldens));
      assert(bytes.equals(committed), `Fresh capture differs from committed ${fixture.name}`);
    }
  }
  // Validate every output and compare both independent runs before writing.
  if (mode === "--write") {
    for (const { fixture, bytes } of first) {
      writeFileSync(new URL(`${fixture.name}.json`, goldens), bytes);
    }
    writeFileSync(new URL("digests.json", goldens), `${JSON.stringify(digestManifest(first), null, 2)}\n`);
  }
  loadGoldens();
  console.log(`${mode === "--write" ? "Wrote" : "Matched"} ${first.length} fixture files across both fresh captures.`);
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
