/**
 * Starter catalog mappings from persisted character appearance IDs to shipped GLB model IDs.
 * Keeps stored progress/backup IDs stable while resolving missing raw IDs to rigged walking GLBs.
 */

export interface FamilyHouseCastLook {
  readonly bodyModelId: string;
  readonly hairModelId: string | null;
  readonly hairColorId: string | null;
  readonly gearIds: readonly string[];
}

// Default wardrobe for scripted visits, keyed by stable cast ID. It mirrors the
// character-workshop family presets. A local anchor (e.g. Abuela's kitchen
// apron) still decides the body; the cast decides hair colour and gear.
export const FAMILY_HOUSE_CAST: Readonly<Record<string, FamilyHouseCastLook>> = {
  coqui_mascota: { bodyModelId: 'ani_coqui', hairModelId: null, hairColorId: null, gearIds: [] },
  spouse_f: { bodyModelId: 'body_casual_skirt_walking', hairModelId: 'hair_wavy_mid', hairColorId: 'hair_espresso', gearIds: [] },
  spouse_m: { bodyModelId: 'body_work_shirt_walking', hairModelId: 'hair_wavy_mid', hairColorId: 'hair_chestnut', gearIds: [] },
  mama: { bodyModelId: 'body_casual_skirt_walking', hairModelId: 'hair_wavy_mid', hairColorId: 'hair_espresso', gearIds: [] },
  papa: { bodyModelId: 'body_work_shirt_walking', hairModelId: 'hair_side_part', hairColorId: 'hair_black', gearIds: ['acc_mustache'] },
  abuela: { bodyModelId: 'body_cardigan_walking', hairModelId: 'hair_bun', hairColorId: 'hair_silver', gearIds: ['acc_glasses_round'] },
  hermana: { bodyModelId: 'body_child_walking', hairModelId: 'hair_ponytail', hairColorId: 'hair_espresso', gearIds: ['acc_backpack'] },
  abuelo: { bodyModelId: 'body_cardigan_walking', hairModelId: 'hair_side_part', hairColorId: 'hair_gray', gearIds: ['acc_mustache'] },
};

export type StageGearKind = 'eyewear' | 'headwear' | 'back' | 'facial';

/** Wearable gear the stage can fit, grouped by the body slot it occupies. */
export const STAGE_GEAR_KINDS: Readonly<Record<string, StageGearKind>> = {
  acc_glasses: 'eyewear',
  acc_glasses_round: 'eyewear',
  acc_glasses_rect: 'eyewear',
  acc_cap: 'headwear',
  acc_backpack: 'back',
  acc_mustache: 'facial',
};

export function gearKindOf(id: string): StageGearKind | null {
  return Object.hasOwn(STAGE_GEAR_KINDS, id) ? (STAGE_GEAR_KINDS[id] ?? null) : null;
}

/**
 * Trim, drop empty or unknown ids, keep the first id of each kind (one
 * eyewear, one cap, ...) and sort, so order and duplicates never matter.
 */
export function normalizeGearIds(ids: readonly string[] | null | undefined): readonly string[] {
  const seen = new Set<StageGearKind>();
  const kept: string[] = [];
  for (const raw of ids ?? []) {
    const id = raw.trim();
    const kind = gearKindOf(id);
    if (!kind || seen.has(kind)) continue;
    seen.add(kind);
    kept.push(id);
  }
  return kept.sort();
}

/**
 * Workshop dressed actors: the GLB already contains hair and gear meshes, so
 * the stage never attaches a separate hair model to them.
 */
export const DRESSED_PRESET_BODY_IDS: ReadonlySet<string> = new Set([
  'house_abuela', 'house_abuelo', 'house_mami', 'house_papi', 'house_sofia',
]);

export function isDressedPresetBody(id: string | null | undefined): boolean {
  return id !== null && id !== undefined && DRESSED_PRESET_BODY_IDS.has(id);
}

export const CHARACTER_BODY_MODEL_MAP: Readonly<Record<string, string>> = {
  ani_coqui: 'ani_coqui',
  body_child: 'body_child_walking',
  body_kid_overalls: 'body_kid_overalls_walking',
  body_kid_dress: 'body_kid_dress_walking',
  body_kid_hoodie: 'body_kid_hoodie_walking',
  body_toddler: 'body_child_walking',
  body_casual_skirt: 'body_casual_skirt_walking',
  body_work_shirt: 'body_work_shirt_walking',
  body_cardigan: 'body_cardigan_walking',
  body_apron: 'body_apron_walking',
  body_casual_tee: 'body_work_shirt_walking',
  body_hoodie: 'body_cardigan_walking',
  body_coat_medical: 'body_work_shirt_walking',
  body_formal_suit: 'body_work_shirt_walking',
  body_formal_dress: 'body_casual_skirt_walking',
  default: 'body_child_walking',
  kid_default: 'body_child_walking',
  adult_default: 'body_work_shirt_walking',
};

export const CHARACTER_HAIR_MODEL_MAP: Readonly<Record<string, string>> = {
  default: 'hair_short_messy',
  hair_long_straight: 'hair_wavy_mid',
};

/** Resolve a saved appearance body ID or NPC body model ID to a shipped GLB asset ID. */
export function resolveCharacterBodyModelId(bodyId: string | null | undefined): string | null {
  if (!bodyId) return null;
  const trimmed = bodyId.trim();
  if (trimmed.length === 0) return null;
  return CHARACTER_BODY_MODEL_MAP[trimmed] ?? trimmed;
}

/** Resolve a saved appearance hair ID or NPC hair model ID to a shipped GLB asset ID. */
export function resolveCharacterHairModelId(hairId: string | null | undefined): string | null {
  if (!hairId || hairId === 'none') return null;
  const trimmed = hairId.trim();
  if (trimmed.length === 0) return null;
  return CHARACTER_HAIR_MODEL_MAP[trimmed] ?? trimmed;
}
