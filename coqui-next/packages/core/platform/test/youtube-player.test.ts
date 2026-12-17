import type { PluginListenerHandle } from '@capacitor/core';
import { describe, expect, it } from 'vitest';
import {
  COQUI_YOUTUBE_APP_ORIGIN,
  createNativeYouTubePlayerBridge,
  isYouTubeVideoId,
  validateYouTubeAppOrigin,
  validateYouTubeEmbedUrl,
  type IsolatedYouTubePlayerBridge,
  type NativeYouTubePlayerPlugin,
  type YouTubePlayerMountOptions,
} from '../src/index';

const VIDEO = 'dQw4w9WgXcQ';
const NOCOOKIE = 'https://www.youtube-nocookie.com';
const STANDARD = 'https://www.youtube.com';
const QUERY =
  'enablejsapi=1&controls=1&cc_load_policy=1&cc_lang_pref=es&playsinline=1&rel=0' +
  `&origin=${encodeURIComponent(COQUI_YOUTUBE_APP_ORIGIN)}` +
  `&widget_referrer=${encodeURIComponent(COQUI_YOUTUBE_APP_ORIGIN)}`;

function mountOptions(over: Record<string, unknown> = {}): YouTubePlayerMountOptions {
  return {
    playerId: 'coqui-yt-native-1',
    videoId: VIDEO,
    embedUrl: `${NOCOOKIE}/embed/${VIDEO}?${QUERY}`,
    host: NOCOOKIE,
    appOrigin: COQUI_YOUTUBE_APP_ORIGIN,
    referer: `${COQUI_YOUTUBE_APP_ORIGIN}/`,
    captionLanguage: 'es',
    autoPlay: false,
    showControls: true,
    enableCaption: true,
    bridgeFree: true,
    allowCapacitorBridge: false,
    allowMicrophone: false,
    allowCamera: false,
    bounds: { x: 10, y: 20, width: 320, height: 180, devicePixelRatio: 2 },
    ...over,
  };
}

class FakePlugin implements NativeYouTubePlayerPlugin {
  readonly calls: [string, unknown][] = [];
  seconds = 12.5;
  readonly listeners: { name: string; fn: (event: never) => void; removed: boolean }[] = [];
  registration: 'ok' | 'reject' | 'later' = 'ok';
  private resolveRegistration: (() => void) | null = null;

  private record(name: string, options?: unknown): Promise<void> {
    this.calls.push([name, options]);
    return Promise.resolve();
  }
  mount(options: YouTubePlayerMountOptions): Promise<void> {
    return this.record('mount', options);
  }
  updateBounds(options: Parameters<NativeYouTubePlayerPlugin['updateBounds']>[0]): Promise<void> {
    return this.record('updateBounds', options);
  }
  play(options: { playerId: string }): Promise<void> {
    return this.record('play', options);
  }
  pause(options: { playerId: string }): Promise<void> {
    return this.record('pause', options);
  }
  seekTo(options: { playerId: string; seconds: number }): Promise<void> {
    return this.record('seekTo', options);
  }
  setRate(options: { playerId: string; rate: number }): Promise<void> {
    return this.record('setRate', options);
  }
  loadVideo(options: { playerId: string; videoId: string; embedUrl: string }): Promise<void> {
    return this.record('loadVideo', options);
  }
  getCurrentTime(options: { playerId: string }): Promise<{ readonly seconds: number }> {
    this.calls.push(['getCurrentTime', options]);
    return Promise.resolve({ seconds: this.seconds });
  }
  destroy(options: { playerId: string }): Promise<void> {
    return this.record('destroy', options);
  }
  destroyAll(): Promise<void> {
    return this.record('destroyAll');
  }
  addListener(eventName: string, listener: (event: never) => void): Promise<PluginListenerHandle> {
    const entry = { name: eventName, fn: listener, removed: false };
    this.listeners.push(entry);
    const handle: PluginListenerHandle = {
      remove: () => {
        entry.removed = true;
        return Promise.resolve();
      },
    };
    if (this.registration === 'reject') return Promise.reject(new Error('not implemented on web'));
    if (this.registration === 'later') {
      return new Promise((resolve) => {
        this.resolveRegistration = () => {
          resolve(handle);
        };
      });
    }
    return Promise.resolve(handle);
  }
  finishRegistration(): void {
    this.resolveRegistration?.();
  }
}

