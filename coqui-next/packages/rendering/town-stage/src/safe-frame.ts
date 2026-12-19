import type { TownStageSafeInsets, TownStageSnapshot, TownStageViewport } from '@coqui/contracts';
import type * as THREE from 'three';

/**
 * Framing inside the HUD's safe area. The host says how much of the drawing area its HUD covers
 * (`safeInsets`, in CSS pixels). The camera then frames the room for the rectangle that is left,
 * as if that rectangle were the whole screen, and the picture still runs edge to edge under the
 * HUD: the projection is shifted with `setViewOffset`, so nothing is cropped and no part of the
 * canvas is left empty. Picks and screen projections go through the same projection matrix, so a
 * tap still lands on what is drawn under the finger.
 */

/** The least share of each side of the drawing area the safe rectangle keeps. */
const MIN_SAFE_SHARE = 0.35;

export const NO_SAFE_INSETS: TownStageSafeInsets = Object.freeze({ top: 0, right: 0, bottom: 0, left: 0 });

function side(value: number | undefined): number {
  return typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : 0;
}

/** Shrinks a pair of opposite insets together so they leave at least `MIN_SAFE_SHARE` free. */
function fit(start: number, end: number, size: number): readonly [number, number] {
  const most = size * (1 - MIN_SAFE_SHARE);
  const sum = start + end;
  if (sum <= most) return [start, end];
  const scale = most / sum;
  return [start * scale, end * scale];
}

/** The insets the stage frames inside: the snapshot's, else the viewport's, made safe to use. */
export function resolveSafeInsets(
  viewport: TownStageViewport,
  snapshot: TownStageSnapshot | null,
): TownStageSafeInsets {
  const raw = snapshot?.safeInsets ?? viewport.safeInsets;
  if (raw === undefined) return NO_SAFE_INSETS;
  const width = Math.max(1, viewport.width);
  const height = Math.max(1, viewport.height);
  const [top, bottom] = fit(side(raw.top), side(raw.bottom), height);
  const [left, right] = fit(side(raw.left), side(raw.right), width);
  return { top, right, bottom, left };
}

/** Whether two inset sets frame alike. */
export function sameSafeInsets(a: TownStageSafeInsets, b: TownStageSafeInsets): boolean {
  return a.top === b.top && a.right === b.right && a.bottom === b.bottom && a.left === b.left;
}

/**
 * Sets the camera's aspect and projection for the viewport's safe rectangle. With no insets this
 * is the plain full-canvas projection the stage always had.
 */
export function frameCameraInSafeArea(
  camera: THREE.PerspectiveCamera,
  viewport: TownStageViewport,
  insets: TownStageSafeInsets,
): void {
  const width = Math.max(1, viewport.width);
  const height = Math.max(1, viewport.height);
  const safeWidth = Math.max(1, width - insets.left - insets.right);
  const safeHeight = Math.max(1, height - insets.top - insets.bottom);
  camera.aspect = Math.max(0.2, safeWidth / safeHeight);
  if (sameSafeInsets(insets, NO_SAFE_INSETS)) {
    camera.clearViewOffset();
  } else {
    // The safe rectangle is the camera's whole "full" image; the canvas is a window onto it that
    // reaches `left` and `top` past its start and the rest past its end.
    camera.setViewOffset(safeWidth, safeHeight, -insets.left, -insets.top, width, height);
  }
  camera.updateProjectionMatrix();
}
