import type { WebPageFetcher } from '@coqui/contracts';
import { FakeKeyValueStore } from '@coqui/testing';
import { describe, expect, it, vi } from 'vitest';
import {
  AutoTranscriptException,
  CaptionProxyConfig,
  ElevenLabsScribeAutoTranscriptProvider,
  ScribeProxyConfig,
  TranscriptStore,
  YouTubeCaptionTranscriptProvider,
  createCreatorLicensedAudioUrl,
  isAllowedCreatorAudioUri,
  mimeTypeForAudioFileName,
  parseScribeTranscriptResponse,
  scribeToWebVtt,
  youtubeJson3ToWebVtt,
  type ScribeTranscriptTransport,
} from '../src/index.ts';

describe('YouTubeCaptionTranscriptProvider & json3 conversion', () => {
  it('converts YouTube json3 captions to clean WebVTT and drops stage-only cues', () => {
    const json3 = JSON.stringify({
      events: [
        { tStartMs: 1000, dDurationMs: 2000, segs: [{ utf8: '[Música]' }] },
        { tStartMs: 2000, dDurationMs: 3000, segs: [{ utf8: 'Hola &amp; bienvenidos' }] },
        { tStartMs: 4000, dDurationMs: 1500, segs: [{ utf8: 'Segunda línea' }] },
      ],
    });
    const vtt = youtubeJson3ToWebVtt(json3);
    expect(vtt).toContain('WEBVTT');
    expect(vtt).not.toContain('Música');
    expect(vtt).toContain('00:00:02.000 --> 00:00:04.000\nHola & bienvenidos');
    expect(vtt).toContain('00:00:04.000 --> 00:00:05.500\nSegunda línea');
    expect(youtubeJson3ToWebVtt('not json')).toBe('');
  });

  it('fetches via WebPageFetcher with retry, converts json3, caches, and respects disabled flags', async () => {
    const store = new TranscriptStore(new FakeKeyValueStore());
    let attempts = 0;
    const fetcher: WebPageFetcher = {
      fetch: () => {
        attempts += 1;
        if (attempts === 1) return Promise.reject(new Error('network blip'));
        const bytes = new TextEncoder().encode(
          JSON.stringify({
            events: [{ tStartMs: 500, dDurationMs: 1500, segs: [{ utf8: 'Hola mundo' }] }],
          }),
        );
        return Promise.resolve({
          url: 'https://proxy.example/captions?v=LtCorVH5ukU',
          contentType: 'application/json',
          bytes,
        });
      },
    };

    const waits: number[] = [];
    const provider = new YouTubeCaptionTranscriptProvider({
      fetcher,
      store,
      config: new CaptionProxyConfig('https://proxy.example/captions'),
      enabled: true,
      personalUseTranscripts: true,
      maxRetries: 1,
      wait: (ms) => {
        waits.push(ms);
        return Promise.resolve();
      },
    });

    const vtt = await provider.generate('LtCorVH5ukU', { languageCode: 'es' });
    expect(attempts).toBe(2);
    expect(waits).toEqual([400]);
    expect(vtt).toContain('Hola mundo');
    expect(store.read('LtCorVH5ukU')).toBe(vtt);

    // Second call uses cache without fetching
    const cached = await provider.generate('LtCorVH5ukU', { languageCode: 'es' });
    expect(cached).toBe(vtt);
    expect(attempts).toBe(2);

    // Disabled throws AutoTranscriptException('disabled')
    const disabled = new YouTubeCaptionTranscriptProvider({
      fetcher,
      store,
      enabled: true,
      personalUseTranscripts: false,
    });
    await expect(disabled.generate('LtCorVH5ukU')).rejects.toMatchObject({ kind: 'disabled' });
  });

  it('supports NativeCaptionClient seam cleanly', async () => {
    const store = new TranscriptStore(new FakeKeyValueStore());
    const fetchCaptions = vi.fn().mockResolvedValue({
      kind: 'ok',
      vtt: 'WEBVTT\n\n00:00.000 --> 00:02.000\nBuenos días\n',
    });
    const provider = new YouTubeCaptionTranscriptProvider({
      captionClient: { enabled: true, fetchCaptions },
      store,
      enabled: true,
      personalUseTranscripts: true,
    });

    const vtt = await provider.generate('LtCorVH5ukU', { languageCode: 'es' });
    expect(vtt).toContain('Buenos días');
    expect(fetchCaptions).toHaveBeenCalledWith('LtCorVH5ukU', 'es');
  });
});

