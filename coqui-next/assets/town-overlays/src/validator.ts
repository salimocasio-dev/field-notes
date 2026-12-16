import type {
  TownDoorwayDirection,
  TownLayout,
  TownRoomDoorway,
  TownRoomLayout,
} from '@coqui/contracts';
import {
  isRetiredTownBuilding,
  isRetiredTownNode,
  isRetiredTownRoom,
  isRetiredTownStreet,
} from './retired.ts';
import {
  TOWN_OVERLAY_SCHEMA_VERSION,
  type BuildingTopologyReport,
  type TopologyValidationCode,
  type TopologyValidationIssue,
  type TownDoorwayOverlayEntry,
  type TownDoorwayOverlaySet,
  type TownTopologyValidationOptions,
  type TownTopologyValidationResult,
} from './types.ts';

interface Rect2D {
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
}

const OPPOSITE_CARDINAL_DIRECTIONS = new Map<TownDoorwayDirection, TownDoorwayDirection>([
  ['north', 'south'],
  ['south', 'north'],
  ['east', 'west'],
  ['west', 'east'],
]);

function makeIssue(
  code: TopologyValidationCode,
  message: string,
  details?: {
    readonly buildingId?: string;
    readonly roomId?: string;
    readonly doorwayId?: string;
    readonly targetId?: string | null;
  },
): TopologyValidationIssue {
  return {
    code,
    message,
    ...(details?.buildingId !== undefined ? { buildingId: details.buildingId } : {}),
    ...(details?.roomId !== undefined ? { roomId: details.roomId } : {}),
    ...(details?.doorwayId !== undefined ? { doorwayId: details.doorwayId } : {}),
    ...(details?.targetId !== undefined && details.targetId !== null
      ? { targetId: details.targetId }
      : {}),
  };
}

function rectsOverlap(a: Rect2D, b: Rect2D): boolean {
  const overlapX = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
  const overlapY = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
  return overlapX > 0 && overlapY > 0;
}

function isRectInBounds(rect: Rect2D, sizeW: number, sizeH: number): boolean {
  return (
    Number.isFinite(rect.x) &&
    Number.isFinite(rect.y) &&
    Number.isFinite(rect.w) &&
    Number.isFinite(rect.h) &&
    rect.w > 0 &&
    rect.h > 0 &&
    rect.x >= 0 &&
    rect.y >= 0 &&
    rect.x + rect.w <= sizeW &&
    rect.y + rect.h <= sizeH
  );
}

function doorwaysMatch(a: TownRoomDoorway, b: TownRoomDoorway): boolean {
  return (
    a.id === b.id &&
    a.targetKind === b.targetKind &&
    a.targetRoomId === b.targetRoomId &&
    a.x === b.x &&
    a.y === b.y &&
    a.w === b.w &&
    a.h === b.h &&
    a.direction === b.direction &&
    a.labelKey === b.labelKey
  );
}

function entriesMatch(a: TownDoorwayOverlayEntry, b: TownDoorwayOverlayEntry): boolean {
  return (
    a.roomId === b.roomId &&
    a.buildingId === b.buildingId &&
    doorwaysMatch(a.doorway, b.doorway)
  );
}

function bfsReachable(
  startIds: readonly string[],
  neighborsOf: (id: string) => readonly string[],
): Set<string> {
  const visited = new Set<string>();
  const queue: string[] = [];
  for (const id of startIds) {
    if (!visited.has(id)) {
      visited.add(id);
      queue.push(id);
    }
  }
  for (let head = 0; head < queue.length; head += 1) {
    const current = queue[head];
    if (current === undefined) continue;
    for (const next of neighborsOf(current)) {
      if (!visited.has(next)) {
        visited.add(next);
        queue.push(next);
      }
    }
  }
  return visited;
}

/**
 * Validates a `TownDoorwayOverlaySet` for pair reciprocity, direction symmetry,
 * internal consistency, optional room bounds/overlaps, and optional sign keys.
 */
