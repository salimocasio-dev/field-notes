import {
  makeCharacterAppearance,
  type CefrLevel,
  type CharacterAppearance,
} from '@coqui/contracts';
import { TOWN_WORDING } from './wording.ts';

export const CREATOR_DIRECTIONS = ['front', 'right', 'back', 'left'] as const;
export type CreatorDirection = (typeof CREATOR_DIRECTIONS)[number];

export const CREATOR_POSES = ['idle', 'walk'] as const;
export type CreatorPose = (typeof CREATOR_POSES)[number];

export function turnLeft(direction: CreatorDirection): CreatorDirection {
  switch (direction) {
    case 'front':
      return 'right';
    case 'right':
      return 'back';
    case 'back':
      return 'left';
    case 'left':
      return 'front';
  }
}

export function turnRight(direction: CreatorDirection): CreatorDirection {
  switch (direction) {
    case 'front':
      return 'left';
    case 'left':
      return 'back';
    case 'back':
      return 'right';
    case 'right':
      return 'front';
  }
}

export interface CharacterPartOption {
  readonly id: string;
  readonly label: string;
}

export interface CreatorSwatchOption {
  readonly id: string;
  readonly label: string;
  readonly tokenClass: string;
}

/**
 * The kid a new learner starts with. The top colour is the warm sand swatch: the kid's model wears
 * a yellow shirt, so the swatch that starts out ticked is the one closest to what the preview
 * shows (it used to be teal, beside a yellow shirt).
 */
export const DEFAULT_KID_APPEARANCE: CharacterAppearance = Object.freeze(
  makeCharacterAppearance({
    sex: 'male',
    bodyId: 'body_child',
    skinToneId: 'skin_tan',
    hairId: 'hair_short_messy',
    hairColorId: 'hair_espresso',
    primaryColorId: 'shirt_gold',
    accentColorId: 'accent_navy',
    gearIds: [],
  }),
);

export const DEFAULT_ADULT_APPEARANCE: CharacterAppearance = Object.freeze(
  makeCharacterAppearance({
    sex: 'male',
    bodyId: 'body_casual_tee',
    skinToneId: 'skin_tan',
    hairId: 'hair_short_messy',
    hairColorId: 'hair_espresso',
    primaryColorId: 'shirt_teal',
    accentColorId: 'accent_navy',
    gearIds: [],
  }),
);

export const DEFAULT_APPEARANCE: CharacterAppearance = DEFAULT_KID_APPEARANCE;

export function isKidLevel(level: CefrLevel): boolean {
  return level === 'a1';
}

export function defaultAppearanceForLevel(level: CefrLevel): CharacterAppearance {
  return isKidLevel(level) ? DEFAULT_KID_APPEARANCE : DEFAULT_ADULT_APPEARANCE;
}

/**
 * The look the first creator opens with. A game that has never been through the creator carries
 * the engine's placeholder look: no real body, skin or hair, and the contracts' default top
 * colour. None of that is a choice the learner made, so the creator starts from this package's
 * default instead (whose ticked top swatch matches the model on screen). A look with any real
 * choice in it is kept.
 */
export function firstCreatorAppearance(
  saved: CharacterAppearance | null | undefined,
  level: CefrLevel,
): CharacterAppearance {
  const fresh = defaultAppearanceForLevel(level);
  if (saved == null) return fresh;
  const neverChosen =
    !VALID_ALL_BODY_IDS.has(saved.bodyId) &&
    !VALID_SKIN_TONE_IDS.has(saved.skinToneId) &&
    !VALID_HAIR_IDS.has(saved.hairId);
  return neverChosen ? fresh : saved;
}

export const KID_BODIES: readonly CharacterPartOption[] = Object.freeze([
  { id: 'body_child', label: TOWN_WORDING.bodyKidCasual },
  { id: 'body_kid_overalls', label: TOWN_WORDING.bodyKidOveralls },
  { id: 'body_kid_dress', label: TOWN_WORDING.bodyKidDress },
  { id: 'body_kid_hoodie', label: TOWN_WORDING.bodyKidHoodie },
  { id: 'body_toddler', label: TOWN_WORDING.bodyToddler },
]);

