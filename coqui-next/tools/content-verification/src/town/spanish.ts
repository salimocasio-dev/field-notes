import { strict as assert } from 'node:assert';
import type { LoadedTownPack } from '@coqui/content';
import { isObject, trim } from '../json.ts';
import { verifySpanishGeometry } from './spanish-geometry.ts';
import { verifySpanishOverlay } from './spanish-overlay.ts';
import type { ReadPackText } from './verify.ts';

function verifyItems(pack: LoadedTownPack): { a1: number; a2: number; active: number; receptive: number } {
  const items = Object.values(pack.items);
  const a1 = items.filter((item) => item.level === 'a1');
  const a2 = items.filter((item) => item.level === 'a2');
  const active = a2.filter((item) => item.speakingTier === 'active').length;
  const receptive = a2.filter((item) => item.speakingTier === 'receptiveFirst').length;
  assert.deepEqual([items.length, a1.length, a2.length], [923, 497, 426], 'Spanish item distribution');
  assert(active >= 256 && active <= 298 && receptive >= 128 && receptive <= 170, 'Spanish speaking tier distribution');
  assert(a1.every((item) => item.situationId === null) && a2.every((item) => item.situationId !== null), 'Spanish item situation IDs');
  const verbs = a2.filter((item) => item.kind === 'verbForm');
  assert.deepEqual([verbs.length, verbs.filter((item) => item.speakingTier === 'active').length], [48, 34]);
  assert.equal(items.filter((item) => item.isFalseFriend).length, 33);
  assert.equal(items.filter((item) => item.tags.has('pcic_a1_gap')).length, 14);
  assert.equal(items.filter((item) => item.tags.has('pr_confirm')).length, 45);

  const stages = new Map<string, number>();
  for (const item of a1) {
    const stage = [...item.tags].sort().find((tag) => tag.startsWith('stage:'));
    assert(stage !== undefined && /^stage:a1_(?:[1-9]|10)$/.test(stage), `${item.id} missing A1 stage`);
    stages.set(item.id, Number(stage.slice('stage:a1_'.length)) - 1);
    const clipId = item.forms['clipId'];
    if (item.tags.has('quest_lookup')) {
      assert.equal(clipId, undefined, `${item.id} quest_lookup must remain silent`);
    } else {
      const clip = clipId === undefined ? undefined : pack.audioManifest[clipId];
      assert(clip?.metadata['wave'] === 1, `${item.id} missing Wave 1 authored clip`);
      assert(clip.speakerId !== null && pack.npcs[clip.speakerId]?.level === 'a1', `${item.id} clip speaker must be A1`);
    }
  }
  assert.equal(a1.filter((item) => item.isCore).length, 281);
  assert.equal(new Set(stages.values()).size, 10, 'Spanish stage count');

  const earliest = new Map<string, number>();
  const a1Buildings = new Set(pack.layout.buildings.filter((b) => b.lockedUntilLevel === 'a1').map(({ id }) => id));
  for (const room of Object.values(pack.rooms)) {
    if (room.buildingId === 'home' || !a1Buildings.has(room.buildingId)) continue;
    for (const area of room.touchAreas) {
      const stage = area.itemId === null ? undefined : stages.get(area.itemId);
      if (stage !== undefined) earliest.set(room.buildingId, Math.min(stage, earliest.get(room.buildingId) ?? stage));
    }
  }
  assert.deepEqual(Object.fromEntries(earliest), {
    family_house: 0, town_park: 0, grocery_store: 0, bus_stop: 4, town_square: 5, town_beach: 6, diner: 7, town_fort: 9,
  }, 'Spanish A1 building unlock stages');
  assert(!Object.hasOwn(pack.items, 'item_the_night'));
  assert(pack.items['item_night']?.lemma === 'noche' && pack.items['item_night'].synonyms.includes('la noche'));
  assert(pack.items['phrase_hello']?.synonyms.includes('buenas'));
  assert(['como estas', '¿cómo está?', 'como esta'].every((form) => pack.items['phrase_how_are_you']?.synonyms.includes(form)));
  return { a1: a1.length, a2: a2.length, active, receptive };
}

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

  const porch = pack.dialogueRules.filter(({ criteria: c }) => c['event'] === 'quest' && c['room'] === 'family_house_front');
  assert.equal(porch.length, 49, 'front porch quest rule count');
  for (const { id, criteria } of porch) {
    assert(criteria['building'] === 'family_house' && criteria['level'] === 'a1', `${id} porch quest scope`);
    const proves = criteria['provesWords'];
    assert(Array.isArray(proves) && proves.every(
      (word: unknown) => typeof word === 'string' && Object.hasOwn(pack.items, word),
    ), `${id} invalid porch quest provesWords`);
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
    for (const gender of ['boy', 'girl']) {
      assert.equal(rules.filter((r) => r.criteria['learnerGender'] === gender).length, expectedGendered, `${quest} ${gender} rule count`);
    }
    if (version === 4) {
      assert.equal(new Set(rules.map(({ clipId }) => clipId).filter((id) => id?.startsWith('a1_house_v4_'))).size, 75,
        'house_v4 references all new clips');
    }
  }
}

type AssetExists = (path: string) => Promise<boolean>;

const houseVoices: Readonly<Record<string, string>> = {
  mama: 'voice_thlgpp3y3u7y', abuela: 'voice_470806xpb2y3', papa: 'Algieba', hermana: 'Leda',
};

