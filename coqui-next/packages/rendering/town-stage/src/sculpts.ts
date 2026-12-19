import * as THREE from 'three';
import { srgbTone } from './family-house/artwork-materials.ts';
import { buildFallbackCategorySculpt } from './fallback-sculpts.ts';
import type { DisposableRegistry } from './materials.ts';
import { resolveMaterialColor } from './palette.ts';
import {
  type ColoredGeometryPart,
  finalizeMergedParts,
  makeBox,
  makeCone,
  makeCyl,
  makeIco,
  mergeColoredParts,
  mergeUniformParts,
  type PropSculptContext,
} from './sculpt-primitives.ts';
import type {
  StageScenePropPlacement,
  StageSceneShell,
  ThreeTownStagePaletteOverrides,
} from './types.ts';

export { type ColoredGeometryPart, mergeColoredParts, mergeUniformParts };

function createStripedBallTexture(
  stripeA: THREE.Color,
  stripeB: THREE.Color,
  registry: DisposableRegistry,
): THREE.CanvasTexture | null {
  if (
    typeof document === 'undefined' ||
    (typeof navigator !== 'undefined' && navigator.userAgent.includes('jsdom'))
  ) {
    return null;
  }
  const canvas = document.createElement('canvas');
  canvas.width = 64;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');
  if (!ctx) return null;

  ctx.fillStyle = stripeA.getStyle();
  ctx.fillRect(0, 0, 64, 64);
  ctx.fillStyle = stripeB.getStyle();
  ctx.fillRect(0, 22, 64, 20);
  ctx.fillRect(24, 0, 16, 64);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return registry.trackTexture(tex);
}

function buildBallSculpt(
  w: number,
  h: number,
  d: number,
  cx: number,
  minY: number,
  cz: number,
  isOccludable: boolean,
  registry: DisposableRegistry,
  overrides?: ThreeTownStagePaletteOverrides,
): THREE.Group {
  const group = new THREE.Group();
  const radius = Math.max(0.12, Math.min(w, h, d) * 0.5);
  const geo = registry.trackGeometry(new THREE.SphereGeometry(radius, 16, 12));
  const colorA = resolveMaterialColor('terracotta_tile', overrides);
  const colorB = resolveMaterialColor('cream_trim', overrides);
  const tex = createStripedBallTexture(colorA, colorB, registry);

  const mat = registry.trackMaterial(
    new THREE.MeshStandardMaterial({
      color: tex ? colorB : colorA,
      ...(tex ? { map: tex } : {}),
      roughness: 0.45,
      metalness: 0.05,
    }),
  );
  if (isOccludable) {
    mat.needsUpdate = true;
  }
  const mesh = new THREE.Mesh(geo, mat);
  mesh.position.set(cx, minY + radius, cz);
  group.add(mesh);
  return group;
}

function buildFacadeSculpt(ctx: PropSculptContext): THREE.Group {
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides, shell } = ctx;
  const wallColor = resolveMaterialColor(shell?.wallMaterial ?? 'ochre_stucco', overrides);
  const zocaloColor = resolveMaterialColor(shell?.wallBaseMaterial ?? 'navy_zocalo', overrides);
  const faTrimColor = resolveMaterialColor(shell?.trimMaterial ?? 'white_plaster', overrides);

  const plinthH = Math.min(0.08, boxH * 0.03);
  const zocaloH = Math.min(0.62, boxH * 0.22);
  const corniceH = Math.min(0.16, boxH * 0.06);
  const mainH = Math.max(0.2, boxH - zocaloH - corniceH);
  const pilasterH = Math.max(0.2, boxH - corniceH);
  const pilasterOffsetX = Math.max(0.1, boxW * 0.5 - 0.08);

  return finalizeMergedParts(
    group,
    [
      { geometry: makeBox(boxW + 0.04, plinthH, boxD + 0.04, cx, minY + plinthH * 0.5, cz), color: faTrimColor },
      { geometry: makeBox(boxW, zocaloH, boxD, cx, minY + zocaloH * 0.5, cz), color: zocaloColor },
      { geometry: makeBox(boxW, mainH, boxD * 0.96, cx, minY + zocaloH + mainH * 0.5, cz), color: wallColor },
      {
        geometry: makeBox(boxW + 0.06, corniceH, boxD + 0.08, cx, minY + boxH - corniceH * 0.5, cz),
        color: faTrimColor,
      },
      {
        geometry: makeBox(0.16, pilasterH, boxD + 0.04, cx - pilasterOffsetX, minY + pilasterH * 0.5, cz),
        color: faTrimColor,
      },
      {
        geometry: makeBox(0.16, pilasterH, boxD + 0.04, cx + pilasterOffsetX, minY + pilasterH * 0.5, cz),
        color: faTrimColor,
      },
    ],
    registry,
    0.88,
    0.0,
  );
}

