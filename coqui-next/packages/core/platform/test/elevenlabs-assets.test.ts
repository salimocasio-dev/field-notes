import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  ELEVENLABS_CLIENT_VERSION,
  LIBSAMPLERATE_WORKLET_GIT_BLOB,
  libsampleratePath,
} from '../src/index';

// test/ -> platform -> core -> packages -> coqui-next -> the repo root.
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..', '..', '..');
const reference = join(
  repoRoot,
  'coqui/packages/core/coqui_platform/assets/elevenlabs/libsamplerate.worklet.js',
);

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('the self-hosted worklet', () => {
  it.skipIf(!existsSync(reference))('is pinned to the Flutter app\'s bytes (git blob hash)', () => {
    const bytes = readFileSync(reference);
    const hash = createHash('sha1')
      .update(`blob ${String(bytes.length)}\0`)
      .update(bytes)
      .digest('hex');
    expect(LIBSAMPLERATE_WORKLET_GIT_BLOB).toBe(hash);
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
