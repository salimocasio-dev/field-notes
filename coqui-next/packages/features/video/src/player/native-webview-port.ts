import { createElement, useEffect, useRef } from 'react';
import type { ReactNode } from 'react';
import {
  DEFAULT_APP_IDENTITY_ORIGIN,
  YOUTUBE_NOCOOKIE_HOST,
  buildYouTubeEmbedUrl,
  validateAppIdentityOrigin,
  type YouTubeEmbedHost,
} from './identity.ts';
import {
  DEFAULT_VIDEO_PLAYBACK,
  type VideoPlayState,
  type VideoPlayback,
  type VideoPlayerPort,
  type VideoPlayerViewProps,
} from './types.ts';

export interface NativePlayerBounds {
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
  readonly devicePixelRatio: number;
}

export interface NativeYouTubeMountOptions {
  readonly playerId: string;
  readonly videoId: string;
  readonly embedUrl: string;
  readonly host: YouTubeEmbedHost;
  readonly appOrigin: string;
  readonly referer: string;
  readonly captionLanguage: string;
  readonly autoPlay: boolean;
  readonly showControls: true;
  readonly enableCaption: true;
  readonly bridgeFree: true;
  readonly allowCapacitorBridge: false;
  readonly allowMicrophone: false;
  readonly allowCamera: false;
  readonly bounds: NativePlayerBounds;
}

export interface NativeStateChangeEvent {
  readonly playerId: string;
  readonly stateCode: number;
  readonly rate?: number | undefined;
}

export interface NativeMetadataEvent {
  readonly playerId: string;
  readonly title?: string | undefined;
  readonly author?: string | undefined;
  readonly durationMs?: number | undefined;
}

export interface NativeErrorEvent {
  readonly playerId: string;
  readonly code?: number | undefined;
  readonly message?: string | undefined;
}

export interface NativeWebResourceErrorEvent {
  readonly playerId: string;
  readonly isForMainFrame?: boolean | undefined;
  readonly description?: string | undefined;
}

export interface NativePluginListenerHandle {
  remove(): Promise<void> | void;
}

