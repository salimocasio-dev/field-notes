import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ELEVENLABS_CLIENT_VERSION, LIBSAMPLERATE_ASSET, libsampleratePath } from '../src/index';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('the self-hosted worklet', () => {
  it('is byte for byte the Flutter app\'s (git blob hash)', () => {
    const bytes = readFileSync(join(root, LIBSAMPLERATE_ASSET));
    const hash = createHash('sha1')
      .update(`blob ${String(bytes.length)}\0`)
      .update(bytes)
      .digest('hex');
    expect(hash).toBe('e2f29d5d3781e3c28b59f4791a73bff81ca1fd4f');
    expect(ELEVENLABS_CLIENT_VERSION).toBe('1.25.0');
  });

  it('is served under the app base, with or without a trailing slash', () => {
    const path = 'https://app.test/coqui/assets/elevenlabs/libsamplerate.worklet.js';
    expect(libsampleratePath('https://app.test/coqui/')).toBe(path);
    expect(libsampleratePath('https://app.test/coqui')).toBe(path);
    expect(libsampleratePath('capacitor://localhost/')).toBe(
      'capacitor://localhost/assets/elevenlabs/libsamplerate.worklet.js',
    );
  });

  it('is refused from another origin than the page\'s', () => {
    vi.stubGlobal('location', { href: 'capacitor://localhost/index.html' });
    expect(libsampleratePath('/')).toBe(
      'capacitor://localhost/assets/elevenlabs/libsamplerate.worklet.js',
    );
    expect(() => libsampleratePath('https://cdn.jsdelivr.net/npm/x/')).toThrow('own origin');
  });
});
