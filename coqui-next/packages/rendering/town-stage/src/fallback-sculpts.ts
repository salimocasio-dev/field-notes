import type * as THREE from 'three';
import { resolveMaterialColor } from './palette.ts';
import {
  type ColoredGeometryPart,
  finalizeMergedParts,
  makeBox,
  makeCone,
  makeCyl,
  makeIco,
  type PropSculptContext,
} from './sculpt-primitives.ts';

function hasToken(ctx: PropSculptContext, candidates: readonly string[]): boolean {
  for (const word of candidates) {
    if (ctx.tokens.has(word) || ctx.idTokens.has(word)) {
      return true;
    }
  }
  return false;
}

const SEATING_BED_TOKENS = ['chair', 'sofa', 'couch', 'bench', 'bed'] as const;
const APPLIANCE_TOKENS = ['fridge', 'stove', 'oven'] as const;
const DRINK_CUP_TOKENS = ['cup', 'mug', 'coffee'] as const;
const DRINK_BOTTLE_TOKENS = ['milk', 'juice', 'soda', 'beer', 'hot_sauce'] as const;
const BOWL_FOOD_TOKENS = ['soup', 'food', 'rice'] as const;
const BAKED_DAIRY_TOKENS = ['bread', 'bun', 'cheese', 'butter', 'cake', 'egg'] as const;
const PRODUCE_TOKENS = [
  'apple',
  'orange',
  'banana',
  'avocado',
  'tomato',
  'onion',
  'fruit',
  'plantain',
  'potato',
  'pineapple',
  'lime',
] as const;
const ANIMAL_TOKENS = ['dog', 'cat', 'coqui', 'bird', 'duck'] as const;

function buildSeatingOrBedSculpt(ctx: PropSculptContext): THREE.Group | null {
  if (!hasToken(ctx, SEATING_BED_TOKENS)) return null;
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const frameColor = resolveMaterialColor('cedar_rafters', overrides);
  const legH = Math.min(0.14, boxH * 0.24);
  const lx = Math.max(0.06, boxW * 0.44);
  const lz = Math.max(0.06, boxD * 0.44);

  const legParts: ColoredGeometryPart[] = [
    { geometry: makeBox(0.06, legH, 0.06, cx - lx, minY + legH * 0.5, cz - lz), color: frameColor },
    { geometry: makeBox(0.06, legH, 0.06, cx + lx, minY + legH * 0.5, cz - lz), color: frameColor },
    { geometry: makeBox(0.06, legH, 0.06, cx - lx, minY + legH * 0.5, cz + lz), color: frameColor },
    { geometry: makeBox(0.06, legH, 0.06, cx + lx, minY + legH * 0.5, cz + lz), color: frameColor },
  ];

  if (hasToken(ctx, ['bed'])) {
    const mattressColor = resolveMaterialColor('linen_curtain', overrides);
    const blanketColor = resolveMaterialColor('bedroom_rug', overrides);
    const baseH = Math.max(0.08, boxH * 0.2);
    const mattH = Math.max(0.08, boxH * 0.24);
    const headH = Math.max(0.25, boxH * 0.86);
    const headD = Math.min(0.12, boxD * 0.14);
    return finalizeMergedParts(
      group,
      [
        ...legParts,
        { geometry: makeBox(boxW, baseH, boxD, cx, minY + legH + baseH * 0.5, cz), color: frameColor },
        {
          geometry: makeBox(
            boxW * 0.94,
            mattH,
            boxD * 0.9,
            cx,
            minY + legH + baseH + mattH * 0.5,
            cz + headD * 0.35,
          ),
          color: mattressColor,
        },
        {
          geometry: makeBox(
            boxW * 0.95,
            mattH * 0.45,
            boxD * 0.54,
            cx,
            minY + legH + baseH + mattH + mattH * 0.18,
            cz + boxD * 0.18,
          ),
          color: blanketColor,
        },
        {
          geometry: makeBox(boxW, headH, headD, cx, minY + legH + headH * 0.5, cz - boxD * 0.5 + headD * 0.5),
          color: frameColor,
        },
      ],
      registry,
      0.74,
      0.02,
    );
  }

  const cushionColor = resolveMaterialColor(
    hasToken(ctx, ['sofa', 'couch']) ? 'caribbean_rug' : 'linen_curtain',
    overrides,
  );
  const seatY = minY + legH;
  const seatH = Math.max(0.08, boxH * 0.26);
  const backH = Math.max(0.16, boxH - legH - seatH * 0.6);
  const backD = Math.min(0.14, boxD * 0.24);
  const parts: ColoredGeometryPart[] = [
    ...legParts,
    { geometry: makeBox(boxW, seatH * 0.55, boxD, cx, seatY + seatH * 0.28, cz), color: frameColor },
    { geometry: makeBox(boxW * 0.92, seatH * 0.65, boxD * 0.88, cx, seatY + seatH * 0.72, cz + backD * 0.2), color: cushionColor },
    {
      geometry: makeBox(boxW * 0.96, backH, backD, cx, seatY + seatH * 0.4 + backH * 0.5, cz - boxD * 0.5 + backD * 0.5),
      color: hasToken(ctx, ['sofa', 'couch']) ? cushionColor : frameColor,
    },
  ];

  if (hasToken(ctx, ['sofa', 'couch'])) {
    const armW = Math.min(0.14, boxW * 0.14);
    const armH = seatH + backH * 0.45;
    parts.push(
      { geometry: makeBox(armW, armH, boxD * 0.92, cx - boxW * 0.5 + armW * 0.5, seatY + armH * 0.5, cz), color: frameColor },
      { geometry: makeBox(armW, armH, boxD * 0.92, cx + boxW * 0.5 - armW * 0.5, seatY + armH * 0.5, cz), color: frameColor },
    );
  }

  return finalizeMergedParts(group, parts, registry, 0.72, 0.03);
}

