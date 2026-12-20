import { at, expect, integer, json, list, object, string } from "./io.ts";

const meshopt = "EXT_meshopt_compression";
const webp = "EXT_texture_webp";
export const maxTextureEdge = 512;

function chunk(bytes: Buffer, start: number, type: number): Buffer {
  expect(start + 8 <= bytes.length, "Missing GLB chunk");
  const length = bytes.readUInt32LE(start);
  expect(length % 4 === 0 && bytes.readUInt32LE(start + 4) === type && start + 8 + length <= bytes.length,
    "Invalid GLB chunk");
  return bytes.subarray(start + 8, start + 8 + length);
}

function parseGlb(bytes: Buffer) {
  expect(bytes.length >= 28 && bytes.readUInt32LE(0) === 0x46546c67 &&
    bytes.readUInt32LE(4) === 2 && bytes.readUInt32LE(8) === bytes.length, "Invalid GLB v2 header");
  const header = chunk(bytes, 12, 0x4e4f534a);
  const bin = chunk(bytes, 20 + header.length, 0x004e4942);
  expect(28 + header.length + bin.length === bytes.length, "Unexpected GLB trailing bytes");
  const data = object(json(header), "GLB JSON");
  expect(object(data["asset"], "asset")["version"] === "2.0", "Invalid glTF asset version");
  return { data, bin };
}

export function webpSize(bytes: Buffer): [number, number] {
  expect(bytes.length >= 20 && bytes.toString("ascii", 0, 4) === "RIFF" &&
    bytes.readUInt32LE(4) + 8 === bytes.length && bytes.toString("ascii", 8, 12) === "WEBP", "Invalid WebP container");
  let canvas: [number, number] | undefined;
  let dimensions: [number, number] | undefined;
  let offset = 12;
  while (offset + 8 <= bytes.length) {
    const type = bytes.toString("ascii", offset, offset + 4);
    const length = bytes.readUInt32LE(offset + 4);
    const start = offset + 8;
    offset = start + length + length % 2;
    expect(offset <= bytes.length, "Truncated WebP chunk");
    if (type === "VP8X") {
      expect(start === 20 && length === 10 && (bytes.readUInt8(start) & 2) === 0, "Invalid or animated WebP canvas");
      canvas = [1 + bytes.readUIntLE(start + 4, 3), 1 + bytes.readUIntLE(start + 7, 3)];
    }
    if (type === "VP8 ") {
      expect(!dimensions && length >= 10 && (bytes.readUInt8(start) & 1) === 0 &&
        bytes.readUIntLE(start + 3, 3) === 0x2a019d, "Invalid WebP VP8 frame");
      dimensions = [bytes.readUInt16LE(start + 6) & 0x3fff, bytes.readUInt16LE(start + 8) & 0x3fff];
    }
    if (type === "VP8L") {
      expect(!dimensions && length >= 5 && bytes.readUInt8(start) === 0x2f, "Invalid WebP VP8L frame");
      const bits = bytes.readUInt32LE(start + 1);
      expect(bits >>> 29 === 0, "Invalid WebP VP8L version");
      dimensions = [1 + (bits & 0x3fff), 1 + ((bits >>> 14) & 0x3fff)];
    }
    expect(type !== "ANIM" && type !== "ANMF", "Animated WebP is unsupported");
  }
  expect(offset === bytes.length && dimensions && dimensions.every((edge) => edge > 0), "Missing WebP image data");
  expect(!canvas || (canvas[0] === dimensions[0] && canvas[1] === dimensions[1]), "WebP canvas and frame dimensions differ");
  return dimensions;
}

function inlineSlice(bin: Buffer, view: Record<string, unknown>, label: string): Buffer {
  expect(view["buffer"] === 0, `Expected embedded buffer: ${label}`);
  const offset = integer(view["byteOffset"] ?? 0, label);
  const size = integer(view["byteLength"], label, 1);
  expect(offset + size <= bin.length, `Out-of-bounds buffer view: ${label}`);
  return bin.subarray(offset, offset + size);
}