function buildBalconySculpt(ctx: PropSculptContext): THREE.Group {
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const trimColor = resolveMaterialColor('cream_trim', overrides);
  const stoneColor = resolveMaterialColor('plinth_stone', overrides);
  const ironColor = resolveMaterialColor('wrought_iron', overrides);

  const slabH = Math.min(0.1, boxH * 0.2);
  const parts: ColoredGeometryPart[] = [
    { geometry: makeBox(boxW, slabH, boxD, cx, minY + slabH * 0.5, cz), color: trimColor },
  ];

  // Under-slab corbel brackets
  const corbelCount = 4;
  const corbelH = Math.min(0.08, Math.max(0.03, slabH * 0.85));
  for (let i = 0; i < corbelCount; i += 1) {
    const t = -0.36 + (i / (corbelCount - 1)) * 0.72;
    parts.push({
      geometry: makeBox(0.07, corbelH, boxD * 0.68, cx + t * boxW, minY + corbelH * 0.4, cz + boxD * 0.08),
      color: stoneColor,
    });
  }

  const railBottomY = minY + slabH + 0.025;
  const railTopY = minY + boxH - 0.02;
  const railH = Math.max(0.08, railTopY - railBottomY);
  const railMidY = railBottomY + railH * 0.5;
  const frontZ = cz + boxD * 0.5 - 0.03;
  const backZ = cz - boxD * 0.5 + 0.03;
  const leftX = cx - boxW * 0.5 + 0.025;
  const rightX = cx + boxW * 0.5 - 0.025;

  // Front & side wrought-iron handrails and bottom rails
  parts.push(
    { geometry: makeBox(boxW, 0.04, 0.04, cx, railTopY, frontZ), color: ironColor },
    { geometry: makeBox(boxW, 0.03, 0.03, cx, railBottomY, frontZ), color: ironColor },
    { geometry: makeBox(0.04, 0.04, boxD, leftX, railTopY, cz), color: ironColor },
    { geometry: makeBox(0.04, 0.04, boxD, rightX, railTopY, cz), color: ironColor },
    { geometry: makeBox(0.03, 0.03, boxD, leftX, railBottomY, cz), color: ironColor },
    { geometry: makeBox(0.03, 0.03, boxD, rightX, railBottomY, cz), color: ironColor },
    // 4 corner posts
    { geometry: makeBox(0.04, railH, 0.04, leftX, railMidY, frontZ), color: ironColor },
    { geometry: makeBox(0.04, railH, 0.04, rightX, railMidY, frontZ), color: ironColor },
    { geometry: makeBox(0.04, railH, 0.04, leftX, railMidY, backZ), color: ironColor },
    { geometry: makeBox(0.04, railH, 0.04, rightX, railMidY, backZ), color: ironColor },
  );

  // Evenly spaced front balustrade pickets
  const picketCount = Math.min(12, Math.max(4, Math.round(boxW / 0.28)));
  const spanW = Math.max(0.1, boxW - 0.16);
  for (let i = 0; i < picketCount; i += 1) {
    const px = cx - spanW * 0.5 + (picketCount === 1 ? spanW * 0.5 : (i / (picketCount - 1)) * spanW);
    parts.push({
      geometry: makeBox(0.02, railH, 0.02, px, railMidY, frontZ),
      color: ironColor,
    });
  }

  // Side balustrade pickets
  const sideSpanD = Math.max(0.08, boxD - 0.14);
  for (const offset of [-0.25, 0.25]) {
    const pz = cz + offset * sideSpanD;
    parts.push(
      { geometry: makeBox(0.02, railH, 0.02, leftX, railMidY, pz), color: ironColor },
      { geometry: makeBox(0.02, railH, 0.02, rightX, railMidY, pz), color: ironColor },
    );
  }

  return finalizeMergedParts(group, parts, registry, 0.55, 0.35);
}

function buildCarportSculpt(ctx: PropSculptContext): THREE.Group {
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const roofColor = resolveMaterialColor('terracotta_roof', overrides);
  const whiteColor = resolveMaterialColor('white_plaster', overrides);
  const plinthColor = resolveMaterialColor('plinth_stone', overrides);

  const roofH = Math.min(0.14, boxH * 0.14);
  const fasciaH = Math.min(0.06, boxH * 0.08);
  const topY = minY + boxH;
  const eaveBottomY = topY - roofH - fasciaH;
  const baseY = minY > 0 && minY <= 0.5 ? 0 : minY;
  const totalSupportH = Math.max(0.2, eaveBottomY - baseY);
  const footH = Math.min(0.12, totalSupportH * 0.15);
  const colH = Math.max(0.08, totalSupportH - footH);

  const parts: ColoredGeometryPart[] = [
    { geometry: makeBox(boxW, roofH, boxD, cx, topY - roofH * 0.5, cz), color: roofColor },
    {
      geometry: makeBox(boxW + 0.04, fasciaH, boxD + 0.04, cx, topY - roofH - fasciaH * 0.5, cz),
      color: whiteColor,
    },
  ];

  const colOffsetX = Math.max(0.08, boxW * 0.5 - 0.1);
  const colOffsetZ = Math.max(0.08, boxD * 0.5 - 0.1);
  for (const sx of [-1, 1]) {
    for (const sz of [-1, 1]) {
      const px = cx + sx * colOffsetX;
      const pz = cz + sz * colOffsetZ;
      parts.push(
        { geometry: makeBox(0.14, footH, 0.14, px, baseY + footH * 0.5, pz), color: plinthColor },
        { geometry: makeBox(0.1, colH, 0.1, px, baseY + footH + colH * 0.5, pz), color: whiteColor },
      );
    }
  }

  return finalizeMergedParts(group, parts, registry, 0.76, 0.03);
}

