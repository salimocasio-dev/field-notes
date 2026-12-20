import { execFile } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { promisify } from "node:util";
import { runInNewContext } from "node:vm";
import { DataTexture, Mesh, SkinnedMesh, Texture } from "three";
import type { Object3D } from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/addons/libs/meshopt_decoder.module.js";
import { decodeTownBuffers, inspectInput, inspectModel, inspectTownModel, inspectWorkshopRig, maxTextureEdge, parseGlb, verifyTownSkinWeights } from "./glb.ts";
import { workshopFile } from "./house.ts";
import { digest, encode, expect, fingerprint, json, list, manifestRoot, object, read, repo, string } from "./io.ts";
import type { Fingerprint } from "./io.ts";
import { checkModel, modelLedgerPath, parseLedger, verifyOptimizer, verifyPreserved } from "./models.ts";
import { splitTownGlb } from "./town-catalog.ts";
import type { TownBlobs } from "./town-catalog.ts";
import type { scanTownSources } from "./town-sources.ts";

export const townFlags = ["-noq", "-tc", "color", "-tu", "normal,attrib", "-tl", String(maxTextureEdge), "-tj", "1",
  "-kn", "-km", "-ke", "-kv", "-c", "-ce", "ext", "-af", "0", "-ac"];
const runOptimizer = promisify(execFile);

interface BasisFile {
  isValid(): boolean;
  isETC1S(): boolean;
  isUASTC(): boolean;
  getWidth(): number;
  getHeight(): number;
  getLevels(): number;
  startTranscoding(): boolean;
  getImageTranscodedSizeInBytes(level: number, layer: number, face: number, format: number): number;
  transcodeImage(data: Uint8Array, level: number, layer: number, face: number, format: number,
    flags: number, channel0: number, channel1: number): boolean;
  close(): void;
  delete(): void;
}
interface BasisModule {
  KTX2File: new (bytes: Uint8Array) => BasisFile;
  initializeBasis(): void;
}

async function basisDecoder() {
  const require = createRequire(import.meta.url);
  const script = require.resolve("three/addons/libs/basis/basis_transcoder.js");
  const factory = runInNewContext(readFileSync(script, "utf8") + "\nBASIS", {
    Uint8Array, ArrayBuffer, WebAssembly, TextDecoder, TextEncoder, console, setTimeout, clearTimeout,
  }) as (config: { wasmBinary: Buffer }) => Promise<BasisModule>;
  const basis = await factory({ wasmBinary: readFileSync(join(dirname(script), "basis_transcoder.wasm")) });
  basis.initializeBasis();
  const decoded = new Set<string>();
  return (images: ReturnType<typeof inspectTownModel>["images"]) => {
    for (const { payload, width, height, levels, codec } of images) {
      const hash = digest(payload);
      if (decoded.has(hash)) continue;
      const file = new basis.KTX2File(Uint8Array.from(payload));
      try {
        expect(file.isValid() && file.getWidth() === width && file.getHeight() === height &&
          file.getLevels() === levels && (codec === "ETC1S" ? file.isETC1S() : file.isUASTC()) && file.startTranscoding(),
        "Basis rejected KTX2 texture");
        const rgba32 = 13;
        for (let level = 0; level < levels; level++) {
          const size = file.getImageTranscodedSizeInBytes(level, 0, 0, rgba32);
          expect(size === Math.max(1, width >> level) * Math.max(1, height >> level) * 4 &&
            file.transcodeImage(new Uint8Array(size), level, 0, 0, rgba32, 0, -1, -1), "KTX2 mip failed to transcode");
        }
        decoded.add(hash);
      } finally {
        file.close();
        file.delete();
      }
    }
  };
}

export function verifyTownBindings(before: Buffer, after: Buffer) {
  const source = inspectWorkshopRig(before, true);
  const output = inspectWorkshopRig(after, false);
  for (const [name, binding] of source) {
    if (typeof name !== "string") continue;
    const other = output.get(name);
    expect(other && other.parent === binding.parent && encode(other.mesh).equals(encode(binding.mesh)),
      `Town optimization changed parent, skin or morph binding: ${name}`);
  }
}

const portableLoader = () => new GLTFLoader().setMeshoptDecoder(MeshoptDecoder)
  .register(() => ({ name: "KHR_texture_basisu", loadTexture: () => Promise.resolve(new DataTexture()) }));
const originalsLoader = () => new GLTFLoader().setMeshoptDecoder(MeshoptDecoder)
  .register(() => ({ name: "EXT_texture_webp", loadTexture: () => Promise.resolve(new DataTexture()) }))
  .register(() => ({ name: "TownInlineImage", loadTexture: () => Promise.resolve(new DataTexture()) }));

function isMesh(node: Object3D): node is Mesh {
  return node instanceof Mesh;
}

