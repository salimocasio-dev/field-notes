import { strict as assert } from 'node:assert';
import type { LoadedTownPack } from '@coqui/content';
import { prebuiltVoice, requiredModel, storedVoice } from '../audio/cast.ts';
import { isObject, trim } from '../json.ts';
import type { JsonObject } from '../json.ts';
import type { ReadPackText } from './verify.ts';

const entryKeys = [
  'slotId', 'characterId', 'dialect', 'earTrainingDialect', 'languageCode', 'fallbackLanguageCode', 'voiceId',
  'voiceKind', 'speed', 'speedMultiplier', 'status', 'wave', 'overrideDialects', 'notes',
].sort();

const esEarTraining: Readonly<Record<string, string>> = {
  vecina: 'es-DO', tienda_clerk: 'es-CO', mechanic: 'es-MX', bank_clerk: 'es-PE', friend_m: 'es-VE',
  friend_f: 'es-AR', pharmacist: 'es-CU', coworker: 'es-MX', spouse_m: 'es-CO',
};

export async function verifyTownCast(pack: LoadedTownPack, read: ReadPackText): Promise<void> {
  const code = pack.packCode;
  const cast: unknown = JSON.parse(await read(`content/town/${code}/cast_voices.json`));
  assert(isObject(cast), `${code} cast must be an object`);
  assert.deepEqual(
    [cast['schemaVersion'], cast['packCode'], cast['provider'], cast['model']],
    [1, code, 'google_gemini_tts', requiredModel], `${code} cast identity`,
  );
  const presets = cast['speedPresets'];
  assert(isObject(presets) && Object.keys(presets).length > 0, `${code} cast speedPresets`);
  for (const [name, preset] of Object.entries(presets)) {
    assert(isObject(preset), `${code} cast preset ${name}`);
    const multiplier = preset['multiplier'];
    const guidance = preset['styleGuidance'];
    assert(typeof multiplier === 'number' && Number.isFinite(multiplier) && multiplier > 0 &&
      typeof guidance === 'string' && trim(guidance) !== '', `${code} cast preset ${name} multiplier/style`);
  }
  const rawVoices = cast['voices'];
  assert(Array.isArray(rawVoices), `${code} cast voices must be a list`);
  const bySlot = new Map<string, JsonObject>();
  const byCharacter = new Map<string, JsonObject>();
  for (const raw of rawVoices as unknown[]) {
    assert(isObject(raw), `${code} cast entry must be an object`);
    assert.deepEqual(Object.keys(raw).sort(), entryKeys, `${code} cast entry keys`);
    const { slotId, characterId, dialect, speed, status, voiceKind, voiceId } = raw;
    assert(typeof characterId === 'string' && typeof dialect === 'string' && slotId === `${characterId}__${dialect}`,
      `${code} invalid cast slotId ${String(slotId)}`);
    assert(!bySlot.has(slotId), `${code} duplicate cast slot ${slotId}`);
    const preset = typeof speed === 'string' ? presets[speed] : undefined;
    assert(isObject(preset) && raw['speedMultiplier'] === preset['multiplier'], `${slotId} cast speed mismatch`);
    assert(Array.isArray(raw['overrideDialects']), `${slotId} overrideDialects must be a list`);
    if (status === 'active') {
      assert(voiceKind === 'stored_custom' && storedVoice(voiceId) || voiceKind === 'prebuilt' && prebuiltVoice(voiceId),
        `${slotId} invalid active voiceId or voiceKind`);
    } else {
      assert(status === 'pending' && voiceKind === 'unassigned' && voiceId === null, `${slotId} invalid pending voice`);
    }
    bySlot.set(slotId, raw);
    byCharacter.set(characterId, raw);
  }
  for (const npc of Object.values(pack.npcs)) {
    assert(npc.voiceId !== null && bySlot.get(npc.voiceId)?.['characterId'] === npc.id, `${npc.id} missing matching cast slot`);
  }
  for (const [id, clip] of Object.entries(pack.audioManifest)) {
    const entry = clip.voiceId === null ? undefined : bySlot.get(clip.voiceId);
    assert(entry !== undefined && entry['characterId'] === clip.speakerId, `${id} missing matching cast slot`);
  }
  if (code === 'es') {
    assert.equal(bySlot.size, 26, 'Spanish cast size');
    const mama = byCharacter.get('mama');
    assert(mama?.['voiceId'] === 'voice_thlgpp3y3u7y' && mama['status'] === 'active', 'Mami active stored voice');
    const abuela = byCharacter.get('abuela');
    const speed = abuela?.['speedMultiplier'];
    assert(abuela?.['voiceId'] === 'voice_470806xpb2y3' && abuela['status'] === 'active' &&
      abuela['speed'] === 'a1_gentle_slow_faster' && typeof speed === 'number' && speed > 1,
    'Abuela active stored voice and faster speed');
    assert.equal([...bySlot.values()].filter((entry) => entry['wave'] === 1 && entry['status'] === 'active').length, 13);
    for (const [id, entry] of byCharacter) {
      const ear = Object.hasOwn(esEarTraining, id) ? esEarTraining[id] : null;
      assert.deepEqual([entry['dialect'], entry['earTrainingDialect'], entry['languageCode']],
        ['es-PR', ear, ear ?? 'es-PR'], `${id} cast dialects`);
    }
  } else {
    assert.deepEqual([...byCharacter.keys()].sort(), code === 'ar' ? ['baqqal', 'jara'] : ['epicier', 'voisine']);
    assert([...bySlot.values()].every((entry) => entry['earTrainingDialect'] === null), `${code} ear training dialect`);
    if (code === 'ar') {
      const jara = byCharacter.get('jara');
      assert(jara?.['voiceId'] === 'voice_8sux89qs7ga5' && jara['status'] === 'active' && jara['dialect'] === 'ar-EG',
        'Arabic cast Jara configuration');
    }
  }
}
