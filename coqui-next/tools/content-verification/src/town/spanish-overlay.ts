import { strict as assert } from 'node:assert';
import { TownPackLoader } from '@coqui/content';
import type { LoadedTownPack } from '@coqui/content';
import { characterAppearanceToJson } from '@coqui/contracts';
import type { ReadPackText } from './verify.ts';

export async function verifySpanishOverlay(base: LoadedTownPack, read: ReadPackText): Promise<readonly string[]> {
  const clerk = base.npcs['colmado_clerk'];
  assert(clerk, 'missing overlay base clerk');
  // The Dart verifier supplies this thin dialect overlay in memory.
  const fixture = new Map<string, object>([
    ['manifest.json', {
      schemaVersion: 1, packCode: 'es-419', extends: 'es',
      files: { audioManifest: 'audio_manifest.json' },
      language: { code: 'es-419', englishName: 'Spanish (Latin America)', nativeName: 'Español (LatAm)', recognitionLocale: 'es-419' },
    }],
    ['items.json', { items: [
      { id: 'item_orange', lemma: 'naranja', kind: 'word', level: 'a1', area: 'hungry', isCore: true,
        tags: ['colmado', 'countable', 'stage:a1_3'], forms: { singular: 'naranja', plural: 'naranjas', gender: 'f', article: 'la' }, synonyms: ['china'] },
      { id: 'item_glasses', lemma: 'gafas', kind: 'word', level: 'a2', speakingTier: 'active',
        situationId: 's4', area: 'messyHome', isCore: true, tags: ['countable'], forms: { singular: 'gafa', plural: 'gafas', gender: 'f', article: 'las' }, synonyms: ['espejuelos'] },
      { id: 'item_dress', lemma: 'vestido', kind: 'word', level: 'a2', speakingTier: 'active',
        situationId: 's4', area: 'messyHome', isCore: true, tags: ['countable'], forms: { singular: 'vestido', plural: 'vestidos', gender: 'm', article: 'el' }, synonyms: ['traje'] },
    ] }],
    ['npcs.json', { npcs: [{
      id: 'colmado_clerk', name: 'Don Luis', role: 'grocer', level: 'a1', homeBuildingId: 'grocery_store', voiceId: 'colmado_clerk__es-419',
      appearance: characterAppearanceToJson(clerk.appearance),
    }] }],
    ['dialogue_rules.json', { rules: [{
      id: 'rule_quiet_grocery_juice', criteria: { building: 'grocery_store', speaker: 'colmado_clerk', promptKind: 'quietChoice', level: 'a2' },
      template: 'Me da un jugo de naranja frío, por favor.', cooldownTicks: 1,
    }] }],
    ['audio_manifest.json', { schemaVersion: 1, clips: {
      tap_orange: { path: 'audio/es-419/tap_orange.mp3', speakerId: 'colmado_clerk', voiceId: 'colmado_clerk__es-419', text: 'la naranja' },
    } }],
  ]);
  const prefix = 'content/town/es-419/';
  const overlay = await new TownPackLoader((path) => {
    const document = path.startsWith(prefix) ? fixture.get(path.slice(prefix.length)) : undefined;
    return document === undefined ? read(path) : Promise.resolve(JSON.stringify(document));
  }).load('es-419');
  assert.equal(overlay.extendsPackCode, 'es');
  assert.deepEqual(overlay.inheritanceChain, ['es', 'es-419']);
  assert.deepEqual([overlay.language.code, overlay.language.recognitionLocale, overlay.language.script],
    ['es-419', 'es-419', base.language.script]);
  for (const key of ['items', 'rooms', 'npcs', 'dialogueRules', 'audioManifest'] as const) {
    assert.equal(Object.keys(overlay[key]).length, Object.keys(base[key]).length, `overlay inventory ${key}`);
  }
  assert.deepEqual(
    [overlay.items['item_orange']?.lemma, overlay.items['item_glasses']?.lemma, overlay.items['item_dress']?.lemma],
    ['naranja', 'gafas', 'vestido'],
  );
  assert.equal(overlay.items['item_orange']?.forms['clipId'], base.items['item_orange']?.forms['clipId']);
  assert.deepEqual(overlay.items['item_water'], base.items['item_water']);
  assert.equal(overlay.npcs['colmado_clerk']?.voiceId, 'colmado_clerk__es-419');
  assert.equal(overlay.dialogueRules.find((rule) => rule.id === 'rule_quiet_grocery_juice')?.template, 'Me da un jugo de naranja frío, por favor.');
  const orange = overlay.audioManifest['tap_orange'];
  assert(orange);
  assert.deepEqual([orange.voiceId, orange.text, orange.assetPath], [
    'colmado_clerk__es-419', 'la naranja', 'content/town/es-419/audio/es-419/tap_orange.mp3',
  ]);
  assert.deepEqual(overlay.audioManifest['tap_water'], base.audioManifest['tap_water']);
  return overlay.inheritanceChain;
}
