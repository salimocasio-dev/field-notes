import type { SpatialRoom } from '@coqui/contracts';
import RBush, { type BBox } from 'rbush';
import type { StageSceneDescriptor, StageVec3, TownRoomCorner } from './types.ts';

export const DEFAULT_DOOR_PROXIMITY_RADIUS = 1.05;
export const DEFAULT_NPC_PROXIMITY_RADIUS = 1.25;
export const DEFAULT_PROP_PROXIMITY_RADIUS = 0.85;
export const DEFAULT_FLOOR_HEIGHT = 2.8;

export type SpatialTriggerKind = 'door' | 'npc' | 'cameraZone' | 'trigger' | 'prop';

export type SpatialTriggerShape =
  | {
      readonly type: 'circle';
      readonly cx: number;
      readonly cz: number;
      readonly radius: number;
    }
  | {
      readonly type: 'polygon';
      readonly points: ReadonlyArray<readonly [number, number]>;
    }
  | {
      readonly type: 'aabb';
      readonly minX: number;
      readonly minZ: number;
      readonly maxX: number;
      readonly maxZ: number;
    };

export interface SpatialTriggerEntry extends BBox {
  readonly key: string;
  readonly kind: SpatialTriggerKind;
  readonly id: string;
  readonly floor: number;
  readonly shape: SpatialTriggerShape;
  readonly minX: number;
  readonly minY: number;
  readonly maxX: number;
  readonly maxY: number;
  readonly locked?: boolean;
  readonly targetRoomId?: string | null;
  readonly cornerHint?: TownRoomCorner;
}

export interface StageSpatialTriggerEvent {
  readonly type: 'enter' | 'exit';
  readonly actorId: string;
  readonly trigger: SpatialTriggerEntry;
}

const KIND_ORDER: Readonly<Record<SpatialTriggerKind, number>> = {
  door: 0,
  npc: 1,
  cameraZone: 2,
  trigger: 3,
  prop: 4,
};

function compareTriggers(a: SpatialTriggerEntry, b: SpatialTriggerEntry): number {
  const kindDiff = KIND_ORDER[a.kind] - KIND_ORDER[b.kind];
  if (kindDiff !== 0) return kindDiff;
  if (a.id < b.id) return -1;
  if (a.id > b.id) return 1;
  return 0;
}

function triggerKey(floor: number, kind: SpatialTriggerKind, id: string): string {
  return `${String(floor)}:${kind}:${id}`;
}

/**
 * Resolves a discrete floor index from a world Y coordinate.
 */
export function resolveFloorIndex(y: number, floorHeight = DEFAULT_FLOOR_HEIGHT): number {
  const safeHeight = Math.max(0.5, floorHeight);
  const idx = Math.floor((y + 0.25) / safeHeight);
  return idx === 0 ? 0 : idx;
}

function distSqToSegment2d(
  px: number,
  pz: number,
  ax: number,
  az: number,
  bx: number,
  bz: number,
): number {
  const dx = bx - ax;
  const dz = bz - az;
  const lenSq = dx * dx + dz * dz;
  if (lenSq <= 1e-18) {
    return (px - ax) * (px - ax) + (pz - az) * (pz - az);
  }
  const t = Math.max(0, Math.min(1, ((px - ax) * dx + (pz - az) * dz) / lenSq));
  const cx = ax + dx * t;
  const cz = az + dz * t;
  return (px - cx) * (px - cx) + (pz - cz) * (pz - cz);
}

function pointInPolygonXZ(
  px: number,
  pz: number,
  points: ReadonlyArray<readonly [number, number]>,
  queryRadius: number,
): boolean {
  const n = points.length;
  if (n < 3) return false;

  const eps = 1e-9;
  const radSq = (queryRadius + eps) * (queryRadius + eps);
  let inside = false;

  for (let i = 0, j = n - 1; i < n; j = i, i += 1) {
    const pi = points[i];
    const pj = points[j];
    if (!pi || !pj) continue;
    const [xi, zi] = pi;
    const [xj, zj] = pj;

    if (distSqToSegment2d(px, pz, xj, zj, xi, zi) <= (queryRadius > 0 ? radSq : 1e-16)) {
      return true;
    }

    const intersects =
      zi > pz !== zj > pz && px < ((xj - xi) * (pz - zi)) / (zj - zi) + xi;
    if (intersects) {
      inside = !inside;
    }
  }

  return inside;
}

