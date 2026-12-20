import { execFileSync } from "node:child_process";
import { lstatSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { isAbsolute, join, relative, sep } from "node:path";
import { inspectInput, inspectModel, inspectWorkshopRig, maxTextureEdge } from "./glb.ts";
import { digest, encode, expect, fingerprint, integer, isMissing, json, list, object, outsideRepo, string, write } from "./io.ts";
import { optimizerRelease, verifyOptimizer, verifyPreserved } from "./models.ts";

const loaderReport = "checks/next-integration/loader-check.json";
const houseFlags = ["-noq", "-tw", "-tl", String(maxTextureEdge), "-tj", "1", "-kn", "-km", "-ke", "-kv", "-c", "-ce", "ext", "-af", "0", "-ac"];

type Source = readonly [
  id: string, key: string, file: string,
  kind: "actor" | "motion-reference", mode: "optimize" | "passthrough",
];

export const houseSources = [
  ["house_body_child", "bodies/body_child", "output/bodies/body_child.glb", "actor", "optimize"],
  ["house_body_kid_dress", "bodies/body_kid_dress", "output/bodies/body_kid_dress.glb", "actor", "optimize"],
  ["house_body_kid_hoodie", "bodies/body_kid_hoodie", "output/bodies/body_kid_hoodie.glb", "actor", "optimize"],
  ["house_body_kid_overalls", "bodies/body_kid_overalls", "output/bodies/body_kid_overalls.glb", "actor", "optimize"],
  ["house_body_toddler", "bodies/body_toddler", "output/bodies/body_toddler.glb", "actor", "optimize"],
  ["house_abuela", "characters/abuela", "output/characters/abuela.glb", "actor", "optimize"],
  ["house_abuelo", "characters/abuelo", "output/characters/abuelo.glb", "actor", "optimize"],
  ["house_mami", "outfits/mama", "output/outfits/mama.glb", "actor", "optimize"],
  ["house_papi", "outfits/papa", "output/outfits/papa.glb", "actor", "optimize"],
  ["house_sofia", "outfits/hermana", "output/outfits/hermana.glb", "actor", "optimize"],
  ["house_cat", "animals/ani_cat", "animals/output/runtime/ani_cat.glb", "actor", "passthrough"],
  ["house_coqui", "animals/ani_coqui", "animals/output/runtime/ani_coqui.glb", "actor", "passthrough"],
  ["house_dog", "animals/ani_dog", "animals/output/runtime/ani_dog.glb", "actor", "passthrough"],
  ["house_drink_water", "actions/Drink water", "output/actions/Drink water.glb", "motion-reference", "optimize"],
  ["house_drink_juice", "actions/Drink juice", "output/actions/Drink juice.glb", "motion-reference", "optimize"],
  ["house_el_vaso_de_agua", "scenes/el-vaso-de-agua", "output/town/el-vaso-de-agua.glb", "motion-reference", "optimize"],
  ["house_para_papi", "scenes/para-papi", "output/town/para-papi.glb", "motion-reference", "optimize"],
] as const satisfies readonly Source[];

export function workshopFile(root: string, file: string): Buffer {
  // Workshop filenames include spaces. Only the fixed report and allowlisted files reach this read.
  const path = join(root, file);
  expect(lstatSync(path).isFile() && realpathSync(path) === path, `Expected a regular workshop file without symlinks: ${file}`);
  return readFileSync(path);
}

export function parseReport(bytes: Buffer) {
  const report = object(json(bytes), "loader check");
  const byKey = new Map<string, Record<string, unknown>>();
  const paths = new Set<string>();
  for (const value of list(report["inventory"], "loader check inventory")) {
    const row = object(value, "loader check row");
    const key = string(row["key"], "source key");
    const path = string(row["src"], "workshop source path");
    expect(path.split("/").every((part) => /^[\w. -]+$/.test(part) && part !== "." && part !== ".."), "Unsafe workshop source path");
    expect(!byKey.has(key) && !paths.has(path), `Duplicate workshop source entry: ${key}`);
    byKey.set(key, row);
    paths.add(path);
  }
  return byKey;
}

export function verifySource(row: Record<string, unknown>, key: string, bytes: Buffer, mode: Source[4]) {
  expect(row["ok"] === true, `Unverified workshop source: ${key}`);
  const format = string(row["format"], "loader format result");
  expect(mode !== "passthrough" || format === "pass", `Workshop runtime format did not pass: ${key}`);
  const source = fingerprint(bytes);
  const sha256 = string(row["sha256"], "workshop source SHA-256");
  expect(/^[a-f0-9]{64}$/.test(sha256) && sha256 === source.sha256 &&
    integer(row["bytes"], "workshop source size", 1) === source.bytes, `Workshop source fingerprint mismatch: ${key}`);
  const clips = list(row["sampled"], "sampled clips").map((value) => string(value, "clip name")).sort();
  expect(clips.length > 0 && new Set(clips).size === clips.length, `Missing or duplicate verified clips: ${key}`);
  return { clips, source };
}

interface HouseOptimizer {
  buildSha256: string;
  optimize: (input: Buffer) => Buffer;
}

export function houseOptimizer(gltfpack: string): HouseOptimizer {
  const executable = outsideRepo(gltfpack);
  const buildSha256 = verifyOptimizer(executable);
  return {
    buildSha256,
    optimize(input) {
      const scratch = mkdtempSync(join(outsideRepo(tmpdir()), "coqui-house-optimize-"));
      try {
        const source = join(scratch, "input.glb");
        const output = join(scratch, "output.glb");
        writeFileSync(source, input);
        execFileSync(executable, ["-i", source, "-o", output, ...houseFlags], { cwd: scratch, stdio: "pipe" });
        return readFileSync(output);
      } finally {
        rmSync(scratch, { recursive: true, force: true });
      }
    },
  };
}

export function prepareHouse(workshopRoot: string, dest: string, optimizer: HouseOptimizer) {
  const workshop = outsideRepo(workshopRoot);
  const output = outsideRepo(dest);
  const fromWorkshop = relative(workshop, output);
  expect(isAbsolute(fromWorkshop) || fromWorkshop === ".." || fromWorkshop.startsWith(`..${sep}`),
    "House staging must be outside the workshop");
  try {
    lstatSync(output);
    throw new Error("House staging destination must be a new directory");
  } catch (error) {
    if (!isMissing(error)) throw error;
  }

  const report = workshopFile(workshop, loaderReport);
  const byKey = parseReport(report);
  const inputs = houseSources.map(([id, key, file, kind, mode]) => {
    try {
      const row = byKey.get(key);
      expect(row?.["src"] === file, `Missing or unexpected workshop path: ${key}`);
      const bytes = workshopFile(workshop, file);
      const { clips, source } = verifySource(row, key, bytes, mode);
      const geometry = inspectInput(bytes);
      expect(geometry.joints.length > 0, "Expected skinned workshop asset");
      expect(encode(geometry.tracks.map((track) => track.name)).equals(encode(clips)), "Workshop clips disagree with the loader check");
      const rig = inspectWorkshopRig(bytes, mode === "optimize");
      if (id === "house_abuela") expect(rig.get("acc_glasses_round")?.mesh, "Abuela is missing her glasses mesh");
      return { id, key, file, kind, mode, bytes, source, geometry, rig };
    } catch (cause) {
      throw new Error(`Could not verify workshop source ${key}`, { cause });
    }
  });

  const prepared = inputs.map(({ id, key, file, kind, mode, bytes, source, geometry, rig }) => {
    try {
      const result = mode === "passthrough" ? bytes : optimizer.optimize(bytes);
      const runtime = inspectModel(result);
      if (mode === "optimize") {
        verifyPreserved(geometry, runtime);
        const bindings = inspectWorkshopRig(result, false);
        for (const [name, binding] of rig) {
          const after = bindings.get(name);
          expect(after?.parent === binding.parent, `Optimization changed node attachment: ${String(name)}`);
          expect(after.mesh?.skin === binding.mesh?.skin, `Optimization changed mesh skin binding: ${String(name)}`);
          expect(encode(after.mesh).equals(encode(binding.mesh)), `Optimization changed morph targets or default weights: ${String(name)}`);
        }
      }
      const path = `${kind === "actor" ? "actors" : "motion-references"}/${id}.glb`;
      const entry = {
        id, kind, mode,
        source: { key, file, ...source, triangles: geometry.triangles },
        output: { file: path, ...fingerprint(result), triangles: runtime.triangles, textures: runtime.textures },
        namedNodes: runtime.namedNodes.length,
        skins: runtime.joints.length,
        joints: runtime.joints.reduce((sum, joints) => sum + joints.length, 0),
        clips: runtime.tracks.map(({ name, targets }) => ({
          name, channels: targets.length, morphChannels: targets.filter((target) => target.endsWith(":weights")).length,
        })),
      };
      return { entry, result };
    } catch (cause) {
      throw new Error(`Could not prepare workshop source ${key}`, { cause });
    }
  });

  const assets = prepared.map(({ entry }) => entry);
  const inventory = {
    schemaVersion: 1,
    loaderCheck: { file: loaderReport, sha256: digest(report) },
    optimizer: { release: optimizerRelease, buildSha256: optimizer.buildSha256, flags: houseFlags },
    assets,
  };
  // The exclusive mkdir wins a race with any other process targeting the same destination.
  mkdirSync(output, { mode: 0o700 });
  try {
    for (const { entry, result } of prepared) write(output, entry.output.file, result);
    write(output, "inventory.json", encode(inventory));
  } catch (error) {
    rmSync(output, { recursive: true, force: true });
    throw error;
  }
  return inventory;
}
