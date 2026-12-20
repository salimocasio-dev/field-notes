import { createElement, useEffect, useRef } from 'react';
import type { ReactNode } from 'react';
import { isRecord } from '../json-record.ts';
import {
  YOUTUBE_NOCOOKIE_HOST,
  buildYouTubeEmbedUrl,
  resolveWebEmbedOrigin,
  type YouTubeEmbedHost,
} from './identity.ts';
import { mapYouTubeStateCode } from './native-webview-port.ts';
import {
  DEFAULT_VIDEO_PLAYBACK,
  type VideoPlayback,
  type VideoPlayerPort,
  type VideoPlayerViewProps,
} from './types.ts';

type InitialCue = 'waiting' | 'playRequested' | 'complete';

export const DEFAULT_MOUNT_LOAD_TIMEOUT_MS = 15_000;
export const DEFAULT_HANDSHAKE_TIMEOUT_MS = 8_000;
export const DEFAULT_HANDSHAKE_RETRY_MS = 500;

export interface WebYouTubePortOptions {
  readonly videoId: string;
  readonly captionLanguage: string;
  readonly autoPlay?: boolean | undefined;
  readonly host?: YouTubeEmbedHost | undefined;
  readonly origin?: string | undefined;
  readonly playerId?: string | undefined;
  readonly mountLoadTimeoutMs?: number | undefined;
  readonly handshakeTimeoutMs?: number | undefined;
  readonly handshakeRetryIntervalMs?: number | undefined;
}

let nextWebPlayerSeq = 0;

function readString(value: unknown): string | undefined {
  return typeof value === 'string' ? value : undefined;
}

function readFiniteNumber(value: unknown): number | undefined {
  return typeof value === 'number' && Number.isFinite(value) ? value : undefined;
}

/**
 * `VideoPlayerPort` backed by a sandboxed YouTube IFrame embed on Web.
 * Enforces `event.origin === host` and `event.source === iframe.contentWindow`,
 * denies microphone/camera permissions, and preserves YouTube's controls and
 * native subtitle menu.
 */
export class WebYouTubePort implements VideoPlayerPort {
  private readonly host: YouTubeEmbedHost;
  private readonly embedUrl: string;
  private readonly playerId: string;
  private readonly mountLoadTimeoutMs: number;
  private readonly handshakeTimeoutMs: number;
  private readonly handshakeRetryIntervalMs: number;
  private readonly listeners = new Set<(value: VideoPlayback) => void>();

  private playback: VideoPlayback = DEFAULT_VIDEO_PLAYBACK;
  private cue: InitialCue;
  private currentTimeSeconds = 0;
  private iframeElement: HTMLIFrameElement | null = null;
  private ready = false;
  private failedByTimeout = false;
  private pendingRate: number | null = null;
  private pendingVideoId: string | null = null;
  private handshakeTimeout: ReturnType<typeof setTimeout> | null = null;
  private handshakeRetryTimer: ReturnType<typeof setInterval> | null = null;
  private closed = false;

