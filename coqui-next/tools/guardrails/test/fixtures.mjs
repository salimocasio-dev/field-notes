import assert from "node:assert/strict";
import { runCheck } from "../checks.mjs";

export const root = {
  words: "packages/features/words",
  video: "packages/features/video",
  core: "packages/core/content",
  stage: "packages/rendering/town-stage",
  ui: "packages/core/ui",
  app: "apps/coqui",
  service: "services/caption-proxy",
  tools: "tools/guardrails",
};

export const lanes = {
  workspaces: {
    next: {
      root: "coqui-next/",
      package_kind: "ts_package",
      package_roots: [
        "coqui-next/packages/features/*", "coqui-next/packages/core/*",
        "coqui-next/packages/rendering/*", "coqui-next/apps/coqui",
        "coqui-next/services/*", "coqui-next/tools/*",
      ],
    },
  },
  lanes: Object.fromEntries(Object.entries(root).map(([name, dir]) =>
    [name, { kind: "ts_package", paths: [`coqui-next/${dir}/**`] }])),
};

export const inputs = (...entries) => new Map(entries);

export function passes(check, files, metadata = lanes) {
  assert.deepEqual(runCheck(check, files, metadata), []);
}

export function fails(check, files, file, rule, line = 1, metadata = lanes) {
  const diagnostics = runCheck(check, files, metadata);
  assert.ok(diagnostics.some((entry) => entry.file === file && entry.line === line
    && entry.rule === check + "." + rule), JSON.stringify(diagnostics));
}
