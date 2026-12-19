import { makeSpot, vec3 } from '../helpers.ts';
import type { FloorSpaceMapping, SceneStandSpot } from '../types.ts';

/**
 * Where people stand on the Family House front porch, in scene metres on the porch deck, and
 * where the learner stands to reach them. The pack's flat points for these keys sit in the house
 * wall of the 3D porch, and the scene's own `spots` for them are the very places the learner walks
 * to (in front of the door, the window, the table). So each is a place of its own beside what the
 * step is about, never on the learner's way.
 *
 * The four porch columns stand at x -3.44, -0.92, 0.92 and 3.44 (z 0.04), between the street
 * camera and the porch. The camera follows the learner from side to side, so what a column covers
 * moves with them. Two things follow. A person must not stand where a column covers them from
 * somewhere the learner can be. And a drink is handed over between two people side by side in ONE
 * bay: with one of them each side of a column, the column is in front of the hands.
 *
 * `abuela_window_a1` is where Abuela (Quest 1, Quest 14) and Papi (Quest 8) come to be greeted:
 * inside the house, in the window alcove, seen through the open shutters. The learner greets them
 * from the porch in front of the window (`abuela_window_a1_reach`).
 *
 * `abuela_door_a2` is where Abuela stands once she has come out (Quest 2 to Quest 7): on the
 * porch between the door and the window, in the window's bay, by the railing. She is handed the
 * water and the juice there, and spoken to in Quest 6 and Quest 7, by a learner who stops on her
 * door side, left of the column (`abuela_door_a2_reach`), so the glass changes hands in the open.
 * She is far enough from the door that a finger on the door is never a finger on her.
 *
 * The learner is also sent to the window (x -2.11, z -1.12) and to the big plant (x -2.15,
 * z -0.84) while she stands there, and she is 0.6 m clear of both: by the railing is the one part
 * of the bay that is. The learner cannot then stand straight beside her: 0.6 m to her right on her
 * own line is behind the column from the street. So they stop to her right and a step further
 * back, more beside her than behind, clear of the column and with the glass passing in the open.
 * They are more than two bodies' reach apart (0.62 m), which is where a stage that makes room
 * between two people at a hand-over leaves them be.
 *
 * Mamá leads, so she is next to what the step is about. Her door place is right of the door and
 * her window place left of it, both in the middle bay, out of the door's swing (x -0.66 to 0.66,
 * z -2.0 to -1.0). Her table place is at the table itself, at the far end of the table's bay, past
 * the places the learner picks the glasses up from: the learner hands her a drink from beside her
 * (`mama_table_m2_reach`) without a column in front of it. There is little room at that end: she
 * is 0.6 m past where the learner stands for the far chair (x 2.36), a body's width off the outer
 * column and the edge of the floor, and between the table and the railing.
 *
 * The Town feature's porch staging tests check all of this on the real scene and with the real
 * stage camera, on a phone and on a desktop.
 */
const FRONT_PORCH_STANDS: readonly {
  readonly id: string;
  readonly x: number;
  readonly z: number;
  readonly reach?: { readonly x: number; readonly z: number };
}[] = [
  { id: 'mama_door_m1', x: 0.48, z: -0.68 },
  { id: 'mama_window_mw', x: -0.48, z: -0.68 },
  { id: 'mama_table_m2', x: 2.97, z: -0.52, reach: { x: 2.31, z: -0.5 } },
  { id: 'abuela_window_a1', x: -2.11, z: -2.3, reach: { x: -2.11, z: -1.12 } },
  { id: 'abuela_door_a2', x: -1.72, z: -0.38, reach: { x: -1.22, z: -0.78 } },
];

/** The id of the stand spot the learner reaches the person at `spotId` from. */
export function reachSpotIdOf(spotId: string): string {
  return `${spotId}_reach`;
}

/** The front porch's stand spots (people's places and the learner's reach places), by id. */
export function buildFrontPorchStandSpots(
  floorSpace: FloorSpaceMapping,
  porchY: number,
): Readonly<Record<string, SceneStandSpot>> {
  const out: Record<string, SceneStandSpot> = {};
  const add = (id: string, x: number, z: number, reachSpotId?: string): void => {
    const spot = makeSpot(id, floorSpace, vec3(x, porchY, z));
    out[id] = reachSpotId === undefined ? spot : { ...spot, reachSpotId };
  };
  for (const stand of FRONT_PORCH_STANDS) {
    if (stand.reach === undefined) {
      add(stand.id, stand.x, stand.z);
      continue;
    }
    const reachId = reachSpotIdOf(stand.id);
    add(stand.id, stand.x, stand.z, reachId);
    add(reachId, stand.reach.x, stand.reach.z);
  }
  return out;
}

/** The aperture id of the porch window's shutters. */
export const FRONT_WINDOW_APERTURE_ID = 'front_window';