  readonly changes = {
    subscribe: (listener: (value: VideoPlayback) => void): (() => void) => {
      this.listeners.add(listener);
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  constructor(options: WebYouTubePortOptions) {
    const autoPlay = options.autoPlay ?? false;
    this.host = options.host ?? YOUTUBE_NOCOOKIE_HOST;
    const origin = resolveWebEmbedOrigin(
      options.origin ?? (typeof window !== 'undefined' ? window.location.origin : undefined),
    );
    this.embedUrl = buildYouTubeEmbedUrl({
      videoId: options.videoId,
      captionLanguage: options.captionLanguage,
      host: this.host,
      origin,
      autoPlay,
    });
    this.playerId = options.playerId ?? `coqui-yt-web-${String(++nextWebPlayerSeq)}`;
    const validHandshake =
      options.handshakeTimeoutMs !== undefined &&
      Number.isFinite(options.handshakeTimeoutMs) &&
      options.handshakeTimeoutMs > 0
        ? options.handshakeTimeoutMs
        : null;
    this.handshakeTimeoutMs = validHandshake ?? DEFAULT_HANDSHAKE_TIMEOUT_MS;
    this.mountLoadTimeoutMs =
      options.mountLoadTimeoutMs !== undefined &&
      Number.isFinite(options.mountLoadTimeoutMs) &&
      options.mountLoadTimeoutMs > 0
        ? options.mountLoadTimeoutMs
        : (validHandshake ?? DEFAULT_MOUNT_LOAD_TIMEOUT_MS);
    this.handshakeRetryIntervalMs =
      options.handshakeRetryIntervalMs !== undefined &&
      Number.isFinite(options.handshakeRetryIntervalMs) &&
      options.handshakeRetryIntervalMs >= 0
        ? options.handshakeRetryIntervalMs
        : DEFAULT_HANDSHAKE_RETRY_MS;
    this.cue = autoPlay ? 'complete' : 'waiting';
  }

  get initialEmbedUrl(): string {
    return this.embedUrl;
  }

  private clearHandshakeTimers(): void {
    if (this.handshakeTimeout !== null) {
      clearTimeout(this.handshakeTimeout);
      this.handshakeTimeout = null;
    }
    if (this.handshakeRetryTimer !== null) {
      clearInterval(this.handshakeRetryTimer);
      this.handshakeRetryTimer = null;
    }
  }

  private handleHandshakeTimeout(): void {
    this.clearHandshakeTimers();
    if (this.closed || this.ready || this.playback.state === 'failed') {
      return;
    }
    this.failedByTimeout = true;
    this.emit({ ...this.playback, state: 'failed' });
  }

  private armTimeout(delayMs: number): void {
    if (this.closed || this.ready || this.handshakeTimeout !== null) {
      return;
    }
    this.handshakeTimeout = setTimeout(() => {
      this.handshakeTimeout = null;
      this.handleHandshakeTimeout();
    }, delayMs);
  }

  private armHandshakeRetry(): void {
    if (this.closed || this.ready || this.handshakeRetryTimer !== null) {
      return;
    }
    if (
      this.handshakeRetryIntervalMs <= 0 ||
      this.handshakeRetryIntervalMs >= this.handshakeTimeoutMs
    ) {
      return;
    }
    this.handshakeRetryTimer = setInterval(() => {
      if (this.closed || this.ready) {
        this.clearHandshakeTimers();
        return;
      }
      this.postListening();
    }, this.handshakeRetryIntervalMs);
  }

  private postListening(): boolean {
    if (this.closed || this.ready || this.iframeElement === null) {
      return false;
    }
    const win = this.iframeElement.contentWindow;
    if (win === null) {
      this.handleFrameError();
      return false;
    }
    try {
      win.postMessage(
        JSON.stringify({ event: 'listening', id: this.playerId, channel: 'widget' }),
        this.host,
      );
      return true;
    } catch {
      this.handleFrameError();
      return false;
    }
  }

  attachIframe(iframe: HTMLIFrameElement | null): void {
    if (iframe === this.iframeElement) return;
    this.iframeElement = iframe;
    if (iframe === null) {
      this.ready = false;
      this.clearHandshakeTimers();
    } else if (!this.closed && !this.ready && this.playback.state !== 'failed') {
      this.armTimeout(this.mountLoadTimeoutMs);
    }
  }

  private markReady(emitRecovery = false): void {
    this.clearHandshakeTimers();
    const wasFailedByTimeout = this.failedByTimeout && this.playback.state === 'failed';
    this.failedByTimeout = false;
    const becameReady = !this.ready;
    this.ready = true;
    if (emitRecovery && wasFailedByTimeout) {
      this.emit({ ...this.playback, state: 'waiting' });
    }
    if (!becameReady) return;
    if (this.pendingVideoId !== null) {
      const nextVideo = this.pendingVideoId;
      this.pendingVideoId = null;
      this.postCommand('loadVideoById', [nextVideo]);
    }
    if (this.pendingRate !== null) {
      const rate = this.pendingRate;
      this.pendingRate = null;
      this.postCommand('setPlaybackRate', [rate]);
    }
  }

  handleMessage(event: MessageEvent): void {
    if (this.closed) return;
    if (
      this.iframeElement === null ||
      this.iframeElement.contentWindow === null ||
      event.source !== this.iframeElement.contentWindow
    ) {
      return;
    }
    if (event.origin === 'null') {
      this.handleFrameError();
      return;
    }
    if (event.origin !== this.host) return;
    let parsed: unknown;
    if (typeof event.data === 'string') {
      try {
        parsed = JSON.parse(event.data);
      } catch {
        return;
      }
    } else {
      parsed = event.data;
    }
    if (!isRecord(parsed)) return;

    const eventName = readString(parsed['event']);
    if (eventName === 'onReady') {
      this.markReady(true);
      return;
    }
    if (eventName === 'onError') {
      this.handleFrameError();
      return;
    }
    if (eventName === 'onStateChange') {
      const code = readFiniteNumber(parsed['info']);
      if (code === undefined) return;
      this.markReady(false);
      this.applyPlayerStateCode(code);
      return;
    }
    if (eventName === 'infoDelivery' || eventName === 'initialDelivery') {
      const info = parsed['info'];
      if (!isRecord(info)) return;
      const hasPlayerState = readFiniteNumber(info['playerState']) !== undefined;
      this.markReady(!hasPlayerState);
      this.applyInfoDelivery(info);
    }
  }

  private applyPlayerStateCode(code: number): void {
    const nextState = mapYouTubeStateCode(code);
    if (nextState !== 'waiting') {
      this.cue = 'complete';
    } else if (code === 5) {
      const start = this.cue === 'playRequested';
      this.cue = 'complete';
      if (start) {
        this.postCommand('playVideo');
      }
    }
    this.emit({ ...this.playback, state: nextState });
  }

  private applyInfoDelivery(info: Readonly<Record<string, unknown>>): void {
    const time = readFiniteNumber(info['currentTime']);
    if (time !== undefined && time >= 0) {
      this.currentTimeSeconds = time;
    }
    let next = this.playback;
    let changed = false;

    const rate = readFiniteNumber(info['playbackRate']);
    if (rate !== undefined && rate > 0 && rate !== next.rate) {
      next = { ...next, rate };
      changed = true;
    }

    const durationSec = readFiniteNumber(info['duration']);
    if (durationSec !== undefined && durationSec >= 0) {
      const durationMs = Math.round(durationSec * 1000);
      if (durationMs !== next.durationMs) {
        next = { ...next, durationMs };
        changed = true;
      }
    }

    const videoData = info['videoData'];
    if (isRecord(videoData)) {
      const title = readString(videoData['title']);
      const author = readString(videoData['author']);
      if ((title !== undefined && title !== next.title) || (author !== undefined && author !== next.author)) {
        next = {
          ...next,
          title: title ?? next.title,
          author: author ?? next.author,
        };
        changed = true;
      }
    }

    const playerState = readFiniteNumber(info['playerState']);
    if (playerState !== undefined) {
      const mapped = mapYouTubeStateCode(playerState);
      if (mapped !== 'waiting') {
        this.cue = 'complete';
      } else if (playerState === 5) {
        const start = this.cue === 'playRequested';
        this.cue = 'complete';
        if (start) {
          this.postCommand('playVideo');
        }
      }
      if (mapped !== next.state) {
        next = { ...next, state: mapped };
        changed = true;
      }
    }

    if (changed) {
      this.emit(next);
    }
  }

  private emit(next: VideoPlayback): void {
    this.playback = next;
    for (const listener of [...this.listeners]) {
      listener(next);
    }
  }

  sendListeningHandshake(): void {
    if (this.closed || this.iframeElement === null) {
      return;
    }
    this.clearHandshakeTimers();
    this.ready = false;
    if (!this.postListening()) return;
    this.armTimeout(this.handshakeTimeoutMs);
    this.armHandshakeRetry();
  }

  postCommand(func: string, args: readonly unknown[] = []): void {
    const win = this.iframeElement?.contentWindow;
    if (win === null || win === undefined) return;
    try {
      win.postMessage(
        JSON.stringify({ event: 'command', func, args, id: this.playerId, channel: 'widget' }),
        this.host,
      );
    } catch {
      this.handleFrameError();
    }
  }

  handleFrameError(): void {
    this.clearHandshakeTimers();
    this.failedByTimeout = false;
    if (this.closed) return;
    this.cue = 'complete';
    if (this.playback.state === 'failed') return;
    this.emit({ ...this.playback, state: 'failed' });
  }

  currentSeconds(): Promise<number> {
    return Promise.resolve(this.currentTimeSeconds);
  }

  play(): Promise<void> {
    if (this.closed) return Promise.resolve();
    if (this.cue !== 'complete') {
      this.cue = 'playRequested';
      return Promise.resolve();
    }
    this.postCommand('playVideo');
    return Promise.resolve();
  }

  pause(): Promise<void> {
    if (this.closed) return Promise.resolve();
    if (this.cue !== 'complete') {
      this.cue = 'waiting';
      return Promise.resolve();
    }
    this.postCommand('pauseVideo');
    return Promise.resolve();
  }

  seekTo(seconds: number): Promise<void> {
    if (this.closed) return Promise.resolve();
    const clamped = Math.max(0, seconds);
    this.currentTimeSeconds = clamped;
    this.postCommand('seekTo', [clamped, true]);
    return Promise.resolve();
  }

  setRate(rate: number): Promise<void> {
    if (this.closed) return Promise.resolve();
    this.emit({ ...this.playback, rate });
    if (!this.ready || this.iframeElement === null) {
      this.pendingRate = rate;
      return Promise.resolve();
    }
    this.pendingRate = null;
    this.postCommand('setPlaybackRate', [rate]);
    return Promise.resolve();
  }

  loadVideo(videoId: string): Promise<void> {
    if (this.closed) return Promise.resolve();
    this.cue = 'complete';
    this.currentTimeSeconds = 0;
    this.failedByTimeout = false;
    const preservedRate = this.playback.rate;
    this.emit({ ...DEFAULT_VIDEO_PLAYBACK, rate: preservedRate });
    if (preservedRate !== 1) {
      this.pendingRate = preservedRate;
    }
    if (!this.ready || this.iframeElement === null) {
      this.pendingVideoId = videoId;
      return Promise.resolve();
    }
    this.pendingVideoId = null;
    this.postCommand('loadVideoById', [videoId]);
    if (this.pendingRate !== null) {
      const rate = this.pendingRate;
      this.pendingRate = null;
      this.postCommand('setPlaybackRate', [rate]);
    }
    return Promise.resolve();
  }

  view(props: VideoPlayerViewProps): ReactNode {
    const minSide = Math.max(200, props.minSidePx ?? 200);
    return createElement(WebYouTubeFrame, {
      key: this.playerId,
      port: this,
      src: this.initialEmbedUrl,
      aspectRatio: props.aspectRatio,
      minSidePx: minSide,
    });
  }

  close(): Promise<void> {
    if (this.closed) return Promise.resolve();
    this.closed = true;
    this.clearHandshakeTimers();
    this.failedByTimeout = false;
    this.ready = false;
    this.pendingRate = null;
    this.pendingVideoId = null;
    this.iframeElement = null;
    this.listeners.clear();
    return Promise.resolve();
  }
}

function WebYouTubeFrame({
  port,
  src,
  aspectRatio,
  minSidePx,
}: {
  readonly port: WebYouTubePort;
  readonly src: string;
  readonly aspectRatio: number;
  readonly minSidePx: number;
}) {
  const frameRef = useRef<HTMLIFrameElement | null>(null);

  useEffect(() => {
    port.attachIframe(frameRef.current);
    const onMessage = (event: MessageEvent): void => {
      port.handleMessage(event);
    };
    window.addEventListener('message', onMessage);
    return () => {
      window.removeEventListener('message', onMessage);
      port.attachIframe(null);
    };
  }, [port]);

  return createElement('iframe', {
    ref: frameRef,
    src,
    title: 'YouTube video player',
    'data-testid': 'video-web-iframe',
    className: 'coqui-video-iframe',
    referrerPolicy: 'strict-origin-when-cross-origin',
    allow: 'accelerometer; autoplay; encrypted-media; gyroscope; picture-in-picture; fullscreen',
    sandbox: 'allow-scripts allow-same-origin allow-presentation allow-popups',
    allowFullScreen: true,
    onLoad: () => {
      port.attachIframe(frameRef.current);
      port.sendListeningHandshake();
    },
    onError: () => {
      port.handleFrameError();
    },
    style: {
      width: '100%',
      minWidth: `${String(minSidePx)}px`,
      minHeight: `${String(minSidePx)}px`,
      aspectRatio: String(aspectRatio),
      border: 0,
      display: 'block',
    },
  });
}
