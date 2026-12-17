import { NodeIO } from "@gltf-transform/core";
import type { mat4 } from "@gltf-transform/core";
import type * as Contracts from "@coqui/contracts";
import { validateBytes } from "gltf-validator";
import { extname } from "node:path";
import { z } from "zod";
import { at, expect, safePath } from "./io.ts";
import { canonicalPolygon, roundCoordinate } from "./room-geometry.ts";
import type { PlanePoint, RoomPosition } from "./room-geometry.ts";

export type RoomContracts = typeof Contracts;

export interface RoomSource {
  filename: string;
  bytes: Uint8Array;
}

const maxNodes = 512;
const maxVertices = 128;
const maxCoordinate = 1000;
const coordinate = z.number().min(-maxCoordinate).max(maxCoordinate);
const position = z.tuple([coordinate, coordinate, coordinate]);
const polygon = z.array(z.tuple([coordinate, coordinate])).min(3).max(maxVertices);
const radius = z.number().positive().max(maxCoordinate);

function roomIdSchema(contracts: RoomContracts) {
  return contracts.WorldIdFormatSchema.refine(
    (id) => /^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(id) && !id.endsWith(".") &&
      !/^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)/i.test(id),
    "must be a portable filename stem using ASCII letters, digits, underscores, dots or hyphens",
  );
}

function roomNodeSchema(contracts: RoomContracts) {
  const entityId = contracts.WorldIdFormatSchema;
  return z.discriminatedUnion("role", [
    z.strictObject({
      role: z.literal("spawn"), entityId, position, facingYawRadians: z.number(), interactRadius: radius.default(0.25),
    }),
    z.strictObject({
      role: z.literal("door"), entityId, position, interactRadius: radius.default(0.3),
      targetRoom: roomIdSchema(contracts), targetSpawn: entityId.nullable().default(null),
      traversal: z.enum(contracts.DOOR_TRAVERSALS),
    }),
    z.strictObject({ role: z.literal("prop"), entityId, position, interactRadius: radius.default(0.35) }),
    z.strictObject({ role: z.literal("npc_anchor"), entityId, position }),
    z.strictObject({ role: z.literal("camera_zone"), entityId, polygon }),
    z.strictObject({ role: z.literal("walkable_floor"), entityId, polygon }),
    z.strictObject({ role: z.literal("obstacle"), entityId, polygon }),
  ]);
}

type RoomNode = z.infer<ReturnType<typeof roomNodeSchema>>;

export interface SourcedNode {
  value: RoomNode;
  location: string;
}

export interface RoomDefinition {
  roomId: string;
  filename: string;
  nodes: SourcedNode[];
}

export function parseAt<T>(
  schema: z.ZodType<T>, input: unknown, contracts: RoomContracts, filename: string, path = "",
): T {
  const parsed = schema.safeParse(input);
  if (parsed.success) return parsed.data;
  const prefix = path === "" ? `${filename}: ` : `${filename}: ${path}.`;
  throw new Error(contracts.describeIssues(parsed.error).map((issue) => prefix + issue).join("\n"));
}

function parseJson({ bytes, filename }: RoomSource): unknown {
  try {
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes)) as unknown;
  } catch (cause) {
    throw new Error(`${filename}: invalid JSON`, { cause });
  }
}

export function parseCatalog(source: RoomSource | undefined, contracts: RoomContracts) {
  if (source === undefined) return { audioClips: [], vocab: [] };
  const id = contracts.WorldIdFormatSchema;
  return parseAt(z.strictObject({ audioClips: z.array(id), vocab: z.array(id) }), parseJson(source),
    contracts, source.filename);
}

function canonicalYaw(yaw: number): number {
  const radians = roundCoordinate(Math.atan2(Math.sin(yaw), Math.cos(yaw)));
  const pi = roundCoordinate(Math.PI);
  return radians === pi ? -pi : radians;
}

function canonicalNode(value: RoomNode, location: string): SourcedNode {
  if ("polygon" in value) return { value: { ...value, polygon: canonicalPolygon(value.polygon, location) }, location };
  const position: RoomPosition = [
    roundCoordinate(value.position[0]), roundCoordinate(value.position[1]), roundCoordinate(value.position[2]),
  ];
  if (value.role === "npc_anchor") return { value: { ...value, position }, location };
  const interactRadius = roundCoordinate(value.interactRadius);
  expect(interactRadius > 0, `${location}.interactRadius: must remain positive after rounding`);
  if (value.role === "spawn") {
    return { value: { ...value, position, interactRadius, facingYawRadians: canonicalYaw(value.facingYawRadians) }, location };
  }
  return { value: { ...value, position, interactRadius }, location };
}

function jsonRoom(source: RoomSource, contracts: RoomContracts): RoomDefinition {
  const { filename } = source;
  const input = parseAt(z.strictObject({
    roomId: roomIdSchema(contracts),
    nodes: z.array(z.unknown()).max(maxNodes),
  }), parseJson(source), contracts, filename);
  const schema = roomNodeSchema(contracts);
  const nodes = input.nodes.map((raw, index) => {
    const path = `nodes.${String(index)}`;
    return canonicalNode(parseAt(schema, raw, contracts, filename, path), `${filename}: ${path}`);
  });
  return { roomId: input.roomId, filename, nodes };
}

function transformPoint(m: mat4, [x, y, z]: RoomPosition): RoomPosition {
  return [
    m[0] * x + m[4] * y + m[8] * z + m[12],
    m[1] * x + m[5] * y + m[9] * z + m[13],
    m[2] * x + m[6] * y + m[10] * z + m[14],
  ];
}

