import { TownPackLoader, type LoadedTownPack } from '@coqui/content';
import {
  makeTownRoomDoorway,
  type TownRoomDoorway,
  type TownRoomLayout,
} from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  applyDoorwayOverlaysToRoom,
  applyTownDoorwayOverlays,
  BEACH_RECIPROCAL_DOORWAY_PAIR,
  filterActiveTownLayout,
  filterActiveTownRooms,
  getDoorwayOverlaysForRoom,
  PARK_RECIPROCAL_DOORWAY_PAIR,
  prepareActiveTownPack,
  prepareActiveTownTopology,
  RETIRED_TOWN_BUILDING_IDS,
  RETIRED_TOWN_NODE_IDS,
  RETIRED_TOWN_ROOM_IDS,
  RETIRED_TOWN_STREET_IDS,
  TOWN_DOORWAY_OVERLAY_ENTRIES,
  TOWN_DOORWAY_OVERLAY_PAIRS,
  TOWN_DOORWAY_OVERLAYS,
  TOWN_OVERLAY_SCHEMA_VERSION,
  validateActiveTownTopology,
  validateDoorwayOverlaySet,
  type TownDoorwayOverlaySet,
} from '../src/index.ts';
import { readRepoText } from './repo.ts';

function getRoom(rooms: Readonly<Record<string, TownRoomLayout>>, id: string): TownRoomLayout {
  const room = rooms[id];
  if (room === undefined) {
    throw new Error(`Expected room "${id}" in test fixture.`);
  }
  return room;
}

function replaceRoom(
  rooms: Readonly<Record<string, TownRoomLayout>>,
  id: string,
  updater: (room: TownRoomLayout) => TownRoomLayout,
): Readonly<Record<string, TownRoomLayout>> {
  return {
    ...rooms,
    [id]: updater(getRoom(rooms, id)),
  };
}

async function loadCanonicalPack(code: 'es' | 'ar' | 'fr'): Promise<LoadedTownPack> {
  const loader = new TownPackLoader(readRepoText);
  return loader.load(code);
}

