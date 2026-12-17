import type { CharacterAppearance, TownStageAssetResolver } from '@coqui/contracts';
import { useReducedMotion } from '@coqui/ui';
import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react';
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
  createRenderer,
}: AvatarPreview3DProps) {
  const reducedMotion = useReducedMotion();
  const [supported] = useState(() => createRenderer !== undefined || webgl2Available());
  const containerRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const sceneRef = useRef<AvatarPreviewScene | null>(null);
  const dragRef = useRef<{ readonly pointerId: number; x: number } | null>(null);
  const [rendererFailed, setRendererFailed] = useState(false);
  const showFallback = !supported || rendererFailed;
  const shownPose: CreatorPose = pose === 'walk' && !reducedMotion ? 'walk' : 'idle';

  useEffect(() => {
    const canvas = canvasRef.current;
    const container = containerRef.current;
    if (showFallback || canvas === null || container === null) return undefined;
    const scene = new AvatarPreviewScene({
      canvas,
      assets,
      createRenderer,
      reducedMotion,
    });
    if (!scene.hasRenderer) {
      scene.dispose();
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
    return () => {
      observer?.disconnect();
      if (sceneRef.current === scene) sceneRef.current = null;
      scene.dispose();
    };
  }, [assets, createRenderer, reducedMotion, showFallback]);

  useEffect(() => {
    sceneRef.current?.setAppearance(appearance);
  }, [appearance, assets, createRenderer, reducedMotion, showFallback]);

  useEffect(() => {
    sceneRef.current?.setDirection(direction);
  }, [direction, assets, createRenderer, reducedMotion, showFallback]);

  useEffect(() => {
    sceneRef.current?.setPose(shownPose);
  }, [shownPose, assets, createRenderer, reducedMotion, showFallback]);

  useEffect(() => {
    const apply = (): void => {
      sceneRef.current?.setActive(active && !document.hidden);
    };
    apply();
    document.addEventListener('visibilitychange', apply);
    return () => {
      document.removeEventListener('visibilitychange', apply);
    };
  }, [active, assets, createRenderer, reducedMotion, showFallback]);

  const onPointerDown = (event: ReactPointerEvent<HTMLCanvasElement>): void => {
    dragRef.current = { pointerId: event.pointerId, x: event.clientX };
    event.currentTarget.setPointerCapture(event.pointerId);
  };
  const onPointerMove = (event: ReactPointerEvent<HTMLCanvasElement>): void => {
    const drag = dragRef.current;
    if (drag === null || drag.pointerId !== event.pointerId) return;
    const dx = event.clientX - drag.x;
    drag.x = event.clientX;
    sceneRef.current?.rotateBy(dx * DRAG_RADIANS_PER_PX);
  };
  const onPointerEnd = (event: ReactPointerEvent<HTMLCanvasElement>): void => {
    if (dragRef.current?.pointerId === event.pointerId) dragRef.current = null;
  };

  return (
    <div
      ref={containerRef}
      className="town-avatar-preview"
      data-direction={direction}
      data-pose={shownPose}
      data-body={appearance.bodyId}
      data-hair={appearance.hairId}
      data-skin={appearance.skinToneId}
      data-hair-color={appearance.hairColorId}
      data-primary={appearance.primaryColorId}
      data-accent={appearance.accentColorId}
      data-fallback={showFallback ? 'true' : undefined}
      role="img"
      aria-label={TOWN_WORDING.previewDescription(direction, pose)}
    >
      {showFallback ? (
        <span className="town-avatar-preview__placeholder" aria-hidden="true" />
      ) : (
        <canvas
          ref={canvasRef}
          className="town-avatar-preview__canvas"
          aria-hidden="true"
          onPointerDown={onPointerDown}
          onPointerMove={onPointerMove}
          onPointerUp={onPointerEnd}
          onPointerCancel={onPointerEnd}
        />
      )}
    </div>
  );
}