function horizontalScale(m: mat4): number {
  // Largest singular value of the XZ-to-XZ transform bounds a projected circle, including shear.
  const xx = m[0] ** 2 + m[2] ** 2;
  const zz = m[8] ** 2 + m[10] ** 2;
  const xz = m[0] * m[8] + m[2] * m[10];
  return Math.sqrt((xx + zz + Math.hypot(xx - zz, 2 * xz)) / 2);
}

function placeGlbNode(value: RoomNode, matrix: mat4, location: string): RoomNode {
  if ("polygon" in value) {
    const world = value.polygon.map(([x, z]) => transformPoint(matrix, [x, 0, z]));
    const height = roundCoordinate(at(world, 0, "polygon vertex")[1]);
    expect(world.every(([, y]) => Number.isFinite(y) && roundCoordinate(y) === height),
      `${location}.polygon: polygon must lie in a horizontal world plane`);
    expect(value.role !== "walkable_floor" || height === 0,
      `${location}.polygon: walkable floor must lie at world Y=0`);
    return { ...value, polygon: world.map(([x, , z]): PlanePoint => [x, z]) };
  }
  const position = transformPoint(matrix, [0, 0, 0]);
  if (value.role === "npc_anchor") return { ...value, position };
  const interactRadius = value.interactRadius * horizontalScale(matrix);
  if (value.role === "spawn") {
    expect(Math.hypot(matrix[8], matrix[10]) > 1e-8,
      `${location}.facingYawRadians: local +Z must have a horizontal direction`);
    return { ...value, position, interactRadius, facingYawRadians: Math.atan2(matrix[8], matrix[10]) };
  }
  return { ...value, position, interactRadius };
}

async function validateGlb({ filename, bytes }: RoomSource): Promise<void> {
  const external = new Set<string>();
  const report = await validateBytes(bytes, {
    format: "glb",
    maxIssues: 0,
    writeTimestamp: false,
    externalResourceFunction: (uri) => {
      external.add(uri);
      return Promise.reject(new Error("External resources are forbidden in room GLBs"));
    },
  }).catch((cause: unknown) => {
    throw new Error(`${filename}: Khronos glTF validator could not read GLB bytes`, { cause });
  });
  expect(external.size === 0, `${filename}: external GLB resources are forbidden: ${[...external].sort().join(", ")}`);
  const { numErrors, numWarnings, messages } = report.issues;
  if (numErrors === 0 && numWarnings === 0) return;
  const details = messages.filter(({ severity }) => severity <= 1).map(({ code, message, pointer, offset }) =>
    `${pointer ?? `byte ${String(offset ?? 0)}`} ${code}: ${message}`);
  throw new Error(`${filename}: Khronos glTF validation failed (${String(numErrors)} errors, ${String(numWarnings)} warnings)\n${details.join("\n")}`);
}

async function glbRoom(source: RoomSource, contracts: RoomContracts): Promise<RoomDefinition> {
  const { filename, bytes } = source;
  await validateGlb(source);
  const root = await new NodeIO().readBinary(bytes).then((document) => document.getRoot()).catch((cause: unknown) => {
    throw new Error(`${filename}: could not decode GLB with glTF Transform`, { cause });
  });
  const scenes = root.listScenes();
  const scene = root.getDefaultScene() ?? (scenes.length === 1 ? scenes[0] : undefined);
  expect(scene, `${filename}: scenes: select an active scene or supply exactly one scene`);
  const roomId = parseAt(z.strictObject({ roomId: roomIdSchema(contracts) }),
    { roomId: scene.getExtras()["roomId"] }, contracts, filename, `scenes.${String(scenes.indexOf(scene))}.extras`).roomId;
  const nodeIndices = new Map(root.listNodes().map((node, index) => [node, index]));
  const schema = roomNodeSchema(contracts);
  const nodes: SourcedNode[] = [];
  scene.traverse((node) => {
    const extras = node.getExtras();
    if (!Object.hasOwn(extras, "role")) return;
    const path = `nodes.${String(nodeIndices.get(node))}.extras`;
    const location = `${filename}: ${path}`;
    expect(nodes.length < maxNodes, `${location}: room has more than ${String(maxNodes)} tagged nodes`);
    expect(!Object.hasOwn(extras, "position") && !Object.hasOwn(extras, "facingYawRadians"),
      `${location}: GLB position and facingYawRadians come from the node transform`);
    const role = extras["role"];
    let authored = extras;
    if (role === "spawn") authored = { ...extras, position: [0, 0, 0], facingYawRadians: 0 };
    if (role === "door" || role === "prop" || role === "npc_anchor") authored = { ...extras, position: [0, 0, 0] };
    const value = parseAt(schema, authored, contracts, filename, path);
    const placed = placeGlbNode(value, node.getWorldMatrix(), location);
    nodes.push(canonicalNode(parseAt(schema, placed, contracts, filename, path), location));
  });
  return { roomId, filename, nodes };
}

export async function readRoom(source: RoomSource, contracts: RoomContracts): Promise<RoomDefinition> {
  const extension = extname(source.filename).toLowerCase();
  expect(extension === ".json" || extension === ".glb", `${source.filename}: expected .json or .glb room source`);
  const room = extension === ".json" ? jsonRoom(source, contracts) : await glbRoom(source, contracts);
  safePath(`rooms/${room.roomId}.spatial.json`);
  return room;
}