function buildApplianceSculpt(ctx: PropSculptContext): THREE.Group | null {
  if (!hasToken(ctx, APPLIANCE_TOKENS)) return null;
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const bodyColor = resolveMaterialColor('white_plaster', overrides);
  const topColor = resolveMaterialColor('quartz_counter', overrides);
  const ironColor = resolveMaterialColor('wrought_iron', overrides);
  const brassColor = resolveMaterialColor('brass', overrides);

  if (hasToken(ctx, ['fridge'])) {
    const lowerH = boxH * 0.64;
    const upperH = boxH * 0.34;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, lowerH, boxD, cx, minY + lowerH * 0.5, cz), color: bodyColor },
        { geometry: makeBox(boxW, upperH, boxD, cx, minY + lowerH + 0.02 + upperH * 0.5, cz), color: topColor },
        { geometry: makeBox(0.03, upperH * 0.55, 0.04, cx + boxW * 0.34, minY + lowerH + upperH * 0.52, cz + boxD * 0.5 + 0.015), color: brassColor },
        { geometry: makeBox(0.03, lowerH * 0.45, 0.04, cx + boxW * 0.34, minY + lowerH * 0.58, cz + boxD * 0.5 + 0.015), color: brassColor },
      ],
      registry,
      0.38,
      0.16,
    );
  }

  // Stove / oven
  const topH = Math.min(0.06, boxH * 0.12);
  const bodyH = Math.max(0.12, boxH - topH);
  const burnerR = Math.min(boxW, boxD) * 0.16;
  const bx = boxW * 0.24;
  const bz = boxD * 0.22;
  return finalizeMergedParts(
    group,
    [
      { geometry: makeBox(boxW, bodyH, boxD, cx, minY + bodyH * 0.5, cz), color: bodyColor },
      { geometry: makeBox(boxW + 0.02, topH, boxD + 0.02, cx, minY + bodyH + topH * 0.5, cz), color: topColor },
      { geometry: makeBox(boxW * 0.72, bodyH * 0.46, 0.03, cx, minY + bodyH * 0.46, cz + boxD * 0.5 + 0.006), color: ironColor },
      { geometry: makeBox(boxW * 0.64, 0.03, 0.04, cx, minY + bodyH * 0.78, cz + boxD * 0.5 + 0.02), color: brassColor },
      { geometry: makeCyl(burnerR, burnerR, 0.02, cx - bx, minY + boxH + 0.008, cz - bz, 10), color: ironColor },
      { geometry: makeCyl(burnerR, burnerR, 0.02, cx + bx, minY + boxH + 0.008, cz - bz, 10), color: ironColor },
      { geometry: makeCyl(burnerR, burnerR, 0.02, cx - bx, minY + boxH + 0.008, cz + bz, 10), color: ironColor },
      { geometry: makeCyl(burnerR, burnerR, 0.02, cx + bx, minY + boxH + 0.008, cz + bz, 10), color: ironColor },
    ],
    registry,
    0.42,
    0.2,
  );
}

