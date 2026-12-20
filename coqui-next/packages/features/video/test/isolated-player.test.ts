import { act, fireEvent, render, screen } from '@testing-library/react';
import { Fragment, createElement } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  DEFAULT_APP_IDENTITY_ORIGIN,
  DEFAULT_HANDSHAKE_RETRY_MS,
  DEFAULT_HANDSHAKE_TIMEOUT_MS,
  DEFAULT_MOUNT_LOAD_TIMEOUT_MS,
  IsolatedNativeYouTubePort,
  UnavailableNativeYouTubePort,
  VIDEO_WORDING,
  VideoScreen,
  YOUTUBE_NOCOOKIE_HOST,
  YOUTUBE_STANDARD_HOST,
  WebYouTubePort,
  buildYouTubeEmbedUrl,
  createYouTubePlayerPort,
  isFatalWebResourceError,
  resolveWebEmbedOrigin,
  validateAppIdentityOrigin,
  type VideoPlayback,
} from '../src/index.ts';
import { FakeIsolatedYouTubeBridge, createFakeServices } from './helpers/fakes.ts';

describe('player identity & Error 153 prevention', () => {
  it('validates app identity origin strictly and rejects capacitor/http/loopback/IP origins', () => {
    expect(validateAppIdentityOrigin('https://dev.salimocasio.coqui')).toBe(
      DEFAULT_APP_IDENTITY_ORIGIN,
    );
    expect(validateAppIdentityOrigin('https://dev.salimocasio.coqui/')).toBe(
      DEFAULT_APP_IDENTITY_ORIGIN,
    );
    expect(() => validateAppIdentityOrigin('capacitor://localhost')).toThrow(TypeError);
    expect(() => validateAppIdentityOrigin('ionic://localhost')).toThrow(TypeError);
    expect(() => validateAppIdentityOrigin('file://')).toThrow(TypeError);
    expect(() => validateAppIdentityOrigin('http://dev.salimocasio.coqui')).toThrow(TypeError);
    expect(() => validateAppIdentityOrigin('https://localhost')).toThrow(TypeError);
    expect(() => validateAppIdentityOrigin('https://127.0.0.1')).toThrow(TypeError);
    expect(() => validateAppIdentityOrigin('https://dev.salimocasio.coqui/path')).toThrow(
      TypeError,
    );
    expect(() => validateAppIdentityOrigin('https://user@dev.salimocasio.coqui')).toThrow(
      TypeError,
    );
  });

  it('resolves web embed origin with safe fallback', () => {
    expect(resolveWebEmbedOrigin('https://coqui.app')).toBe('https://coqui.app');
    expect(resolveWebEmbedOrigin('http://localhost:5173')).toBe('http://localhost:5173');
    expect(resolveWebEmbedOrigin('capacitor://localhost')).toBe(DEFAULT_APP_IDENTITY_ORIGIN);
    expect(resolveWebEmbedOrigin('null')).toBe(DEFAULT_APP_IDENTITY_ORIGIN);
    expect(resolveWebEmbedOrigin(undefined)).toBe(DEFAULT_APP_IDENTITY_ORIGIN);
  });

  it('builds embed URL preserving native YouTube controls and any-language captions', () => {
    const url = new URL(
      buildYouTubeEmbedUrl({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: DEFAULT_APP_IDENTITY_ORIGIN,
        autoPlay: true,
      }),
    );
    expect(url.origin).toBe(YOUTUBE_NOCOOKIE_HOST);
    expect(url.pathname).toBe('/embed/LtCorVH5ukU');
    expect(url.searchParams.get('enablejsapi')).toBe('1');
    expect(url.searchParams.get('controls')).toBe('1');
    expect(url.searchParams.get('cc_load_policy')).toBe('1');
    expect(url.searchParams.get('cc_lang_pref')).toBe('es');
    expect(url.searchParams.get('playsinline')).toBe('1');
    expect(url.searchParams.get('rel')).toBe('0');
    expect(url.searchParams.get('origin')).toBe(DEFAULT_APP_IDENTITY_ORIGIN);
    expect(url.searchParams.get('widget_referrer')).toBe(DEFAULT_APP_IDENTITY_ORIGIN);
    expect(url.searchParams.get('autoplay')).toBe('1');

    const std = new URL(
      buildYouTubeEmbedUrl({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'ar',
        host: YOUTUBE_STANDARD_HOST,
        origin: 'https://coqui.app',
      }),
    );
    expect(std.origin).toBe(YOUTUBE_STANDARD_HOST);
    expect(std.searchParams.get('cc_lang_pref')).toBe('ar');
    expect(std.searchParams.get('autoplay')).toBeNull();
  });
});