function textureDimensions(data: Record<string, unknown>, bin: Buffer, views: Record<string, unknown>[]) {
  const images = list(data["images"], "images");
  expect(images.length > 0, "Missing embedded WebP textures");
  const dimensions = images.map((image) => {
    const entry = object(image, "image");
    expect(entry["mimeType"] === "image/webp" && entry["uri"] === undefined, "Image must be embedded WebP");
    const size = webpSize(inlineSlice(bin, at(views, entry["bufferView"], "image buffer"), "image"));
    expect(size.every((edge) => edge <= maxTextureEdge), `WebP edge exceeds ${String(maxTextureEdge)}: ${size.join("x")}`);
    return size;
  });
  const textures = list(data["textures"], "textures");
  expect(textures.length > 0, "Missing WebP texture bindings");
  for (const value of textures) {
    const texture = object(value, "texture");
    expect(texture["source"] === undefined, "Texture has an unverified core fallback source");
    const ext = object(object(texture["extensions"], "texture extensions")[webp], webp);
    at(images, ext["source"], "texture image");
  }
  return dimensions;
}

function meshoptView(view: Record<string, unknown>, bin: Buffer): void {
  const extension = object(object(view["extensions"], "geometry buffer extensions")[meshopt], meshopt);
  const count = integer(extension["count"], "Meshopt element count", 1);
  const stride = integer(extension["byteStride"], "Meshopt byte stride", 1);
  const mode = extension["mode"];
  expect((mode === "ATTRIBUTES" && stride % 4 === 0 && stride <= 256) ||
    ((mode === "TRIANGLES" || mode === "INDICES") && (stride === 2 || stride === 4)),
  "Invalid Meshopt mode or byte stride");
  expect(mode !== "TRIANGLES" || count % 3 === 0, "Meshopt triangle indices are incomplete");
  expect(count * stride === view["byteLength"], "Meshopt decoded length disagrees with buffer view");
  const payload = inlineSlice(bin, extension, meshopt);
  const expected = mode === "ATTRIBUTES" ? 0xa0 : mode === "TRIANGLES" ? 0xe0 : 0xd0;
  expect(payload.length > 1 && (payload.readUInt8(0) & 0xf0) === expected, "Invalid Meshopt stream header");
}

export interface Geometry {
  triangles: number;
  namedNodes: string[];
  joints: string[][];
  tracks: { name: string; targets: string[] }[];
  bounds: { min: number[]; max: number[] };
}