describe('ElevenLabsScribeAutoTranscriptProvider', () => {
  it('validates allowed creator audio URLs and file extensions', () => {
    expect(isAllowedCreatorAudioUri('https://laits.utexas.edu/audio/clip.mp3')).toBe(true);
    expect(isAllowedCreatorAudioUri('http://laits.utexas.edu/audio/clip.mp3')).toBe(false);
    expect(isAllowedCreatorAudioUri('https://www.youtube.com/watch?v=LtCorVH5ukU')).toBe(false);
    expect(isAllowedCreatorAudioUri('https://youtu.be/LtCorVH5ukU')).toBe(false);
    expect(isAllowedCreatorAudioUri('https://127.0.0.1/clip.mp3')).toBe(false);
    expect(isAllowedCreatorAudioUri('https://localhost/clip.mp3')).toBe(false);
    expect(() => createCreatorLicensedAudioUrl('https://youtube.com/foo.mp3')).toThrow(TypeError);

    expect(mimeTypeForAudioFileName('lesson.mp3')).toBe('audio/mpeg');
    expect(mimeTypeForAudioFileName('dir/audio.m4a')).toBe('audio/mp4');
    expect(mimeTypeForAudioFileName('notes.txt')).toBeNull();
  });

  it('converts Scribe words/segments to WebVTT, caches, retries transient errors, and stops on $5 cap', async () => {
    const parsed = parseScribeTranscriptResponse({
      words: [
        { text: 'Hola', start: 0.1, end: 0.5, type: 'word' },
        { text: ' ', start: 0.5, end: 0.6, type: 'spacing' },
        { text: 'amigos.', start: 0.6, end: 1.2, type: 'word' },
      ],
    });
    expect(scribeToWebVtt(parsed)).toContain('00:00:00.100 --> 00:00:01.200\nHola amigos.');

    const store = new TranscriptStore(new FakeKeyValueStore());
    let calls = 0;
    const transport: ScribeTranscriptTransport = {
      transcribe: (req) => {
        calls += 1;
        expect(req.languageCode).toBe('fr');
        if (calls === 1) {
          return Promise.reject(new AutoTranscriptException('rateLimited', 'slow down', { retryAfterSeconds: 1 }));
        }
        return Promise.resolve({
          segments: [{ text: 'Bonjour', startSeconds: 0.5, endSeconds: 2.0 }],
        });
      },
    };
    const waits: number[] = [];
    const provider = new ElevenLabsScribeAutoTranscriptProvider({
      transport,
      store,
      proxyConfig: new ScribeProxyConfig({ proxyUrl: 'https://scribe.example/transcribe' }),
      audioSourceResolver: () =>
        Promise.resolve(createCreatorLicensedAudioUrl('https://laits.utexas.edu/audio/test.mp3')),
      wait: (ms) => {
        waits.push(ms);
        return Promise.resolve();
      },
    });

    const vtt = await provider.generate('LtCorVH5ukU', { languageCode: 'fr' });
    expect(waits).toEqual([1000]);
    expect(vtt).toContain('Bonjour');

    // Stops cleanly on $5 testing cap without retrying
    const capTransport: ScribeTranscriptTransport = {
      transcribe: () =>
        Promise.reject(
          new AutoTranscriptException('capReached', 'testing limit', { spentUsd: 5, capUsd: 5 }),
        ),
    };
    const capProvider = new ElevenLabsScribeAutoTranscriptProvider({
      transport: capTransport,
      store: new TranscriptStore(new FakeKeyValueStore()),
      audioSourceResolver: () =>
        Promise.resolve(createCreatorLicensedAudioUrl('https://laits.utexas.edu/audio/test.mp3')),
    });
    await expect(capProvider.generate('LtCorVH5ukU', { languageCode: 'es' })).rejects.toMatchObject({
      kind: 'capReached',
    });
  });
});