describe('Town doorway overlays & active topology validation', () => {
  it('defines exactly 2 reciprocal doorway pairs (4 entries) with valid bounds, signs, and no overlaps', async () => {
    const pack = await loadCanonicalPack('es');

    expect(TOWN_DOORWAY_OVERLAYS.schemaVersion).toBe(TOWN_OVERLAY_SCHEMA_VERSION);
    expect(TOWN_DOORWAY_OVERLAY_PAIRS).toHaveLength(2);
    expect(TOWN_DOORWAY_OVERLAY_ENTRIES).toHaveLength(4);
    expect(TOWN_DOORWAY_OVERLAY_PAIRS).toEqual([
      BEACH_RECIPROCAL_DOORWAY_PAIR,
      PARK_RECIPROCAL_DOORWAY_PAIR,
    ]);

    expect(getDoorwayOverlaysForRoom('beach_shore').map((d) => d.id)).toEqual([
      'door_to_beach_shade',
    ]);
    expect(getDoorwayOverlaysForRoom('beach_shade').map((d) => d.id)).toEqual([
      'door_to_beach_shore',
    ]);
    expect(getDoorwayOverlaysForRoom('park_path').map((d) => d.id)).toEqual([
      'door_to_park_grounds',
    ]);
    expect(getDoorwayOverlaysForRoom('park_grounds').map((d) => d.id)).toEqual([
      'door_to_park_path',
    ]);
    expect(getDoorwayOverlaysForRoom('colmado_interior')).toEqual([]);

    expect(BEACH_RECIPROCAL_DOORWAY_PAIR.from.doorway.direction).toBe('east');
    expect(BEACH_RECIPROCAL_DOORWAY_PAIR.to.doorway.direction).toBe('west');
    expect(PARK_RECIPROCAL_DOORWAY_PAIR.from.doorway.direction).toBe('east');
    expect(PARK_RECIPROCAL_DOORWAY_PAIR.to.doorway.direction).toBe('west');

    const overlayIssues = validateDoorwayOverlaySet(
      TOWN_DOORWAY_OVERLAYS,
      pack.rooms,
      pack.signs,
    );
    expect(overlayIssues).toEqual([]);
  });

  it('flags retired fort on raw es pack and unreachable beach/park secondary rooms before overlays', async () => {
    const pack = await loadCanonicalPack('es');

    const rawValidation = validateActiveTownTopology(pack.layout, pack.rooms, {
      signs: pack.signs,
    });
    expect(rawValidation.ok).toBe(false);
    expect(rawValidation.issues.some((issue) => issue.code === 'E_RETIRED_FORT_PRESENT')).toBe(
      true,
    );

    const filteredLayout = filterActiveTownLayout(pack.layout);
    const filteredRooms = filterActiveTownRooms(pack.rooms);
    const withoutOverlays = validateActiveTownTopology(filteredLayout, filteredRooms, {
      signs: pack.signs,
    });
    expect(withoutOverlays.ok).toBe(false);

    const unreachableRooms = withoutOverlays.issues
      .filter((issue) => issue.code === 'E_UNREACHABLE_FROM_ENTRY')
      .map((issue) => issue.roomId)
      .sort();
    expect(unreachableRooms).toEqual(['beach_shade', 'park_grounds']);
  });

  it('prepares active Spanish Town topology non-mutatingly, idempotently, and passes full validation', async () => {
    const pack = await loadCanonicalPack('es');
    const beachShoreDoorwaysBefore = getRoom(pack.rooms, 'beach_shore').doorways.length;
    const parkPathDoorwaysBefore = getRoom(pack.rooms, 'park_path').doorways.length;

    const active = prepareActiveTownTopology(pack.layout, pack.rooms);
    expect(active.excludedBuildingIds).toEqual([...RETIRED_TOWN_BUILDING_IDS]);
    expect([...active.excludedRoomIds].sort()).toEqual([...RETIRED_TOWN_ROOM_IDS].sort());
    expect(active.appliedOverlayCount).toBe(4);

    // Input pack remains unmutated
    expect(pack.layout.buildings).toHaveLength(15);
    expect(Object.keys(pack.rooms)).toHaveLength(25);
    expect(getRoom(pack.rooms, 'beach_shore').doorways).toHaveLength(beachShoreDoorwaysBefore);
    expect(getRoom(pack.rooms, 'park_path').doorways).toHaveLength(parkPathDoorwaysBefore);

    // Retired fort entities removed
    expect(active.layout.buildings).toHaveLength(14);
    expect(active.layout.nodes).toHaveLength(14);
    expect(active.layout.streets).toHaveLength(17);
    expect(Object.keys(active.rooms)).toHaveLength(23);
    for (const retiredNode of RETIRED_TOWN_NODE_IDS) {
      expect(active.layout.nodes.some((n) => n.id === retiredNode)).toBe(false);
    }
    for (const retiredStreet of RETIRED_TOWN_STREET_IDS) {
      expect(active.layout.streets.some((s) => s.id === retiredStreet)).toBe(false);
    }
    for (const retiredRoom of RETIRED_TOWN_ROOM_IDS) {
      expect(active.rooms[retiredRoom]).toBeUndefined();
    }

    // Colmado exit preserved
    const colmado = getRoom(active.rooms, 'colmado_interior');
    const colmadoExit = colmado.doorways.find((d) => d.id === 'door_to_town_map');
    expect(colmadoExit).toBeDefined();
    expect(colmadoExit?.targetKind).toBe('townMap');
    expect(colmadoExit?.direction).toBe('exit');

    // Full validation passes cleanly
    const result = validateActiveTownTopology(active.layout, active.rooms, {
      signs: pack.signs,
    });
    expect(result.issues).toEqual([]);
    expect(result.ok).toBe(true);
    expect(result.summary.activeBuildingCount).toBe(14);
    expect(result.summary.activeRoomCount).toBe(23);
    for (const report of Object.values(result.summary.buildingReports)) {
      expect(report.unreachableRoomIds).toEqual([]);
      expect(report.trappedRoomIds).toEqual([]);
    }

    // Overlay set also validates cleanly against already-overlaid active rooms
    expect(validateDoorwayOverlaySet(TOWN_DOORWAY_OVERLAYS, active.rooms, pack.signs)).toEqual([]);

    // prepareActiveTownPack and idempotency
    const preparedPack = prepareActiveTownPack(pack);
    expect(preparedPack.layout).toEqual(active.layout);
    expect(preparedPack.rooms).toEqual(active.rooms);

    const secondPass = prepareActiveTownTopology(active.layout, active.rooms);
    expect(secondPass.appliedOverlayCount).toBe(0);
    expect(secondPass.rooms).toEqual(active.rooms);

    // Retired room receives no overlays
    const fortApproach = getRoom(pack.rooms, 'fort_approach');
    expect(applyDoorwayOverlaysToRoom(fortApproach)).toBe(fortApproach);

    // Conflicting duplicate doorway id throws
    const conflictingRoom: TownRoomLayout = {
      ...getRoom(pack.rooms, 'beach_shore'),
      doorways: [
        ...getRoom(pack.rooms, 'beach_shore').doorways,
        makeTownRoomDoorway({
          id: 'door_to_beach_shade',
          targetKind: 'room',
          targetRoomId: 'beach_shade',
          x: 10,
          y: 296,
          w: 32,
          h: 52,
          direction: 'west',
        }),
      ],
    };
    expect(() => applyDoorwayOverlaysToRoom(conflictingRoom)).toThrow(/Conflicting doorway/);

    // Building mismatch throws
    const mismatchedRoom: TownRoomLayout = {
      ...getRoom(pack.rooms, 'beach_shore'),
      buildingId: 'town_park',
    };
    expect(() => applyDoorwayOverlaysToRoom(mismatchedRoom)).toThrow(/expects building/);
  });

  it('leaves ar and fr packs completely unaffected by overlays', async () => {
    for (const code of ['ar', 'fr'] as const) {
      const pack = await loadCanonicalPack(code);
      const active = prepareActiveTownTopology(pack.layout, pack.rooms);
      expect(active.excludedBuildingIds).toEqual([]);
      expect(active.excludedRoomIds).toEqual([]);
      expect(active.appliedOverlayCount).toBe(0);
      expect(active.layout).toEqual(pack.layout);
      expect(active.rooms).toEqual(pack.rooms);

      const preparedPack = prepareActiveTownPack(pack);
      expect(preparedPack.layout).toEqual(pack.layout);
      expect(preparedPack.rooms).toEqual(pack.rooms);
    }
  });

  it('reports every topology and overlay validation fault code under planted fault injections', async () => {
    const pack = await loadCanonicalPack('es');
    const active = prepareActiveTownTopology(pack.layout, pack.rooms);

    // 1. E_RETIRED_FORT_PRESENT
    const withFort = validateActiveTownTopology(pack.layout, active.rooms);
    expect(withFort.issues.some((i) => i.code === 'E_RETIRED_FORT_PRESENT')).toBe(true);

    // 2. E_UNREACHABLE_FROM_ENTRY
    const noParkDoor = replaceRoom(active.rooms, 'park_path', (room) => ({
      ...room,
      doorways: room.doorways.filter((d) => d.id !== 'door_to_park_grounds'),
    }));
    expect(
      validateActiveTownTopology(active.layout, noParkDoor, {
        requireReciprocalRoomDoorways: false,
      }).issues.some((i) => i.code === 'E_UNREACHABLE_FROM_ENTRY'),
    ).toBe(true);

    // 3. E_NO_RETURN_TO_TOWN_MAP
    const noExitGrounds = replaceRoom(active.rooms, 'park_grounds', (room) => ({
      ...room,
      doorways: room.doorways.filter((d) => d.targetKind !== 'townMap'),
    }));
    const noExitBoth = replaceRoom(noExitGrounds, 'park_path', (room) => ({
      ...room,
      doorways: room.doorways.filter((d) => d.targetKind !== 'townMap'),
    }));
    expect(
      validateActiveTownTopology(active.layout, noExitBoth).issues.some(
        (i) => i.code === 'E_NO_RETURN_TO_TOWN_MAP',
      ),
    ).toBe(true);

    // 4. E_NON_RECIPROCAL_DOORWAY
    expect(
      validateActiveTownTopology(active.layout, noParkDoor).issues.some(
        (i) => i.code === 'E_NON_RECIPROCAL_DOORWAY',
      ),
    ).toBe(true);

    // 5. E_COLMADO_EXIT_INCOMPATIBLE
    const brokenColmado = replaceRoom(active.rooms, 'colmado_interior', (room) => ({
      ...room,
      doorways: room.doorways.map((d) =>
        d.id === 'door_to_town_map' ? { ...d, direction: 'south' as const } : d,
      ),
    }));
    expect(
      validateActiveTownTopology(active.layout, brokenColmado).issues.some(
        (i) => i.code === 'E_COLMADO_EXIT_INCOMPATIBLE',
      ),
    ).toBe(true);

    // 6. E_DOORWAY_OUT_OF_BOUNDS
    const outOfBounds = replaceRoom(active.rooms, 'beach_shore', (room) => ({
      ...room,
      doorways: room.doorways.map((d) =>
        d.id === 'door_to_beach_shade' ? { ...d, x: 200, w: 32 } : d,
      ),
    }));
    expect(
      validateActiveTownTopology(active.layout, outOfBounds).issues.some(
        (i) => i.code === 'E_DOORWAY_OUT_OF_BOUNDS',
      ),
    ).toBe(true);

    // 7. E_DOORWAY_RECT_OVERLAP
    const overlappingDoorways = replaceRoom(active.rooms, 'beach_shore', (room) => ({
      ...room,
      doorways: room.doorways.map((d) =>
        d.id === 'door_to_beach_shade' ? { ...d, x: 80, y: 348, w: 32, h: 36 } : d,
      ),
    }));
    expect(
      validateActiveTownTopology(active.layout, overlappingDoorways).issues.some(
        (i) => i.code === 'E_DOORWAY_RECT_OVERLAP',
      ),
    ).toBe(true);

    // 8. E_OVERLAY_TOUCH_AREA_OVERLAP
    const touchOverlapSet: TownDoorwayOverlaySet = {
      ...TOWN_DOORWAY_OVERLAYS,
      pairs: [
        {
          ...BEACH_RECIPROCAL_DOORWAY_PAIR,
          from: {
            ...BEACH_RECIPROCAL_DOORWAY_PAIR.from,
            doorway: {
              ...BEACH_RECIPROCAL_DOORWAY_PAIR.from.doorway,
              x: 14,
              y: 90,
            },
          },
        },
        PARK_RECIPROCAL_DOORWAY_PAIR,
      ],
      entries: [
        {
          ...BEACH_RECIPROCAL_DOORWAY_PAIR.from,
          doorway: {
            ...BEACH_RECIPROCAL_DOORWAY_PAIR.from.doorway,
            x: 14,
            y: 90,
          },
        },
        BEACH_RECIPROCAL_DOORWAY_PAIR.to,
        PARK_RECIPROCAL_DOORWAY_PAIR.from,
        PARK_RECIPROCAL_DOORWAY_PAIR.to,
      ],
      byRoomId: {
        ...TOWN_DOORWAY_OVERLAYS.byRoomId,
        beach_shore: [
          {
            ...BEACH_RECIPROCAL_DOORWAY_PAIR.from.doorway,
            x: 14,
            y: 90,
          },
        ],
      },
    };
    expect(
      validateDoorwayOverlaySet(touchOverlapSet, pack.rooms, pack.signs).some(
        (i) => i.code === 'E_OVERLAY_TOUCH_AREA_OVERLAP',
      ),
    ).toBe(true);

    // 9. E_MISSING_DOORWAY_SIGN
    const missingSignSet: Record<string, string> = { ...pack.signs };
    delete missingSignSet['sign_beach_shade'];
    expect(
      validateActiveTownTopology(active.layout, active.rooms, { signs: missingSignSet }).issues.some(
        (i) => i.code === 'E_MISSING_DOORWAY_SIGN',
      ),
    ).toBe(true);

    // 10. E_CROSS_BUILDING_DOORWAY
    const crossBuilding = replaceRoom(active.rooms, 'beach_shore', (room) => ({
      ...room,
      doorways: [
        ...room.doorways,
        makeTownRoomDoorway({
          id: 'door_cross',
          targetKind: 'room',
          targetRoomId: 'park_path',
          x: 0,
          y: 296,
          w: 32,
          h: 52,
          direction: 'west',
        }),
      ],
    }));
    expect(
      validateActiveTownTopology(active.layout, crossBuilding).issues.some(
        (i) => i.code === 'E_CROSS_BUILDING_DOORWAY',
      ),
    ).toBe(true);

    // 11. E_DISCONNECTED_TOWN_MAP
    const disconnectedLayout = {
      ...active.layout,
      streets: active.layout.streets.filter((s) => s.id !== 'street_beach_promenade'),
    };
    expect(
      validateActiveTownTopology(disconnectedLayout, active.rooms).issues.some(
        (i) => i.code === 'E_DISCONNECTED_TOWN_MAP',
      ),
    ).toBe(true);

    // 12. E_DUPLICATE_DOORWAY_ID
    const duplicateDoorway = replaceRoom(active.rooms, 'beach_shore', (room) => ({
      ...room,
      doorways: [...room.doorways, BEACH_RECIPROCAL_DOORWAY_PAIR.from.doorway],
    }));
    expect(
      validateActiveTownTopology(active.layout, duplicateDoorway).issues.some(
        (i) => i.code === 'E_DUPLICATE_DOORWAY_ID',
      ),
    ).toBe(true);

    // 13. E_INVALID_DOORWAY_TARGET
    const invalidTarget = replaceRoom(active.rooms, 'beach_shore', (room) => ({
      ...room,
      doorways: [
        ...room.doorways,
        makeTownRoomDoorway({
          id: 'door_missing_target',
          targetKind: 'room',
          targetRoomId: 'nonexistent_room',
          x: 0,
          y: 296,
          w: 32,
          h: 52,
          direction: 'west',
        }),
      ],
    }));
    expect(
      validateActiveTownTopology(active.layout, invalidTarget).issues.some(
        (i) => i.code === 'E_INVALID_DOORWAY_TARGET',
      ),
    ).toBe(true);

    // 14. E_MISSING_ENTRY_ROOM
    const missingEntryRooms = { ...active.rooms };
    delete missingEntryRooms['beach_shore'];
    expect(
      validateActiveTownTopology(active.layout, missingEntryRooms).issues.some(
        (i) => i.code === 'E_MISSING_ENTRY_ROOM',
      ),
    ).toBe(true);

    // 15. E_UNKNOWN_BUILDING
    const unknownBuildingLayout = {
      ...active.layout,
      buildings: active.layout.buildings.filter((b) => b.id !== 'town_beach'),
    };
    expect(
      validateActiveTownTopology(unknownBuildingLayout, active.rooms).issues.some(
        (i) => i.code === 'E_UNKNOWN_BUILDING',
      ),
    ).toBe(true);

    // 16. E_MISSING_BUILDING_NODE
    const missingBuildingNodeLayout = {
      ...active.layout,
      nodes: active.layout.nodes.filter((n) => n.id !== 'node_town_beach'),
    };
    expect(
      validateActiveTownTopology(missingBuildingNodeLayout, active.rooms).issues.some(
        (i) => i.code === 'E_MISSING_BUILDING_NODE',
      ),
    ).toBe(true);

    // 17. E_MISSING_STREET_NODE
    const missingStreetNodeLayout = {
      ...active.layout,
      streets: [
        ...active.layout.streets,
        {
          id: 'street_dangling',
          fromNodeId: 'node_home',
          toNodeId: 'node_missing',
          waypoints: [],
        },
      ],
    };
    expect(
      validateActiveTownTopology(missingStreetNodeLayout, active.rooms).issues.some(
        (i) => i.code === 'E_MISSING_STREET_NODE',
      ),
    ).toBe(true);

    // 18. E_INVALID_OVERLAY_PAIR
    const badDirectionPairSet: TownDoorwayOverlaySet = {
      ...TOWN_DOORWAY_OVERLAYS,
      pairs: [
        {
          ...BEACH_RECIPROCAL_DOORWAY_PAIR,
          to: {
            ...BEACH_RECIPROCAL_DOORWAY_PAIR.to,
            doorway: {
              ...BEACH_RECIPROCAL_DOORWAY_PAIR.to.doorway,
              direction: 'east',
            } satisfies TownRoomDoorway,
          },
        },
        PARK_RECIPROCAL_DOORWAY_PAIR,
      ],
    };
    expect(
      validateDoorwayOverlaySet(badDirectionPairSet).some(
        (i) => i.code === 'E_INVALID_OVERLAY_PAIR',
      ),
    ).toBe(true);

    // Ensure applyTownDoorwayOverlays helper produces identical results
    const appliedOnly = applyTownDoorwayOverlays(filterActiveTownRooms(pack.rooms));
    expect(appliedOnly).toEqual(active.rooms);
  });

  it('rejects room key vs embedded room.id mismatches and prevents borrowing reachability or duplicating buildingReports', async () => {
    const pack = await loadCanonicalPack('es');
    const prepared = prepareActiveTownTopology(pack.layout, pack.rooms);
    const parkPath = getRoom(prepared.rooms, 'park_path');

    const roomsWithOrphan = Object.fromEntries([
      ...Object.entries(prepared.rooms),
      ['orphan', { ...parkPath, doorways: [] }],
    ]);

    const result = validateActiveTownTopology(prepared.layout, roomsWithOrphan, {
      signs: pack.signs,
    });
    expect(result.ok).toBe(false);
    expect(
      result.issues.some(
        (i) => i.code === 'E_ROOM_KEY_MISMATCH' && i.roomId === 'orphan' && i.targetId === 'park_path',
      ),
    ).toBe(true);
    expect(
      result.issues.some(
        (i) => i.code === 'E_DUPLICATE_ENTITY_ID' && i.roomId === 'orphan' && i.targetId === 'park_path',
      ),
    ).toBe(true);
    expect(
      result.issues.some(
        (i) => i.code === 'E_UNREACHABLE_FROM_ENTRY' && i.roomId === 'orphan',
      ),
    ).toBe(true);
    expect(
      result.issues.some(
        (i) => i.code === 'E_NO_RETURN_TO_TOWN_MAP' && i.roomId === 'orphan',
      ),
    ).toBe(true);

    const townParkReport = result.summary.buildingReports['town_park'];
    expect(townParkReport).toBeDefined();
    expect(townParkReport?.reachableRoomIds.filter((id) => id === 'park_path')).toHaveLength(1);
    expect(townParkReport?.reachableRoomIds).toEqual(['park_path', 'park_grounds']);
    expect(townParkReport?.unreachableRoomIds).toEqual(['orphan']);
    expect(townParkReport?.trappedRoomIds).toEqual(['orphan']);
  });

  it('preserves __proto__ room keys across filterActiveTownRooms, applyTownDoorwayOverlays, and prepareActiveTownTopology', async () => {
    const pack = await loadCanonicalPack('es');
    const parkPath = getRoom(pack.rooms, 'park_path');
    const protoRoom: TownRoomLayout = {
      ...parkPath,
      id: '__proto__',
      buildingId: 'town_park',
      doorways: [],
    };
    const roomsWithProto = Object.fromEntries([
      ...Object.entries(pack.rooms),
      ['__proto__', protoRoom],
    ]);

    const filtered = filterActiveTownRooms(roomsWithProto);
    expect(Object.hasOwn(filtered, '__proto__')).toBe(true);

    const overlaid = applyTownDoorwayOverlays(filtered);
    expect(Object.hasOwn(overlaid, '__proto__')).toBe(true);

    const prepared = prepareActiveTownTopology(pack.layout, roomsWithProto);
    expect(Object.hasOwn(prepared.rooms, '__proto__')).toBe(true);

    const result = validateActiveTownTopology(prepared.layout, prepared.rooms, {
      signs: pack.signs,
    });
    expect(result.ok).toBe(false);
    expect(
      result.issues.some(
        (i) => i.code === 'E_UNREACHABLE_FROM_ENTRY' && i.roomId === '__proto__',
      ),
    ).toBe(true);
    expect(
      result.issues.some(
        (i) => i.code === 'E_NO_RETURN_TO_TOWN_MAP' && i.roomId === '__proto__',
      ),
    ).toBe(true);
  });

  it('reports E_DUPLICATE_ENTITY_ID when layout contains duplicate building, node, or street IDs', async () => {
    const pack = await loadCanonicalPack('es');
    const prepared = prepareActiveTownTopology(pack.layout, pack.rooms);
    const firstNode = prepared.layout.nodes[0];
    const firstBuilding = prepared.layout.buildings[0];
    const firstStreet = prepared.layout.streets[0];
    if (firstNode === undefined || firstBuilding === undefined || firstStreet === undefined) {
      throw new Error('Expected non-empty layout nodes, buildings, and streets in es pack.');
    }

    const dupNodeResult = validateActiveTownTopology(
      {
        ...prepared.layout,
        nodes: [...prepared.layout.nodes, firstNode],
      },
      prepared.rooms,
    );
    expect(
      dupNodeResult.issues.some(
        (i) => i.code === 'E_DUPLICATE_ENTITY_ID' && i.targetId === firstNode.id,
      ),
    ).toBe(true);

    const dupBuildingResult = validateActiveTownTopology(
      {
        ...prepared.layout,
        buildings: [...prepared.layout.buildings, firstBuilding],
      },
      prepared.rooms,
    );
    expect(
      dupBuildingResult.issues.some(
        (i) => i.code === 'E_DUPLICATE_ENTITY_ID' && i.buildingId === firstBuilding.id,
      ),
    ).toBe(true);

    const dupStreetResult = validateActiveTownTopology(
      {
        ...prepared.layout,
        streets: [...prepared.layout.streets, firstStreet],
      },
      prepared.rooms,
    );
    expect(
      dupStreetResult.issues.some(
        (i) => i.code === 'E_DUPLICATE_ENTITY_ID' && i.targetId === firstStreet.id,
      ),
    ).toBe(true);
  });
});