describe('IsolatedNativeYouTubePort', () => {
  it('mounts bridge-free WebView with no mic/camera and verified Referer/appOrigin', async () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    const port = new IsolatedNativeYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      bridge,
      playerId: 'yt-1',
    });

    render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));
    await Promise.resolve();

    expect(screen.getByTestId('video-native-slot')).toBeInTheDocument();
    expect(bridge.mountedOptions).toHaveLength(1);
    const mounted = bridge.mountedOptions[0];
    expect(mounted?.bridgeFree).toBe(true);
    expect(mounted?.allowCapacitorBridge).toBe(false);
    expect(mounted?.allowMicrophone).toBe(false);
    expect(mounted?.allowCamera).toBe(false);
    expect(mounted?.showControls).toBe(true);
    expect(mounted?.enableCaption).toBe(true);
    expect(mounted?.appOrigin).toBe(DEFAULT_APP_IDENTITY_ORIGIN);
    expect(mounted?.referer).toBe(`${DEFAULT_APP_IDENTITY_ORIGIN}/`);
    expect(mounted?.bounds.width).toBeGreaterThanOrEqual(200);
    expect(mounted?.bounds.height).toBeGreaterThanOrEqual(200);

    await port.close();
  });

  it('queues play() before initial cue (preventing Error 2) and distinguishes fatal vs subresource errors', async () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    const port = new IsolatedNativeYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      bridge,
      playerId: 'yt-2',
    });

    const events: VideoPlayback[] = [];
    port.changes.subscribe((pb) => events.push(pb));

    await port.play();
    expect(bridge.commands.filter((c) => c.startsWith('play:'))).toHaveLength(0);

    bridge.emitStateChange({ playerId: 'yt-2', stateCode: 5 });
    expect(bridge.commands).toContain('play:yt-2');

    // Subresource ad/tracker error must NOT fail playback
    expect(isFatalWebResourceError({ isForMainFrame: false })).toBe(false);
    bridge.emitWebResourceError({ playerId: 'yt-2', isForMainFrame: false });
    expect(events.some((e) => e.state === 'failed')).toBe(false);

    // Main-frame resource error MUST fail playback
    expect(isFatalWebResourceError({ isForMainFrame: true })).toBe(true);
    expect(isFatalWebResourceError({})).toBe(true);
    bridge.emitWebResourceError({ playerId: 'yt-2', isForMainFrame: true });
    expect(events.at(-1)?.state).toBe('failed');

    await port.close();
  });

  it('selects native bridge when isNative and bridge.isAvailable(), and fails safely without bridge on native', async () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    expect(
      createYouTubePlayerPort('LtCorVH5ukU', {
        captionLanguage: 'es',
        isNative: true,
        nativeBridge: bridge,
      }),
    ).toBeInstanceOf(IsolatedNativeYouTubePort);

    bridge.available = false;
    const unavailableWhenBridgeDisabled = createYouTubePlayerPort('LtCorVH5ukU', {
      captionLanguage: 'es',
      isNative: true,
      nativeBridge: bridge,
    });
    expect(unavailableWhenBridgeDisabled).toBeInstanceOf(UnavailableNativeYouTubePort);
    expect(unavailableWhenBridgeDisabled).not.toBeInstanceOf(WebYouTubePort);

    const unavailableWithoutBridge = createYouTubePlayerPort('LtCorVH5ukU', {
      captionLanguage: 'es',
      isNative: true,
    });
    expect(unavailableWithoutBridge).toBeInstanceOf(UnavailableNativeYouTubePort);
    expect(unavailableWithoutBridge).not.toBeInstanceOf(WebYouTubePort);

    const events: VideoPlayback[] = [];
    unavailableWithoutBridge.changes.subscribe((pb) => events.push(pb));
    expect(events[0]?.state).toBe('failed');
    expect(await unavailableWithoutBridge.currentSeconds()).toBe(0);

    const { container } = render(
      createElement(Fragment, null, unavailableWithoutBridge.view({ aspectRatio: 16 / 9 })),
    );
    expect(screen.getByTestId('video-native-unavailable')).toBeInTheDocument();
    expect(container.querySelectorAll('iframe')).toHaveLength(0);
    await unavailableWithoutBridge.close();

    expect(
      createYouTubePlayerPort('LtCorVH5ukU', {
        captionLanguage: 'es',
        isNative: false,
        nativeBridge: bridge,
      }),
    ).toBeInstanceOf(WebYouTubePort);
  });

  it('emits failed and resets mounted state when bridge.mount rejects', async () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    let shouldReject = true;
    const originalMount = bridge.mount.bind(bridge);
    bridge.mount = async (opts) => {
      if (shouldReject) {
        throw new Error('Native mount failed');
      }
      await originalMount(opts);
    };

    const port = new IsolatedNativeYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      bridge,
      playerId: 'yt-reject',
    });
    const events: VideoPlayback[] = [];
    port.changes.subscribe((pb) => events.push(pb));

    const bounds = { x: 0, y: 56, width: 390, height: 220, devicePixelRatio: 2 };
    await port.mountAt(bounds);
    expect(events.at(-1)?.state).toBe('failed');
    expect(bridge.updatedBounds).toHaveLength(0);

    // Mounted state was reset so a subsequent mountAt retries mount() rather than updateBounds()
    shouldReject = false;
    await port.mountAt(bounds);
    expect(bridge.mountedOptions).toHaveLength(1);
    expect(bridge.updatedBounds).toHaveLength(0);

    await port.close();
  });

  it('serializes updateBounds behind pending mount and syncs scroll/resize position changes', async () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    let resolveMount: () => void = () => undefined;
    const callOrder: string[] = [];
    bridge.mount = (opts) => {
      bridge.mountedOptions.push(opts);
      callOrder.push(`mount:${String(opts.bounds.x)},${String(opts.bounds.y)}`);
      return new Promise<void>((resolve) => {
        resolveMount = resolve;
      });
    };
    bridge.updateBounds = (opts) => {
      bridge.updatedBounds.push(opts);
      callOrder.push(`updateBounds:${String(opts.bounds.x)},${String(opts.bounds.y)}`);
      return Promise.resolve();
    };

    const port = new IsolatedNativeYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      bridge,
      playerId: 'yt-serial',
    });

    const firstMount = port.mountAt({ x: 0, y: 56, width: 390, height: 220, devicePixelRatio: 2 });
    const pendingResize = port.mountAt({ x: 10, y: 64, width: 400, height: 225, devicePixelRatio: 2 });

    // updateBounds must NOT run while mount is still pending
    expect(callOrder).toEqual(['mount:0,56']);
    expect(bridge.updatedBounds).toHaveLength(0);

    resolveMount();
    await Promise.all([firstMount, pendingResize]);

    expect(callOrder).toEqual(['mount:0,56', 'updateBounds:10,64']);
    await port.close();

    // Now test scroll & resize position tracking + deduplication in NativePlayerSlot
    const slotBridge = new FakeIsolatedYouTubeBridge();
    const slotPort = new IsolatedNativeYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      bridge: slotBridge,
      playerId: 'yt-slot-scroll',
    });

    let currentRect = { left: 0, top: 56, width: 390, height: 220 };
    const { unmount } = render(
      createElement(Fragment, null, slotPort.view({ aspectRatio: 16 / 9 })),
    );
    const slotEl = screen.getByTestId('video-native-slot');
    slotEl.getBoundingClientRect = () => ({
      ...currentRect,
      right: currentRect.left + currentRect.width,
      bottom: currentRect.top + currentRect.height,
      x: currentRect.left,
      y: currentRect.top,
      toJSON: () => ({}),
    });

    // Trigger resize with updated coords
    currentRect = { left: 12, top: 56, width: 390, height: 220 };
    act(() => {
      window.dispatchEvent(new Event('resize'));
    });
    await Promise.resolve();
    expect(slotBridge.updatedBounds.at(-1)?.bounds).toMatchObject({ x: 12, y: 56 });

    // Duplicate event with unchanged rect does NOT send another updateBounds
    const countAfterResize = slotBridge.updatedBounds.length;
    act(() => {
      window.dispatchEvent(new Event('scroll'));
    });
    await Promise.resolve();
    expect(slotBridge.updatedBounds).toHaveLength(countAfterResize);

    // Scroll that moves slot top triggers updateBounds
    currentRect = { left: 12, top: 18, width: 390, height: 220 };
    act(() => {
      window.dispatchEvent(new Event('scroll'));
    });
    await Promise.resolve();
    expect(slotBridge.updatedBounds.at(-1)?.bounds).toMatchObject({ x: 12, y: 18 });

    unmount();
    await slotPort.close();
  });
});

