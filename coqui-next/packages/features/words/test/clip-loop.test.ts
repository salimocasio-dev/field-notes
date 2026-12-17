import type { PhoneVoice } from '@coqui/contracts';
import { FakeClipPlayer, FakePhoneVoice } from '@coqui/testing';
import { describe, expect, it } from 'vitest';
import { ClipLoop } from '../src/index.ts';
import { FakeHaptics, GateClips } from './support.tsx';

class ThrowingClips extends FakeClipPlayer {
  onPreload = false;
  onPlay = false;

  override preload(clipIds: Iterable<string>): Promise<readonly string[]> {
    if (this.onPreload) return Promise.reject(new Error('no fetch'));
    return super.preload(clipIds);
  }

  override play(clipId: string): Promise<boolean> {
    if (this.onPlay) return Promise.reject(new Error('no decode'));
    return super.play(clipId);
  }
}

class ThrowingPhoneVoice implements PhoneVoice {
  throwOnCanSpeak = false;
  throwSyncOnSpeak = false;
  failFutureOnSpeak = false;
  throwOnStop = false;

  canSpeak(): boolean {
    if (this.throwOnCanSpeak) throw new Error('canSpeak failed');
    return true;
  }

  speak(): Promise<boolean> {
    if (this.throwSyncOnSpeak) throw new Error('speak failed sync');
    if (this.failFutureOnSpeak) return Promise.reject(new Error('speak failed async'));
    return Promise.resolve(true);
  }

  stop(): Promise<void> {
    if (this.throwOnStop) throw new Error('stop failed');
    return Promise.resolve();
  }
}

const flush = () => new Promise<void>((resolve) => setTimeout(resolve, 0));

describe('ClipLoop', () => {
  it('treats throwing preload as not ready and never throws', async () => {
    const clips = new ThrowingClips();
    clips.onPreload = true;
    const loop = new ClipLoop({ clips, haptics: new FakeHaptics() });
    expect(await loop.ready('a')).toBe(false);
    expect(await loop.ready('a')).toBe(false);
    loop.toggle('a');
    await flush();
    expect(loop.playing).toBeNull();
    loop.dispose();
  });

  it('clears playing when play rejects or clip is not ready', async () => {
    const clips = new ThrowingClips();
    clips.onPlay = true;
    const loop = new ClipLoop({ clips, haptics: new FakeHaptics() });
    loop.toggle('a');
    expect(loop.playing).toBe('a');
    await flush();
    expect(loop.playing).toBeNull();
    loop.dispose();

    const missing = new FakeClipPlayer();
    missing.missingClips.add('a');
    const loop2 = new ClipLoop({ clips: missing, haptics: new FakeHaptics() });
    loop2.toggle('a');
    await flush();
    expect(loop2.playing).toBeNull();
    expect(missing.calls.some((c) => c.kind === 'play')).toBe(false);
    loop2.dispose();
  });

  it('reflects live phoneVoice locales', () => {
    const withoutVoice = new ClipLoop({
      clips: new FakeClipPlayer(),
      haptics: new FakeHaptics(),
    });
    expect(withoutVoice.canSpeak('es-US')).toBe(false);
    withoutVoice.dispose();

    const voice = new FakePhoneVoice();
    const loop = new ClipLoop({
      clips: new FakeClipPlayer(),
      haptics: new FakeHaptics(),
      phoneVoice: voice,
    });
    expect(loop.canSpeak('es-US')).toBe(false);
    voice.supportedLocales.add('es-US');
    expect(loop.canSpeak('es-US')).toBe(true);
    voice.supportedLocales.delete('es-US');
    expect(loop.canSpeak('es-US')).toBe(false);
    loop.dispose();
  });

  it('toggleSpeak speaks, clears on completion, and stops on second tap', async () => {
    const voice = new FakePhoneVoice();
    voice.supportedLocales.add('es-US');
    voice.outcomes.push('pending', 'pending');
    const loop = new ClipLoop({
      clips: new FakeClipPlayer(),
      haptics: new FakeHaptics(),
      phoneVoice: voice,
    });

    loop.toggleSpeak('zapato', 'es-US');
    expect(loop.speaking).toBe('zapato');
    expect(loop.playing).toBeNull();
    expect(loop.isActive).toBe(true);
    expect(voice.calls.map((c) => ({ text: c.text, locale: c.locale }))).toEqual([
      { text: 'zapato', locale: 'es-US' },
    ]);

    voice.calls[0]?.finish(true);
    await flush();
    expect(loop.speaking).toBeNull();
    expect(loop.isActive).toBe(false);

    loop.toggleSpeak('zapato', 'es-US');
    expect(loop.speaking).toBe('zapato');
    loop.toggleSpeak('zapato', 'es-US');
    expect(loop.speaking).toBeNull();
    expect(voice.stops).toBe(1);
    loop.dispose();
  });

  it('keeps clip playback and phone voice mutually exclusive', async () => {
    const clips = new GateClips();
    const voice = new FakePhoneVoice();
    voice.supportedLocales.add('es-US');
    voice.outcomes.push('pending', 'pending');
    const loop = new ClipLoop({ clips, haptics: new FakeHaptics(), phoneVoice: voice });

    loop.toggleSpeak('zapato', 'es-US');
    expect(loop.speaking).toBe('zapato');
    loop.toggle('clip-1');
    expect(loop.speaking).toBeNull();
    expect(loop.playing).toBe('clip-1');
    expect(voice.stops).toBe(1);

    await flush();
    const stopsBefore = clips.stops;
    loop.toggleSpeak('zapato', 'es-US');
    expect(loop.playing).toBeNull();
    expect(loop.speaking).toBe('zapato');
    expect(clips.stops).toBeGreaterThan(stopsBefore);
    loop.dispose();
  });

  it('blocks toggleSpeak when clips are muted', () => {
    const clips = new FakeClipPlayer();
    clips.muted = true;
    const voice = new FakePhoneVoice();
    voice.supportedLocales.add('es-US');
    const loop = new ClipLoop({ clips, haptics: new FakeHaptics(), phoneVoice: voice });

    loop.toggleSpeak('zapato', 'es-US');
    expect(loop.speaking).toBeNull();
    expect(voice.calls).toEqual([]);
    loop.dispose();
  });

  it('swallows throwing PhoneVoice errors without uncaught exceptions', async () => {
    const v1 = new ThrowingPhoneVoice();
    v1.throwOnCanSpeak = true;
    const l1 = new ClipLoop({
      clips: new FakeClipPlayer(),
      haptics: new FakeHaptics(),
      phoneVoice: v1,
    });
    expect(l1.canSpeak('es-US')).toBe(false);
    l1.toggleSpeak('zapato', 'es-US');
    expect(l1.speaking).toBeNull();
    l1.dispose();

    const v2 = new ThrowingPhoneVoice();
    v2.throwSyncOnSpeak = true;
    v2.throwOnStop = true;
    const l2 = new ClipLoop({
      clips: new FakeClipPlayer(),
      haptics: new FakeHaptics(),
      phoneVoice: v2,
    });
    l2.toggleSpeak('zapato', 'es-US');
    expect(l2.speaking).toBeNull();
    l2.stopNow();
    l2.dispose();

    const v3 = new ThrowingPhoneVoice();
    v3.failFutureOnSpeak = true;
    const l3 = new ClipLoop({
      clips: new FakeClipPlayer(),
      haptics: new FakeHaptics(),
      phoneVoice: v3,
    });
    l3.toggleSpeak('zapato', 'es-US');
    await flush();
    expect(l3.speaking).toBeNull();
    l3.dispose();
  });
});