function buildStairsSculpt(ctx: PropSculptContext): THREE.Group {
  const { boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const riserColor = resolveMaterialColor('sidewalk_stone', overrides);
  const treadColor = resolveMaterialColor('porch_tile', overrides);
  const trimColor = resolveMaterialColor('cream_trim', overrides);

  const parts: ColoredGeometryPart[] = [];
  const stepD = boxD / 3;
  const stepRise = boxH / 3;
  for (let i = 0; i < 3; i += 1) {
    const totalH = (i + 1) * stepRise;
    const treadH = Math.min(0.025, totalH * 0.25);
    const riserH = Math.max(0.01, totalH - treadH);
    const stepZ = cz + boxD * 0.5 - (i + 0.5) * stepD;
    parts.push(
      { geometry: makeBox(Math.max(0.1, boxW - 0.08), riserH, stepD, cx, minY + riserH * 0.5, stepZ), color: riserColor },
      {
        geometry: makeBox(Math.max(0.12, boxW - 0.06), treadH, stepD + 0.02, cx, minY + riserH + treadH * 0.5, stepZ),
        color: treadColor,
      },
    );
  }
  const cheekH = Math.max(0.04, boxH * 0.55);
  parts.push(
    { geometry: makeBox(0.05, cheekH, boxD, cx - boxW * 0.5 + 0.025, minY + cheekH * 0.5, cz), color: trimColor },
    { geometry: makeBox(0.05, cheekH, boxD, cx + boxW * 0.5 - 0.025, minY + cheekH * 0.5, cz), color: trimColor },
  );

  return finalizeMergedParts(group, parts, registry, 0.84, 0.02);
}

function buildShorelineSculpt(ctx: PropSculptContext): THREE.Group | null {
  const { key, tokens, boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const cedarColor = resolveMaterialColor('cedar_rafters', overrides);
  const trimColor = resolveMaterialColor('cream_trim', overrides);
  const whiteColor = resolveMaterialColor('white_plaster', overrides);
  const waterColor = resolveMaterialColor('coastal_water', overrides);
  const sandColor = resolveMaterialColor('beach_sand', overrides);
  const potColor = resolveMaterialColor('terracotta_tile', overrides);
  const metalColor = resolveMaterialColor('brass', overrides);

  if (key.includes('boat') || tokens.has('bote')) {
    const hullH = Math.max(0.08, boxH * 0.34);
    const hullW = boxW * 0.86;
    const hullD = boxD * 0.54;
    const mastH = Math.max(0.24, boxH * 0.64);
    const parts: ColoredGeometryPart[] = [
      { geometry: makeBox(hullW * 0.66, hullH, hullD, cx, minY + hullH * 0.5, cz), color: cedarColor },
      {
        geometry: makeBox(hullW * 0.22, hullH * 0.88, hullD * 0.68, cx + hullW * 0.4, minY + hullH * 0.46, cz),
        color: cedarColor,
      },
      {
        geometry: makeBox(hullW * 0.2, hullH * 0.88, hullD * 0.72, cx - hullW * 0.39, minY + hullH * 0.46, cz),
        color: cedarColor,
      },
      { geometry: makeBox(hullW * 0.7, 0.035, hullD + 0.03, cx, minY + hullH, cz), color: trimColor },
      { geometry: makeBox(hullW * 0.16, 0.03, hullD * 0.82, cx, minY + hullH * 0.78, cz), color: trimColor },
      {
        geometry: makeCyl(0.018, 0.022, mastH, cx, minY + hullH + mastH * 0.5, cz, 8),
        color: metalColor,
      },
      // Stepped triangular sail with coastal_water accent stripe
      {
        geometry: makeBox(hullW * 0.42, mastH * 0.28, 0.025, cx + hullW * 0.06, minY + hullH + mastH * 0.28, cz),
        color: whiteColor,
      },
      {
        geometry: makeBox(hullW * 0.28, mastH * 0.22, 0.025, cx + hullW * 0.03, minY + hullH + mastH * 0.54, cz),
        color: waterColor,
      },
      {
        geometry: makeBox(hullW * 0.14, mastH * 0.24, 0.025, cx + hullW * 0.01, minY + hullH + mastH * 0.78, cz),
        color: whiteColor,
      },
    ];
    return finalizeMergedParts(group, parts, registry, 0.68, 0.04);
  }

  if (key.includes('wave') || tokens.has('ola')) {
    return finalizeMergedParts(
      group,
      [
        {
          geometry: makeBox(boxW * 0.95, boxH * 0.28, boxD * 0.85, cx, minY + boxH * 0.14, cz + boxD * 0.05),
          color: waterColor,
        },
        {
          geometry: makeBox(boxW * 0.86, boxH * 0.36, boxD * 0.52, cx, minY + boxH * 0.4, cz - boxD * 0.04),
          color: waterColor,
        },
        {
          geometry: makeBox(boxW * 0.78, boxH * 0.26, boxD * 0.36, cx, minY + boxH * 0.68, cz + boxD * 0.06),
          color: waterColor,
        },
        {
          geometry: makeBox(
            boxW * 0.8,
            Math.max(0.04, boxH * 0.14),
            boxD * 0.24,
            cx,
            minY + boxH * 0.86,
            cz + boxD * 0.16,
          ),
          color: whiteColor,
        },
        {
          geometry: makeBox(
            boxW * 0.68,
            Math.max(0.03, boxH * 0.08),
            boxD * 0.16,
            cx,
            minY + boxH * 0.26,
            cz + boxD * 0.34,
          ),
          color: whiteColor,
        },
      ],
      registry,
      0.45,
      0.05,
    );
  }

  if (tokens.has('sea') || tokens.has('mar') || key.includes('seaside')) {
    const shoreH = Math.min(0.05, boxH * 0.22);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, shoreH, boxD * 0.28, cx, minY + shoreH * 0.5, cz + boxD * 0.36), color: sandColor },
        {
          geometry: makeBox(boxW, boxH * 0.32, boxD * 0.72, cx, minY + boxH * 0.16, cz - boxD * 0.1),
          color: waterColor,
        },
        {
          geometry: makeBox(boxW * 0.94, boxH * 0.28, boxD * 0.44, cx, minY + boxH * 0.42, cz - boxD * 0.22),
          color: waterColor,
        },
        { geometry: makeBox(boxW * 0.72, 0.03, 0.06, cx, minY + boxH * 0.34, cz + boxD * 0.05), color: whiteColor },
        { geometry: makeBox(boxW * 0.56, 0.03, 0.06, cx, minY + boxH * 0.57, cz - boxD * 0.22), color: whiteColor },
      ],
      registry,
      0.42,
      0.05,
    );
  }

  if (tokens.has('sand') || tokens.has('arena')) {
    const pailR = Math.min(boxW, boxD) * 0.18;
    const pailH = Math.max(0.08, boxH * 0.34);
    const shellR = Math.min(boxW, boxD) * 0.1;
    return finalizeMergedParts(
      group,
      [
        {
          geometry: makeBox(boxW * 0.92, boxH * 0.26, boxD * 0.92, cx, minY + boxH * 0.13, cz),
          color: sandColor,
        },
        {
          geometry: makeBox(
            boxW * 0.62,
            boxH * 0.22,
            boxD * 0.62,
            cx - boxW * 0.08,
            minY + boxH * 0.32,
            cz - boxD * 0.06,
          ),
          color: sandColor,
        },
        {
          geometry: makeCyl(
            pailR,
            pailR * 0.78,
            pailH,
            cx + boxW * 0.18,
            minY + boxH * 0.26 + pailH * 0.5,
            cz + boxD * 0.12,
            10,
          ),
          color: potColor,
        },
        {
          geometry: makeIco(shellR, cx - boxW * 0.16, minY + boxH * 0.44, cz + boxD * 0.15, 0),
          color: trimColor,
        },
      ],
      registry,
      0.88,
      0.02,
    );
  }

  if (key.includes('beach') || tokens.has('playa')) {
    const sandH = Math.min(0.08, boxH * 0.18);
    const waterH = Math.min(0.06, boxH * 0.14);
    const poleH = Math.max(0.28, boxH * 0.74);
    const canopyR = Math.min(boxW, boxD) * 0.38;
    const canopyH = Math.max(0.08, boxH * 0.22);
    const umbX = cx;
    const umbZ = cz + boxD * 0.1;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.96, sandH, boxD * 0.65, cx, minY + sandH * 0.5, cz + boxD * 0.15), color: sandColor },
        {
          geometry: makeBox(boxW * 0.96, waterH, boxD * 0.35, cx, minY + waterH * 0.5, cz - boxD * 0.3),
          color: waterColor,
        },
        { geometry: makeCyl(0.016, 0.016, poleH, umbX, minY + sandH * 0.8 + poleH * 0.5, umbZ, 8), color: metalColor },
        {
          geometry: makeCone(canopyR, canopyH, umbX, minY + sandH * 0.8 + poleH - canopyH * 0.2, umbZ, 10),
          color: potColor,
        },
        {
          geometry: makeCone(
            canopyR * 0.55,
            canopyH * 0.55,
            umbX,
            minY + sandH * 0.8 + poleH + canopyH * 0.06,
            umbZ,
            10,
          ),
          color: trimColor,
        },
      ],
      registry,
      0.75,
      0.04,
    );
  }

  return null;
}

