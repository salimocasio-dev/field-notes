// @vitest-environment jsdom
import type * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import {
  buildFallbackCharacter,
  DisposableRegistry,
  resolveGarmentColor,
  resolveHairColor,
} from '../src/index.ts';
import { isMesh } from '../src/types.ts';
import { DEFAULT_APPEARANCE } from './helpers.ts';

const CREATOR_TOP_COLOR_IDS = [
  'shirt_teal',
  'shirt_coral',
  'shirt_gold',
  'shirt_indigo',
  'shirt_sage',
] as const;

const CREATOR_BOTTOM_COLOR_IDS = [
  'accent_navy',
  'accent_charcoal',
  'accent_khaki',
  'accent_plum',
  'accent_olive',
] as const;

const ALL_CREATOR_GARMENT_COLOR_IDS = [
  ...CREATOR_TOP_COLOR_IDS,
  ...CREATOR_BOTTOM_COLOR_IDS,
] as const;

function linearRgbDistance(a: THREE.Color, b: THREE.Color): number {
  const dr = a.r - b.r;
  const dg = a.g - b.g;
  const db = a.b - b.b;
  return Math.sqrt(dr * dr + dg * dg + db * db);
}

function assertObeysNocheNoRedHue(color: THREE.Color, label: string): void {
  const hsl = { h: 0, s: 0, l: 0 };
  color.getHSL(hsl);
  const deg = ((hsl.h * 360) % 360 + 360) % 360;
  if (hsl.s >= 0.24 && hsl.l >= 0.1) {
    expect(deg >= 15 && deg < 345, `${label} hue ${deg.toFixed(1)} violates Noche no-red rule`).toBe(true);
  }
}

function getFallbackBodyVertexColorSignature(
  primaryColorId: string,
  accentColorId: string,
): string {
  const reg = new DisposableRegistry();
  try {
    const character = buildFallbackCharacter(
      {
        ...DEFAULT_APPEARANCE,
        primaryColorId,
        accentColorId,
      },
      reg,
    );

    let bodyColorAttr: THREE.BufferAttribute | THREE.InterleavedBufferAttribute | undefined;
    character.root.traverse((obj) => {
      if (bodyColorAttr || !isMesh(obj)) return;
      if (!obj.geometry.hasAttribute('color')) return;
      bodyColorAttr = obj.geometry.getAttribute('color');
    });

    expect(bodyColorAttr).toBeDefined();
    if (!bodyColorAttr) {
      return '';
    }

    const values: string[] = [];
    for (let i = 0; i < bodyColorAttr.count; i += 1) {
      values.push(
        `${bodyColorAttr.getX(i).toFixed(4)},${bodyColorAttr.getY(i).toFixed(4)},${bodyColorAttr.getZ(i).toFixed(4)}`,
      );
    }
    return values.join('|');
  } finally {
    reg.disposeAll();
  }
}

describe('Garment colour palette for creator swatches', () => {
  it('resolves every creator garment colour ID distinctly from the unknown-ID fallback', () => {
    const fallback = resolveGarmentColor('unknown_creator_garment_id');
    const fallbackHex = fallback.getHexString();

    for (const colorId of ALL_CREATOR_GARMENT_COLOR_IDS) {
      const resolved = resolveGarmentColor(colorId);
      expect(resolved.getHexString(), `${colorId} matched fallback hex`).not.toBe(fallbackHex);
      expect(
        linearRgbDistance(resolved, fallback),
        `${colorId} too close to fallback colour`,
      ).toBeGreaterThan(0.05);
    }
  });

  it('resolves all 10 creator garment colour IDs to pairwise distinct colours', () => {
    const resolvedEntries = ALL_CREATOR_GARMENT_COLOR_IDS.map((id) => ({
      id,
      color: resolveGarmentColor(id),
    }));

    const uniqueHexes = new Set(resolvedEntries.map((entry) => entry.color.getHexString()));
    expect(uniqueHexes.size).toBe(ALL_CREATOR_GARMENT_COLOR_IDS.length);

    for (let i = 0; i < resolvedEntries.length; i += 1) {
      for (let j = i + 1; j < resolvedEntries.length; j += 1) {
        const a = resolvedEntries[i];
        const b = resolvedEntries[j];
        if (!a || !b) continue;
        expect(
          linearRgbDistance(a.color, b.color),
          `${a.id} and ${b.id} are not pairwise distinct`,
        ).toBeGreaterThan(0.05);
      }
    }
  });

  it('obeys the Noche no-red-hue rule for every creator garment colour and fallback', () => {
    assertObeysNocheNoRedHue(resolveGarmentColor('unknown_creator_garment_id'), 'fallback');
    for (const colorId of ALL_CREATOR_GARMENT_COLOR_IDS) {
      assertObeysNocheNoRedHue(resolveGarmentColor(colorId), colorId);
    }
  });

  it('applies distinct vertex colours in buildFallbackCharacter for all 5 creator tops and 5 creator bottoms', () => {
    const topSignatures = new Set(
      CREATOR_TOP_COLOR_IDS.map((topId) =>
        getFallbackBodyVertexColorSignature(topId, CREATOR_BOTTOM_COLOR_IDS[0]),
      ),
    );
    expect(topSignatures.size).toBe(CREATOR_TOP_COLOR_IDS.length);

    const bottomSignatures = new Set(
      CREATOR_BOTTOM_COLOR_IDS.map((bottomId) =>
        getFallbackBodyVertexColorSignature(CREATOR_TOP_COLOR_IDS[0], bottomId),
      ),
    );
    expect(bottomSignatures.size).toBe(CREATOR_BOTTOM_COLOR_IDS.length);
  });
});

describe('Hair colour palette', () => {
  it('keeps hair_gray a neutral mid gray, clearly darker than hair_silver', () => {
    const gray = { h: 0, s: 0, l: 0 };
    const silver = { h: 0, s: 0, l: 0 };
    resolveHairColor('hair_gray').getHSL(gray);
    resolveHairColor('hair_silver').getHSL(silver);
    expect(gray.s).toBeLessThan(0.15);
    expect(gray.l).toBeGreaterThanOrEqual(0.4);
    expect(gray.l).toBeLessThanOrEqual(0.6);
    expect(silver.l - gray.l).toBeGreaterThanOrEqual(0.08);
    // It must not fall back to the unknown-ID brown.
    expect(resolveHairColor('hair_gray').getHex()).not.toBe(resolveHairColor('unknown_hair').getHex());
  });
});