function inspectGeometry(data: Record<string, unknown>, requireMeshopt?: (accessor: Record<string, unknown>) => void): Geometry {
  const nodes = list(data["nodes"], "nodes").map((node) => object(node, "node"));
  const accessors = list(data["accessors"], "accessors").map((accessor) => object(accessor, "accessor"));
  const skins = list(data["skins"] ?? [], "skins");
  const skinnedMeshes = new Set(nodes.filter((node) => node["skin"] !== undefined).map((node) => {
    at(skins, node["skin"], "node skin");
    return integer(node["mesh"], "skinned mesh");
  }));
  const bounds = { min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity] };
  function countAt(index: unknown, label: string) {
    const accessor = at(accessors, index, label);
    requireMeshopt?.(accessor);
    return integer(accessor["count"], label, 1);
  }
  const meshes = list(data["meshes"], "meshes").map((mesh, meshIndex) =>
    list(object(mesh, "mesh")["primitives"], "mesh primitives").reduce<number>((total, value) => {
      const primitive = object(value, "primitive");
      const attributes = object(primitive["attributes"], "attributes");
      expect((primitive["mode"] ?? 4) === 4, "Expected triangle-list geometry");
      const position = at(accessors, attributes["POSITION"], "position accessor");
      for (const edge of ["min", "max"] as const) {
        const values = list(position[edge], "position bounds");
        expect(values.length === 3, "Expected three position bounds");
        bounds[edge] = bounds[edge].map((previous, axis) => {
          const next = values[axis];
          expect(typeof next === "number" && Number.isFinite(next), "Invalid position bound");
          return edge === "min" ? Math.min(previous, next) : Math.max(previous, next);
        });
      }
      const vertices = countAt(attributes["POSITION"], "positions");
      for (const index of Object.values(attributes)) expect(countAt(index, "vertex attribute") === vertices, "Vertex attribute count mismatch");
      expect((attributes["JOINTS_0"] === undefined) === (attributes["WEIGHTS_0"] === undefined), "Missing skin joints or weights");
      expect(!skinnedMeshes.has(meshIndex) || attributes["WEIGHTS_0"] !== undefined, "Skinned mesh has no vertex weights");
      const indices = primitive["indices"] === undefined ? vertices : countAt(primitive["indices"], "indices");
      expect(indices % 3 === 0, "Incomplete triangle");
      return total + indices / 3;
    }, 0));
  function countNode(index: unknown, parents: Set<unknown>): number {
    expect(!parents.has(index), "Cyclic glTF scene graph");
    const node = at(nodes, index, "scene node");
    const extensions = object(node["extensions"] ?? {}, "node extensions");
    const instancing = extensions["EXT_mesh_gpu_instancing"];
    let instances = 1;
    if (instancing !== undefined) {
      const attributes = object(object(instancing, "instancing")["attributes"], "instance attributes");
      const counts = Object.values(attributes).map((accessor) => countAt(accessor, "instance transform"));
      instances = at(counts, 0, "instance count");
      expect(counts.every((count) => count === instances), "Inconsistent GLB instance counts");
    }
    const own = node["mesh"] === undefined ? 0 : at(meshes, node["mesh"], "node mesh") * instances;
    const lineage = new Set([...parents, index]);
    return list(node["children"] ?? [], "node children").reduce<number>((sum, child) => sum + countNode(child, lineage), own);
  }
  const scenes = list(data["scenes"], "scenes");
  const triangles = Math.max(...scenes.map((scene) => list(object(scene, "scene")["nodes"], "scene roots")
    .reduce<number>((sum, index) => sum + countNode(index, new Set()), 0)));
  integer(triangles, "scene triangles", 1);
  const namedNodes = nodes.flatMap((node) => typeof node["name"] === "string" ? [node["name"]] : []).sort();
  const joints = skins.map((value) => {
    const skin = object(value, "skin");
    const names = list(skin["joints"], "skin joints").map((index) => string(at(nodes, index, "joint")["name"], "joint name"));
    expect(names.length > 0, "Skin has no joints");
    return names;
  });
  const tracks = list(data["animations"] ?? [], "animations").map((value) => {
    const animation = object(value, "animation");
    const targets = list(animation["channels"], "animation channels").map((value) => {
      const target = object(object(value, "channel")["target"], "target");
      return `${string(at(nodes, target["node"], "animated node")["name"], "animated node name")}:${string(target["path"], "animated path")}`;
    }).sort();
    expect(targets.length > 0, "Animation has no channels");
    return { name: string(animation["name"], "animation name"), targets };
  }).sort((a, b) => a.name < b.name ? -1 : Number(a.name > b.name));
  return { triangles, namedNodes, joints, tracks, bounds };
}

export function inspectInput(bytes: Buffer) {
  return inspectGeometry(parseGlb(bytes).data);
}

interface WorkshopBinding {
  parent: string | number | null;
  mesh?: { skin: number | null; morphTargets: number; targetNames: string[]; weights: number[] };
}

function morphWeights(value: unknown, count: number, label: string): number[] | undefined {
  if (value === undefined) return undefined;
  const weights = list(value, label);
  expect(weights.length === count, `Invalid morph weight count: ${label}`);
  return weights.map((weight) => {
    expect(typeof weight === "number" && Number.isFinite(weight), `Invalid morph weight: ${label}`);
    return weight;
  });
}

