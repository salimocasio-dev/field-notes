import { MOBILE_TOWN_STAGE_QUALITY } from '@coqui/contracts';
import type { MobileSceneGuardrails, ModelAssetEntry } from './types.ts';

export const MOBILE_SCENE_GUARDRAILS: MobileSceneGuardrails = Object.freeze({
  maxDevicePixelRatio: MOBILE_TOWN_STAGE_QUALITY.maxPixelRatio,
  shadowMapEnabled: MOBILE_TOWN_STAGE_QUALITY.shadows,
  floatPmremEnabled: MOBILE_TOWN_STAGE_QUALITY.floatEnvironmentMaps,
  maxConcurrentGlbs: 6,
  maxVisibleTriangles: 50_000,
  maxTextureEdge: 512,
  maxDrawCalls: 60,
});

/** All 75 starter pack models with exact triangle & texture limits from model-provenance.json. */
export const STARTER_MODEL_CATALOG: Readonly<Record<string, ModelAssetEntry>> = {
  ani_cat: { id: 'ani_cat', pack: 'starter', category: 'animals', triangles: 1157, maxTextureEdge: 512, drawCalls: 1 },
  ani_coqui: { id: 'ani_coqui', pack: 'starter', category: 'animals', triangles: 1159, maxTextureEdge: 512, drawCalls: 1 },
  ani_dog: { id: 'ani_dog', pack: 'starter', category: 'animals', triangles: 1149, maxTextureEdge: 512, drawCalls: 1 },
  body_apron_walking: { id: 'body_apron_walking', pack: 'starter', category: 'bodies', triangles: 4132, maxTextureEdge: 512, drawCalls: 1 },
  body_cardigan_walking: { id: 'body_cardigan_walking', pack: 'starter', category: 'bodies', triangles: 4140, maxTextureEdge: 512, drawCalls: 1 },
  body_casual_skirt_walking: { id: 'body_casual_skirt_walking', pack: 'starter', category: 'bodies', triangles: 4200, maxTextureEdge: 512, drawCalls: 1 },
  body_child_walking: { id: 'body_child_walking', pack: 'starter', category: 'bodies', triangles: 4093, maxTextureEdge: 512, drawCalls: 1 },
  body_kid_dress_walking: { id: 'body_kid_dress_walking', pack: 'starter', category: 'bodies', triangles: 4097, maxTextureEdge: 512, drawCalls: 1 },
  body_kid_hoodie_walking: { id: 'body_kid_hoodie_walking', pack: 'starter', category: 'bodies', triangles: 4186, maxTextureEdge: 512, drawCalls: 1 },
  body_kid_overalls_walking: { id: 'body_kid_overalls_walking', pack: 'starter', category: 'bodies', triangles: 4134, maxTextureEdge: 512, drawCalls: 1 },
  body_work_shirt_walking: { id: 'body_work_shirt_walking', pack: 'starter', category: 'bodies', triangles: 4058, maxTextureEdge: 512, drawCalls: 1 },
  ext_park_bench: { id: 'ext_park_bench', pack: 'starter', category: 'exteriors', triangles: 1152, maxTextureEdge: 512, drawCalls: 1 },
  ext_sidewalk_planter: { id: 'ext_sidewalk_planter', pack: 'starter', category: 'exteriors', triangles: 1809, maxTextureEdge: 512, drawCalls: 1 },
  ext_street_lamp: { id: 'ext_street_lamp', pack: 'starter', category: 'exteriors', triangles: 874, maxTextureEdge: 512, drawCalls: 1 },
  ext_tree_shade: { id: 'ext_tree_shade', pack: 'starter', category: 'exteriors', triangles: 1619, maxTextureEdge: 512, drawCalls: 1 },
  hair_bob: { id: 'hair_bob', pack: 'starter', category: 'hair', triangles: 914, maxTextureEdge: 512, drawCalls: 1 },
  hair_braids: { id: 'hair_braids', pack: 'starter', category: 'hair', triangles: 919, maxTextureEdge: 512, drawCalls: 1 },
  hair_bun: { id: 'hair_bun', pack: 'starter', category: 'hair', triangles: 827, maxTextureEdge: 512, drawCalls: 1 },
  hair_curly_afro: { id: 'hair_curly_afro', pack: 'starter', category: 'hair', triangles: 1878, maxTextureEdge: 512, drawCalls: 1 },
  hair_fade: { id: 'hair_fade', pack: 'starter', category: 'hair', triangles: 930, maxTextureEdge: 512, drawCalls: 1 },
  hair_ponytail: { id: 'hair_ponytail', pack: 'starter', category: 'hair', triangles: 1140, maxTextureEdge: 512, drawCalls: 1 },
  hair_short_messy: { id: 'hair_short_messy', pack: 'starter', category: 'hair', triangles: 1415, maxTextureEdge: 512, drawCalls: 1 },
  hair_side_part: { id: 'hair_side_part', pack: 'starter', category: 'hair', triangles: 1054, maxTextureEdge: 512, drawCalls: 1 },
  hair_wavy_mid: { id: 'hair_wavy_mid', pack: 'starter', category: 'hair', triangles: 1656, maxTextureEdge: 512, drawCalls: 1 },
  prop_alarm_clock: { id: 'prop_alarm_clock', pack: 'starter', category: 'props', triangles: 670, maxTextureEdge: 512, drawCalls: 1 },
  prop_apple: { id: 'prop_apple', pack: 'starter', category: 'props', triangles: 696, maxTextureEdge: 512, drawCalls: 1 },
  prop_avocado: { id: 'prop_avocado', pack: 'starter', category: 'props', triangles: 774, maxTextureEdge: 512, drawCalls: 1 },
  prop_banana: { id: 'prop_banana', pack: 'starter', category: 'props', triangles: 700, maxTextureEdge: 512, drawCalls: 1 },
  prop_bed: { id: 'prop_bed', pack: 'starter', category: 'props', triangles: 1563, maxTextureEdge: 512, drawCalls: 1 },
  prop_bistro_chair: { id: 'prop_bistro_chair', pack: 'starter', category: 'props', triangles: 1165, maxTextureEdge: 512, drawCalls: 1 },
  prop_blanket_folded: { id: 'prop_blanket_folded', pack: 'starter', category: 'props', triangles: 925, maxTextureEdge: 512, drawCalls: 1 },
  prop_bread: { id: 'prop_bread', pack: 'starter', category: 'props', triangles: 698, maxTextureEdge: 512, drawCalls: 1 },
  prop_broom: { id: 'prop_broom', pack: 'starter', category: 'props', triangles: 1096, maxTextureEdge: 512, drawCalls: 1 },
  prop_bucket: { id: 'prop_bucket', pack: 'starter', category: 'props', triangles: 696, maxTextureEdge: 512, drawCalls: 1 },
  prop_butter: { id: 'prop_butter', pack: 'starter', category: 'props', triangles: 773, maxTextureEdge: 512, drawCalls: 1 },
  prop_cheese: { id: 'prop_cheese', pack: 'starter', category: 'props', triangles: 672, maxTextureEdge: 512, drawCalls: 1 },
  prop_clipboard: { id: 'prop_clipboard', pack: 'starter', category: 'props', triangles: 676, maxTextureEdge: 512, drawCalls: 1 },
  prop_clothes_rack: { id: 'prop_clothes_rack', pack: 'starter', category: 'props', triangles: 1658, maxTextureEdge: 512, drawCalls: 1 },
  prop_coffee_bag: { id: 'prop_coffee_bag', pack: 'starter', category: 'props', triangles: 882, maxTextureEdge: 512, drawCalls: 1 },
  prop_cooking_pot: { id: 'prop_cooking_pot', pack: 'starter', category: 'props', triangles: 671, maxTextureEdge: 512, drawCalls: 1 },
  prop_cutlery: { id: 'prop_cutlery', pack: 'starter', category: 'props', triangles: 686, maxTextureEdge: 512, drawCalls: 1 },
  prop_desk_lamp: { id: 'prop_desk_lamp', pack: 'starter', category: 'props', triangles: 680, maxTextureEdge: 512, drawCalls: 1 },
  prop_dining_table: { id: 'prop_dining_table', pack: 'starter', category: 'props', triangles: 1105, maxTextureEdge: 512, drawCalls: 1 },
  prop_egg_carton: { id: 'prop_egg_carton', pack: 'starter', category: 'props', triangles: 1161, maxTextureEdge: 512, drawCalls: 1 },
  prop_fan: { id: 'prop_fan', pack: 'starter', category: 'props', triangles: 1132, maxTextureEdge: 512, drawCalls: 1 },
  prop_folders: { id: 'prop_folders', pack: 'starter', category: 'props', triangles: 1014, maxTextureEdge: 512, drawCalls: 1 },
  prop_fridge: { id: 'prop_fridge', pack: 'starter', category: 'props', triangles: 932, maxTextureEdge: 512, drawCalls: 1 },
  prop_frying_pan: { id: 'prop_frying_pan', pack: 'starter', category: 'props', triangles: 674, maxTextureEdge: 512, drawCalls: 1 },
  prop_glass_juice: { id: 'prop_glass_juice', pack: 'starter', category: 'props', triangles: 696, maxTextureEdge: 512, drawCalls: 1 },
  prop_houseplant: { id: 'prop_houseplant', pack: 'starter', category: 'props', triangles: 1388, maxTextureEdge: 512, drawCalls: 1 },
  prop_keys: { id: 'prop_keys', pack: 'starter', category: 'props', triangles: 684, maxTextureEdge: 512, drawCalls: 1 },
  prop_laptop: { id: 'prop_laptop', pack: 'starter', category: 'props', triangles: 735, maxTextureEdge: 512, drawCalls: 1 },
  prop_lightbulb: { id: 'prop_lightbulb', pack: 'starter', category: 'props', triangles: 600, maxTextureEdge: 512, drawCalls: 1 },
  prop_mailbox: { id: 'prop_mailbox', pack: 'starter', category: 'props', triangles: 760, maxTextureEdge: 512, drawCalls: 1 },
  prop_milk_carton: { id: 'prop_milk_carton', pack: 'starter', category: 'props', triangles: 673, maxTextureEdge: 512, drawCalls: 1 },
  prop_mirror_stand: { id: 'prop_mirror_stand', pack: 'starter', category: 'props', triangles: 1138, maxTextureEdge: 512, drawCalls: 1 },
  prop_mop: { id: 'prop_mop', pack: 'starter', category: 'props', triangles: 886, maxTextureEdge: 512, drawCalls: 1 },
  prop_mug: { id: 'prop_mug', pack: 'starter', category: 'props', triangles: 688, maxTextureEdge: 512, drawCalls: 1 },
  prop_orange: { id: 'prop_orange', pack: 'starter', category: 'props', triangles: 685, maxTextureEdge: 512, drawCalls: 1 },
  prop_phone: { id: 'prop_phone', pack: 'starter', category: 'props', triangles: 655, maxTextureEdge: 512, drawCalls: 1 },
  prop_plate: { id: 'prop_plate', pack: 'starter', category: 'props', triangles: 698, maxTextureEdge: 512, drawCalls: 1 },
  prop_radio: { id: 'prop_radio', pack: 'starter', category: 'props', triangles: 911, maxTextureEdge: 512, drawCalls: 1 },
  prop_rice_bag: { id: 'prop_rice_bag', pack: 'starter', category: 'props', triangles: 890, maxTextureEdge: 512, drawCalls: 1 },
  prop_serving_tray: { id: 'prop_serving_tray', pack: 'starter', category: 'props', triangles: 652, maxTextureEdge: 512, drawCalls: 1 },
  prop_sofa: { id: 'prop_sofa', pack: 'starter', category: 'props', triangles: 1552, maxTextureEdge: 512, drawCalls: 1 },
  prop_soup_bowl: { id: 'prop_soup_bowl', pack: 'starter', category: 'props', triangles: 973, maxTextureEdge: 512, drawCalls: 1 },
  prop_stove: { id: 'prop_stove', pack: 'starter', category: 'props', triangles: 1524, maxTextureEdge: 512, drawCalls: 1 },
  prop_suitcase: { id: 'prop_suitcase', pack: 'starter', category: 'props', triangles: 676, maxTextureEdge: 512, drawCalls: 1 },
  prop_tissue_box: { id: 'prop_tissue_box', pack: 'starter', category: 'props', triangles: 696, maxTextureEdge: 512, drawCalls: 1 },
  prop_tomato: { id: 'prop_tomato', pack: 'starter', category: 'props', triangles: 669, maxTextureEdge: 512, drawCalls: 1 },
  prop_toothbrush_soap: { id: 'prop_toothbrush_soap', pack: 'starter', category: 'props', triangles: 692, maxTextureEdge: 512, drawCalls: 1 },
  prop_trash_bin: { id: 'prop_trash_bin', pack: 'starter', category: 'props', triangles: 780, maxTextureEdge: 512, drawCalls: 1 },
  prop_umbrella_stand: { id: 'prop_umbrella_stand', pack: 'starter', category: 'props', triangles: 1146, maxTextureEdge: 512, drawCalls: 1 },
  prop_water_bottle: { id: 'prop_water_bottle', pack: 'starter', category: 'props', triangles: 684, maxTextureEdge: 512, drawCalls: 1 },
  veh_bicycle: { id: 'veh_bicycle', pack: 'starter', category: 'vehicles', triangles: 1607, maxTextureEdge: 512, drawCalls: 1 },
};

