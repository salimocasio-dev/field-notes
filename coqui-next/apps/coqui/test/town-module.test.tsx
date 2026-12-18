// The Town part hands the creator's 3D preview the same models test the stage gets.
import { readdirSync, existsSync } from 'node:fs';
import { join } from 'node:path';

import { afterEach, describe, expect, it, vi } from 'vitest';

const createTownModule = vi.hoisted(() => vi.fn());
vi.mock('@coqui/feature-town', () => ({ createTownModule }));

import { characterModelAssets, townModule } from '../src/modules/parts/town.tsx';
import type { ModuleContext } from '../src/modules/types.ts';
import { fakeNavigator } from './fake-host.ts';

const stageAssets = (assetId: string) => `models/${assetId}.glb`;
const townPack = { id: 'pack' };

function contextWith(installedModels: boolean): ModuleContext {
  const run = { extras: { installedModels, stageAssets, townPack } };
  return { run, navigator: fakeNavigator } as unknown as ModuleContext;
}

afterEach(() => {
  createTownModule.mockReset();
});

describe('the Town part', () => {
  it.each([true, false])('passes previewModels %s to match the installed pack', async (installed) => {
    createTownModule.mockReturnValue({ load: () => Promise.resolve({ Screen: () => null }) });
    const context = contextWith(installed);
    await townModule.load(context);
    expect(createTownModule).toHaveBeenCalledTimes(1);
    const options = createTownModule.mock.calls[0]?.[0] as Record<string, unknown>;
    expect(options['previewModels']).toBe(installed);
    const assets = options['assets'] as (id: string) => string;
    expect(assets('body_child')).toBe('models/body_child_walking.glb');
    expect(assets('prop_bucket')).toBe('models/prop_bucket.glb');
    expect(options['pack']).toBe(townPack);
  });
});

describe('characterModelAssets', () => {
  const assets = characterModelAssets((id) => `models/${id}.glb`);
  it.each([
    ['body_child', 'body_child_walking'],
    ['body_casual_tee', 'body_work_shirt_walking'],
    ['hair_long_straight', 'hair_wavy_mid'],
    ['hair_short_messy', 'hair_short_messy'],
    ['body_child_walking', 'body_child_walking'],
    ['prop_bucket', 'prop_bucket'],
    ['default', 'default'],
  ])('turns %s into %s', (id, shipped) => {
    expect(assets(id)).toBe(`models/${shipped}.glb`);
  });
});

describe('the shipped PBR textures', () => {
  const publicDir = join(import.meta.dirname, '..', 'public');
  const pbr = join(publicDir, 'textures', 'pbr');

  it('holds the 18 WebP maps and the credits', () => {
    const names = ['cobblestone', 'floor_terracotta', 'patio_stone', 'roof_terracotta', 'stucco', 'wood_dark'];
    const files = ['CREDITS.md', ...names.flatMap((n) => ['diff', 'nor', 'rough'].map((k) => `${n}_${k}.webp`))];
    expect(files).toHaveLength(19);
    for (const file of files) expect(existsSync(join(pbr, file)), file).toBe(true);
  });

  it('ships no model file', () => {
    const found: string[] = [];
    const walk = (dir: string): void => {
      for (const entry of readdirSync(dir, { withFileTypes: true })) {
        if (entry.isDirectory()) walk(join(dir, entry.name));
        else if (entry.name.endsWith('.glb')) found.push(join(dir, entry.name));
      }
    };
    walk(publicDir);
    expect(found).toEqual([]);
  });
});
