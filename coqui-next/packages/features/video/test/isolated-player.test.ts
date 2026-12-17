import { render, screen } from '@testing-library/react';
import { Fragment, createElement } from 'react';
import { describe, expect, it } from 'vitest';
import {
  DEFAULT_APP_IDENTITY_ORIGIN,
  IsolatedNativeYouTubePort,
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
import { FakeIsolatedYouTubeBridge } from './helpers/fakes.ts';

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

  it('selects native bridge only when isNative and bridge.isAvailable() are true', () => {
    const bridge = new FakeIsolatedYouTubeBridge();
    expect(
      createYouTubePlayerPort('LtCorVH5ukU', {
        captionLanguage: 'es',
        isNative: true,
        nativeBridge: bridge,
      }),
    ).toBeInstanceOf(IsolatedNativeYouTubePort);

    bridge.available = false;
    expect(
      createYouTubePlayerPort('LtCorVH5ukU', {
        captionLanguage: 'es',
        isNative: true,
        nativeBridge: bridge,
      }),
    ).toBeInstanceOf(WebYouTubePort);

    expect(
      createYouTubePlayerPort('LtCorVH5ukU', {
        captionLanguage: 'es',
        isNative: false,
        nativeBridge: bridge,
      }),
    ).toBeInstanceOf(WebYouTubePort);
  });
});

describe('WebYouTubePort', () => {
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
});
