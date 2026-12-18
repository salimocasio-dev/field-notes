/**
 * Starter catalog mappings from persisted character appearance IDs to shipped GLB model IDs.
 * Keeps stored progress/backup IDs stable while resolving missing raw IDs to rigged walking GLBs.
 */

// Default wardrobe for scripted visits. A local anchor (e.g. Abuela's
// kitchen apron) or an explicit appearance takes precedence.
export const FAMILY_HOUSE_CAST: Readonly<Record<string, {
  bodyModelId: string; hairModelId: string | null; hairColorId: string | null;
}>> = {
  coqui_mascota: { bodyModelId: 'ani_coqui', hairModelId: null, hairColorId: null },
  spouse_f: { bodyModelId: 'body_casual_skirt_walking', hairModelId: 'hair_wavy_mid', hairColorId: 'hair_espresso' },
  spouse_m: { bodyModelId: 'body_work_shirt_walking', hairModelId: 'hair_wavy_mid', hairColorId: 'hair_chestnut' },
  mama: { bodyModelId: 'body_casual_skirt_walking', hairModelId: 'hair_wavy_mid', hairColorId: 'hair_espresso' },
  papa: { bodyModelId: 'body_work_shirt_walking', hairModelId: 'hair_side_part', hairColorId: 'hair_black' },
  abuela: { bodyModelId: 'body_cardigan_walking', hairModelId: 'hair_bun', hairColorId: 'hair_silver' },
  hermana: { bodyModelId: 'body_child_walking', hairModelId: 'hair_ponytail', hairColorId: 'hair_espresso' },
  abuelo: { bodyModelId: 'body_cardigan_walking', hairModelId: 'hair_side_part', hairColorId: 'hair_blonde' },
};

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