function buildFoodAndDrinkSculpt(ctx: PropSculptContext): THREE.Group | null {
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides, key } = ctx;
  const ochreColor = resolveMaterialColor('ochre_stucco', overrides);
  const terraColor = resolveMaterialColor('terracotta_tile', overrides);
  const grassColor = resolveMaterialColor('park_meadow_grass', overrides);
  const creamColor = resolveMaterialColor('cream_trim', overrides);
  const whiteColor = resolveMaterialColor('white_plaster', overrides);
  const blockColor = resolveMaterialColor('butcher_block', overrides);
  const amberColor = resolveMaterialColor('warm_amber_glass', overrides);

  if (hasToken(ctx, DRINK_CUP_TOKENS)) {
    const r = Math.min(boxW, boxD) * 0.36;
    const isCoffeeBag = key.includes('coffee') && boxH > 0.22;
    if (isCoffeeBag) {
      return finalizeMergedParts(
        group,
        [
          { geometry: makeBox(boxW * 0.82, boxH * 0.84, boxD * 0.72, cx, minY + boxH * 0.42, cz), color: blockColor },
          { geometry: makeBox(boxW * 0.7, boxH * 0.24, boxD * 0.76, cx, minY + boxH * 0.52, cz), color: creamColor },
          { geometry: makeBox(boxW * 0.76, boxH * 0.14, boxD * 0.6, cx, minY + boxH * 0.91, cz), color: terraColor },
        ],
        registry,
        0.68,
        0.02,
      );
    }
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(r, r * 0.78, boxH * 0.9, cx, minY + boxH * 0.45, cz, 12), color: whiteColor },
        { geometry: makeBox(r * 0.42, boxH * 0.52, r * 0.28, cx + r * 0.92, minY + boxH * 0.48, cz), color: creamColor },
        { geometry: makeCyl(r * 0.84, r * 0.84, boxH * 0.08, cx, minY + boxH * 0.88, cz, 10), color: ochreColor },
      ],
      registry,
      0.42,
      0.04,
    );
  }

  if (hasToken(ctx, DRINK_BOTTLE_TOKENS) || key.includes('hot_sauce')) {
    const isMilk = hasToken(ctx, ['milk']);
    const bodyColor = isMilk
      ? whiteColor
      : hasToken(ctx, ['juice'])
        ? ochreColor
        : hasToken(ctx, ['soda', 'lime'])
          ? grassColor
          : key.includes('hot_sauce')
            ? terraColor
            : amberColor;
    const r = Math.min(boxW, boxD) * 0.34;
    const bodyH = boxH * 0.68;
    const neckH = boxH * 0.26;
    return finalizeMergedParts(
      group,
      [
        {
          geometry: isMilk
            ? makeBox(boxW * 0.78, bodyH, boxD * 0.78, cx, minY + bodyH * 0.5, cz)
            : makeCyl(r, r * 0.96, bodyH, cx, minY + bodyH * 0.5, cz, 12),
          color: bodyColor,
        },
        {
          geometry: isMilk
            ? makeCone(r * 1.15, neckH, cx, minY + bodyH + neckH * 0.5, cz, 4)
            : makeCyl(r * 0.48, r * 0.86, neckH, cx, minY + bodyH + neckH * 0.5, cz, 10),
          color: isMilk ? creamColor : bodyColor,
        },
        { geometry: makeCyl(r * 0.52, r * 0.52, boxH * 0.08, cx, minY + boxH - boxH * 0.04, cz, 10), color: creamColor },
      ],
      registry,
      0.38,
      0.06,
    );
  }

  if (hasToken(ctx, BOWL_FOOD_TOKENS)) {
    const r = Math.min(boxW, boxD) * 0.44;
    const bowlH = boxH * 0.56;
    const fillColor = hasToken(ctx, ['rice']) ? whiteColor : ochreColor;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(r, r * 0.68, bowlH, cx, minY + bowlH * 0.5, cz, 12), color: terraColor },
        { geometry: makeIco(r * 0.7, cx, minY + bowlH + r * 0.16, cz, 1), color: fillColor },
        { geometry: makeCyl(r * 0.48, r * 0.48, 0.02, cx, minY + bowlH + r * 0.44, cz, 8), color: grassColor },
      ],
      registry,
      0.66,
      0.02,
    );
  }

  if (hasToken(ctx, BAKED_DAIRY_TOKENS)) {
    const mainColor = hasToken(ctx, ['bread', 'bun'])
      ? blockColor
      : hasToken(ctx, ['cheese', 'butter'])
        ? ochreColor
        : creamColor;
    const topColor = hasToken(ctx, ['cake']) ? terraColor : hasToken(ctx, ['egg']) ? whiteColor : creamColor;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.94, boxH * 0.24, boxD * 0.94, cx, minY + boxH * 0.12, cz), color: whiteColor },
        { geometry: makeBox(boxW * 0.78, boxH * 0.54, boxD * 0.72, cx, minY + boxH * 0.48, cz), color: mainColor },
        { geometry: makeBox(boxW * 0.66, boxH * 0.22, boxD * 0.62, cx, minY + boxH * 0.82, cz), color: topColor },
      ],
      registry,
      0.68,
      0.02,
    );
  }

  if (hasToken(ctx, PRODUCE_TOKENS)) {
    const bodyColor = hasToken(ctx, ['apple', 'tomato'])
      ? terraColor
      : hasToken(ctx, ['avocado', 'lime'])
        ? grassColor
        : hasToken(ctx, ['potato'])
          ? blockColor
          : hasToken(ctx, ['onion'])
            ? creamColor
            : ochreColor;
    const r = Math.min(boxW, boxH, boxD) * 0.42;
    const isElongated = hasToken(ctx, ['banana', 'plantain']);
    const mainGeo = isElongated
      ? makeBox(boxW * 0.86, boxH * 0.48, boxD * 0.36, cx, minY + boxH * 0.36, cz)
      : makeIco(r, cx, minY + r * 0.95, cz, 1);
    return finalizeMergedParts(
      group,
      [
        { geometry: mainGeo, color: bodyColor },
        { geometry: makeCyl(r * 0.16, r * 0.22, Math.max(0.03, boxH * 0.24), cx, minY + boxH * 0.82, cz, 6), color: grassColor },
      ],
      registry,
      0.62,
      0.02,
    );
  }

  return null;
}