function narrowphaseContains(
  entry: SpatialTriggerEntry,
  x: number,
  z: number,
  queryRadius: number,
): boolean {
  const { shape } = entry;
  switch (shape.type) {
    case 'circle': {
      return Math.hypot(x - shape.cx, z - shape.cz) <= shape.radius + queryRadius + 1e-9;
    }
    case 'aabb': {
      return (
        x >= shape.minX - queryRadius - 1e-9 &&
        x <= shape.maxX + queryRadius + 1e-9 &&
        z >= shape.minZ - queryRadius - 1e-9 &&
        z <= shape.maxZ + queryRadius + 1e-9
      );
    }
    case 'polygon': {
      return pointInPolygonXZ(x, z, shape.points, queryRadius);
    }
  }
}

function createCircleEntry(params: {
  readonly kind: SpatialTriggerKind;
  readonly id: string;
  readonly floor: number;
  readonly cx: number;
  readonly cz: number;
  readonly radius: number;
  readonly locked?: boolean;
  readonly targetRoomId?: string | null;
}): SpatialTriggerEntry {
  const r = Math.max(0.05, params.radius);
  return {
    key: triggerKey(params.floor, params.kind, params.id),
    kind: params.kind,
    id: params.id,
    floor: params.floor,
    shape: { type: 'circle', cx: params.cx, cz: params.cz, radius: r },
    minX: params.cx - r,
    minY: params.cz - r,
    maxX: params.cx + r,
    maxY: params.cz + r,
    ...(params.locked !== undefined ? { locked: params.locked } : {}),
    ...(params.targetRoomId !== undefined ? { targetRoomId: params.targetRoomId } : {}),
  };
}

function createPolygonEntry(params: {
  readonly kind: SpatialTriggerKind;
  readonly id: string;
  readonly floor: number;
  readonly points: ReadonlyArray<readonly [number, number]>;
  readonly cornerHint?: TownRoomCorner;
}): SpatialTriggerEntry | null {
  if (params.points.length < 3) return null;
  let minX = Infinity;
  let minZ = Infinity;
  let maxX = -Infinity;
  let maxZ = -Infinity;
  for (const [px, pz] of params.points) {
    if (px < minX) minX = px;
    if (pz < minZ) minZ = pz;
    if (px > maxX) maxX = px;
    if (pz > maxZ) maxZ = pz;
  }
  return {
    key: triggerKey(params.floor, params.kind, params.id),
    kind: params.kind,
    id: params.id,
    floor: params.floor,
    shape: { type: 'polygon', points: params.points },
    minX,
    minY: minZ,
    maxX,
    maxY: maxZ,
    ...(params.cornerHint !== undefined ? { cornerHint: params.cornerHint } : {}),
  };
}

export class FloorPartitionedSpatialIndex {
  private readonly trees = new Map<number, RBush<SpatialTriggerEntry>>();
  private readonly entriesByKey = new Map<string, SpatialTriggerEntry>();
  private readonly activeByActor = new Map<string, Map<string, SpatialTriggerEntry>>();

  insert(entry: SpatialTriggerEntry): void {
    const existing = this.entriesByKey.get(entry.key);
    if (existing) {
      const prevTree = this.trees.get(existing.floor);
      prevTree?.remove(existing, (a, b) => a.key === b.key);
    }

    let tree = this.trees.get(entry.floor);
    if (!tree) {
      tree = new RBush<SpatialTriggerEntry>();
      this.trees.set(entry.floor, tree);
    }
    tree.insert(entry);
    this.entriesByKey.set(entry.key, entry);
  }

  remove(kind: SpatialTriggerKind, id: string, floor: number): boolean {
    const key = triggerKey(floor, kind, id);
    const existing = this.entriesByKey.get(key);
    if (!existing) return false;

    const tree = this.trees.get(floor);
    tree?.remove(existing, (a, b) => a.key === b.key);
    this.entriesByKey.delete(key);
    if (tree && tree.all().length === 0) {
      this.trees.delete(floor);
    }
    return true;
  }

  removeByKindAndId(kind: SpatialTriggerKind, id: string): boolean {
    let removed = false;
    for (const existing of [...this.entriesByKey.values()]) {
      if (existing.kind === kind && existing.id === id) {
        if (this.remove(kind, id, existing.floor)) {
          removed = true;
        }
      }
    }
    return removed;
  }

  removeNpc(npcId: string): boolean {
    return this.removeByKindAndId('npc', npcId);
  }