export function validateDoorwayOverlaySet(
  overlays: TownDoorwayOverlaySet,
  rooms?: Readonly<Record<string, TownRoomLayout>>,
  signs?: Readonly<Record<string, string>>,
): readonly TopologyValidationIssue[] {
  const issues: TopologyValidationIssue[] = [];

  const schemaVersion: number = overlays.schemaVersion;
  if (schemaVersion !== TOWN_OVERLAY_SCHEMA_VERSION) {
    issues.push(
      makeIssue(
        'E_INVALID_OVERLAY_PAIR',
        `Unsupported overlay schemaVersion ${String(schemaVersion)}.`,
      ),
    );
  }

  for (const pair of overlays.pairs) {
    if (isRetiredTownBuilding(pair.buildingId)) {
      issues.push(
        makeIssue(
          'E_RETIRED_FORT_PRESENT',
          `Overlay pair "${pair.id}" targets retired building "${pair.buildingId}".`,
          { buildingId: pair.buildingId, targetId: pair.id },
        ),
      );
    }
    for (const side of [pair.from, pair.to]) {
      if (isRetiredTownRoom(side.roomId) || isRetiredTownBuilding(side.buildingId)) {
        issues.push(
          makeIssue(
            'E_RETIRED_FORT_PRESENT',
            `Overlay pair "${pair.id}" references retired room/building "${side.roomId}".`,
            { buildingId: side.buildingId, roomId: side.roomId, doorwayId: side.doorway.id },
          ),
        );
      }
      if (side.buildingId !== pair.buildingId) {
        issues.push(
          makeIssue(
            'E_INVALID_OVERLAY_PAIR',
            `Overlay pair "${pair.id}" has mismatched buildingId "${side.buildingId}" (expected "${pair.buildingId}").`,
            { buildingId: side.buildingId, roomId: side.roomId, doorwayId: side.doorway.id },
          ),
        );
      }
      if (side.doorway.targetKind !== 'room') {
        issues.push(
          makeIssue(
            'E_INVALID_OVERLAY_PAIR',
            `Overlay pair "${pair.id}" doorway "${side.doorway.id}" must use targetKind "room".`,
            { buildingId: side.buildingId, roomId: side.roomId, doorwayId: side.doorway.id },
          ),
        );
      }
    }

    if (pair.from.roomId === pair.to.roomId) {
      issues.push(
        makeIssue(
          'E_INVALID_OVERLAY_PAIR',
          `Overlay pair "${pair.id}" connects room "${pair.from.roomId}" to itself.`,
          { buildingId: pair.buildingId, roomId: pair.from.roomId },
        ),
      );
    }

    if (
      pair.from.doorway.targetRoomId !== pair.to.roomId ||
      pair.to.doorway.targetRoomId !== pair.from.roomId
    ) {
      issues.push(
        makeIssue(
          'E_INVALID_OVERLAY_PAIR',
          `Overlay pair "${pair.id}" has non-reciprocal room targets.`,
          {
            buildingId: pair.buildingId,
            roomId: pair.from.roomId,
            doorwayId: pair.from.doorway.id,
            targetId: pair.to.roomId,
          },
        ),
      );
    }

    const expectedOpposite = OPPOSITE_CARDINAL_DIRECTIONS.get(pair.from.doorway.direction);
    if (expectedOpposite === undefined || pair.to.doorway.direction !== expectedOpposite) {
      issues.push(
        makeIssue(
          'E_INVALID_OVERLAY_PAIR',
          `Overlay pair "${pair.id}" directions (${pair.from.doorway.direction} / ${pair.to.doorway.direction}) must be opposite cardinal directions.`,
          {
            buildingId: pair.buildingId,
            roomId: pair.from.roomId,
            doorwayId: pair.from.doorway.id,
            targetId: pair.to.doorway.id,
          },
        ),
      );
    }
  }

  const expectedEntries = overlays.pairs.flatMap((pair) => [pair.from, pair.to]);
  const entriesConsistent =
    overlays.entries.length === expectedEntries.length &&
    expectedEntries.every((expected, index) => {
      const actual = overlays.entries[index];
      return actual !== undefined && entriesMatch(actual, expected);
    });
  if (!entriesConsistent) {
    issues.push(
      makeIssue(
        'E_INVALID_OVERLAY_PAIR',
        'Overlay set entries do not match flattened pairs.',
      ),
    );
  }

  const seenIdsByRoom = new Map<string, Set<string>>();
  const groupedEntries = new Map<string, TownRoomDoorway[]>();
  for (const entry of overlays.entries) {
    const seen = seenIdsByRoom.get(entry.roomId) ?? new Set<string>();
    if (seen.has(entry.doorway.id)) {
      issues.push(
        makeIssue(
          'E_DUPLICATE_DOORWAY_ID',
          `Duplicate overlay doorway id "${entry.doorway.id}" in room "${entry.roomId}".`,
          { buildingId: entry.buildingId, roomId: entry.roomId, doorwayId: entry.doorway.id },
        ),
      );
    } else {
      seen.add(entry.doorway.id);
      seenIdsByRoom.set(entry.roomId, seen);
    }
    const list = groupedEntries.get(entry.roomId);
    if (list !== undefined) {
      list.push(entry.doorway);
    } else {
      groupedEntries.set(entry.roomId, [entry.doorway]);
    }
  }

  const byRoomKeys = Object.keys(overlays.byRoomId);
  let byRoomConsistent = byRoomKeys.length === groupedEntries.size;
  if (byRoomConsistent) {
    for (const [roomId, expectedDoorways] of groupedEntries) {
      if (!Object.hasOwn(overlays.byRoomId, roomId)) {
        byRoomConsistent = false;
        break;
      }
      const actualDoorways = overlays.byRoomId[roomId];
      if (
        actualDoorways === undefined ||
        actualDoorways.length !== expectedDoorways.length ||
        !expectedDoorways.every((d, i) => {
          const other = actualDoorways[i];
          return other !== undefined && doorwaysMatch(d, other);
        })
      ) {
        byRoomConsistent = false;
        break;
      }
    }
  }
  if (!byRoomConsistent) {
    issues.push(
      makeIssue(
        'E_INVALID_OVERLAY_PAIR',
        'Overlay set byRoomId index does not match entries.',
      ),
    );
  }

  if (rooms !== undefined) {
    const roomMap = new Map<string, TownRoomLayout>(Object.entries(rooms));
    for (const entry of overlays.entries) {
      const room = roomMap.get(entry.roomId);
      if (room === undefined) {
        issues.push(
          makeIssue(
            'E_INVALID_OVERLAY_PAIR',
            `Overlay doorway "${entry.doorway.id}" references missing room "${entry.roomId}".`,
            { buildingId: entry.buildingId, roomId: entry.roomId, doorwayId: entry.doorway.id },
          ),
        );
      } else {
        if (room.buildingId !== entry.buildingId) {
          issues.push(
            makeIssue(
              'E_CROSS_BUILDING_DOORWAY',
              `Overlay doorway "${entry.doorway.id}" expects building "${entry.buildingId}", but room "${room.id}" belongs to "${room.buildingId}".`,
              {
                buildingId: entry.buildingId,
                roomId: entry.roomId,
                doorwayId: entry.doorway.id,
                targetId: room.buildingId,
              },
            ),
          );
        }
        if (!isRectInBounds(entry.doorway, room.sizeW, room.sizeH)) {
          issues.push(
            makeIssue(
              'E_DOORWAY_OUT_OF_BOUNDS',
              `Overlay doorway "${entry.doorway.id}" exceeds room "${room.id}" bounds (${String(room.sizeW)}x${String(room.sizeH)}).`,
              { buildingId: entry.buildingId, roomId: entry.roomId, doorwayId: entry.doorway.id },
            ),
          );
        }
        for (const existing of room.doorways) {
          if (existing.id === entry.doorway.id) {
            if (!doorwaysMatch(existing, entry.doorway)) {
              issues.push(
                makeIssue(
                  'E_DUPLICATE_DOORWAY_ID',
                  `Room "${room.id}" already defines conflicting doorway "${existing.id}".`,
                  { buildingId: entry.buildingId, roomId: room.id, doorwayId: existing.id },
                ),
              );
            }
          } else if (rectsOverlap(entry.doorway, existing)) {
            issues.push(
              makeIssue(
                'E_DOORWAY_RECT_OVERLAP',
                `Overlay doorway "${entry.doorway.id}" overlaps existing doorway "${existing.id}" in room "${room.id}".`,
                {
                  buildingId: entry.buildingId,
                  roomId: room.id,
                  doorwayId: entry.doorway.id,
                  targetId: existing.id,
                },
              ),
            );
          }
        }
        for (const area of room.touchAreas) {
          if (rectsOverlap(entry.doorway, area)) {
            issues.push(
              makeIssue(
                'E_OVERLAY_TOUCH_AREA_OVERLAP',
                `Overlay doorway "${entry.doorway.id}" overlaps touch area "${area.id}" in room "${room.id}".`,
                {
                  buildingId: entry.buildingId,
                  roomId: room.id,
                  doorwayId: entry.doorway.id,
                  targetId: area.id,
                },
              ),
            );
          }
        }
      }

      const targetRoomId = entry.doorway.targetRoomId;
      const targetRoom = targetRoomId === null ? undefined : roomMap.get(targetRoomId);
      if (targetRoom === undefined) {
        issues.push(
          makeIssue(
            'E_INVALID_DOORWAY_TARGET',
            `Overlay doorway "${entry.doorway.id}" targets missing room "${String(targetRoomId)}".`,
            {
              buildingId: entry.buildingId,
              roomId: entry.roomId,
              doorwayId: entry.doorway.id,
              targetId: targetRoomId,
            },
          ),
        );
      } else if (targetRoom.buildingId !== entry.buildingId) {
        issues.push(
          makeIssue(
            'E_CROSS_BUILDING_DOORWAY',
            `Overlay doorway "${entry.doorway.id}" crosses from building "${entry.buildingId}" to "${targetRoom.buildingId}".`,
            {
              buildingId: entry.buildingId,
              roomId: entry.roomId,
              doorwayId: entry.doorway.id,
              targetId: targetRoom.id,
            },
          ),
        );
      }
    }
  }

  if (signs !== undefined) {
    for (const entry of overlays.entries) {
      const labelKey = entry.doorway.labelKey;
      if (labelKey !== null && !Object.hasOwn(signs, labelKey)) {
        issues.push(
          makeIssue(
            'E_MISSING_DOORWAY_SIGN',
            `Overlay doorway "${entry.doorway.id}" references missing sign key "${labelKey}".`,
            {
              buildingId: entry.buildingId,
              roomId: entry.roomId,
              doorwayId: entry.doorway.id,
              targetId: labelKey,
            },
          ),
        );
      }
    }
  }

  return issues;
}