function buildAnimalSculpt(ctx: PropSculptContext): THREE.Group | null {
  if (!hasToken(ctx, ANIMAL_TOKENS)) return null;
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const grassColor = resolveMaterialColor('park_meadow_grass', overrides);
  const blockColor = resolveMaterialColor('butcher_block', overrides);
  const ochreColor = resolveMaterialColor('ochre_stucco', overrides);
  const terraColor = resolveMaterialColor('terracotta_tile', overrides);
  const creamColor = resolveMaterialColor('cream_trim', overrides);
  const glowColor = resolveMaterialColor('window_glow', overrides);

  if (hasToken(ctx, ['coqui'])) {
    const r = Math.min(boxW, boxD) * 0.36;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeIco(r, cx, minY + boxH * 0.42, cz, 1), color: grassColor },
        { geometry: makeIco(r * 0.65, cx, minY + boxH * 0.64, cz + r * 0.42, 1), color: grassColor },
        { geometry: makeIco(r * 0.24, cx - r * 0.3, minY + boxH * 0.82, cz + r * 0.56, 0), color: glowColor },
        { geometry: makeIco(r * 0.24, cx + r * 0.3, minY + boxH * 0.82, cz + r * 0.56, 0), color: glowColor },
      ],
      registry,
      0.58,
      0.02,
    );
  }

  if (hasToken(ctx, ['bird', 'duck'])) {
    const bodyColor = hasToken(ctx, ['duck']) ? creamColor : ochreColor;
    const r = Math.min(boxW, boxH, boxD) * 0.34;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeIco(r, cx, minY + boxH * 0.4, cz, 1), color: bodyColor },
        { geometry: makeIco(r * 0.58, cx, minY + boxH * 0.72, cz + r * 0.45, 1), color: bodyColor },
        { geometry: makeBox(r * 0.36, r * 0.22, r * 0.48, cx, minY + boxH * 0.7, cz + r * 0.96), color: terraColor },
      ],
      registry,
      0.64,
      0.02,
    );
  }

  // Dog / cat
  const coatColor = hasToken(ctx, ['cat']) ? ochreColor : blockColor;
  const legH = boxH * 0.34;
  const bodyH = boxH * 0.38;
  const headR = Math.min(boxW, boxD) * 0.24;
  return finalizeMergedParts(
    group,
    [
      { geometry: makeBox(boxW * 0.52, bodyH, boxD * 0.68, cx, minY + legH + bodyH * 0.5, cz), color: coatColor },
      { geometry: makeBox(boxW * 0.14, legH, boxD * 0.14, cx - boxW * 0.16, minY + legH * 0.5, cz + boxD * 0.2), color: coatColor },
      { geometry: makeBox(boxW * 0.14, legH, boxD * 0.14, cx + boxW * 0.16, minY + legH * 0.5, cz + boxD * 0.2), color: coatColor },
      { geometry: makeBox(boxW * 0.14, legH, boxD * 0.14, cx - boxW * 0.16, minY + legH * 0.5, cz - boxD * 0.2), color: coatColor },
      { geometry: makeBox(boxW * 0.14, legH, boxD * 0.14, cx + boxW * 0.16, minY + legH * 0.5, cz - boxD * 0.2), color: coatColor },
      { geometry: makeIco(headR, cx, minY + legH + bodyH + headR * 0.65, cz + boxD * 0.24, 1), color: coatColor },
      { geometry: makeCone(headR * 0.34, headR * 0.65, cx - headR * 0.55, minY + boxH - headR * 0.2, cz + boxD * 0.24, 4), color: terraColor },
      { geometry: makeCone(headR * 0.34, headR * 0.65, cx + headR * 0.55, minY + boxH - headR * 0.2, cz + boxD * 0.24, 4), color: terraColor },
      { geometry: makeBox(boxW * 0.28, 0.04, boxD * 0.18, cx, minY + legH + bodyH * 0.92, cz + boxD * 0.24), color: creamColor },
    ],
    registry,
    0.72,
    0.02,
  );
}

/**
 * Builds readable, single-draw-call Noche-safe procedural fallbacks for furniture,
 * appliances, food/produce/drinks, and animals when no GLB model is available.
 */
export function buildFallbackCategorySculpt(ctx: PropSculptContext): THREE.Group | null {
  return (
    buildSeatingOrBedSculpt(ctx) ??
    buildApplianceSculpt(ctx) ??
    buildFoodAndDrinkSculpt(ctx) ??
    buildAnimalSculpt(ctx)
  );
}
