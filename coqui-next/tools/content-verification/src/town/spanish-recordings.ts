import { strict as assert } from 'node:assert';
import type { LoadedTownPack } from '@coqui/content';
import { isObject, trim } from '../json.ts';
import { wordForms } from './spanish-vocabulary.ts';
import type { ReadPackText } from './verify.ts';

export type AssetExists = (path: string) => Promise<boolean>;

const houseVoices: Readonly<Record<string, string>> = {
  mama: 'voice_thlgpp3y3u7y', abuela: 'voice_470806xpb2y3', papa: 'Algieba', hermana: 'Leda',
};

export async function verifySpanishRecordings(pack: LoadedTownPack, read: ReadPackText, hasAsset: AssetExists): Promise<readonly [number, number]> {
  const raw: unknown = JSON.parse(await read('content/town/es/audio_manifest.json'));
  assert(isObject(raw) && isObject(raw['clips']), 'missing raw Spanish audio manifest clips');
  const rawClips = raw['clips'];
  let wave1 = 0;
  let wave2 = 0;
  const categoryCounts = { count: 0, tap: 0, a1Tap: 0, a1Word: 0, sign: 0 };
  const assets = new Map<string, string>();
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
    if (id.startsWith('cnt_')) categoryCounts.count += 1;
    if (id.startsWith('tap_')) categoryCounts.tap += 1;
    if (id.startsWith('a1_tap_')) categoryCounts.a1Tap += 1;
    if (id.startsWith('a1_word_')) categoryCounts.a1Word += 1;
    if (clip.metadata['cat'] === 'a1_sign') categoryCounts.sign += 1;

    const house = id.startsWith('a1_house_v3_') ? 'v3' : id.startsWith('a1_house_v4_') ? 'v4' : null;
    if (house === null) continue;
    const expectedVoice = houseVoices[speaker];
    assert(expectedVoice !== undefined, `${id} invalid house clip speaker`);
    const rawClip = rawClips[id];
    assert(isObject(rawClip), `${id} missing raw manifest clip`);
    if (house === 'v3' || Object.hasOwn(rawClip, 'recordedVoice')) {
      assert.equal(rawClip['recordedVoice'], expectedVoice, `${id} recorded voice`);
      assets.set(clip.assetPath, id);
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
  const { count, tap, a1Tap, a1Word, sign } = categoryCounts;
  assert(count === 275 && tap >= 195 && a1Tap >= 42 && a1Word >= 312 && sign >= 17,
    `Spanish clip category counts: ${JSON.stringify(categoryCounts)}`);
  verifyVocabularyClips(pack, assets);
  const missing = (await Promise.all([...assets].map(async ([path, label]) =>
    await hasAsset(path) ? null : `${label} (${path})`,
  ))).filter((entry) => entry !== null);
  assert(missing.length === 0, `missing non-empty Spanish recordings: ${missing.join(', ')}`);
  return [wave1, wave2];
}


const porchTaps = [
  ['item_plant', 'a1_tap_plant', 'la mata'],
  ['item_mailbox', 'a1_tap_mailbox', 'el buzón'],
  ['item_umbrella', 'a1_tap_umbrella', 'el paraguas'],
  ['item_dress', 'tap_dress', 'el traje'],
  ['item_glasses', 'tap_glasses', 'los espejuelos'],
] as const;

// Match the Dart transcript rule, including accent preservation, punctuation
// removal and stripping one leading definite article.
function normalizeClipText(text: string): string {
  const plain = text.replace(/<[^>]+>/g, '').replace(/[¿¡?!.,:;"'()]+/g, '').replace(/\s+/g, ' ');
  return trim(plain).toLowerCase().replace(/^(?:el|la|los|las)\s+/, '');
}

function verifyVocabularyClips(pack: LoadedTownPack, assets: Map<string, string>): void {
  const a1Speakers = Object.values(pack.npcs).filter(({ level }) => level === 'a1').map(({ id }) => id).sort();
  for (const item of Object.values(pack.items)) {
    const clipId = item.forms['clipId'];
    if (item.level === 'a1') {
      if (item.tags.has('quest_lookup')) {
        assert.equal(clipId, undefined, `${item.id} quest_lookup must remain silent`);
        continue;
      }
      const clip = clipId === undefined ? undefined : pack.audioManifest[clipId];
      assert(clip?.metadata['wave'] === 1, `${item.id} missing Wave 1 authored clip`);
      assert(clip.speakerId !== null && a1Speakers.includes(clip.speakerId), `${item.id} clip speaker must be A1`);

      const concept = item.id.startsWith('item_') ? item.id.slice(5) : item.id;
      const bases = [`a1_tap_${concept}`, `tap_${concept}`, `a1_word_${concept}`];
      const candidates = [...bases, ...bases.flatMap((base) => a1Speakers.map((speaker) => `${base}_${speaker}`))];
      const matched = candidates.map((id) => pack.audioManifest[id]).filter((clip) => clip?.metadata['wave'] === 1);
      assert(matched.length > 0, `${item.id} has no Wave 1 concept clip (${bases.join(', ')})`);
      for (const candidate of matched) {
        assert(candidate?.speakerId != null && a1Speakers.includes(candidate.speakerId),
          `${item.id} concept clip ${candidate?.clipId ?? ''} speaker must be A1`);
      }
    }

    if (clipId === undefined || clipId === '') continue;
    const clip = pack.audioManifest[clipId];
    assert(clip?.text != null && trim(clip.text) !== '', `${item.id} forms.clipId ${clipId} missing from manifest or missing text`);
    assert(trim(clip.recordedVoice ?? '') !== '', `${item.id} forms.clipId ${clipId} missing non-empty recordedVoice`);
    const allowed = [item.lemma, ...item.synonyms, ...wordForms(item)].filter((form) => trim(form) !== '').map(normalizeClipText);
    assert(allowed.includes(normalizeClipText(clip.text)),
      `${item.id} clip ${clipId} text "${clip.text}" does not match lemma/synonyms/forms (${allowed.join(', ')})`);
    assets.set(clip.assetPath, `${item.id} forms.clipId ${clipId}`);
  }
  for (const [id, clipId] of [['item_sofa', 'a1_tap_sofa_mama'], ['item_stove', 'a1_tap_stove_abuela']] as const) {
    assert.equal(pack.items[id]?.forms['clipId'], clipId, `${id} forms.clipId must be ${clipId}`);
  }
  for (const [id, clipId, transcript] of porchTaps) {
    assert.equal(pack.items[id]?.forms['clipId'], clipId, `${id} forms.clipId must be ${clipId}`);
    const clip = pack.audioManifest[clipId];
    assert(clip, `missing Wave 1 Porch tap clip ${clipId}`);
    assert.deepEqual([clip.recordedVoice, clip.speakerId, clip.voiceId, clip.style, clip.text, clip.metadata['wave']],
      [houseVoices['mama'], 'mama', 'mama__es-PR', 'A1 Gentle Slow.', transcript, 1], `${clipId} Wave 1 Porch tap clip mismatch`);
  }
}
