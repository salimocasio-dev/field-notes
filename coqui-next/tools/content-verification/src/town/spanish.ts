import { strict as assert } from 'node:assert';
import type { LoadedTownPack } from '@coqui/content';
import { isObject } from '../json.ts';
import { verifySpanishGeometry } from './spanish-geometry.ts';
import { verifySpanishOverlay } from './spanish-overlay.ts';
import { verifySpanishPorch } from './spanish-porch.ts';
import { verifySpanishRecordings } from './spanish-recordings.ts';
import type { AssetExists } from './spanish-recordings.ts';
import { verifySpanishVocabulary } from './spanish-vocabulary.ts';
import type { ReadPackText } from './verify.ts';

function verifyDialogue(pack: LoadedTownPack): void {
  assert(pack.dialogueRules.length >= 493, 'Spanish dialogue inventory');
  const ruleIds = pack.dialogueRules.map(({ id }) => id);
  for (const role of ['intro', 'listen']) {
    const plural = ruleIds.indexOf(`rule_a1_mama_${role}_countable_pl`);
    const singular = ruleIds.indexOf(`rule_a1_mama_${role}_countable`);
    assert(plural >= 0 && plural < singular, `Mami ${role} plural rule must precede singular`);
  }
  assert(!pack.dialogueRules.some((r) => r.criteria['level'] === 'a1' && r.criteria['promptKind'] === 'quietChoice'),
    'Spanish A1 dialogue has a quietChoice');
  for (const area of ['hungry', 'tired', 'messyHome', 'lonely', 'bills']) {
    assert(pack.dialogueRules.some(({ criteria: c }) => c['level'] === 'a1' && c['speaker'] === 'mama' &&
      c['event'] === 'need_cue' && c['activeNeed'] === area), `missing Mami need cue ${area}`);
  }
  for (const rule of pack.dialogueRules) {
    if (rule.clipId !== null) {
      const clip = pack.audioManifest[rule.clipId];
      const speaker = rule.criteria['speaker'];
      assert(clip && (typeof speaker !== 'string' || speaker === clip.speakerId), `${rule.id} clip speaker mismatch`);
    }
  }

  for (const [version, expectedRules, expectedGendered] of [[3, 200, 15], [4, 252, 14]] as const) {
    const quest = `house_v${String(version)}`;
    const rules = pack.dialogueRules.filter(({ criteria }) => criteria['quest'] === quest);
    assert.equal(rules.length, expectedRules, `${quest} rule count`);
    for (const { id, criteria: c, clipId, template } of rules) {
      assert(c['event'] === 'quest' && c['level'] === 'a1' && c['building'] === 'family_house' &&
        c['room'] === `family_${quest}` && ['mama', 'abuela', 'papa', 'hermana'].some((speaker) => speaker === c['speaker']),
      `${id} ${quest} scope`);
      assert(clipId !== null && !/[{}]/.test(template) && pack.audioManifest[clipId]?.text === template,
        `${id} ${quest} template/clip mismatch`);
      if (version === 3) assert(clipId.startsWith('a1_house_v3_'), `${id} clip outside house_v3`);
      const gender = c['learnerGender'];
      assert(gender == null || ((gender === 'boy' || gender === 'girl') && clipId.endsWith(`_${gender}`)),
        `${id} ${quest} gender clip mismatch`);
    }
    assert.equal(new Set(rules.map(({ criteria }) => criteria['speaker'])).size, 4, `${quest} rule speaker coverage`);
    for (const gender of ['boy', 'girl']) {
      const gendered = rules.filter((r) => r.criteria['learnerGender'] === gender);
      assert.equal(gendered.length, expectedGendered, `${quest} ${gender} rule count`);
      assert.equal(new Set(gendered.map(({ clipId }) => clipId)).size, expectedGendered - 1,
        `${quest} ${gender} distinct clip count`);
    }
    if (version === 4) {
      assert.equal(new Set(rules.map(({ clipId }) => clipId).filter((id) => id?.startsWith('a1_house_v4_'))).size, 75,
        'house_v4 references all new clips');
    }
  }
}

export async function verifySpanish(pack: LoadedTownPack, read: ReadPackText, hasAsset: AssetExists): Promise<string> {
  assert.deepEqual([pack.packCode, pack.language.code, pack.language.recognitionLocale], ['es', 'es-PR', 'es-PR']);
  const roomCount = Object.keys(pack.rooms).length;
  const npcCount = Object.keys(pack.npcs).length;
  const { layout } = pack;
  assert.deepEqual([roomCount, layout.nodes.length, layout.streets.length, layout.buildings.length, npcCount], [25, 15, 19, 15, 26]);
  const npcs = Object.values(pack.npcs);
  assert.equal(new Set(npcs.map(({ voiceId }) => voiceId)).size, npcCount, 'Spanish NPC voice slot uniqueness');
  assert.deepEqual(['a1', 'a2', 'b1', 'b2'].map((level) => npcs.filter((npc) => npc.level === level).length), [13, 9, 2, 2]);
  for (const id of ['coqui_mascota', 'fonda_cook']) assert.equal(pack.npcs[id]?.level, 'a1', `${id} level`);
  assert.deepEqual([pack.npcs['mama']?.name, pack.npcs['mama']?.voiceId], ['Mami (Elena)', 'mama__es-PR']);
  assert.deepEqual([pack.npcs['papa']?.name, pack.npcs['papa']?.voiceId], ['Papi (Carlos)', 'papa__es-PR']);
  const tiers = verifySpanishVocabulary(pack);
  verifySpanishPorch(pack);
  verifyDialogue(pack);
  const worldSprites: unknown = JSON.parse(await read(
    'coqui/packages/features/feature_town/assets/town_world_smooth_angled_manifest.json',
  ));
  assert(isObject(worldSprites) && isObject(worldSprites['sprites']), 'missing Town prop sprite catalog');
  const rawNpcs: unknown = JSON.parse(await read('content/town/es/npcs.json'));
  verifySpanishGeometry(pack, new Set(Object.keys(worldSprites['sprites'])), rawNpcs);
  const [wave1, wave2] = await verifySpanishRecordings(pack, read, hasAsset);
  const chain = await verifySpanishOverlay(pack, read);
  return `VERIFIED TownPackLoader(es): ${String(Object.keys(pack.items).length)} items ` +
    `(${String(tiers.a1)} A1, ${String(tiers.a2)} A2: ${String(tiers.active)} active / ${String(tiers.receptive)} receptiveFirst), ` +
    `${String(roomCount)} rooms, ${String(layout.buildings.length)} buildings, ${String(npcCount)} NPCs, ` +
    `${String(pack.dialogueRules.length)} dialogue rules, ${String(Object.keys(pack.audioManifest).length)} audio entries ` +
    `(${String(wave1)} Wave 1, ${String(wave2)} Wave 2); thin es-419 overlay verified cleanly (${chain.join(' -> ')}).`;
}
