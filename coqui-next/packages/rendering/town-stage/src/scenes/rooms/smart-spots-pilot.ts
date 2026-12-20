import type { TownSpotPosture } from '@coqui/contracts';
import { vec3, worldPointToLayout } from '../helpers.ts';
import type { AmbientVerb, FloorSpaceMapping, SceneSmartSpot } from '../types.ts';

/**
 * The pilot Smart Spots of Living Town (LT06): where people cook, wipe a counter, listen to the
 * radio, browse a shelf, tend a cart or a plant, or stand and talk. Each is a standing place in
 * scene metres, clear of every static obstacle and reachable from spawn (the scene validator
 * proves both); an npc's own box may overlap a spot because it only blocks while the npc stands
 * in it. A spot's `facing` is the thing its user faces (the stove, the radio, the shelf).
 */

interface SmartSpotInput {
  readonly id: string;
  readonly resourceId: string;
  /** Standing place `[x, z]`; the floor height is the room's `floorY`. */
  readonly at: readonly [number, number];
  /** The point faced `[x, y, z]`. */
  readonly facing: readonly [number, number, number];
  readonly capacity?: number;
  readonly posture?: TownSpotPosture;
  readonly verbs: readonly AmbientVerb[];
}

function smartSpots(
  floorSpace: FloorSpaceMapping,
  floorY: number,
  inputs: readonly SmartSpotInput[],
): Readonly<Record<string, SceneSmartSpot>> {
  const out: Record<string, SceneSmartSpot> = {};
  for (const input of inputs) {
    const position = vec3(input.at[0], floorY, input.at[1]);
    out[input.id] = {
      id: input.id,
      resourceId: input.resourceId,
      position,
      layoutPoint: worldPointToLayout(floorSpace, position),
      facing: vec3(input.facing[0], input.facing[1], input.facing[2]),
      posture: input.posture ?? 'stand',
      capacity: input.capacity ?? 1,
      verbs: input.verbs,
    };
  }
  return out;
}

/** The porch: tend the big plant, and talk on the deck between the door and the table. */
export function frontSmartSpots(floorSpace: FloorSpaceMapping, porchY: number): Readonly<Record<string, SceneSmartSpot>> {
  return smartSpots(floorSpace, porchY, [
    { id: 'porch_plant_tend', resourceId: 'porch_plant', at: [-2.15, -0.84], facing: [-3.04, 0.8, -0.84], verbs: ['tendPlant'] },
    { id: 'porch_converse', resourceId: 'porch_deck', at: [0.95, -0.7], facing: [1.9, 1.4, -0.7], capacity: 2, verbs: ['converse'] },
  ]);
}

/** The living room: listen to the radio on the side table, and talk in front of the sofa. */
export function livingSmartSpots(floorSpace: FloorSpaceMapping): Readonly<Record<string, SceneSmartSpot>> {
  return smartSpots(floorSpace, 0, [
    { id: 'living_radio_listen', resourceId: 'living_radio', at: [-3.0, -1.6], facing: [-2.84, 0.7, -2.1], verbs: ['listenRadio'] },
    { id: 'living_sofa_converse', resourceId: 'living_sofa_side', at: [-1.2, -1.15], facing: [-1.2, 1.4, -2.2], capacity: 2, verbs: ['converse'] },
  ]);
}

/** The kitchen: cook at the stove, wipe the left counter. */
export function kitchenSmartSpots(floorSpace: FloorSpaceMapping): Readonly<Record<string, SceneSmartSpot>> {
  return smartSpots(floorSpace, 0, [
    { id: 'kitchen_stove_cook', resourceId: 'kitchen_stove', at: [-1.375, -2.2], facing: [-1.375, 0.92, -3.0], verbs: ['cook'] },
    { id: 'kitchen_counter_wipe', resourceId: 'kitchen_counter_left', at: [-2.42, -2.2], facing: [-2.42, 0.9, -3.0], verbs: ['wipeCounter'] },
  ]);
}

/** The colmado: browse a shelf, talk at the counter. */
export function colmadoSmartSpots(floorSpace: FloorSpaceMapping): Readonly<Record<string, SceneSmartSpot>> {
  return smartSpots(floorSpace, 0, [
    { id: 'colmado_shelf_browse', resourceId: 'colmado_shelf', at: [-1.6, -1.8], facing: [-1.6, 1.4, -2.48], verbs: ['browseShelf'] },
    { id: 'colmado_counter_converse', resourceId: 'colmado_counter', at: [0.0, -0.62], facing: [0.24, 1.4, -1.88], verbs: ['converse'] },
  ]);
}

/** The plaza: tend the food cart and a planter, talk by the bench. */
export function plazaSmartSpots(floorSpace: FloorSpaceMapping): Readonly<Record<string, SceneSmartSpot>> {
  return smartSpots(floorSpace, 0, [
    { id: 'plaza_cart_tend', resourceId: 'plaza_cart', at: [1.38, -0.95], facing: [2.3, 0.9, -0.95], verbs: ['tendCart'] },
    { id: 'plaza_planter_tend', resourceId: 'plaza_planter', at: [-1.75, -0.95], facing: [-2.52, 0.4, -0.95], verbs: ['tendPlant'] },
    { id: 'plaza_bench_converse', resourceId: 'plaza_bench', at: [-1.3, 0.72], facing: [-2.2, 1.4, 0.75], capacity: 2, verbs: ['converse'] },
  ]);
}