describe('WebYouTubePort', () => {
  it('ignores messages when iframe is unattached and queues setRate until onReady', async () => {
    const port = new WebYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      origin: 'https://coqui.app',
      playerId: 'web-queue',
    });
    const events: VideoPlayback[] = [];
    port.changes.subscribe((pb) => events.push(pb));

    // Message while iframe is NOT attached must be strictly ignored
    window.dispatchEvent(
      new MessageEvent('message', {
        origin: YOUTUBE_NOCOOKIE_HOST,
        data: JSON.stringify({ event: 'onStateChange', info: 1 }),
      }),
    );
    expect(events).toHaveLength(0);

    // Queue setRate before iframe mount / onReady
    await port.setRate(1.25);
    expect(events.at(-1)?.rate).toBe(1.25);

    render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));
    const iframe = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
    const posted: string[] = [];
    const fakeSource = {
      postMessage: vi.fn((msg: string) => {
        posted.push(msg);
      }),
    } as unknown as Window;
    Object.defineProperty(iframe, 'contentWindow', { value: fakeSource, configurable: true });

    // No setPlaybackRate sent before onReady
    expect(posted.some((m) => m.includes('setPlaybackRate'))).toBe(false);

    // Once onReady arrives from the attached iframe window, queued setPlaybackRate is flushed
    window.dispatchEvent(
      new MessageEvent('message', {
        origin: YOUTUBE_NOCOOKIE_HOST,
        source: fakeSource,
        data: JSON.stringify({ event: 'onReady' }),
      }),
    );

    const rateMsg = posted.find((m) => m.includes('setPlaybackRate'));
    expect(rateMsg).toBeDefined();
    expect(JSON.parse(rateMsg ?? '{}')).toMatchObject({
      event: 'command',
      func: 'setPlaybackRate',
      args: [1.25],
    });

    await port.close();
  });

  it('renders sandboxed iframe without mic/camera and enforces strict origin + source checks', async () => {
    const port = new WebYouTubePort({
      videoId: 'LtCorVH5ukU',
      captionLanguage: 'es',
      origin: 'https://coqui.app',
      playerId: 'web-1',
    });

    const events: VideoPlayback[] = [];
    port.changes.subscribe((pb) => events.push(pb));

    render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));
    const iframe = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
    expect(iframe.getAttribute('sandbox')).toBe(
      'allow-scripts allow-same-origin allow-presentation allow-popups',
    );
    expect(iframe.getAttribute('allow')).not.toContain('microphone');
    expect(iframe.getAttribute('allow')).not.toContain('camera');
    expect(iframe.getAttribute('referrerpolicy')).toBe('strict-origin-when-cross-origin');

    // Wrong origin is ignored
    window.dispatchEvent(
      new MessageEvent('message', {
        origin: 'https://evil.example',
        data: JSON.stringify({ event: 'onStateChange', info: 1 }),
      }),
    );
    expect(events).toHaveLength(0);

    // Wrong source is ignored even with matching origin when contentWindow exists
    const fakeSource = {} as Window;
    Object.defineProperty(iframe, 'contentWindow', { value: fakeSource, configurable: true });
    window.dispatchEvent(
      new MessageEvent('message', {
        origin: YOUTUBE_NOCOOKIE_HOST,
        source: window,
        data: JSON.stringify({ event: 'onStateChange', info: 1 }),
      }),
    );
    expect(events).toHaveLength(0);

    // Matching origin and source updates state and metadata
    window.dispatchEvent(
      new MessageEvent('message', {
        origin: YOUTUBE_NOCOOKIE_HOST,
        source: fakeSource,
        data: JSON.stringify({
          event: 'infoDelivery',
          info: {
            currentTime: 42.5,
            playbackRate: 1.25,
            duration: 120,
            playerState: 1,
            videoData: { title: 'Buena Gente', author: 'Spanish Playground' },
          },
        }),
      }),
    );

    expect(await port.currentSeconds()).toBe(42.5);
    expect(events.at(-1)).toEqual({
      state: 'playing',
      rate: 1.25,
      title: 'Buena Gente',
      author: 'Spanish Playground',
      durationMs: 120_000,
    });

    // Error event marks failed
    window.dispatchEvent(
      new MessageEvent('message', {
        origin: YOUTUBE_NOCOOKIE_HOST,
        source: fakeSource,
        data: JSON.stringify({ event: 'onError', info: 153 }),
      }),
    );
    expect(events.at(-1)?.state).toBe('failed');

    await port.close();
  });

  describe('handshake timeout and postMessage failure fallback', () => {
    afterEach(() => {
      vi.useRealTimers();
    });

    it('transitions to failed on mount load timeout when onLoad never fires', async () => {
      vi.useFakeTimers();
      const port = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-no-onload',
      });
      const events: VideoPlayback[] = [];
      port.changes.subscribe((pb) => events.push(pb));

      render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));

      act(() => {
        vi.advanceTimersByTime(DEFAULT_MOUNT_LOAD_TIMEOUT_MS - 1);
      });
      expect(events).toHaveLength(0);

      act(() => {
        vi.advanceTimersByTime(1);
      });
      expect(events.at(-1)?.state).toBe('failed');

      await port.close();
    });

    it('retries listening and transitions to failed when onLoad fires on an unreachable iframe', async () => {
      vi.useFakeTimers();
      const port = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-retry-timeout',
      });
      const events: VideoPlayback[] = [];
      port.changes.subscribe((pb) => events.push(pb));

      render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));
      const iframe = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const posted: string[] = [];
      const fakeSource = {
        postMessage: vi.fn((msg: string) => {
          posted.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframe, 'contentWindow', { value: fakeSource, configurable: true });

      fireEvent.load(iframe);
      expect(posted).toHaveLength(1);
      expect(JSON.parse(posted[0] ?? '{}')).toMatchObject({
        event: 'listening',
        id: 'web-retry-timeout',
        channel: 'widget',
      });

      act(() => {
        vi.advanceTimersByTime(DEFAULT_HANDSHAKE_RETRY_MS * 2);
      });
      expect(posted.length).toBeGreaterThanOrEqual(3);
      expect(events.some((e) => e.state === 'failed')).toBe(false);

      act(() => {
        vi.advanceTimersByTime(DEFAULT_HANDSHAKE_TIMEOUT_MS);
      });
      expect(events.at(-1)?.state).toBe('failed');

      // Retries stop after failure
      const countAtFailure = posted.length;
      act(() => {
        vi.advanceTimersByTime(DEFAULT_HANDSHAKE_RETRY_MS * 3);
      });
      expect(posted).toHaveLength(countAtFailure);

      await port.close();
    });

    it('clears handshake timers when onReady or initialDelivery arrives before timeout', async () => {
      vi.useFakeTimers();

      const portOnReady = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-ready-clears',
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 400,
      });
      const eventsA: VideoPlayback[] = [];
      portOnReady.changes.subscribe((pb) => eventsA.push(pb));

      const viewA = render(createElement(Fragment, null, portOnReady.view({ aspectRatio: 16 / 9 })));
      const iframeA = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const postedA: string[] = [];
      const fakeSourceA = {
        postMessage: vi.fn((msg: string) => {
          postedA.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframeA, 'contentWindow', { value: fakeSourceA, configurable: true });
      fireEvent.load(iframeA);

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceA,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      const countAfterReady = postedA.length;

      act(() => {
        vi.advanceTimersByTime(10_000);
      });
      expect(postedA).toHaveLength(countAfterReady);
      expect(eventsA.some((e) => e.state === 'failed')).toBe(false);
      viewA.unmount();
      await portOnReady.close();

      // Also verify initialDelivery clears handshake timers and applies info
      const portInitialDelivery = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-initial-delivery',
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 400,
      });
      const eventsB: VideoPlayback[] = [];
      portInitialDelivery.changes.subscribe((pb) => eventsB.push(pb));

      render(createElement(Fragment, null, portInitialDelivery.view({ aspectRatio: 16 / 9 })));
      const iframeB = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const fakeSourceB = {
        postMessage: vi.fn(),
      } as unknown as Window;
      Object.defineProperty(iframeB, 'contentWindow', { value: fakeSourceB, configurable: true });
      fireEvent.load(iframeB);

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceB,
          data: JSON.stringify({
            event: 'initialDelivery',
            info: {
              playerState: 5,
              videoData: { title: 'Initial Title', author: 'Initial Author' },
            },
          }),
        }),
      );

      expect(eventsB.at(-1)).toMatchObject({
        state: 'waiting',
        title: 'Initial Title',
        author: 'Initial Author',
      });

      act(() => {
        vi.advanceTimersByTime(10_000);
      });
      expect(eventsB.some((e) => e.state === 'failed')).toBe(false);
      await portInitialDelivery.close();
    });

    it('immediately transitions to failed when postMessage throws or attached iframe sends opaque origin', async () => {
      // Case 1: postMessage throws during handshake
      const throwingPort = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-post-throw',
      });
      const throwingEvents: VideoPlayback[] = [];
      throwingPort.changes.subscribe((pb) => throwingEvents.push(pb));

      const viewA = render(createElement(Fragment, null, throwingPort.view({ aspectRatio: 16 / 9 })));
      const iframeA = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const throwingSource = {
        postMessage: vi.fn(() => {
          throw new Error('Blocked postMessage');
        }),
      } as unknown as Window;
      Object.defineProperty(iframeA, 'contentWindow', { value: throwingSource, configurable: true });
      fireEvent.load(iframeA);
      expect(throwingEvents.at(-1)?.state).toBe('failed');
      viewA.unmount();
      await throwingPort.close();

      // Case 2: attached iframe sends message with opaque origin 'null'
      const opaquePort = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-opaque-origin',
      });
      const opaqueEvents: VideoPlayback[] = [];
      opaquePort.changes.subscribe((pb) => opaqueEvents.push(pb));

      render(createElement(Fragment, null, opaquePort.view({ aspectRatio: 16 / 9 })));
      const iframeB = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const fakeSourceB = { postMessage: vi.fn() } as unknown as Window;
      Object.defineProperty(iframeB, 'contentWindow', { value: fakeSourceB, configurable: true });

      // Unrelated source with opaque origin is ignored
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: 'null',
          source: window,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      expect(opaqueEvents).toHaveLength(0);

      // Attached iframe source with opaque origin fails immediately
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: 'null',
          source: fakeSourceB,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      expect(opaqueEvents.at(-1)?.state).toBe('failed');
      await opaquePort.close();
    });

    it('close() and unmount cancel handshake timers cleanly without emitting failed', async () => {
      vi.useFakeTimers();

      const portA = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-close-cancel',
      });
      const eventsA: VideoPlayback[] = [];
      portA.changes.subscribe((pb) => eventsA.push(pb));

      const viewA = render(createElement(Fragment, null, portA.view({ aspectRatio: 16 / 9 })));
      await portA.close();
      act(() => {
        vi.advanceTimersByTime(DEFAULT_MOUNT_LOAD_TIMEOUT_MS * 2);
      });
      expect(eventsA).toHaveLength(0);
      viewA.unmount();

      const portB = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-unmount-cancel',
      });
      const eventsB: VideoPlayback[] = [];
      portB.changes.subscribe((pb) => eventsB.push(pb));

      const viewB = render(createElement(Fragment, null, portB.view({ aspectRatio: 16 / 9 })));
      viewB.unmount();
      act(() => {
        vi.advanceTimersByTime(DEFAULT_MOUNT_LOAD_TIMEOUT_MS * 2);
      });
      expect(eventsB).toHaveLength(0);
      await portB.close();
    });

    it('slow load before mount timeout restarts a fresh post-onLoad handshake timeout', async () => {
      vi.useFakeTimers();

      // Case 1: Slow load before mount timeout, then silent after onLoad -> fails after fresh handshakeTimeoutMs
      const silentPort = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-slow-silent',
        mountLoadTimeoutMs: 5_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 500,
      });
      const silentEvents: VideoPlayback[] = [];
      silentPort.changes.subscribe((pb) => silentEvents.push(pb));

      const viewA = render(createElement(Fragment, null, silentPort.view({ aspectRatio: 16 / 9 })));
      const iframeA = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const postedA: string[] = [];
      const fakeSourceA = {
        postMessage: vi.fn((msg: string) => {
          postedA.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframeA, 'contentWindow', { value: fakeSourceA, configurable: true });

      act(() => {
        vi.advanceTimersByTime(4_500);
      });
      expect(silentEvents.some((e) => e.state === 'failed')).toBe(false);

      fireEvent.load(iframeA);
      expect(postedA).toHaveLength(1);

      act(() => {
        vi.advanceTimersByTime(1_999);
      });
      expect(silentEvents.some((e) => e.state === 'failed')).toBe(false);

      act(() => {
        vi.advanceTimersByTime(1);
      });
      expect(silentEvents.at(-1)?.state).toBe('failed');
      const countAtFail = postedA.length;
      act(() => {
        vi.advanceTimersByTime(2_000);
      });
      expect(postedA).toHaveLength(countAtFail);

      viewA.unmount();
      await silentPort.close();

      // Case 2: Slow load before mount timeout, then onReady arrives within fresh handshake window -> succeeds
      const readyPort = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-slow-ready',
        mountLoadTimeoutMs: 5_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 500,
      });
      const readyEvents: VideoPlayback[] = [];
      readyPort.changes.subscribe((pb) => readyEvents.push(pb));

      render(createElement(Fragment, null, readyPort.view({ aspectRatio: 16 / 9 })));
      const iframeB = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const postedB: string[] = [];
      const fakeSourceB = {
        postMessage: vi.fn((msg: string) => {
          postedB.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframeB, 'contentWindow', { value: fakeSourceB, configurable: true });

      act(() => {
        vi.advanceTimersByTime(4_500);
      });
      fireEvent.load(iframeB);

      act(() => {
        vi.advanceTimersByTime(1_500);
      });
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceB,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      const countAfterReady = postedB.length;

      act(() => {
        vi.advanceTimersByTime(10_000);
      });
      expect(readyEvents.some((e) => e.state === 'failed')).toBe(false);
      expect(postedB).toHaveLength(countAfterReady);

      await readyPort.close();
    });

    it('recovers from mount timeout on late onLoad, preserves playRequested, and stops retries if still silent', async () => {
      vi.useFakeTimers();

      // Case 1: Late onLoad recovers, clears failed state, flushes queued playRequested, and clears timers
      const port = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-late-recover',
        mountLoadTimeoutMs: 1_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 500,
      });
      const events: VideoPlayback[] = [];
      port.changes.subscribe((pb) => events.push(pb));

      const viewA = render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));
      const iframe = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const posted: string[] = [];
      const fakeSource = {
        postMessage: vi.fn((msg: string) => {
          posted.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframe, 'contentWindow', { value: fakeSource, configurable: true });

      await port.play();

      act(() => {
        vi.advanceTimersByTime(1_000);
      });
      expect(events.at(-1)?.state).toBe('failed');

      fireEvent.load(iframe);
      expect(posted.some((m) => m.includes('"event":"listening"'))).toBe(true);

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSource,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      expect(events.at(-1)?.state).toBe('waiting');

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSource,
          data: JSON.stringify({ event: 'onStateChange', info: 5 }),
        }),
      );
      expect(posted.some((m) => m.includes('"func":"playVideo"'))).toBe(true);

      const countAfterReady = posted.length;
      act(() => {
        vi.advanceTimersByTime(10_000);
      });
      expect(events.at(-1)?.state).toBe('waiting');
      expect(posted).toHaveLength(countAfterReady);

      viewA.unmount();
      await port.close();

      // Case 2: Late onLoad with no response stops retries after handshakeTimeoutMs
      const silentLatePort = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-late-silent',
        mountLoadTimeoutMs: 1_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 500,
      });
      const silentEvents: VideoPlayback[] = [];
      silentLatePort.changes.subscribe((pb) => silentEvents.push(pb));

      const viewB = render(createElement(Fragment, null, silentLatePort.view({ aspectRatio: 16 / 9 })));
      const iframeB = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const postedB: string[] = [];
      const fakeSourceB = {
        postMessage: vi.fn((msg: string) => {
          postedB.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframeB, 'contentWindow', { value: fakeSourceB, configurable: true });

      act(() => {
        vi.advanceTimersByTime(1_000);
      });
      expect(silentEvents.at(-1)?.state).toBe('failed');

      fireEvent.load(iframeB);
      expect(postedB).toHaveLength(1);

      act(() => {
        vi.advanceTimersByTime(2_000);
      });
      const countAtLateTimeout = postedB.length;
      expect(countAtLateTimeout).toBeGreaterThanOrEqual(4);
      expect(silentEvents.at(-1)?.state).toBe('failed');

      act(() => {
        vi.advanceTimersByTime(2_000);
      });
      expect(postedB).toHaveLength(countAtLateTimeout);

      viewB.unmount();
      await silentLatePort.close();

      // Case 3: VideoScreen clears VideoPlayerFailedBanner on late onLoad + onReady recovery
      const { services } = createFakeServices();
      render(
        createElement(VideoScreen, {
          services,
          videoId: 'LtCorVH5ukU',
          personalUseTranscripts: false,
          player: (videoId, opts) =>
            new WebYouTubePort({
              videoId,
              captionLanguage: opts.captionLanguage,
              autoPlay: opts.autoPlay,
              origin: 'https://coqui.app',
              mountLoadTimeoutMs: 1_000,
              handshakeTimeoutMs: 2_000,
              handshakeRetryIntervalMs: 300,
            }),
        }),
      );

      act(() => {
        vi.advanceTimersByTime(1_000);
      });
      expect(screen.getByTestId('video-player-failed')).toBeInTheDocument();

      const screenIframe = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const screenSource = { postMessage: vi.fn() } as unknown as Window;
      Object.defineProperty(screenIframe, 'contentWindow', { value: screenSource, configurable: true });
      fireEvent.load(screenIframe);

      act(() => {
        window.dispatchEvent(
          new MessageEvent('message', {
            origin: YOUTUBE_NOCOOKIE_HOST,
            source: screenSource,
            data: JSON.stringify({ event: 'onReady' }),
          }),
        );
      });

      expect(screen.queryByTestId('video-player-failed')).not.toBeInTheDocument();
    });

    it('keeps initialEmbedUrl stable across loadVideo() and re-handshakes on subsequent onLoad', async () => {
      vi.useFakeTimers();

      // Case 1: loadVideo keeps initialEmbedUrl and iframe src stable, and subsequent onLoad re-handshakes to ready
      const port = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-playlist-stable',
        mountLoadTimeoutMs: 5_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 400,
      });
      const events: VideoPlayback[] = [];
      port.changes.subscribe((pb) => events.push(pb));

      const initialUrl = port.initialEmbedUrl;
      const view = render(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));
      const iframe = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const posted: string[] = [];
      const fakeSource = {
        postMessage: vi.fn((msg: string) => {
          posted.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframe, 'contentWindow', { value: fakeSource, configurable: true });

      fireEvent.load(iframe);
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSource,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );

      await port.loadVideo('nextVideoId');
      view.rerender(createElement(Fragment, null, port.view({ aspectRatio: 16 / 9 })));

      expect(port.initialEmbedUrl).toBe(initialUrl);
      expect(iframe.getAttribute('src')).toBe(initialUrl);
      expect(
        posted.some((m) => {
          const msg = JSON.parse(m) as { func?: unknown; args?: unknown };
          return msg.func === 'loadVideoById' && Array.isArray(msg.args) && msg.args[0] === 'nextVideoId';
        }),
      ).toBe(true);

      const countBeforeReload = posted.length;
      fireEvent.load(iframe);
      expect(posted.length).toBe(countBeforeReload + 1);
      expect(JSON.parse(posted.at(-1) ?? '{}')).toMatchObject({
        event: 'listening',
        id: 'web-playlist-stable',
        channel: 'widget',
      });

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSource,
          data: JSON.stringify({
            event: 'initialDelivery',
            info: { playerState: 5 },
          }),
        }),
      );
      const countAfterReloadReady = posted.length;

      act(() => {
        vi.advanceTimersByTime(10_000);
      });
      expect(events.some((e) => e.state === 'failed')).toBe(false);
      expect(posted).toHaveLength(countAfterReloadReady);

      view.unmount();
      await port.close();

      // Case 2: Subsequent onLoad that stays silent fails after handshakeTimeoutMs
      const silentReloadPort = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-reload-silent',
        mountLoadTimeoutMs: 5_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 400,
      });
      const reloadEvents: VideoPlayback[] = [];
      silentReloadPort.changes.subscribe((pb) => reloadEvents.push(pb));

      render(createElement(Fragment, null, silentReloadPort.view({ aspectRatio: 16 / 9 })));
      const iframe2 = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const posted2: string[] = [];
      const fakeSource2 = {
        postMessage: vi.fn((msg: string) => {
          posted2.push(msg);
        }),
      } as unknown as Window;
      Object.defineProperty(iframe2, 'contentWindow', { value: fakeSource2, configurable: true });

      fireEvent.load(iframe2);
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSource2,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );

      fireEvent.load(iframe2);
      act(() => {
        vi.advanceTimersByTime(1_999);
      });
      expect(reloadEvents.some((e) => e.state === 'failed')).toBe(false);

      act(() => {
        vi.advanceTimersByTime(1);
      });
      expect(reloadEvents.at(-1)?.state).toBe('failed');

      await silentReloadPort.close();
    });

    it('VideoScreen with WebYouTubePort shows video-player-failed and Open in YouTube on handshake timeout', () => {
      vi.useFakeTimers();
      const { services } = createFakeServices();

      render(
        createElement(VideoScreen, {
          services,
          videoId: 'LtCorVH5ukU',
          personalUseTranscripts: false,
          player: (videoId, opts) =>
            new WebYouTubePort({
              videoId,
              captionLanguage: opts.captionLanguage,
              autoPlay: opts.autoPlay,
              origin: 'https://coqui.app',
              handshakeTimeoutMs: 1_500,
              handshakeRetryIntervalMs: 300,
            }),
        }),
      );

      expect(screen.queryByTestId('video-player-failed')).not.toBeInTheDocument();

      act(() => {
        vi.advanceTimersByTime(1_500);
      });

      expect(screen.getByTestId('video-player-failed')).toBeInTheDocument();
      expect(screen.getByRole('button', { name: VIDEO_WORDING.openInYouTube })).toBeInTheDocument();
    });

    it('never recovers real player errors on subsequent infoDelivery without playerState or onReady', async () => {
      vi.useFakeTimers();

      // Case 1: onReady -> onError (150) -> infoDelivery without playerState + onReady keeps failed
      const portA = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-real-error-sticky',
      });
      const eventsA: VideoPlayback[] = [];
      portA.changes.subscribe((pb) => eventsA.push(pb));

      const viewA = render(createElement(Fragment, null, portA.view({ aspectRatio: 16 / 9 })));
      const iframeA = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const fakeSourceA = { postMessage: vi.fn() } as unknown as Window;
      Object.defineProperty(iframeA, 'contentWindow', { value: fakeSourceA, configurable: true });
      fireEvent.load(iframeA);

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceA,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceA,
          data: JSON.stringify({ event: 'onError', info: 150 }),
        }),
      );
      expect(eventsA.at(-1)?.state).toBe('failed');
      const countAfterErrorA = eventsA.length;

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceA,
          data: JSON.stringify({
            event: 'infoDelivery',
            info: { videoLoadedFraction: 0 },
          }),
        }),
      );
      expect(eventsA).toHaveLength(countAfterErrorA);
      expect(eventsA.at(-1)?.state).toBe('failed');

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceA,
          data: JSON.stringify({ event: 'onReady' }),
        }),
      );
      expect(eventsA).toHaveLength(countAfterErrorA);
      expect(eventsA.at(-1)?.state).toBe('failed');

      viewA.unmount();
      await portA.close();

      // Case 2: mount timeout sets failed, then real onError (150) clears timeout-only flag -> infoDelivery without playerState keeps failed
      const portB = new WebYouTubePort({
        videoId: 'LtCorVH5ukU',
        captionLanguage: 'es',
        origin: 'https://coqui.app',
        playerId: 'web-timeout-then-error',
        mountLoadTimeoutMs: 1_000,
        handshakeTimeoutMs: 2_000,
        handshakeRetryIntervalMs: 500,
      });
      const eventsB: VideoPlayback[] = [];
      portB.changes.subscribe((pb) => eventsB.push(pb));

      const viewB = render(createElement(Fragment, null, portB.view({ aspectRatio: 16 / 9 })));
      const iframeB = screen.getByTestId<HTMLIFrameElement>('video-web-iframe');
      const fakeSourceB = { postMessage: vi.fn() } as unknown as Window;
      Object.defineProperty(iframeB, 'contentWindow', { value: fakeSourceB, configurable: true });

      act(() => {
        vi.advanceTimersByTime(1_000);
      });
      expect(eventsB.at(-1)?.state).toBe('failed');
      const countAtTimeoutB = eventsB.length;

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceB,
          data: JSON.stringify({ event: 'onError', info: 150 }),
        }),
      );
      expect(eventsB.at(-1)?.state).toBe('failed');

      window.dispatchEvent(
        new MessageEvent('message', {
          origin: YOUTUBE_NOCOOKIE_HOST,
          source: fakeSourceB,
          data: JSON.stringify({
            event: 'infoDelivery',
            info: { videoLoadedFraction: 0 },
          }),
        }),
      );
      expect(eventsB).toHaveLength(countAtTimeoutB);
      expect(eventsB.at(-1)?.state).toBe('failed');

      viewB.unmount();
      await portB.close();
    });
  });
});