async function decodedModels(bytes: Buffer, loader: GLTFLoader) {
  // Geometry and clip data go through the actual loader. Images are separately decoded with Basis.
  const { scene, animations } = await loader.parseAsync(Uint8Array.from(bytes).buffer, "");
  try {
    return animations.map((clip) => {
      expect(clip.validate() && Number.isFinite(clip.duration) && clip.duration > 0, "Invalid decoded Town animation");
      for (const track of clip.tracks) {
        expect(track.times.every((time, index) => Number.isFinite(time) && time >= 0 && time > (track.times[index - 1] ?? -1)) &&
          track.values.every(Number.isFinite), "Invalid decoded Town keyframes");
      }
      return { name: clip.name, duration: clip.duration };
    }).sort((a, b) => a.name < b.name ? -1 : Number(a.name > b.name));
  } finally {
    scene.traverse((node) => {
      if (!isMesh(node)) return;
      node.geometry.dispose();
      for (const material of Array.isArray(node.material) ? node.material : [node.material]) {
        for (const value of Object.values(material)) if (value instanceof Texture) value.dispose();
        material.dispose();
      }
      if (node instanceof SkinnedMesh) node.skeleton.dispose();
    });
  }
}

export function verifyTownTiming(source: { name: string; duration: number }[], output: typeof source) {
  expect(source.length === output.length && source.every(({ name, duration }, index) => {
    const actual = output[index];
    return actual?.name === name && Math.abs(actual.duration - duration) <= 1e-4;
  }), "Town optimization changed animation timing");
}

function wardrobe(bytes: Buffer, names: string[]) {
  const asset = object(parseGlb(bytes).data["asset"], "asset");
  const value = object(asset["extras"] ?? {}, "asset extras")["wardrobe"];
  if (value === undefined) return undefined;
  const data = object(value, "wardrobe");
  const body = string(data["body"], "wardrobe body");
  const top = string(data["top"], "wardrobe top");
  const bottom = string(data["bottom"], "wardrobe bottom");
  const shoes = string(data["shoes"], "wardrobe shoes");
  expect([ `Top_${top}`, `Bottom_${bottom}`, `Footwear_${shoes}` ].every((name) => names.includes(name)) &&
    (top !== "surf" || bottom === "playa"), "Invalid workshop wardrobe bindings");
  return { body, top, bottom, shoes };
}

export function verifyTownWardrobe(rows: { wardrobe?: ReturnType<typeof wardrobe> }[]) {
  const examples = rows.flatMap((row) => row.wardrobe ? [row.wardrobe] : []);
  expect(examples.length === 7 && new Set(examples.map(({ top }) => top)).size === 5 &&
    new Set(examples.map(({ bottom }) => bottom)).size === 4 && new Set(examples.map(({ shoes }) => shoes)).size === 2,
  "Incomplete Town wardrobe examples");
}

export function townRideAnchors(name: string, nodes: string[]) {
  const required = ["Seat", "GripL", "GripR", "FootL", "FootR", "Exit"];
  if (name === "bike") required.push("Crank", "PedalL", "PedalR", "Steering", "WheelF", "WheelR");
  else required.push("SteeringWheel", "SteerL", "SteerR", "WheelFL", "WheelFR", "WheelRL", "WheelRR");
  expect(required.every((node) => nodes.includes(node)), `Missing Town ride attachment: ${name}`);
  return required;
}

export function townRideConfig(name: string, value: unknown) {
  const config = object(value, "ride configuration");
  const fields = ["wheelRadius", "wheelbase", "steerLimit", ...(name === "bike" ? ["gearRatio", "crankLength"] :
    ["doorAngle", "steeringWheelLimit", "track", "floorHeight", "doorWidth", ...(name === "bus" ? ["passengers"] : [])])];
  expect(Object.keys(config).length === fields.length && fields.every((field) => {
    const value = config[field];
    return typeof value === "number" && Number.isFinite(value) &&
      (field === "doorAngle" ? value !== 0 : value > 0) && (field !== "passengers" || Number.isInteger(value));
  }), `Invalid Town ride configuration: ${name}`);
  return config;
}

export function houseInputs(root: string) {
  const pin = object(json(read(repo, manifestRoot + "house-test.json")), "House pin");
  const profile = object(pin["profile"], "House profile");
  const entries = new Map(list(pin["files"], "House file pins").map((entry) => {
    const row = object(entry, "House file");
    return [string(row["path"], "House path"), row];
  }));
  return {
    originalActors: list(profile["actors"], "House actors").map((entry) => object(entry, "House actor")),
    get(path: string) {
      const bytes = read(root, path);
      const pin = entries.get(path);
      expect(pin && pin["sha256"] === digest(bytes) && pin["bytes"] === bytes.length, `Unverified House dependency: ${path}`);
      return bytes;
    },
  };
}

type SourceModel = ReturnType<typeof scanTownSources>["models"][number];

interface TownModel {
  id: string;
  key: string;
  source: Fingerprint;
  clips: string[];
  joints: string[][];
  namedNodes: string[];
  shared?: Fingerprint & { id: string; pack: string };
  assembly?: ReturnType<typeof splitTownGlb>;
  wardrobe?: ReturnType<typeof wardrobe>;
  triangles?: number;
  textures?: Omit<ReturnType<typeof inspectTownModel>["images"][number], "payload">[];
  portableScenic?: { file: string; fingerprint: Fingerprint };
}