export const ADULT_BODIES: readonly CharacterPartOption[] = Object.freeze([
  { id: 'body_casual_tee', label: TOWN_WORDING.bodyCasualTee },
  { id: 'body_hoodie', label: TOWN_WORDING.bodyHoodie },
  { id: 'body_casual_skirt', label: TOWN_WORDING.bodyCasualSkirt },
  { id: 'body_work_shirt', label: TOWN_WORDING.bodyWorkShirt },
  { id: 'body_cardigan', label: TOWN_WORDING.bodyCardigan },
]);

export const ALL_BODIES: readonly CharacterPartOption[] = Object.freeze([
  ...KID_BODIES,
  ...ADULT_BODIES,
]);

export const NPC_BODY_IDS: ReadonlySet<string> = new Set([
  'body_apron',
  'body_coat_medical',
  'body_formal_suit',
  'body_formal_dress',
]);

export const HAIR_STYLES: readonly CharacterPartOption[] = Object.freeze([
  { id: 'hair_short_messy', label: TOWN_WORDING.hairShortMessy },
  { id: 'hair_side_part', label: TOWN_WORDING.hairSidePart },
  { id: 'hair_fade', label: TOWN_WORDING.hairFade },
  { id: 'hair_curly_afro', label: TOWN_WORDING.hairCurlyAfro },
  { id: 'hair_bob', label: TOWN_WORDING.hairBob },
  { id: 'hair_wavy_mid', label: TOWN_WORDING.hairWavyMid },
  { id: 'hair_long_straight', label: TOWN_WORDING.hairLongStraight },
  { id: 'hair_bun', label: TOWN_WORDING.hairBun },
  { id: 'hair_braids', label: TOWN_WORDING.hairBraids },
]);

export const NPC_HAIR_IDS: ReadonlySet<string> = new Set(['hair_ponytail']);

export const STARTER_GEAR: readonly CharacterPartOption[] = Object.freeze([
  { id: 'acc_glasses_round', label: TOWN_WORDING.gearGlasses },
  { id: 'acc_cap', label: TOWN_WORDING.gearCap },
  { id: 'acc_backpack', label: TOWN_WORDING.gearBackpack },
]);

export const NPC_GEAR_IDS: readonly string[] = Object.freeze([
  'acc_beard_short',
  'acc_mustache',
  'acc_glasses_rect',
  'acc_sunglasses',
  'acc_sunhat',
  'acc_beanie',
  'acc_tote_bag',
  'acc_briefcase',
]);

export const SKIN_TONE_SWATCHES: readonly CreatorSwatchOption[] = Object.freeze([
  { id: 'skin_light', label: 'Light skin tone', tokenClass: 'town-swatch--skin-light' },
  { id: 'skin_warm', label: 'Warm skin tone', tokenClass: 'town-swatch--skin-warm' },
  { id: 'skin_tan', label: 'Tan skin tone', tokenClass: 'town-swatch--skin-tan' },
  { id: 'skin_brown', label: 'Brown skin tone', tokenClass: 'town-swatch--skin-brown' },
  { id: 'skin_deep', label: 'Deep skin tone', tokenClass: 'town-swatch--skin-deep' },
]);

export const HAIR_COLOR_SWATCHES: readonly CreatorSwatchOption[] = Object.freeze([
  { id: 'hair_espresso', label: 'Espresso hair', tokenClass: 'town-swatch--hair-espresso' },
  { id: 'hair_black', label: 'Black hair', tokenClass: 'town-swatch--hair-black' },
  { id: 'hair_chestnut', label: 'Chestnut hair', tokenClass: 'town-swatch--hair-chestnut' },
  { id: 'hair_auburn', label: 'Auburn hair', tokenClass: 'town-swatch--hair-auburn' },
  { id: 'hair_blonde', label: 'Blonde hair', tokenClass: 'town-swatch--hair-blonde' },
]);