export function inspectWorkshopRig(bytes: Buffer, portable: boolean) {
  const { data, bin } = parseGlb(bytes);
  const buffers = list(data["buffers"], "buffers").map((value) => object(value, "buffer"));
  expect(buffers.every((buffer) => buffer["uri"] === undefined), "External workshop buffer");
  const views = list(data["bufferViews"], "buffer views").map((value) => object(value, "buffer view"));
  for (const value of list(data["images"], "images")) {
    const image = object(value, "image");
    expect(image["uri"] === undefined, "External workshop image");
    inlineSlice(bin, at(views, image["bufferView"], "image buffer"), "image");
  }
  if (portable) {
    expect(buffers.length === 1, "Portable workshop GLB must have one embedded buffer");
    for (const view of views) inlineSlice(bin, view, "portable buffer");
  }

  const nodes = list(data["nodes"], "nodes").map((value) => object(value, "node"));
  const meshes = list(data["meshes"], "meshes");
  const accessors = list(data["accessors"], "accessors").map((value) => object(value, "accessor"));
  const parents = new Map<number, string | number>();
  const bindings = new Map<string | number, WorkshopBinding>();
  for (const [index, node] of nodes.entries()) {
    const name = node["name"];
    for (const child of list(node["children"] ?? [], "node children")) {
      const childIndex = integer(child, "child index");
      at(nodes, childIndex, "child node");
      expect(!parents.has(childIndex), "Workshop node has multiple parents");
      parents.set(childIndex, typeof name === "string" ? name : index);
    }
  }
  for (const [index, node] of nodes.entries()) {
    const name = node["name"];
    if (typeof name !== "string" && node["mesh"] === undefined) continue;
    if (typeof name === "string") expect(name && !bindings.has(name), `Duplicate or empty workshop node name: ${name}`);
    // Use indexes for unnamed nodes so an unnamed parent is distinct from no parent.
    const id = typeof name === "string" ? name : index;
    const label = typeof id === "string" ? id : `node ${String(id)}`;
    const binding: WorkshopBinding = { parent: parents.get(index) ?? null };
    bindings.set(id, binding);
    if (node["mesh"] === undefined) continue;
    const mesh = object(at(meshes, node["mesh"], "node mesh"), "mesh");
    const targetCounts = list(mesh["primitives"], "mesh primitives").map((value) =>
      list(object(value, "primitive")["targets"] ?? [], "morph targets").length);
    const morphTargets = at(targetCounts, 0, "morph target count");
    expect(targetCounts.every((count) => count === morphTargets), `Inconsistent morph targets: ${label}`);
    const extras = object(mesh["extras"] ?? {}, "mesh extras");
    const targetNames = list(extras["targetNames"] ?? [], "morph target names").map((value) => string(value, "morph target name"));
    expect(targetNames.length === 0 || targetNames.length === morphTargets, `Invalid morph target names: ${label}`);
    const meshWeights = morphWeights(mesh["weights"], morphTargets, `mesh defaults for ${label}`);
    const nodeWeights = morphWeights(node["weights"], morphTargets, `node defaults for ${label}`);
    const weights = nodeWeights ?? meshWeights ?? Array<number>(morphTargets).fill(0);
    const skin = node["skin"] === undefined ? null : integer(node["skin"], "node skin");
    binding.mesh = { skin, morphTargets, targetNames, weights };
  }
  for (const value of list(data["animations"] ?? [], "animations")) {
    const animation = object(value, "animation");
    const samplers = list(animation["samplers"], "animation samplers");
    const targets = new Set<string>();
    for (const value of list(animation["channels"], "animation channels")) {
      const channel = object(value, "channel");
      const target = object(channel["target"], "target");
      const name = string(at(nodes, target["node"], "animated node")["name"], "animated node name");
      const path = target["path"];
      expect(path === "translation" || path === "rotation" || path === "scale" || path === "weights", "Invalid animation target path");
      const key = `${name}:${path}`;
      expect(!targets.has(key), `Duplicate animation target: ${key}`);
      targets.add(key);
      const sampler = object(at(samplers, channel["sampler"], "animation sampler"), "sampler");
      const input = at(accessors, sampler["input"], "sampler input");
      const output = at(accessors, sampler["output"], "sampler output");
      const interpolation = sampler["interpolation"] ?? "LINEAR";
      expect(interpolation === "LINEAR" || interpolation === "STEP" || interpolation === "CUBICSPLINE", "Invalid animation interpolation");
      const weights = path === "weights" ? bindings.get(name)?.mesh?.morphTargets ?? 0 : 1;
      const outputType = path === "weights" ? "SCALAR" : path === "rotation" ? "VEC4" : "VEC3";
      const frames = integer(input["count"], "animation input count", 1);
      expect(weights > 0 && input["type"] === "SCALAR" && output["type"] === outputType &&
        output["count"] === frames * weights * (interpolation === "CUBICSPLINE" ? 3 : 1), `Invalid animation sampler for ${key}`);
    }
  }
  return bindings;
}

export function inspectModel(bytes: Buffer) {
  const { data, bin } = parseGlb(bytes);
  const required = list(data["extensionsRequired"], "required extensions");
  expect(required.includes(meshopt) && required.includes(webp), "GLB must require Meshopt and WebP");
  const buffers = list(data["buffers"], "buffers").map((buffer) => object(buffer, "buffer"));
  expect(buffers.every((buffer) => buffer["uri"] === undefined), "External GLB buffer");
  const views = list(data["bufferViews"], "buffer views").map((view) => object(view, "buffer view"));
  return {
    ...inspectGeometry(data, (accessor) => { meshoptView(at(views, accessor["bufferView"], "geometry buffer view"), bin); }),
    textures: textureDimensions(data, bin, views),
  };
}
