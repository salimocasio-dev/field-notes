import { writeFile } from 'node:fs/promises';
import type { LoadedFamilyHouseQuests } from '../src/index';

export async function generateFamilyHouseInk({ ink, inkCoverage, cues }: LoadedFamilyHouseQuests): Promise<void> {
  await writeFile(
    new URL('../src/family-house-ink.generated.json', import.meta.url),
    `${JSON.stringify({ ink, inkCoverage, cues }, null, 2)}\n`,
    'utf8',
  );
}
