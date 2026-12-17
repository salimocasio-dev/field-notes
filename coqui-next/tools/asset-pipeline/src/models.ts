import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { inspectInput, inspectModel } from "./glb.ts";
import type { Geometry } from "./glb.ts";
import { digest, encode, encodeManifest, expect, fingerprint, integer, json, list, manifestRoot, object, outsideRepo, parseFingerprint, read, string } from "./io.ts";
import type { Fingerprint } from "./io.ts";
import { extendedModels, models, mobile } from "./profile.ts";

export const modelLedgerPath = `${manifestRoot}model-provenance.json`;
export const optimizerRelease = "gltfpack 1.0";
const optimizerExecutables = new Set([
  "9df52b672380a0f630161e663a743ffb2077cb3d2371b6888912fc93a566a020", // macOS arm64
  "8480a4183df259ac52d24d4f294fc578b44fdbdb3885fa47216d89a76c9b3534", // macOS x64
  "256ab7f376c727714e2d6f4a60545ea32ce708d1b975b08144b5e53ba372ba0f", // Ubuntu x64
]);
const commonFlags = ["-c", "-ce", "ext", "-kn", "-km", "-ke", "-kv", "-vpf", "-ac", "-af", "0"];
type Model = typeof models[number];

function flags(model: Model): string[] {
  const simplify = model.id.startsWith("body_") ? [] : ["-si", "0.42", "-se", "0.025"];
  const webp = model.input === "original" ? ["-tw", "-tl", String(mobile.maxTextureEdge), "-tj", "1"] : [];
  return [...commonFlags, ...simplify, ...webp];
}

export interface ModelRow {
  id: string;
  original: Fingerprint;
  input: Fingerprint;
  inputTriangles: number;
  output: Fingerprint;
  triangles: number;
  textures: [number, number][];
  namedNodes: number;
  joints: number;
  animations: number;
}

function summary(geometry: ReturnType<typeof inspectModel>) {
  return {
    triangles: geometry.triangles,
    textures: geometry.textures,
    namedNodes: geometry.namedNodes.length,
    joints: geometry.joints.reduce((total, skin) => total + skin.length, 0),
    animations: geometry.tracks.length,
  };
}

export function verifyPreserved(before: Geometry, after: Geometry): void {
  const names = new Map<string, number>();
  for (const name of after.namedNodes) names.set(name, (names.get(name) ?? 0) + 1);
  for (const name of before.namedNodes) {
    const count = names.get(name) ?? 0;
    expect(count > 0, `Optimization dropped named node ${name}`);
    names.set(name, count - 1);
  }
  expect(JSON.stringify(before.joints) === JSON.stringify(after.joints), "Optimization changed skin joint names or order");
  expect(JSON.stringify(before.tracks) === JSON.stringify(after.tracks), "Optimization changed named animation channels");
  const extent = Math.max(...before.bounds.max.map((max, axis) => max - (before.bounds.min[axis] ?? max)));
  expect(extent > 0, "Model has zero extent");
  for (const side of ["min", "max"] as const) {
    expect(before.bounds[side].every((edge, axis) => Math.abs(edge - (after.bounds[side][axis] ?? Infinity)) / extent <= 0.03),
      "Optimization changed mesh extents by more than 3% of the largest axis");
  }
}

function settings() {
  return {
    release: optimizerRelease,
    commonFlags,
    simplification: { ratio: 0.42, error: 0.025, exclude: "body_*" },
    originalTextures: { codec: "WebP", maxEdge: mobile.maxTextureEdge, threads: 1 },
  };
}

export function verifyOptimizer(gltfpack: string): string {
  const optimizerBuildSha256 = digest(readFileSync(gltfpack));
  expect(optimizerExecutables.has(optimizerBuildSha256), "Unrecognized gltfpack 1.0 release executable SHA-256");
  expect(execFileSync(gltfpack, ["-v"], { encoding: "utf8" }).trim() === optimizerRelease,
    `Expected ${optimizerRelease}`);
  return optimizerBuildSha256;
}

