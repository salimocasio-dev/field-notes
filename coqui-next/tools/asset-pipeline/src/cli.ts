import { mkdirSync } from "node:fs";
import { parseArgs } from "node:util";
import { verifyPack } from "./archive.ts";
import { encodeManifest, expect, outsideRepo, repo, write } from "./io.ts";
import { modelLedgerPath, optimize, parseLedger } from "./models.ts";
import { check, generate, stage } from "./pipeline.ts";

const [command, ...args] = process.argv.slice(2);
const options = {
  gltfpack: { type: "string" },
  originals: { type: "string" },
  spike: { type: "string" },
  models: { type: "string" },
  stage: { type: "string" },
  archive: { type: "string" },
  artifact: { type: "string" },
  file: { type: "string" },
  sha256: { type: "string" },
} as const;
type Option = keyof typeof options;

function argumentsFor(...keys: Option[]) {
  const selected = Object.fromEntries(keys.map((key) => [key, options[key]]));
  return parseArgs({ args, options: selected }).values;
}

function pathArg(value: string | undefined, option: Option): string {
  expect(value, `Expected --${option}`);
  return outsideRepo(value);
}

async function run() {
  switch (command) {
    case "optimize": {
      const { gltfpack, originals, spike, models } = argumentsFor("gltfpack", "originals", "spike", "models");
      const out = pathArg(models, "models");
      const result = optimize(pathArg(gltfpack, "gltfpack"), pathArg(originals, "originals"), pathArg(spike, "spike"));
      const ledger = encodeManifest(result.ledger, ["models"]);
      parseLedger(ledger);
      mkdirSync(out);
      for (const [id, bytes] of result.binaries) write(out, `${id}.glb`, bytes);
      write(repo, modelLedgerPath, ledger);
      console.log(`Optimized ${String(result.binaries.size)} private models with measured provenance`);
      break;
    }
    case "generate": {
      const { models, archive } = argumentsFor("models", "archive");
      const output = await generate(pathArg(models, "models"), archive === undefined ? undefined : outsideRepo(archive));
      console.log(`Generated SPDX, offline notices and starter receipt from ${String(output.starter.entries)} entries (${String(output.starter.measured.compressedBytes)} compressed bytes)`);
      break;
    }
    case "stage": {
      const values = argumentsFor("models", "stage");
      const count = stage(pathArg(values["models"], "models"), pathArg(values["stage"], "stage"));
      console.log(`Staged ${String(count)} byte-verified starter files`);
      break;
    }
    case "check": {
      const values = argumentsFor("models", "stage", "artifact");
      const input: { modelsDir?: string; stageDir?: string; artifactPath?: string } = {};
      if (values["models"] !== undefined) input.modelsDir = outsideRepo(values["models"]);
      if (values["stage"] !== undefined) input.stageDir = outsideRepo(values["stage"]);
      if (values["artifact"] !== undefined) input.artifactPath = values["artifact"];
      const { current, verified, artifact } = await check(input);
      console.log(`Coquí starter: ${String(current.modelCount)} pinned models, ${String(current.rooms.length)} rooms, ${String(Object.keys(current.dayOneAudio.recorded).length)} recorded clips, ${String(current.starter.measured.compressedBytes)} compressed bytes in the pinned measurement`);
      if (verified) console.log(`Verified private bytes and measured ${String(verified.compressedBytes)} compressed bytes (SHA-256 ${verified.sha256})`);
      if (artifact !== undefined) console.log(`Compressed release artifact: ${String(artifact)} bytes`);
      break;
    }
    case "verify-pack": {
      const { file, sha256 } = argumentsFor("file", "sha256");
      expect(file && sha256, "Expected --file and an independently trusted --sha256");
      await verifyPack(file, sha256);
      console.log("Optional media pack SHA-256 matches the trusted digest");
      break;
    }
    default:
      throw new Error("Usage: cli.ts optimize | generate | stage | check | verify-pack");
  }
}

try {
  await run();
} catch (error) {
  process.exitCode = 1;
  for (let cause: unknown = error; cause !== undefined;) {
    console.error(cause instanceof Error ? cause.message : cause);
    cause = cause instanceof Error ? cause.cause : undefined;
  }
}
