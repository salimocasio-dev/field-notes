import { expect, it } from 'vitest';
import { verifyTownCast } from '../src/town/cast.ts';
import { verifyProofDay } from '../src/town/proof.ts';
import { verifySpanish } from '../src/town/spanish.ts';
import { diskReader, loadPack } from '../src/town/verify.ts';
import type { ReadPackText } from '../src/town/verify.ts';
import { cli, repo } from './helpers.ts';

const read = diskReader(repo);
const outputs = {
  es: 'VERIFIED TownPackLoader(es): 923 items (497 A1, 426 A2: 268 active / 158 receptiveFirst), 25 rooms, 15 buildings, 26 NPCs, 2185 dialogue rules, 2789 audio entries (2419 Wave 1, 370 Wave 2); thin es-419 overlay verified cleanly (es -> es-419).',
  fr: 'VERIFIED TownPackLoader(fr) + TownWorldEngine full day: 18 items, 2 rooms, 2 buildings, 1 street, 1 NPC, 19 rules, 56 audio entries; day 1->2 + TownSave round-trip passed.',
  ar: 'VERIFIED TownPackLoader(ar) + TownWorldEngine full day: 18 items, 2 rooms, 2 buildings, 1 street, 1 NPC, 19 rules, 56 audio entries; day 1->2 + TownSave round-trip passed.',
} as const;

function mutate(path: string, original: string, replacement: string): ReadPackText {
  return async (requested) => {
    const contents = await read(requested);
    if (requested !== path) return contents;
    const changed = contents.replace(original, replacement);
    if (changed === contents) throw new Error(`Mutation did not match ${path}`);
    return changed;
  };
}

it('runs all canonical Town verifiers through the standalone CLI', () => {
  const run = cli('verify-town', 'all', '--root', repo);
  expect(run.status, run.stderr).toBe(0);
  expect(run.stderr).toBe('');
  expect(run.stdout).toBe(`${Object.values(outputs).join('\n')}\n`);
});

it('rejects an unrecognized Town pack selector', () => {
  const run = cli('verify-town', 'es-PR');
  expect(run.status).toBe(2);
  expect(run.stderr).toContain('unexpected argument es-PR');
});

it('rejects missing pack files through the CLI', () => {
  const run = cli('verify-town', 'fr', '--root', '/nonexistent-coqui-pack');
  expect(run.status).toBe(1);
  expect(run.stderr).toContain('content/town/fr/manifest.json');
});

it('rejects an invalid Spanish NPC night schedule', async () => {
  const reader = mutate('content/town/es/npcs.json', '"night":"family_house_living"', '"night":"family_house_bedroom"');
  const pack = await loadPack('es', reader);
  await expect(verifySpanish(pack, reader, () => Promise.resolve(true))).rejects.toThrow('night schedule');
});

it('rejects a Spanish porch spawn outside its walkable polygon', async () => {
  const reader = mutate('content/town/es/rooms/family_house_front.json', '"x":108', '"x":4000');
  const pack = await loadPack('es', reader);
  await expect(verifySpanish(pack, reader, () => Promise.resolve(true))).rejects.toThrow('walkablePolygon');
});

it('rejects Spanish clips with bad cast identities', async () => {
  const pack = await loadPack('es', read);
  const reader = mutate('content/town/es/cast_voices.json', '"voice_thlgpp3y3u7y"', '"not valid"');
  await expect(verifyTownCast(pack, reader)).rejects.toThrow('invalid active voiceId');
});

it('rejects a structurally valid mutation to the French morning greeting', async () => {
  const reader = mutate('content/town/fr/dialogue_rules.json',
    "Bonjour ! Qu'est-ce qu'il vous faut ce matin ?", 'Bonsoir.');
  const pack = await loadPack('fr', reader);
  expect(() => verifyProofDay('fr', pack)).toThrow('morning greeting');
});
