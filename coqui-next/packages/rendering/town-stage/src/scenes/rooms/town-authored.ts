import type { TownRoomLayout } from '@coqui/contracts';
import type { TownSceneDescriptor } from '../types.ts';
import { buildColmadoInteriorScene, buildPlazaSquareScene } from './town-authored-a.ts';
import { buildParkScene } from './town-authored-b.ts';

export const TOWN_AUTHORED_ROOM_IDS = [
  'colmado_interior',
  'plaza_square',
  'park_path',
  'park_grounds',
] as const;

export function buildTownAuthoredRoomScene(
  roomId: string,
  layout?: TownRoomLayout,
): TownSceneDescriptor | null {
  switch (roomId) {
    case 'colmado_interior':
      return buildColmadoInteriorScene(layout);
    case 'plaza_square':
      return buildPlazaSquareScene(layout);
    case 'park_path':
      return buildParkScene('park_path', layout);
    case 'park_grounds':
      return buildParkScene('park_grounds', layout);
    default:
      return null;
  }
}

export { buildColmadoInteriorScene, buildParkScene, buildPlazaSquareScene };