async function verifyClips(pack: LoadedTownPack, hasAsset: AssetExists): Promise<readonly [number, number]> {
  let wave1 = 0;
  let wave2 = 0;
  const assets: string[] = [];
  const houseCounts = { v3: new Map<string, number>(), v4: new Map<string, number>() };
  for (const [id, clip] of Object.entries(pack.audioManifest)) {
    assert.equal(clip.clipId, id, `${id} manifest clipId`);
    assert.equal(clip.path, `audio/es-PR/${id}.mp3`, `${id} manifest path`);
    assert(clip.style !== null && trim(clip.style) !== '', `${id} clip style missing`);
    const speaker = clip.speakerId;
    assert(speaker !== null && clip.voiceId === `${speaker}__es-PR` && pack.npcs[speaker]?.voiceId === clip.voiceId,
      `${id} clip voice/speaker mismatch`);
    const wave = clip.metadata['wave'] ?? 2;
    assert(wave === 1 || wave === 2, `${id} invalid clip wave`);
    if (wave === 1) wave1 += 1;
    else wave2 += 1;

    const house = id.startsWith('a1_house_v3_') ? 'v3' : id.startsWith('a1_house_v4_') ? 'v4' : null;
    if (house === null) continue;
    const expectedVoice = houseVoices[speaker];
    assert(expectedVoice !== undefined, `${id} invalid house clip speaker`);
    if (house === 'v3' || clip.recordedVoice !== null) {
      assert.equal(clip.recordedVoice, expectedVoice, `${id} recorded voice`);
      assets.push(clip.assetPath);
    }
    assert(wave === 1 && clip.metadata['cat'] === `a1_house_${house}`, `${id} house clip metadata`);
    assert(clip.text !== null && clip.text !== '' && !/[{}]/.test(clip.text), `${id} house clip text`);
    const stylePrefix = 'A1 Gentle Slow. ';
    assert(clip.style.startsWith(stylePrefix) && trim(clip.style.slice(stylePrefix.length)).length >= 45, `${id} lacks house delivery style`);
    if (speaker === 'abuela') {
      assert(/(?:70-year-old|elder\s+grandmother)/i.test(clip.style) &&
        /(?:deeper|lower-pitched|weathered|raspy\s+elder\s+alto)/i.test(clip.style), `${id} Abuela vocal contrast`);
    }
    houseCounts[house].set(speaker, (houseCounts[house].get(speaker) ?? 0) + 1);
  }
  assert.deepEqual([wave1, wave2], [2419, 370], 'Spanish audio wave counts');
  assert.deepEqual(Object.fromEntries(houseCounts.v3), { mama: 106, abuela: 50, papa: 15, hermana: 16 });
  assert.deepEqual(Object.fromEntries(houseCounts.v4), { mama: 42, abuela: 19, papa: 6, hermana: 8 });
  const readable = await Promise.all(assets.map(hasAsset));
  const missing = assets.filter((_, index) => !readable[index]);
  assert(missing.length === 0, `missing non-empty Spanish recordings: ${missing.join(', ')}`);
  return [wave1, wave2];
}

export async function verifySpanish(pack: LoadedTownPack, read: ReadPackText, hasAsset: AssetExists): Promise<string> {
  assert.deepEqual([pack.language.code, pack.language.recognitionLocale], ['es-PR', 'es-PR']);
  const roomCount = Object.keys(pack.rooms).length;
  const npcCount = Object.keys(pack.npcs).length;
  const { layout } = pack;
  assert.deepEqual([roomCount, layout.nodes.length, layout.streets.length, layout.buildings.length, npcCount], [25, 15, 19, 15, 26]);
  const npcs = Object.values(pack.npcs);
  assert.equal(new Set(npcs.map(({ voiceId }) => voiceId)).size, npcCount, 'Spanish NPC voice slot uniqueness');
  assert.deepEqual(['a1', 'a2', 'b1', 'b2'].map((level) => npcs.filter((npc) => npc.level === level).length), [13, 9, 2, 2]);
  assert.equal(pack.npcs['mama']?.name, 'Mami (Elena)');
  assert.equal(pack.npcs['papa']?.name, 'Papi (Carlos)');
  const tiers = verifyItems(pack);
  verifyDialogue(pack);
  const worldSprites: unknown = JSON.parse(await read(
    'coqui/packages/features/feature_town/assets/town_world_smooth_angled_manifest.json',
  ));
  assert(isObject(worldSprites) && isObject(worldSprites['sprites']), 'missing Town prop sprite catalog');
  verifySpanishGeometry(pack, new Set(Object.keys(worldSprites['sprites'])));
  const [wave1, wave2] = await verifyClips(pack, hasAsset);
  const chain = await verifySpanishOverlay(pack, read);
  return `VERIFIED TownPackLoader(es): ${String(Object.keys(pack.items).length)} items ` +
    `(${String(tiers.a1)} A1, ${String(tiers.a2)} A2: ${String(tiers.active)} active / ${String(tiers.receptive)} receptiveFirst), ` +
    `${String(roomCount)} rooms, ${String(layout.buildings.length)} buildings, ${String(npcCount)} NPCs, ` +
    `${String(pack.dialogueRules.length)} dialogue rules, ${String(Object.keys(pack.audioManifest).length)} audio entries ` +
    `(${String(wave1)} Wave 1, ${String(wave2)} Wave 2); thin es-419 overlay verified cleanly (${chain.join(' -> ')}).`;
}