/** 29 verified non-starter GLBs from town-assets/models/ with 42%-target triangles (100% for bodies). */
export const EXTENDED_MODEL_CATALOG: Readonly<Record<string, ModelAssetEntry>> = {
  ani_bird_tropical: { id: 'ani_bird_tropical', pack: 'town_extended', category: 'animals', triangles: 697, maxTextureEdge: 512, drawCalls: 1 },
  body_casual_tee_walking: { id: 'body_casual_tee_walking', pack: 'town_extended', category: 'bodies', triangles: 4180, maxTextureEdge: 512, drawCalls: 1 },
  body_coat_medical_walking: { id: 'body_coat_medical_walking', pack: 'town_extended', category: 'bodies', triangles: 4074, maxTextureEdge: 512, drawCalls: 1 },
  body_formal_dress_walking: { id: 'body_formal_dress_walking', pack: 'town_extended', category: 'bodies', triangles: 4121, maxTextureEdge: 512, drawCalls: 1 },
  body_formal_suit_walking: { id: 'body_formal_suit_walking', pack: 'town_extended', category: 'bodies', triangles: 4154, maxTextureEdge: 512, drawCalls: 1 },
  body_hoodie_walking: { id: 'body_hoodie_walking', pack: 'town_extended', category: 'bodies', triangles: 4089, maxTextureEdge: 512, drawCalls: 1 },
  ext_plaza_fountain: { id: 'ext_plaza_fountain', pack: 'town_extended', category: 'exteriors', triangles: 1462, maxTextureEdge: 512, drawCalls: 1 },
  hair_long_straight: { id: 'hair_long_straight', pack: 'town_extended', category: 'hair', triangles: 926, maxTextureEdge: 512, drawCalls: 1 },
  prop_bandage_box: { id: 'prop_bandage_box', pack: 'town_extended', category: 'props', triangles: 490, maxTextureEdge: 512, drawCalls: 1 },
  prop_bills_mail: { id: 'prop_bills_mail', pack: 'town_extended', category: 'props', triangles: 691, maxTextureEdge: 512, drawCalls: 1 },
  prop_cake_slice: { id: 'prop_cake_slice', pack: 'town_extended', category: 'props', triangles: 684, maxTextureEdge: 512, drawCalls: 1 },
  prop_canned_food: { id: 'prop_canned_food', pack: 'town_extended', category: 'props', triangles: 537, maxTextureEdge: 512, drawCalls: 1 },
  prop_cash_register: { id: 'prop_cash_register', pack: 'town_extended', category: 'props', triangles: 1495, maxTextureEdge: 512, drawCalls: 1 },
  prop_coffee_cup_takeaway: { id: 'prop_coffee_cup_takeaway', pack: 'town_extended', category: 'props', triangles: 698, maxTextureEdge: 512, drawCalls: 1 },
  prop_gift_box: { id: 'prop_gift_box', pack: 'town_extended', category: 'props', triangles: 654, maxTextureEdge: 512, drawCalls: 1 },
  prop_iced_drink: { id: 'prop_iced_drink', pack: 'town_extended', category: 'props', triangles: 612, maxTextureEdge: 512, drawCalls: 1 },
  prop_medicine_bottle: { id: 'prop_medicine_bottle', pack: 'town_extended', category: 'props', triangles: 683, maxTextureEdge: 512, drawCalls: 1 },
  prop_menu_board: { id: 'prop_menu_board', pack: 'town_extended', category: 'props', triangles: 1131, maxTextureEdge: 512, drawCalls: 1 },
  prop_moving_box: { id: 'prop_moving_box', pack: 'town_extended', category: 'props', triangles: 690, maxTextureEdge: 512, drawCalls: 1 },
  prop_office_chair: { id: 'prop_office_chair', pack: 'town_extended', category: 'props', triangles: 1067, maxTextureEdge: 512, drawCalls: 1 },
  prop_onion: { id: 'prop_onion', pack: 'town_extended', category: 'props', triangles: 696, maxTextureEdge: 512, drawCalls: 1 },
  prop_paper_grocery_bag: { id: 'prop_paper_grocery_bag', pack: 'town_extended', category: 'props', triangles: 683, maxTextureEdge: 512, drawCalls: 1 },
  prop_pastry_case: { id: 'prop_pastry_case', pack: 'town_extended', category: 'props', triangles: 186, maxTextureEdge: 512, drawCalls: 1 },
  prop_shirt_stack: { id: 'prop_shirt_stack', pack: 'town_extended', category: 'props', triangles: 695, maxTextureEdge: 512, drawCalls: 1 },
  prop_shoebox: { id: 'prop_shoebox', pack: 'town_extended', category: 'props', triangles: 677, maxTextureEdge: 512, drawCalls: 1 },
  prop_thermometer: { id: 'prop_thermometer', pack: 'town_extended', category: 'props', triangles: 666, maxTextureEdge: 512, drawCalls: 1 },
  veh_bus: { id: 'veh_bus', pack: 'town_extended', category: 'vehicles', triangles: 1523, maxTextureEdge: 512, drawCalls: 1 },
  veh_car_sedan: { id: 'veh_car_sedan', pack: 'town_extended', category: 'vehicles', triangles: 1632, maxTextureEdge: 512, drawCalls: 1 },
  veh_food_cart: { id: 'veh_food_cart', pack: 'town_extended', category: 'vehicles', triangles: 1615, maxTextureEdge: 512, drawCalls: 1 },
};

