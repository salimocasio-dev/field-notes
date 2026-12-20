import { mkdirSync } from "node:fs";
import { parseArgs } from "node:util";
import { verifyPack } from "./archive.ts";
import { buildHouse, checkHouse } from "./house-pack.ts";
import { houseOptimizer, prepareHouse } from "./house.ts";
import { encodeManifest, expect, outsideRepo, repo, write } from "./io.ts";
import { modelLedgerPath, optimize, parseLedger } from "./models.ts";
import { verifyAndroid, verifyIos } from "./native.ts";
import { checkSceneParity, verifyOfflineLoop } from "./offline.ts";
import { checkPackInventory, generatePacks, installMediaPack, mediaId, townPackId, trustedPacks, trustedTownPack } from "./packs.ts";
import { check, generate, stage } from "./pipeline.ts";
import { assemble, verifyRelease } from "./release.ts";
import { buildTownPack } from "./town-pack.ts";

const [command, ...args] = process.argv.slice(2);
const options = {
  gltfpack: { type: "string" },
  originals: { type: "string" },
  workshop: { type: "string" },
  spike: { type: "string" },
  models: { type: "string" },
  house: { type: "string" },
  stage: { type: "string" },
  archive: { type: "string" },
  artifact: { type: "string" },
  file: { type: "string" },
  sha256: { type: "string" },
  dest: { type: "string" },
  id: { type: "string" },
  bundletool: { type: "string" },
  dependencies: { type: "string" },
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
    case "check-house": {
      const { stage } = argumentsFor("stage");
      console.log(await checkHouse(pathArg(stage, "stage")));
      break;
    }
    case "generate-house":
    case "assemble-house": {
      const { models, workshop, gltfpack, dest } = argumentsFor("models", "workshop", "gltfpack", "dest");
      console.log(await buildHouse(pathArg(models, "models"), pathArg(workshop, "workshop"),
        pathArg(gltfpack, "gltfpack"), pathArg(dest, "dest"), command === "generate-house"));
      break;
    }
    case "prepare-house": {
      const { workshop, gltfpack, dest } = argumentsFor("workshop", "gltfpack", "dest");
      const root = pathArg(workshop, "workshop");
      const output = pathArg(dest, "dest");
      const { assets } = prepareHouse(root, output, houseOptimizer(pathArg(gltfpack, "gltfpack")));
      const bytes = assets.reduce((sum, asset) => sum + asset.output.bytes, 0);
      console.log(`Prepared ${String(assets.length)} verified Family House assets (${String(bytes)} GLB bytes)`);
      break;
    }
    case "optimize": {
      const { gltfpack, originals, spike, models } = argumentsFor("gltfpack", "originals", "spike", "models");
      const out = pathArg(models, "models");
      const result = optimize(pathArg(gltfpack, "gltfpack"), pathArg(originals, "originals"), pathArg(spike, "spike"));
      const ledger = encodeManifest(result.ledger, ["models", "extendedModels"]);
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
      const values = argumentsFor("models", "stage");
      const input: { modelsDir?: string; stageDir?: string } = {};
      if (values["models"] !== undefined) input.modelsDir = outsideRepo(values["models"]);
      if (values["stage"] !== undefined) input.stageDir = outsideRepo(values["stage"]);
      const { current, verified, budgets } = await check(input);
      await checkSceneParity();
      checkPackInventory();
      console.log(`Coquí starter: ${String(current.modelCount)} pinned models, ${String(current.rooms.length)} rooms, ${String(Object.keys(current.dayOneAudio.recorded).length)} recorded clips, ${String(current.starter.measured.compressedBytes)} compressed bytes in the pinned measurement`);
      if (verified) console.log(`Verified private bytes and measured ${String(verified.compressedBytes)} compressed bytes (SHA-256 ${verified.sha256})`);
      console.log(`Measured geometry for ${String(budgets.length)} active Town rooms, largest ${String(Math.max(...budgets.map(({ modelTriangles }) => modelTriangles)))} triangles including player and held prop`);
      break;
    }
    case "assemble": {
      const { models, dest } = argumentsFor("models", "dest");
      console.log(await assemble(pathArg(models, "models"), pathArg(dest, "dest")));
      break;
    }
    case "check-release": {
      const { stage } = argumentsFor("stage");
      const root = pathArg(stage, "stage");
      console.log({ ...verifyRelease(root), journeys: await verifyOfflineLoop(root) });
      break;
    }
    case "generate-packs": {
      const { models, dest } = argumentsFor("models", "dest");
      console.log(await generatePacks(pathArg(models, "models"), pathArg(dest, "dest")));
      break;
    }
    case "generate-town-workshop":
    case "assemble-town-workshop": {
      const { workshop, models, originals, house, gltfpack, dest } = argumentsFor("workshop", "models", "originals", "house", "gltfpack", "dest");
      console.log(await buildTownPack(pathArg(workshop, "workshop"), pathArg(models, "models"),
        pathArg(originals, "originals"), pathArg(house, "house"), pathArg(gltfpack, "gltfpack"),
        pathArg(dest, "dest"), command === "generate-town-workshop"));
      break;
    }
    case "install-pack": {
      const { id, file, dest } = argumentsFor("id", "file", "dest");
      const media = mediaId(id);
      const pin = media === townPackId ? trustedTownPack() : trustedPacks().entries.find((entry) => entry.id === media);
      expect(pin, `Missing trusted media pin: ${media}`);
      await installMediaPack(media, pathArg(file, "file"), pathArg(dest, "dest"), pin);
      console.log(`Installed verified optional media archive ${media}`);
      break;
    }
    case "verify-android": {
      const { stage, artifact, bundletool, dependencies } = argumentsFor("stage", "artifact", "bundletool", "dependencies");
      console.log(verifyAndroid(pathArg(stage, "stage"), pathArg(artifact, "artifact"), pathArg(bundletool, "bundletool"),
        pathArg(dependencies, "dependencies")));
      break;
    }
    case "verify-ios":
    case "verify-ios-simulator": {
      const { stage, artifact, dependencies } = argumentsFor("stage", "artifact", "dependencies");
      console.log(verifyIos(pathArg(stage, "stage"), pathArg(artifact, "artifact"), pathArg(dependencies, "dependencies"),
        command === "verify-ios-simulator"));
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
      throw new Error("Usage: cli.ts prepare-house | generate-house | assemble-house | check-house | optimize | generate | stage | check | assemble | check-release | generate-packs | generate-town-workshop | assemble-town-workshop | install-pack | verify-pack | verify-android | verify-ios | verify-ios-simulator");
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