/**
 * Validates the active Town map graph and all building room topologies,
 * including retired fort exclusion, reachability from each building's entry
 * room, return paths to `townMap`, doorway bounds/overlaps, sign keys, and
 * `colmado_interior`'s `door_to_town_map` compatibility.
 */
export function validateActiveTownTopology(
  layout: TownLayout,
  rooms: Readonly<Record<string, TownRoomLayout>>,
  options?: TownTopologyValidationOptions,
): TownTopologyValidationResult {
  const issues: TopologyValidationIssue[] = [];
  const requireReciprocal = options?.requireReciprocalRoomDoorways !== false;
  const requireColmado = options?.requireColmadoDoorCompatibility !== false;
  const signs = options?.signs;

  const roomEntries = Object.entries(rooms);
  const roomMap = new Map<string, TownRoomLayout>(roomEntries);
  const nodeIds = new Set<string>();
  const buildingIds = new Set<string>();
  const streetIds = new Set<string>();

  for (const node of layout.nodes) {
    if (nodeIds.has(node.id)) {
      issues.push(
        makeIssue(
          'E_DUPLICATE_ENTITY_ID',
          `Duplicate node id "${node.id}" in active layout.`,
          { targetId: node.id },
        ),
      );
    } else {
      nodeIds.add(node.id);
    }
  }

  for (const building of layout.buildings) {
    if (buildingIds.has(building.id)) {
      issues.push(
        makeIssue(
          'E_DUPLICATE_ENTITY_ID',
          `Duplicate building id "${building.id}" in active layout.`,
          { buildingId: building.id },
        ),
      );
    } else {
      buildingIds.add(building.id);
    }
  }

  for (const street of layout.streets) {
    if (streetIds.has(street.id)) {
      issues.push(
        makeIssue(
          'E_DUPLICATE_ENTITY_ID',
          `Duplicate street id "${street.id}" in active layout.`,
          { targetId: street.id },
        ),
      );
    } else {
      streetIds.add(street.id);
    }
  }

  const seenEmbeddedRoomIds = new Set<string>();
  for (const [roomKey, room] of roomEntries) {
    if (roomKey !== room.id) {
      issues.push(
        makeIssue(
          'E_ROOM_KEY_MISMATCH',
          `Room record key "${roomKey}" does not match embedded room.id "${room.id}".`,
          { buildingId: room.buildingId, roomId: roomKey, targetId: room.id },
        ),
      );
    }
    if (seenEmbeddedRoomIds.has(room.id)) {
      issues.push(
        makeIssue(
          'E_DUPLICATE_ENTITY_ID',
          `Duplicate embedded room.id "${room.id}" found at room key "${roomKey}".`,
          { buildingId: room.buildingId, roomId: roomKey, targetId: room.id },
        ),
      );
    }
    seenEmbeddedRoomIds.add(room.id);
  }

  // 1. Retired fort check
  for (const building of layout.buildings) {
    if (isRetiredTownBuilding(building.id)) {
      issues.push(
        makeIssue(
          'E_RETIRED_FORT_PRESENT',
          `Retired fort building "${building.id}" is still present in active layout.`,
          { buildingId: building.id },
        ),
      );
    }
  }
  for (const node of layout.nodes) {
    if (isRetiredTownNode(node.id)) {
      issues.push(
        makeIssue(
          'E_RETIRED_FORT_PRESENT',
          `Retired fort node "${node.id}" is still present in active layout.`,
          { targetId: node.id },
        ),
      );
    }
  }
  for (const street of layout.streets) {
    if (
      isRetiredTownStreet(street.id) ||
      isRetiredTownNode(street.fromNodeId) ||
      isRetiredTownNode(street.toNodeId)
    ) {
      issues.push(
        makeIssue(
          'E_RETIRED_FORT_PRESENT',
          `Retired fort street "${street.id}" is still present in active layout.`,
          { targetId: street.id },
        ),
      );
    }
  }
  for (const [roomKey, room] of roomMap) {
    if (
      isRetiredTownRoom(roomKey) ||
      isRetiredTownRoom(room.id) ||
      isRetiredTownBuilding(room.buildingId)
    ) {
      issues.push(
        makeIssue(
          'E_RETIRED_FORT_PRESENT',
          `Retired fort room "${roomKey}" is still present in active rooms.`,
          { buildingId: room.buildingId, roomId: roomKey },
        ),
      );
    }
    for (const doorway of room.doorways) {
      if (doorway.targetRoomId !== null && isRetiredTownRoom(doorway.targetRoomId)) {
        issues.push(
          makeIssue(
            'E_RETIRED_FORT_PRESENT',
            `Doorway "${doorway.id}" in room "${roomKey}" targets retired room "${doorway.targetRoomId}".`,
            {
              buildingId: room.buildingId,
              roomId: roomKey,
              doorwayId: doorway.id,
              targetId: doorway.targetRoomId,
            },
          ),
        );
      }
    }
  }

  // 2. Town map node/street integrity and connectivity
  for (const building of layout.buildings) {
    if (!nodeIds.has(building.nodeId)) {
      issues.push(
        makeIssue(
          'E_MISSING_BUILDING_NODE',
          `Building "${building.id}" references missing node "${building.nodeId}".`,
          { buildingId: building.id, targetId: building.nodeId },
        ),
      );
    }
  }

  const streetAdj = new Map<string, string[]>();
  for (const street of layout.streets) {
    const hasFrom = nodeIds.has(street.fromNodeId);
    const hasTo = nodeIds.has(street.toNodeId);
    if (!hasFrom) {
      issues.push(
        makeIssue(
          'E_MISSING_STREET_NODE',
          `Street "${street.id}" references missing node "${street.fromNodeId}".`,
          { targetId: street.fromNodeId },
        ),
      );
    }
    if (!hasTo) {
      issues.push(
        makeIssue(
          'E_MISSING_STREET_NODE',
          `Street "${street.id}" references missing node "${street.toNodeId}".`,
          { targetId: street.toNodeId },
        ),
      );
    }
    if (hasFrom && hasTo) {
      const fromNeighbors = streetAdj.get(street.fromNodeId) ?? [];
      fromNeighbors.push(street.toNodeId);
      streetAdj.set(street.fromNodeId, fromNeighbors);

      const toNeighbors = streetAdj.get(street.toNodeId) ?? [];
      toNeighbors.push(street.fromNodeId);
      streetAdj.set(street.toNodeId, toNeighbors);
    }
  }

  if (layout.buildings.length >= 1) {
    const anchorBuilding = layout.buildings.find((b) => nodeIds.has(b.nodeId));
    if (anchorBuilding !== undefined) {
      const reachableNodes = bfsReachable(
        [anchorBuilding.nodeId],
        (id) => streetAdj.get(id) ?? [],
      );
      for (const building of layout.buildings) {
        if (nodeIds.has(building.nodeId) && !reachableNodes.has(building.nodeId)) {
          issues.push(
            makeIssue(
              'E_DISCONNECTED_TOWN_MAP',
              `Building "${building.id}" at node "${building.nodeId}" is unreachable on the town map.`,
              { buildingId: building.id, targetId: building.nodeId },
            ),
          );
        }
      }
    }
  }

  // 3. Entry room checks & 4. Unknown building checks
  for (const building of layout.buildings) {
    const entryRoom = roomMap.get(building.entryRoomId);
    if (
      entryRoom === undefined ||
      entryRoom.id !== building.entryRoomId ||
      entryRoom.buildingId !== building.id
    ) {
      issues.push(
        makeIssue(
          'E_MISSING_ENTRY_ROOM',
          `Building "${building.id}" entryRoomId "${building.entryRoomId}" is missing or belongs to another building.`,
          { buildingId: building.id, roomId: building.entryRoomId },
        ),
      );
    }
  }

  for (const [roomKey, room] of roomMap) {
    if (!buildingIds.has(room.buildingId)) {
      issues.push(
        makeIssue(
          'E_UNKNOWN_BUILDING',
          `Room "${roomKey}" references unknown building "${room.buildingId}".`,
          { buildingId: room.buildingId, roomId: roomKey },
        ),
      );
    }
  }

  // 5-12. Per-room doorway checks & summary counts
  let totalDoorwayCount = 0;
  let roomEdgeCount = 0;
  let townMapExitCount = 0;
  const reverseSameBuildingAdj = new Map<string, string[]>();
  const mapExitRoomIds: string[] = [];

  for (const [roomKey, room] of roomMap) {
    const seenIds = new Set<string>();
    let hasMapExit = false;

    for (let i = 0; i < room.doorways.length; i += 1) {
      const doorway = room.doorways[i];
      if (doorway === undefined) continue;
      totalDoorwayCount += 1;

      if (seenIds.has(doorway.id)) {
        issues.push(
          makeIssue(
            'E_DUPLICATE_DOORWAY_ID',
            `Room "${roomKey}" has duplicate doorway id "${doorway.id}".`,
            { buildingId: room.buildingId, roomId: roomKey, doorwayId: doorway.id },
          ),
        );
      } else {
        seenIds.add(doorway.id);
      }

      if (!isRectInBounds(doorway, room.sizeW, room.sizeH)) {
        issues.push(
          makeIssue(
            'E_DOORWAY_OUT_OF_BOUNDS',
            `Doorway "${doorway.id}" in room "${roomKey}" is outside room bounds (${String(room.sizeW)}x${String(room.sizeH)}).`,
            { buildingId: room.buildingId, roomId: roomKey, doorwayId: doorway.id },
          ),
        );
      }

      for (let j = i + 1; j < room.doorways.length; j += 1) {
        const other = room.doorways[j];
        if (other !== undefined && rectsOverlap(doorway, other)) {
          issues.push(
            makeIssue(
              'E_DOORWAY_RECT_OVERLAP',
              `Doorway "${doorway.id}" overlaps doorway "${other.id}" in room "${roomKey}".`,
              {
                buildingId: room.buildingId,
                roomId: roomKey,
                doorwayId: doorway.id,
                targetId: other.id,
              },
            ),
          );
        }
      }

      if (signs !== undefined && doorway.labelKey !== null && !Object.hasOwn(signs, doorway.labelKey)) {
        issues.push(
          makeIssue(
            'E_MISSING_DOORWAY_SIGN',
            `Doorway "${doorway.id}" in room "${roomKey}" references missing sign "${doorway.labelKey}".`,
            {
              buildingId: room.buildingId,
              roomId: roomKey,
              doorwayId: doorway.id,
              targetId: doorway.labelKey,
            },
          ),
        );
      }

      if (doorway.targetKind === 'townMap') {
        townMapExitCount += 1;
        hasMapExit = true;
        if (doorway.targetRoomId !== null) {
          issues.push(
            makeIssue(
              'E_INVALID_DOORWAY_TARGET',
              `townMap doorway "${doorway.id}" in room "${roomKey}" must not specify targetRoomId.`,
              {
                buildingId: room.buildingId,
                roomId: roomKey,
                doorwayId: doorway.id,
                targetId: doorway.targetRoomId,
              },
            ),
          );
        }
      } else {
        roomEdgeCount += 1;
        const targetRoomId = doorway.targetRoomId;
        const targetRoom =
          targetRoomId === null ? undefined : roomMap.get(targetRoomId);
        if (
          targetRoomId === null ||
          targetRoomId === roomKey ||
          targetRoom === undefined ||
          targetRoom.id !== targetRoomId
        ) {
          issues.push(
            makeIssue(
              'E_INVALID_DOORWAY_TARGET',
              `Room doorway "${doorway.id}" in room "${roomKey}" has invalid targetRoomId "${String(targetRoomId)}".`,
              {
                buildingId: room.buildingId,
                roomId: roomKey,
                doorwayId: doorway.id,
                targetId: targetRoomId,
              },
            ),
          );
        } else {
          if (targetRoom.buildingId !== room.buildingId) {
            issues.push(
              makeIssue(
                'E_CROSS_BUILDING_DOORWAY',
                `Doorway "${doorway.id}" in room "${roomKey}" (${room.buildingId}) crosses into room "${targetRoomId}" (${targetRoom.buildingId}).`,
                {
                  buildingId: room.buildingId,
                  roomId: roomKey,
                  doorwayId: doorway.id,
                  targetId: targetRoomId,
                },
              ),
            );
          } else {
            const callers = reverseSameBuildingAdj.get(targetRoomId) ?? [];
            callers.push(roomKey);
            reverseSameBuildingAdj.set(targetRoomId, callers);
          }

          if (requireReciprocal) {
            const hasBack = targetRoom.doorways.some(
              (candidate) =>
                candidate.targetKind === 'room' && candidate.targetRoomId === roomKey,
            );
            if (!hasBack) {
              issues.push(
                makeIssue(
                  'E_NON_RECIPROCAL_DOORWAY',
                  `Room "${roomKey}" links to "${targetRoomId}" via "${doorway.id}" without a reciprocal doorway back.`,
                  {
                    buildingId: room.buildingId,
                    roomId: roomKey,
                    doorwayId: doorway.id,
                    targetId: targetRoomId,
                  },
                ),
              );
            }
          }
        }
      }
    }

    if (hasMapExit) {
      mapExitRoomIds.push(roomKey);
    }
  }

  if (requireColmado) {
    const colmado = roomMap.get('colmado_interior');
    if (colmado !== undefined) {
      const colmadoExit = colmado.doorways.find((d) => d.id === 'door_to_town_map');
      if (
        colmadoExit === undefined ||
        colmadoExit.targetKind !== 'townMap' ||
        colmadoExit.direction !== 'exit'
      ) {
        issues.push(
          makeIssue(
            'E_COLMADO_EXIT_INCOMPATIBLE',
            'colmado_interior must keep doorway "door_to_town_map" with targetKind "townMap" and direction "exit".',
            {
              buildingId: colmado.buildingId,
              roomId: 'colmado_interior',
              doorwayId: 'door_to_town_map',
            },
          ),
        );
      }
    }
  }

  // 13-14. Building interior reachability & return-to-map checks
  const roomsByBuilding = new Map<string, string[]>();
  for (const [roomKey, room] of roomMap) {
    const list = roomsByBuilding.get(room.buildingId) ?? [];
    list.push(roomKey);
    roomsByBuilding.set(room.buildingId, list);
  }

  const returningRooms = bfsReachable(
    mapExitRoomIds,
    (roomKey) => reverseSameBuildingAdj.get(roomKey) ?? [],
  );

  const buildingReportEntries: [string, BuildingTopologyReport][] = [];

  for (const building of layout.buildings) {
    const roomIds = roomsByBuilding.get(building.id) ?? [];
    const entryRoom = roomMap.get(building.entryRoomId);
    const canStartFromEntry =
      entryRoom !== undefined &&
      entryRoom.id === building.entryRoomId &&
      entryRoom.buildingId === building.id;

    const reachableSet = canStartFromEntry
      ? bfsReachable([building.entryRoomId], (roomKey) => {
          const current = roomMap.get(roomKey);
          if (current === undefined) return [];
          const nextIds: string[] = [];
          for (const doorway of current.doorways) {
            if (doorway.targetKind === 'room' && doorway.targetRoomId !== null) {
              const target = roomMap.get(doorway.targetRoomId);
              if (
                target !== undefined &&
                target.id === doorway.targetRoomId &&
                target.buildingId === building.id
              ) {
                nextIds.push(doorway.targetRoomId);
              }
            }
          }
          return nextIds;
        })
      : new Set<string>();

    const reachableRoomIds = roomIds.filter((id) => reachableSet.has(id));
    const unreachableRoomIds = roomIds.filter((id) => !reachableSet.has(id));
    const roomsReturningToMap = roomIds.filter((id) => returningRooms.has(id));
    const trappedRoomIds = roomIds.filter((id) => !returningRooms.has(id));

    for (const unreachableId of unreachableRoomIds) {
      issues.push(
        makeIssue(
          'E_UNREACHABLE_FROM_ENTRY',
          `Room "${unreachableId}" in building "${building.id}" is unreachable from entry room "${building.entryRoomId}".`,
          {
            buildingId: building.id,
            roomId: unreachableId,
            targetId: building.entryRoomId,
          },
        ),
      );
    }

    for (const trappedId of trappedRoomIds) {
      issues.push(
        makeIssue(
          'E_NO_RETURN_TO_TOWN_MAP',
          `Room "${trappedId}" in building "${building.id}" has no path back to the town map.`,
          { buildingId: building.id, roomId: trappedId },
        ),
      );
    }

    buildingReportEntries.push([
      building.id,
      {
        buildingId: building.id,
        entryRoomId: building.entryRoomId,
        roomIds,
        reachableRoomIds,
        unreachableRoomIds,
        roomsReturningToMap,
        trappedRoomIds,
      },
    ]);
  }

  const buildingReports: Readonly<Record<string, BuildingTopologyReport>> =
    Object.fromEntries(buildingReportEntries);

  for (const [roomKey, room] of roomMap) {
    if (!buildingIds.has(room.buildingId) && !returningRooms.has(roomKey)) {
      issues.push(
        makeIssue(
          'E_NO_RETURN_TO_TOWN_MAP',
          `Room "${roomKey}" has no path back to the town map.`,
          { buildingId: room.buildingId, roomId: roomKey },
        ),
      );
    }
  }

  return {
    ok: issues.length === 0,
    issues,
    summary: {
      activeBuildingCount: layout.buildings.length,
      activeRoomCount: roomMap.size,
      totalDoorwayCount,
      roomEdgeCount,
      townMapExitCount,
      buildingReports,
    },
  };
}
