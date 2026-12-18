import { fontStack, nocheType } from '@coqui/ui';
import * as THREE from 'three';
import type { DisposableRegistry } from '../materials.ts';
import { clampSafeHue } from '../palette.ts';
import { createSafeCanvas2d, mulberry32 } from '../procedural-textures.ts';

function srgbChannelToLinear(c255: number): number {
  const s = Math.max(0, Math.min(255, c255)) / 255;
  return s <= 0.04045 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
}

/**
 * Converts sRGB [0..255] channels into a linear Noche-safe THREE.Color
 * clamped away from red hues.
 */
export function srgbTone(r255: number, g255: number, b255: number): THREE.Color {
  const c = new THREE.Color();
  c.r = srgbChannelToLinear(r255);
  c.g = srgbChannelToLinear(g255);
  c.b = srgbChannelToLinear(b255);
  return clampSafeHue(c);
}

export function toCanvasTexture(
  reg: DisposableRegistry,
  canvas: HTMLCanvasElement,
  options: {
    readonly repeatX?: number;
    readonly repeatY?: number;
    readonly srgb?: boolean;
    readonly anisotropy?: number;
  } = {},
): THREE.CanvasTexture {
  const tex = new THREE.CanvasTexture(canvas);
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(options.repeatX ?? 1, options.repeatY ?? 1);
  tex.colorSpace = options.srgb !== false ? THREE.SRGBColorSpace : THREE.NoColorSpace;
  tex.anisotropy = Math.max(1, Math.min(4, options.anisotropy ?? 1));
  tex.needsUpdate = true;
  return reg.trackTexture(tex);
}

export function createFeatheredRadialCanvas(
  tone: THREE.Color,
  maxAlpha: number,
  size = 64,
): HTMLCanvasElement | null {
  if (typeof document === 'undefined') return null;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx || typeof ctx.createImageData !== 'function' || typeof ctx.putImageData !== 'function') {
    return null;
  }
  const img = ctx.createImageData(size, size);
  const r = Math.round(Math.min(1, tone.r) * 255);
  const g = Math.round(Math.min(1, tone.g) * 255);
  const b = Math.round(Math.min(1, tone.b) * 255);
  const half = (size - 1) * 0.5;
  for (let y = 0; y < size; y += 1) {
    for (let x = 0; x < size; x += 1) {
      const dx = (x - half) / half;
      const dy = (y - half) / half;
      const dist = Math.hypot(dx, dy);
      const alpha = dist < 1 ? Math.round(Math.pow(1 - dist, 2.2) * maxAlpha * 255) : 0;
      const idx = (y * size + x) * 4;
      img.data[idx] = r;
      img.data[idx + 1] = g;
      img.data[idx + 2] = b;
      img.data[idx + 3] = alpha;
    }
  }
  ctx.putImageData(img, 0, 0);
  return canvas;
}

function createVerticalMistCanvas(
  topTone: THREE.Color,
  midTone: THREE.Color,
  bottomTone: THREE.Color,
): HTMLCanvasElement | null {
  if (typeof document === 'undefined') return null;
  const h = 64;
  const canvas = document.createElement('canvas');
  canvas.width = 2;
  canvas.height = h;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx || typeof ctx.createImageData !== 'function' || typeof ctx.putImageData !== 'function') {
    return null;
  }
  const img = ctx.createImageData(2, h);
  const c = new THREE.Color();
  for (let row = 0; row < h; row += 1) {
    const t = row / (h - 1);
    const alpha = t < 0.45 ? (t / 0.45) * 0.66 : 0.66 + ((t - 0.45) / 0.55) * 0.24;
    if (t < 0.45) {
      c.copy(topTone).lerp(midTone, t / 0.45);
    } else {
      c.copy(midTone).lerp(bottomTone, (t - 0.45) / 0.55);
    }
    const r = Math.round(Math.min(1, c.r) * 255);
    const g = Math.round(Math.min(1, c.g) * 255);
    const b = Math.round(Math.min(1, c.b) * 255);
    const a = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
    for (let col = 0; col < 2; col += 1) {
      const idx = (row * 2 + col) * 4;
      img.data[idx] = r;
      img.data[idx + 1] = g;
      img.data[idx + 2] = b;
      img.data[idx + 3] = a;
    }
  }
  ctx.putImageData(img, 0, 0);
  return canvas;
}

