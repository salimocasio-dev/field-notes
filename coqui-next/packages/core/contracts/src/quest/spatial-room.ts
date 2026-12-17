// Quest Factory: the spatial description of one room (zones, doors, spawn points, anchors and
// the navmesh file). The id enums come from the world manifest through createWorldIdSchemas.
import { z } from 'zod';
import { WorldIdFormatSchema } from './ids';
import type { WorldIdSchemas } from './world-manifest';

export const SPATIAL_ZONE_KINDS = ['walkableFloor', 'obstacle', 'cameraZone', 'trigger'] as const;
export type SpatialZoneKind = (typeof SPATIAL_ZONE_KINDS)[number];

export const DOOR_TRAVERSALS = ['oneWay', 'bidirectional'] as const;
export type DoorTraversal = (typeof DOOR_TRAVERSALS)[number];

const Vec3Schema = z.strictObject({
  x: z.number(),
  y: z.number(),
  z: z.number(),
});
const PlanePointSchema = z.strictObject({ x: z.number(), z: z.number() });

// A relative POSIX path to a .json file: one or more `/`-separated segments of letters, digits,
// `_`, `.` and `-`; no `.` or `..` segment, no empty segment, no scheme, drive or backslash.
const NAVMESH_SEGMENT = /^[A-Za-z0-9_.-]+$/;
function isRelativeJsonPath(path: string): boolean {
  if (!path.endsWith('.json')) return false;
  return path
    .split('/')
    .every((segment) => segment !== '.' && segment !== '..' && NAVMESH_SEGMENT.test(segment));
}

export function createSpatialRoomSchema<I extends WorldIdSchemas>(worldIds: I) {
  // Property access on a type parameter resolves to its constraint; the annotations keep the
  // literal ids of an as-const manifest.
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  return z
    .strictObject({
      roomId: ids.RoomIdSchema,
      zones: z.array(
        z.strictObject({
          zoneId: WorldIdFormatSchema,
          kind: z.enum(SPATIAL_ZONE_KINDS),
          polygon: z.array(PlanePointSchema),
        }),
      ),
      doors: z.array(
        z.strictObject({
          doorId: ids.DoorIdSchema,
          toRoomId: ids.RoomIdSchema,
          traversal: z.enum(DOOR_TRAVERSALS),
          position: Vec3Schema,
          // Names a spawn point of the other room, so it is not checked here.
          arrivalSpawnId: WorldIdFormatSchema.nullable(),
        }),
      ),
      spawnPoints: z.array(
        z.strictObject({
          spawnId: WorldIdFormatSchema,
          position: Vec3Schema,
          facingYawRadians: z.number(),
        }),
      ),
      propAnchors: z.array(z.strictObject({ propId: ids.PropIdSchema, position: Vec3Schema })),
      npcAnchors: z.array(z.strictObject({ npcId: ids.NpcIdSchema, position: Vec3Schema })),
      navmesh: z.strictObject({
        format: z.literal('navcat'),
        path: z.string(),
      }),
    })
    .superRefine((room, ctx) => {
      checkRoomRules(room as RoomRuleView, ctx);
    });
}

// The fields the local rules read. The schema is generic over the manifest, so its output type
// is deferred inside the factory; the rules take this plain view of it.
interface RoomRuleView {
  readonly roomId: string;
  readonly zones: readonly {
    readonly zoneId: string;
    readonly kind: string;
    readonly polygon: readonly unknown[];
  }[];
  readonly doors: readonly {
    readonly doorId: string;
    readonly toRoomId: string;
  }[];
  readonly spawnPoints: readonly { readonly spawnId: string }[];
  readonly propAnchors: readonly { readonly propId: string }[];
  readonly npcAnchors: readonly { readonly npcId: string }[];
  readonly navmesh: { readonly path: string };
}

function checkRoomRules(room: RoomRuleView, ctx: z.RefinementCtx): void {
  const fail = (path: (string | number)[], message: string): void => {
    ctx.addIssue({ code: 'custom', path, message });
  };
  room.zones.forEach((zone, index) => {
    if (zone.polygon.length < 3) {
      fail(['zones', index, 'polygon'], 'a polygon needs at least 3 points');
    }
  });
  if (!room.zones.some((zone) => zone.kind === 'walkableFloor')) {
    fail(['zones'], 'needs at least one walkableFloor zone');
  }
  if (room.spawnPoints.length === 0) fail(['spawnPoints'], 'needs at least one spawn point');
  const unique = (
    list: readonly string[],
    listName: string,
    field: string,
    label: string,
  ): void => {
    const seen = new Set<string>();
    list.forEach((id, index) => {
      if (seen.has(id)) fail([listName, index, field], `duplicate ${label} "${id}"`);
      seen.add(id);
    });
  };
  unique(
    room.zones.map((zone) => zone.zoneId),
    'zones',
    'zoneId',
    'zoneId',
  );
  unique(
    room.spawnPoints.map((spawn) => spawn.spawnId),
    'spawnPoints',
    'spawnId',
    'spawnId',
  );
  unique(
    room.doors.map((door) => door.doorId),
    'doors',
    'doorId',
    'doorId',
  );
  unique(
    room.propAnchors.map((anchor) => anchor.propId),
    'propAnchors',
    'propId',
    'propId',
  );
  unique(
    room.npcAnchors.map((anchor) => anchor.npcId),
    'npcAnchors',
    'npcId',
    'npcId',
  );
  room.doors.forEach((door, index) => {
    if (door.toRoomId === room.roomId) {
      fail(['doors', index, 'toRoomId'], 'a door must lead to a different room');
    }
  });
  if (!isRelativeJsonPath(room.navmesh.path)) {
    fail(
      ['navmesh', 'path'],
      'must be a relative POSIX path ending in .json, made of letters, digits, _ . - and / only, without empty, . or .. segments',
    );
  }
}

export type SpatialRoomSchema<I extends WorldIdSchemas = WorldIdSchemas> = ReturnType<
  typeof createSpatialRoomSchema<I>
>;
export type SpatialRoom<I extends WorldIdSchemas = WorldIdSchemas> = z.infer<SpatialRoomSchema<I>>;
