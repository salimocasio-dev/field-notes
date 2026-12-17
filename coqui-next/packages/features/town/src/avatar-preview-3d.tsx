import type { CharacterAppearance, TownStageAssetResolver } from '@coqui/contracts';
import { useReducedMotion } from '@coqui/ui';
import { useEffect, useRef, useState } from 'react';
import {
  AvatarPreviewScene,
  type AvatarRenderer,
} from './avatar-preview-scene.ts';
import type { CreatorDirection, CreatorPose } from './creator-catalog.ts';
import { TOWN_WORDING } from './wording.ts';

/** Radians of turn per CSS pixel of horizontal drag. */
const DRAG_RADIANS_PER_PX = 0.011;

export interface AvatarPreview3DProps {
  readonly appearance: CharacterAppearance;
  readonly direction: CreatorDirection;
  readonly pose: CreatorPose;
  readonly assets?: TownStageAssetResolver | undefined;
  /** False pauses the draw loop, for a screen that is not showing. */
  readonly active?: boolean;
  /** Called when a pointer drag ends on a different cardinal facing. */
  readonly onDirectionChange?: ((direction: CreatorDirection) => void) | undefined;
  /** Replaces the WebGL renderer, so tests can run without a GPU. */
  readonly createRenderer?: ((canvas: HTMLCanvasElement) => AvatarRenderer | null) | undefined;
}

function webgl2Available(): boolean {
  if (typeof document === 'undefined') return false;
  try {
    const probe = document.createElement('canvas');
    const context = probe.getContext('webgl2');
    if (context === null) return false;
    context.getExtension('WEBGL_lose_context')?.loseContext();
    return true;
  } catch {
    return false;
  }
}

/**
 * The creator's live 3D preview. A canvas drawn by `AvatarPreviewScene`; without WebGL a quiet
 * placeholder holds the same label. Drag turns the figure, and no React state changes per frame.
 */