export function createCaribbeanSkyDomeMaterial(
  reg: DisposableRegistry,
): THREE.MeshBasicMaterial {
  const safe = createSafeCanvas2d(512, 256);
  let tex: THREE.Texture;

  if (safe) {
    const { canvas, ctx } = safe;
    const rng = mulberry32(911);
    const skyGrad = ctx.createLinearGradient(0, 0, 0, 256);
    skyGrad.addColorStop(0, srgbTone(42, 102, 159).getStyle());
    skyGrad.addColorStop(0.36, srgbTone(72, 140, 192).getStyle());
    skyGrad.addColorStop(0.49, srgbTone(92, 155, 205).getStyle());
    skyGrad.addColorStop(0.56, srgbTone(143, 188, 217).getStyle());
    skyGrad.addColorStop(0.625, srgbTone(217, 214, 198).getStyle());
    skyGrad.addColorStop(0.69, srgbTone(236, 204, 159).getStyle());
    skyGrad.addColorStop(0.8, srgbTone(226, 189, 142).getStyle());
    skyGrad.addColorStop(1, srgbTone(196, 157, 114).getStyle());
    ctx.fillStyle = skyGrad;
    ctx.fillRect(0, 0, 512, 256);

    const sunStamp = createFeatheredRadialCanvas(srgbTone(255, 226, 164), 0.45, 64);
    const warmStamp = createFeatheredRadialCanvas(srgbTone(238, 186, 140), 0.42, 64);
    const crownStamp = createFeatheredRadialCanvas(srgbTone(255, 249, 238), 0.8, 64);

    const stampPuff = (
      stamp: HTMLCanvasElement | null,
      x: number,
      y: number,
      rx: number,
      ry: number,
    ): void => {
      if (!stamp) return;
      for (const wx of [x - 512, x, x + 512]) {
        if (wx + rx < 0 || wx - rx > 512) continue;
        ctx.drawImage(stamp, wx - rx, y - ry, rx * 2, ry * 2);
      }
    };

    stampPuff(sunStamp, 425, 150, 85, 40);

    for (let c = 0; c < 11; c += 1) {
      const cx = (c / 11) * 512 + rng() * 20;
      const cy = 128 + rng() * 20;
      const size = 0.5 + rng() * 0.45;
      const puffs = 5 + Math.floor(rng() * 4);
      for (let p = 0; p < puffs; p += 1) {
        const px = cx + (p - puffs * 0.5) * 8.5 * size + rng() * 4;
        const crown = Math.sin(((p + 0.5) / puffs) * Math.PI);
        const py = cy - crown * 4.5 * size + (rng() - 0.5) * 3;
        const rx = (11 + rng() * 10) * size;
        const ry = (5 + crown * 4.5) * size;
        stampPuff(warmStamp, px, py + 3 * size, rx, ry * 0.75);
        stampPuff(crownStamp, px, py - 1, rx * 0.92, ry);
      }
    }

    const mistCanvas = createVerticalMistCanvas(
      srgbTone(246, 214, 164),
      srgbTone(236, 197, 147),
      srgbTone(204, 166, 124),
    );
    if (mistCanvas) {
      ctx.drawImage(mistCanvas, 0, 155, 512, 101);
    }

    const canvasTex = new THREE.CanvasTexture(canvas);
    canvasTex.wrapS = THREE.RepeatWrapping;
    canvasTex.wrapT = THREE.ClampToEdgeWrapping;
    canvasTex.colorSpace = THREE.SRGBColorSpace;
    canvasTex.anisotropy = 1;
    canvasTex.needsUpdate = true;
    tex = reg.trackTexture(canvasTex);
  } else {
    const data = new Uint8Array(4 * 16 * 4);
    const top = srgbTone(72, 140, 192);
    const bottom = srgbTone(236, 204, 159);
    const c = new THREE.Color();
    for (let row = 0; row < 16; row += 1) {
      c.copy(top).lerp(bottom, row / 15);
      for (let col = 0; col < 4; col += 1) {
        const idx = (row * 4 + col) * 4;
        data[idx] = Math.round(c.r * 255);
        data[idx + 1] = Math.round(c.g * 255);
        data[idx + 2] = Math.round(c.b * 255);
        data[idx + 3] = 255;
      }
    }
    const dataTex = new THREE.DataTexture(data, 4, 16, THREE.RGBAFormat);
    dataTex.colorSpace = THREE.SRGBColorSpace;
    dataTex.magFilter = THREE.LinearFilter;
    dataTex.minFilter = THREE.LinearFilter;
    dataTex.needsUpdate = true;
    tex = reg.trackTexture(dataTex);
  }

  return reg.trackMaterial(
    new THREE.MeshBasicMaterial({
      map: tex,
      side: THREE.BackSide,
      depthWrite: false,
      fog: false,
      toneMapped: false,
    }),
  );
}

