import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { captureError, createMicCaptureSource } from '../src/audio/mic-capture';
import { MIC_CONSTRAINTS } from '../src/index';
import { drive, FakeMediaDevices } from './audio-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe('mic capture', () => {
  it('asks for echo-cancelled audio, counts live tracks and stops every one', async () => {
    const media = new FakeMediaDevices();
    const source = createMicCaptureSource(media);
    const first = await drive(source.open());
    const second = await drive(source.open());
    expect(media.constraints[0]).toEqual(MIC_CONSTRAINTS);
    expect(source.liveMicTracks()).toBe(2);
    first.stop();
    first.stop();
    expect(source.liveMicTracks()).toBe(1);
    // a track the system ended is not live
    media.tracks[1]?.stop();
    expect(source.liveMicTracks()).toBe(0);
    second.stop();
  });

  it('uses the page\'s mediaDevices, and fails without one', async () => {
    vi.stubGlobal('navigator', {});
    await expect(createMicCaptureSource().open()).rejects.toThrow('no mediaDevices');
    vi.stubGlobal('navigator', { mediaDevices: new FakeMediaDevices() });
    expect((await drive(createMicCaptureSource().open())).stream).toBeDefined();
  });

  it.each([
    [{ name: 'NotAllowedError' }, 'not-allowed'],
    [{ name: 'SecurityError' }, 'not-allowed'],
    [{ name: 'AbortError' }, 'aborted'],
    [{ name: 'NotFoundError' }, 'audio-capture'],
    ['text', 'audio-capture'],
  ])('%o is %s', (error, name) => {
    expect(captureError(error)).toBe(name);
  });
});
