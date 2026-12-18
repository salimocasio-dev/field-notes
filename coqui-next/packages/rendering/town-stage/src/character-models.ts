/**
 * Starter catalog mappings from persisted character appearance IDs to shipped GLB model IDs.
 * Keeps stored progress/backup IDs stable while resolving missing raw IDs to rigged walking GLBs.
 */

export const CHARACTER_BODY_MODEL_MAP: Readonly<Record<string, string>> = {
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
  if (!hairId) return null;
  const trimmed = hairId.trim();
  if (trimmed.length === 0) return null;
  return CHARACTER_HAIR_MODEL_MAP[trimmed] ?? trimmed;
}