export async function collectTownModels(workshop: string, modelsRoot: string, originals: string, house: ReturnType<typeof houseInputs>,
  gltfpack: string, scratchRoot: string, input: SourceModel[], blobs: TownBlobs) {
  const buildSha256 = verifyOptimizer(gltfpack);
  const { starter, extended } = parseLedger(read(repo, modelLedgerPath));
  const legacy = [...starter, ...extended];
  const decodeBasis = await basisDecoder();
  const scratch = mkdtempSync(join(scratchRoot, ".coqui-optimize-"));

  async function collect({ id, key, file, ...evidence }: SourceModel): Promise<TownModel> {
    const scenicPath = key.startsWith("scenic/") ? `models/exteriors/${key.slice("scenic/".length)}.glb` : undefined;
    // These source paths come from the transport workshop's scenic preparation script.
    const bytes = scenicPath ? read(originals, scenicPath) : workshopFile(workshop, file);
    const source = fingerprint(bytes);
    const portable = inspectInput(bytes);
    const clips = portable.tracks.map(({ name }) => name);
    if ("clips" in evidence) expect(encode(clips).equals(encode(evidence.clips)), `Portable clip set disagrees with loader report: ${id}`);
    const known = legacy.find((row) => row.original.sha256 === source.sha256 && row.original.bytes === source.bytes);
    const houseActor = house.originalActors.find((row) => row["sourceSha256"] === source.sha256);
    const component = /^(gear|ride|scenic)\//.test(key) || key.startsWith("island/") ? "town-workshop" : "models";
    const details = { id, key, source, clips, joints: portable.joints, namedNodes: portable.namedNodes,
      ...(scenicPath ? { portableScenic: { file: scenicPath, fingerprint: source } } : {}) };
    if (known) {
      const runtime = read(modelsRoot, known.id + ".glb");
      checkModel(known, runtime);
      expect(encode(inspectModel(runtime).tracks.map(({ name }) => name)).equals(encode(clips)), "M16 source clip mismatch");
      return { ...details, shared: { pack: starter.includes(known) ? "starter" : "town_extended", id: known.id, ...known.output } };
    }
    if (houseActor) {
      const runtime = house.get(string(houseActor["path"], "House actor path"));
      const geometry = inspectModel(runtime);
      expect(encode(geometry.tracks.map(({ name }) => name)).equals(encode(clips)), "House source clip mismatch");
      verifyPreserved(portable, geometry);
      verifyTownBindings(bytes, runtime);
      return { ...details, shared: { pack: "house_test", id: string(houseActor["id"], "House actor ID"), ...fingerprint(runtime) } };
    }
    const work = mkdtempSync(join(scratch, "model-"));
    const sourcePath = join(work, "input.glb");
    const outputPath = join(work, "output.glb");
    try {
      writeFileSync(sourcePath, bytes, { mode: 0o600 });
      await runOptimizer(gltfpack, ["-i", sourcePath, "-o", outputPath, ...townFlags], { cwd: work });
      const output = readFileSync(outputPath);
      const result = inspectTownModel(output);
      verifyPreserved(portable, result.geometry);
      verifyTownBindings(bytes, output);
      verifyTownSkinWeights(output, await decodeTownBuffers(output));
      decodeBasis(result.images);
      verifyTownTiming(await decodedModels(bytes, originalsLoader()), await decodedModels(output, portableLoader()));
      const selection = wardrobe(bytes, portable.namedNodes);
      expect(encode(selection).equals(encode(wardrobe(output, result.geometry.namedNodes))), "Town optimization changed wardrobe metadata");
      return { ...details, assembly: splitTownGlb(output, blobs, component), wardrobe: selection, triangles: result.geometry.triangles,
        textures: result.images.map(({ width, height, codec, levels }) => ({ width, height, codec, levels })) };
    } finally {
      rmSync(work, { recursive: true, force: true });
    }
  }

  const models = [];
  try {
    const batchSize = 6;
    for (let index = 0; index < input.length; index += batchSize) {
      const batch = await Promise.allSettled(input.slice(index, index + batchSize).map(async (entry) => {
        try {
          return await collect(entry);
        } catch (cause) {
          throw new Error(`Could not verify Town model: ${entry.id}`, { cause });
        }
      }));
      for (const result of batch) {
        if (result.status === "rejected") throw result.reason as unknown;
        models.push(result.value);
      }
    }
    verifyTownWardrobe(models.filter(({ key }) => key.startsWith("island/")));
    const parked = ["veh_bicycle", "veh_bus", "veh_car_sedan"].map((id) => {
      const row = legacy.find((candidate) => candidate.id === id);
      expect(row, "Missing parked vehicle pin");
      const bytes = read(modelsRoot, id + ".glb");
      checkModel(row, bytes);
      return { id, pack: starter.includes(row) ? "starter" : "town_extended", ...row.output };
    });
    return { models, buildSha256, parked };
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}