export interface IsolatedYouTubeWebViewBridge {
  isAvailable(): boolean;
  mount(options: NativeYouTubeMountOptions): Promise<void>;
  updateBounds(options: { readonly playerId: string; readonly bounds: NativePlayerBounds }): Promise<void>;
  play(options: { readonly playerId: string }): Promise<void>;
  pause(options: { readonly playerId: string }): Promise<void>;
  seekTo(options: { readonly playerId: string; readonly seconds: number }): Promise<void>;
  setRate(options: { readonly playerId: string; readonly rate: number }): Promise<void>;
  loadVideo(options: {
    readonly playerId: string;
    readonly videoId: string;
    readonly embedUrl: string;
  }): Promise<void>;
  getCurrentTime(options: { readonly playerId: string }): Promise<number>;
  destroy(options: { readonly playerId: string }): Promise<void>;
  addListener(
    eventName: 'stateChange',
    listener: (event: NativeStateChangeEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: 'metadata',
    listener: (event: NativeMetadataEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: 'error',
    listener: (event: NativeErrorEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: 'webResourceError',
    listener: (event: NativeWebResourceErrorEvent) => void,
  ): NativePluginListenerHandle;
}

/**
 * Whether a native WebView resource error prevented the player frame itself
 * from loading. Subresource errors (ads, analytics, blocked trackers) have
 * `isForMainFrame === false` and must not show the failure banner while playback works.
 */
export function isFatalWebResourceError(event: {
  readonly isForMainFrame?: boolean | undefined;
}): boolean {
  return event.isForMainFrame ?? true;
}

export function mapYouTubeStateCode(code: number): VideoPlayState {
  if (code === 1) return 'playing';
  if (code === 2) return 'paused';
  if (code === 3) return 'buffering';
  if (code === 0) return 'ended';
  return 'waiting';
}

type InitialCue = 'waiting' | 'playRequested' | 'complete';

export interface IsolatedNativeYouTubePortOptions {
  readonly videoId: string;
  readonly captionLanguage: string;
  readonly bridge: IsolatedYouTubeWebViewBridge;
  readonly autoPlay?: boolean | undefined;
  readonly appOrigin?: string | undefined;
  readonly host?: YouTubeEmbedHost | undefined;
  readonly playerId?: string | undefined;
}

let nextNativePlayerSeq = 0;

function readElementBounds(element: HTMLElement, minSidePx: number): NativePlayerBounds {
  const rect = element.getBoundingClientRect();
  const dpr = typeof window !== 'undefined' && Number.isFinite(window.devicePixelRatio)
    ? window.devicePixelRatio
    : 1;
  return {
    x: rect.left,
    y: rect.top,
    width: Math.max(minSidePx, rect.width),
    height: Math.max(minSidePx, rect.height),
    devicePixelRatio: dpr,
  };
}

function boundsEqual(a: NativePlayerBounds | null, b: NativePlayerBounds): boolean {
  return (
    a !== null &&
    a.x === b.x &&
    a.y === b.y &&
    a.width === b.width &&
    a.height === b.height &&
    a.devicePixelRatio === b.devicePixelRatio
  );
}

/**
 * Explicit fail-safe port used on native iOS/Android when no isolated child
 * WebView bridge is available. Never falls back to an in-WebView `<iframe>`.
 */
export class UnavailableNativeYouTubePort implements VideoPlayerPort {
  private readonly listeners = new Set<(value: VideoPlayback) => void>();
  private playback: VideoPlayback = { ...DEFAULT_VIDEO_PLAYBACK, state: 'failed' };
  private closed = false;

  readonly changes = {
    subscribe: (listener: (value: VideoPlayback) => void): (() => void) => {
      this.listeners.add(listener);
      if (!this.closed) {
        listener(this.playback);
      }
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  get state(): VideoPlayback {
    return this.playback;
  }

  private emit(next: VideoPlayback): void {
    this.playback = next;
    for (const listener of [...this.listeners]) {
      listener(next);
    }
  }

  currentSeconds(): Promise<number> {
    return Promise.resolve(0);
  }

  play(): Promise<void> {
    return Promise.resolve();
  }

  pause(): Promise<void> {
    return Promise.resolve();
  }

  seekTo(): Promise<void> {
    return Promise.resolve();
  }

  setRate(rate: number): Promise<void> {
    if (this.closed) return Promise.resolve();
    this.emit({ ...this.playback, rate });
    return Promise.resolve();
  }

  loadVideo(): Promise<void> {
    if (this.closed) return Promise.resolve();
    this.emit({ ...DEFAULT_VIDEO_PLAYBACK, state: 'failed', rate: this.playback.rate });
    return Promise.resolve();
  }

  view(props: VideoPlayerViewProps): ReactNode {
    const minSide = Math.max(200, props.minSidePx ?? 200);
    return createElement('div', {
      'data-testid': 'video-native-unavailable',
      className: 'video-native-slot coqui-video-native-slot',
      style: {
        width: '100%',
        minWidth: `${String(minSide)}px`,
        minHeight: `${String(minSide)}px`,
        aspectRatio: String(props.aspectRatio),
      },
    });
  }

  close(): Promise<void> {
    if (this.closed) return Promise.resolve();
    this.closed = true;
    this.listeners.clear();
    return Promise.resolve();
  }
}

/**
 * `VideoPlayerPort` backed by the isolated, bridge-free native child WebView
 * (`CoquiYouTubePlayer` Capacitor plugin).
 */
export class IsolatedNativeYouTubePort implements VideoPlayerPort {
  private readonly bridge: IsolatedYouTubeWebViewBridge;
  private readonly playerId: string;
  private readonly host: YouTubeEmbedHost;
  private readonly appOrigin: string;
  private readonly captionLanguage: string;
  private readonly autoPlay: boolean;
  private readonly listeners = new Set<(value: VideoPlayback) => void>();
  private readonly handles: NativePluginListenerHandle[] = [];

  private videoId: string;
  private playback: VideoPlayback = DEFAULT_VIDEO_PLAYBACK;
  private cue: InitialCue;
  private mounted = false;
  private mountPromise: Promise<void> | null = null;
  private pendingBounds: NativePlayerBounds | null = null;
  private lastSentBounds: NativePlayerBounds | null = null;
  private updatingBounds = false;
  private pendingRate: number | null = null;
  private closed = false;
  private lastSeconds = 0;

  readonly changes = {
    subscribe: (listener: (value: VideoPlayback) => void): (() => void) => {
      this.listeners.add(listener);
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  constructor(options: IsolatedNativeYouTubePortOptions) {
    this.bridge = options.bridge;
    this.videoId = options.videoId;
    this.captionLanguage = options.captionLanguage;
    this.autoPlay = options.autoPlay ?? false;
    this.host = options.host ?? YOUTUBE_NOCOOKIE_HOST;
    this.appOrigin = validateAppIdentityOrigin(options.appOrigin ?? DEFAULT_APP_IDENTITY_ORIGIN);
    this.playerId = options.playerId ?? `coqui-yt-native-${String(++nextNativePlayerSeq)}`;
    this.cue = this.autoPlay ? 'complete' : 'waiting';
    this.attachListeners();
  }

  private attachListeners(): void {
    this.handles.push(
      this.bridge.addListener('stateChange', (event) => {
        if (this.closed || event.playerId !== this.playerId) return;
        const nextState = mapYouTubeStateCode(event.stateCode);
        const nextRate = event.rate !== undefined && event.rate > 0 ? event.rate : this.playback.rate;
        if (nextState !== 'waiting') {
          this.cue = 'complete';
        } else if (event.stateCode === 5) {
          const start = this.cue === 'playRequested';
          this.cue = 'complete';
          if (start) {
            void this.bridge.play({ playerId: this.playerId }).catch(() => undefined);
          }
        }
        this.emit({ ...this.playback, state: nextState, rate: nextRate });
      }),
      this.bridge.addListener('metadata', (event) => {
        if (this.closed || event.playerId !== this.playerId) return;
        this.emit({
          ...this.playback,
          title: event.title ?? this.playback.title,
          author: event.author ?? this.playback.author,
          durationMs:
            event.durationMs !== undefined && event.durationMs >= 0
              ? event.durationMs
              : this.playback.durationMs,
        });
      }),
      this.bridge.addListener('error', (event) => {
        if (this.closed || event.playerId !== this.playerId) return;
        this.cue = 'complete';
        this.emit({ ...this.playback, state: 'failed' });
      }),
      this.bridge.addListener('webResourceError', (event) => {
        if (this.closed || event.playerId !== this.playerId) return;
        if (!isFatalWebResourceError(event)) return;
        this.cue = 'complete';
        this.emit({ ...this.playback, state: 'failed' });
      }),
    );
  }

  private emit(next: VideoPlayback): void {
    this.playback = next;
    for (const listener of [...this.listeners]) {
      listener(next);
    }
  }

  private embedUrlFor(videoId: string, autoPlay: boolean): string {
    return buildYouTubeEmbedUrl({
      videoId,
      captionLanguage: this.captionLanguage,
      host: this.host,
      origin: this.appOrigin,
      autoPlay,
    });
  }

  async mountAt(bounds: NativePlayerBounds): Promise<void> {
    if (this.closed) return;
    if (this.mountPromise !== null) {
      this.pendingBounds = bounds;
      await this.mountPromise;
      return;
    }
    if (!this.mounted) {
      this.mountPromise = this.performMount(bounds);
      await this.mountPromise;
      return;
    }
    if (!this.updatingBounds && boundsEqual(this.lastSentBounds, bounds)) {
      return;
    }
    this.pendingBounds = bounds;
    await this.flushPendingBounds();
  }

  private async performMount(initialBounds: NativePlayerBounds): Promise<void> {
    this.lastSentBounds = initialBounds;
    this.pendingBounds = null;
    try {
      await this.bridge.mount({
        playerId: this.playerId,
        videoId: this.videoId,
        embedUrl: this.embedUrlFor(this.videoId, this.autoPlay),
        host: this.host,
        appOrigin: this.appOrigin,
        referer: `${this.appOrigin}/`,
        captionLanguage: this.captionLanguage,
        autoPlay: this.autoPlay,
        showControls: true,
        enableCaption: true,
        bridgeFree: true,
        allowCapacitorBridge: false,
        allowMicrophone: false,
        allowCamera: false,
        bounds: initialBounds,
      });
    } catch {
      this.mounted = false;
      this.pendingBounds = null;
      this.lastSentBounds = null;
      this.mountPromise = null;
      if (!this.closed) {
        this.cue = 'complete';
        this.emit({ ...this.playback, state: 'failed' });
      }
      return;
    }
    this.mountPromise = null;
    if (this.closed) {
      await this.bridge.destroy({ playerId: this.playerId }).catch(() => undefined);
      return;
    }
    this.mounted = true;
    if (this.pendingRate !== null) {
      const rate = this.pendingRate;
      this.pendingRate = null;
      await this.bridge.setRate({ playerId: this.playerId, rate }).catch(() => undefined);
    }
    await this.flushPendingBounds();
  }

  private async flushPendingBounds(): Promise<void> {
    if (this.updatingBounds) return;
    this.updatingBounds = true;
    try {
      while (!this.closed && this.mounted && this.pendingBounds !== null) {
        const next = this.pendingBounds;
        this.pendingBounds = null;
        if (!boundsEqual(this.lastSentBounds, next)) {
          this.lastSentBounds = next;
          await this.bridge.updateBounds({ playerId: this.playerId, bounds: next });
        }
      }
    } finally {
      this.updatingBounds = false;
    }
  }

  async currentSeconds(): Promise<number> {
    if (this.closed || !this.mounted) return this.lastSeconds;
    const seconds = await this.bridge.getCurrentTime({ playerId: this.playerId });
    if (Number.isFinite(seconds) && seconds >= 0) {
      this.lastSeconds = seconds;
    }
    return this.lastSeconds;
  }

  async play(): Promise<void> {
    if (this.closed) return;
    if (this.cue !== 'complete') {
      this.cue = 'playRequested';
      return;
    }
    await this.bridge.play({ playerId: this.playerId });
  }

  async pause(): Promise<void> {
    if (this.closed) return;
    if (this.cue !== 'complete') {
      this.cue = 'waiting';
      return;
    }
    await this.bridge.pause({ playerId: this.playerId });
  }

  async seekTo(seconds: number): Promise<void> {
    if (this.closed) return;
    this.lastSeconds = Math.max(0, seconds);
    await this.bridge.seekTo({ playerId: this.playerId, seconds: this.lastSeconds });
  }

  async setRate(rate: number): Promise<void> {
    if (this.closed) return;
    this.emit({ ...this.playback, rate });
    if (!this.mounted) {
      this.pendingRate = rate;
      return;
    }
    this.pendingRate = null;
    await this.bridge.setRate({ playerId: this.playerId, rate });
  }

  private isOpen(): boolean {
    return !this.closed;
  }

  async loadVideo(videoId: string): Promise<void> {
    if (!this.isOpen()) return;
    this.videoId = videoId;
    this.cue = 'complete';
    this.lastSeconds = 0;
    const preservedRate = this.playback.rate;
    this.emit({ ...DEFAULT_VIDEO_PLAYBACK, rate: preservedRate });
    if (preservedRate !== 1) {
      this.pendingRate = preservedRate;
    }
    if (this.mountPromise !== null) {
      await this.mountPromise;
      if (!this.isOpen() || !this.mounted) return;
    }
    if (!this.mounted) {
      return;
    }
    await this.bridge.loadVideo({
      playerId: this.playerId,
      videoId,
      embedUrl: this.embedUrlFor(videoId, true),
    });
    if (this.isOpen() && this.pendingRate !== null) {
      const rate = this.pendingRate;
      this.pendingRate = null;
      await this.bridge.setRate({ playerId: this.playerId, rate });
    }
  }

  view(props: VideoPlayerViewProps): ReactNode {
    const minSide = Math.max(200, props.minSidePx ?? 200);
    return createElement(NativePlayerSlot, {
      key: this.playerId,
      port: this,
      aspectRatio: props.aspectRatio,
      minSidePx: minSide,
    });
  }

  async close(): Promise<void> {
    if (this.closed) return;
    this.closed = true;
    this.pendingBounds = null;
    this.pendingRate = null;
    for (const handle of this.handles.splice(0)) {
      await handle.remove();
    }
    this.listeners.clear();
    if (this.mounted) {
      this.mounted = false;
      await this.bridge.destroy({ playerId: this.playerId }).catch(() => undefined);
    }
  }
}

function NativePlayerSlot({
  port,
  aspectRatio,
  minSidePx,
}: {
  readonly port: IsolatedNativeYouTubePort;
  readonly aspectRatio: number;
  readonly minSidePx: number;
}) {
  const slotRef = useRef<HTMLDivElement | null>(null);
  const lastBoundsRef = useRef<NativePlayerBounds | null>(null);

  useEffect(() => {
    const element = slotRef.current;
    if (element === null) return;
    lastBoundsRef.current = null;
    const sync = (): void => {
      const next = readElementBounds(element, minSidePx);
      if (boundsEqual(lastBoundsRef.current, next)) return;
      lastBoundsRef.current = next;
      void port.mountAt(next).catch(() => undefined);
    };
    sync();
    const observer = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(sync) : null;
    observer?.observe(element);
    window.addEventListener('resize', sync);
    window.addEventListener('scroll', sync, true);
    return () => {
      observer?.disconnect();
      window.removeEventListener('resize', sync);
      window.removeEventListener('scroll', sync, true);
    };
  }, [port, minSidePx, aspectRatio]);

  return createElement('div', {
    ref: slotRef,
    'data-testid': 'video-native-slot',
    className: 'coqui-video-native-slot',
    style: {
      width: '100%',
      minWidth: `${String(minSidePx)}px`,
      minHeight: `${String(minSidePx)}px`,
      aspectRatio: String(aspectRatio),
    },
  });
}