function buildNamedDetailSculpt(ctx: PropSculptContext): THREE.Group | null {
  const { spec, key, tokens, boxW, boxH, boxD, cx, minY, cz, group, registry, overrides } = ctx;
  const cedarColor = resolveMaterialColor('cedar_rafters', overrides);
  const trimColor = resolveMaterialColor('cream_trim', overrides);
  const whiteColor = resolveMaterialColor('white_plaster', overrides);
  const stoneColor = resolveMaterialColor('quartz_counter', overrides);
  const plinthColor = resolveMaterialColor('plinth_stone', overrides);
  const ironColor = resolveMaterialColor('wrought_iron', overrides);
  const metalColor = resolveMaterialColor('brass', overrides);
  const waterColor = resolveMaterialColor('coastal_water', overrides);
  const potColor = resolveMaterialColor('terracotta_tile', overrides);
  const glowColor = resolveMaterialColor('window_glow', overrides);
  const ochreColor = resolveMaterialColor('ochre_stucco', overrides);
  const blockColor = resolveMaterialColor('butcher_block', overrides);
  const grassColor = resolveMaterialColor('park_meadow_grass', overrides);

  // Sink
  if (key.includes('sink')) {
    const bodyH = boxH * 0.72;
    const neckH = Math.max(0.08, boxH * 0.24);
    const spoutD = Math.min(0.14, boxD * 0.28);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, bodyH, boxD, cx, minY + bodyH * 0.5, cz), color: stoneColor },
        {
          geometry: makeBox(
            boxW * 0.64,
            Math.min(0.06, boxH * 0.16),
            boxD * 0.58,
            cx,
            minY + bodyH + 0.02,
            cz + boxD * 0.05,
          ),
          color: plinthColor,
        },
        {
          geometry: makeBox(boxW * 0.44, 0.02, boxD * 0.4, cx, minY + bodyH + 0.045, cz + boxD * 0.05),
          color: ironColor,
        },
        { geometry: makeBox(0.035, neckH, 0.035, cx, minY + bodyH + neckH * 0.5, cz - boxD * 0.3), color: metalColor },
        {
          geometry: makeBox(0.03, 0.03, spoutD, cx, minY + bodyH + neckH - 0.015, cz - boxD * 0.3 + spoutD * 0.5),
          color: metalColor,
        },
      ],
      registry,
      0.45,
      0.18,
    );
  }

  // Drawer
  if (key.includes('drawer')) {
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.94, boxH * 0.88, boxD * 0.92, cx, minY + boxH * 0.44, cz), color: cedarColor },
        {
          geometry: makeBox(boxW, boxH * 0.94, Math.min(0.06, boxD * 0.2), cx, minY + boxH * 0.47, cz + boxD * 0.42),
          color: trimColor,
        },
        { geometry: makeBox(boxW * 0.84, boxH * 0.72, 0.04, cx, minY + boxH * 0.47, cz + boxD * 0.45), color: blockColor },
        { geometry: makeBox(boxW * 0.38, 0.028, 0.035, cx, minY + boxH * 0.5, cz + boxD * 0.48), color: metalColor },
      ],
      registry,
      0.58,
      0.08,
    );
  }

  // Television
  if (key.includes('television') || key.includes('_tv') || tokens.has('tv')) {
    const bezelD = Math.min(0.08, boxD * 0.45);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, boxH * 0.78, bezelD, cx, minY + boxH * 0.56, cz), color: ironColor },
        { geometry: makeBox(boxW * 0.42, boxH * 0.08, Math.min(0.22, boxD * 0.75), cx, minY + boxH * 0.04, cz), color: ironColor },
        { geometry: makeBox(0.08, boxH * 0.16, 0.06, cx, minY + boxH * 0.14, cz), color: ironColor },
        {
          geometry: makeBox(
            Math.max(0.1, boxW - 0.08),
            Math.max(0.08, boxH * 0.68),
            bezelD + 0.012,
            cx,
            minY + boxH * 0.56,
            cz + 0.006,
          ),
          color: waterColor,
        },
      ],
      registry,
      0.35,
      0.22,
    );
  }

  // Sun medallion / wall niche
  if (key.includes('niche_sun') || key.includes('item_sun') || tokens.has('sun')) {
    const sunR = Math.min(boxW, boxH) * 0.34;
    const disc = makeCyl(sunR, sunR, Math.min(0.1, boxD + 0.02), 0, 0, 0, 14);
    disc.rotateX(Math.PI * 0.5);
    disc.translate(cx, minY + boxH * 0.5, cz + 0.01);
    const core = makeCyl(sunR * 0.56, sunR * 0.56, Math.min(0.12, boxD + 0.03), 0, 0, 0, 12);
    core.rotateX(Math.PI * 0.5);
    core.translate(cx, minY + boxH * 0.5, cz + 0.018);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, boxH, Math.min(0.09, boxD), cx, minY + boxH * 0.5, cz), color: potColor },
        { geometry: disc, color: glowColor },
        { geometry: core, color: metalColor },
      ],
      registry,
      0.45,
      0.2,
    );
  }

  // Floor room-space pads
  if (
    ctx.idKey.includes('room_space') ||
    key.includes('room_space') ||
    (boxH <= 0.16 && (key.includes('bedroom') || key.includes('bathroom')))
  ) {
    const h = Math.min(0.035, Math.max(0.015, boxH));
    const padColor = resolveMaterialColor('bedroom_rug', overrides);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, h, boxD, cx, minY + h * 0.5, cz), color: trimColor },
        { geometry: makeBox(boxW * 0.8, h + 0.004, boxD * 0.8, cx, minY + h * 0.5, cz), color: padColor },
      ],
      registry,
      0.95,
      0,
    );
  }

  // A tapered open tumbler. Draw the liquid first, then the thin glass
  // and the bright lip. Transparent layers must not occlude each other.
  if (key.includes('drinking_glass') || ctx.idKey.includes('drinking_glass') ||
      ((tokens.has('glass') || tokens.has('vaso')) && boxH < 0.6 &&
        !/shower|partition|screen|door/.test(key)) ||
      spec.id === 'front_water' || spec.id === 'front_juice') {
    const r = Math.min(boxW, boxD) * 0.43;
    const ring = (radius: number, height: number, thickness: number) =>
      new THREE.TorusGeometry(radius, thickness, 6, 24).rotateX(Math.PI / 2).translate(cx, minY + height, cz);
    function layer(name: string, geo: THREE.BufferGeometry, color: THREE.Color, opacity: number): void {
      const mat = registry.trackMaterial(new THREE.MeshStandardMaterial({
        color, transparent: true, opacity, roughness: 0.12, depthWrite: false,
        side: THREE.DoubleSide, forceSinglePass: true,
      }));
      const mesh = new THREE.Mesh(registry.trackGeometry(geo), mat);
      mesh.name = name;
      mesh.renderOrder = group.children.length + 1;
      group.add(mesh);
    }
    if (spec.id === 'front_water' || spec.id === 'front_juice' || ctx.idKey.endsWith('front_drinking_glass')) {
      const juice = spec.id === 'front_juice';
      layer('liquid', makeCyl(r * 0.88, r * 0.74, boxH * 0.6, cx, minY + boxH * 0.39, cz, 24),
        juice ? srgbTone(255, 129, 38) : srgbTone(89, 201, 247), juice ? 0.92 : 0.52);
      layer('meniscus', ring(r * 0.86, boxH * 0.69, 0.004), juice ? srgbTone(255, 206, 112) : srgbTone(202, 255, 255), 0.9);
    }
    layer('tumbler', new THREE.CylinderGeometry(r, r * 0.8, boxH, 24, 1, true)
      .translate(cx, minY + boxH / 2, cz), srgbTone(178, 231, 255), 0.26);
    layer('glass-rim', mergeUniformParts([
      ring(r, boxH, 0.006), ring(r * 0.8, 0.009, 0.008),
      new THREE.CylinderGeometry(0.003, 0.005, boxH * 0.62, 6)
        .rotateZ(0.05).translate(cx - r * 0.68, minY + boxH * 0.6, cz + r * 0.63),
    ]), srgbTone(239, 255, 255), 0.87);
    return group;
  }

  // Umbrella / parasol
  if (
    tokens.has('umbrella') ||
    key.includes('umbrella') ||
    tokens.has('sombrilla') ||
    tokens.has('paraguas')
  ) {
    const shaftR = Math.max(0.015, Math.min(boxW, boxD) * 0.08);
    const canopyR = Math.max(0.14, Math.min(boxW, boxD) * 0.46);
    const canopyH = Math.max(0.12, boxH * 0.34);
    const canopyMatColor = resolveMaterialColor('terracotta_tile', overrides);
    const tipColor = resolveMaterialColor('brass', overrides);
    const shaftColor = resolveMaterialColor('mahogany', overrides);
    return finalizeMergedParts(
      group,
      [
        {
          geometry: makeCyl(shaftR, shaftR * 1.1, boxH * 0.94, cx, minY + boxH * 0.47, cz, 8),
          color: shaftColor,
        },
        {
          geometry: makeCyl(shaftR * 0.5, canopyR, canopyH, cx, minY + boxH * 0.72, cz, 8),
          color: canopyMatColor,
        },
        {
          geometry: makeCyl(shaftR * 0.7, shaftR * 0.9, 0.06, cx, minY + boxH * 0.93, cz, 8),
          color: tipColor,
        },
      ],
      registry,
      0.62,
      0.08,
    );
  }

  // Plate
  if (tokens.has('plate') || key.includes('_plate') || ctx.idTokens.has('plate')) {
    const r = Math.min(boxW, boxD) * 0.46;
    const h = Math.min(0.04, Math.max(0.018, boxH));
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(r, r * 0.72, h, cx, minY + h * 0.5, cz, 14), color: whiteColor },
        { geometry: makeCyl(r * 0.68, r * 0.68, h + 0.004, cx, minY + h * 0.52, cz, 12), color: trimColor },
      ],
      registry,
      0.35,
      0.05,
    );
  }

  // Salt / sugar
  if (tokens.has('salt') || tokens.has('sugar') || key.includes('_salt') || key.includes('_sugar')) {
    const r = Math.min(boxW, boxD) * 0.34;
    const bodyH = boxH * 0.76;
    const capH = boxH * 0.22;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(r * 0.76, r * 0.82, bodyH, cx, minY + bodyH * 0.5, cz, 10), color: whiteColor },
        { geometry: makeCyl(r * 0.78, r * 0.78, capH, cx, minY + bodyH + capH * 0.5, cz, 10), color: metalColor },
      ],
      registry,
      0.42,
      0.15,
    );
  }

  // Beans / chicken
  if (key.includes('beans') || key.includes('chicken')) {
    const r = Math.min(boxW, boxD) * 0.42;
    const bowlH = boxH * 0.55;
    const foodColor = key.includes('beans') ? cedarColor : ochreColor;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(r, r * 0.65, bowlH, cx, minY + bowlH * 0.5, cz, 12), color: potColor },
        { geometry: makeIco(r * 0.7, cx, minY + bowlH + r * 0.22, cz, 1), color: foodColor },
      ],
      registry,
      0.72,
      0.02,
    );
  }

  // Comb
  if (tokens.has('comb') || key.includes('_comb')) {
    const barH = Math.min(0.04, boxH * 0.45);
    const parts: ColoredGeometryPart[] = [
      { geometry: makeBox(boxW, barH, boxD * 0.34, cx, minY + boxH - barH * 0.5, cz), color: trimColor },
    ];
    for (let i = 0; i < 5; i += 1) {
      const tx = cx - boxW * 0.38 + (i / 4) * boxW * 0.76;
      parts.push({ geometry: makeBox(boxW * 0.08, boxH * 0.55, boxD * 0.28, tx, minY + boxH * 0.275, cz), color: cedarColor });
    }
    return finalizeMergedParts(group, parts, registry, 0.55, 0.04);
  }

  // Guitar
  if (key.includes('guitar')) {
    const bodyR = Math.min(boxW, boxD) * 0.4;
    const bodyH = boxH * 0.46;
    const neckH = boxH * 0.52;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(bodyR * 0.86, bodyR, bodyH, cx, minY + bodyH * 0.5, cz, 12), color: cedarColor },
        { geometry: makeBox(boxW * 0.2, neckH, boxD * 0.28, cx, minY + bodyH + neckH * 0.5, cz), color: cedarColor },
        { geometry: makeBox(bodyR * 0.5, bodyH * 0.22, boxD * 0.25, cx, minY + bodyH * 0.55, cz + bodyR * 0.45), color: ironColor },
        { geometry: makeBox(boxW * 0.24, boxH * 0.08, boxD * 0.3, cx, minY + boxH - boxH * 0.04, cz), color: metalColor },
      ],
      registry,
      0.52,
      0.08,
    );
  }

  // Calendar / week
  if (key.includes('calendar') || tokens.has('week') || key.includes('_week')) {
    const thick = Math.min(0.06, boxD);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, boxH, thick, cx, minY + boxH * 0.5, cz), color: cedarColor },
        {
          geometry: makeBox(boxW * 0.84, boxH * 0.2, thick + 0.014, cx, minY + boxH * 0.78, cz),
          color: potColor,
        },
        {
          geometry: makeBox(boxW * 0.84, boxH * 0.58, thick + 0.014, cx, minY + boxH * 0.38, cz),
          color: trimColor,
        },
      ],
      registry,
      0.65,
      0.02,
    );
  }

  // Ice cream
  if (key.includes('ice_cream')) {
    const r = Math.min(boxW, boxD) * 0.38;
    const coneH = boxH * 0.58;
    const cone = makeCone(r * 0.65, coneH, 0, 0, 0, 10);
    cone.rotateX(Math.PI);
    cone.translate(cx, minY + coneH * 0.5, cz);
    const scoopColor = resolveMaterialColor('pastel_mint_wall', overrides);
    return finalizeMergedParts(
      group,
      [
        { geometry: cone, color: ochreColor },
        { geometry: makeIco(r * 0.7, cx, minY + coneH + r * 0.3, cz, 1), color: scoopColor },
      ],
      registry,
      0.65,
      0.02,
    );
  }

  // Cloud
  if (key.includes('cloud')) {
    const puffR = Math.min(boxW, boxH, boxD) * 0.32;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeIco(puffR * 1.15, cx, minY + boxH * 0.55, cz, 1), color: whiteColor },
        { geometry: makeIco(puffR * 0.88, cx - boxW * 0.24, minY + boxH * 0.45, cz, 1), color: whiteColor },
        { geometry: makeIco(puffR * 0.88, cx + boxW * 0.24, minY + boxH * 0.45, cz, 1), color: whiteColor },
      ],
      registry,
      0.9,
      0,
    );
  }

  // Wind
  if (tokens.has('wind') || key.includes('_wind')) {
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.88, boxH * 0.14, boxD * 0.24, cx, minY + boxH * 0.72, cz), color: waterColor },
        {
          geometry: makeBox(boxW * 0.74, boxH * 0.14, boxD * 0.22, cx + boxW * 0.08, minY + boxH * 0.48, cz + boxD * 0.1),
          color: whiteColor,
        },
        {
          geometry: makeBox(boxW * 0.64, boxH * 0.14, boxD * 0.2, cx - boxW * 0.08, minY + boxH * 0.24, cz - boxD * 0.08),
          color: waterColor,
        },
      ],
      registry,
      0.5,
      0.05,
    );
  }

  // Fish
  if (tokens.has('fish') || key.includes('_fish')) {
    const body = makeIco(Math.min(boxH, boxD) * 0.4, 0, 0, 0, 1);
    body.scale(1.4, 0.9, 0.75);
    body.translate(cx - boxW * 0.06, minY + boxH * 0.5, cz);
    const tail = makeCone(Math.min(boxH, boxD) * 0.34, boxW * 0.3, 0, 0, 0, 4);
    tail.rotateZ(Math.PI * 0.5);
    tail.translate(cx + boxW * 0.26, minY + boxH * 0.5, cz);
    return finalizeMergedParts(
      group,
      [
        { geometry: body, color: potColor },
        { geometry: tail, color: metalColor },
        { geometry: makeBox(boxW * 0.2, boxH * 0.2, boxD * 0.14, cx - boxW * 0.05, minY + boxH * 0.78, cz), color: metalColor },
      ],
      registry,
      0.42,
      0.16,
    );
  }

  // Water
  if (tokens.has('water') || key.includes('_water')) {
    const r = Math.min(boxW, boxD) * 0.44;
    const discH = Math.min(0.05, boxH * 0.35);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(r, r, discH, cx, minY + discH * 0.5, cz, 14), color: waterColor },
        { geometry: makeCyl(r * 0.55, r * 0.65, boxH * 0.45, cx, minY + boxH * 0.3, cz, 10), color: whiteColor },
      ],
      registry,
      0.32,
      0.06,
    );
  }

  // Park signpost
  if (key.includes('item_park')) {
    const postH = Math.max(0.25, boxH * 0.85);
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.55, 0.04, boxD * 0.55, cx, minY + 0.02, cz), color: grassColor },
        { geometry: makeCyl(0.04, 0.05, postH, cx, minY + postH * 0.5, cz, 8), color: cedarColor },
        { geometry: makeBox(boxW * 0.82, boxH * 0.32, Math.min(0.08, boxD * 0.5), cx, minY + postH * 0.78, cz), color: trimColor },
      ],
      registry,
      0.78,
      0.02,
    );
  }

  // Figurines (man / woman / sir_gentleman / madam_lady)
  if (
    key.includes('item_man') ||
    key.includes('item_woman') ||
    key.includes('item_sir_gentleman') ||
    key.includes('item_madam_lady')
  ) {
    const baseH = Math.min(0.08, boxH * 0.14);
    const bodyH = boxH * 0.56;
    const headR = Math.min(boxW, boxD, boxH * 0.24) * 0.34;
    const tunicColor = key.includes('woman') || key.includes('madam') ? ochreColor : waterColor;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.62, baseH, boxD * 0.62, cx, minY + baseH * 0.5, cz), color: plinthColor },
        {
          geometry: makeCyl(boxW * 0.22, boxW * 0.3, bodyH, cx, minY + baseH + bodyH * 0.5, cz, 10),
          color: tunicColor,
        },
        { geometry: makeIco(headR, cx, minY + baseH + bodyH + headR * 0.9, cz, 1), color: blockColor },
      ],
      registry,
      0.74,
      0.02,
    );
  }

  return null;
}

