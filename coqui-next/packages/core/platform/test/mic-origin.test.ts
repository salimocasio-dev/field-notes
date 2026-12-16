// The same vectors the Kotlin and Swift MicOriginPolicy are probed with.
import { describe, expect, it } from 'vitest';
import { androidAllowsMicCapture, iosAllowsMicCapture } from '../src/index';
import vectors from './fixtures/mic-origins.json';

describe('the mic-origin rule', () => {
  it.each(vectors.ios)('iOS: $name', (v) => {
    expect(iosAllowsMicCapture(v)).toBe(v.allow);
  });

  it.each(vectors.android)('Android: $name', (v) => {
    expect(androidAllowsMicCapture(v.resources, v.origin, v.appUrl)).toBe(v.allow);
  });

  it('iOS: a port of -1 or none is the default, like WebKit\'s 0', () => {
    const app = { scheme: 'https', host: 'localhost' };
    const request = { isMainFrame: true, app, frame: app, type: 'microphone' };
    expect(iosAllowsMicCapture({ ...request, origin: { ...app, port: -1 } })).toBe(true);
    expect(iosAllowsMicCapture({ ...request, origin: { ...app, port: null } })).toBe(true);
    expect(iosAllowsMicCapture({ ...request, origin: { ...app, port: 444 } })).toBe(false);
  });

  it('a missing origin or app URL is refused', () => {
    const audio = ['android.webkit.resource.AUDIO_CAPTURE'];
    expect(androidAllowsMicCapture(audio, null, 'https://localhost')).toBe(false);
    expect(androidAllowsMicCapture(audio, 'https://localhost/', null)).toBe(false);
  });
});
