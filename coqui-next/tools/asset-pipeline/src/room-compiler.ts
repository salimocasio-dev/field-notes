import { Buffer } from "node:buffer";
import type { SpatialRoom, WorldManifest } from "@coqui/contracts";
import { encode, expect } from "./io.ts";
import { withLoader } from "./offline.ts";
import { parseAt, parseCatalog, readRoom } from "./room-input.ts";
import type { RoomContracts, RoomDefinition, RoomSource, SourcedNode } from "./room-input.ts";
import { bakeRoomNavMesh } from "./room-navmesh.ts";

export type { RoomSource } from "./room-input.ts";

const zoneKinds = {
  walkable_floor: "walkableFloor",
  obstacle: "obstacle",
  camera_zone: "cameraZone",
} as const;

const signatures = [
  ["holdingProp(prop)", "false"],
  ["doorUnlocked(door)", "false"],
  ["giveProp(prop)", ""],
  ["takeProp(prop)", ""],
  ["unlockDoor(door)", ""],
  ["lockDoor(door)", ""],
  ["teachVocab(vocab)", ""],
] as const;

function inkHex(id: string): string {
  let encoded = "";
  for (let index = 0; index < id.length; index += 1) encoded += id.charCodeAt(index).toString(16).padStart(4, "0");
  return encoded;
}

export function renderWorldInk(manifest: WorldManifest, kinds: RoomContracts["WORLD_ID_KINDS"]): string {
  const lines: string[] = [];
  for (const kind of kinds) {
    const ids = [...manifest[kind]].sort();
    if (ids.length > 0) lines.push(`LIST world_${kind} = ${ids.map((id) => `id_${kind}_${inkHex(id)}`).join(", ")}`);
  }
  for (const [signature] of signatures) lines.push(`EXTERNAL ${signature}`);
  for (const [signature, result] of signatures) {
    lines.push(`=== function ${signature} ===`, result === "" ? "~ return" : `~ return ${result}`);
  }
  return lines.join("\n") + "\n";
}

function rememberId(ids: Map<string, string>, id: string, location: string) {
  const previous = ids.get(id);
  expect(previous === undefined, `${location}: duplicate ID "${id}" already defined at ${previous ?? ""}`);
  ids.set(id, location);
}

function compileSpatial(room: RoomDefinition): SpatialRoom {
  const spatial: SpatialRoom = {
    roomId: room.roomId,
    zones: [],
    doors: [],
    spawnPoints: [],
    propAnchors: [],
    npcAnchors: [],
    navmesh: { format: "navcat", path: `rooms/${room.roomId}.navmesh.json` },
  };
  const localZones = new Map<string, string>();
  const localSpawns = new Map<string, string>();
  for (const { value, location } of room.nodes) {
    if ("polygon" in value) {
      rememberId(localZones, value.entityId, `${location}.entityId`);
      spatial.zones.push({
        zoneId: value.entityId, kind: zoneKinds[value.role], polygon: value.polygon.map(([x, z]) => ({ x, z })),
      });
      continue;
    }
    const [x, y, z] = value.position;
    const position = { x, y, z };
    switch (value.role) {
      case "spawn":
        rememberId(localSpawns, value.entityId, `${location}.entityId`);
        spatial.spawnPoints.push({ spawnId: value.entityId, position, facingYawRadians: value.facingYawRadians });
        break;
      case "door":
        spatial.doors.push({
          doorId: value.entityId, toRoomId: value.targetRoom, arrivalSpawnId: value.targetSpawn,
          traversal: value.traversal, position,
        });
        break;
      case "prop":
        spatial.propAnchors.push({ propId: value.entityId, position });
        break;
      case "npc_anchor":
        spatial.npcAnchors.push({ npcId: value.entityId, position });
        break;
    }
  }
  return spatial;
}

function checkDoor({ value, location }: SourcedNode, rooms: ReadonlyMap<string, RoomDefinition>, fromRoom: string): void {
  if (value.role !== "door") return;
  const target = rooms.get(value.targetRoom);
  expect(target, `${location}.targetRoom: room "${value.targetRoom}" is not defined`);
  expect(target.roomId !== fromRoom, `${location}.targetRoom: a door must lead to a different room`);
  expect(value.targetSpawn === null ||
    target.nodes.some(({ value: candidate }) => candidate.role === "spawn" && candidate.entityId === value.targetSpawn),
    `${location}.targetSpawn: spawn "${value.targetSpawn ?? ""}" is not defined in room "${target.roomId}"`);
}

function byId(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

function buildManifest(
  rooms: ReadonlyMap<string, RoomDefinition>, catalog: RoomSource | undefined, contracts: RoomContracts,
): WorldManifest {
  const manifest: WorldManifest = { rooms: [...rooms.keys()], npcs: [], props: [], doors: [], ...parseCatalog(catalog, contracts) };
  const entities = new Map<string, string>();
  for (const room of rooms.values()) {
    for (const node of room.nodes) {
      const { value, location } = node;
      checkDoor(node, rooms, room.roomId);
      switch (value.role) {
        case "prop":
        case "npc_anchor":
        case "door":
          rememberId(entities, value.entityId, `${location}.entityId`);
          manifest[value.role === "prop" ? "props" : value.role === "door" ? "doors" : "npcs"].push(value.entityId);
          break;
        default:
          break;
      }
    }
  }
  const world = parseAt(contracts.WorldManifestSchema, manifest, contracts, catalog?.filename ?? "world manifest");
  for (const kind of contracts.WORLD_ID_KINDS) world[kind].sort();
  return world;
}

// The returned map contains all validated outputs and performs no writes.
export async function compileRooms(
  sources: readonly RoomSource[], catalog?: RoomSource,
): Promise<ReadonlyMap<string, Buffer>> {
  return withLoader(async (load) => {
    const contracts = await load("@coqui/contracts") as RoomContracts;
    const names = new Map<string, string>();
    const rooms = new Map<string, RoomDefinition>();
    for (const source of sources) {
      const room = await readRoom(source, contracts);
      rememberId(names, room.roomId.toLowerCase(), `${room.filename}: roomId "${room.roomId}"`);
      room.nodes.sort((a, b) => byId(a.value.entityId, b.value.entityId));
      rooms.set(room.roomId, room);
    }
    const manifest = buildManifest(rooms, catalog, contracts);
    const worldIds = contracts.createWorldIdSchemas(manifest);
    const spatialSchema = contracts.createSpatialRoomSchema(worldIds);
    const result = new Map<string, Buffer>();
    for (const id of manifest.rooms) {
      const room = rooms.get(id);
      expect(room, `No room definition for "${id}"`);
      const spatial = parseAt(spatialSchema, compileSpatial(room), contracts, room.filename);
      result.set(`rooms/${id}.spatial.json`, encode(spatial));
      result.set(spatial.navmesh.path, Buffer.from(JSON.stringify(bakeRoomNavMesh(room)) + "\n"));
    }
    const ts = 'import { createWorldIdSchemas } from "@coqui/contracts";\n\n' +
      `export const worldManifest = ${JSON.stringify(manifest, null, 2)} as const;\n` +
      "export const worldIds = createWorldIdSchemas(worldManifest);\n";
    result.set("world-manifest.generated.ts", Buffer.from(ts));
    result.set("_world_externals.ink", Buffer.from(renderWorldInk(manifest, contracts.WORLD_ID_KINDS)));
    return result;
  });
}