export type FramedArtTheme = 'morro' | 'flamboyan' | 'family' | 'coqui_night';

export function createFramedArtMaterial(
  reg: DisposableRegistry,
  theme: FramedArtTheme,
): THREE.MeshStandardMaterial {
  const safe = createSafeCanvas2d(256, 192);
  if (!safe) {
    const fallbackColor =
      theme === 'morro'
        ? srgbTone(243, 164, 93)
        : theme === 'flamboyan'
          ? srgbTone(133, 203, 230)
          : theme === 'family'
            ? srgbTone(59, 106, 122)
            : srgbTone(38, 71, 97);
    return reg.trackMaterial(
      new THREE.MeshStandardMaterial({ color: fallbackColor, roughness: 0.48 }),
    );
  }

  const { canvas, ctx } = safe;
  if (theme === 'morro') {
    const grad = ctx.createLinearGradient(0, 0, 0, 192);
    grad.addColorStop(0, srgbTone(243, 164, 93).getStyle());
    grad.addColorStop(0.55, srgbTone(232, 111, 76).getStyle());
    grad.addColorStop(1, srgbTone(37, 90, 125).getStyle());
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 256, 192);
    ctx.fillStyle = srgbTone(255, 227, 141).getStyle();
    ctx.beginPath();
    ctx.arc(185, 62, 24, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = srgbTone(45, 35, 38).getStyle();
    ctx.beginPath();
    ctx.moveTo(0, 140);
    ctx.lineTo(50, 118);
    ctx.lineTo(75, 118);
    ctx.lineTo(75, 86);
    ctx.lineTo(108, 86);
    ctx.lineTo(108, 108);
    ctx.lineTo(148, 116);
    ctx.lineTo(256, 140);
    ctx.lineTo(256, 192);
    ctx.lineTo(0, 192);
    ctx.closePath();
    ctx.fill();
  } else if (theme === 'flamboyan') {
    const grad = ctx.createLinearGradient(0, 0, 0, 192);
    grad.addColorStop(0, srgbTone(133, 203, 230).getStyle());
    grad.addColorStop(1, srgbTone(244, 224, 184).getStyle());
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 256, 192);
    ctx.fillStyle = srgbTone(78, 49, 33).getStyle();
    ctx.fillRect(118, 88, 20, 104);
    for (const [cx, cy, r, col] of [
      [128, 74, 48, srgbTone(217, 100, 48)],
      [88, 88, 34, srgbTone(230, 110, 48)],
      [168, 88, 34, srgbTone(230, 110, 48)],
      [128, 60, 32, srgbTone(240, 123, 50)],
    ] as const) {
      ctx.fillStyle = col.getStyle();
      ctx.beginPath();
      ctx.arc(cx, cy, r, 0, Math.PI * 2);
      ctx.fill();
    }
  } else if (theme === 'family') {
    ctx.fillStyle = srgbTone(245, 235, 214).getStyle();
    ctx.fillRect(0, 0, 256, 192);
    ctx.fillStyle = srgbTone(59, 106, 122).getStyle();
    ctx.fillRect(18, 18, 220, 156);
    const figures: ReadonlyArray<readonly [number, number, number, THREE.Color]> = [
      [80, 112, 22, srgbTone(227, 165, 69)],
      [128, 102, 26, srgbTone(223, 123, 103)],
      [176, 126, 18, srgbTone(102, 194, 165)],
    ];
    for (const [x, y, r, col] of figures) {
      ctx.fillStyle = col.getStyle();
      ctx.beginPath();
      ctx.arc(x, y - 24, r * 0.55, 0, Math.PI * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.arc(x, y + 26, r, Math.PI, 0);
      ctx.fill();
    }
  } else {
    const grad = ctx.createLinearGradient(0, 0, 0, 192);
    grad.addColorStop(0, srgbTone(16, 26, 48).getStyle());
    grad.addColorStop(1, srgbTone(38, 71, 97).getStyle());
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 256, 192);
    const starRng = mulberry32(777);
    const goldStar = srgbTone(255, 240, 168).getStyle();
    const brightStar = srgbTone(255, 255, 255).getStyle();
    for (let s = 0; s < 38; s += 1) {
      const sx = 12 + starRng() * 232;
      const sy = 10 + starRng() * 110;
      const sr = 0.9 + starRng() * 1.4;
      const isGold = s % 5 === 0;
      ctx.fillStyle = isGold ? goldStar : brightStar;
      ctx.globalAlpha = isGold ? 0.92 : 0.82;
      ctx.beginPath();
      ctx.arc(sx, sy, sr, 0, Math.PI * 2);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
    ctx.fillStyle = srgbTone(249, 227, 150).getStyle();
    ctx.beginPath();
    ctx.arc(192, 48, 18, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = srgbTone(56, 126, 93).getStyle();
    ctx.beginPath();
    ctx.ellipse(110, 132, 68, 24, -0.25, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = srgbTone(159, 217, 108).getStyle();
    ctx.beginPath();
    ctx.arc(124, 108, 14, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = srgbTone(255, 232, 130).getStyle();
    ctx.globalAlpha = 0.85;
    for (const [fx, fy] of [
      [58, 96],
      [152, 86],
      [172, 128],
    ] as const) {
      ctx.beginPath();
      ctx.arc(fx, fy, 2.5, 0, Math.PI * 2);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
  }

  return reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      map: toCanvasTexture(reg, canvas),
      roughness: 0.48,
    }),
  );
}

export function createSignPlaqueMaterial(
  reg: DisposableRegistry,
  titleEs: string,
  accentTone = srgbTone(244, 197, 91),
): THREE.MeshStandardMaterial {
  const safe = createSafeCanvas2d(512, 128);
  if (!safe) {
    return reg.trackMaterial(
      new THREE.MeshStandardMaterial({
        color: srgbTone(36, 24, 18),
        roughness: 0.42,
        metalness: 0.15,
      }),
    );
  }
  const { canvas, ctx } = safe;
  ctx.fillStyle = srgbTone(36, 24, 18).getStyle();
  ctx.fillRect(0, 0, 512, 128);
  ctx.strokeStyle = accentTone.getStyle();
  ctx.lineWidth = 8;
  ctx.strokeRect(8, 8, 496, 112);

  ctx.fillStyle = srgbTone(251, 244, 228).getStyle();
  const typographyFont = `700 44px ${fontStack(nocheType.cardTitle)}`;
  ctx.font = typographyFont;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(titleEs, 256, 66);

  return reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      map: toCanvasTexture(reg, canvas),
      roughness: 0.42,
      metalness: 0.15,
    }),
  );
}

export function createThresholdMatMaterial(
  reg: DisposableRegistry,
  labelEs: string,
): THREE.MeshStandardMaterial {
  const safe = createSafeCanvas2d(384, 192);
  if (!safe) {
    return reg.trackMaterial(
      new THREE.MeshStandardMaterial({
        color: srgbTone(180, 122, 70),
        roughness: 0.94,
      }),
    );
  }
  const { canvas, ctx } = safe;
  ctx.fillStyle = srgbTone(180, 122, 70).getStyle();
  ctx.fillRect(0, 0, 384, 192);
  ctx.strokeStyle = srgbTone(62, 36, 20).getStyle();
  ctx.lineWidth = 10;
  ctx.strokeRect(10, 10, 364, 172);
  ctx.fillStyle = srgbTone(42, 24, 13).getStyle();
  const typographyFont = `700 48px ${fontStack(nocheType.cardTitle)}`;
  ctx.font = typographyFont;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(labelEs, 192, 98);

  return reg.trackMaterial(
    new THREE.MeshStandardMaterial({
      map: toCanvasTexture(reg, canvas),
      roughness: 0.94,
    }),
  );
}