export const MODEL_CATALOG: Readonly<Record<string, ModelAssetEntry>> = {
  ...STARTER_MODEL_CATALOG,
  ...EXTENDED_MODEL_CATALOG,
};

const maxStarterTriangles = (category: ModelAssetEntry['category']): number => {
  let best = 0;
  for (const entry of Object.values(STARTER_MODEL_CATALOG)) {
    if (entry.category === category && entry.triangles > best) {
      best = entry.triangles;
    }
  }
  return best;
};

export const PLAYER_MAX_BODY_HAIR_TRIANGLES: number =
  maxStarterTriangles('bodies') + maxStarterTriangles('hair');

export const HELD_PROP_MAX_TRIANGLES: number = Math.max(
  STARTER_MODEL_CATALOG['prop_banana']?.triangles ?? 0,
  STARTER_MODEL_CATALOG['prop_glass_juice']?.triangles ?? 0,
  STARTER_MODEL_CATALOG['prop_water_bottle']?.triangles ?? 0,
);

const ITEM_MODEL_ALIASES: Readonly<Record<string, string | null>> = {
  item_chair: 'prop_bistro_chair',
  item_table: 'prop_dining_table',
  item_lamp: 'prop_desk_lamp',
  item_milk: 'prop_milk_carton',
  item_water: 'prop_water_bottle',
  item_juice: 'prop_glass_juice',
  item_cup: 'prop_mug',
  item_tea: 'prop_mug',
  item_egg: 'prop_egg_carton',
  item_rice: 'prop_rice_bag',
  item_coffee: 'prop_coffee_bag',
  item_tree: 'ext_tree_shade',
  item_dog: 'ani_dog',
  item_cat: 'ani_cat',
  item_bird: 'ani_bird_tropical',
  item_duck: 'ani_bird_tropical',
  item_phone: 'prop_phone',
  item_cell_phone: 'prop_phone',
  item_computer: 'prop_laptop',
  item_book: 'prop_folders',
  item_paper: 'prop_clipboard',
  item_flower: 'prop_houseplant',
  item_music: 'prop_radio',
  item_song: 'prop_radio',
  item_clothes: 'prop_clothes_rack',
  item_shirt: 'prop_shirt_stack',
  item_shoes: 'prop_shoebox',
  item_mirror: 'prop_mirror_stand',
  item_pillow: 'prop_blanket_folded',
  item_morning: 'prop_alarm_clock',
  item_clock: 'prop_alarm_clock',
  item_key: 'prop_keys',
  item_money_pr: 'prop_cash_register',
  item_baguette: 'prop_bread',
  item_loaf: 'prop_bread',
  item_croissant: 'prop_croissant_plate',
  item_cake: 'prop_cake_slice',
  item_can: 'prop_canned_food',
  item_box: 'prop_moving_box',
  item_soda: 'prop_iced_drink',
  item_shaved_ice: 'prop_iced_drink',
  item_soup: 'prop_soup_bowl',
  item_pot: 'prop_cooking_pot',
  item_fork: 'prop_cutlery',
  item_spoon: 'prop_cutlery',
  item_knife: 'prop_cutlery',
  item_trash_can: 'prop_trash_bin',
  item_gift: 'prop_gift_box',
  item_bus: 'veh_bus',
  item_car: 'veh_car_sedan',
  item_bicycle: 'veh_bicycle',
  item_park_bench: 'ext_park_bench',
  item_menu: 'prop_menu_board',
  item_utility_bill: 'prop_bills_mail',
  item_electricity: 'prop_lightbulb',
  item_soap: 'prop_toothbrush_soap',
  item_tooth: 'prop_toothbrush_soap',
  item_fish_animal: null,
  item_beer: null,
  item_lemonade: null,
  item_cloud_nine: null,
};

