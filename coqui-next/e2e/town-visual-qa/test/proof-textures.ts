// The shipped architectural maps (apps/coqui public/textures/pbr): six keys, three maps each. The list is written here by hand;
// the host checks it against the stage's own ALL_PBR_TEXTURE_KEYS so a new key cannot go unserved and unjudged.
export const PBR_KEYS = ['stucco', 'roof_terracotta', 'wood_dark', 'cobblestone', 'floor_terracotta', 'patio_stone'] as const;
export const PBR_SUFFIXES = ['diff', 'nor', 'rough'] as const;
export const PBR_ROUTE = '/qa-pbr';
export const PBR_FILE = /^[a-z_]+_(?:diff|nor|rough)\.webp$/;

export const pbrFiles = (keys: readonly string[] = PBR_KEYS): string[] => keys.flatMap((key) => PBR_SUFFIXES.map((suffix) => `${key}_${suffix}.webp`));

export interface PbrReading {
  /** What the page asked the loopback host for (resource timing), by file name and HTTP status. */
  readonly requested: readonly { readonly file: string; readonly status: number }[];
  /** A fetch of each file and a decode of it. */
  readonly decoded: readonly { readonly file: string; readonly ok: boolean; readonly width: number; readonly height: number }[];
  /** Visible meshes of the settled view whose material really holds a loaded map from this set. */
  readonly visibleMeshes: number;
  /** Edge of the largest such map on a visible mesh. */
  readonly maxEdge: number;
}

/**
 * The 512 px texture limit over everything the room decodes, not only what a visible material slot holds: each shipped map
 * as decoded (a surface may draw its own canvas instead of the map, so the material alone can hide a 1024 px file) and the
 * largest texture of every decoded model. Each violation starts with `texture edge` so it maps to E_BUDGET_TEXTURE.
 */
export function textureEdgeViolations(
  maps: readonly { readonly file: string; readonly ok: boolean; readonly width: number; readonly height: number }[],
  models: readonly { readonly model: string; readonly maxTextureEdge: number }[], limit: number,
): { maps: string[]; models: string[]; maxEdge: number } {
  const over = (edge: number) => edge > limit;
  const mapProblems = maps.filter((map) => map.ok && over(Math.max(map.width, map.height)))
    .map((map) => `texture edge ${String(Math.max(map.width, map.height))} > ${String(limit)} in the shipped map ${map.file} (${String(map.width)}x${String(map.height)})`);
  const modelProblems = models.filter((model) => over(model.maxTextureEdge))
    .map((model) => `texture edge ${String(model.maxTextureEdge)} > ${String(limit)} in the model ${model.model}`);
  const maxEdge = Math.max(0, ...maps.map((map) => Math.max(map.width, map.height)), ...models.map((model) => model.maxTextureEdge));
  return { maps: mapProblems, models: modelProblems, maxEdge };
}

/** Every needed map was requested by the stage, answered 200 and decodes; and the settled view really draws with at least one. */
export function judgePbr(reading: PbrReading, requireVisible: boolean, needed: readonly string[] = pbrFiles()): string[] {
  const problems: string[] = [];
  for (const file of needed) {
    const asked = reading.requested.filter((item) => item.file === file);
    if (asked.length === 0) problems.push(`${file} was never requested by the stage`);
    else if (asked.some((item) => item.status !== 200)) problems.push(`${file} was answered ${asked.map((item) => String(item.status)).join(',')}`);
    const decoded = reading.decoded.find((item) => item.file === file);
    if (!decoded) problems.push(`${file} was not checked for decoding`);
    else if (!decoded.ok || decoded.width <= 0 || decoded.height <= 0) problems.push(`${file} does not decode`);
  }
  if (requireVisible && reading.visibleMeshes <= 0) problems.push('no visible mesh of this view uses one of the shipped maps');
  return problems;
}