export function buildProceduralPropVisual(
  spec: StageScenePropPlacement,
  isOccludable: boolean,
  registry: DisposableRegistry,
  overrides?: ThreeTownStagePaletteOverrides,
  shell?: StageSceneShell,
): THREE.Group {
  const trimmedItemId = spec.itemId?.trim() ?? '';
  const semanticKey = (trimmedItemId.length > 0 ? trimmedItemId : spec.id).toLowerCase();
  const idKey = spec.id.toLowerCase();
  const key = trimmedItemId.length > 0
    ? semanticKey
    : `${spec.id} ${spec.touchAreaId ?? ''}`.toLowerCase();
  const tokens = new Set(key.split(/[^a-z0-9]+/).filter(Boolean));
  const idTokens = new Set(idKey.split(/[^a-z0-9]+/).filter(Boolean));
  const boxW = Math.max(0.16, spec.bounds3d.maxX - spec.bounds3d.minX);
  const boxH = Math.max(0.03, spec.bounds3d.maxY - spec.bounds3d.minY);
  const boxD = Math.max(0.16, spec.bounds3d.maxZ - spec.bounds3d.minZ);
  const cx = (spec.bounds3d.minX + spec.bounds3d.maxX) * 0.5;
  const minY = spec.bounds3d.minY;
  const cz = (spec.bounds3d.minZ + spec.bounds3d.maxZ) * 0.5;

  if (key.includes('ball') || key.includes('bola')) {
    return buildBallSculpt(boxW, boxH, boxD, cx, minY, cz, isOccludable, registry, overrides);
  }

  const group = new THREE.Group();
  const ctx: PropSculptContext = {
    spec,
    key,
    idKey,
    tokens,
    idTokens,
    boxW,
    boxH,
    boxD,
    cx,
    minY,
    cz,
    group,
    registry,
    overrides,
    shell,
  };

  // 1. Old San Juan warm ochre porch / house facade
  if (
    idKey.includes('facade') ||
    key.includes('facade') ||
    (spec.displayKind === 'architecture' && key.includes('house') && boxW >= 2.0 && boxH >= 1.8)
  ) {
    return buildFacadeSculpt(ctx);
  }

  // 2. home_doorstep architectural targets (balcony, carport, stairs)
  if (key.includes('balcony')) return buildBalconySculpt(ctx);
  if (key.includes('carport')) return buildCarportSculpt(ctx);
  if (key.includes('stairs') || key.includes('steps')) return buildStairsSculpt(ctx);

  // 3. Shoreline / coastal targets (must precede easel branch)
  const shoreline = buildShorelineSculpt(ctx);
  if (shoreline) return shoreline;

  // 4. Other named architectural / custom sculpt targets
  const detail = buildNamedDetailSculpt(ctx);
  if (detail) return detail;

  const cedarColor = resolveMaterialColor('cedar_rafters', overrides);
  const trimColor = resolveMaterialColor('cream_trim', overrides);
  const stoneColor = resolveMaterialColor('quartz_counter', overrides);
  const metalColor = resolveMaterialColor('brass', overrides);
  const foliageColor = resolveMaterialColor('park_meadow_grass', overrides);
  const potColor = resolveMaterialColor('terracotta_tile', overrides);
  const glowColor = resolveMaterialColor('window_glow', overrides);
  const rugColor = resolveMaterialColor('caribbean_rug', overrides);

  // Rugs & mats
  if (key.includes('rug') || tokens.has('mat') || key.includes('alfombra')) {
    const h = Math.min(0.035, Math.max(0.015, boxH));
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW, h, boxD, cx, minY + h * 0.5, cz), color: trimColor },
        { geometry: makeBox(boxW * 0.78, h + 0.004, boxD * 0.78, cx, minY + h * 0.5, cz), color: rugColor },
      ],
      registry,
      0.95,
      0,
    );
  }

  // Shower / glass partitions (orientation-aware along X or Z)
  if (
    key.includes('shower') ||
    key.includes('ducha') ||
    (key.includes('glass') &&
      (key.includes('partition') ||
        key.includes('door') ||
        key.includes('screen') ||
        boxH >= 1.0))
  ) {
    const alongZ = boxD > boxW + 0.05 || (Math.abs(Math.sin(spec.rotationY)) > 0.5 && Math.abs(boxW - boxD) <= 0.15);
    const span = alongZ ? boxD : boxW;
    const postW = 0.05;
    const frameParts: ColoredGeometryPart[] = alongZ
      ? [
          { geometry: makeBox(postW, boxH, postW, cx, minY + boxH * 0.5, cz - span * 0.5 + postW * 0.5), color: metalColor },
          { geometry: makeBox(postW, boxH, postW, cx, minY + boxH * 0.5, cz + span * 0.5 - postW * 0.5), color: metalColor },
          { geometry: makeBox(0.05, 0.05, span, cx, minY + boxH - 0.025, cz), color: metalColor },
        ]
      : [
          { geometry: makeBox(postW, boxH, postW, cx - span * 0.5 + postW * 0.5, minY + boxH * 0.5, cz), color: metalColor },
          { geometry: makeBox(postW, boxH, postW, cx + span * 0.5 - postW * 0.5, minY + boxH * 0.5, cz), color: metalColor },
          { geometry: makeBox(span, 0.05, 0.05, cx, minY + boxH - 0.025, cz), color: metalColor },
        ];
    finalizeMergedParts(
      group,
      frameParts,
      registry,
      0.35,
      0.7,
    );

    const glassGeo = registry.trackGeometry(
      alongZ
        ? new THREE.BoxGeometry(0.03, boxH - 0.06, Math.max(0.1, span - 0.08))
        : new THREE.BoxGeometry(Math.max(0.1, span - 0.08), boxH - 0.06, 0.03),
    );
    const glassMat = registry.trackMaterial(
      new THREE.MeshStandardMaterial({
        color: resolveMaterialColor('shower_glass', overrides),
        transparent: true,
        opacity: 0.42,
        roughness: 0.14,
        metalness: 0.08,
      }),
    );
    const glassMesh = new THREE.Mesh(glassGeo, glassMat);
    glassMesh.position.set(cx, minY + boxH * 0.5, cz);
    group.add(glassMesh);
    return group;
  }

  // Planters / plants / flowers / potted macetas / trees / bushes
  const isCookingPot = key.includes('cook') || key.includes('kitchen') || idKey === 'item_pot';
  const isFlowerOrPlant =
    key.includes('flower') ||
    tokens.has('flor') ||
    (!isCookingPot && (tokens.has('pot') || tokens.has('maceta')));
  if (
    key.includes('planter') ||
    key.includes('plant') ||
    isFlowerOrPlant ||
    tokens.has('mata') ||
    key.includes('bush') ||
    key.includes('tree')
  ) {
    const potH = Math.min(boxH * 0.44, 0.42);
    const potR = Math.min(boxW, boxD) * 0.34;
    const crownR = Math.min(boxW, boxD) * 0.44;
    const soilColor = cedarColor.clone().multiplyScalar(0.45);
    const parts: ColoredGeometryPart[] = [
      { geometry: makeCyl(potR, potR * 0.76, potH, cx, minY + potH * 0.5, cz, 10), color: potColor },
      { geometry: makeCyl(potR * 1.06, potR * 1.02, Math.max(0.03, potH * 0.18), cx, minY + potH * 0.94, cz, 10), color: potColor },
      { geometry: makeCyl(potR * 0.9, potR * 0.9, 0.025, cx, minY + potH * 0.98, cz, 10), color: soilColor },
    ];
    const crown = new THREE.IcosahedronGeometry(crownR, 1);
    crown.scale(1, Math.max(0.7, (boxH - potH * 0.6) / Math.max(0.2, crownR * 2)), 1);
    crown.translate(cx, minY + potH + (boxH - potH) * 0.45, cz);
    parts.push({ geometry: crown, color: foliageColor });
    if (isFlowerOrPlant) {
      const bloomR = Math.max(0.035, crownR * 0.24);
      const bloomColor = resolveMaterialColor('ochre_stucco', overrides);
      for (const [bx, by, bz] of [
        [cx - crownR * 0.42, minY + potH + (boxH - potH) * 0.62, cz + crownR * 0.28],
        [cx + crownR * 0.38, minY + potH + (boxH - potH) * 0.68, cz - crownR * 0.22],
        [cx + 0.04, minY + boxH - bloomR, cz + crownR * 0.32],
      ] as const) {
        const bloom = new THREE.IcosahedronGeometry(bloomR, 0);
        bloom.translate(bx, by, bz);
        parts.push({ geometry: bloom, color: bloomColor });
      }
    }
    return finalizeMergedParts(group, parts, registry, 0.84, 0.02);
  }

  // Lamps / lights
  if (key.includes('lamp') || key.includes('light')) {
    const baseH = boxH * 0.55;
    const baseR = Math.min(boxW, boxD) * 0.22;
    const shadeH = boxH * 0.45;
    const shadeR = Math.min(boxW, boxD) * 0.46;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeCyl(baseR * 0.5, baseR, baseH, cx, minY + baseH * 0.5, cz, 10), color: metalColor },
        { geometry: makeCone(shadeR, shadeH, cx, minY + baseH + shadeH * 0.45, cz, 12), color: glowColor },
      ],
      registry,
      0.42,
      0.2,
    );
  }

  // 5. Readable easels / mirrors / frames / paintings / portraits / markers
  if (
    spec.displayKind === 'easel' ||
    key.includes('easel') ||
    key.includes('mirror') ||
    idTokens.has('mirror') ||
    key.includes('frame') ||
    key.includes('painting') ||
    idTokens.has('painting') ||
    key.includes('picture') ||
    idTokens.has('picture') ||
    key.includes('portrait') ||
    idTokens.has('portrait') ||
    key.includes('marker') ||
    idTokens.has('marker')
  ) {
    const alongZ = boxD > boxW + 0.05 || (Math.abs(Math.sin(spec.rotationY)) > 0.5 && Math.abs(boxW - boxD) <= 0.15);
    const frameW = alongZ ? boxD : boxW;
    const frameThick = Math.min(0.08, alongZ ? boxW : boxD);
    const makeOrientedPanel = (w: number, h: number, t: number, y: number): THREE.BoxGeometry =>
      alongZ ? makeBox(t, h, w, cx, y, cz) : makeBox(w, h, t, cx, y, cz);

    if (key.includes('mirror') || idTokens.has('mirror')) {
      const panelColor = resolveMaterialColor('shower_glass', overrides);
      return finalizeMergedParts(
        group,
        [
          { geometry: makeOrientedPanel(frameW, boxH, frameThick, minY + boxH * 0.5), color: cedarColor },
          {
            geometry: makeOrientedPanel(
              Math.max(0.1, frameW - 0.12),
              Math.max(0.1, boxH - 0.12),
              frameThick + 0.015,
              minY + boxH * 0.5,
            ),
            color: panelColor,
          },
        ],
        registry,
        0.38,
        0.18,
      );
    }

    const panelW = Math.max(0.1, frameW - 0.12);
    const panelH = Math.max(0.1, boxH - 0.12);
    const skyColor = resolveMaterialColor('coastal_water', overrides);
    const groundColor = resolveMaterialColor('ochre_stucco', overrides);
    const parts: ColoredGeometryPart[] = [
      { geometry: makeOrientedPanel(frameW, boxH, frameThick, minY + boxH * 0.5), color: cedarColor },
      {
        geometry: makeOrientedPanel(
          panelW,
          panelH * 0.56,
          frameThick + 0.014,
          minY + boxH * 0.5 + panelH * 0.22,
        ),
        color: skyColor,
      },
      {
        geometry: makeOrientedPanel(
          panelW,
          panelH * 0.44,
          frameThick + 0.014,
          minY + boxH * 0.5 - panelH * 0.28,
        ),
        color: groundColor,
      },
      {
        geometry: makeOrientedPanel(
          panelW * 0.34,
          panelH * 0.28,
          frameThick + 0.024,
          minY + boxH * 0.54,
        ),
        color: glowColor,
      },
    ];
    if (spec.displayKind === 'easel' || key.includes('easel')) {
      const legH = Math.max(0.08, boxH * 0.52);
      parts.push(
        { geometry: makeBox(0.04, legH, 0.04, cx - boxW * 0.28, minY + legH * 0.5, cz), color: cedarColor },
        { geometry: makeBox(0.04, legH, 0.04, cx + boxW * 0.28, minY + legH * 0.5, cz), color: cedarColor },
        { geometry: makeBox(0.04, legH * 0.9, 0.04, cx, minY + legH * 0.45, cz - boxD * 0.22), color: cedarColor },
      );
    }
    return finalizeMergedParts(group, parts, registry, 0.52, 0.06);
  }

  // 6a. Counters / vanities / tables / cabinets / shelves / desks / islands (warm cedar_rafters)
  if (
    key.includes('counter') ||
    key.includes('vanity') ||
    key.includes('table') ||
    key.includes('cabinet') ||
    key.includes('shelf') ||
    key.includes('desk') ||
    key.includes('island')
  ) {
    const topH = Math.min(0.08, boxH * 0.22);
    const bodyH = Math.max(0.1, boxH - topH);
    const topColor = key.includes('counter') || key.includes('vanity') ? stoneColor : trimColor;
    return finalizeMergedParts(
      group,
      [
        { geometry: makeBox(boxW * 0.94, bodyH, boxD * 0.94, cx, minY + bodyH * 0.5, cz), color: cedarColor },
        { geometry: makeBox(boxW, topH, boxD, cx, minY + bodyH + topH * 0.5, cz), color: topColor },
      ],
      registry,
      0.58,
      0.04,
    );
  }

  // 6a-2. Readable GLB-less category fallbacks (seating/beds, appliances, food/drinks, animals)
  const fallbackCategory = buildFallbackCategorySculpt(ctx);
  if (fallbackCategory) return fallbackCategory;

  // 6b. Default warm interior_plaster architectural silhouette (NEVER dark mahogany)
  const plasterColor = resolveMaterialColor('interior_plaster', overrides);
  const plinthH = Math.min(0.08, boxH * 0.18);
  const capH = Math.min(0.06, boxH * 0.14);
  const bodyH = Math.max(0.06, boxH - plinthH - capH);
  return finalizeMergedParts(
    group,
    [
      { geometry: makeBox(boxW, plinthH, boxD, cx, minY + plinthH * 0.5, cz), color: trimColor },
      { geometry: makeBox(boxW * 0.94, bodyH, boxD * 0.94, cx, minY + plinthH + bodyH * 0.5, cz), color: plasterColor },
      { geometry: makeBox(boxW, capH, boxD, cx, minY + plinthH + bodyH + capH * 0.5, cz), color: trimColor },
    ],
    registry,
    0.72,
    0.03,
  );
}