const TAG_MODEL_MAP: Readonly<Record<string, string>> = {
  drink: 'prop_iced_drink',
};

/**
 * Resolves a Town touch area's 3D model ID. Honors valid explicit `explicitPropId`
 * first (per request #1524), then falls back to `TownItemSprites` alias/direct/tag
 * mappings, returning `null` when no honest 3D model exists.
 */
export function resolveItemModelId(
  itemId: string | null,
  explicitPropId: string | null,
  tags: readonly string[] = [],
  catalog: Readonly<Record<string, ModelAssetEntry>> = MODEL_CATALOG,
): string | null {
  if (explicitPropId !== null && explicitPropId !== '' && Object.hasOwn(catalog, explicitPropId)) {
    return explicitPropId;
  }
  if (itemId === null || itemId === '') return null;

  if (Object.hasOwn(ITEM_MODEL_ALIASES, itemId)) {
    const alias = ITEM_MODEL_ALIASES[itemId];
    return alias !== undefined && alias !== null && Object.hasOwn(catalog, alias) ? alias : null;
  }

  const bare = itemId.startsWith('item_') ? itemId.slice(5) : itemId;
  const direct = `prop_${bare}`;
  if (Object.hasOwn(catalog, direct)) {
    return direct;
  }

  if (!itemId.startsWith('item_')) {
    const viaAlias = ITEM_MODEL_ALIASES[`item_${bare}`];
    if (viaAlias !== undefined && viaAlias !== null && Object.hasOwn(catalog, viaAlias)) {
      return viaAlias;
    }
  }

  for (const tag of tags) {
    const mapped = TAG_MODEL_MAP[tag];
    if (mapped !== undefined && Object.hasOwn(catalog, mapped)) {
      return mapped;
    }
  }

  return null;
}
