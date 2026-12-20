/**
 * Symbolic Smart Spot resources: coordinate-free places people use (a chair seat, a counter
 * place). The stage publishes a catalog per room; the world reserves resources by id, never by
 * position. Reservations are transient and never saved.
 *
 * @module
 */

/** The posture a spot holds its user in. */
export const TOWN_SPOT_POSTURES = ['stand', 'sit', 'lie'] as const;
/** One of `TOWN_SPOT_POSTURES`. */
export type TownSpotPosture = (typeof TOWN_SPOT_POSTURES)[number];

/**
 * Phases of a symbolic spot reservation (transient, never saved). `posture` keeps the place
 * taken while the user holds a pose there (seated drinking keeps the chair until they stand).
 */
export const TOWN_SPOT_RESERVATION_PHASES = ['approaching', 'occupied', 'posture'] as const;
/** One of `TOWN_SPOT_RESERVATION_PHASES`. */
export type TownSpotReservationPhase = (typeof TOWN_SPOT_RESERVATION_PHASES)[number];

/** The most users one resource may hold at once. */
export const SPOT_RESOURCE_MAX_CAPACITY = 8;

/** One coordinate-free place people use. Several stage spot ids may alias it. */
export interface SpotResource {
  /** Canonical id, unique in its catalog; never empty. */
  readonly resourceId: string;
  /** Stage-published spot ids that mean this resource; at least one; each id belongs to one resource only. */
  readonly spotIds: readonly string[];
  /** How many may use it at once: a safe integer in [1, SPOT_RESOURCE_MAX_CAPACITY]. */
  readonly capacity: number;
  /** Postures it allows; at least one, no repeats. */
  readonly postures: readonly TownSpotPosture[];
  /** Ambient verbs it affords (lowerCamelCase, e.g. `cook`, `listenRadio`); no repeats; may be empty. */
  readonly verbs: readonly string[];
}

/** The version of `SpotResourceCatalog`. */
export const SPOT_RESOURCE_CATALOG_VERSION = 1 as const;

/** Every Smart Spot resource of one room, as the stage publishes it. */
export interface SpotResourceCatalog {
  /** Always `SPOT_RESOURCE_CATALOG_VERSION`. */
  readonly version: typeof SPOT_RESOURCE_CATALOG_VERSION;
  /** Never empty. */
  readonly roomId: string;
  /** The room's resources. */
  readonly resources: readonly SpotResource[];
}

const VERB = /^[a-z][A-Za-z0-9]*$/;

function validateResource(resource: SpotResource, seenSpots: Set<string>, problems: string[]): void {
  const what = `resource "${resource.resourceId}"`;
  if (resource.spotIds.length === 0) problems.push(`${what} has no spotIds`);
  for (const spotId of resource.spotIds) {
    if (spotId === '') problems.push(`${what} has an empty spotId`);
    else if (seenSpots.has(spotId)) problems.push(`${what} reuses spotId "${spotId}"`);
    seenSpots.add(spotId);
  }
  if (
    !Number.isSafeInteger(resource.capacity) ||
    resource.capacity < 1 ||
    resource.capacity > SPOT_RESOURCE_MAX_CAPACITY
  ) {
    problems.push(`${what} capacity must be a safe integer in [1, ${String(SPOT_RESOURCE_MAX_CAPACITY)}]`);
  }
  if (resource.postures.length === 0) problems.push(`${what} has no postures`);
  const postures = new Set<string>();
  for (const posture of resource.postures) {
    if (!TOWN_SPOT_POSTURES.some((known) => known === posture)) {
      problems.push(`${what} has unknown posture "${posture}"`);
    } else if (postures.has(posture)) {
      problems.push(`${what} repeats posture "${posture}"`);
    }
    postures.add(posture);
  }
  const verbs = new Set<string>();
  for (const verb of resource.verbs) {
    if (typeof verb !== 'string' || !VERB.test(verb)) {
      problems.push(`${what} has invalid verb "${verb}"`);
    } else if (verbs.has(verb)) {
      problems.push(`${what} repeats verb "${verb}"`);
    }
    verbs.add(verb);
  }
}

/** Every problem with a catalog; empty when valid. */
export function validateSpotResourceCatalog(catalog: SpotResourceCatalog): readonly string[] {
  const problems: string[] = [];
  const version: number = catalog.version;
  if (version !== SPOT_RESOURCE_CATALOG_VERSION) {
    problems.push(`unsupported version ${String(version)}`);
  }
  if (catalog.roomId === '') problems.push('empty roomId');
  const ids = new Set<string>();
  const spots = new Set<string>();
  for (const resource of catalog.resources) {
    if (resource.resourceId === '') problems.push('resource with an empty resourceId');
    else if (ids.has(resource.resourceId)) {
      problems.push(`duplicate resourceId "${resource.resourceId}"`);
    }
    ids.add(resource.resourceId);
    validateResource(resource, spots, problems);
  }
  return problems;
}

/** The canonical resource id a spot id aliases, or null. */
export function resolveSpotResourceId(catalog: SpotResourceCatalog, spotId: string): string | null {
  const found = catalog.resources.find((resource) => resource.spotIds.includes(spotId));
  return found === undefined ? null : found.resourceId;
}