export const PRIMARY_COLOR_SWATCHES: readonly CreatorSwatchOption[] = Object.freeze([
  { id: 'shirt_teal', label: 'Teal top', tokenClass: 'town-swatch--shirt-teal' },
  { id: 'shirt_coral', label: 'Plum rose top', tokenClass: 'town-swatch--shirt-coral' },
  { id: 'shirt_gold', label: 'Warm sand top', tokenClass: 'town-swatch--shirt-gold' },
  { id: 'shirt_indigo', label: 'Indigo top', tokenClass: 'town-swatch--shirt-indigo' },
  { id: 'shirt_sage', label: 'Sage top', tokenClass: 'town-swatch--shirt-sage' },
]);

export const ACCENT_COLOR_SWATCHES: readonly CreatorSwatchOption[] = Object.freeze([
  { id: 'accent_navy', label: 'Navy bottoms', tokenClass: 'town-swatch--accent-navy' },
  { id: 'accent_charcoal', label: 'Charcoal bottoms', tokenClass: 'town-swatch--accent-charcoal' },
  { id: 'accent_khaki', label: 'Khaki bottoms', tokenClass: 'town-swatch--accent-khaki' },
  { id: 'accent_plum', label: 'Plum bottoms', tokenClass: 'town-swatch--accent-plum' },
  { id: 'accent_olive', label: 'Olive bottoms', tokenClass: 'town-swatch--accent-olive' },
]);

const VALID_KID_BODY_IDS = new Set(KID_BODIES.map((b) => b.id));
const VALID_ADULT_BODY_IDS = new Set(ADULT_BODIES.map((b) => b.id));
const VALID_ALL_BODY_IDS = new Set(ALL_BODIES.map((b) => b.id));
const VALID_SKIN_TONE_IDS = new Set(SKIN_TONE_SWATCHES.map((s) => s.id));
const VALID_HAIR_IDS = new Set(HAIR_STYLES.map((h) => h.id));
const VALID_HAIR_COLOR_IDS = new Set(HAIR_COLOR_SWATCHES.map((h) => h.id));
const VALID_PRIMARY_COLOR_IDS = new Set(PRIMARY_COLOR_SWATCHES.map((p) => p.id));
const VALID_ACCENT_COLOR_IDS = new Set(ACCENT_COLOR_SWATCHES.map((a) => a.id));
const GEAR_ORDER = STARTER_GEAR.map((g) => g.id);
const NPC_GEAR_ORDER = [...GEAR_ORDER, ...NPC_GEAR_IDS];
const NPC_GEAR_SET = new Set(NPC_GEAR_IDS);

export function isKidBodyId(id: string | null | undefined): boolean {
  return id != null && VALID_KID_BODY_IDS.has(id);
}

export function isAdultBodyId(id: string | null | undefined): boolean {
  return id != null && VALID_ADULT_BODY_IDS.has(id);
}

export function bodiesForLevel(level: CefrLevel): readonly CharacterPartOption[] {
  return isKidLevel(level) ? KID_BODIES : ADULT_BODIES;
}