function setup(): { plugin: FakePlugin; bridge: IsolatedYouTubePlayerBridge } {
  const plugin = new FakePlugin();
  const bridge = createNativeYouTubePlayerBridge(plugin, {
    isNativePlatform: () => true,
    isPluginAvailable: () => true,
  });
  return { plugin, bridge };
}

describe('isAvailable', () => {
  const make = (native: boolean, present: boolean): boolean =>
    createNativeYouTubePlayerBridge(new FakePlugin(), {
      isNativePlatform: () => native,
      isPluginAvailable: (name) => present && name === 'CoquiYouTubePlayer',
    }).isAvailable();

  it('is true only on a phone that has the plugin', () => {
    expect(make(false, false)).toBe(false);
    expect(make(false, true)).toBe(false);
    expect(make(true, false)).toBe(false);
    expect(make(true, true)).toBe(true);
  });
});

describe('mount', () => {
  it('sends exactly the known fields', async () => {
    const { plugin, bridge } = setup();
    const options = mountOptions();
    await bridge.mount({ ...options, extra: 'x' } as YouTubePlayerMountOptions);
    expect(plugin.calls).toHaveLength(1);
    const sent = plugin.calls[0]?.[1] as Record<string, unknown>;
    expect(sent).toEqual({ ...options, embedUrl: new URL(options.embedUrl).toString() });
    expect(Object.keys(sent).sort()).toEqual(Object.keys(options).sort());
    expect(sent['extra']).toBeUndefined();
    expect(sent).not.toBe(options);
  });

  it.each([
    ['bridgeFree', false],
    ['allowCapacitorBridge', true],
    ['allowMicrophone', true],
    ['allowCamera', true],
    ['showControls', false],
    ['enableCaption', false],
  ])('rejects %s = %s', async (flag, value) => {
    const { plugin, bridge } = setup();
    await expect(bridge.mount(mountOptions({ [flag]: value }))).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each([
    'capacitor://localhost',
    'ionic://localhost',
    'file:///x',
    'http://dev.salimocasio.coqui',
    'https://localhost',
    'https://127.0.0.1',
    'https://[::1]',
    'https://user:pw@dev.salimocasio.coqui',
    'https://dev.salimocasio.coqui/x',
    'https://dev.salimocasio.coqui?q=1',
    'https://dev.salimocasio.coqui#f',
    'https://coqui',
    'https://app.local',
    'https://localhost.',
    'https://dev.salimocasio.coqui.',
  ])('rejects the app origin %s', async (origin) => {
    const { plugin, bridge } = setup();
    await expect(
      bridge.mount(mountOptions({ appOrigin: origin, referer: `${origin}/` })),
    ).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
    expect(() => validateYouTubeAppOrigin(origin)).toThrow(TypeError);
  });

  it('accepts the app origin', () => {
    expect(validateYouTubeAppOrigin(COQUI_YOUTUBE_APP_ORIGIN)).toBe(COQUI_YOUTUBE_APP_ORIGIN);
  });

  it.each([
    COQUI_YOUTUBE_APP_ORIGIN,
    `${COQUI_YOUTUBE_APP_ORIGIN}/x`,
    'https://other.example/',
    '',
  ])('rejects the referer %j', async (referer) => {
    const { plugin, bridge } = setup();
    await expect(bridge.mount(mountOptions({ referer }))).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each([
    `http://www.youtube-nocookie.com/embed/${VIDEO}`,
    `https://www.youtube-nocookie.com.evil.com/embed/${VIDEO}`,
    `https://www.youtube-nocookie.com:8443/embed/${VIDEO}`,
    `https://user:pw@www.youtube-nocookie.com/embed/${VIDEO}`,
    `https://www.youtube-nocookie.com/embed/AAAAAAAAAAA`,
    `https://www.youtube-nocookie.com/embed/${VIDEO}/extra`,
    `https://www.youtube-nocookie.com/embed/${VIDEO}#x`,
    `https://www.youtube-nocookie.com/watch?v=${VIDEO}`,
    `https://m.youtube.com/embed/${VIDEO}`,
    'javascript:alert(1)',
    'not a url',
  ])('rejects the embed URL %s', async (embedUrl) => {
    const { plugin, bridge } = setup();
    await expect(bridge.mount(mountOptions({ embedUrl }))).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  const BAD_API = [
    '?controls=0&enablejsapi=0&origin=https://example.org',
    '?enablejsapi=1&controls=1&controls=0',
    '?enablejsapi=1&controls=0&controls=1',
    '?enablejsapi=1&enablejsapi=1&controls=1',
    '?enablejsapi=1',
    '?controls=1',
    '',
  ];
  const BAD_ORIGIN = [
    `?${QUERY}&origin=https%3A%2F%2Fexample.org`,
    `?${QUERY}&origin=${encodeURIComponent(COQUI_YOUTUBE_APP_ORIGIN)}`,
    `?${QUERY}&widget_referrer=https%3A%2F%2Fexample.org`,
    `?${QUERY}&widget_referrer=${encodeURIComponent(COQUI_YOUTUBE_APP_ORIGIN)}&widget_referrer=x`,
  ];

  it.each([...BAD_API, ...BAD_ORIGIN])('mount rejects the embed query %j', async (query) => {
    const { plugin, bridge } = setup();
    const embedUrl = `${NOCOOKIE}/embed/${VIDEO}${query}`;
    await expect(bridge.mount(mountOptions({ embedUrl }))).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each(BAD_API)('loadVideo rejects the embed query %j', async (query) => {
    const { plugin, bridge } = setup();
    const embedUrl = `${NOCOOKIE}/embed/${VIDEO}${query}`;
    await expect(bridge.loadVideo({ playerId: 'p1', videoId: VIDEO, embedUrl })).rejects.toThrow(
      TypeError,
    );
    expect(plugin.calls).toEqual([]);
  });

  it('accepts both embed hosts with the feature query', async () => {
    const { plugin, bridge } = setup();
    await bridge.mount(
      mountOptions({ host: STANDARD, embedUrl: `${STANDARD}/embed/${VIDEO}?${QUERY}&autoplay=1` }),
    );
    await bridge.mount(mountOptions());
    expect(plugin.calls.map(([name]) => name)).toEqual(['mount', 'mount']);
  });

  it('rejects an unlisted host', async () => {
    const { plugin, bridge } = setup();
    await expect(
      bridge.mount(
        mountOptions({ host: 'https://m.youtube.com', embedUrl: `https://m.youtube.com/embed/${VIDEO}` }),
      ),
    ).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each([
    ['playerId', 'has space'],
    ['playerId', ''],
    ['playerId', 'x'.repeat(65)],
    ['videoId', 'short'],
    ['captionLanguage', 'e'],
    ['captionLanguage', 'es;alert(1)'],
    ['autoPlay', 'yes'],
  ])('rejects %s = %j', async (field, value) => {
    const { plugin, bridge } = setup();
    await expect(bridge.mount(mountOptions({ [field]: value }))).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each(['', 'es', 'es-PR', 'spa'])('accepts the caption language %j', async (captionLanguage) => {
    const { plugin, bridge } = setup();
    await bridge.mount(mountOptions({ captionLanguage }));
    expect(plugin.calls).toHaveLength(1);
  });

  it.each([
    { x: Number.NaN },
    { y: Number.POSITIVE_INFINITY },
    { width: 0 },
    { height: -1 },
    { width: Number.NaN },
    { devicePixelRatio: 0 },
    { devicePixelRatio: 8.5 },
    { devicePixelRatio: Number.NaN },
  ])('rejects the bounds %j', async (change) => {
    const { plugin, bridge } = setup();
    const bounds = { x: 0, y: 0, width: 100, height: 100, devicePixelRatio: 2, ...change };
    await expect(bridge.mount(mountOptions({ bounds }))).rejects.toThrow(TypeError);
    await expect(bridge.updateBounds({ playerId: 'p1', bounds })).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });
});

describe('commands', () => {
  it('passes valid commands through', async () => {
    const { plugin, bridge } = setup();
    await bridge.play({ playerId: 'p1' });
    await bridge.pause({ playerId: 'p1' });
    await bridge.seekTo({ playerId: 'p1', seconds: 0 });
    await bridge.seekTo({ playerId: 'p1', seconds: 61.5 });
    await bridge.setRate({ playerId: 'p1', rate: 0.25 });
    await bridge.setRate({ playerId: 'p1', rate: 2 });
    await bridge.updateBounds({
      playerId: 'p1',
      bounds: { x: 0, y: 0, width: 10, height: 10, devicePixelRatio: 3 },
    });
    await bridge.loadVideo({
      playerId: 'p1',
      videoId: VIDEO,
      embedUrl: `${STANDARD}/embed/${VIDEO}?${QUERY}`,
    });
    await bridge.destroy({ playerId: 'p1' });
    await bridge.destroyAll();
    expect(plugin.calls.map(([name]) => name)).toEqual([
      'play',
      'pause',
      'seekTo',
      'seekTo',
      'setRate',
      'setRate',
      'updateBounds',
      'loadVideo',
      'destroy',
      'destroyAll',
    ]);
  });

  it.each([-1, Number.NaN, Number.POSITIVE_INFINITY])('rejects seekTo %s', async (seconds) => {
    const { plugin, bridge } = setup();
    await expect(bridge.seekTo({ playerId: 'p1', seconds })).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each([0.24, 2.01, 0, Number.NaN, Number.POSITIVE_INFINITY])('rejects setRate %s', async (rate) => {
    const { plugin, bridge } = setup();
    await expect(bridge.setRate({ playerId: 'p1', rate })).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it('validates the player id everywhere', async () => {
    const { plugin, bridge } = setup();
    const playerId = 'bad id';
    await expect(bridge.play({ playerId })).rejects.toThrow(TypeError);
    await expect(bridge.pause({ playerId })).rejects.toThrow(TypeError);
    await expect(bridge.destroy({ playerId })).rejects.toThrow(TypeError);
    await expect(bridge.getCurrentTime({ playerId })).rejects.toThrow(TypeError);
    expect(plugin.calls).toEqual([]);
  });

  it.each([
    [`https://www.youtube.com.evil.com/embed/${VIDEO}`],
    [`https://m.youtube.com/embed/${VIDEO}`],
    [`http://www.youtube.com/embed/${VIDEO}`],
    [`${STANDARD}/embed/AAAAAAAAAAA`],
    ['javascript:alert(1)'],
  ])('rejects loadVideo with %s', async (embedUrl) => {
    const { plugin, bridge } = setup();
    await expect(bridge.loadVideo({ playerId: 'p1', videoId: VIDEO, embedUrl })).rejects.toThrow(
      TypeError,
    );
    expect(plugin.calls).toEqual([]);
  });

  it('rejects loadVideo with a bad video id', async () => {
    const { bridge } = setup();
    await expect(
      bridge.loadVideo({ playerId: 'p1', videoId: 'x', embedUrl: `${STANDARD}/embed/x` }),
    ).rejects.toThrow(TypeError);
  });

  it.each([
    [12.5, 12.5],
    [0, 0],
    [-3, 0],
    [Number.NaN, 0],
    [Number.POSITIVE_INFINITY, 0],
  ])('getCurrentTime maps %s to %s', async (seconds, expected) => {
    const { plugin, bridge } = setup();
    plugin.seconds = seconds;
    await expect(bridge.getCurrentTime({ playerId: 'p1' })).resolves.toBe(expected);
  });
});

describe('listeners', () => {
  it('forwards the payloads intact, also non-fatal web resource errors', () => {
    const { plugin, bridge } = setup();
    const seen: unknown[] = [];
    bridge.addListener('stateChange', (event) => seen.push(event));
    bridge.addListener('metadata', (event) => seen.push(event));
    bridge.addListener('error', (event) => seen.push(event));
    bridge.addListener('webResourceError', (event) => seen.push(event));
    expect(plugin.listeners.map((l) => l.name)).toEqual([
      'stateChange',
      'metadata',
      'error',
      'webResourceError',
    ]);
    const events = [
      { playerId: 'p1', stateCode: 1, rate: 1.5 },
      { playerId: 'p1', title: 't', author: 'a', durationMs: 5000 },
      { playerId: 'p1', code: 150, message: 'm' },
      { playerId: 'p1', isForMainFrame: false, description: 'ads' },
      { playerId: 'p1', isForMainFrame: true, description: 'page' },
    ];
    plugin.listeners[0]?.fn(events[0] as never);
    plugin.listeners[1]?.fn(events[1] as never);
    plugin.listeners[2]?.fn(events[2] as never);
    plugin.listeners[3]?.fn(events[3] as never);
    plugin.listeners[3]?.fn(events[4] as never);
    expect(seen).toEqual(events);
  });

  it('removes the native listener', async () => {
    const { plugin, bridge } = setup();
    const handle = bridge.addListener('error', () => undefined);
    await Promise.resolve();
    handle.remove();
    expect(plugin.listeners[0]?.removed).toBe(true);
  });

  it('removes a listener removed before its registration resolved', async () => {
    const { plugin, bridge } = setup();
    plugin.registration = 'later';
    const handle = bridge.addListener('stateChange', () => undefined);
    handle.remove();
    expect(plugin.listeners[0]?.removed).toBe(false);
    plugin.finishRegistration();
    await Promise.resolve();
    await Promise.resolve();
    expect(plugin.listeners[0]?.removed).toBe(true);
  });

  it('swallows a rejected registration', async () => {
    const { plugin, bridge } = setup();
    plugin.registration = 'reject';
    const handle = bridge.addListener('error', () => undefined);
    await Promise.resolve();
    expect(() => {
      handle.remove();
    }).not.toThrow();
  });

  it('swallows a plugin that throws while registering', () => {
    const plugin = new FakePlugin();
    plugin.addListener = () => {
      throw new Error('no plugin');
    };
    const bridge = createNativeYouTubePlayerBridge(plugin, {
      isNativePlatform: () => false,
      isPluginAvailable: () => false,
    });
    expect(() => {
      bridge.addListener('error', () => undefined).remove();
    }).not.toThrow();
  });
});

describe('helpers', () => {
  it('isYouTubeVideoId', () => {
    expect(isYouTubeVideoId(VIDEO)).toBe(true);
    expect(isYouTubeVideoId('short')).toBe(false);
    expect(isYouTubeVideoId('has space!!')).toBe(false);
  });

  it('validateYouTubeEmbedUrl returns the normalised URL', () => {
    expect(
      validateYouTubeEmbedUrl(`${NOCOOKIE}/embed/${VIDEO}?a=1`, { videoId: VIDEO, host: NOCOOKIE }),
    ).toBe(`${NOCOOKIE}/embed/${VIDEO}?a=1`);
  });
});