export function optimize(gltfpack: string, originalRoot: string, spikeRoot: string) {
  const optimizerBuildSha256 = verifyOptimizer(gltfpack);
  const scratch = mkdtempSync(join(outsideRepo(tmpdir()), "coqui-optimize-"));
  const binaries = new Map<string, Buffer>();
  try {
    const optimizeModel = (model: Model): ModelRow => {
      try {
        const original = read(originalRoot, model.original);
        const input = model.input === "spike" ? read(spikeRoot, `${model.id}.glb`) : original;
        const before = inspectInput(input);
        const scratchIn = join(scratch, "input.glb");
        const scratchOut = join(scratch, "output.glb");
        writeFileSync(scratchIn, input);
        execFileSync(gltfpack, ["-i", scratchIn, "-o", scratchOut, ...flags(model)], { stdio: "pipe" });
        const output = readFileSync(scratchOut);
        rmSync(scratchOut);
        const after = inspectModel(output);
        verifyPreserved(before, after);
        binaries.set(model.id, output);
        return {
          id: model.id, original: fingerprint(original), input: fingerprint(input),
          inputTriangles: before.triangles, output: fingerprint(output), ...summary(after),
        };
      } catch (cause) {
        throw new Error(`Optimization failed for ${model.id}`, { cause });
      }
    };
    const ledger = { schemaVersion: 1, optimizer: settings(), optimizerBuildSha256,
      models: models.map(optimizeModel), extendedModels: extendedModels.map(optimizeModel) };
    return { ledger, binaries };
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}

function parseRows(value: unknown, expected: Model[]): ModelRow[] {
  const rows = list(value, "model rows");
  expect(rows.length === expected.length, "Incomplete model provenance");
  return expected.map((model, position) => {
    const row = object(rows[position], "model row");
    const id = string(row["id"], "model id");
    expect(id === model.id, `Expected model provenance for ${model.id}`);
    const original = parseFingerprint(row["original"], id);
    const input = parseFingerprint(row["input"], id);
    const output = parseFingerprint(row["output"], id);
    expect(model.input !== "original" || encode(original).equals(encode(input)), `Original/model source mismatch: ${id}`);
    const inputTriangles = integer(row["inputTriangles"], id, 1);
    const triangles = integer(row["triangles"], id, 1);
    const textures = list(row["textures"], id).map((value): [number, number] => {
      const size = list(value, id).map((edge) => integer(edge, id, 1));
      const [width, height] = size;
      expect(size.length === 2 && width && height && Math.max(width, height) <= mobile.maxTextureEdge, `Invalid texture dimensions: ${id}`);
      return [width, height];
    });
    expect(textures.length > 0 && triangles <= inputTriangles, `Invalid geometry or textures: ${id}`);
    const namedNodes = integer(row["namedNodes"], id);
    const joints = integer(row["joints"], id);
    const animations = integer(row["animations"], id);
    expect(!id.startsWith("body_") || (joints > 0 && animations > 0 && triangles === inputTriangles),
      `Body must retain its rig, animation and triangle count: ${id}`);
    return { id, original, input, inputTriangles, output, triangles, textures, namedNodes, joints, animations };
  });
}

export function parseLedger(bytes: Buffer) {
  const ledger = object(json(bytes), "model ledger");
  const { schemaVersion, optimizer, optimizerBuildSha256 } = ledger;
  expect(schemaVersion === 1 && encode(optimizer).equals(encode(settings())), "Model ledger has stale optimizer settings");
  expect(optimizerExecutables.has(string(optimizerBuildSha256, "optimizer build SHA-256")), "Model ledger has an unpinned optimizer executable");
  const starter = parseRows(ledger["models"], models);
  const extended = parseRows(ledger["extendedModels"], extendedModels);
  // Preserve M16's original serialized ledger digest independently of optional models.
  const starterLedger = encodeManifest({ schemaVersion, optimizer, optimizerBuildSha256, models: starter }, ["models"]);
  return { starter, extended, starterLedger };
}

export function checkModel(row: ModelRow, bytes: Buffer): void {
  const { triangles, textures, namedNodes, joints, animations } = row;
  expect(encode(fingerprint(bytes)).equals(encode(row.output)), `Model bytes disagree with provenance: ${row.id}`);
  expect(encode(summary(inspectModel(bytes))).equals(encode({ triangles, textures, namedNodes, joints, animations })),
    `Model geometry disagrees with provenance: ${row.id}`);
}
