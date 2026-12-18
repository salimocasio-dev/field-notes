// The Creator's 3D preview asks only for models the starter pack ships.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import { ALL_BODIES, HAIR_STYLES } from '@coqui/feature-town';
import { describe, expect, it } from 'vitest';

import { characterModelAssets } from '../src/modules/parts/town.tsx';

const manifest = readFileSync(
  join(import.meta.dirname, '..', '..', '..', 'assets', 'manifests', 'licenses.spdx.json'),
  'utf8',
);
const shipped = new Set(
  [...manifest.matchAll(/"fileName"\s*:\s*"\.\/models\/([^"]+)\.glb"/g)].map((match) => match[1]),
);
const assets = characterModelAssets((id) => id);

describe('the Creator preview models', () => {
  it('reads the starter pack manifest', () => {
    expect(shipped.size).toBeGreaterThan(0);
    for (const raw of ['body_child', 'body_casual_tee', 'hair_long_straight']) {
      expect(shipped.has(raw), raw).toBe(false);
    }
  });

  it.each([...ALL_BODIES, ...HAIR_STYLES].map(({ id }) => id))('ships the model for %s', (id) => {
    expect(shipped.has(assets(id))).toBe(true);
  });
});