  clear(): void {
    for (const tree of this.trees.values()) {
      tree.clear();
    }
    this.trees.clear();
    this.entriesByKey.clear();
    this.activeByActor.clear();
  }

  getFloors(): readonly number[] {
    return Array.from(this.trees.keys()).sort((a, b) => a - b);
  }

  count(floor?: number): number {
    if (floor === undefined) {
      return this.entriesByKey.size;
    }
    const tree = this.trees.get(floor);
    return tree ? tree.all().length : 0;
  }

  populateFromSpatialRoom(
    room: SpatialRoom,
    options?: {
      readonly floor?: number;
      readonly doorRadius?: number;
      readonly npcRadius?: number;
      readonly propRadius?: number;
      readonly lockedDoorIds?: ReadonlySet<string>;
    },
  ): void {
    const doorRadius = options?.doorRadius ?? DEFAULT_DOOR_PROXIMITY_RADIUS;
    const npcRadius = options?.npcRadius ?? DEFAULT_NPC_PROXIMITY_RADIUS;
    const propRadius = options?.propRadius ?? DEFAULT_PROP_PROXIMITY_RADIUS;

    for (const door of room.doors) {
      const floor = options?.floor ?? resolveFloorIndex(door.position.y);
      this.insert(
        createCircleEntry({
          kind: 'door',
          id: door.doorId,
          floor,
          cx: door.position.x,
          cz: door.position.z,
          radius: doorRadius,
          locked: options?.lockedDoorIds?.has(door.doorId) ?? false,
          targetRoomId: door.toRoomId,
        }),
      );
    }

    for (const npc of room.npcAnchors) {
      const floor = options?.floor ?? resolveFloorIndex(npc.position.y);
      this.insert(
        createCircleEntry({
          kind: 'npc',
          id: npc.npcId,
          floor,
          cx: npc.position.x,
          cz: npc.position.z,
          radius: npcRadius,
        }),
      );
    }

    for (const prop of room.propAnchors) {
      const floor = options?.floor ?? resolveFloorIndex(prop.position.y);
      this.insert(
        createCircleEntry({
          kind: 'prop',
          id: prop.propId,
          floor,
          cx: prop.position.x,
          cz: prop.position.z,
          radius: propRadius,
        }),
      );
    }

    const defaultZoneFloor =
      options?.floor ??
      resolveFloorIndex(room.spawnPoints[0]?.position.y ?? room.doors[0]?.position.y ?? 0);

    for (const zone of room.zones) {
      if (zone.kind !== 'cameraZone' && zone.kind !== 'trigger') continue;
      const floor = defaultZoneFloor;
      const entry = createPolygonEntry({
        kind: zone.kind,
        id: zone.zoneId,
        floor,
        points: zone.polygon.map((p) => [p.x, p.z] as const),
      });
      if (entry) {
        this.insert(entry);
      }
    }
  }

  populateFromDescriptor(
    descriptor: StageSceneDescriptor,
    options?: {
      readonly floor?: number;
      readonly doorRadius?: number;
      readonly npcRadius?: number;
      readonly lockedDoorIds?: ReadonlySet<string>;
    },
  ): void {
    const baseFloor = options?.floor ?? descriptor.floorIndex ?? 0;
    const doorRadius = options?.doorRadius ?? DEFAULT_DOOR_PROXIMITY_RADIUS;
    const npcRadius = options?.npcRadius ?? DEFAULT_NPC_PROXIMITY_RADIUS;

    for (const dw of descriptor.doorways) {
      const floor = options?.floor ?? descriptor.floorIndex ?? resolveFloorIndex(dw.position.y);
      const locked = dw.locked === true || (options?.lockedDoorIds?.has(dw.id) ?? false);
      this.insert(
        createCircleEntry({
          kind: 'door',
          id: dw.id,
          floor,
          cx: dw.position.x,
          cz: dw.position.z,
          radius: doorRadius,
          locked,
          targetRoomId: dw.targetRoomId,
        }),
      );
    }

    for (const npc of descriptor.npcs) {
      const floor = options?.floor ?? descriptor.floorIndex ?? resolveFloorIndex(npc.position.y);
      this.insert(
        createCircleEntry({
          kind: 'npc',
          id: npc.npcId,
          floor,
          cx: npc.position.x,
          cz: npc.position.z,
          radius: npcRadius,
        }),
      );
    }

    for (const cz of descriptor.cameraZones ?? []) {
      const floor = cz.floor ?? baseFloor;
      const entry = createPolygonEntry({
        kind: 'cameraZone',
        id: cz.id,
        floor,
        points: cz.polygon,
        ...(cz.cornerHint !== undefined ? { cornerHint: cz.cornerHint } : {}),
      });
      if (entry) {
        this.insert(entry);
      }
    }
  }