export function normalizeAppearance(
  raw: CharacterAppearance,
  options: { readonly learnerLevel?: CefrLevel } = {},
): CharacterAppearance {
  const { learnerLevel } = options;
  const rawGear = new Set(raw.gearIds);
  const gearOrder = learnerLevel === undefined ? NPC_GEAR_ORDER : GEAR_ORDER;
  const normalizedGear = gearOrder.filter((id) => rawGear.has(id));

  let validBodyIds: ReadonlySet<string>;
  let fallbackBodyId: string;
  if (learnerLevel !== undefined) {
    const kid = isKidLevel(learnerLevel);
    validBodyIds = kid ? VALID_KID_BODY_IDS : VALID_ADULT_BODY_IDS;
    fallbackBodyId = defaultAppearanceForLevel(learnerLevel).bodyId;
  } else {
    validBodyIds = new Set([...VALID_ALL_BODY_IDS, ...NPC_BODY_IDS]);
    fallbackBodyId = DEFAULT_APPEARANCE.bodyId;
  }

  return makeCharacterAppearance({
    sex: raw.sex,
    bodyId: validBodyIds.has(raw.bodyId) ? raw.bodyId : fallbackBodyId,
    skinToneId: VALID_SKIN_TONE_IDS.has(raw.skinToneId)
      ? raw.skinToneId
      : DEFAULT_APPEARANCE.skinToneId,
    hairId:
      VALID_HAIR_IDS.has(raw.hairId) ||
      (learnerLevel === undefined && NPC_HAIR_IDS.has(raw.hairId))
        ? raw.hairId
        : DEFAULT_APPEARANCE.hairId,
    hairColorId: VALID_HAIR_COLOR_IDS.has(raw.hairColorId)
      ? raw.hairColorId
      : DEFAULT_APPEARANCE.hairColorId,
    primaryColorId: VALID_PRIMARY_COLOR_IDS.has(raw.primaryColorId)
      ? raw.primaryColorId
      : DEFAULT_APPEARANCE.primaryColorId,
    accentColorId: VALID_ACCENT_COLOR_IDS.has(raw.accentColorId)
      ? raw.accentColorId
      : DEFAULT_APPEARANCE.accentColorId,
    gearIds: normalizedGear,
  });
}

export function normalizePlayerAppearance(raw: CharacterAppearance): CharacterAppearance {
  const normalized = normalizeAppearance(raw);
  return makeCharacterAppearance({
    ...normalized,
    bodyId: NPC_BODY_IDS.has(normalized.bodyId)
      ? DEFAULT_ADULT_APPEARANCE.bodyId
      : normalized.bodyId,
    hairId: NPC_HAIR_IDS.has(normalized.hairId)
      ? DEFAULT_APPEARANCE.hairId
      : normalized.hairId,
    gearIds: normalized.gearIds.filter((id) => !NPC_GEAR_SET.has(id)),
  });
}

export function transitionKidToAdultAppearance(
  kidAppearance: CharacterAppearance,
): CharacterAppearance {
  let mappedBodyId: string;
  switch (kidAppearance.bodyId) {
    case 'body_child':
      mappedBodyId = 'body_casual_tee';
      break;
    case 'body_kid_hoodie':
      mappedBodyId = 'body_hoodie';
      break;
    case 'body_kid_dress':
      mappedBodyId = 'body_casual_skirt';
      break;
    case 'body_kid_overalls':
      mappedBodyId = 'body_work_shirt';
      break;
    case 'body_toddler':
      mappedBodyId = 'body_casual_tee';
      break;
    default:
      mappedBodyId = VALID_ADULT_BODY_IDS.has(kidAppearance.bodyId)
        ? kidAppearance.bodyId
        : 'body_casual_tee';
  }
  return normalizeAppearance(
    { ...kidAppearance, bodyId: mappedBodyId },
    { learnerLevel: 'a2' },
  );
}

const STAGE_SKIN_TONE_MAP: Readonly<Record<string, string>> = {
  skin_brown: 'skin_caramel',
};

const STAGE_HAIR_COLOR_MAP: Readonly<Record<string, string>> = {
  hair_espresso: 'hair_dark_brown',
  hair_chestnut: 'hair_brown',
};

/**
 * Maps canonical Flutter skin/hair swatch IDs to `@coqui/town-stage` aliases while passing
 * canonical creator garment colour IDs (`primaryColorId`, `accentColorId`) straight through
 * and keeping canonical IDs untouched in `TownSave`.
 */
export function toStageAppearance(appearance: CharacterAppearance): CharacterAppearance {
  return {
    ...appearance,
    skinToneId: STAGE_SKIN_TONE_MAP[appearance.skinToneId] ?? appearance.skinToneId,
    hairColorId: STAGE_HAIR_COLOR_MAP[appearance.hairColorId] ?? appearance.hairColorId,
  };
}
