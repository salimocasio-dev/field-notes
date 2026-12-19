import { buildFamilyHouseFrontScene } from '../scenes/rooms/family-house-a.ts';
import { byId } from '../scenes/rooms/family-house-shared.ts';
import type { StageSceneDescriptor, StageSceneDoorway, StageSceneObstacle } from '../types.ts';

// Older stage hosts can supply a partial front (e.g. no shell windows).
// Fill missing parts from the authored scene, never a second set of dimensions.
const authored = buildFamilyHouseFrontScene();
const defaultDoor = byId(authored.doorways, 'door_to_living');
const alcoveDepth = defaultDoor.position.z - byId(authored.npcs, 'abuela').position.z;
const defaultWindow = byId(authored.shell.windows ?? [], 'front_window_alcove');
const defaultDeck = byId(authored.elevationZones, 'front_porch_deck');
const isColumn = (ob: StageSceneObstacle) => ob.id.startsWith('porch_column_');
const defaultColumns = authored.obstacles.filter(isColumn);

function frontDoorOpening(door: StageSceneDoorway) {
  const { minX, maxX, minY, maxY } = door.hitBox;
  // The stationary tap volume stops 3 cm inside each jamb.
  const width = maxX - minX + 0.06;
  const height = maxY - minY;
  return { width, height, leafWidth: width - 0.32, leafHeight: height - 0.16 };
}

export function resolveFrontGeometry(descriptor: StageSceneDescriptor) {
  const door = descriptor.doorways.find((d) => d.id === defaultDoor.id)
    ?? defaultDoor;
  const deck = descriptor.elevationZones.find((zone) => zone.id === defaultDeck.id);
  const porchY = deck?.y ?? door.position.y;
  const { x: doorX, z: facadeZ } = door.position;
  const opening = frontDoorOpening(door);
  const window = descriptor.shell.windows?.find((w) => w.id === defaultWindow.id)
    ?? descriptor.shell.windows?.find((w) => w.wall === 'north')
    ?? defaultWindow;
  // The descriptor measures the pane. The rough opening extends 5 cm on
  // either side, with the sill 4 cm and header 10 cm above the pane edges.
  const winX = window.position.x;
  const winW = window.width + 0.1;
  const winBottomY = window.position.y - window.height * 0.5 + 0.04;
  const paneTop = window.position.y + window.height * 0.5;
  const winTopY = paneTop + 0.1;
  const columns = descriptor.obstacles.filter(isColumn);
  return {
    porchY, facadeZ, doorX, opening,
    porchHalfW: descriptor.shell.halfW,
    wallHeight: descriptor.shell.wallHeight + 0.01, // plaster cap
    deckEdge: deck?.rampMinZ ?? deck?.maxZ ?? defaultDeck.maxZ,
    columns: columns.length ? columns : defaultColumns,
    winX, winW, winBottomY, winTopY,
    alcoveLightY: paneTop - 0.2,
    winCenterY: (winBottomY + winTopY) * 0.5,
    shutterW: winW * 0.5 - 0.01,
    windowTarget: window.touchAreaId ?? defaultWindow.touchAreaId ?? window.id,
    alcove: { x: winX, y: porchY, z: facadeZ - alcoveDepth },
  };
}

export type FrontGeometry = ReturnType<typeof resolveFrontGeometry>;

// Reserve both leaves even while closed. The navmesh inflates the physical
// footprints once, so opening a door cannot invalidate a walk in progress.
export function porchObstacles(descriptor: StageSceneDescriptor): readonly StageSceneObstacle[] {
  const { doorX, opening, facadeZ, winX, shutterW } = resolveFrontGeometry(descriptor);
  const hingeX = doorX - opening.leafWidth * 0.5;
  return [
    ...descriptor.obstacles,
    ...(descriptor.obstacles.some(isColumn) ? [] : defaultColumns),
    {
      id: 'door_leaf', minX: hingeX - 0.05, maxX: hingeX + 0.11,
      minZ: facadeZ, maxZ: facadeZ + opening.leafWidth + 0.05,
    },
    ...[-1, 1].map((sign) => {
      const hinge = winX + sign * shutterW;
      // Round the open leaf outward to the next 2 cm.
      const tip = hinge + sign * Math.ceil(-Math.cos(SHUTTER_OPEN_RAD) * shutterW / 0.02) * 0.02;
      return {
        id: `shutter_${String(sign)}`, minX: Math.min(hinge, tip) - 0.03,
        maxX: Math.max(hinge, tip) + 0.03, minZ: facadeZ, maxZ: facadeZ + shutterW + 0.11,
      };
    }),
  ];
}

export const SHUTTER_OPEN_RAD = 1.88;