  updateNpcPosition(
    npcId: string,
    position: StageVec3,
    radius = DEFAULT_NPC_PROXIMITY_RADIUS,
    floor?: number,
  ): void {
    const nextFloor = floor ?? resolveFloorIndex(position.y);
    for (const existing of [...this.entriesByKey.values()]) {
      if (existing.kind === 'npc' && existing.id === npcId && existing.floor !== nextFloor) {
        this.remove('npc', npcId, existing.floor);
      }
    }
    this.insert(
      createCircleEntry({
        kind: 'npc',
        id: npcId,
        floor: nextFloor,
        cx: position.x,
        cz: position.z,
        radius,
      }),
    );
  }

  setDoorLocked(doorId: string, locked: boolean): void {
    const matching = [...this.entriesByKey.values()].filter(
      (entry) => entry.kind === 'door' && entry.id === doorId,
    );
    for (const entry of matching) {
      this.insert({ ...entry, locked });
    }
  }

  setLockedDoorIds(ids: Iterable<string>): void {
    const nextLocked = new Set(ids);
    const doorEntries = [...this.entriesByKey.values()].filter((entry) => entry.kind === 'door');
    for (const entry of doorEntries) {
      const shouldLock = nextLocked.has(entry.id);
      if ((entry.locked ?? false) !== shouldLock) {
        this.insert({ ...entry, locked: shouldLock });
      }
    }
  }

  queryPoint(
    x: number,
    z: number,
    floor = 0,
    queryRadius = 0,
  ): readonly SpatialTriggerEntry[] {
    const tree = this.trees.get(floor);
    if (!tree) return [];

    const pad = Math.max(0, queryRadius);
    const candidates = tree.search({
      minX: x - pad,
      minY: z - pad,
      maxX: x + pad,
      maxY: z + pad,
    });

    const hits = candidates.filter((entry) => narrowphaseContains(entry, x, z, pad));
    hits.sort(compareTriggers);
    return hits;
  }

  queryByKind(
    kind: SpatialTriggerKind,
    x: number,
    z: number,
    floor = 0,
    queryRadius = 0,
  ): readonly SpatialTriggerEntry[] {
    return this.queryPoint(x, z, floor, queryRadius).filter((entry) => entry.kind === kind);
  }

  evaluateActorTriggers(
    actorId: string,
    position: StageVec3,
    floor?: number,
  ): {
    readonly active: readonly SpatialTriggerEntry[];
    readonly events: readonly StageSpatialTriggerEvent[];
  } {
    const resolvedFloor = floor ?? resolveFloorIndex(position.y);
    const active = this.queryPoint(position.x, position.z, resolvedFloor, 0);
    const prevMap = this.activeByActor.get(actorId) ?? new Map<string, SpatialTriggerEntry>();
    const nextMap = new Map<string, SpatialTriggerEntry>();

    for (const entry of active) {
      nextMap.set(entry.key, entry);
    }

    const exits: SpatialTriggerEntry[] = [];
    for (const [key, entry] of prevMap) {
      if (!nextMap.has(key)) {
        exits.push(entry);
      }
    }
    exits.sort(compareTriggers);

    const enters: SpatialTriggerEntry[] = [];
    for (const [key, entry] of nextMap) {
      if (!prevMap.has(key)) {
        enters.push(entry);
      }
    }
    enters.sort(compareTriggers);

    this.activeByActor.set(actorId, nextMap);

    const events: StageSpatialTriggerEvent[] = [
      ...exits.map((trigger) => ({ type: 'exit' as const, actorId, trigger })),
      ...enters.map((trigger) => ({ type: 'enter' as const, actorId, trigger })),
    ];

    return { active, events };
  }

  getActiveTriggers(actorId: string): readonly SpatialTriggerEntry[] {
    const map = this.activeByActor.get(actorId);
    if (!map) return [];
    const list = Array.from(map.values());
    list.sort(compareTriggers);
    return list;
  }

  clearActorState(actorId?: string): void {
    if (actorId === undefined) {
      this.activeByActor.clear();
      return;
    }
    this.activeByActor.delete(actorId);
  }
}