export function AvatarPreview3D({
  appearance,
  direction,
  pose,
  assets,
  active = true,
  onDirectionChange,
  createRenderer,
}: AvatarPreview3DProps) {
  const reducedMotion = useReducedMotion();
  const [supported] = useState(() => createRenderer !== undefined || webgl2Available());
  const containerRef = useRef<HTMLDivElement>(null);
  const sceneRef = useRef<AvatarPreviewScene | null>(null);
  const [rendererFailed, setRendererFailed] = useState(false);
  const showFallback = !supported || rendererFailed;
  const reducedMotionRef = useRef(reducedMotion);
  reducedMotionRef.current = reducedMotion;
  const shownPose: CreatorPose = pose === 'walk' && !reducedMotion ? 'walk' : 'idle';
  const [syncedDirection, setSyncedDirection] = useState<CreatorDirection>(direction);
  const [shownDirection, setShownDirection] = useState<CreatorDirection>(direction);
  if (syncedDirection !== direction) {
    setSyncedDirection(direction);
    setShownDirection(direction);
  }
  const directionRef = useRef(direction);
  directionRef.current = direction;
  const onDirectionChangeRef = useRef(onDirectionChange);
  onDirectionChangeRef.current = onDirectionChange;
  const skipDirectionSyncRef = useRef<CreatorDirection | null>(null);

  useEffect(() => {
    const container = containerRef.current;
    if (showFallback || container === null) return undefined;
    skipDirectionSyncRef.current = null;
    setShownDirection(directionRef.current);
    // Every scene gets its own canvas: a canvas whose context was force-lost cannot be drawn on again.
    const canvas = document.createElement('canvas');
    canvas.className = 'town-avatar-preview__canvas';
    canvas.setAttribute('aria-hidden', 'true');
    container.append(canvas);
    const scene = new AvatarPreviewScene({
      canvas,
      assets,
      createRenderer,
      reducedMotion: reducedMotionRef.current,
    });
    if (!scene.hasRenderer) {
      scene.dispose();
      canvas.remove();
      setRendererFailed(true);
      return undefined;
    }
    sceneRef.current = scene;
    const fit = (): void => {
      const { clientWidth, clientHeight } = container;
      if (clientWidth > 0 && clientHeight > 0) {
        scene.resize(clientWidth, clientHeight, window.devicePixelRatio || 1);
      }
    };
    fit();
    const observer = typeof ResizeObserver === 'function' ? new ResizeObserver(fit) : null;
    observer?.observe(container);

    let drag: { readonly pointerId: number; x: number; moved: boolean } | null = null;
    const onPointerDown = (event: PointerEvent): void => {
      drag = { pointerId: event.pointerId, x: event.clientX, moved: false };
      try {
        canvas.setPointerCapture(event.pointerId);
      } catch {
        // Synthetic pointer events or environments without pointer capture still drag cleanly.
      }
    };
    const onPointerMove = (event: PointerEvent): void => {
      if (drag === null || drag.pointerId !== event.pointerId) return;
      const dx = event.clientX - drag.x;
      if (dx === 0) return;
      drag.x = event.clientX;
      drag.moved = true;
      scene.rotateBy(dx * DRAG_RADIANS_PER_PX);
    };
    const onPointerEnd = (event: PointerEvent): void => {
      if (drag === null || drag.pointerId !== event.pointerId) return;
      const { moved } = drag;
      drag = null;
      if (!moved) return;
      const nextFacing = scene.facing;
      setShownDirection(nextFacing);
      if (
        onDirectionChangeRef.current !== undefined &&
        nextFacing !== directionRef.current
      ) {
        skipDirectionSyncRef.current = nextFacing;
        onDirectionChangeRef.current(nextFacing);
      }
    };
    canvas.addEventListener('pointerdown', onPointerDown);
    canvas.addEventListener('pointermove', onPointerMove);
    canvas.addEventListener('pointerup', onPointerEnd);
    canvas.addEventListener('pointercancel', onPointerEnd);
    return () => {
      observer?.disconnect();
      canvas.removeEventListener('pointerdown', onPointerDown);
      canvas.removeEventListener('pointermove', onPointerMove);
      canvas.removeEventListener('pointerup', onPointerEnd);
      canvas.removeEventListener('pointercancel', onPointerEnd);
      if (sceneRef.current === scene) sceneRef.current = null;
      scene.dispose();
      canvas.remove();
    };
  }, [assets, createRenderer, showFallback]);

  useEffect(() => {
    sceneRef.current?.setReducedMotion(reducedMotion);
  }, [reducedMotion, assets, createRenderer, showFallback]);

  useEffect(() => {
    sceneRef.current?.setAppearance(appearance);
  }, [appearance, assets, createRenderer, showFallback]);

  useEffect(() => {
    if (skipDirectionSyncRef.current === direction) {
      skipDirectionSyncRef.current = null;
      return;
    }
    skipDirectionSyncRef.current = null;
    sceneRef.current?.setDirection(direction);
  }, [direction, assets, createRenderer, showFallback]);

  useEffect(() => {
    sceneRef.current?.setPose(shownPose);
  }, [shownPose, assets, createRenderer, showFallback]);

  useEffect(() => {
    const apply = (): void => {
      sceneRef.current?.setActive(active && !document.hidden);
    };
    apply();
    document.addEventListener('visibilitychange', apply);
    return () => {
      document.removeEventListener('visibilitychange', apply);
    };
  }, [active, assets, createRenderer, showFallback]);

  return (
    <div
      ref={containerRef}
      className="town-avatar-preview"
      data-direction={shownDirection}
      data-pose={shownPose}
      data-body={appearance.bodyId}
      data-hair={appearance.hairId}
      data-skin={appearance.skinToneId}
      data-hair-color={appearance.hairColorId}
      data-primary={appearance.primaryColorId}
      data-accent={appearance.accentColorId}
      data-fallback={showFallback ? 'true' : undefined}
      role="img"
      aria-label={TOWN_WORDING.previewDescription(shownDirection, shownPose)}
    >
      {showFallback ? (
        <span className="town-avatar-preview__placeholder" aria-hidden="true" />
      ) : null}
    </div>
  );
}
